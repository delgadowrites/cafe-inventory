-- =====================================================================
-- 16-notification-jobs.sql  (issue #87, Package 3)
-- Run once in the Supabase SQL Editor for the LIVE "cafe-inventory"
-- project, AFTER:
--   * 15-notifications.sql (and 15-check.sql all PASS),
--   * the send-alerts (#88) and daily-report (#89) functions are
--     deployed, with their secrets set (CRON_SECRET among them),
--   * the two Vault secrets below exist.
-- Staff see no change. Texts and emails still go out only once their
-- switches in `notification_settings` are on.
-- =====================================================================
--
-- What this does:
-- Adds two scheduled jobs (pg_cron) that call the functions over the web
-- (pg_net):
--   1. Turns on the pg_cron and pg_net extensions if they aren't on yet
--      (Supabase supports both; same as Database -> Extensions).
--   2. Stops with a message if 15 didn't run, a Vault secret is missing,
--      or a job with either name already exists.
--   3. Job `send-alerts-every-minute` (every minute): calls send-alerts,
--      but ONLY when an alert has been pending for more than 60 seconds.
--      Waiting a minute groups the Outs of one walk into one text, and
--      when nothing is pending, the function isn't called at all.
--   4. Job `daily-report-hourly` (every hour at :30): calls daily-report.
--      The function itself checks the New York time and only sends at
--      6:30 am and 2:30 pm (so daylight saving needs nothing here: the
--      job's clock is UTC, the function's is New York).
--
-- First, the two Vault secrets (Carlos, once, in the SQL Editor; values
-- never go in this repo). The project URL is Settings -> API ->
-- Project URL (https://<project-ref>.supabase.co, no slash at the end).
-- The cron secret is any long random text, the SAME value as the
-- functions' CRON_SECRET secret:
--
--   select vault.create_secret('https://<project-ref>.supabase.co', 'project_url');
--   select vault.create_secret('<same value as CRON_SECRET>', 'cron_secret');
--
-- Each call sends the cron secret in the `x-cron-secret` header; the
-- functions answer 401 to anything without it. The functions are
-- deployed with --no-verify-jwt, so no other key is sent.
--
-- The jobs read both secrets at every run, so changing a secret later
-- (vault.update_secret) needs no change here.
--
-- What each call did: Database -> Cron (job runs), or in the SQL Editor
--   select * from cron.job_run_details order by start_time desc limit 20;
-- and the functions' answers:
--   select id, status_code, content, created from net._http_response order by created desc limit 20;
--
-- Running it twice: the second run stops at "job send-alerts-every-minute
-- already exists" (step 2), and because the whole file runs as one
-- transaction (begin ... commit), nothing changes. (pg_cron itself would
-- quietly replace a job with the same name; step 2 makes it stop.)
--
-- To undo it: 16-notification-jobs-undo.sql (stops both jobs; the
-- extensions and Vault secrets stay).

begin;

-- ---------------------------------------------------------------------
-- 1. Extensions (nothing happens if they're already on)
-- ---------------------------------------------------------------------
-- The schemas are the ones Supabase's docs use for each.
create extension if not exists pg_cron with schema pg_catalog;
create extension if not exists pg_net  with schema extensions;

-- ---------------------------------------------------------------------
-- 2. Stop early if something is missing or already there
-- ---------------------------------------------------------------------
do $$
begin
  if to_regclass('public.alerts') is null then
    raise exception 'table public.alerts does not exist: run 15-notifications.sql first. Nothing was changed.';
  end if;

  if not exists (select 1 from vault.decrypted_secrets where name = 'project_url') then
    raise exception 'Vault secret project_url is missing: see the header. Nothing was changed.';
  end if;
  if not exists (select 1 from vault.decrypted_secrets where name = 'cron_secret') then
    raise exception 'Vault secret cron_secret is missing: see the header. Nothing was changed.';
  end if;

  if exists (select 1 from cron.job where jobname = 'send-alerts-every-minute') then
    raise exception 'job send-alerts-every-minute already exists. Nothing was changed.';
  end if;
  if exists (select 1 from cron.job where jobname = 'daily-report-hourly') then
    raise exception 'job daily-report-hourly already exists. Nothing was changed.';
  end if;
end;
$$;

-- ---------------------------------------------------------------------
-- 3. Every minute: send alerts, only when one has waited 60 seconds
-- ---------------------------------------------------------------------
-- `select ... where exists (...)`: the call is made only when the
-- condition is true. With no pending alert older than a minute, the
-- select returns nothing and no call is made (the job's run still shows
-- in the cron history as succeeded, with 0 rows).
--
-- net.http_post doesn't wait for the answer: it queues the call, and
-- pg_net sends it right after. The body '{}' is a normal run (test mode
-- is only ever sent by hand, see #88).
select cron.schedule(
  'send-alerts-every-minute',
  '* * * * *',
  $cmd$
  select net.http_post(
    url     := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url')
               || '/functions/v1/send-alerts',
    headers := jsonb_build_object(
                 'Content-Type',  'application/json',
                 'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'cron_secret')),
    body    := '{}'::jsonb
  )
  where exists (
    select 1 from public.alerts
    where status = 'pending'
      and created_at < now() - interval '60 seconds'
  );
  $cmd$
);

-- ---------------------------------------------------------------------
-- 4. Every hour at :30: the daily report (sends only at 6:30 / 2:30 NY)
-- ---------------------------------------------------------------------
-- Called every hour because pg_cron's clock is UTC and New York moves an
-- hour twice a year. The function answers "not a report time" the other
-- 22 hours, and never sends the same slot twice (`report_runs`).
select cron.schedule(
  'daily-report-hourly',
  '30 * * * *',
  $cmd$
  select net.http_post(
    url     := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url')
               || '/functions/v1/daily-report',
    headers := jsonb_build_object(
                 'Content-Type',  'application/json',
                 'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'cron_secret')),
    body    := '{}'::jsonb
  );
  $cmd$
);

commit;

-- ---------------------------------------------------------------------
-- Optional checks (run after the file)
-- ---------------------------------------------------------------------
-- The two jobs: expect 2 rows, both active, with these schedules:
--   daily-report-hourly        30 * * * *
--   send-alerts-every-minute   * * * * *
select jobid, jobname, schedule, active
from cron.job
where jobname in ('send-alerts-every-minute', 'daily-report-hourly')
order by jobname;

-- The last runs (after a few minutes): expect status 'succeeded'.
select j.jobname, d.status, d.return_message, d.start_time
from cron.job_run_details d
join cron.job j using (jobid)
where j.jobname in ('send-alerts-every-minute', 'daily-report-hourly')
order by d.start_time desc
limit 10;
