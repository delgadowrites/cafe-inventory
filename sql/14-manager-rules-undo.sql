-- =====================================================================
-- 14-manager-rules-undo.sql  (issue #70, Package 2)
--
--   !!!  ONLY TO UNDO 14-manager-rules.sql.  NOT run.  !!!
--
-- Run in the Supabase SQL Editor for the LIVE "cafe-inventory" project.
-- Undo order for all of Package 2: 14 (this file, first) -> 13 -> 12 -> 11.
-- If the Package 2 code is live, revert `main` first, or the manager
-- page will show "This account can't make changes" on every save.
-- =====================================================================
--
-- What this does (the reverse of 14-manager-rules.sql):
--   1. Drops the rules "Managers can add items" and "Managers can update
--      items".
--   2. Drops the function move_item().
--   3. Takes back the insert and update rights on `items` from signed-in
--      users.
-- Afterwards, nobody using the app can add or change an item: staff
-- phones read `items` and add `counts` rows, as after 10. Items added or
-- changed by managers stay as they are, and so does the log.
--
-- What it leaves alone, on purpose:
-- 10-lock-down-quantities.sql. Staff phones save through `counts`, so
-- they don't need the old `update (status)` right back. If staff saves
-- fail, the undo for 10 is 99-rollback-quantities.sql (read its header).
--
-- Running it twice: the second run stops at "policy ... does not exist",
-- and because the whole file is one transaction, nothing changes.

begin;

-- ---------------------------------------------------------------------
-- 1. The two rules
-- ---------------------------------------------------------------------
drop policy "Managers can add items"    on public.items;
drop policy "Managers can update items" on public.items;

-- ---------------------------------------------------------------------
-- 2. Move up / Move down
-- ---------------------------------------------------------------------
drop function public.move_item(uuid, text);

-- ---------------------------------------------------------------------
-- 3. The rights from 14
-- ---------------------------------------------------------------------
revoke insert (name, area, category, sort_order, unit, low_at, tracking)
  on table public.items from authenticated;
revoke update (name, area, category, sort_order, unit, low_at, tracking, active)
  on table public.items from authenticated;

commit;

-- ---------------------------------------------------------------------
-- Optional checks (run after the file)
-- ---------------------------------------------------------------------
-- Rights on `items` for app users: expect exactly ONE row,
--   authenticated | SELECT | (whole table)
select grantee, privilege_type, '(whole table)' as on_what
from information_schema.role_table_grants
where table_schema = 'public' and table_name = 'items'
  and grantee in ('anon', 'authenticated')
union all
select grantee, privilege_type, column_name
from information_schema.column_privileges
where table_schema = 'public' and table_name = 'items'
  and grantee in ('anon', 'authenticated')
  and privilege_type <> 'SELECT'
order by 1, 2, 3;

-- Policies on items: expect only "Signed-in users can read items".
select policyname, cmd, roles
from pg_policies
where schemaname = 'public' and tablename = 'items';
