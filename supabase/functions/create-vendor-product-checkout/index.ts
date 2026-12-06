import { createClient } from "npm:@supabase/supabase-js@2";

// Hard development lock: do not remove until the owner explicitly authorizes activation.
const ACTIVATION_HOLD = true;

const cors = {
  "Access-Control-Allow-Origin": Deno.env.get("APP_ORIGIN") ?? "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  if (ACTIVATION_HOLD || Deno.env.get("FESTIVAL_CHECKOUTS_ENABLED") !== "true") return json({ error: "festival_activation_on_hold" }, 423);
  try {
    const authHeader = req.headers.get("Authorization");
    if (!authHeader?.startsWith("Bearer ")) return json({ error: "sign_in_required" }, 401);
    const url = Deno.env.get("SUPABASE_URL")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const paystackSecret = Deno.env.get("PAYSTACK_SECRET_KEY");
    if (!paystackSecret) return json({ error: "payments_not_configured" }, 503);

    const userClient = createClient(url, anonKey, { global: { headers: { Authorization: authHeader } } });
    const { data: { user }, error: authError } = await userClient.auth.getUser();
    if (authError || !user?.email) return json({ error: "valid_account_required" }, 401);

    const body = await req.json();
    const vendorId = body?.vendor_id;
    const items = body?.items;
    const promoCode = typeof body?.promo_code === "string" ? body.promo_code.trim().toUpperCase().slice(0,32) : null;
    if (typeof vendorId !== "string" || !Array.isArray(items) || items.length < 1 || items.length > 20) {
      return json({ error: "invalid_cart" }, 400);
    }
    for (const item of items) {
      if (typeof item?.product_id !== "string" || !Number.isInteger(item?.quantity) || item.quantity < 1 || item.quantity > 100) {
        return json({ error: "invalid_cart_item" }, 400);
      }
    }

    const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: reserved, error: reserveError } = await admin.rpc("create_vendor_product_order", {
      p_user_id: user.id, p_vendor_id: vendorId, p_items: items, p_promo_code: promoCode,
    });
    if (reserveError) return json({ error: reserveError.message.replace(/^.*?: /, "") }, 409);
    const order = Array.isArray(reserved) ? reserved[0] : reserved;
    if (!order?.order_id || !Number.isInteger(Number(order.total_kobo)) || Number(order.total_kobo) < 1) {
      return json({ error: "order_reservation_failed" }, 500);
    }

    const reference = `APF-SHOP-${crypto.randomUUID().replaceAll("-", "").toUpperCase()}`;
    const callbackUrl = Deno.env.get("PAYSTACK_CALLBACK_URL") ?? Deno.env.get("APP_URL") ?? "https://demtaiwo1-eng.github.io/amalaandpalmwinefestival.github.io/";
    const response = await fetch("https://api.paystack.co/transaction/initialize", {
      method: "POST",
      headers: { Authorization: `Bearer ${paystackSecret}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        email: user.email, amount: Number(order.total_kobo), currency: "NGN", reference, callback_url: callbackUrl,
        metadata: { vendor_order_id: order.order_id, vendor_id: vendorId, user_id: user.id, festival: "Amala & Palmwine Festival", order_type: "vendor_product" },
      }),
    });
    const paystack = await response.json();
    if (!response.ok || !paystack.status || !paystack.data?.authorization_url) {
      await admin.rpc("cancel_vendor_product_order", { p_order_id: order.order_id });
      return json({ error: "payment_initialization_failed", detail: paystack.message ?? "Paystack did not initialize payment" }, 502);
    }

    const { error: paymentError } = await admin.from("payments").insert({
      vendor_order_id: order.order_id, user_id: user.id, provider: "paystack", provider_reference: reference,
      status: "pending", amount_kobo: Number(order.total_kobo), currency: "NGN",
      authorization_url: paystack.data.authorization_url,
    });
    if (paymentError) {
      await admin.rpc("cancel_vendor_product_order", { p_order_id: order.order_id });
      return json({ error: "payment_record_failed" }, 500);
    }
    return json({ order_id: order.order_id, reference, authorization_url: paystack.data.authorization_url, amount_kobo: Number(order.total_kobo), subtotal_kobo: Number(order.subtotal_kobo ?? order.total_kobo), discount_kobo: Number(order.discount_kobo ?? 0), promo_code: promoCode });
  } catch (error) {
    return json({ error: error instanceof Error ? error.message : "unexpected_error" }, 500);
  }
});
