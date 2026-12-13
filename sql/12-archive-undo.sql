-- =====================================================================
-- 12-archive-undo.sql  (issue #69, Package 2)
--
--   !!!  ONLY TO UNDO 12-archive.sql.  NOT run.  !!!
--
-- Order:
--   1. If the Package 2 staff app is live (issue #71, merged into
--      `main`): FIRST revert `main` to the commit before the Package 2
--      merge. That code asks for `active`; once the column is gone, the
--      lists would fail to load ("Couldn't load the items").
--   2. If 13-change-log.sql ran: run 13-change-log-undo.sql FIRST. Its
--      trigger reads `active` on every item change, so without the
--      column every count and tap would fail (part 0 stops with a
--      message if the trigger is still there).
--   3. Then this file, in the Supabase SQL Editor for the LIVE
--      "cafe-inventory" project.
-- Undo order for all of Package 2: 14 -> 13 -> 12 (this file) -> 11.
-- =====================================================================
--
-- What this does (the reverse of 12-archive.sql):
--   0. Stops, changing nothing, if 13's change-log trigger is still there.
--   1. Drops the `active` column from `items`.
--
-- Archived items come back: every item, archived or not, is on the
-- staff lists again (old code shows every row). If something was
-- archived because it's no longer stocked, delete or rename it by hand
-- afterwards.
--
-- Running it twice: the second run stops at "column active ... does not
-- exist", and because the whole file is one transaction, nothing
-- changes.

begin;

-- ---------------------------------------------------------------------
-- 0. Safety check: 13's trigger must be gone first
-- ---------------------------------------------------------------------
do $$
begin
  if exists (
    select 1 from pg_trigger
    where tgrelid = 'public.items'::regclass
      and tgname = 'items_log_change'
  ) then
    raise exception 'Run 13-change-log-undo.sql first: its trigger reads items.active. Nothing was changed.';
  end if;
end;
$$;

-- Before dropping: archived items that will come back on the lists.
-- (Shown in the Messages / notices of the SQL Editor.)
do $$
declare
  archived text;
begin
  select string_agg(name || ' (' || area || ')', ', ' order by area, name)
    into archived
  from public.items
  where not active;
  if archived is not null then
    raise notice 'These archived items will show on the staff lists again: %', archived;
  end if;
end;
$$;

-- ---------------------------------------------------------------------
-- 1. Drop the column
-- ---------------------------------------------------------------------
alter table public.items
  drop column active;

commit;

-- ---------------------------------------------------------------------
-- Optional check (run after the file)
-- ---------------------------------------------------------------------
-- Expect 0 rows (the column is gone).
select column_name
from information_schema.columns
where table_schema = 'public' and table_name = 'items'
  and column_name = 'active';
