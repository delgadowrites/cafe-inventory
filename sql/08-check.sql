-- =====================================================================
-- 08-check.sql  (issue #51, Package 5)
-- Run in the Supabase SQL Editor for the LIVE "cafe-inventory" project,
-- AFTER 08-quantities.sql. CHANGES NOTHING. Safe to run again any time
-- (also after 09-starter-units-pars.sql).
-- =====================================================================
--
-- What this does:
-- Runs 9 tests of the new rules from 08 on three real items, then undoes
-- every change it made. Test rows in `counts` and test edits to the
-- items are all thrown away; the live lists never see them.
--   kitchen item: Eggs
--   FOH item:     Whole Milk
--   Shared item:  Salt
--
-- How nothing is kept:
-- All the tests run inside one block (part 2) that ends on purpose with
-- an error, which makes the database roll back everything done inside
-- it. The results are kept in memory, outside that block, and shown at
-- the end. (There is no `begin; ... rollback;` around the file: a final
-- `rollback;` line would be the last statement, and the results table
-- needs to be the last thing the SQL Editor shows. The rollback inside
-- the block does the same job.)
--
-- How to read the result (select the whole file, then Run):
--   * All good: a table of 10 lines. The first says "All 9 tests PASS",
--     then one line per test, each starting with PASS.
--   * Something wrong: the editor shows an ERROR whose message starts
--     with "08-check: n of 9 tests FAIL", followed by every test's line
--     (PASS or FAIL, with what was expected and what came back). Nothing
--     was changed either way.
--   * An error that doesn't start like that (e.g. "item not found",
--     "column quantity does not exist"): the tests couldn't start. Check
--     that 08-quantities.sql ran and the three items exist.
--
-- What these tests don't cover:
-- They run as the SQL Editor's owner role, so they check the triggers
-- and rules, not the rights of app users (who may add a `counts` row but
-- not change `items`). Those rights are checked by the app tests in
-- issues #53 and #54. The tests pretend to be a signed-in user (a made-up
-- id) so that "who saved it" can be filled in.

-- ---------------------------------------------------------------------
-- 1 - 2. Run the tests, then undo them
-- ---------------------------------------------------------------------
do $$
declare
  -- One line per test, kept in memory (not undone by the rollback).
  report    text[] := '{}';
  ok        boolean;
  got       text;

  kitchen_id uuid;   -- Eggs
  foh_id     uuid;   -- Whole Milk
  salt_id    uuid;   -- Salt

  row_status  text;
  row_time    timestamptz;
  item_qty    integer;
  item_status text;
  item_time   timestamptz;
  old_time    timestamptz := now() - interval '1 day';
  fail_count  integer;
begin
  -- -------------------------------------------------------------------
  -- 1. Find the three test items (by name)
  -- -------------------------------------------------------------------
  select id into kitchen_id from public.items where name = 'Eggs'       and area = 'kitchen';
  select id into foh_id     from public.items where name = 'Whole Milk' and area = 'foh';
  select id into salt_id    from public.items where name = 'Salt'       and area = 'shared';
  if kitchen_id is null or foh_id is null or salt_id is null then
    raise exception 'item not found: this file needs Eggs (kitchen), Whole Milk (foh) and Salt (shared). Nothing was changed.';
  end if;

  -- -------------------------------------------------------------------
  -- 2. The tests. Everything in this block is undone at its end.
  -- -------------------------------------------------------------------
  begin
    -- Pretend to be a signed-in user, so auth.uid() has a value (the
    -- same way Supabase passes the phone's user to the database).
    perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000008', true);
    perform set_config('request.jwt.claims',
      '{"sub":"00000000-0000-0000-0000-000000000008","role":"authenticated"}', true);

    -- Start all three items as counted, Low line 1 (whatever 09 set).
    update public.items set tracking = 'count', low_at = 1
    where id in (kitchen_id, foh_id, salt_id);

    -- Test 1 -----------------------------------------------------------
    -- Counted item, count 3, Low line 1 -> row good; item 3 / good, and
    -- the item's time = the row's time. (The item's time is set to
    -- yesterday first, so a change is visible.)
    update public.items set updated_at = old_time where id = kitchen_id;
    insert into public.counts (item_id, quantity, area)
    values (kitchen_id, 3, 'kitchen')
    returning status, created_at into row_status, row_time;
    select quantity, status, updated_at into item_qty, item_status, item_time
    from public.items where id = kitchen_id;
    ok := row_status = 'good' and item_qty = 3 and item_status = 'good'
          and item_time = row_time;
    report := report || format(
      '%s  1. Count 3 (Low line 1) | expected: row good, item 3 / good / time = row time | got: row %s, item %s / %s / %s',
      case when ok then 'PASS' else 'FAIL' end, row_status, item_qty, item_status,
      case when item_time = row_time then 'time = row time' else 'time not updated' end);

    -- Test 2 -----------------------------------------------------------
    -- Count 1 -> low; count 0 -> out (row and item).
    insert into public.counts (item_id, quantity, area)
    values (kitchen_id, 1, 'kitchen') returning status into row_status;
    select status into item_status from public.items where id = kitchen_id;
    got := format('1 -> row %s / item %s', row_status, item_status);
    ok := row_status = 'low' and item_status = 'low';
    insert into public.counts (item_id, quantity, area)
    values (kitchen_id, 0, 'kitchen') returning status into row_status;
    select status into item_status from public.items where id = kitchen_id;
    got := got || format(', 0 -> row %s / item %s', row_status, item_status);
    ok := ok and row_status = 'out' and item_status = 'out';
    report := report || format(
      '%s  2. Count 1, then 0 | expected: 1 -> low / low, 0 -> out / out | got: %s',
      case when ok then 'PASS' else 'FAIL' end, got);

    -- Test 3 -----------------------------------------------------------
    -- Counted item saved with only a status -> refused.
    begin
      insert into public.counts (item_id, status, area)
      values (kitchen_id, 'good', 'kitchen');
      got := 'accepted';
    exception when others then
      got := 'refused (' || sqlerrm || ')';
    end;
    report := report || format(
      '%s  3. Counted item, status only | expected: refused | got: %s',
      case when got like 'refused%' then 'PASS' else 'FAIL' end, got);

    -- Test 4 -----------------------------------------------------------
    -- Whole Milk switched to tapped. Tap Low -> accepted, item low, no
    -- quantity. Then a tap that also sends a quantity -> refused.
    update public.items set tracking = 'tap' where id = foh_id;
    insert into public.counts (item_id, status, area)
    values (foh_id, 'low', 'foh') returning status into row_status;
    select quantity, status into item_qty, item_status
    from public.items where id = foh_id;
    ok := row_status = 'low' and item_status = 'low' and item_qty is null;
    got := format('tap low -> row %s, item %s / quantity %s',
                  row_status, item_status, coalesce(item_qty::text, 'empty'));
    begin
      insert into public.counts (item_id, quantity, status, area)
      values (foh_id, 2, 'low', 'foh');
      got := got || '; with quantity: accepted';
      ok := false;
    exception when others then
      got := got || '; with quantity: refused (' || sqlerrm || ')';
    end;
    report := report || format(
      '%s  4. Tapped item | expected: tap low -> row low, item low / quantity empty; with quantity: refused | got: %s',
      case when ok then 'PASS' else 'FAIL' end, got);

    -- Test 5 -----------------------------------------------------------
    -- Kitchen item saved from the FOH list -> refused. Salt (Shared)
    -- saved from kitchen and from FOH -> both accepted.
    ok := true;
    begin
      insert into public.counts (item_id, quantity, area)
      values (kitchen_id, 2, 'foh');
      got := 'Eggs from foh: accepted';
      ok := false;
    exception when others then
      got := 'Eggs from foh: refused (' || sqlerrm || ')';
    end;
    begin
      insert into public.counts (item_id, quantity, area) values (salt_id, 2, 'kitchen');
      got := got || '; Salt from kitchen: accepted';
    exception when others then
      got := got || '; Salt from kitchen: refused (' || sqlerrm || ')';
      ok := false;
    end;
    begin
      insert into public.counts (item_id, quantity, area) values (salt_id, 1, 'foh');
      got := got || '; Salt from foh: accepted';
    exception when others then
      got := got || '; Salt from foh: refused (' || sqlerrm || ')';
      ok := false;
    end;
    report := report || format(
      '%s  5. Area rule | expected: Eggs from foh refused; Salt from kitchen and from foh accepted | got: %s',
      case when ok then 'PASS' else 'FAIL' end, got);

    -- Test 6 -----------------------------------------------------------
    -- Eggs at count 3 (good). The time is set to yesterday, then the Low
    -- line moves to 3 -> status low, time unchanged.
    insert into public.counts (item_id, quantity, area) values (kitchen_id, 3, 'kitchen');
    update public.items set updated_at = old_time where id = kitchen_id;
    update public.items set low_at = 3 where id = kitchen_id;
    select status, updated_at into item_status, item_time
    from public.items where id = kitchen_id;
    ok := item_status = 'low' and item_time = old_time;
    report := report || format(
      '%s  6. Low line 1 -> 3 at count 3 | expected: status low, time unchanged | got: status %s, time %s',
      case when ok then 'PASS' else 'FAIL' end, item_status,
      case when item_time = old_time then 'unchanged' else 'changed' end);

    -- Test 7 -----------------------------------------------------------
    -- Changing the unit -> time unchanged.
    update public.items set unit = 'box' where id = kitchen_id;
    select updated_at into item_time from public.items where id = kitchen_id;
    ok := item_time = old_time;
    report := report || format(
      '%s  7. Unit changed | expected: time unchanged | got: time %s',
      case when ok then 'PASS' else 'FAIL' end,
      case when item_time = old_time then 'unchanged' else 'changed' end);

    -- Test 8 -----------------------------------------------------------
    -- Old-code tap on the same status -> time refreshed. Eggs is put
    -- back to good first (Low line back to 1: count 3 -> good, time still
    -- yesterday), then "tapped" good again the old way.
    update public.items set low_at = 1 where id = kitchen_id;
    update public.items set status = 'good' where id = kitchen_id;
    select status, updated_at into item_status, item_time
    from public.items where id = kitchen_id;
    ok := item_status = 'good' and item_time = now();
    report := report || format(
      '%s  8. Old-style tap, same status (good) | expected: time refreshed to now | got: status %s, time %s',
      case when ok then 'PASS' else 'FAIL' end, item_status,
      case when item_time = now() then 'refreshed'
           when item_time = old_time then 'unchanged' else 'other' end);

    -- Test 9 -----------------------------------------------------------
    -- Switching Eggs from counted to tapped -> quantity cleared, status
    -- stays (good).
    update public.items set tracking = 'tap' where id = kitchen_id;
    select quantity, status into item_qty, item_status
    from public.items where id = kitchen_id;
    ok := item_qty is null and item_status = 'good';
    report := report || format(
      '%s  9. Tracking count -> tap | expected: quantity empty, status stays good | got: quantity %s, status %s',
      case when ok then 'PASS' else 'FAIL' end,
      coalesce(item_qty::text, 'empty'), item_status);

    -- Undo everything above (the error is caught just below).
    raise exception using errcode = 'P5000', message = 'undo the test changes';
  exception
    when sqlstate 'P5000' then
      null;  -- expected: every test change is now rolled back
  end;

  -- -------------------------------------------------------------------
  -- 3. Show the result
  -- -------------------------------------------------------------------
  select count(*) into fail_count from unnest(report) as line where line like 'FAIL%';

  if fail_count > 0 or cardinality(report) <> 9 then
    raise exception E'08-check: % of 9 tests FAIL (nothing was changed)\n%',
      fail_count, array_to_string(report, E'\n');
  end if;

  -- All passed: keep the lines for the table below (this session only).
  perform set_config('p5.check_report',
    array_to_string(array['All 9 tests PASS (nothing was changed)'] || report, E'\n'),
    false);
end;
$$;

-- The result table (only reached when every test passed).
select line as result
from unnest(string_to_array(
  coalesce(current_setting('p5.check_report', true),
           'No result: select the whole file and run it at once.'),
  E'\n')) as line;
