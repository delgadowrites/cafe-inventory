-- =====================================================================
-- 17-service-role-grants-undo.sql  (issue #88, Package 3)
--
--   !!!  ONLY TO UNDO 17-service-role-grants.sql.  NOT run.  !!!
--   !!!  send-alerts and daily-report STOP WORKING after this.  !!!
--
--   HOW TO RUN
--   1. Supabase -> the LIVE "cafe-inventory" project -> SQL Editor.
--   2. New query. Paste this WHOLE file. Highlight nothing.
--   3. Run.
--   4. Expect no error, and a table of 4 rows (the last check at the
--      bottom): each id counter with can_use false and can_select false.
--      The editor shows only the LAST query's result: to see the other
--      check (0 rows), highlight it from "select" to ";" and Run.
--
-- Undo order for Package 3: 16-notification-jobs-undo.sql -> this file
-- -> 15-notifications-undo.sql. (15-undo drops the tables, and their
-- rights with them, so this file is only needed to keep the tables but
-- shut the functions out.)
--
-- To stop texts and emails without this, switch them off instead:
--   update public.notification_settings set sms_enabled = false, email_enabled = false, updated_at = now();
-- =====================================================================
--
-- What this does (the reverse of 17-service-role-grants.sql):
--   1. Takes back service_role's rights to read, add, change and delete
--      rows in the five tables.
--   2. Takes back its rights on their four id counters.
-- From here on, the functions stop with "permission denied for table
-- ...". Carlos still reads and edits the tables as owner. App users
-- notice nothing (they never had any right on them).
--
-- Running it twice: a right that's already gone stays gone, so a second
-- run changes nothing and doesn't stop with an error.

begin;

-- ---------------------------------------------------------------------
-- 1. The five tables
-- ---------------------------------------------------------------------
revoke select, insert, update, delete on table
  public.notification_recipients,
  public.notification_settings,
  public.alerts,
  public.sms_log,
  public.report_runs
from service_role;

-- ---------------------------------------------------------------------
-- 2. Their four id counters
-- ---------------------------------------------------------------------
revoke usage, select on sequence
  public.notification_recipients_id_seq,
  public.alerts_id_seq,
  public.sms_log_id_seq,
  public.report_runs_id_seq
from service_role;

commit;

-- ---------------------------------------------------------------------
-- Optional checks (run after the file)
-- ---------------------------------------------------------------------
-- Rights of service_role on the five tables: expect 0 rows.
select table_name, privilege_type
from information_schema.role_table_grants
where table_schema = 'public'
  and table_name in ('notification_recipients', 'notification_settings',
                     'alerts', 'sms_log', 'report_runs')
  and grantee = 'service_role'
  and privilege_type in ('SELECT', 'INSERT', 'UPDATE', 'DELETE');

-- Rights of service_role on the four id counters: expect 4 rows, each
-- with can_use false and can_select false.
select s.seq,
       has_sequence_privilege('service_role', 'public.' || s.seq, 'usage')  as can_use,
       has_sequence_privilege('service_role', 'public.' || s.seq, 'select') as can_select
from (values ('notification_recipients_id_seq'), ('alerts_id_seq'),
             ('sms_log_id_seq'), ('report_runs_id_seq')) as s(seq)
order by s.seq;
