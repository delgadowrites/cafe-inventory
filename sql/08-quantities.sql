-- =====================================================================
-- 08-quantities.sql  (issue #51, Package 5)
-- Run once in the Supabase SQL Editor for the LIVE "cafe-inventory"
-- project, BEFORE any Package 5 code goes live. Safe to run while the
-- phones still run the old code.
-- =====================================================================
--
-- What Package 5 changes:
-- Most items are now COUNTED ("3 gallons") instead of tapped Out / Low /
-- Good. The database works out the status from the count and the item's
-- Low line (`low_at`), and keeps every count and every tap as a row of
-- history in a new `counts` table. Items that can't be counted in whole
-- containers (one bulk box, one jar, one bottle at the station) stay on
-- status TAPS. Each item is one or the other (`tracking`), never both.
--
-- From Package 5 on, the app never changes `items` directly: it adds a
-- row to `counts`, and the database copies the result onto the item.
--
-- What this file does:
--   1. Adds four columns to `items`: quantity, unit, low_at, tracking.
--   2. Creates the `counts` table (one row per count or tap).
--   3. Permissions on `counts`: signed-in users can read it and add rows,
--      nothing else (no changing or deleting history).
--   4. Trigger BEFORE a new `counts` row: checks it and fills in the
--      status of a counted item, who saved it and when.
--   5. Trigger AFTER a new `counts` row: copies quantity, status and time
--      onto the item.
--   6. Trigger when `low_at` or `tracking` is changed on an item (by
--      Carlos): keeps the item's status and quantity consistent.
--   7. Time rule: `updated_at` now only refreshes when the STATUS is
--      saved, not when a name, unit, Low line, etc. is edited.
--   8. Keeps the old way of saving (update `status` directly) for now.
--
-- Why it's safe with the old app still live:
-- The old code reads only id, name, category, sort_order, status,
-- updated_at and area, and saves with `update items set status = ...`.
-- None of that changes here: the new columns are simply ignored, the old
-- update right and policy from 02 stay (part 8), and an old tap still
-- refreshes `updated_at` (part 7). Old taps are not written to `counts`;
-- history starts with the Package 5 code. Kitchen (no ?area) and FOH
-- (?area=foh) keep working exactly as before.
--
-- Running it twice: the second run stops at "column quantity already
-- exists", and because the whole file runs as one transaction
-- (begin ... commit), nothing else in it runs either. No changes.
--
-- Run order for Package 5 (see README, "Package 5: quantities"):
--   08-quantities.sql              this file
--   08-check.sql                   tests; changes nothing, all PASS
--   09-starter-units-pars.sql      units, Low lines, tracking (issue #52)
--   (merge package-5 into main at launch)
--   10-lock-down-quantities.sql    1-2 days after launch
--   99-rollback-quantities.sql     only if Package 5 has to be undone
--
-- After this file, don't type a quantity into `items` by hand in the
-- Table Editor: it wouldn't update the status or the history. Add a row
-- to `counts` instead (the app does this), or ask for a .sql file.

begin;

-- ---------------------------------------------------------------------
-- 1. New columns on `items`
-- ---------------------------------------------------------------------
-- Every existing row gets the defaults: no quantity, no unit, Low line 1,
-- and 'count'. 09-starter-units-pars.sql then sets the real unit, Low
-- line and tracking for every item.

-- The latest count, e.g. 3. Empty (null) means "not counted yet", and is
-- always empty for a tapped item. Never below 0.
alter table public.items
  add column quantity integer check (quantity >= 0);

-- The unit for 1, e.g. 'gallon' (the app adds the plural: "3 gallons").
-- Optional: empty means the app shows just the number.
alter table public.items
  add column unit text;

-- The Low line: a count from 1 up to low_at is Low, above it is Good,
-- 0 is Out. 0 means "Low never happens: 1 or more is Good".
alter table public.items
  add column low_at integer not null default 1 check (low_at >= 0);

-- 'count' = saved as a number (stepper); 'tap' = saved as Out / Low /
-- Good buttons, like v1.
alter table public.items
  add column tracking text not null default 'count'
  check (tracking in ('count', 'tap'));

-- ---------------------------------------------------------------------
-- 2. The `counts` table: one row per count or tap (the history)
-- ---------------------------------------------------------------------
-- Rows are only ever added. Nobody using the app can change or delete
-- one (part 3), so the history is a true record.
create table public.counts (
  -- Running number, made up by the database.
  id         bigint      generated always as identity primary key,
  -- Which item. An item that has history can't be deleted any more
  -- (no cascade): the history would point at nothing.
  item_id    uuid        not null references public.items(id),
  -- The number counted (counted items). Empty for a tapped item.
  quantity   integer     check (quantity >= 0),
  -- Out / Low / Good. Sent by the app for a tapped item; worked out by
  -- the database (part 4) for a counted item.
  status     text        check (status in ('out', 'low', 'good')),
  -- The list the save came from: 'kitchen' or 'foh'. A Shared item
  -- (Salt, Black Pepper, Honey) records whichever list saved it.
  area       text        not null check (area in ('kitchen', 'foh')),
  -- Who saved it (the phone's anonymous user) and when. Always set by
  -- the database (part 4), whatever the app sends.
  created_by uuid        not null default auth.uid(),
  created_at timestamptz not null default now()
);

-- Makes "the history of one item, in time order" fast (daily checks,
-- tuning-week usage).
create index counts_item_id_created_at_idx
  on public.counts (item_id, created_at);

-- ---------------------------------------------------------------------
-- 3. Permissions on `counts`
-- ---------------------------------------------------------------------
-- Same pattern as `items` (00, 01, 02, 04): start from nothing, then give
-- exactly what the app needs.
--
-- Supabase may automatically give `anon` and `authenticated` every
-- privilege on a new table and its id counter (including TRUNCATE,
-- REFERENCES and TRIGGER, the leftovers 04 removed from `items`).
-- `revoke all` removes all of them, on the table and on the counter.
revoke all on table public.counts from anon, authenticated;
revoke all on sequence public.counts_id_seq from anon, authenticated;

-- Read the history (the app reads back the saved row; daily checks).
grant select on table public.counts to authenticated;

-- Add a row, sending only these four columns. id, created_by and
-- created_at are filled in by the database. Nothing else: no update, no
-- delete. (The id counter needs no extra right: Postgres doesn't check
-- privileges on the counter behind an "identity" column when a row is
-- added.)
grant insert (item_id, quantity, status, area) on table public.counts to authenticated;

-- Row Level Security: which rows signed-in users may read and add.
alter table public.counts enable row level security;

create policy "Signed-in users can read counts"
  on public.counts
  for select
  to authenticated
  using (true);

-- A new row must be saved under the user's own id. The trigger in part 4
-- sets created_by to that id anyway, so this always holds for a
-- signed-in user; it's a second lock on the same door.
create policy "Signed-in users can add counts"
  on public.counts
  for insert
  to authenticated
  with check (created_by = auth.uid());

-- ---------------------------------------------------------------------
-- 4. Trigger BEFORE a new `counts` row: check it and fill it in
-- ---------------------------------------------------------------------
-- Runs before the row is saved. Any error here refuses the save, and the
-- message shows in the Supabase logs (and as "Didn't save" in the app).
--
-- `security definer`: runs with the rights of the file's owner (Carlos),
-- so it can read the item's tracking, Low line and area. `set
-- search_path = ''` (as in 02) means every name below is written in
-- full (public.items, auth.uid), so nothing else can be swapped in.
create or replace function public.counts_check_and_fill_in()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  item_tracking text;
  item_low_at   integer;
  item_area     text;
begin
  -- The item this row is for.
  select tracking, low_at, area
    into item_tracking, item_low_at, item_area
  from public.items
  where id = new.item_id;

  if not found then
    raise exception 'unknown item: %', new.item_id;
  end if;

  -- Area rule: a kitchen item is saved from the kitchen list, an FOH
  -- item from the FOH list, a Shared item from either.
  if item_area <> 'shared' and new.area is distinct from item_area then
    raise exception 'this item is on the % list, not %', item_area, new.area;
  end if;

  if item_tracking = 'count' then
    -- Counted item: needs a number. The status is worked out here, and
    -- anything the app sent is replaced:
    --   0             -> out
    --   1 .. low_at   -> low
    --   above low_at  -> good
    if new.quantity is null then
      raise exception 'counted item needs a quantity';
    end if;
    new.status := case
      when new.quantity = 0           then 'out'
      when new.quantity <= item_low_at then 'low'
      else                                 'good'
    end;
  else
    -- Tapped item: needs a status, and has no number.
    if new.status is null then
      raise exception 'tapped item needs a status';
    end if;
    if new.quantity is not null then
      raise exception 'tapped item has no quantity';
    end if;
  end if;

  -- Who and when: always from the database, never from the phone.
  if auth.uid() is null then
    raise exception 'only a signed-in user can save a count';
  end if;
  new.created_by := auth.uid();
  new.created_at := now();

  return new;
end;
$$;

drop trigger if exists counts_check_and_fill_in on public.counts;
create trigger counts_check_and_fill_in
  before insert on public.counts
  for each row
  execute function public.counts_check_and_fill_in();

-- ---------------------------------------------------------------------
-- 5. Trigger AFTER a new `counts` row: copy it onto the item
-- ---------------------------------------------------------------------
-- The item then shows the latest count, status and time, so the lists
-- and the Dashboard only need to read `items`. For a tapped item the
-- quantity stays empty.
--
-- `security definer` again: app users have no right to change `items`
-- after 10-lock-down-quantities.sql, but this copy must still happen.
--
-- No loop: this update sets quantity, status and updated_at. It doesn't
-- touch low_at or tracking (so part 6 doesn't run), and nothing on
-- `items` adds a row to `counts`. The time trigger (part 7) does run,
-- because status is set, but it keeps the time given here (03's rule:
-- a time that is set explicitly is kept).
create or replace function public.counts_copy_to_item()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.items
  set quantity   = new.quantity,
      status     = new.status,
      updated_at = new.created_at
  where id = new.item_id;
  return null;  -- the return value of an AFTER trigger is ignored
end;
$$;

drop trigger if exists counts_copy_to_item on public.counts;
create trigger counts_copy_to_item
  after insert on public.counts
  for each row
  execute function public.counts_copy_to_item();

-- ---------------------------------------------------------------------
-- 6. Trigger when Carlos changes an item's `tracking` or `low_at`
-- ---------------------------------------------------------------------
-- App users can't change these columns; only Carlos can (Table Editor,
-- or a .sql file like 09). The trigger keeps the item consistent:
--   * tracking changed (count <-> tap): the quantity is cleared. A newly
--     counted item shows "Not counted yet"; a newly tapped item has no
--     number. The status stays as it was until the next save.
--   * otherwise, a counted item with a count whose Low line changed: the
--     status is worked out again from the count, with the same rule as
--     part 4 (e.g. 3 left and the Low line moves to 3 -> Low).
-- Neither refreshes `updated_at` (part 7): nobody counted anything.
create or replace function public.items_tracking_or_low_at_changed()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.tracking is distinct from old.tracking then
    new.quantity := null;
  elsif new.tracking = 'count'
        and new.quantity is not null
        and new.low_at is distinct from old.low_at then
    new.status := case
      when new.quantity = 0          then 'out'
      when new.quantity <= new.low_at then 'low'
      else                                'good'
    end;
  end if;
  return new;
end;
$$;

drop trigger if exists items_tracking_or_low_at_changed on public.items;
create trigger items_tracking_or_low_at_changed
  before update of low_at, tracking on public.items
  for each row
  execute function public.items_tracking_or_low_at_changed();

-- ---------------------------------------------------------------------
-- 7. Time rule: `updated_at` refreshes only when the status is saved
-- ---------------------------------------------------------------------
-- Until now (02), the time trigger ran on EVERY update of an item. Now
-- it runs only when an update sets `status`. Result:
--   * Editing unit, low_at, tracking, name, category or sort_order no
--     longer makes an item look "just checked".
--   * An old-code tap (sets status) still refreshes the time, even to
--     the same status (the end-of-shift "still good" check).
--   * A new save goes through `counts`; part 5 sets the time itself, and
--     03's rule keeps a time that is set explicitly.
-- Same function as before (public.set_updated_at() from 03); only the
-- trigger is recreated.
drop trigger if exists items_set_updated_at on public.items;
create trigger items_set_updated_at
  before update of status on public.items
  for each row
  execute function public.set_updated_at();

-- ---------------------------------------------------------------------
-- 8. The old way of saving stays, for now
-- ---------------------------------------------------------------------
-- Nothing to run here: the `update (status)` right and the policy
-- "Signed-in users can update status" from 02 are left as they are, so
-- phones with the old code keep saving. 10-lock-down-quantities.sql
-- removes them 1-2 days after launch, once every phone has the new code.

commit;

-- ---------------------------------------------------------------------
-- Optional checks (run after the file)
-- ---------------------------------------------------------------------
-- The new columns on `items`: expect quantity (integer, yes, no default),
-- unit (text, yes), low_at (integer, no, 1), tracking (text, no, 'count').
select column_name, data_type, is_nullable, column_default
from information_schema.columns
where table_schema = 'public' and table_name = 'items'
  and column_name in ('quantity', 'unit', 'low_at', 'tracking')
order by ordinal_position;

-- Rights on `counts` for app users. Expect exactly these rows:
--   authenticated | INSERT | area
--   authenticated | INSERT | item_id
--   authenticated | INSERT | quantity
--   authenticated | INSERT | status
--   authenticated | SELECT | (whole table)
select grantee, privilege_type, '(whole table)' as on_what
from information_schema.role_table_grants
where table_schema = 'public' and table_name = 'counts'
  and grantee in ('anon', 'authenticated')
union all
select grantee, privilege_type, column_name
from information_schema.column_privileges
where table_schema = 'public' and table_name = 'counts'
  and grantee in ('anon', 'authenticated')
  and privilege_type <> 'SELECT'  -- column SELECT just mirrors the table SELECT
order by 1, 2, 3;

-- Policies: expect on counts "Signed-in users can read counts" (SELECT)
-- and "Signed-in users can add counts" (INSERT); on items the read policy
-- and "Signed-in users can update status" (UPDATE) from 02.
select tablename, policyname, cmd, roles
from pg_policies
where schemaname = 'public' and tablename in ('counts', 'items')
order by tablename, cmd;

-- Triggers: expect on counts counts_check_and_fill_in (BEFORE INSERT) and
-- counts_copy_to_item (AFTER INSERT); on items items_set_updated_at
-- (BEFORE UPDATE OF status) and items_tracking_or_low_at_changed
-- (BEFORE UPDATE OF low_at, tracking).
select c.relname as on_table, t.tgname as trigger_name,
       pg_get_triggerdef(t.oid) as definition
from pg_trigger t
join pg_class c on c.oid = t.tgrelid
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relname in ('counts', 'items')
  and not t.tgisinternal
order by 1, 2;
