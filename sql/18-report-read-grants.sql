-- HOW TO RUN
--   1. Paste from the first line of this file down to and including
--      "commit;". Click Run once.
--   2. Expect: "Success. No rows returned".
--   3. If Supabase warns about RLS: won't happen (no table is created;
--      RLS on items and counts stays as it is).
--   4. Checks after commit; : run each one ALONE (the editor only shows
--      the last result). Expect:
--        the has_table_privilege check: one row, items true, counts true.
-- =====================================================================
-- 18-report-read-grants.sql  (issue #89, Package 3)
--
--   Already ran on the live project (Carlos). Kept here so a rebuild
--   gets the same rights. Running it again changes nothing.
--
-- Run AFTER 17-service-role-grants.sql, BEFORE the daily-report
-- function (#89) is used. Staff see no change.
-- =====================================================================
--
-- What this does:
-- The daily-report function reads `items` (what's Out or Low) and
-- `counts` (was a walk saved in the last 12 hours?) as the
-- `service_role` (SUPABASE_SERVICE_ROLE_KEY). That role skips Row Level
-- Security, but it still needs the plain right to read each table, and
-- no earlier file gives it (17 covers only the five notification
-- tables). Without this file, the email stops with "permission denied
-- for table items".
--   1. service_role may READ items and counts. Nothing else: it can't
--      add, change or delete a row in either table.
-- App users (`anon`, `authenticated`) keep exactly the rights they had.
-- send-alerts doesn't read either table, so it's not affected.
--
-- Running it twice: a grant that's already there is simply kept, so a
-- second run changes nothing and doesn't stop with an error.
--
-- To undo it: 18-report-read-grants-undo.sql (the email then stops
-- working until this file runs again).

begin;

-- ---------------------------------------------------------------------
-- 1. Read-only on items and counts
-- ---------------------------------------------------------------------
grant select on table
  public.items,
  public.counts
to service_role;

commit;

-- ---------------------------------------------------------------------
-- Check (run ALONE after the file): expect one row, items true,
-- counts true.
-- ---------------------------------------------------------------------
select has_table_privilege('service_role', 'public.items',  'select') as items,
       has_table_privilege('service_role', 'public.counts', 'select') as counts;
