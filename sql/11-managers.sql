-- =====================================================================
-- 11-managers.sql  (issue #69, Package 2)
-- Run once in the Supabase SQL Editor for the LIVE "cafe-inventory"
-- project, BEFORE any Package 2 code goes live. Safe to run while the
-- phones run today's code: staff see no change.
-- =====================================================================
--
-- What Package 2 changes:
-- Colin and JT get a manager page (manage.html) where they add items and
-- change them themselves, instead of texting Carlos. Managers sign in
-- with an email and a password. Staff phones stay anonymous, as now.
--
-- What this file does:
--   1. Creates the `managers` table: one row per manager account.
--   2. Permissions on `managers`: signed-in users may read it (and then
--      only see rows if they are a manager, part 4); nobody using the
--      app can add, change or remove a row. Carlos does that here.
--   3. Creates the function `is_manager()`: true when the signed-in user
--      has a row in `managers`. The manager page asks it after sign-in,
--      and 14-manager-rules.sql uses it in its rules.
--   4. The read policy: managers can read the `managers` table.
--
-- Adding a manager (after this file has run):
--   a. Supabase -> Authentication -> Users -> Add user -> Create new user:
--      their email and a password, "Auto Confirm User" on.
--   b. Then, in the SQL Editor, with their email and first name:
--
--        insert into public.managers (user_id, name) select id, 'Colin' from auth.users where email = 'name@example.com';
--
--      "INSERT 0 1" means it worked. "INSERT 0 0" means no account has
--      that email: check the spelling in Authentication.
-- Removing a manager: delete their row in `managers` (Table Editor).
-- Deleting the account in Authentication removes the row too.
--
-- Running it twice: the second run stops at "relation managers already
-- exists", and because the whole file runs as one transaction
-- (begin ... commit), nothing else in it runs either. No changes.
--
-- To undo it: 11-managers-undo.sql.
--
-- Run order for Package 2 (see README, "Package 2: managers"):
--   11-managers.sql               this file
--   12-archive.sql                the `active` switch on items
--   13-change-log.sql             the `item_changes` log
--   13-check.sql                  tests; changes nothing, all PASS
--   (after the last shift of a day)
--   10-lock-down-quantities.sql   from Package 5, if not run yet
--   14-manager-rules.sql          what managers may change (issue #70)
--   14-check.sql                  tests; changes nothing, all PASS
--   (merge package-2 into main at launch)

begin;

-- ---------------------------------------------------------------------
-- 1. The `managers` table
-- ---------------------------------------------------------------------
create table public.managers (
  -- The manager's account (Authentication -> Users). Deleting the
  -- account deletes this row too (cascade), so no row points at nothing.
  user_id  uuid        primary key references auth.users(id) on delete cascade,
  -- First name, shown on the manager page: "Signed in as Colin".
  name     text        not null,
  -- When the row was added.
  added_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 2. Permissions on `managers`
-- ---------------------------------------------------------------------
-- Same pattern as `items` and `counts`: start from nothing, then give
-- exactly what the app needs. Supabase may give `anon` and
-- `authenticated` every privilege on a new table; `revoke all` removes
-- them.
revoke all on table public.managers from anon, authenticated;

-- Read only. Which rows a user sees is decided by the policy in part 4.
-- No insert, update or delete: managers are added and removed here, in
-- the SQL Editor (the owner role isn't limited by these rights).
grant select on table public.managers to authenticated;

alter table public.managers enable row level security;

-- ---------------------------------------------------------------------
-- 3. The function `is_manager()`
-- ---------------------------------------------------------------------
-- True when the signed-in user has a row in `managers`, false otherwise
-- (also false for a staff phone, and in the SQL Editor, where nobody is
-- signed in).
--
-- `security definer`: runs with the rights of the file's owner (Carlos),
-- so it can look in `managers` without going through the policy below.
-- That matters: the policy itself calls is_manager(), and without this
-- the function would ask the policy, which asks the function, and so
-- on. `set search_path = ''` (as in 02 and 08) means every name is
-- written in full, so nothing else can be swapped in.
-- `stable`: gives the same answer for the whole of one query, so
-- Postgres may ask it once per query instead of once per row.
create function public.is_manager()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.managers
    where user_id = auth.uid()
  );
$$;

-- Only signed-in users may call it. Supabase gives new functions to
-- everyone (`public`) and to `anon` by default; take that back.
revoke execute on function public.is_manager() from public, anon;
grant execute on function public.is_manager() to authenticated;

-- ---------------------------------------------------------------------
-- 4. The read policy
-- ---------------------------------------------------------------------
-- A manager sees every row (the page shows "Signed in as Colin" from
-- it). A staff phone sees no rows at all: the table looks empty.
create policy "Managers can read managers"
  on public.managers
  for select
  to authenticated
  using (public.is_manager());

commit;

-- ---------------------------------------------------------------------
-- Optional checks (run after the file)
-- ---------------------------------------------------------------------
-- The table: expect 0 rows until a manager is added (owner sees all).
select user_id, name, added_at from public.managers;

-- Rights on `managers` for app users: expect exactly one row,
--   authenticated | SELECT
select grantee, privilege_type
from information_schema.role_table_grants
where table_schema = 'public' and table_name = 'managers'
  and grantee in ('anon', 'authenticated')
order by 1, 2;

-- Policies: expect "Managers can read managers" (SELECT, authenticated).
select policyname, cmd, roles
from pg_policies
where schemaname = 'public' and tablename = 'managers';

-- The function: expect false here (nobody is signed in in the SQL
-- Editor), and execute rights for authenticated, the owner (postgres)
-- and service_role (Supabase's server-key role, which the app never
-- uses). No anon.
select public.is_manager() as is_manager_in_sql_editor;
select grantee, privilege_type
from information_schema.routine_privileges
where routine_schema = 'public' and routine_name = 'is_manager'
order by 1;
