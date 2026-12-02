import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const reply = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return reply(405, { error: "Method not allowed" });
  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const resendKey = Deno.env.get("RESEND_API_KEY");
  const fromEmail = Deno.env.get("RESEND_FROM_EMAIL");
  if (!url || !serviceKey || !resendKey || !fromEmail) return reply(503, { error: "Reminder service secrets are not configured." });
  // This function is invoked only by the trusted Supabase Cron job using the
  // service-role JWT stored in Vault. It is not a public browser endpoint.
  if (req.headers.get("Authorization") !== `Bearer ${serviceKey}`) return reply(401, { error: "Unauthorized scheduler." });

  const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: prefs, error: prefsError } = await admin.from("reminder_preferences")
    .select("user_id,days_before_due,repeat_every_days").eq("enabled", true);
  if (prefsError) return reply(500, { error: "Could not load reminder preferences." });

  const today = new Date();
  const todayKey = today.toISOString().slice(0, 10);
  const todayUtc = Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), today.getUTCDate());
  let sent = 0, skipped = 0, failed = 0;
  for (const preference of prefs || []) {
    const horizon = new Date(todayUtc + Number(preference.days_before_due) * 86400000).toISOString().slice(0, 10);
    const { data: invoices, error: invoiceError } = await admin.from("invoices")
      .select("id,user_id,client_id,invoice_number,amount,amount_paid,currency,due_date,status")
      .eq("user_id", preference.user_id).in("status", ["open", "partial"])
      .lte("due_date", horizon);
    if (invoiceError) { failed++; continue; }
    for (const invoice of invoices || []) {
      const dueDate = new Date(invoice.due_date + "T00:00:00Z");
      const overdueDays = Math.floor((todayUtc - dueDate.getTime()) / 86400000);
      const shouldSend = overdueDays === -preference.days_before_due || overdueDays === 0 ||
        (overdueDays > 0 && overdueDays % preference.repeat_every_days === 0);
      if (!shouldSend) { skipped++; continue; }

      const { data: existing } = await admin.from("reminder_delivery_log").select("id,status")
        .eq("invoice_id", invoice.id).eq("reminder_date", todayKey).maybeSingle();
      if (existing?.status === "sent") { skipped++; continue; }
      const { data: client } = await admin.from("clients").select("name,email,user_id")
        .eq("id", invoice.client_id).maybeSingle();
      if (!client || client.user_id !== preference.user_id || !client.email) { failed++; continue; }

      let logId = existing?.id;
      if (logId) {
        await admin.from("reminder_delivery_log").update({ status: "pending", error_message: null }).eq("id", logId);
      } else {
        const { data: log, error: logError } = await admin.from("reminder_delivery_log")
          .insert({ user_id: preference.user_id, invoice_id: invoice.id, reminder_date: todayKey, status: "pending" })
          .select("id").single();
        if (logError) { skipped++; continue; }
        logId = log.id;
      }

      const balance = Math.max(0, Number(invoice.amount) - Number(invoice.amount_paid));
      const currency = invoice.currency || "INR";
      const amount = new Intl.NumberFormat("en-IN", { style: "currency", currency, maximumFractionDigits: 2 }).format(balance);
      const dueText = overdueDays > 0 ? `was due ${overdueDays} days ago` : overdueDays === 0 ? "is due today" : `is due on ${invoice.due_date}`;
      const subject = `Payment reminder: ${invoice.invoice_number}`;
      const text = `Hi ${client.name},\n\nA friendly reminder that invoice ${invoice.invoice_number} for ${amount} ${dueText}.\n\nCould you please let me know when we can expect payment?\n\nThank you.`;
      const esc = (s: string) => s.replace(/[&<>"']/g, ch => ({ "&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;" }[ch]!));
      const response = await fetch("https://api.resend.com/emails", {
        method: "POST", headers: { "Authorization": `Bearer ${resendKey}`, "Content-Type": "application/json" },
        body: JSON.stringify({ from: fromEmail, to: [client.email], reply_to: "getdueera.xkultek@gmail.com", subject, text,
          html: `<p>Hi ${esc(client.name)},</p><p>A friendly reminder that invoice <strong>${esc(invoice.invoice_number)}</strong> for <strong>${esc(amount)}</strong> ${esc(dueText)}.</p><p>Could you please let me know when we can expect payment?</p><p>Thank you.</p>` }),
      });
      const result = await response.json().catch(() => ({}));
      if (!response.ok) {
        await admin.from("reminder_delivery_log").update({ status: "failed", error_message: "Provider send failed" }).eq("id", logId);
        failed++; continue;
      }
      await admin.from("reminder_delivery_log").update({ status: "sent", provider_message_id: result?.id || null, sent_at: new Date().toISOString(), error_message: null }).eq("id", logId);
      await admin.from("activity_events").insert({ user_id: preference.user_id, invoice_id: invoice.id, event_type: "reminder_sent",
        details: { invoice_number: invoice.invoice_number, client_name: client.name, amount: balance, currency, message: "Scheduled reminder email sent" } });
      sent++;
    }
  }
  return reply(200, { sent, skipped, failed, date: todayKey });
});
