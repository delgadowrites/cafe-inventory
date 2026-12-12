-- =====================================================================
-- 13-change-log.sql  (issue #69, Package 2)
-- Run once in the Supabase SQL Editor for the LIVE "cafe-inventory"
-- project, AFTER 12-archive.sql and BEFORE any Package 2 code goes
-- live. Safe to run while the phones run today's code: staff see no
-- change. Then run 13-check.sql (all PASS).
-- =====================================================================
--
-- What this does:
-- Keeps a quiet log of every change to the item list: who added,
-- changed, archived or restored which item, when, and what it looked
-- like before and after. Only Carlos reads it (Table Editor, or the SQL
-- Editor). Nobody using the app can read, add, change or delete a row.
--   1. Creates the `item_changes` table.
--   2. Permissions: none at all for app users.
--   3. A helper that picks the eight "manager fields" out of an item.
--   4. A trigger on `items` that adds one row to `item_changes` for each
--      new item, and for each change to one of the eight fields.
--
-- The eight manager fields (what managers may change, from issue #70):
--   name, area, category, sort_order, unit, low_at, tracking, active
-- Staff counts and taps change only `quantity`, `status` and
-- `updated_at` (through `counts`, from 08), so they are NEVER logged:
-- the log stays a list of item-list changes, not of counts. The count
-- history is `counts`.
--
-- What goes in each row:
--   action      'add'      a new item
--               'archive'  active switched from true to false
--               'restore'  active switched from false to true
--               'edit'     any other change to the eight fields
--   before      the eight fields before the change (empty for 'add')
--   after       the eight fields after the change
--   changed_by  the manager's account (Authentication -> Users). EMPTY
--               when Carlos changes an item himself in the Table Editor
--               or SQL Editor: nobody is signed in there.
--   changed_at  when
--
-- Running it twice: the second run stops at "relation item_changes
-- already exists", and because the whole file runs as one transaction
-- (begin ... commit), nothing changes.
--
-- To undo it: 13-change-log-undo.sql (the log is lost).

begin;

-- ---------------------------------------------------------------------
-- 1. The `item_changes` table
-- ---------------------------------------------------------------------
create table public.item_changes (
  -- Running number, made up by the database.
  id         bigint      generated always as identity primary key,
  -- Which item. If Carlos deletes an item (as owner, e.g. a test item),
  -- its log rows go with it (cascade). The app can't delete items.
  item_id    uuid        not null references public.items(id) on delete cascade,
  -- Who: the manager's account. Empty for a change in the SQL Editor.
  changed_by uuid,
  -- When.
  changed_at timestamptz not null default now(),
  -- What kind of change (see the header).
  action     text        not null
             check (action in ('add', 'edit', 'archive', 'restore')),
  -- The eight manager fields before (empty for 'add') and after.
  before     jsonb,
  after      jsonb       not null
);

-- Makes "the changes to one item, in time order" fast.
create index item_changes_item_id_changed_at_idx
  on public.item_changes (item_id, changed_at);

-- ---------------------------------------------------------------------
-- 2. Permissions: none for app users
-- ---------------------------------------------------------------------
-- Supabase may give `anon` and `authenticated` every privilege on a new
-- table and its id counter; take them all away and give nothing back.
-- Row Level Security on with no policies: even with a right, no row
-- could be seen or added. The trigger in part 4 still writes rows (it
-- runs with the owner's rights), and Carlos reads them as owner.
revoke all on table public.item_changes from anon, authenticated;
revoke all on sequence public.item_changes_id_seq from anon, authenticated;

alter table public.item_changes enable row level security;

-- ---------------------------------------------------------------------
-- 3. Helper: the eight manager fields of an item, as one JSON object
-- ---------------------------------------------------------------------
-- Used for both `before` and `after`, so the two always have the same
-- keys, e.g.
--   {"name": "Whole Milk", "area": "foh", "category": "Milks",
--    "sort_order": 10, "unit": "gallon", "low_at": 2,
--    "tracking": "count", "active": true}
-- `immutable`: same item in, same answer out. Not for app users.
create function public.item_manager_fields(i public.items)
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select jsonb_build_object(
    'name',       i.name,
    'area',       i.area,
    'category',   i.category,
    'sort_order', i.sort_order,
    'unit',       i.unit,
    'low_at',     i.low_at,
    'tracking',   i.tracking,
    'active',     i.active
  );
$$;

revoke execute on function public.item_manager_fields(public.items) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 4. The trigger: one log row per added item or manager-field change
-- ---------------------------------------------------------------------
-- Runs AFTER the item is saved, so it only logs what really happened
-- (a refused save logs nothing).
--
-- `security definer`: runs with the rights of the file's owner (Carlos),
-- so it can write to `item_changes`, which app users can't touch.
-- `set search_path = ''` (as in 02, 08 and 11): every name is written in
-- full, so nothing else can be swapped in.
--
-- auth.uid() still gives the manager who made the change: it reads the
-- signed-in user from the request, not from the role the function runs
-- as. In the SQL Editor nobody is signed in, so it's empty.
create function public.items_log_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  change_action text;
  before_fields jsonb;
begin
  if tg_op = 'INSERT' then
    -- A new item.
    change_action := 'add';
    before_fields := null;
  else
    -- An update. If none of the eight fields changed, log nothing: this
    -- is a staff count or tap (quantity, status, updated_at only), or a
    -- save that changed nothing. `is not distinct from` treats two
    -- empty values as equal (e.g. no unit before and after).
    if (new.name, new.area, new.category, new.sort_order,
        new.unit, new.low_at, new.tracking, new.active)
       is not distinct from
       (old.name, old.area, old.category, old.sort_order,
        old.unit, old.low_at, old.tracking, old.active) then
      return null;
    end if;

    change_action := case
      when old.active and not new.active then 'archive'
      when not old.active and new.active then 'restore'
      else 'edit'
    end;
    before_fields := public.item_manager_fields(old);
  end if;

  insert into public.item_changes (item_id, changed_by, changed_at, action, before, after)
  values (new.id, auth.uid(), now(), change_action, before_fields,
          public.item_manager_fields(new));

  return null;  -- the return value of an AFTER trigger is ignored
end;
$$;

revoke execute on function public.items_log_change() from public, anon, authenticated;

create trigger items_log_change
  after insert or update on public.items
  for each row
  execute function public.items_log_change();

commit;

-- ---------------------------------------------------------------------
-- Optional checks (run after the file)
-- ---------------------------------------------------------------------
-- The log: expect 0 rows (nothing has changed since the file ran).
select count(*) as log_rows from public.item_changes;

-- Rights on `item_changes` for app users: expect 0 rows.
select grantee, privilege_type
from information_schema.role_table_grants
where table_schema = 'public' and table_name = 'item_changes'
  and grantee in ('anon', 'authenticated');

-- Policies on `item_changes`: expect 0 rows (none on purpose).
select policyname from pg_policies
where schemaname = 'public' and tablename = 'item_changes';

-- Triggers on items: expect items_log_change (AFTER INSERT OR UPDATE),
-- plus the two from 08 (items_set_updated_at,
-- items_tracking_or_low_at_changed).
select t.tgname as trigger_name, pg_get_triggerdef(t.oid) as definition
from pg_trigger t
where t.tgrelid = 'public.items'::regclass
  and not t.tgisinternal
order by 1;
