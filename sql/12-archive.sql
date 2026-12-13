-- =====================================================================
-- 12-archive.sql  (issue #69, Package 2)
-- Run once in the Supabase SQL Editor for the LIVE "cafe-inventory"
-- project, AFTER 11-managers.sql and BEFORE any Package 2 code goes
-- live. Safe to run while the phones run today's code: staff see no
-- change.
-- =====================================================================
--
-- What this does:
-- Adds an on/off switch to every item, `active`. Managers will "archive"
-- an item they no longer stock (active = false) instead of deleting it,
-- so its count history in `counts` stays, and they can restore it later.
-- Once the Package 2 code is live (issue #71), the staff lists show only
-- active items.
--
-- Every item that exists now gets active = true, so nothing disappears.
--
-- Why it's safe with the live app:
-- Today's staff app asks for named columns only (id, name, category,
-- sort_order, status, updated_at, area, quantity, unit, low_at,
-- tracking), so a new column is simply ignored. Nothing in today's app
-- writes to `items`.
--
-- Why `status`, `quantity` and `updated_at` don't change:
-- Adding a column is not an update of the rows: the database just
-- records "every row has true here". No update trigger runs, so the time
-- rule from 08 doesn't touch `updated_at` ("Updated 2h ago" stays
-- right), and the quantity and status triggers from 08 don't run either.
--
-- Running it twice: the second run stops at "column active ... already
-- exists", and because the whole file runs as one transaction
-- (begin ... commit), nothing changes.
--
-- To undo it: 12-archive-undo.sql (read its header first).

begin;

-- ---------------------------------------------------------------------
-- 1. The `active` switch
-- ---------------------------------------------------------------------
-- true  = on the staff lists (every item, to start with).
-- false = archived: off the staff lists, history kept.
-- Never empty: a new item gets true unless it says otherwise.
alter table public.items
  add column active boolean not null default true;

commit;

-- ---------------------------------------------------------------------
-- Optional checks (run after the file)
-- ---------------------------------------------------------------------
-- The column: expect active | boolean | NO | true.
select column_name, data_type, is_nullable, column_default
from information_schema.columns
where table_schema = 'public' and table_name = 'items'
  and column_name = 'active';

-- Every item is active: expect one line, active = true, with the full
-- item count (96 on Dec 12, 2026, unless items were added since).
select active, count(*) as items
from public.items
group by active;
