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
    if (typeof event.event === "string" && event.event.startsWith("refund.")) {
      const url = Deno.env.get("SUPABASE_URL")!;
      const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
      const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
      const txReference = event.data?.transaction_reference ?? event.data?.transaction?.reference;
      if (typeof txReference !== "string") return Response.json({ received: true, ignored: true });
      const { data: payment } = await admin.from("payments").select("id,order_id,vendor_order_id,vendor_enrollment_id,amount_kobo").eq("provider_reference", txReference).maybeSingle();
      if (!payment) return Response.json({ received: true, unmatched: true });
      const refundReference = event.data?.refund_reference ?? event.data?.reference ?? null;
      let requestQuery = admin.from("refund_requests").select("id,amount_kobo").eq("payment_id", payment.id).eq("status", "processing").order("created_at", { ascending: false }).limit(1);
      if (typeof refundReference === "string") requestQuery = admin.from("refund_requests").select("id,amount_kobo").eq("payment_id", payment.id).eq("provider_refund_reference", refundReference).limit(1);
      const { data: requests } = await requestQuery;
      const request = requests?.[0];
      if (!request) return Response.json({ received: true, unmatched: true });
      const mapped = event.event === "refund.processed" ? "processed" : event.event === "refund.failed" ? "failed" : "processing";
      await admin.from("refund_requests").update({ status: mapped, provider_payload: event.data, updated_at: new Date().toISOString(), processed_at: mapped === "processed" ? new Date().toISOString() : null }).eq("id", request.id);
      if (mapped === "processed") {
        const { data: completed } = await admin.from("refund_requests").select("amount_kobo").eq("payment_id", payment.id).eq("status", "processed");
        const refunded = (completed || []).reduce((sum, item) => sum + Number(item.amount_kobo), 0);
        if (refunded >= Number(payment.amount_kobo)) {
          await admin.from("payments").update({ status: "refunded" }).eq("id", payment.id);
          if (payment.order_id) { await admin.from("orders").update({ status: "refunded" }).eq("id", payment.order_id); await admin.from("tickets").update({ status: "refunded" }).eq("order_id", payment.order_id); }
          if (payment.vendor_order_id) await admin.from("vendor_orders").update({ status: "refunded" }).eq("id", payment.vendor_order_id);
          if (payment.vendor_enrollment_id) await admin.from("vendor_enrollments").update({ status: "refunded" }).eq("id", payment.vendor_enrollment_id);
        }
      }
      await fetch(`${url}/functions/v1/dispatch-festival-notifications`, { method: "POST", headers: { Authorization: `Bearer ${serviceKey}`, apikey: serviceKey } });
      return Response.json({ received: true, refund_status: mapped });
    }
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
    await fetch(`${url}/functions/v1/dispatch-festival-notifications`, { method: "POST", headers: { Authorization: `Bearer ${serviceKey}`, apikey: serviceKey } });
    return Response.json({ received: true });
  } catch (_error) {
    return new Response("Webhook processing error", { status: 500 });
  }
});