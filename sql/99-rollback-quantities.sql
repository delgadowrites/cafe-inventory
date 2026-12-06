-- =====================================================================
-- 99-rollback-quantities.sql  (issue #51, Package 5)
--
--   !!!  ONLY IF ROLLING BACK THE PACKAGE 5 LAUNCH.  !!!
--   !!!  NOT run. Never run it unless Carlos decides to undo Package 5.
--
-- Order:
--   1. FIRST revert `main` to the commit before the Package 5 merge
--      (the "Package 5 launch" pull request). GitHub Pages puts the old
--      code live in about a minute.
--   2. THEN run this file in the Supabase SQL Editor for the LIVE
--      "cafe-inventory" project, but ONLY IF 10-lock-down-quantities.sql
--      already ran. If 10 never ran, the old code's right to save is
--      still there: skip this file.
--   3. Check both links (kitchen, and ?area=foh): a tap saves and the
--      time shows "just now".
-- Between steps 1 and 2 (only if 10 ran), old-code taps show "Didn't
-- save, tap again"; run this file right after the revert.
-- =====================================================================
--
-- What this does (the reverse of 10-lock-down-quantities.sql):
--   1. Gives signed-in users back the right to update the `status`
--      column of `items` (as in 02-update-status.sql).
--   2. Recreates the policy "Signed-in users can update status" (as in
--      02).
--
-- What it leaves alone, on purpose:
--   * The new columns on `items` (quantity, unit, low_at, tracking) and
--     the `counts` table with its history and triggers. The old code
--     ignores them, and the history is kept for a second try.
--   * The time rule from 08 (`updated_at` refreshes when `status` is
--     saved). An old-code tap sets `status`, so it still gets the
--     current time, even to the same status.
--
-- Running it twice does no harm: granting a right that's already there
-- does nothing, and the policy is dropped (if there) and created again.

begin;

-- ---------------------------------------------------------------------
-- 1. Signed-in users may update the `status` column again
-- ---------------------------------------------------------------------
grant update (status) on table public.items to authenticated;

-- ---------------------------------------------------------------------
-- 2. The update policy from 02, exactly as it was
-- ---------------------------------------------------------------------
drop policy if exists "Signed-in users can update status" on public.items;
create policy "Signed-in users can update status"
  on public.items
  for update
  to authenticated
  using (true)
  with check (true);

commit;

-- ---------------------------------------------------------------------
-- Optional checks (run after the file)
-- ---------------------------------------------------------------------
-- Rights on `items` for app users: expect exactly two rows,
--   authenticated | SELECT | (whole table)
--   authenticated | UPDATE | status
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

-- Policies on items: expect the read policy (SELECT) and
-- "Signed-in users can update status" (UPDATE).
select policyname, cmd, roles
from pg_policies
where schemaname = 'public' and tablename = 'items';
