-- HOW TO RUN
--   1. Paste from the first line of this file down to and including
--      "commit;". Click Run once.
--   2. Expect: "Success. No rows returned".
--   3. If Supabase warns about RLS: won't happen (no table is created;
--      RLS on notification_settings stays on, as 15 left it).
--   4. Checks after commit; : run each one ALONE (the editor only shows
--      the last result). Expect:
--        Check 1 (columns): 4 rows, all is_nullable YES.
--        Check 2 (who may call the functions): 2 rows, each with
--          authenticated true, anon false.
--        Check 3 (app users' rights on the table): 0 rows.
--      Then run 19-check.sql (all PASS).
-- =====================================================================
-- 19-notification-switches.sql  (issue #94, Package 2)
-- Run once in the Supabase SQL Editor for the LIVE "cafe-inventory"
-- project, AFTER 11-managers.sql and 15-notifications.sql, and BEFORE
-- the new manage.html / manage.js go live. Safe to run while the phones
-- are in use: staff see no change, and neither switch is flipped.
-- =====================================================================
--
-- What this does:
-- Lets managers turn text alerts and the report emails on and off from
-- the manager page. Until now, the two switches in
-- `notification_settings` (from 15) could only be changed here, in the
-- SQL Editor.
--   0. Safety check: stops, changing nothing, if 11 or 15 is missing.
--   1. Four new columns on `notification_settings`: when each switch was
--      last changed on the manager page, and by which manager.
--   2. The function `get_notification_switches()`: reads both switches.
--   3. The function `set_notification_switch('sms' or 'email', on)`:
--      changes one of them.
--   4. Who may call them: signed-in users, and both functions refuse
--      anyone who isn't a manager.
--
-- The table itself stays closed: app users still have no right on it at
-- all (15), managers included. The two functions are the only way in,
-- and they never show or change the hourly limit (`sms_hourly_cap`).
--
-- Changing a switch in the SQL Editor still works. To keep "Last
-- changed" on the manager page right, set its time and empty its "by":
--   update public.notification_settings set sms_enabled = false, sms_updated_at = now(), sms_updated_by = null, updated_at = now();
--   update public.notification_settings set email_enabled = false, email_updated_at = now(), email_updated_by = null, updated_at = now();
--
-- Running it twice: the second run stops at "column sms_updated_at ...
-- already exists", and because the whole file runs as one transaction
-- (begin ... commit), nothing changes.
--
-- To undo it: 19-notification-switches-undo.sql.

begin;

-- ---------------------------------------------------------------------
-- 0. Safety check: 11 and 15 must have run
-- ---------------------------------------------------------------------
do $$
begin
  if to_regprocedure('public.is_manager()') is null
     or to_regclass('public.notification_settings') is null then
    raise exception 'Run sql/11 and sql/15 first. Nothing was changed.';
  end if;
end;
$$;

-- ---------------------------------------------------------------------
-- 1. When each switch was last changed, and by whom
-- ---------------------------------------------------------------------
-- All four start empty: "never changed on the manager page".
-- The "by" columns hold the manager's account id (Authentication ->
-- Users). An empty "by" next to a time = changed in the SQL Editor.
-- They don't point at auth.users on purpose: deleting an account must
-- never be refused because it once flipped a switch.
alter table public.notification_settings
  add column sms_updated_at   timestamptz,
  add column sms_updated_by   uuid,
  add column email_updated_at timestamptz,
  add column email_updated_by uuid;

-- ---------------------------------------------------------------------
-- 2. Reading the switches: `get_notification_switches()`
-- ---------------------------------------------------------------------
-- Returns one row: both switches, and for each when it was last changed
-- and the manager's first name. The name is empty when the "by" is
-- empty, or when that account isn't a manager any more.
--
-- `security definer`: runs with the rights of the file's owner (Carlos),
-- so it can read a table app users can't. That's why it checks
-- is_manager() itself, first. `set search_path = ''`: every name is
-- written in full, so nothing else can be swapped in.
-- `stable`: it only reads.
create function public.get_notification_switches()
returns table (
  sms_enabled           boolean,
  email_enabled         boolean,
  sms_updated_at        timestamptz,
  sms_updated_by_name   text,
  email_updated_at      timestamptz,
  email_updated_by_name text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not coalesce(public.is_manager(), false) then
    raise exception 'managers only'
      using errcode = '42501';  -- the same code as "permission denied"
  end if;

  -- The short names (s., sms_by., email_by.) are needed: the function's
  -- result columns are called the same as the table's.
  return query
    select s.sms_enabled,
           s.email_enabled,
           s.sms_updated_at,
           sms_by.name,
           s.email_updated_at,
           email_by.name
    from public.notification_settings s
    left join public.managers sms_by   on sms_by.user_id   = s.sms_updated_by
    left join public.managers email_by on email_by.user_id = s.email_updated_by
    where s.id = 1;
end;
$$;

-- ---------------------------------------------------------------------
-- 3. Changing a switch: `set_notification_switch(switch, on)`
-- ---------------------------------------------------------------------
-- p_switch: 'sms' (text alerts) or 'email' (the 6:30 / 2:30 emails).
-- p_on:     true = on, false = off.
-- Changes only that switch, its time and its "by" (plus the row's own
-- `updated_at`, from 15). The other switch and the hourly limit stay as
-- they are. Returns the same row as get_notification_switches(), read
-- after the change.
--
-- auth.uid() still gives the signed-in manager inside a security
-- definer function: it reads the request, not the role.
create function public.set_notification_switch(p_switch text, p_on boolean)
returns table (
  sms_enabled           boolean,
  email_enabled         boolean,
  sms_updated_at        timestamptz,
  sms_updated_by_name   text,
  email_updated_at      timestamptz,
  email_updated_by_name text
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not coalesce(public.is_manager(), false) then
    raise exception 'managers only'
      using errcode = '42501';
  end if;

  if p_switch is null or p_switch not in ('sms', 'email') then
    raise exception 'unknown switch: % (use sms or email)', coalesce(p_switch, 'empty');
  end if;
  if p_on is null then
    raise exception 'say on (true) or off (false)';
  end if;

  if p_switch = 'sms' then
    update public.notification_settings s
    set sms_enabled    = p_on,
        sms_updated_at = now(),
        sms_updated_by = auth.uid(),
        updated_at     = now()
    where s.id = 1;
  else
    update public.notification_settings s
    set email_enabled    = p_on,
        email_updated_at = now(),
        email_updated_by = auth.uid(),
        updated_at       = now()
    where s.id = 1;
  end if;

  return query select * from public.get_notification_switches();
end;
$$;

-- ---------------------------------------------------------------------
-- 4. Who may call them
-- ---------------------------------------------------------------------
-- Only signed-in users (and both refuse anyone who isn't a manager).
-- Supabase gives new functions to everyone (`public`) and to `anon` by
-- default; take that back.
revoke execute on function public.get_notification_switches() from public, anon;
grant execute on function public.get_notification_switches() to authenticated;

revoke execute on function public.set_notification_switch(text, boolean) from public, anon;
grant execute on function public.set_notification_switch(text, boolean) to authenticated;

commit;

-- ---------------------------------------------------------------------
-- Checks (run each one ALONE, after the file)
-- ---------------------------------------------------------------------
-- Check 1. The new columns: expect 4 rows, all is_nullable YES:
--   email_updated_at, email_updated_by, sms_updated_at, sms_updated_by.
select column_name, data_type, is_nullable
from information_schema.columns
where table_schema = 'public' and table_name = 'notification_settings'
  and column_name in ('sms_updated_at', 'sms_updated_by',
                      'email_updated_at', 'email_updated_by')
order by column_name;

-- Check 2. Who may call the functions: expect 2 rows, each with
-- authenticated true and anon false.
select p.proname as function_name,
       has_function_privilege('authenticated', p.oid, 'execute') as authenticated,
       has_function_privilege('anon', p.oid, 'execute')          as anon
from pg_proc p
where p.pronamespace = 'public'::regnamespace
  and p.proname in ('get_notification_switches', 'set_notification_switch')
order by 1;

-- Check 3. App users' rights on the table: expect 0 rows.
select grantee, privilege_type
from information_schema.role_table_grants
where table_schema = 'public' and table_name = 'notification_settings'
  and grantee in ('anon', 'authenticated');
