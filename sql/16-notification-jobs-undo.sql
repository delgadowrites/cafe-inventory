-- =====================================================================
-- 16-notification-jobs-undo.sql  (issue #87, Package 3)
--
--   !!!  ONLY TO UNDO 16-notification-jobs.sql.  NOT run.  !!!
--
-- Run in the Supabase SQL Editor for the LIVE "cafe-inventory" project.
-- Undo order for Package 3: this file -> 15-notifications-undo.sql
-- (only if the tables must go).
--
-- To stop texts and emails quickly, first switch them off (takes effect
-- at the next run, within a minute):
--   update public.notification_settings set sms_enabled = false, email_enabled = false, updated_at = now();
-- =====================================================================
--
-- What this does (the reverse of 16-notification-jobs.sql):
--   Stops and removes the two jobs. From here on, the functions are
--   never called on a schedule. New Outs still add pending alerts (the
--   trigger from 15 stays), but nothing sends them.
--
-- What stays: the pg_cron and pg_net extensions (other things may use
-- them; Database -> Extensions to turn them off) and the two Vault
-- secrets (delete them on the dashboard's Vault page if they're no
-- longer needed).
--
-- Running it twice: the second run stops at "could not find valid entry
-- for job", and because the whole file is one transaction, nothing
-- changes.

begin;

select cron.unschedule('send-alerts-every-minute');
select cron.unschedule('daily-report-hourly');

commit;

-- ---------------------------------------------------------------------
-- Optional check (run after the file)
-- ---------------------------------------------------------------------
-- Expect 0 rows.
select jobname from cron.job
where jobname in ('send-alerts-every-minute', 'daily-report-hourly');
