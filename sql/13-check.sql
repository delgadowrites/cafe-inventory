-- =====================================================================
-- 13-check.sql  (issue #69, Package 2)
-- Run in the Supabase SQL Editor for the LIVE "cafe-inventory" project,
-- AFTER 11-managers.sql, 12-archive.sql and 13-change-log.sql.
-- CHANGES NOTHING.
-- =====================================================================
--
-- What this does:
-- Runs 6 tests of the change log (13), the archive switch (12) and
-- is_manager() (11), then undoes every change it made. The test item,
-- the test count and every test row in `item_changes` are thrown away;
-- the live lists and the log never see them.
--
-- How nothing is kept (the same way as 08-check.sql):
-- All the tests run inside one block (part 2) that ends on purpose with
-- an error, which makes the database roll back everything done inside
-- it. The results are kept in memory, outside that block, and shown at
-- the end. (There is no `begin; ... rollback;` around the file: a final
-- `rollback;` line would be the last statement, and the results table
-- needs to be the last thing the SQL Editor shows. The rollback inside
-- the block does the same job.)
--
-- How to read the result (select the whole file, then Run):
--   * All good: a table of 7 lines. The first says "All 6 tests PASS",
--     then one line per test, each starting with PASS.
--   * Something wrong: the editor shows an ERROR whose message starts
--     with "13-check: n of 6 tests FAIL", followed by every test's line
--     (PASS or FAIL, with what was expected and what came back). Nothing
--     was changed either way.
--   * An error that doesn't start like that (e.g. "column active does
--     not exist", "no counted item found"): the tests couldn't start.
--     Check that 11, 12 and 13 ran.
--
-- Test 6 ("every item is active") is meant for right after 12. Once
-- managers have archived something, it FAILS on purpose and lists the
-- archived items; the other tests still mean what they say.
--
-- What these tests don't cover:
-- They run as the SQL Editor's owner role, so they check the trigger and
-- the switch, not the rights of app users. Those are tested in
-- 14-check.sql (issue #70), which pretends to be a staff phone and a
-- manager.

-- ---------------------------------------------------------------------
-- 1 - 2. Run the tests, then undo them
-- ---------------------------------------------------------------------
do $$
declare
  -- One line per test, kept in memory (not undone by the rollback).
  report     text[] := '{}';
  ok         boolean;
  got        text;

  test5_line text;   -- tests 5 and 6 are read before anything changes,
  test6_line text;   -- and added to the report in their place

  test_id    uuid;    -- the test item (test 1, thrown away at the end)
  counted_id uuid;    -- a real counted item (test 4)
  counted_area text;  -- the list its test count is saved from

  log_before integer; -- `item_changes` rows before a step
  log_after  integer; -- ... and after
  row_action text;
  row_by     uuid;
  row_before jsonb;
  row_after  jsonb;
  actions    text;
  item_qty   integer;
  answer     boolean;
  archived   text;
  fail_count integer;
begin
  -- -------------------------------------------------------------------
  -- 1. Read-only tests, before anything changes
  -- -------------------------------------------------------------------

  -- Test 5 -------------------------------------------------------------
  -- Nobody is signed in in the SQL Editor -> is_manager() is false.
  answer := public.is_manager();
  test5_line := format(
    '%s  5. is_manager() in the SQL Editor | expected: false | got: %s',
    case when answer is false then 'PASS' else 'FAIL' end,
    coalesce(answer::text, 'empty'));

  -- Test 6 -------------------------------------------------------------
  -- Every existing item has active = true (12 changed nothing).
  select string_agg(name || ' (' || area || ')', ', ' order by area, name)
    into archived
  from public.items
  where active is not true;
  test6_line := format(
    '%s  6. Every item active | expected: none archived | got: %s',
    case when archived is null then 'PASS' else 'FAIL' end,
    coalesce('archived: ' || archived, 'none archived'));

  -- A real counted item for test 4 (the first one on the lists).
  select id, case when area = 'shared' then 'kitchen' else area end
    into counted_id, counted_area
  from public.items
  where tracking = 'count' and active
  order by area, sort_order, id
  limit 1;
  if counted_id is null then
    raise exception 'no counted item found: test 4 needs one. Nothing was changed.';
  end if;

  -- -------------------------------------------------------------------
  -- 2. The tests that change things. Everything in this block is undone
  --    at its end.
  -- -------------------------------------------------------------------
  begin
    -- Test 1 -----------------------------------------------------------
    -- Insert a test item -> one 'add' row, `before` empty, `after` has
    -- the item's fields, `changed_by` empty (nobody signed in here).
    select count(*) into log_before from public.item_changes;
    insert into public.items (name, area, category, sort_order, unit)
    values ('ZZ 13-check test item', 'kitchen', 'ZZ Test', 99990, 'box')
    returning id into test_id;
    select count(*) into log_after from public.item_changes;
    select action, changed_by, before, after
      into row_action, row_by, row_before, row_after
    from public.item_changes
    where item_id = test_id
    order by id desc
    limit 1;
    ok := log_after = log_before + 1
          and row_action = 'add'
          and row_before is null
          and row_after ->> 'name' = 'ZZ 13-check test item'
          and (row_after ->> 'active')::boolean
          and row_by is null;
    report := report || format(
      '%s  1. New item | expected: 1 new row, add, before empty, after has the name and active true, changed_by empty | got: %s new row(s), %s, before %s, after name %s / active %s, changed_by %s',
      case when ok then 'PASS' else 'FAIL' end,
      log_after - log_before, coalesce(row_action, 'none'),
      case when row_before is null then 'empty' else 'filled' end,
      coalesce(row_after ->> 'name', 'none'), coalesce(row_after ->> 'active', 'none'),
      coalesce(row_by::text, 'empty'));

    -- Test 2 -----------------------------------------------------------
    -- Change its unit box -> case -> one 'edit' row with both units.
    select count(*) into log_before from public.item_changes;
    update public.items set unit = 'case' where id = test_id;
    select count(*) into log_after from public.item_changes;
    select action, before, after
      into row_action, row_before, row_after
    from public.item_changes
    where item_id = test_id
    order by id desc
    limit 1;
    ok := log_after = log_before + 1
          and row_action = 'edit'
          and row_before ->> 'unit' = 'box'
          and row_after ->> 'unit' = 'case';
    report := report || format(
      '%s  2. Unit box -> case | expected: 1 new row, edit, before box, after case | got: %s new row(s), %s, before %s, after %s',
      case when ok then 'PASS' else 'FAIL' end,
      log_after - log_before, coalesce(row_action, 'none'),
      coalesce(row_before ->> 'unit', 'empty'), coalesce(row_after ->> 'unit', 'empty'));

    -- Test 3 -----------------------------------------------------------
    -- active true -> false -> 'archive'; false -> true -> 'restore'.
    select count(*) into log_before from public.item_changes;
    update public.items set active = false where id = test_id;
    update public.items set active = true  where id = test_id;
    select count(*) into log_after from public.item_changes;
    select string_agg(action, ', ' order by id)
      into actions
    from (
      select id, action from public.item_changes
      where item_id = test_id
      order by id desc
      limit 2
    ) last_two;
    ok := log_after = log_before + 2 and actions = 'archive, restore';
    report := report || format(
      '%s  3. Archive, then restore | expected: 2 new rows: archive, restore | got: %s new row(s): %s',
      case when ok then 'PASS' else 'FAIL' end,
      log_after - log_before, coalesce(actions, 'none'));

    -- Test 4 -----------------------------------------------------------
    -- A staff count (quantity 2) on a real counted item -> the item's
    -- quantity is 2, and no new `item_changes` row.
    -- Pretend to be a signed-in phone (a made-up id), as in 08-check:
    -- the counts trigger from 08 needs a signed-in user.
    perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000013', true);
    perform set_config('request.jwt.claims',
      '{"sub":"00000000-0000-0000-0000-000000000013","role":"authenticated"}', true);
    select count(*) into log_before from public.item_changes;
    insert into public.counts (item_id, quantity, area)
    values (counted_id, 2, counted_area);
    select count(*) into log_after from public.item_changes;
    select quantity into item_qty from public.items where id = counted_id;
    ok := item_qty = 2 and log_after = log_before;
    report := report || format(
      '%s  4. Staff count 2 on a counted item | expected: item quantity 2, 0 new rows | got: quantity %s, %s new row(s)',
      case when ok then 'PASS' else 'FAIL' end,
      coalesce(item_qty::text, 'empty'), log_after - log_before);

    -- Undo everything above (the error is caught just below).
    raise exception using errcode = 'P5000', message = 'undo the test changes';
  exception
    when sqlstate 'P5000' then
      null;  -- expected: every test change is now rolled back
  end;

  report := report || test5_line || test6_line;

  -- -------------------------------------------------------------------
  -- 3. Show the result
  -- -------------------------------------------------------------------
  select count(*) into fail_count from unnest(report) as line where line like 'FAIL%';

  if fail_count > 0 or cardinality(report) <> 6 then
    raise exception E'13-check: % of 6 tests FAIL (nothing was changed)\n%',
      fail_count, array_to_string(report, E'\n');
  end if;

  -- All passed: keep the lines for the table below (this session only).
  perform set_config('p2.check13_report',
    array_to_string(array['All 6 tests PASS (nothing was changed)'] || report, E'\n'),
    false);
end;
$$;

-- The result table (only reached when every test passed).
select line as result
from unnest(string_to_array(
  coalesce(current_setting('p2.check13_report', true),
           'No result: select the whole file and run it at once.'),
  E'\n')) as line;
