-- The send-reminder Edge Function uses service_role to read invoices and clients,
-- then records provider delivery and activity. Grant only the permissions it needs.
GRANT SELECT ON TABLE public.invoices TO service_role;
GRANT SELECT ON TABLE public.clients TO service_role;
GRANT SELECT, INSERT, UPDATE ON TABLE public.reminder_delivery_log TO service_role;
GRANT INSERT ON TABLE public.activity_events TO service_role;
