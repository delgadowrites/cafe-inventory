-- =====================================================================
-- 14-check.sql  (issue #70, Package 2)
-- Run in the Supabase SQL Editor for the LIVE "cafe-inventory" project,
-- AFTER 14-manager-rules.sql. CHANGES NOTHING. Safe to run again any
-- time.
-- =====================================================================
--
-- What this does:
-- Runs 9 tests of the rules from 14 by pretending to be app users, then
-- undoes every change it made:
--   * a STAFF PHONE: the newest anonymous account (a real phone's), and
--   * a MANAGER: the second-newest anonymous account, made a manager
--     just for the test (a `managers` row that is thrown away at the
--     end, like everything else here).
-- Neither phone notices: nothing is sent to them, and every test change
-- (the test item, the test count, the moves, the log rows, the managers
-- row) is rolled back. The real managers in `managers` aren't touched.
--
-- How it pretends to be an app user:
-- `set local role authenticated` plus the user's id in
-- `request.jwt.claims`, the same two things Supabase sets for a request
-- from the app. Between tests it switches back to the SQL Editor's own
-- role to look at the results (e.g. the log, which app users can't read).
--
-- How nothing is kept (the same way as 08-check.sql and 13-check.sql):
-- All the tests run inside one block (part 2) that ends on purpose with
-- an error, which makes the database roll back everything done inside
-- it. The results are kept in memory, outside that block, and shown at
-- the end. (There is no `begin; ... rollback;` around the file: a final
-- `rollback;` line would be the last statement, and the results table
-- needs to be the last thing the SQL Editor shows. The rollback inside
-- the block does the same job.)
--
-- How to run it: Supabase -> SQL Editor -> + New query, paste the WHOLE
-- file, click once in the editor so nothing is highlighted, then Run.
--
-- How to read the result:
--   * All good: a table of 10 lines. The first says "All 9 tests PASS",
--     then one line per test, each starting with PASS.
--   * Something wrong: the editor shows an ERROR whose message starts
--     with "14-check: n of 9 tests FAIL", followed by every test's line
--     (PASS or FAIL, with what was expected and what came back). Nothing
--     was changed either way.
--   * An error that doesn't start like that (e.g. "Run
--     14-manager-rules.sql first", "needs two anonymous accounts"): the
--     tests couldn't start. Nothing was changed.

-- ---------------------------------------------------------------------
-- 1 - 2. Run the tests, then undo them
-- ---------------------------------------------------------------------
do $$
declare
  -- One line per test, kept in memory (not undone by the rollback).
  report      text[] := '{}';
  ok          boolean;
  got         text;
  n           integer;

  staff_id    uuid;    -- the staff phone
  mgr_id      uuid;    -- the phone made a manager for the test
  ids         uuid[];

  real_id     uuid;    -- any real item (test 1)
  counted_id  uuid;    -- a real counted item (test 4)
  counted_area text;
  test_id     uuid;    -- the manager's test item (tests 5 - 7)

  first_id    uuid;    -- the first two active items of one category
  second_id   uuid;    -- (test 8)
  first_sort  integer;
  second_sort integer;
  sort_a      integer;
  sort_b      integer;
  moved_to    integer;

  log_before  integer;
  row_action  text;
  row_by      uuid;
  item_status text;
  item_qty    integer;
  item_active boolean;
  fail_count  integer;
begin
  -- -------------------------------------------------------------------
  -- 1. Before starting: 14 ran, and the test accounts and items exist
  -- -------------------------------------------------------------------
  if to_regprocedure('public.move_item(uuid, text)') is null
     or (select count(*) from pg_policies
         where schemaname = 'public' and tablename = 'items'
           and policyname in ('Managers can add items', 'Managers can update items')) <> 2 then
    raise exception 'Run 14-manager-rules.sql first. Nothing was changed.';
  end if;

  -- The two newest anonymous accounts that aren't managers.
  select array_agg(id) into ids
  from (
    select u.id
    from auth.users u
    where u.is_anonymous
      and not exists (select 1 from public.managers m where m.user_id = u.id)
    order by u.created_at desc
    limit 2
  ) newest;
  if coalesce(cardinality(ids), 0) < 2 then
    raise exception 'needs two anonymous accounts (staff phones) in Authentication. Nothing was changed.';
  end if;
  staff_id := ids[1];
  mgr_id   := ids[2];

  select id into real_id from public.items where active order by area, sort_order, id limit 1;

  select id, case when area = 'shared' then 'kitchen' else area end
    into counted_id, counted_area
  from public.items
  where tracking = 'count' and active
  order by area, sort_order, id
  limit 1;

  -- The first category (in list order) with at least two active items.
  select f.id, f.sort_order, s.id, s.sort_order
    into first_id, first_sort, second_id, second_sort
  from public.items f
  join lateral (
    select id, sort_order from public.items s
    where s.area = f.area and s.category = f.category and s.active
      and (s.sort_order, s.id) > (f.sort_order, f.id)
    order by s.sort_order, s.id
    limit 1
  ) s on true
  where f.active
    and not exists (
      select 1 from public.items e
      where e.area = f.area and e.category = f.category and e.active
        and (e.sort_order, e.id) < (f.sort_order, f.id))
  order by f.area, f.sort_order
  limit 1;

  if real_id is null or counted_id is null or first_id is null then
    raise exception 'needs active items, one of them counted, and a category with two. Nothing was changed.';
  end if;

  -- -------------------------------------------------------------------
  -- 2. The tests. Everything in this block is undone at its end.
  -- -------------------------------------------------------------------
  begin
    -- Make the second phone a manager, for this test only.
    insert into public.managers (user_id, name) values (mgr_id, 'ZZ 14-check manager');

    -- === Staff phone ===================================================
    perform set_config('request.jwt.claim.sub', staff_id::text, true);
    perform set_config('request.jwt.claims',
      json_build_object('sub', staff_id, 'role', 'authenticated')::text, true);
    set local role authenticated;

    -- Test 1 -----------------------------------------------------------
    -- Staff renames an item -> 0 rows changed (the rule finds no rows).
    begin
      update public.items set name = name || ' (staff edit)' where id = real_id;
      get diagnostics n = row_count;
      got := n || ' rows changed';
    exception when others then
      n := -1;
      got := 'error (' || sqlerrm || ')';
    end;
    report := report || format(
      '%s  1. Staff renames an item | expected: 0 rows changed | got: %s',
      case when n = 0 then 'PASS' else 'FAIL' end, got);

    -- Test 2 -----------------------------------------------------------
    -- Staff adds an item -> refused.
    begin
      insert into public.items (name, area, category, sort_order)
      values ('ZZ 14-check staff item', 'kitchen', 'ZZ Test', 99990);
      got := 'accepted';
    exception when others then
      got := 'refused (' || sqlerrm || ')';
    end;
    report := report || format(
      '%s  2. Staff adds an item | expected: refused | got: %s',
      case when got like 'refused%' then 'PASS' else 'FAIL' end, got);

    -- Test 3 -----------------------------------------------------------
    -- Staff sets a status directly -> permission denied.
    begin
      update public.items set status = 'out' where id = real_id;
      get diagnostics n = row_count;
      got := 'accepted (' || n || ' rows changed)';
    exception when others then
      got := 'refused (' || sqlerrm || ')';
    end;
    report := report || format(
      '%s  3. Staff sets status = out | expected: permission denied | got: %s',
      case when got like 'refused (permission denied%' then 'PASS' else 'FAIL' end, got);

    -- Test 4 -----------------------------------------------------------
    -- Staff saves a count -> still works.
    begin
      insert into public.counts (item_id, quantity, area)
      values (counted_id, 2, counted_area);
      got := 'saved';
    exception when others then
      got := 'refused (' || sqlerrm || ')';
    end;
    report := report || format(
      '%s  4. Staff saves a count | expected: saved | got: %s',
      case when got = 'saved' then 'PASS' else 'FAIL' end, got);

    -- === Manager =======================================================
    reset role;
    select count(*) into log_before from public.item_changes;
    perform set_config('request.jwt.claim.sub', mgr_id::text, true);
    perform set_config('request.jwt.claims',
      json_build_object('sub', mgr_id, 'role', 'authenticated')::text, true);
    set local role authenticated;

    -- Test 5 -----------------------------------------------------------
    -- Manager adds an item -> works, with the defaults; the log has an
    -- 'add' row with the manager's id.
    begin
      insert into public.items (name, area, category, sort_order, unit, low_at, tracking)
      values ('ZZ 14-check test item', 'kitchen', 'ZZ Test', 99990, 'box', 1, 'count')
      returning id into test_id;
      got := 'added';
    exception when others then
      got := 'refused (' || sqlerrm || ')';
    end;
    reset role;  -- the log and the defaults are read as the SQL Editor
    if test_id is not null then
      select status, quantity, active into item_status, item_qty, item_active
      from public.items where id = test_id;
      select action, changed_by into row_action, row_by
      from public.item_changes where item_id = test_id order by id desc limit 1;
      got := got || format(', status %s, quantity %s, active %s; log: %s by %s',
        item_status, coalesce(item_qty::text, 'empty'),
        case when item_active then 'true' else 'false' end,
        coalesce(row_action, 'no row'),
        case when row_by = mgr_id then 'the manager' else coalesce(row_by::text, 'empty') end);
    end if;
    ok := test_id is not null and item_status = 'good' and item_qty is null
          and item_active and row_action = 'add' and row_by = mgr_id;
    report := report || format(
      '%s  5. Manager adds an item | expected: added, status good, quantity empty, active true; log: add by the manager | got: %s',
      case when ok then 'PASS' else 'FAIL' end, got);
    set local role authenticated;

    -- Test 6 -----------------------------------------------------------
    -- Manager changes unit, low_at, tracking, category, active -> works.
    -- status, quantity, updated_at -> each permission denied.
    ok := true;
    begin
      update public.items
      set unit = 'case', low_at = 3, tracking = 'tap', category = 'ZZ Test 2', active = false
      where id = test_id;
      get diagnostics n = row_count;
      got := 'five fields: ' || n || ' row changed';
      ok := n = 1;
    exception when others then
      got := 'five fields: refused (' || sqlerrm || ')';
      ok := false;
    end;
    begin
      update public.items set status = 'out' where id = test_id;
      got := got || '; status: accepted';
      ok := false;
    exception when others then
      got := got || '; status: ' || case when sqlerrm like 'permission denied%' then 'permission denied' else sqlerrm end;
      ok := ok and sqlerrm like 'permission denied%';
    end;
    begin
      update public.items set quantity = 5 where id = test_id;
      got := got || '; quantity: accepted';
      ok := false;
    exception when others then
      got := got || '; quantity: ' || case when sqlerrm like 'permission denied%' then 'permission denied' else sqlerrm end;
      ok := ok and sqlerrm like 'permission denied%';
    end;
    begin
      update public.items set updated_at = now() where id = test_id;
      got := got || '; updated_at: accepted';
      ok := false;
    exception when others then
      got := got || '; updated_at: ' || case when sqlerrm like 'permission denied%' then 'permission denied' else sqlerrm end;
      ok := ok and sqlerrm like 'permission denied%';
    end;
    report := report || format(
      '%s  6. Manager changes fields | expected: five fields: 1 row changed; status, quantity, updated_at: permission denied | got: %s',
      case when ok then 'PASS' else 'FAIL' end, got);

    -- Test 7 -----------------------------------------------------------
    -- Manager deletes an item -> permission denied.
    begin
      delete from public.items where id = test_id;
      got := 'accepted';
    exception when others then
      got := 'refused (' || sqlerrm || ')';
    end;
    report := report || format(
      '%s  7. Manager deletes an item | expected: permission denied | got: %s',
      case when got like 'refused (permission denied%' then 'PASS' else 'FAIL' end, got);

    -- Test 8 -----------------------------------------------------------
    -- Manager: Move up on the second item of a category -> swaps with the
    -- first (two 'edit' rows by the manager). Move up again, now that
    -- it's first -> empty, nothing changes. Staff calling it -> error.
    ok := true;
    reset role;
    select count(*) into log_before from public.item_changes;
    set local role authenticated;
    begin
      moved_to := public.move_item(second_id, 'up');
      reset role;
      select sort_order into sort_a from public.items where id = second_id;
      select sort_order into sort_b from public.items where id = first_id;
      select count(*) into n from public.item_changes
      where changed_by = mgr_id and action = 'edit'
        and item_id in (first_id, second_id);
      ok := moved_to = first_sort and sort_a = first_sort and sort_b = second_sort and n = 2;
      got := format('up: returned %s, second item now %s, first item now %s, %s edit rows by the manager',
                    coalesce(moved_to::text, 'empty'), sort_a, sort_b, n);
      set local role authenticated;

      moved_to := public.move_item(second_id, 'up');
      reset role;
      select sort_order into sort_a from public.items where id = second_id;
      select sort_order into sort_b from public.items where id = first_id;
      ok := ok and moved_to is null and sort_a = first_sort and sort_b = second_sort;
      got := got || format('; up again: returned %s, unchanged %s',
                           coalesce(moved_to::text, 'empty'),
                           case when sort_a = first_sort and sort_b = second_sort then 'yes' else 'no' end);
    exception when others then
      ok := false;
      got := coalesce(got || '; ', '') || 'error (' || sqlerrm || ')';
    end;
    reset role;
    perform set_config('request.jwt.claim.sub', staff_id::text, true);
    perform set_config('request.jwt.claims',
      json_build_object('sub', staff_id, 'role', 'authenticated')::text, true);
    set local role authenticated;
    begin
      perform public.move_item(first_id, 'up');
      got := got || '; staff: accepted';
      ok := false;
    exception when others then
      got := got || '; staff: refused (' || sqlerrm || ')';
    end;
    report := report || format(
      '%s  8. Move up | expected: up: returned the first item''s number, swapped, 2 edit rows by the manager; up again: empty, unchanged; staff: refused | got: %s',
      case when ok then 'PASS' else 'FAIL' end, got);

    -- Test 9 -----------------------------------------------------------
    -- Staff reads `managers` -> no rows. Manager -> sees its own row.
    select count(*) into n from public.managers;
    got := 'staff sees ' || n || ' rows';
    ok := n = 0;
    reset role;
    perform set_config('request.jwt.claim.sub', mgr_id::text, true);
    perform set_config('request.jwt.claims',
      json_build_object('sub', mgr_id, 'role', 'authenticated')::text, true);
    set local role authenticated;
    select count(*) into n from public.managers where user_id = mgr_id;
    got := got || '; manager sees its own row: ' || case when n = 1 then 'yes' else 'no' end;
    ok := ok and n = 1;
    report := report || format(
      '%s  9. Who can read managers | expected: staff sees 0 rows; manager sees its own row: yes | got: %s',
      case when ok then 'PASS' else 'FAIL' end, got);

    -- Undo everything above (the error is caught just below). This also
    -- puts the SQL Editor's own role back.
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
    raise exception E'14-check: % of 9 tests FAIL (nothing was changed)\n%',
      fail_count, array_to_string(report, E'\n');
  end if;

  -- All passed: keep the lines for the table below (this session only).
  perform set_config('p2.check14_report',
    array_to_string(array['All 9 tests PASS (nothing was changed)'] || report, E'\n'),
    false);
end;
$$;

-- The result table (only reached when every test passed).
select line as result
from unnest(string_to_array(
  coalesce(current_setting('p2.check14_report', true),
           'No result: select the whole file and run it at once.'),
  E'\n')) as line;
