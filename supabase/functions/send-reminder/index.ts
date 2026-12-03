import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};
const reply = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { status, headers: cors });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply(405, { error: "Method not allowed" });

  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const resendKey = Deno.env.get("RESEND_API_KEY");
  // Supabase secrets are entered as raw values. Be tolerant of accidental surrounding quotes/newlines.
  const rawFromEmail = Deno.env.get("RESEND_FROM_EMAIL") || "";
  const fromEmail = rawFromEmail.trim().replace(/^([\'"])(.*)\\1$/s, "$2").trim();
  const validFromEmail = /^(?:[^<>\\s]+@[^<>\\s]+|[^<>]+ <[^<>\\s]+@[^<>\\s]+>)$/.test(fromEmail);
  if (!url || !anonKey || !serviceKey || !resendKey || !fromEmail) {
    return reply(503, { error: "Reminder email is not configured. Set the Supabase and Resend function secrets first." });
  }
  if (!validFromEmail) {
    return reply(503, { error: "RESEND_FROM_EMAIL is malformed. Set it as reminders@your-verified-domain.com or GetDueEra <reminders@your-verified-domain.com> without surrounding quotes." });
  }

  if (!validFromEmail) return reply(503, { error: "RESEND_FROM_EMAIL format is invalid. Set it without quotes, e.g. GetDueEra <reminders@your-verified-domain.com>." });

  const authHeader = req.headers.get("Authorization") || "";
  const token = authHeader.replace(/^Bearer\s+/i, "");
  if (!token) return reply(401, { error: "Sign in to send a reminder." });

  const authClient = createClient(url, anonKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: userData, error: authError } = await authClient.auth.getUser(token);
  if (authError || !userData.user) return reply(401, { error: "Your session is invalid or expired. Please sign in again." });

  let invoiceId: string;
  try {
    const body = await req.json();
    invoiceId = String(body?.invoice_id || "");
  } catch {
    return reply(400, { error: "A valid invoice_id is required." });
  }
  if (!/^[0-9a-f-]{36}$/i.test(invoiceId)) return reply(400, { error: "Invalid invoice id." });

  const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: invoice, error: invoiceError } = await admin.from("invoices")
    .select("id,user_id,client_id,invoice_number,amount,amount_paid,currency,due_date,status")
    .eq("id", invoiceId).maybeSingle();
  if (invoiceError) {
    console.error("Invoice query failed", { code: invoiceError.code, message: invoiceError.message, details: invoiceError.details, hint: invoiceError.hint });
    return reply(500, { error: `Could not load invoice (${invoiceError.code || "database error"}). Please retry; support can use the matching Edge Function log.` });
  }
  if (!invoice || invoice.user_id !== userData.user.id) return reply(404, { error: "Invoice not found in your account." });
  if (["paid", "cancelled"].includes(invoice.status)) return reply(400, { error: "This invoice is already paid or cancelled." });

  const { data: client, error: clientError } = await admin.from("clients")
    .select("id,user_id,name,email").eq("id", invoice.client_id).maybeSingle();
  if (clientError || !client || client.user_id !== userData.user.id) return reply(500, { error: "Could not load the invoice client." });
  if (!client.email) return reply(400, { error: "Add an email address to this client before sending a reminder." });

  const balance = Math.max(0, Number(invoice.amount) - Number(invoice.amount_paid));
  const dueDate = new Date(invoice.due_date + "T00:00:00Z");
  const today = new Date();
  const daysLate = Math.floor((Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), today.getUTCDate()) - dueDate.getTime()) / 86400000);
  const currency = invoice.currency || "INR";
  const amount = new Intl.NumberFormat("en-IN", { style: "currency", currency, maximumFractionDigits: 2 }).format(balance);
  const dueText = daysLate > 0 ? `was due ${daysLate} day${daysLate === 1 ? "" : "s"} ago` : daysLate === 0 ? "is due today" : `is due on ${invoice.due_date}`;
  const subject = `Payment reminder: ${invoice.invoice_number}`;
  const text = `Hi ${client.name},\n\nThis is a friendly reminder that invoice ${invoice.invoice_number} for ${amount} ${dueText}.\n\nCould you please let me know when we can expect payment?\n\nThank you.`;
  const escapeHtml = (value: string) => value.replace(/[&<>"']/g, (ch) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[ch]!));
  const html = `<p>Hi ${escapeHtml(client.name)},</p><p>This is a friendly reminder that invoice <strong>${escapeHtml(invoice.invoice_number)}</strong> for <strong>${escapeHtml(amount)}</strong> ${escapeHtml(dueText)}.</p><p>Could you please let me know when we can expect payment?</p><p>Thank you.</p><p><small>Sent using GetDueEra · Reply to this email to contact your client.</small></p>`;

  const emailResponse = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: { "Authorization": `Bearer ${resendKey}`, "Content-Type": "application/json" },
    body: JSON.stringify({ from: fromEmail, to: [client.email], reply_to: "getdueera.xkultek@gmail.com", subject, text, html }),
  });
  const emailResult = await emailResponse.json().catch(() => ({}));
  if (!emailResponse.ok) {
    console.error("Resend failed", emailResponse.status, emailResult);
    return reply(502, { error: "The email provider could not send the reminder. Check the verified sender and Resend configuration." });
  }

  const reminderDate = new Date().toISOString().slice(0, 10);
  const { error: deliveryLogError } = await admin.from("reminder_delivery_log").upsert({
    user_id: userData.user.id, invoice_id: invoice.id, reminder_date: reminderDate, status: "sent",
    provider_message_id: emailResult?.id || null, sent_at: new Date().toISOString(), error_message: null,
  }, { onConflict: "invoice_id,reminder_date" });
  if (deliveryLogError) console.error("Reminder sent but delivery log failed", deliveryLogError.message);
  const { error: logError } = await admin.from("activity_events").insert({
    user_id: userData.user.id,
    invoice_id: invoice.id,
    event_type: "reminder_sent",
    details: { invoice_number: invoice.invoice_number, client_name: client.name, amount: balance, currency, message: "Email reminder sent" },
  });
  if (logError) console.error("Reminder sent but activity log failed", logError.message);
  return reply(200, { sent: true, message: "Reminder email sent." });
});
