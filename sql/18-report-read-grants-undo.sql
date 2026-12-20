-- HOW TO RUN
--   1. Paste from the first line of this file down to and including
--      "commit;". Click Run once.
--   2. Expect: "Success. No rows returned".
--   3. If Supabase warns about RLS: won't happen (no table is created;
--      RLS on items and counts stays as it is).
--   4. Checks after commit; : run each one ALONE (the editor only shows
--      the last result). Expect:
--        the has_table_privilege check: one row, items false, counts false.
-- =====================================================================
-- 18-report-read-grants-undo.sql  (issue #89, Package 3)
--
--   !!!  ONLY TO UNDO 18-report-read-grants.sql.  NOT run.  !!!
--   !!!  The daily-report email STOPS WORKING after this.  !!!
--
-- Undo order for Package 3: 16-notification-jobs-undo.sql -> this file
-- -> 15-notifications-undo.sql. (17's rights go with 15-undo, which
-- drops their tables. These are on items and counts, which 15-undo
-- doesn't drop, so this file is needed to take them back.)
--
-- To stop the emails without this, switch them off instead:
--   update public.notification_settings set email_enabled = false, updated_at = now();
-- =====================================================================
--
-- What this does (the reverse of 18-report-read-grants.sql):
--   1. Takes back service_role's right to read items and counts.
-- From here on, daily-report stops with "permission denied for table
-- items". send-alerts doesn't read either table, so it keeps working.
-- Staff, managers and Carlos notice nothing.
--
-- Running it twice: a right that's already gone stays gone, so a second
-- run changes nothing and doesn't stop with an error.

begin;

-- ---------------------------------------------------------------------
-- 1. Take back read on items and counts
-- ---------------------------------------------------------------------
revoke select on table
  public.items,
  public.counts
from service_role;

commit;

-- ---------------------------------------------------------------------
-- Check (run ALONE after the file): expect one row, items false,
-- counts false.
-- ---------------------------------------------------------------------
select has_table_privilege('service_role', 'public.items',  'select') as items,
       has_table_privilege('service_role', 'public.counts', 'select') as counts;
