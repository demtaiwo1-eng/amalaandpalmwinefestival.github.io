import { createClient } from "npm:@supabase/supabase-js@2";

function hex(bytes: ArrayBuffer) {
  return [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
function safeEqual(a: string, b: string) {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return new Response("Method not allowed", { status: 405 });
  try {
    const secret = Deno.env.get("PAYSTACK_SECRET_KEY");
    if (!secret) return new Response("Payment provider not configured", { status: 503 });

    const rawBody = await req.text();
    const signature = req.headers.get("x-paystack-signature") ?? "";
    const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-512" }, false, ["sign"]);
    const expected = hex(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(rawBody)));
    if (!safeEqual(signature.toLowerCase(), expected.toLowerCase())) return new Response("Invalid signature", { status: 401 });

    const event = JSON.parse(rawBody);
    const reference = event.data?.reference;
    if (typeof reference !== "string") return new Response("Missing reference", { status: 400 });
    if (event.event === "charge.failed") {
      const url = Deno.env.get("SUPABASE_URL")!;
      const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
      const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
      const { data: failedPayment } = await admin.from("payments").select("order_id,vendor_enrollment_id,vendor_order_id").eq("provider_reference", reference).maybeSingle();
      if (failedPayment?.vendor_enrollment_id) await admin.rpc("cancel_vendor_enrollment", { p_enrollment_id: failedPayment.vendor_enrollment_id });
      else if (failedPayment?.vendor_order_id) await admin.rpc("cancel_vendor_product_order", { p_order_id: failedPayment.vendor_order_id });
      else if (failedPayment?.order_id) await admin.rpc("cancel_ticket_order", { p_order_id: failedPayment.order_id });
      return Response.json({ received: true });
    }
    if (event.event !== "charge.success") return Response.json({ received: true });

    // Verify the transaction with Paystack independently; never trust the webhook payload alone.
    const verifyResponse = await fetch(`https://api.paystack.co/transaction/verify/${encodeURIComponent(reference)}`, {
      headers: { Authorization: `Bearer ${secret}` },
    });
    const verification = await verifyResponse.json();
    if (!verifyResponse.ok || !verification.status || verification.data?.status !== "success") {
      return new Response("Transaction verification failed", { status: 400 });
    }

    const url = Deno.env.get("SUPABASE_URL")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: payment, error: paymentError } = await admin.from("payments")
      .select("id,order_id,vendor_enrollment_id,vendor_order_id,amount_kobo,currency,status")
      .eq("provider_reference", reference).maybeSingle();
    if (paymentError || !payment) return new Response("Payment reference not found", { status: 404 });
    if (payment.status === "succeeded") return Response.json({ received: true, already_processed: true });

    const paidAmount = Number(verification.data.amount);
    const paidCurrency = verification.data.currency;
    if (paidAmount !== Number(payment.amount_kobo) || paidCurrency !== payment.currency) {
      return new Response("Paid amount or currency mismatch", { status: 409 });
    }

    const paymentPayload = {
      channel: verification.data.channel,
      paid_at: verification.data.paid_at,
      gateway_response: verification.data.gateway_response,
      transaction_id: verification.data.id,
    };
    const finalizeResult = payment.vendor_enrollment_id
      ? await admin.rpc("finalize_vendor_enrollment", { p_enrollment_id: payment.vendor_enrollment_id, p_reference: reference, p_amount_kobo: paidAmount, p_payload: paymentPayload })
      : payment.vendor_order_id
        ? await admin.rpc("finalize_vendor_product_order", { p_order_id: payment.vendor_order_id, p_reference: reference, p_amount_kobo: paidAmount, p_payload: paymentPayload })
        : await admin.rpc("finalize_paystack_order", { p_order_id: payment.order_id, p_reference: reference, p_amount_kobo: paidAmount, p_payload: paymentPayload });
    if (finalizeResult.error) return new Response("Could not finalize paid order", { status: 500 });
    return Response.json({ received: true });
  } catch (_error) {
    return new Response("Webhook processing error", { status: 500 });
  }
});