-- HOW TO RUN
--   1. Highlight only one query (e.g. query 9, from its "select" line
--      down to its ";") and click Run. Never the whole file: the
--      editor would show only the last query's result.
--   2. Expect: a table of results (query 4: no rows = all good;
--      query 9: no rows = no alerts, text errors or emails yet).
--   3. If Supabase warns about RLS: won't happen (every query only
--      reads; nothing is created).
--   4. Checks after commit; : none. There is no commit: nothing here
--      changes anything.
-- =====================================================================
-- daily-check.sql  (issue #57, Package 5; query 8: issue #75, Package 2;
--                   query 9: issue #89, Package 3)
-- Safe to run any time: changes nothing.
-- Read-only health check for the Cafe Inventory app, for the Supabase
-- SQL Editor every weekday morning, and for setting real Low lines
-- after the tuning week.
-- =====================================================================
--
-- READ-ONLY: every query here is a SELECT (with WITH and window
-- functions). Nothing is written, changed or deleted.
--
-- HOW TO RUN: the SQL Editor shows the result of the LAST query it runs.
-- So highlight ONE query (from its first line, "select" or "with", down
-- to its ";"), then press Run.
--
--   Query 1   Summary per list                   -> every day
--   Query 2   What's Out or Low right now        -> every day
--   Query 3   New phones (anonymous sign-ins)    -> every day / when odd
--   Query 4   Sanity check (empty = all good)    -> every day after
--                                                   launch, then weekly
--   Query 5   Activity per day (did the walks happen?)  -> every day
--   Query 6   Tuning week: usage of counted items      -> after the week
--   Query 6b  Tuning week: every rise (restocks)       -> with query 6
--   Query 7   Tuning week: tapped items' history       -> after the week
--   Query 8   Item changes in the last 7 days (managers) -> weekly / when
--                                                   something looks odd
--   Query 9   Notifications: alerts and text errors in the last 7 days,
--             and the last 10 report emails     -> every day after
--                                                   Package 3 launch
--
-- Times are shown in New York time.
--
-- TUNING START (queries 6, 6b and 7): each of the three starts with the
-- same marked line, "-- ▶ TUNING START", so each still runs on its own.
-- Its default is "7 days ago". After the launch walk, set all three to
-- the walk's start time (search for "TUNING START" to find them).
--
-- Words used below:
--   counted item  tracking 'count': saved as a number on the stepper
--   tapped item   tracking 'tap': saved with Out / Low / Good buttons
--   save          one row in `counts` (a count or a tap), the history


-- ---------------------------------------------------------------------
-- Query 1: Summary per list (kitchen, front of house)
-- ---------------------------------------------------------------------
-- One row per list, each INCLUDING the Shared items (Salt, Black Pepper,
-- Honey), since both lists show them. So the two rows add up to more
-- than the number of items.
--   out / low / good     items in each status right now
--   counted / tapped     how many items are saved each way (after
--                        09: 53 counted and 43 tapped in all; the
--                        Shared ones show in both rows)
--   not_counted_yet      counted items that have never had a number
--   saved_last_24h       items saved (counted or tapped) in the last day
--   last_save            the most recent save on that list
-- What normal looks like, the morning after a shift:
--   not_counted_yet 0 (after the launch walk), saved_last_24h close to
--   items (the closing walk was done), last_save last night.
-- Warning signs: not_counted_yet above 0 after launch (items skipped),
-- saved_last_24h = 0 (nobody used that list), last_save days old.
select
  lists.list,
  count(*)                                                       as items,
  count(*) filter (where i.status = 'out')                       as out,
  count(*) filter (where i.status = 'low')                       as low,
  count(*) filter (where i.status = 'good')                      as good,
  count(*) filter (where i.tracking = 'count')                   as counted,
  count(*) filter (where i.tracking = 'tap')                     as tapped,
  count(*) filter (where i.tracking = 'count' and i.quantity is null)
                                                                 as not_counted_yet,
  count(*) filter (where i.updated_at > now() - interval '24 hours')
                                                                 as saved_last_24h,
  to_char(max(i.updated_at) at time zone 'America/New_York',
          'Dy Mon DD, HH12:MI AM')                               as last_save
from (values ('kitchen'), ('foh')) as lists (list)
join public.items as i
  on i.area in (lists.list, 'shared')
group by lists.list
order by lists.list desc;  -- kitchen first, then foh


-- ---------------------------------------------------------------------
-- Query 2: What's Out or Low right now (the shopping list, with ages)
-- ---------------------------------------------------------------------
-- Out first, then Low; by list and shelf order.
--   hours_since_save  hours since the item was last saved (counted or
--                     tapped). Re-saving refreshes it, so it's "since the
--                     last check", not "since it first ran out" (query 7
--                     and the history answer that).
--   count             counted items only: what's left, e.g. "1 gallon",
--                     "0 boxes", or "Not counted yet". Empty for tapped
--                     items.
-- Watch for: the same item Out several mornings in a row (the shopping
-- run isn't catching it), and lots of Low with nothing Out (Low is
-- working as an early warning, which is the goal).
select
  area,
  category,
  name,
  status,
  round(extract(epoch from (now() - updated_at)) / 3600)         as hours_since_save,
  case
    when tracking <> 'count' then null
    when quantity is null then 'Not counted yet'
    else quantity::text || coalesce(' ' ||
      case
        when nullif(unit, '') is null then null           -- no unit: just the number
        when quantity = 1 then unit                       -- "1 gallon"
        when unit ~* '(s|x|ch|sh)$' then unit || 'es'     -- "0 boxes", "2 pouches"
        else unit || 's'                                  -- "3 gallons"
      end, '')
  end                                                            as count
from public.items
where status in ('out', 'low')
order by
  case status when 'out' then 1 else 2 end,  -- Out first, then Low
  area,
  sort_order;


-- ---------------------------------------------------------------------
-- Query 3: New phones per day (anonymous sign-ins), last 14 days
-- ---------------------------------------------------------------------
-- Each phone/browser signs in anonymously once, the first time it opens
-- the app. A new user = a new phone, a private tab, or cleared browser
-- data.
-- Normal: 0 most days; a few when new staff start, or when someone tests
-- a local copy in a new browser.
-- Warning sign: several new users in a short time with nobody new on
-- staff. That's the pattern from the Nov 23 first-load incident (4 users
-- created in about 30 minutes: sign-ins worked, but the replies didn't
-- reach the phones). Then check the API logs (see the note at the end).
-- The SQL Editor runs as an admin, so it can read the auth.users table;
-- the app itself can't.
select
  to_char(created_at at time zone 'America/New_York', 'Dy Mon DD') as day,
  count(*)                                                       as new_phones,
  to_char(min(created_at) at time zone 'America/New_York', 'HH12:MI AM')
                                                                 as first,
  to_char(max(created_at) at time zone 'America/New_York', 'HH12:MI AM')
                                                                 as last
from auth.users
where is_anonymous
  and created_at > now() - interval '14 days'
group by 1, date_trunc('day', created_at at time zone 'America/New_York')
order by date_trunc('day', created_at at time zone 'America/New_York') desc;


-- ---------------------------------------------------------------------
-- Query 4: Sanity check. EMPTY RESULT = all good.
-- ---------------------------------------------------------------------
-- Lists anything that shouldn't be there. Every line is a problem:
--   status doesn't match count  a counted item whose status isn't what
--                               its count and Low line give (0 = out,
--                               1 up to low_at = low, above = good).
--                               Expected only for items tapped the old
--                               way before launch, until the launch
--                               walk counts them.
--   tapped item has a quantity  a tapped item with a number (the
--                               database should never allow this)
--   save from the wrong list    a `counts` row whose list doesn't fit
--                               its item (a kitchen item saved from
--                               foh, or the other way round; Shared
--                               items may come from either). Can also
--                               show up if an item's area was changed
--                               by hand after it was saved.
--   duplicate name              the same item twice in one area
--   duplicate position          two items in one area with the same
--                               sort_order
--   category in 2 areas         a category name used by two areas
--                               (e.g. a kitchen item typed into an FOH
--                               category by mistake)
-- Run it every morning for the first days after launch (the launch
-- checklist, #58, asks for it), then weekly or after adding items.
select 'status doesn''t match count' as problem, area,
       name || ': ' || quantity || ' (Low line ' || low_at || ') but ' || status as detail
from public.items
where tracking = 'count'
  and quantity is not null
  and status <> case
                  when quantity = 0      then 'out'
                  when quantity <= low_at then 'low'
                  else                         'good'
                end

union all

select 'tapped item has a quantity', area, name || ': ' || quantity
from public.items
where tracking = 'tap'
  and quantity is not null

union all

select 'save from the wrong list', i.area,
       i.name || ' saved from ' || c.area || ', '
         || to_char(c.created_at at time zone 'America/New_York', 'Dy Mon DD, HH12:MI AM')
from public.counts as c
join public.items as i on i.id = c.item_id
where i.area <> 'shared'
  and c.area <> i.area

union all

select 'duplicate name', area, string_agg(name, ', ')
from public.items
group by area, lower(trim(name))  -- "Oat Milk" and "oat milk " count as the same
having count(*) > 1

union all

select 'duplicate position', area, sort_order::text || ' (' || string_agg(name, ', ') || ')'
from public.items
group by area, sort_order
having count(*) > 1

union all

select 'category in 2 areas', string_agg(distinct area, ' + '), category
from public.items
group by category
having count(distinct area) > 1

order by 1, 2, 3;


-- ---------------------------------------------------------------------
-- Query 5: Activity per day, last 14 days (did the walks happen?)
-- ---------------------------------------------------------------------
-- From the history: one row per day and list.
--   count_saves   counted items saved (✓ Save)
--   tap_saves     tapped items saved (Out / Low / Good)
--   items_saved   how many different items were saved that day
--   first_save / last_save   when the first and last save happened
-- What normal looks like: a row for each list on every open day, with
-- items_saved close to the list's size (a full walk), and last_save at
-- closing time. A day missing from the list = nothing was saved that
-- day on any list. Shared items count under the list they were saved
-- from.
select
  to_char(date_trunc('day', local_time), 'Dy Mon DD')           as day,
  area                                                           as list,
  count(*) filter (where quantity is not null)                   as count_saves,
  count(*) filter (where quantity is null)                       as tap_saves,
  count(distinct item_id)                                        as items_saved,
  to_char(min(local_time), 'HH12:MI AM')                         as first_save,
  to_char(max(local_time), 'HH12:MI AM')                         as last_save
from (
  select item_id, quantity, area,
         created_at at time zone 'America/New_York' as local_time
  from public.counts
  where created_at > now() - interval '14 days'
) as recent
group by date_trunc('day', local_time), area
order by date_trunc('day', local_time) desc, area desc;  -- kitchen, then foh


-- ---------------------------------------------------------------------
-- Query 6: Tuning week: how fast each counted item is used
-- ---------------------------------------------------------------------
-- For every counted item, from the TUNING START time below:
--   used          the sum of every DROP between one count and the next
--                 (e.g. 5 -> 3 -> 4 -> 1 used 2 + 3 = 5). Rises are
--                 never subtracted.
--   rises         how many times the count went UP (a restock, or a
--                 correction). See 6b for each one.
--   latest        the count now
--   low_at        the Low line now
--   unit          the unit for 1
--   used_per_day  used / days since the start (at least 1 day)
--   counts_saved  how many counts were saved in that time
-- Only counts saved after the start are compared; the first one is the
-- starting point. Sorted by used_per_day, highest first: those items
-- need the highest Low lines.
-- Reading it: a good Low line is roughly what's used between two
-- shopping runs (used_per_day x days between runs), plus a little
-- spare. Items with 0 counts_saved weren't counted in that time.
with settings as (
  -- ▶ TUNING START (same line in 6, 6b and 7). Default: 7 days ago.
  --   After the launch walk, use its start time instead, e.g.:
  --   select timestamptz '2026-12-14 07:30 America/New_York' as since
  select now() - interval '7 days' as since
),
history as (
  -- Every count since the start, with the count saved just before it
  -- (for the same item).
  select c.item_id,
         c.quantity,
         lag(c.quantity) over (partition by c.item_id
                               order by c.created_at, c.id) as previous
  from public.counts as c
  where c.created_at >= (select since from settings)
    and c.quantity is not null
),
per_item as (
  select item_id,
         coalesce(sum(previous - quantity) filter (where quantity < previous), 0) as used,
         count(*) filter (where quantity > previous)                                 as rises,
         count(*)                                                                    as counts_saved
  from history
  group by item_id
)
select
  i.area,
  i.category,
  i.name,
  coalesce(p.used, 0)                                            as used,
  coalesce(p.rises, 0)                                           as rises,
  i.quantity                                                     as latest,
  i.low_at,
  i.unit,
  round((coalesce(p.used, 0)
         / greatest(extract(epoch from (now() - s.since)) / 86400.0, 1.0))::numeric, 2)
                                                                 as used_per_day,
  coalesce(p.counts_saved, 0)                                    as counts_saved
from public.items as i
cross join settings as s
left join per_item as p on p.item_id = i.id
where i.tracking = 'count'
order by used_per_day desc, i.area, i.sort_order;


-- ---------------------------------------------------------------------
-- Query 6b (optional): Tuning week: every rise, one row each
-- ---------------------------------------------------------------------
-- Every time a counted item's count went UP since the TUNING START:
-- from -> to, how many were added, when, and from which list. Use it to
-- check that the rises in query 6 are real restocks (they line up with
-- deliveries or shopping runs) and not miscounts (e.g. 3 -> 30 -> 3).
with settings as (
  -- ▶ TUNING START (same line in 6, 6b and 7). Default: 7 days ago.
  --   After the launch walk, use its start time instead, e.g.:
  --   select timestamptz '2026-12-14 07:30 America/New_York' as since
  select now() - interval '7 days' as since
),
history as (
  select c.item_id,
         c.quantity,
         c.area,
         c.created_at,
         lag(c.quantity) over (partition by c.item_id
                               order by c.created_at, c.id) as previous
  from public.counts as c
  where c.created_at >= (select since from settings)
    and c.quantity is not null
)
select
  i.area,
  i.name,
  h.previous                                                     as from_count,
  h.quantity                                                     as to_count,
  h.quantity - h.previous                                        as added,
  i.unit,
  to_char(h.created_at at time zone 'America/New_York', 'Dy Mon DD, HH12:MI AM')
                                                                 as saved_at,
  h.area                                                         as saved_from
from history as h
join public.items as i on i.id = h.item_id
where h.quantity > h.previous
order by h.created_at desc;


-- ---------------------------------------------------------------------
-- Query 7: Tuning week: tapped items' history
-- ---------------------------------------------------------------------
-- For every tapped item, since the TUNING START:
--   times_low   how many saves were Low
--   times_out   how many saves were Out
--   last_out    when it was last saved as Out (empty = never)
--   status_now  its status now
-- Every save counts, so re-tapping Low on each walk adds up: 5 Low in a
-- week with daily walks means "Low most days". Sorted by times_out,
-- then times_low: the items at the top run out most, so they're the
-- ones to buy earlier (or to switch to counting, in a later file).
with settings as (
  -- ▶ TUNING START (same line in 6, 6b and 7). Default: 7 days ago.
  --   After the launch walk, use its start time instead, e.g.:
  --   select timestamptz '2026-12-14 07:30 America/New_York' as since
  select now() - interval '7 days' as since
)
select
  i.area,
  i.category,
  i.name,
  count(c.id) filter (where c.status = 'low')                    as times_low,
  count(c.id) filter (where c.status = 'out')                    as times_out,
  to_char((max(c.created_at) filter (where c.status = 'out'))
            at time zone 'America/New_York', 'Dy Mon DD, HH12:MI AM')
                                                                 as last_out,
  i.status                                                       as status_now
from public.items as i
cross join settings as s
left join public.counts as c
  on c.item_id = i.id
 and c.created_at >= s.since
 and c.quantity is null  -- taps only
where i.tracking = 'tap'
group by i.id, i.area, i.category, i.name, i.status, i.sort_order
order by times_out desc, times_low desc, i.area, i.sort_order;


-- ---------------------------------------------------------------------
-- Query 8: Item changes in the last 7 days (Package 2)
-- ---------------------------------------------------------------------
-- What managers (and Carlos, in the SQL Editor) changed about items,
-- from the `item_changes` log (sql/13), newest first. Staff counts and
-- taps are never in this log: they're in `counts` (queries 5-7).
--   changed_at   when, in New York time
--   action       add      a new item
--                edit     name, list, category, position, unit, Low
--                         line or counted / tapped changed (a Move up /
--                         Move down is two edits: one per item swapped)
--                archive  taken off the lists
--                restore  back on the lists
--   item         the item's name after the change
--   who          the manager's name from `managers`; "Carlos (SQL
--                Editor)" when the log has no account (a change made in
--                the SQL Editor or Table Editor); the account's email if
--                it's no longer a manager
--   changed      which of the eight fields changed, with old -> new,
--                e.g. "unit: quarts -> quart". For an add: "new item".
-- What normal looks like: a few rows after a manager session, none on
-- most days. Warning signs: changes nobody remembers making, or many
-- archives at once.
-- To look further back, change '7 days' below.
select
  to_char(c.changed_at at time zone 'America/New_York', 'Dy Mon DD, HH12:MI AM')
                                                                 as changed_at,
  c.action,
  c.after ->> 'name'                                             as item,
  case
    when c.changed_by is null then 'Carlos (SQL Editor)'
    else coalesce(m.name, u.email, c.changed_by::text)
  end                                                            as who,
  case
    when c.action = 'add' then 'new item'
    else (
      select string_agg(
               f.field || ': ' ||
               coalesce(c.before ->> f.field, '(empty)') || ' -> ' ||
               coalesce(c.after  ->> f.field, '(empty)'),
               '; ' order by f.n)
      from (values
              (1, 'name'), (2, 'area'), (3, 'category'), (4, 'sort_order'),
              (5, 'unit'), (6, 'low_at'), (7, 'tracking'), (8, 'active')
           ) as f(n, field)
      where c.before -> f.field is distinct from c.after -> f.field
    )
  end                                                            as changed
from public.item_changes as c
left join public.managers as m on m.user_id = c.changed_by
left join auth.users      as u on u.id = c.changed_by
where c.changed_at >= now() - interval '7 days'
order by c.changed_at desc, c.id desc;


-- ---------------------------------------------------------------------
-- Query 9: Notifications (Package 3)
-- ---------------------------------------------------------------------
-- HOW TO RUN: highlight only query 9 (from "select" down to its ";")
-- and click Run. Read-only; needs sql/15 to have run.
--
-- Three kinds of rows in one table, in this order (the `part` column):
--   1 alert        every alert of the last 7 days (sql/15 makes one
--                  each time an item becomes Out), newest first.
--                    what      the item's name at the time
--                    list      kitchen / foh / shared
--                    status    pending  waiting for send-alerts
--                              sent     texted (or covered by the
--                                       hourly "many items" text)
--                              failed   3 tries, nobody's text accepted
--                              skipped  texts switched off, or nobody
--                                       to text (see error)
--                    attempts  failed tries so far
--   2 text error   every text of the last 7 days that Twilio refused
--                  (sms_log rows with an error), newest first.
--                    what      who it was for (recipient's name)
--                    list      the kind of text: alert / summary / test
--   3 email        the last 10 report emails (report_runs), newest
--                  first, whatever their age.
--                    what      the slot, e.g. "2026-12-20 06:30"
--                    sent_to   how many people it went to
-- What normal looks like after launch: alerts 'sent', no text errors,
-- an email row for every 6:30 and 2:30 with sent_to = the number of
-- email recipients and no error.
-- Warning signs: alerts still 'pending' minutes after they were made
-- (the every-minute job or send-alerts isn't running), 'failed' alerts,
-- any text error, an email row with an error or sent_to 0, or a missing
-- 6:30 / 2:30 (the hourly job didn't run, or emails are switched off).
-- A text Twilio accepted but couldn't deliver (e.g. 30034) is NOT a
-- text error here: check Twilio Console -> Monitor -> Messaging logs.
-- Before Package 3's launch: no rows, or only test rows.
select
  part,
  to_char(sort_time at time zone 'America/New_York', 'Dy Mon DD, HH12:MI AM')
                                                                 as at_new_york,
  what, list, status, attempts, sent_to, error
from (
  -- 1. Alerts, last 7 days.
  select '1 alert'                                               as part,
         a.created_at                                            as sort_time,
         a.item_name                                             as what,
         a.area                                                  as list,
         a.status                                                as status,
         a.attempts                                              as attempts,
         null::integer                                           as sent_to,
         a.last_error                                            as error
  from public.alerts as a
  where a.created_at >= now() - interval '7 days'

  union all

  -- 2. Texts that Twilio refused, last 7 days.
  select '2 text error',
         l.created_at,
         coalesce(r.name, 'recipient ' || l.recipient_id, '(no recipient)'),
         l.kind,
         null,
         null,
         null,
         l.error
  from public.sms_log as l
  left join public.notification_recipients as r on r.id = l.recipient_id
  where l.error is not null
    and l.created_at >= now() - interval '7 days'

  union all

  -- 3. The last 10 report emails (the limit needs its own select).
  select '3 email', e.created_at, e.slot, null, null, null, e.sent_to, e.error
  from (
    select rr.created_at, rr.slot, rr.sent_to, rr.error
    from public.report_runs as rr
    order by rr.created_at desc
    limit 10
  ) as e
) as notifications
order by part, sort_time desc;


-- ---------------------------------------------------------------------
-- Errors: where they are (not in this file)
-- ---------------------------------------------------------------------
-- The database never sees most errors: a save that fails on weak Wi-Fi
-- never reaches it. What Supabase does keep is a log of requests that
-- arrived, including refused ones (status 400 and up, e.g. "counted
-- item needs a quantity"):
--   Dashboard -> Logs (API / edge logs) -> filter by status.
-- The free tier keeps logs for only about 1 day, so check them the same
-- morning if Query 3 or staff reports look odd.
