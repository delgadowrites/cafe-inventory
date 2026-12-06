-- =====================================================================
-- 10-lock-down-quantities.sql  (issue #51, Package 5)
-- Run once in the Supabase SQL Editor for the LIVE "cafe-inventory"
-- project, 1-2 DAYS AFTER the Package 5 launch, and only if:
--   * every phone has the new code (each phone has opened the app since
--     launch; the new code saves through `counts`), and
--   * 1-2 days of saves went through with no problems.
-- NEVER before launch: the old code saves by changing `status` directly,
-- and this file takes that right away, so old-code taps would fail with
-- "Didn't save, tap again".
-- =====================================================================
--
-- What this does:
-- Removes the old way of saving, which 08-quantities.sql kept for the
-- old code:
--   1. Takes away the `update (status)` right on `items` from signed-in
--      users (given in 02-update-status.sql).
--   2. Drops the policy "Signed-in users can update status" (from 02).
--
-- After this, app users can READ `items` and ADD rows to `counts`, and
-- nothing else. Every save goes through `counts`, so every save is in
-- the history. The triggers from 08 still update `items` after each new
-- row (they run with the owner's rights, not the phone's).
--
-- Running it twice does no harm: revoking a right nobody has and
-- dropping a policy that's gone (`if exists`) both do nothing.
--
-- To undo it: 99-rollback-quantities.sql gives both back.

begin;

-- ---------------------------------------------------------------------
-- 1. No more direct status changes by app users
-- ---------------------------------------------------------------------
revoke update (status) on table public.items from authenticated;

-- ---------------------------------------------------------------------
-- 2. The update policy from 02 goes too
-- ---------------------------------------------------------------------
-- Without the right in part 1 it can't be used anyway; dropping it
-- leaves nothing that suggests updates are allowed.
drop policy if exists "Signed-in users can update status" on public.items;

commit;

-- ---------------------------------------------------------------------
-- Optional checks (run after the file)
-- ---------------------------------------------------------------------
-- Rights on `items` for app users: expect exactly ONE row,
--   authenticated | SELECT | (whole table)
-- (no UPDATE row any more).
select grantee, privilege_type, '(whole table)' as on_what
from information_schema.role_table_grants
where table_schema = 'public' and table_name = 'items'
  and grantee in ('anon', 'authenticated')
union all
select grantee, privilege_type, column_name
from information_schema.column_privileges
where table_schema = 'public' and table_name = 'items'
  and grantee in ('anon', 'authenticated')
  and privilege_type <> 'SELECT'  -- column SELECT just mirrors the table SELECT
order by 1, 2, 3;

-- Rights on `counts` are unchanged: expect authenticated INSERT on area,
-- item_id, quantity, status, and SELECT on the whole table.
select grantee, privilege_type, '(whole table)' as on_what
from information_schema.role_table_grants
where table_schema = 'public' and table_name = 'counts'
  and grantee in ('anon', 'authenticated')
union all
select grantee, privilege_type, column_name
from information_schema.column_privileges
where table_schema = 'public' and table_name = 'counts'
  and grantee in ('anon', 'authenticated')
  and privilege_type <> 'SELECT'
order by 1, 2, 3;

-- Policies on items: expect only "Signed-in users can read items" (SELECT).
select policyname, cmd, roles
from pg_policies
where schemaname = 'public' and tablename = 'items';
