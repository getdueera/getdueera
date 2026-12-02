-- Run once after deploying send-scheduled-reminders and setting Resend secrets.
-- IMPORTANT: replace the placeholder with the Supabase service-role key locally.
-- Do not commit a populated copy of this file or share the key in chat.

select vault.create_secret('https://akiehcasvyexukxkyqgf.supabase.co', 'getdueera_project_url');
select vault.create_secret('YOUR_SUPABASE_SERVICE_ROLE_KEY', 'getdueera_service_role_key');

do $gde$
begin
  perform cron.unschedule(jobid) from cron.job where jobname='getdueera-scheduled-reminders';
  perform cron.schedule(
    'getdueera-scheduled-reminders',
    '30 2 * * *',
    $job$
      select net.http_post(
        url := (select decrypted_secret from vault.decrypted_secrets where name='getdueera_project_url') || '/functions/v1/send-scheduled-reminders',
        headers := jsonb_build_object(
          'Content-Type','application/json',
          'Authorization','Bearer ' || (select decrypted_secret from vault.decrypted_secrets where name='getdueera_service_role_key')
        ),
        body := '{}'::jsonb
      );
    $job$
  );
end;
$gde$;
