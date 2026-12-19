-- =====================================================================
-- 17-service-role-grants.sql  (issue #88, Package 3)
--
--   HOW TO RUN
--   1. Supabase -> the LIVE "cafe-inventory" project -> SQL Editor.
--   2. New query. Paste this WHOLE file. Highlight nothing.
--   3. Run.
--   4. Expect no error, and a table of 4 rows (the last check at the
--      bottom): each id counter with can_use true and can_select true.
--      The editor shows only the LAST query's result: to see the other
--      check (20 rows), highlight it from "select" to ";" and Run.
--
--   Already ran on the live project (Carlos). Kept here so a
--   rebuild gets the same rights. Running it again changes nothing.
--
-- Run AFTER 15-notifications.sql, BEFORE the send-alerts (#88) and
-- daily-report (#89) functions are used. Staff see no change.
-- =====================================================================
--
-- What this does:
-- The two functions read and write the five tables from 15 as the
-- `service_role` (SUPABASE_SERVICE_ROLE_KEY). That role skips Row Level
-- Security, but it still needs the plain rights on each table, and 15
-- doesn't give them (it only takes rights away from app users). Without
-- this file, the functions stop with "permission denied for table ...".
--   1. service_role may read, add, change and delete rows in the five
--      tables.
--   2. service_role may use their four id counters (`alerts`, `sms_log`,
--      `report_runs` and `notification_recipients` each make up their
--      own id; `notification_settings` has none, its id is always 1).
-- App users (`anon`, `authenticated`) get nothing: they still can't
-- touch any of the five tables.
--
-- Running it twice: a grant that's already there is simply kept, so a
-- second run changes nothing and doesn't stop with an error (unlike
-- 15 and 16).
--
-- To undo it: 17-service-role-grants-undo.sql (the functions then stop
-- working until this file runs again).

begin;

-- ---------------------------------------------------------------------
-- 1. The five tables
-- ---------------------------------------------------------------------
grant select, insert, update, delete on table
  public.notification_recipients,
  public.notification_settings,
  public.alerts,
  public.sms_log,
  public.report_runs
to service_role;

-- ---------------------------------------------------------------------
-- 2. Their four id counters
-- ---------------------------------------------------------------------
grant usage, select on sequence
  public.notification_recipients_id_seq,
  public.alerts_id_seq,
  public.sms_log_id_seq,
  public.report_runs_id_seq
to service_role;

commit;

-- ---------------------------------------------------------------------
-- Optional checks (run after the file)
-- ---------------------------------------------------------------------
-- Rights of service_role on the five tables: expect 20 rows (DELETE,
-- INSERT, SELECT and UPDATE for each table).
select table_name, privilege_type
from information_schema.role_table_grants
where table_schema = 'public'
  and table_name in ('notification_recipients', 'notification_settings',
                     'alerts', 'sms_log', 'report_runs')
  and grantee = 'service_role'
  and privilege_type in ('SELECT', 'INSERT', 'UPDATE', 'DELETE')
order by table_name, privilege_type;

-- Rights of service_role on the four id counters: expect 4 rows, each
-- with can_use true and can_select true.
select s.seq,
       has_sequence_privilege('service_role', 'public.' || s.seq, 'usage')  as can_use,
       has_sequence_privilege('service_role', 'public.' || s.seq, 'select') as can_select
from (values ('notification_recipients_id_seq'), ('alerts_id_seq'),
             ('sms_log_id_seq'), ('report_runs_id_seq')) as s(seq)
order by s.seq;
