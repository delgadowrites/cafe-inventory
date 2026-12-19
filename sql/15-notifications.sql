-- =====================================================================
-- 15-notifications.sql  (issue #87, Package 3)
-- Run once in the Supabase SQL Editor for the LIVE "cafe-inventory"
-- project. Safe to run while the phones are in use: staff see no change,
-- and NOTHING is texted or emailed (both switches start off, and nothing
-- sends anything until the functions from #88 / #89 and the jobs from
-- 16-notification-jobs.sql exist). Then run 15-check.sql (all PASS).
-- =====================================================================
--
-- What this does:
-- Sets up the database side of Package 3 (texts when an item runs Out,
-- an Out/Low email at 6:30 am and 2:30 pm):
--   1. `notification_recipients`: who gets texts and/or emails.
--   2. `notification_settings`: ONE row, the master switches (texts on /
--      off, emails on / off) and the most alert texts allowed per hour.
--      Both switches start OFF.
--   3. `alerts`: one row each time an item becomes Out. The send-alerts
--      function (#88) turns pending rows into texts.
--   4. `sms_log`: one row per text sent (or tried): for the hourly limit
--      and as a record.
--   5. `report_runs`: one row per 6:30 / 2:30 email, so the same report
--      is never sent twice.
--   6. Permissions: none at all for app users, on all five tables.
--   7. A trigger on `items`: when an item's status becomes 'out' (from
--      'low', 'good' or anything else), add a pending `alerts` row with
--      the item's name and list. Tapping Out again on an item that's
--      already Out adds nothing. Counts (quantity 0) and taps both end up
--      here, because both are copied onto `items` by the counts trigger
--      from 08. Archived items (active false) never make an alert.
--
-- To add a recipient (after this file ran), in the SQL Editor. The phone
-- must be +1 and 10 digits, no spaces or dashes. Leave phone or email
-- as null if they shouldn't get that one. sms_alerts = texts on Out,
-- email_reports = the 6:30 / 2:30 email.
--
--   insert into public.notification_recipients (name, phone, email, sms_alerts, email_reports) values ('Colin', '+15855550123', 'name@example.com', true, true);
--
-- To stop someone getting anything, without losing the row:
--   update public.notification_recipients set active = false where name = 'Colin';
--
-- The switches (both off until launch, see issue #90):
--   update public.notification_settings set sms_enabled = true, updated_at = now();
--   update public.notification_settings set email_enabled = true, updated_at = now();
--
-- Running it twice: the second run stops at "relation
-- notification_recipients already exists", and because the whole file
-- runs as one transaction (begin ... commit), nothing changes.
--
-- To undo it: 15-notifications-undo.sql (run 16-notification-jobs-undo.sql
-- first if 16 ran). The recipients, alerts and logs are lost.

begin;

-- ---------------------------------------------------------------------
-- 1. `notification_recipients`: who gets texts and emails
-- ---------------------------------------------------------------------
create table public.notification_recipients (
  -- Running number, made up by the database.
  id            bigint      generated always as identity primary key,
  -- Who, e.g. 'Colin'. Only for reading the table.
  name          text        not null,
  -- Mobile number in the form +1 and 10 digits, e.g. '+15855550123'
  -- (US only). Empty for someone who only gets emails. Anything else
  -- (spaces, dashes, a missing +1) is refused.
  phone         text        check (phone ~ '^\+1[0-9]{10}$'),
  -- Email address. Empty for someone who only gets texts.
  email         text,
  -- true = gets a text when an item runs Out (needs a phone).
  sms_alerts    boolean     not null default false,
  -- true = gets the 6:30 am and 2:30 pm email (needs an email).
  email_reports boolean     not null default false,
  -- false = gets nothing, but the row (and its sms_log history) stays.
  active        boolean     not null default true,
  -- When the row was added.
  added_at      timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 2. `notification_settings`: the switches (exactly one row)
-- ---------------------------------------------------------------------
-- The id can only be 1, so a second row can never be added.
create table public.notification_settings (
  id             integer     primary key default 1 check (id = 1),
  -- Master switch for texts. While false, the send-alerts function
  -- marks every pending alert 'skipped' and texts nobody, so switching
  -- on later never sends a pile of old alerts.
  sms_enabled    boolean     not null default false,
  -- Master switch for the 6:30 / 2:30 email.
  email_enabled  boolean     not null default false,
  -- The most alert texts (and "many items" summaries) per 60 minutes,
  -- counted over all recipients. Protects the phones and the Twilio bill
  -- from a bad walk or someone tapping Out on everything.
  sms_hourly_cap integer     not null default 10
                 check (sms_hourly_cap between 1 and 100),
  -- When a switch was last changed (set it in the update, see header).
  updated_at     timestamptz not null default now()
);

-- The one row: both switches off, cap 10.
insert into public.notification_settings (id) values (1);

-- ---------------------------------------------------------------------
-- 3. `alerts`: one row each time an item becomes Out
-- ---------------------------------------------------------------------
create table public.alerts (
  id          bigint      generated always as identity primary key,
  -- Which item. No cascade: an item with alerts can't be deleted (they
  -- are archived instead, so this doesn't get in the way).
  item_id     uuid        not null references public.items(id),
  -- The item's list and name AT THE TIME, so the text is right even if
  -- the item is renamed or moved later. kitchen / foh / shared.
  area        text        not null,
  item_name   text        not null,
  -- When the item became Out.
  created_at  timestamptz not null default now(),
  -- pending  waiting for the send-alerts function
  -- sent     texted to every recipient
  -- failed   gave up after 3 tries (see last_error)
  -- skipped  texts were switched off at the time
  status      text        not null default 'pending'
              check (status in ('pending', 'sent', 'failed', 'skipped')),
  -- How many times sending was tried and didn't work.
  attempts    integer     not null default 0,
  -- When it was sent.
  sent_at     timestamptz,
  -- The last error from Twilio (or 'texts switched off').
  last_error  text
);

-- Makes "pending alerts, oldest first" fast (the every-minute job and
-- the function both ask this).
create index alerts_status_created_at_idx
  on public.alerts (status, created_at);

-- ---------------------------------------------------------------------
-- 4. `sms_log`: one row per text sent or tried
-- ---------------------------------------------------------------------
create table public.sms_log (
  id           bigint      generated always as identity primary key,
  -- Who it went to. Stays readable if that recipient is set inactive.
  recipient_id bigint      references public.notification_recipients(id),
  -- The text itself.
  body         text        not null,
  -- alert    a text listing Out items
  -- summary  the "many items were marked Out" text (hourly limit hit)
  -- test     a test-mode text (not counted for the hourly limit)
  kind         text        not null check (kind in ('alert', 'summary', 'test')),
  created_at   timestamptz not null default now(),
  -- Twilio's id for the message when it was accepted, or the error.
  twilio_sid   text,
  error        text
);

-- Makes "texts in the last 60 minutes" fast (the hourly limit).
create index sms_log_created_at_idx
  on public.sms_log (created_at);

-- ---------------------------------------------------------------------
-- 5. `report_runs`: one row per 6:30 / 2:30 email
-- ---------------------------------------------------------------------
create table public.report_runs (
  id         bigint      generated always as identity primary key,
  -- Which report, in New York time, e.g. '2026-12-20 06:30'. Unique:
  -- the daily-report function adds this row BEFORE sending, so a second
  -- run for the same slot is refused and sends nothing.
  slot       text        not null unique,
  created_at timestamptz not null default now(),
  -- How many recipients it went to, and any error.
  sent_to    integer     not null default 0,
  error      text
);

-- ---------------------------------------------------------------------
-- 6. Permissions: none for app users, on all five tables
-- ---------------------------------------------------------------------
-- Supabase may give `anon` and `authenticated` every privilege on a new
-- table and its id counter; take them all away and give nothing back
-- (as in 13). Row Level Security on with no policies: even with a right,
-- no row could be seen or added. Phone numbers and emails stay out of
-- reach of the app. The functions from #88 / #89 use the service role,
-- which skips RLS; the trigger in part 7 runs with the owner's rights;
-- Carlos reads and edits them as owner (Table Editor or SQL Editor).
revoke all on table public.notification_recipients from anon, authenticated;
revoke all on table public.notification_settings   from anon, authenticated;
revoke all on table public.alerts                  from anon, authenticated;
revoke all on table public.sms_log                 from anon, authenticated;
revoke all on table public.report_runs             from anon, authenticated;

revoke all on sequence public.notification_recipients_id_seq from anon, authenticated;
revoke all on sequence public.alerts_id_seq                  from anon, authenticated;
revoke all on sequence public.sms_log_id_seq                 from anon, authenticated;
revoke all on sequence public.report_runs_id_seq             from anon, authenticated;

alter table public.notification_recipients enable row level security;
alter table public.notification_settings   enable row level security;
alter table public.alerts                  enable row level security;
alter table public.sms_log                 enable row level security;
alter table public.report_runs             enable row level security;

-- ---------------------------------------------------------------------
-- 7. The trigger: an item becomes Out -> one pending alert
-- ---------------------------------------------------------------------
-- Runs AFTER the item is saved, so a refused save adds nothing.
--
-- `after update of status`: runs for every save that sets `status`.
-- That's every count and tap (the counts trigger from 08 sets status,
-- quantity and updated_at on the item), and the old direct status save
-- while it still exists (before 10).
--
-- `security definer`: runs with the rights of the file's owner (Carlos),
-- so it can add a row to `alerts`, which app users can't touch.
-- `set search_path = ''` (as in 02, 08, 11 and 13): every name is
-- written in full, so nothing else can be swapped in.
--
-- If anything here went wrong, the count or tap would be refused too.
-- It only adds one small row, so that shouldn't happen.
create function public.items_alert_on_out()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- Only when the item has JUST become Out (it wasn't Out before), and
  -- only for items on the lists (not archived). `is distinct from` also
  -- works if the old status were empty.
  if new.status = 'out'
     and old.status is distinct from 'out'
     and new.active then
    insert into public.alerts (item_id, area, item_name)
    values (new.id, new.area, new.name);
  end if;

  return null;  -- the return value of an AFTER trigger is ignored
end;
$$;

revoke execute on function public.items_alert_on_out() from public, anon, authenticated;

create trigger items_alert_on_out
  after update of status on public.items
  for each row
  execute function public.items_alert_on_out();

commit;

-- ---------------------------------------------------------------------
-- Optional checks (run after the file)
-- ---------------------------------------------------------------------
-- The settings: expect ONE row: sms_enabled false, email_enabled false,
-- sms_hourly_cap 10.
select id, sms_enabled, email_enabled, sms_hourly_cap from public.notification_settings;

-- Rights on the five tables for app users: expect 0 rows.
select table_name, grantee, privilege_type
from information_schema.role_table_grants
where table_schema = 'public'
  and table_name in ('notification_recipients', 'notification_settings',
                     'alerts', 'sms_log', 'report_runs')
  and grantee in ('anon', 'authenticated');

-- Policies on the five tables: expect 0 rows (none on purpose).
select tablename, policyname from pg_policies
where schemaname = 'public'
  and tablename in ('notification_recipients', 'notification_settings',
                    'alerts', 'sms_log', 'report_runs');

-- Triggers on items: expect items_alert_on_out (AFTER UPDATE OF status),
-- plus items_log_change (13) and the two from 08
-- (items_set_updated_at, items_tracking_or_low_at_changed).
select t.tgname as trigger_name, pg_get_triggerdef(t.oid) as definition
from pg_trigger t
where t.tgrelid = 'public.items'::regclass
  and not t.tgisinternal
order by 1;
