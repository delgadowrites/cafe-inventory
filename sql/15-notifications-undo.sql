-- =====================================================================
-- 15-notifications-undo.sql  (issue #87, Package 3)
--
--   !!!  ONLY TO UNDO 15-notifications.sql.  NOT run.  !!!
--   !!!  RECIPIENTS, ALERTS AND LOGS ARE LOST: all five tables go.  !!!
--
-- Run 16-notification-jobs-undo.sql FIRST if 16 ran: the jobs read
-- `alerts`, and would fail every minute once it's gone.
--
-- To stop texts and emails without losing anything, don't run this:
-- switch them off instead (one line, takes effect at the next run):
--   update public.notification_settings set sms_enabled = false, email_enabled = false, updated_at = now();
--
-- If the recipients might be needed later, save them first: Table
-- Editor -> notification_recipients -> Export to CSV.
--
-- Run in the Supabase SQL Editor for the LIVE "cafe-inventory" project.
-- Staff phones notice nothing: counts and taps work the same without it.
-- =====================================================================
--
-- What this does (the reverse of 15-notifications.sql):
--   1. Drops the trigger `items_alert_on_out` on `items`. From here on,
--      an item becoming Out makes no alert.
--   2. Drops its function.
--   3. Drops the five tables, with every row in them.
--
-- Running it twice: the second run stops at "trigger items_alert_on_out
-- ... does not exist", and because the whole file is one transaction,
-- nothing changes.

begin;

-- ---------------------------------------------------------------------
-- 1 - 2. Trigger, then its function (the trigger uses the function)
-- ---------------------------------------------------------------------
drop trigger items_alert_on_out on public.items;
drop function public.items_alert_on_out();

-- ---------------------------------------------------------------------
-- 3. The five tables (sms_log before notification_recipients: it points
-- at it)
-- ---------------------------------------------------------------------
drop table public.sms_log;
drop table public.notification_recipients;
drop table public.notification_settings;
drop table public.alerts;
drop table public.report_runs;

commit;

-- ---------------------------------------------------------------------
-- Optional check (run after the file)
-- ---------------------------------------------------------------------
-- Expect all six false.
select to_regclass('public.notification_recipients') is not null       as recipients_table,
       to_regclass('public.notification_settings') is not null         as settings_table,
       to_regclass('public.alerts') is not null                        as alerts_table,
       to_regclass('public.sms_log') is not null                       as sms_log_table,
       to_regclass('public.report_runs') is not null                   as report_runs_table,
       exists (select 1 from pg_trigger
               where tgrelid = 'public.items'::regclass
                 and tgname = 'items_alert_on_out')                    as alert_trigger;
