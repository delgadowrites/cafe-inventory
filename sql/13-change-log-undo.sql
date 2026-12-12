-- =====================================================================
-- 13-change-log-undo.sql  (issue #69, Package 2)
--
--   !!!  ONLY TO UNDO 13-change-log.sql.  NOT run.  !!!
--   !!!  THE LOG IS LOST: every row of `item_changes` is deleted.  !!!
--
-- If the log might be needed later, save it first: Table Editor ->
-- item_changes -> Export to CSV.
--
-- Run in the Supabase SQL Editor for the LIVE "cafe-inventory" project.
-- Undo order for all of Package 2: 14 -> 13 (this file) -> 12 -> 11.
-- Staff phones notice nothing: counts and taps never used the log.
-- =====================================================================
--
-- What this does (the reverse of 13-change-log.sql):
--   1. Drops the trigger `items_log_change` on `items`. From here on,
--      item changes are no longer logged.
--   2. Drops its function and the helper `item_manager_fields()`.
--   3. Drops the `item_changes` table, with every row in it.
--
-- Running it twice: the second run stops at "trigger items_log_change
-- ... does not exist", and because the whole file is one transaction,
-- nothing changes.

begin;

-- ---------------------------------------------------------------------
-- 1 - 3. Trigger, functions, table (in that order: the trigger uses the
-- function, the function uses the helper and writes to the table)
-- ---------------------------------------------------------------------
drop trigger items_log_change on public.items;
drop function public.items_log_change();
drop function public.item_manager_fields(public.items);
drop table public.item_changes;

commit;

-- ---------------------------------------------------------------------
-- Optional check (run after the file)
-- ---------------------------------------------------------------------
-- Expect all three false.
select to_regclass('public.item_changes') is not null                    as item_changes_table,
       to_regprocedure('public.items_log_change()') is not null          as log_function,
       exists (select 1 from pg_trigger
               where tgrelid = 'public.items'::regclass
                 and tgname = 'items_log_change')                        as log_trigger;
