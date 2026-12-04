import { createClient } from "npm:@supabase/supabase-js@2";
const corsHeaders = {
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Vary": "Origin"
};
function cors(origin: string | null) {
  const allowed = origin && (/^https:\/\/(?:[a-z0-9-]+\.)?getdueera\.vercel\.app$/i.test(origin) || /^http:\/\/localhost(?::\d+)?$/i.test(origin));
  return { ...corsHeaders, "Access-Control-Allow-Origin": allowed ? origin! : "https://getdueera.vercel.app" };
}
function json(data: unknown, status = 200, origin: string | null = null) {
  return new Response(JSON.stringify(data), { status, headers: { ...cors(origin), "Content-Type": "application/json" } });
}
function secretKey() {
  const map = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (map) { try { const parsed = JSON.parse(map); if (parsed.default) return parsed.default; } catch {} }
  return Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
}
function publishableKey() {
  const map = Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
  if (map) { try { const parsed = JSON.parse(map); if (parsed.default) return parsed.default; } catch {} }
  return Deno.env.get("SUPABASE_ANON_KEY") || secretKey();
}
const plans: Record<string, Record<string, { amount: number; label: string }>> = {
  starter: { INR: { amount: 49900, label: "Starter" }, USD: { amount: 4900, label: "Starter" }, EUR: { amount: 4900, label: "Starter" } },
  pro: { INR: { amount: 99900, label: "Pro" }, USD: { amount: 9900, label: "Pro" }, EUR: { amount: 9900, label: "Pro" } },
  business: { INR: { amount: 199900, label: "Business" }, USD: { amount: 19900, label: "Business" }, EUR: { amount: 19900, label: "Business" } }
};
Deno.serve(async (req) => {
  const origin = req.headers.get("Origin");
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors(origin) });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405, origin);
  try {
    const url = Deno.env.get("SUPABASE_URL") || "";
    const adminKey = secretKey();
    const keyId = Deno.env.get("RAZORPAY_KEY_ID") || "";
    const keySecret = Deno.env.get("RAZORPAY_KEY_SECRET") || "";
    if (!url || !adminKey || !keyId || !keySecret) return json({ error: "Checkout is not configured. Please contact GetDueEra support." }, 503, origin);
    const bearer = req.headers.get("Authorization") || "";
    const token = bearer.replace(/^Bearer\s+/i, "");
    if (!token) return json({ error: "Please sign in before purchasing a plan." }, 401, origin);
    const userClient = createClient(url, publishableKey(), { auth: { persistSession: false }, global: { headers: { Authorization: `Bearer ${token}` } } });
    const { data: userData, error: userError } = await userClient.auth.getUser(token);
    if (userError || !userData.user) return json({ error: "Your session expired. Please sign in again." }, 401, origin);
    const body = await req.json().catch(() => ({}));
    const plan = String(body.plan || "").toLowerCase();
    const currency = String(body.currency || "INR").toUpperCase();\n    const selected = plans[plan]?.[currency];
    if (!selected) return json({ error: "Choose a valid plan and billing currency (INR, USD or EUR)." }, 400, origin);
    const admin = createClient(url, adminKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const receipt = crypto.randomUUID().replaceAll("-", "").slice(0, 32);
    const razor = await fetch("https://api.razorpay.com/v1/orders", {
      method: "POST",
      headers: { Authorization: "Basic " + btoa(keyId + ":" + keySecret), "Content-Type": "application/json" },
      body: JSON.stringify({ amount: selected.amount, currency, receipt, notes: { user_id: userData.user.id, plan } })
    });
    const order = await razor.json().catch(() => ({}));
    if (!razor.ok || !order.id) {
      console.error("Razorpay order creation failed", razor.status, order?.error?.code || "provider_error");
      return json({ error: "Razorpay could not create the order. Please try again or contact support." }, 502, origin);
    }
    const { error: saveError } = await admin.from("razorpay_orders").insert({
      user_id: userData.user.id, plan_key: plan, amount_paise: selected.amount,
      currency: "INR", razorpay_order_id: order.id, status: "created"
    });
    if (saveError) {
      console.error("Could not save Razorpay order", saveError.code || "database_error");
      return json({ error: "The payment order could not be saved. Please retry before paying." }, 500, origin);
    }
    return json({ key_id: keyId, order_id: order.id, amount: selected.amount, currency, plan, plan_name: selected.label }, 200, origin);
  } catch (error) {
    console.error("create-razorpay-order failed", error instanceof Error ? error.message : "unknown");
    return json({ error: "Unable to start checkout. Please try again." }, 500, origin);
  }
});
