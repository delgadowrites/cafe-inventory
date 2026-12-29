-- HOW TO RUN
--   1. Paste from the first line of this file down to and including
--      "rollback;" (the last line). Click Run once.
--   2. Expect: a table of 8 lines. The first says "All 7 tests PASS",
--      then one line per test, each starting with PASS.
--      If the editor shows "Success. No rows returned" instead, that
--      also means all 7 passed: any FAIL stops with an error.
--      Something wrong: an ERROR starting "19-check: n of 7 tests FAIL",
--      followed by every test's line (PASS or FAIL).
--   3. If Supabase warns about RLS: won't happen (no table is created).
--   4. Checks after rollback; : none.
-- =====================================================================
-- 19-check.sql  (issue #94, Package 2)
-- Run in the Supabase SQL Editor for the LIVE "cafe-inventory" project,
-- AFTER 19-notification-switches.sql. CHANGES NOTHING, sends nothing.
-- Safe to run again any time, whatever the switches are set to.
-- =====================================================================
--
-- What this does:
-- Runs 7 tests of the two functions from 19 by pretending to be app
-- users, the same way as 14-check.sql:
--   * a STAFF PHONE: the newest anonymous account (a real phone's), and
--   * a MANAGER: the second-newest anonymous account, made a manager
--     just for the test.
-- Neither phone notices, and the real managers aren't touched.
--
-- How nothing is kept:
-- Everything runs between `begin;` and `rollback;`, and `rollback;`
-- throws away every change (the test manager, the flipped switches). An
-- error on the way throws them away too. Nobody else ever sees the
-- flipped switches, so the send-alerts and daily-report functions keep
-- using the real ones.
--
-- An error that doesn't start with "19-check:" (e.g. "Run
-- 19-notification-switches.sql first", "needs two anonymous accounts"):
-- the tests couldn't start. Nothing was changed.

begin;

do $$
declare
  report      text[] := '{}';   -- one line per test
  ok          boolean;
  got         text;
  got2        text;

  ids         uuid[];
  staff_id    uuid;             -- the staff phone
  mgr_id      uuid;             -- the phone made a manager for the test

  before_row  public.notification_settings%rowtype;  -- the row before a step
  after_row   public.notification_settings%rowtype;  -- ... and after
  cap_before  integer;          -- the hourly limit before any test
  switches    record;           -- what a function returned
  open_rights text;
  fail_count  integer;
begin
  -- -------------------------------------------------------------------
  -- Before starting: 19 ran, and the test accounts exist
  -- -------------------------------------------------------------------
  if to_regprocedure('public.get_notification_switches()') is null
     or to_regprocedure('public.set_notification_switch(text, boolean)') is null then
    raise exception 'Run 19-notification-switches.sql first. Nothing was changed.';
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

  select sms_hourly_cap into cap_before from public.notification_settings where id = 1;

  -- Make the second phone a manager, for this test only.
  insert into public.managers (user_id, name) values (mgr_id, 'ZZ 19-check manager');

  -- Start from texts off, emails on, never changed, so tests 3 and 4
  -- really flip something whatever the live switches are set to.
  update public.notification_settings
  set sms_enabled = false, email_enabled = true,
      sms_updated_at = null, sms_updated_by = null,
      email_updated_at = null, email_updated_by = null
  where id = 1;

  -- === Staff phone =====================================================
  perform set_config('request.jwt.claim.sub', staff_id::text, true);
  perform set_config('request.jwt.claims',
    json_build_object('sub', staff_id, 'role', 'authenticated')::text, true);
  set local role authenticated;

  -- Test 1 -------------------------------------------------------------
  -- Staff calls either function -> refused, "managers only".
  begin
    perform * from public.get_notification_switches();
    got := 'accepted';
  exception when others then
    got := 'refused (' || sqlerrm || ')';
  end;
  begin
    perform * from public.set_notification_switch('sms', true);
    got2 := 'accepted';
  exception when others then
    got2 := 'refused (' || sqlerrm || ')';
  end;
  report := report || format(
    '%s  1. Staff calls the functions | expected: both refused (managers only) | got: read %s, change %s',
    case when got = 'refused (managers only)' and got2 = 'refused (managers only)'
         then 'PASS' else 'FAIL' end, got, got2);

  -- === Manager =========================================================
  reset role;
  perform set_config('request.jwt.claim.sub', mgr_id::text, true);
  perform set_config('request.jwt.claims',
    json_build_object('sub', mgr_id, 'role', 'authenticated')::text, true);

  -- Test 2 -------------------------------------------------------------
  -- Manager reads the switches -> the state set above, no names yet.
  set local role authenticated;
  begin
    select * into strict switches from public.get_notification_switches();
    ok := switches.sms_enabled is false and switches.email_enabled is true
          and switches.sms_updated_at is null and switches.sms_updated_by_name is null
          and switches.email_updated_at is null and switches.email_updated_by_name is null;
    got := format('texts %s, emails %s, last changed %s / %s',
      switches.sms_enabled, switches.email_enabled,
      coalesce(switches.sms_updated_at::text, 'never'),
      coalesce(switches.email_updated_at::text, 'never'));
  exception when others then
    ok := false;
    got := 'error (' || sqlerrm || ')';
  end;
  reset role;
  report := report || format(
    '%s  2. Manager reads the switches | expected: texts f, emails t, last changed never / never | got: %s',
    case when ok then 'PASS' else 'FAIL' end, got);

  -- Test 3 -------------------------------------------------------------
  -- Manager turns texts on -> on, by that manager; emails unchanged. The
  -- function returns the new state, with the manager's name.
  -- (The table is read as the SQL Editor: app users can't.)
  select * into before_row from public.notification_settings where id = 1;
  set local role authenticated;
  begin
    select * into strict switches from public.set_notification_switch('sms', true);
    reset role;
    select * into after_row from public.notification_settings where id = 1;
    ok := after_row.sms_enabled is true
          and after_row.sms_updated_by = mgr_id
          and after_row.sms_updated_at is not null
          and after_row.email_enabled = before_row.email_enabled
          and after_row.email_updated_at is not distinct from before_row.email_updated_at
          and after_row.email_updated_by is not distinct from before_row.email_updated_by
          and switches.sms_enabled is true
          and switches.sms_updated_by_name = 'ZZ 19-check manager';
    got := format('texts %s by %s, emails %s; returned: texts %s by %s',
      after_row.sms_enabled,
      case when after_row.sms_updated_by = mgr_id then 'the manager'
           else coalesce(after_row.sms_updated_by::text, 'empty') end,
      case when after_row.email_enabled = before_row.email_enabled
                and after_row.email_updated_at is not distinct from before_row.email_updated_at
                and after_row.email_updated_by is not distinct from before_row.email_updated_by
           then 'unchanged' else 'CHANGED' end,
      switches.sms_enabled, coalesce(switches.sms_updated_by_name, 'empty'));
  exception when others then
    ok := false;
    got := 'error (' || sqlerrm || ')';
  end;
  reset role;
  report := report || format(
    '%s  3. Manager turns texts on | expected: texts t by the manager, emails unchanged; returned: texts t by ZZ 19-check manager | got: %s',
    case when coalesce(ok, false) then 'PASS' else 'FAIL' end, got);

  -- Test 4 -------------------------------------------------------------
  -- Manager turns emails off -> off, by that manager; texts unchanged.
  select * into before_row from public.notification_settings where id = 1;
  set local role authenticated;
  begin
    select * into strict switches from public.set_notification_switch('email', false);
    reset role;
    select * into after_row from public.notification_settings where id = 1;
    ok := after_row.email_enabled is false
          and after_row.email_updated_by = mgr_id
          and after_row.email_updated_at is not null
          and after_row.sms_enabled = before_row.sms_enabled
          and after_row.sms_updated_at is not distinct from before_row.sms_updated_at
          and after_row.sms_updated_by is not distinct from before_row.sms_updated_by
          and switches.email_enabled is false
          and switches.email_updated_by_name = 'ZZ 19-check manager';
    got := format('emails %s by %s, texts %s; returned: emails %s by %s',
      after_row.email_enabled,
      case when after_row.email_updated_by = mgr_id then 'the manager'
           else coalesce(after_row.email_updated_by::text, 'empty') end,
      case when after_row.sms_enabled = before_row.sms_enabled
                and after_row.sms_updated_at is not distinct from before_row.sms_updated_at
                and after_row.sms_updated_by is not distinct from before_row.sms_updated_by
           then 'unchanged' else 'CHANGED' end,
      switches.email_enabled, coalesce(switches.email_updated_by_name, 'empty'));
  exception when others then
    ok := false;
    got := 'error (' || sqlerrm || ')';
  end;
  reset role;
  report := report || format(
    '%s  4. Manager turns emails off | expected: emails f by the manager, texts unchanged; returned: emails f by ZZ 19-check manager | got: %s',
    case when coalesce(ok, false) then 'PASS' else 'FAIL' end, got);

  -- Test 5 -------------------------------------------------------------
  -- A switch that doesn't exist -> refused.
  set local role authenticated;
  begin
    perform * from public.set_notification_switch('texts', true);
    got := 'accepted';
  exception when others then
    got := 'refused (' || sqlerrm || ')';
  end;
  reset role;
  report := report || format(
    '%s  5. Switch called ''texts'' | expected: refused (unknown switch) | got: %s',
    case when got like 'refused (unknown switch%' then 'PASS' else 'FAIL' end, got);

  -- Test 6 -------------------------------------------------------------
  -- anon and authenticated still have no right at all on the table, not
  -- even on one of its columns.
  select string_agg(r.role || ' ' || p.priv, ', ' order by r.role, p.priv)
    into open_rights
  from (values ('anon'), ('authenticated')) as r(role)
  cross join (values ('select'), ('insert'), ('update'), ('delete')) as p(priv)
  where has_table_privilege(r.role, 'public.notification_settings', p.priv)
     -- (delete can't be given per column, so it isn't asked)
     or case when p.priv = 'delete' then false
             else has_any_column_privilege(r.role, 'public.notification_settings', p.priv) end;
  report := report || format(
    '%s  6. App users'' rights on notification_settings | expected: none | got: %s',
    case when open_rights is null then 'PASS' else 'FAIL' end,
    coalesce(open_rights, 'none'));

  -- Test 7 -------------------------------------------------------------
  -- The hourly limit is the same as before the tests.
  select * into after_row from public.notification_settings where id = 1;
  report := report || format(
    '%s  7. Hourly limit | expected: %s, as before | got: %s',
    case when after_row.sms_hourly_cap = cap_before then 'PASS' else 'FAIL' end,
    cap_before, after_row.sms_hourly_cap);

  -- -------------------------------------------------------------------
  -- The result
  -- -------------------------------------------------------------------
  select count(*) into fail_count from unnest(report) as line where line like 'FAIL%';

  if fail_count > 0 or cardinality(report) <> 7 then
    raise exception E'19-check: % of 7 tests FAIL (nothing was changed)\n%',
      fail_count, array_to_string(report, E'\n');
  end if;

  -- All passed: keep the lines for the table below (until the rollback).
  perform set_config('p2.check19_report',
    array_to_string(array['All 7 tests PASS (nothing was changed)'] || report, E'\n'),
    true);
end;
$$;

-- The result table (only reached when every test passed).
select line as result
from unnest(string_to_array(current_setting('p2.check19_report', true), E'\n')) as line;

-- Throw every test change away.
rollback;
