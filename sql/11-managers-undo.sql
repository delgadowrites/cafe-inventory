-- =====================================================================
-- 11-managers-undo.sql  (issue #69, Package 2)
--
--   !!!  ONLY TO UNDO 11-managers.sql.  NOT run.  !!!
--
-- Order:
--   1. If 14-manager-rules.sql ran: run 14-manager-rules-undo.sql FIRST.
--      Its rules use is_manager(), so this file can't remove it while
--      they exist (part 0 stops with a message if they do).
--   2. Then this file, in the Supabase SQL Editor for the LIVE
--      "cafe-inventory" project.
-- Undo order for all of Package 2: 14 -> 13 -> 12 -> 11 (this file last).
-- =====================================================================
--
-- What this does (the reverse of 11-managers.sql):
--   0. Stops, changing nothing, if 14's manager rules are still there.
--   1. Drops the policy "Managers can read managers".
--   2. Drops the function is_manager().
--   3. Drops the `managers` table. The manager accounts in
--      Authentication stay, but are no longer managers. To add them back
--      later, run 11 again and the insert from its header.
--
-- Staff phones notice nothing: they never use any of this.
--
-- Running it twice: the second run stops at "relation public.managers
-- does not exist", and because the whole file is one transaction,
-- nothing changes.

begin;

-- ---------------------------------------------------------------------
-- 0. Safety check: 14's rules must be gone first
-- ---------------------------------------------------------------------
do $$
begin
  if exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'items'
      and policyname in ('Managers can add items', 'Managers can update items')
  ) then
    raise exception 'Run 14-manager-rules-undo.sql first: its rules use is_manager(). Nothing was changed.';
  end if;
end;
$$;

-- ---------------------------------------------------------------------
-- 1 - 3. Policy, function, table (in that order: the policy uses the
-- function, the function reads the table)
-- ---------------------------------------------------------------------
drop policy "Managers can read managers" on public.managers;
drop function public.is_manager();
drop table public.managers;

commit;

-- ---------------------------------------------------------------------
-- Optional check (run after the file)
-- ---------------------------------------------------------------------
-- Expect: managers_table = false, is_manager_function = false.
select to_regclass('public.managers') is not null                as managers_table,
       to_regprocedure('public.is_manager()') is not null        as is_manager_function;
