-- HOW TO RUN  (ONLY TO UNDO 19-notification-switches.sql. Normally NOT run.)
--   1. Paste from the first line of this file down to and including
--      "commit;". Click Run once.
--   2. Expect: "Success. No rows returned".
--   3. If Supabase warns: it may call this a "destructive operation",
--      because it drops functions and columns. That's what this file is
--      for: confirm to run it. A warning about RLS won't happen (no
--      table is created).
--   4. Checks after commit; : run each one ALONE (the editor only shows
--      the last result). Expect:
--        The check: one row, functions_left 0, columns_left 0.
-- =====================================================================
-- 19-notification-switches-undo.sql  (issue #94, Package 2)
--
-- Take the Notifications section off the manager page first (revert the
-- code from #94). Otherwise the section says it couldn't load; the rest
-- of the page keeps working.
--
-- Run it BEFORE 15-notifications-undo.sql or 11-managers-undo.sql, if
-- those are being undone too: the two functions use their tables.
-- =====================================================================
--
-- What this does (the reverse of 19-notification-switches.sql):
--   1. Drops both functions. From here on, the switches can only be
--      changed in the SQL Editor again.
--   2. Drops the four columns: who last changed each switch, and when,
--      is lost.
-- Both switches stay exactly as they are (on or off), and so does the
-- hourly limit. Texts and emails keep going out as before.
--
-- Running it twice: the second run stops at "function ... does not
-- exist", and because the whole file is one transaction, nothing
-- changes.

begin;

-- ---------------------------------------------------------------------
-- 1. The two functions
-- ---------------------------------------------------------------------
drop function public.set_notification_switch(text, boolean);
drop function public.get_notification_switches();

-- ---------------------------------------------------------------------
-- 2. The four columns
-- ---------------------------------------------------------------------
alter table public.notification_settings
  drop column sms_updated_at,
  drop column sms_updated_by,
  drop column email_updated_at,
  drop column email_updated_by;

commit;

-- ---------------------------------------------------------------------
-- Check (run ALONE after the file): expect one row, functions_left 0,
-- columns_left 0.
-- ---------------------------------------------------------------------
select (select count(*) from pg_proc
        where pronamespace = 'public'::regnamespace
          and proname in ('get_notification_switches', 'set_notification_switch')) as functions_left,
       (select count(*) from information_schema.columns
        where table_schema = 'public' and table_name = 'notification_settings'
          and column_name in ('sms_updated_at', 'sms_updated_by',
                              'email_updated_at', 'email_updated_by'))             as columns_left;
