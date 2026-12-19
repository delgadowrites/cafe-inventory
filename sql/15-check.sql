-- =====================================================================
-- 15-check.sql  (issue #87, Package 3)
-- Run in the Supabase SQL Editor for the LIVE "cafe-inventory" project,
-- AFTER 15-notifications.sql and 17-service-role-grants.sql.
-- CHANGES NOTHING. Sends nothing.
-- =====================================================================
--
-- What this does:
-- Runs 8 tests of the Out trigger, the settings row and the permissions
-- from 15 and 17, then undoes every change it made. The test item, the test
-- count and every test alert are thrown away; the live lists never see
-- them, and no text goes out (the jobs from 16 only ever see what was
-- saved, and this saves nothing).
--
-- How nothing is kept (the same way as 08-check and 13-check):
-- All the tests that change things run inside one block (part 2) that
-- ends on purpose with an error, which makes the database roll back
-- everything done inside it. The results are kept in memory, outside
-- that block, and shown at the end. (There is no `begin; ... rollback;`
-- around the file: a final `rollback;` line would be the last
-- statement, and the results table needs to be the last thing the SQL
-- Editor shows. The rollback inside the block does the same job.)
--
-- How to read the result (select the whole file, then Run):
--   * All good: a table of 9 lines. The first says "All 8 tests PASS",
--     then one line per test, each starting with PASS.
--   * Something wrong: the editor shows an ERROR whose message starts
--     with "15-check: n of 8 tests FAIL", followed by every test's line
--     (PASS or FAIL, with what was expected and what came back). Nothing
--     was changed either way.
--   * An error that doesn't start like that (e.g. "relation
--     public.alerts does not exist", "no counted item found"): the tests
--     couldn't start. Check that 15 ran.
--
-- Test 8 (the functions' role, service_role, can use the five tables)
-- FAILS until 17-service-role-grants.sql has run, and lists what's
-- missing.
--
-- Test 6 ("both switches off") is meant for before launch. Once texts
-- or emails are switched on, it FAILS on purpose and says which; the
-- other tests still mean what they say.

-- ---------------------------------------------------------------------
-- 1 - 2. Run the tests, then undo them
-- ---------------------------------------------------------------------
do $$
declare
  -- One line per test, kept in memory (not undone by the rollback).
  report       text[] := '{}';
  ok           boolean;

  test6_line   text;   -- tests 6, 7 and 8 are read before anything
  test7_line   text;   -- changes, and added to the report in their place
  test8_line   text;
  missing_rights text;

  test_id      uuid;    -- the test item (tests 1-4, thrown away at the end)
  counted_id   uuid;    -- a real counted item (test 5)
  counted_name text;
  counted_area text;    -- its list
  saved_from   text;    -- the list its test count is saved from

  alerts_before integer; -- alerts for the item before a step
  alerts_after  integer; -- ... and after
  row_status   text;
  row_name     text;
  row_area     text;

  settings_rows integer;
  sms_on       boolean;
  email_on     boolean;
  open_tables  text;
  fail_count   integer;
begin
  -- -------------------------------------------------------------------
  -- 1. Read-only tests, before anything changes
  -- -------------------------------------------------------------------

  -- Test 6 -------------------------------------------------------------
  -- notification_settings has exactly one row, both switches off.
  select count(*), bool_or(sms_enabled), bool_or(email_enabled)
    into settings_rows, sms_on, email_on
  from public.notification_settings;
  test6_line := format(
    '%s  6. Settings | expected: 1 row, sms_enabled false, email_enabled false | got: %s row(s), sms_enabled %s, email_enabled %s',
    case when settings_rows = 1 and sms_on is false and email_on is false
         then 'PASS' else 'FAIL' end,
    settings_rows, coalesce(sms_on::text, 'empty'), coalesce(email_on::text, 'empty'));

  -- Test 7 -------------------------------------------------------------
  -- anon and authenticated (the app, signed out and signed in) have no
  -- right at all on the five tables: not select, insert, update or
  -- delete. Lists every table / role pair that has one.
  select string_agg(t.name || ' (' || r.role || ')', ', ' order by t.name, r.role)
    into open_tables
  from (values ('notification_recipients'), ('notification_settings'),
               ('alerts'), ('sms_log'), ('report_runs')) as t(name)
  cross join (values ('anon'), ('authenticated')) as r(role)
  where has_table_privilege(r.role, 'public.' || t.name,
                            'select, insert, update, delete');
  test7_line := format(
    '%s  7. App users can''t read or change the five tables | expected: none open | got: %s',
    case when open_tables is null then 'PASS' else 'FAIL' end,
    coalesce('open: ' || open_tables, 'none open'));

  -- Test 8 -------------------------------------------------------------
  -- service_role (the role the send-alerts and daily-report functions
  -- use) can select, insert, update and delete on each of the five
  -- tables (from 17). Each right is checked on its own, and every
  -- missing table / right pair is listed.
  select string_agg(t.name || ' ' || p.priv, ', ' order by t.name, p.priv)
    into missing_rights
  from (values ('notification_recipients'), ('notification_settings'),
               ('alerts'), ('sms_log'), ('report_runs')) as t(name)
  cross join (values ('select'), ('insert'), ('update'), ('delete')) as p(priv)
  where not has_table_privilege('service_role', 'public.' || t.name, p.priv);
  test8_line := format(
    '%s  8. The functions'' role (service_role) can use the five tables | expected: nothing missing | got: %s',
    case when missing_rights is null then 'PASS' else 'FAIL' end,
    coalesce('missing: ' || missing_rights, 'nothing missing'));

  -- A real counted item on the lists for test 5 (the first one).
  -- The column names carry the table's short name (i.) so the order is
  -- by the item's own area: the case below would otherwise also be
  -- called "area", and the database wouldn't know which one to sort by.
  select i.id, i.name, i.area,
         case when i.area = 'shared' then 'kitchen' else i.area end as count_list
    into counted_id, counted_name, counted_area, saved_from
  from public.items i
  where i.tracking = 'count' and i.active
  order by i.area, i.sort_order, i.id
  limit 1;
  if counted_id is null then
    raise exception 'no counted item found: test 5 needs one. Nothing was changed.';
  end if;

  -- -------------------------------------------------------------------
  -- 2. The tests that change things. Everything in this block is undone
  --    at its end.
  -- -------------------------------------------------------------------
  begin
    -- A throwaway tapped item on the kitchen list, status Good.
    insert into public.items (name, area, category, sort_order, unit, tracking, status)
    values ('ZZ 15-check test item', 'kitchen', 'ZZ Test', 99990, 'box', 'tap', 'good')
    returning id into test_id;

    -- Test 1 -----------------------------------------------------------
    -- Good -> Out: one pending alert with its name and list.
    select count(*) into alerts_before from public.alerts where item_id = test_id;
    update public.items set status = 'out' where id = test_id;
    select count(*) into alerts_after from public.alerts where item_id = test_id;
    select status, item_name, area into row_status, row_name, row_area
    from public.alerts where item_id = test_id order by id desc limit 1;
    ok := alerts_after = alerts_before + 1
          and row_status = 'pending'
          and row_name = 'ZZ 15-check test item'
          and row_area = 'kitchen';
    report := report || format(
      '%s  1. Good -> Out | expected: 1 new alert, pending, ZZ 15-check test item, kitchen | got: %s new alert(s), %s, %s, %s',
      case when ok then 'PASS' else 'FAIL' end,
      alerts_after - alerts_before, coalesce(row_status, 'none'),
      coalesce(row_name, 'none'), coalesce(row_area, 'none'));

    -- Test 2 -----------------------------------------------------------
    -- Out again (a re-tap): no new alert.
    select count(*) into alerts_before from public.alerts where item_id = test_id;
    update public.items set status = 'out' where id = test_id;
    select count(*) into alerts_after from public.alerts where item_id = test_id;
    ok := alerts_after = alerts_before;
    report := report || format(
      '%s  2. Out again | expected: 0 new alerts | got: %s new alert(s)',
      case when ok then 'PASS' else 'FAIL' end,
      alerts_after - alerts_before);

    -- Test 3 -----------------------------------------------------------
    -- Low, then Out: a second alert (Low itself makes none).
    select count(*) into alerts_before from public.alerts where item_id = test_id;
    update public.items set status = 'low' where id = test_id;
    update public.items set status = 'out' where id = test_id;
    select count(*) into alerts_after from public.alerts where item_id = test_id;
    ok := alerts_after = alerts_before + 1;
    report := report || format(
      '%s  3. Low, then Out | expected: 1 new alert | got: %s new alert(s)',
      case when ok then 'PASS' else 'FAIL' end,
      alerts_after - alerts_before);

    -- Test 4 -----------------------------------------------------------
    -- Archived item: Good -> Out makes no alert.
    update public.items set status = 'good', active = false where id = test_id;
    select count(*) into alerts_before from public.alerts where item_id = test_id;
    update public.items set status = 'out' where id = test_id;
    select count(*) into alerts_after from public.alerts where item_id = test_id;
    ok := alerts_after = alerts_before;
    report := report || format(
      '%s  4. Archived item set to Out | expected: 0 new alerts | got: %s new alert(s)',
      case when ok then 'PASS' else 'FAIL' end,
      alerts_after - alerts_before);

    -- Test 5 -----------------------------------------------------------
    -- A staff count of 0 on a real counted item -> one alert, through
    -- the counts trigger from 08. The item is set to Good first (undone
    -- at the end), so the 0 really is a change to Out.
    -- Pretend to be a signed-in phone (a made-up id), as in 08-check and
    -- 13-check: the counts trigger needs a signed-in user.
    update public.items set status = 'good' where id = counted_id;
    perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000015', true);
    perform set_config('request.jwt.claims',
      '{"sub":"00000000-0000-0000-0000-000000000015","role":"authenticated"}', true);
    select count(*) into alerts_before from public.alerts where item_id = counted_id;
    insert into public.counts (item_id, quantity, area)
    values (counted_id, 0, saved_from);
    select count(*) into alerts_after from public.alerts where item_id = counted_id;
    select status, item_name, area into row_status, row_name, row_area
    from public.alerts where item_id = counted_id order by id desc limit 1;
    ok := alerts_after = alerts_before + 1
          and row_status = 'pending'
          and row_name = counted_name
          and row_area = counted_area;
    report := report || format(
      '%s  5. Count 0 on %s | expected: 1 new alert, pending, %s | got: %s new alert(s), %s, %s',
      case when ok then 'PASS' else 'FAIL' end,
      counted_name, counted_area,
      alerts_after - alerts_before, coalesce(row_status, 'none'),
      coalesce(row_area, 'none'));

    -- Undo everything above (the error is caught just below).
    raise exception using errcode = 'P5000', message = 'undo the test changes';
  exception
    when sqlstate 'P5000' then
      null;  -- expected: every test change is now rolled back
  end;

  report := report || test6_line || test7_line || test8_line;

  -- -------------------------------------------------------------------
  -- 3. Show the result
  -- -------------------------------------------------------------------
  select count(*) into fail_count from unnest(report) as line where line like 'FAIL%';

  if fail_count > 0 or cardinality(report) <> 8 then
    raise exception E'15-check: % of 8 tests FAIL (nothing was changed)\n%',
      fail_count, array_to_string(report, E'\n');
  end if;

  -- All passed: keep the lines for the table below (this session only).
  perform set_config('p3.check15_report',
    array_to_string(array['All 8 tests PASS (nothing was changed)'] || report, E'\n'),
    false);
end;
$$;

-- The result table (only reached when every test passed).
select line as result
from unnest(string_to_array(
  coalesce(current_setting('p3.check15_report', true),
           'No result: select the whole file and run it at once.'),
  E'\n')) as line;
