-- =====================================================================
-- 14-manager-rules.sql  (issue #70, Package 2)
-- Run once in the Supabase SQL Editor for the LIVE "cafe-inventory"
-- project, AFTER 10-lock-down-quantities.sql, 11, 12 and 13, and BEFORE
-- the Package 2 code goes live. Then run 14-check.sql (all PASS).
-- =====================================================================
--
-- What this does:
-- Lets managers (the accounts in `managers`, from 11) add items and
-- change them from the manager page. Staff phones still only read
-- items and add counts. Nobody deletes an item from the app: managers
-- archive it instead (`active`, from 12).
--   0. Safety check: stops, changing nothing, if 10, 11 or 12 is missing.
--   1. Rights on `items` for signed-in users: add an item (seven
--      columns), change the eight manager fields. Never delete, never
--      `status`, `quantity` or `updated_at`.
--   2. Two rules (policies) that limit those rights to managers.
--   3. The function `move_item()`: Move up / Move down on the manager
--      page.
--
-- Why 10 must run first:
-- Before 10, the old policy "Signed-in users can update status" from 02
-- is still there, and it allows an update by ANY signed-in user. Postgres
-- allows an update when any one policy allows it, so the update rights
-- in part 1 would then work for staff phones too, not only managers.
-- After 10, staff phones can read `items` and add `counts` rows, and
-- nothing else; this file keeps it that way.
--
-- The rights and the rules work together:
--   * The rights (part 1) say WHICH COLUMNS a signed-in user may send.
--     They're the same for staff and managers: Postgres can't give
--     rights per row.
--   * The rules (part 2) say WHO may use them: only a manager. For a
--     staff phone, an update finds no rows ("0 rows changed") and an
--     insert is refused.
--   * `status`, `quantity` and `updated_at` are in no right at all: for
--     everyone, they only change through a new `counts` row (08).
--
-- What a new item gets (the table's defaults): status 'good', no
-- quantity, active true, updated_at now. A new counted item shows "Not
-- counted yet" on the staff app until someone counts it.
--
-- Changes managers make still run the triggers from 08: switching an
-- item to Tapped clears its count, and a new Low line works out Out /
-- Low / Good again from the count, without changing the time. Every add
-- and change is logged in `item_changes` (13) with the manager's id.
--
-- Running it twice: the second run stops at "policy ... already exists"
-- (part 2), and because the whole file runs as one transaction
-- (begin ... commit), nothing changes.
--
-- To undo it: 14-manager-rules-undo.sql. It doesn't undo 10 (that one's
-- undo is 99-rollback-quantities.sql).

begin;

-- ---------------------------------------------------------------------
-- 0. Safety check: 10, 11 and 12 must have run
-- ---------------------------------------------------------------------
do $$
begin
  if exists (
       select 1 from pg_policies
       where schemaname = 'public' and tablename = 'items'
         and policyname = 'Signed-in users can update status')
     or has_column_privilege('authenticated', 'public.items', 'status', 'UPDATE') then
    raise exception 'Run sql/10-lock-down-quantities.sql first (after the last shift of the day). Nothing was changed.';
  end if;

  if to_regprocedure('public.is_manager()') is null
     or not exists (
       select 1 from information_schema.columns
       where table_schema = 'public' and table_name = 'items'
         and column_name = 'active') then
    raise exception 'Run sql/11 and sql/12 first. Nothing was changed.';
  end if;
end;
$$;

-- ---------------------------------------------------------------------
-- 1. Rights on `items` for signed-in users
-- ---------------------------------------------------------------------
-- Add an item, sending only these seven columns. id, status, quantity,
-- active and updated_at take the table's defaults.
grant insert (name, area, category, sort_order, unit, low_at, tracking)
  on table public.items to authenticated;

-- Change the eight manager fields: the seven above, plus `active`
-- (archive / restore). Nothing else.
grant update (name, area, category, sort_order, unit, low_at, tracking, active)
  on table public.items to authenticated;

-- No delete: archive instead, so the count history stays. (Read rights
-- are unchanged: "Signed-in users can read items" from 00.)

-- ---------------------------------------------------------------------
-- 2. The rules: only managers may use those rights
-- ---------------------------------------------------------------------
-- A new item is accepted only from a manager.
create policy "Managers can add items"
  on public.items
  for insert
  to authenticated
  with check (public.is_manager());

-- Only a manager's update finds any rows (using), and the changed row
-- must still be saved by a manager (with check).
create policy "Managers can update items"
  on public.items
  for update
  to authenticated
  using (public.is_manager())
  with check (public.is_manager());

-- ---------------------------------------------------------------------
-- 3. Move up / Move down: `move_item(item, 'up' or 'down')`
-- ---------------------------------------------------------------------
-- Swaps an item with the nearest ACTIVE item above it ('up') or below it
-- ('down') in the same list (`area`) and category, by swapping their
-- `sort_order` numbers in one statement. Archived items are skipped, and
-- keep their number, so a restored item comes back where it was.
--
-- Returns the item's new `sort_order`, or empty (null) when it's
-- already first ('up') or last ('down'): then nothing changes.
--
-- "Above" and "below" use the same order as the lists: `sort_order`,
-- then `id`. If two items in a category ever share a `sort_order` (only
-- possible by hand, in the Table Editor), swapping equal numbers would
-- change nothing, so the function first renumbers that category in steps
-- of 10, in its current order, starting from its first number. The
-- category stays in the same place on the list, and each renumbered
-- item gets an 'edit' row in `item_changes`.
--
-- Each move adds two 'edit' rows to `item_changes`, one per item, with
-- the manager's id: auth.uid() still gives the signed-in user inside a
-- security definer function (it reads the request, not the role).
--
-- `security definer`: runs with the owner's rights, so it can change
-- `sort_order` on both rows in one go. That's why it checks
-- is_manager() itself, first. `set search_path = ''`: every name is
-- written in full.
create function public.move_item(p_item_id uuid, p_direction text)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  me         public.items%rowtype;
  other_id   uuid;
  other_sort integer;
begin
  if not coalesce(public.is_manager(), false) then
    raise exception 'only a manager can move items'
      using errcode = '42501';  -- the same code as "permission denied"
  end if;

  if p_direction is null or p_direction not in ('up', 'down') then
    raise exception 'unknown direction: % (use up or down)', coalesce(p_direction, 'empty');
  end if;

  -- The item, locked until the move is saved (two managers moving at
  -- once take turns).
  select * into me from public.items where id = p_item_id for update;
  if not found then
    raise exception 'unknown item: %', p_item_id;
  end if;
  if not me.active then
    raise exception 'archived items can''t be moved: restore it first';
  end if;

  -- The nearest active item above / below, in the lists' order.
  if p_direction = 'up' then
    select id, sort_order into other_id, other_sort
    from public.items
    where area = me.area and category = me.category and active
      and (sort_order, id) < (me.sort_order, me.id)
    order by sort_order desc, id desc
    limit 1
    for update;
  else
    select id, sort_order into other_id, other_sort
    from public.items
    where area = me.area and category = me.category and active
      and (sort_order, id) > (me.sort_order, me.id)
    order by sort_order, id
    limit 1
    for update;
  end if;

  -- Already first or last: nothing to do.
  if other_id is null then
    return null;
  end if;

  -- A tie (see above): renumber the category, then read both numbers
  -- again.
  if other_sort = me.sort_order then
    update public.items i
    set sort_order = r.new_sort
    from (
      select id,
             min(sort_order) over () + 10 * (row_number() over (order by sort_order, id) - 1) as new_sort
      from public.items
      where area = me.area and category = me.category
    ) r
    where i.id = r.id and i.sort_order <> r.new_sort;

    select sort_order into me.sort_order from public.items where id = me.id;
    select sort_order into other_sort    from public.items where id = other_id;
  end if;

  -- The swap, in one statement.
  update public.items
  set sort_order = case when id = me.id then other_sort else me.sort_order end
  where id in (me.id, other_id);

  return other_sort;
end;
$$;

-- Only signed-in users may call it (and it refuses anyone who isn't a
-- manager). Supabase gives new functions to everyone (`public`) and to
-- `anon` by default; take that back.
revoke execute on function public.move_item(uuid, text) from public, anon;
grant execute on function public.move_item(uuid, text) to authenticated;

commit;

-- ---------------------------------------------------------------------
-- Optional checks (run after the file)
-- ---------------------------------------------------------------------
-- Rights on `items` for app users. Expect exactly these 16 rows:
--   authenticated | INSERT | area, category, low_at, name, sort_order,
--                            tracking, unit                  (7 rows)
--   authenticated | SELECT | (whole table)                    (1 row)
--   authenticated | UPDATE | active, area, category, low_at, name,
--                            sort_order, tracking, unit      (8 rows)
-- No anon, no DELETE, and nothing on status, quantity or updated_at.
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

-- Policies on items: expect three,
--   Managers can add items          | INSERT
--   Signed-in users can read items  | SELECT
--   Managers can update items       | UPDATE
select policyname, cmd, roles
from pg_policies
where schemaname = 'public' and tablename = 'items'
order by cmd;

-- The function: expect execute rights for authenticated, the owner
-- (postgres) and service_role (Supabase's server-key role, which the
-- app never uses). No anon.
select grantee, privilege_type
from information_schema.routine_privileges
where routine_schema = 'public' and routine_name = 'move_item'
order by 1;
