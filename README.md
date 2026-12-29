# Cafe Inventory Tracker

A phone app for the cafe's stock lists: one for the kitchen, one for the barista station (front of house, FOH). Staff mark each item **Out**, **Low** or **Good**, and the GM uses each list's Dashboard as a shopping list.

- **Kitchen list:** https://delgadowrites.github.io/cafe-inventory/
- **Front-of-house list:** https://delgadowrites.github.io/cafe-inventory/?area=foh
- **Manager page:** https://delgadowrites.github.io/cafe-inventory/manage.html (managers only, with email and password; see [Managers](#managers))
- **Printable QR signs:** kitchen wall https://delgadowrites.github.io/cafe-inventory/qr.html, barista station https://delgadowrites.github.io/cafe-inventory/qr.html?area=foh
- **Home-screen install guide:** https://delgadowrites.github.io/cafe-inventory/docs/install.html (see [Home-screen app](#home-screen-app))
- **PRD:** [docs/PRD.md](docs/PRD.md)
- **Launch checklist:** [docs/launch-checklist.md](docs/launch-checklist.md)

## What it does

- **Two lists in one app.** The link decides which one: no `?area` opens **Kitchen Inventory**, `?area=foh` opens **Front of House Inventory**. Each list shows only its own items, plus the **Shared** items (Salt, Black Pepper, Honey: one container each, used by both teams) under a "Shared" heading at the bottom. A Shared item has **one status**: a tap in either list shows in the other after a refresh. A mistyped link (e.g. `?area=bar`) shows an "Unknown area" screen with links to both lists, and loads and saves nothing.
- Opens with no login. **Each phone reopens on the tab it was last on** (Count or Dashboard); a phone opening it for the first time starts on **Count**. Only the tab is remembered, on that phone, and separately for each list. Every item in the list is listed under its category heading, in shelf order.
- Each item has **Out / Low / Good** buttons and shows how long ago it was last updated ("just now", "15m ago", "2h ago", "3d ago").
- A tap is saved to the database first. The highlight moves only when the save worked. If it didn't (bad wifi), the item says **"Didn't save, tap again"**.
- The **Count** list reloads whenever it comes back into view: when the phone returns to the page (from another app, or after unlocking) and when you switch from Dashboard back to Count. Items being saved, or showing "Didn't save", are left as they are. If the reload fails, the list stays and a yellow bar says it couldn't be refreshed, with a **Try again** button.
- The **Dashboard** tab lists everything that's **Out** (red), then **Low** (yellow), then **Good** (green), grouped by category. It loads fresh every time you open it, **Refresh** reloads it, and it reloads by itself when the phone comes back to the page (like Count). If that reload fails, the list stays and the same yellow "Couldn't refresh" bar appears.
- **Headings fold.** On **Count**, tap a category heading to collapse or expand it. Every heading shows a summary, e.g. "Dairy (6) · 1 Out · 2 Low", so a collapsed category never hides a problem. If a save in that category failed, the heading also flags it in red, e.g. "Dairy (6) · 1 Out · **1 didn't save**", until the retry saves. On the **Dashboard**, **Good** starts collapsed ("Good (38) ▸") and Out and Low start open; tap any heading to open or close it.
  - What's open or closed is never saved on the phone. Reloading the page, or switching tabs, puts the tab you open back to its defaults (Count: all expanded; Dashboard: Good closed). Leaving the app and coming back keeps everything as it was, including where you'd scrolled to.
- Every phone sees the same statuses: the database is the one source of truth.

## How to use it

### Kitchen staff (end of shift)
1. Scan the QR code on the wall. The app opens on **Count** (it reopens on the tab your phone used last, so tap **Count** if it shows the Dashboard).
2. Walk the shelves in order and tap **Out**, **Low** or **Good** for each item. When a shelf is done, you can tap its category heading to fold it away.
3. If an item is still fine, tap **Good** again anyway. That refreshes its time, so the GM knows it was checked tonight.
4. If you see **"Didn't save, tap again"**, tap the same button again. Wait for the ✓ to move before going on.

### Baristas (front of house)
1. Scan the QR code at the barista station. It opens **Front of House Inventory**.
2. The rest is the same as the kitchen walk above: tap **Out**, **Low** or **Good** for each item, tap **Good** again on items that are still fine, and re-tap if you see **"Didn't save, tap again"**.
3. Salt, Black Pepper and Honey are under **Shared** at the bottom. The kitchen sees the same status for them.

### GM (shopping and restocking)
1. Open the list you're shopping for (kitchen or front of house) and tap **Dashboard**. Each list has its own Dashboard, with the Shared items in both. Out items are at the top, then Low. After the first time, your phone reopens straight on the Dashboard.
2. Use it as the shopping list. Tap **Refresh** if staff are updating while you look. **Good** items are folded away; tap the Good heading to see them.
3. After restocking, go to **Count** and tap **Good** on each restocked item.

## Home-screen app

Each list can be added to a phone's home screen, with its own icon and name (**Kitchen** or **FOH**). It opens full screen, straight on that list. The steps for staff are in [docs/install.html](docs/install.html), which also prints on one page.

- **Two app descriptions**, `manifest-kitchen.webmanifest` and `manifest-foh.webmanifest`, with icons in `icons/`. A small script at the top of `index.html` picks the one for the link's `?area`. An unknown area gets none.
- **`sw.js`**, a service worker, keeps a copy of the app's files on the phone. It always asks the website first, so an update shows on the next load with a connection. The copy is only used when the website can't be reached: the app then opens and shows its usual "couldn't load" message with **Try again**. Counts and sign-in never go through it. `manage.html` doesn't turn it on.
- **Android: one list per phone.** Once one list is installed, Chrome treats the other as installed too, because both are at the same address (only `?area` differs), and offers to open it instead of installing. To switch lists, remove the icon and add the other list.
- **On an iPhone, the icon has its own storage**, apart from Safari's. The first time it opens, it signs in as a new anonymous user (so `daily-check.sql` shows a new phone) and starts on Count, and managers sign in once more.
- **If the app moves to a new address, staff remove the old icon and add it again.**

**To test installing:** on a phone, open each list's live link and follow the guide. Check the icon, the name, that it opens full screen on the right list, and that a count saves. On a computer, Chrome's DevTools → **Application** shows the manifest and any warnings, and the service worker. Installing needs HTTPS or `localhost`. To check that an update arrived, look for the changed text or code after one reload; the saved copy's name (`cafe-inventory-v1`) only changes when `CACHE_NAME` in `sw.js` does.

## Managers

Managers (Colin, JT, Carlos) look after the item lists themselves, on a separate page with its own sign-in. Staff phones stay as they are: no login, and they can only count and tap.

### Opening the manager page
On either staff list, tap **Dashboard**, scroll to the bottom and tap **Manager** (or open https://delgadowrites.github.io/cafe-inventory/manage.html). Sign in with the email and password Carlos set up. The phone stays signed in until **Sign out**. The manager sign-in is kept apart from the staff app's, so signing in or out on a staff phone doesn't change who its counts are saved as.

### What managers can do
The page lists every active item in three tabs, **Kitchen**, **Front of house** and **Shared**, by category in shelf order (Seasonal / Special first, as on the staff app). Tap an item to change it, or **Add item** for a new one.

- **Add an item:** name, list (Kitchen, Front of house or Both), category (or **Add new category…**), counted or tapped, unit (optional, the unit for 1: "gallon") and Low line (counted items). A new item goes to the bottom of its category; a new category goes after the list's other categories (Shared stays last).
- **Change any of the seven details** of an item: the same fields, plus its position. Changing a Low line moves the item to the right Out / Low / Good group at once, without changing its time. Switching an item from counted to tapped clears its count.
- **Move up / Move down:** changes the shelf order within its category. Each move saves at once.
- **Archive:** takes an item off both the staff app and the manager list, after asking first. Its count history stays.
- **Restore:** under **Archived items** (at the bottom of the list). The item comes back in its old place and category, with its last count or status.

Managers can't delete items, change counts or history, or manage accounts. Two items can't have the same name, ignoring capitals (archived ones included: restore those instead).

### Adding a manager (Carlos)
1. In Supabase, project **cafe-inventory** → **Authentication** → **Users** → **Add user** → **Create new user**.
2. Enter their **email** and a **password**, turn on **Auto Confirm User** (so no email is sent), and tap **Create user**.
3. In the **SQL Editor**, run this one line with their name and the same email (it's also at the top of `sql/11-managers.sql`):
   ```sql
   insert into public.managers (user_id, name) select id, 'Colin' from auth.users where email = 'name@example.com';
   ```
   "INSERT 0 1" means it worked; "INSERT 0 0" means no account has that email (check the spelling in step 2).
4. Send them the link and their password, and have them sign in once while you're there. The name is what the page shows ("Signed in as Colin") and what the change log shows.

### Removing a manager
In the **SQL Editor**, delete their row from `managers`, e.g.:
```sql
delete from public.managers where name = 'Colin';
```
They're signed out of the manager page the next time it loads (a staff list still works for them, like for anyone). Deleting their account in **Authentication** → **Users** also removes the row. Their changes stay in the log.

### Manager accounts
Each manager starts with a **temporary password** and picks their own the first time they sign in. No email is needed.

1. **New manager:** create the user in **Authentication** → **Users** (email + a temporary password, **Auto Confirm User** on), add their `managers` row (the line in "Adding a manager" above, also at the top of `sql/11-managers.sql`), then run **part 1** of `sql/set-temp-password.sql` with their email. Text them the temporary password separately from the link.
2. **First sign-in:** the manager page shows only **Set your own password** (at least 10 characters) until they save one, even after a reload.
3. **Forgotten password:** run **part 2** of `sql/set-temp-password.sql` (a new temporary password, 12+ characters). They pick their own again at the next sign-in.
4. **Who still has a temporary one:** **part 3** (read-only).

Managers can change their own password any time: **Change password**, at the bottom of the item list (they need their current one).

### The change log
Every new item and every change a manager makes (add, edit, archive, restore) is saved in `item_changes`, with who and when. Staff counts and taps aren't in it (they're in `counts`). The page has no screen for it: read it in the **SQL Editor**. The newest 50 changes, with the item and manager names:

```sql
select
  to_char(c.changed_at at time zone 'America/New_York', 'Dy Mon DD, HH12:MI AM') as changed_at,
  c.action,
  c.after ->> 'name' as item,
  case when c.changed_by is null then 'Carlos (SQL Editor)'
       else coalesce(m.name, u.email, c.changed_by::text) end as who
from public.item_changes as c
left join public.managers as m on m.user_id = c.changed_by
left join auth.users      as u on u.id = c.changed_by
order by c.changed_at desc, c.id desc
limit 50;
```

For what changed in each one (e.g. "unit: quarts -> quart"), use **query 8** in `sql/daily-check.sql`.

## Notifications

Package 3: a text to the managers when an item runs Out, and an Out/Low email at 6:30 am and 2:30 pm. The database side is `sql/15-notifications.sql` and `sql/16-notification-jobs.sql` (see "Database permissions" below). Nothing is sent while the switches in `notification_settings` are off. Managers can turn texts and emails on and off themselves, under **Notifications** on `manage.html` (needs `sql/19-notification-switches.sql`). Launch steps: issue #90.

### Part 1: texts (`send-alerts`)

`supabase/functions/send-alerts/index.ts` is a Supabase Edge Function. Every minute, the job `send-alerts-every-minute` (from `16`) calls it when an alert has been pending for over 60 seconds. It sends one text per list ("OUT (Front of house): Whole Milk, Napkins"), to every active recipient with `sms_alerts` on and a phone. It never sends more than `sms_hourly_cap` list texts in an hour: past that, each person gets one "many items were marked Out" text, at most once an hour. If texts are switched off, pending alerts are marked `skipped` and nothing is sent. Every text, sent or failed, is a row in `sms_log`.

**Secrets** (Dashboard → Edge Functions → Secrets, or `supabase secrets set NAME=value`). Only the names go here, never the values:

- `TWILIO_ACCOUNT_SID`, `TWILIO_AUTH_TOKEN`: Twilio Console → Account info
- `TWILIO_MESSAGING_SERVICE_SID`: the "Cafe Inventory Alerts" Messaging Service (starts with `MG`)
- `CRON_SECRET`: any long random text, the same value as the Vault secret `cron_secret` (see the header of `sql/16-notification-jobs.sql`)

`SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` are provided by Supabase; don't set them.

**Deploy** (from the repo folder, with the Supabase CLI logged in: `supabase login`):

```bash
supabase functions deploy send-alerts --no-verify-jwt --project-ref <project-ref>
```

`--no-verify-jwt`: the job calls the function without a Supabase sign-in, so Supabase's own key check is turned off. The `x-cron-secret` header protects it instead: any call without the right secret gets 401.

**Test text** (works even with texts switched off; texts every recipient with `sms_alerts` on, logged as `test` in `sms_log`, alerts untouched):

```bash
curl -i -X POST 'https://<project-ref>.supabase.co/functions/v1/send-alerts' -H 'Content-Type: application/json' -H 'x-cron-secret: <CRON_SECRET>' -d '{"mode":"test"}'
```

Add `"message":"..."` to send other words. The answer lists who it went to (recipient ids) and any Twilio error. A text Twilio accepted but couldn't deliver (e.g. before the campaign is approved) shows no error here; look in Twilio Console → Monitor → Messaging logs.

Before the Twilio campaign is approved, Twilio may accept a text and fail delivery later (error 30034). sms_log then shows a Twilio id, not an error. Check delivery in the Twilio Console's message logs.

### Part 2: the Out/Low email (`daily-report`)

`supabase/functions/daily-report/index.ts` is a Supabase Edge Function. At :30 every hour, the job `daily-report-hourly` (from `16`) calls it. It does something only at 6:30 am and 2:30 pm New York time (daylight saving included). Then, if emails are switched on (`email_enabled`), it emails the shopping list to every active recipient with `email_reports` on and an email address, one email each, through Resend.

- **Subject:** "Inventory 6:30 am: 3 Out, 7 Low" (or 2:30 pm).
- **Body:** Kitchen, Front of house and Shared, each with its Out items, then its Low items. One line per item, e.g. "Whole Milk · 1 gallon · updated 3 h ago". Counted items show their count, and "Not counted yet" if they were never counted. A list with nothing shows "Nothing Out or Low".
- **Warning:** at the top, "No walk saved on the Kitchen list in the last 12 hours." for each list with no save in that time.
- **Footer:** the Dashboard link (if `DASHBOARD_URL` is set) and "Sent by On The Fly Systems".
- **Formats:** black-and-white HTML that reads well on a phone, plus a plain-text version.

Each report time is one row in `report_runs` (e.g. `2026-12-20 06:30`). The row is written before anything is sent, so a second call in the same half hour sends nothing. The row also records how many people it went to (`sent_to`) and any errors. Query 9 of `sql/daily-check.sql` shows the last 10.

**Secrets** (Dashboard → Edge Functions → Secrets, or `supabase secrets set NAME=value`). Only the names go here, never the values:

- `RESEND_API_KEY`: Resend → API Keys (starts with `re_`)
- `REPORT_FROM` (optional): the sender. Without it: `Montgomery Court Inventory <onboarding@resend.dev>`, Resend's test address, which only delivers to the email of the Resend account's owner.
- `CRON_SECRET`: the same secret send-alerts uses (it is already set once for all functions)
- `DASHBOARD_URL` (optional): the Dashboard link at the bottom of the email, the address that opens the staff app's Dashboard

**Deploy** (as for send-alerts):

```bash
supabase functions deploy daily-report --no-verify-jwt --project-ref <project-ref>
```

**Test email.** This works at any time, even with emails switched off. It sends the current report to one address only, with "[TEST]" in the subject, and writes nothing to `report_runs`:

```bash
curl -i -X POST 'https://<project-ref>.supabase.co/functions/v1/daily-report' -H 'Content-Type: application/json' -H 'x-cron-secret: <CRON_SECRET>' -d '{"mode":"test","to":"<your email>"}'
```

The answer gives the subject, the Out and Low numbers, and any Resend error. Called without `"mode":"test"` outside 6:25–6:59 or 2:25–2:59, it answers `{"skipped":"not a report time"}`.

**Later: send from Colin's own domain** instead of `onboarding@resend.dev`, so the email reaches anyone, not just the Resend account's owner:

1. Resend → Domains → Add domain: enter Colin's domain (Resend suggests a subdomain such as `updates.<domain>`; either works).
2. Resend shows DNS records (TXT for SPF and DKIM, an MX record, and an optional DMARC TXT). Add each one at GoDaddy: My Products → the domain → DNS → Add New Record, copying the type, name and value exactly.
3. Back in Resend, click Verify, and wait until the domain shows Verified (minutes to a few hours).
4. Set the secret `REPORT_FROM` to e.g. `Montgomery Court Inventory <inventory@<domain>>`, using an address on the verified domain. There is no need to redeploy: the next run uses it.
5. Send a test email (above) to an address that isn't the Resend owner's.

## Adding, removing or renaming items

**Managers now do this in the app:** see [Managers](#managers) above. That's the normal way, and every change is logged.

Carlos can still change items directly in Supabase (project **cafe-inventory** → **Table Editor** → `items`, or the **SQL Editor**), as the owner. Those changes are logged too, with an empty `changed_by` ("Carlos (SQL Editor)" in query 8). Prefer **archiving** (`active` = false) to deleting: an item with counts can't be deleted, and an item without any can be. The notes below are for those direct changes.

**`area` sets which list an item is in:** `kitchen`, `foh` (front of house) or `shared` (both lists, one status). It's required: the database refuses a row without it, or with any other value.

**`sort_order` sets the shelf order, per list.** Items are numbered in steps of 10 (10, 20, 30...), and categories appear in the order of their first item. Each list counts on its own: the front-of-house list starts at 10 too. Shared items use 1000 and up, so the "Shared" heading comes last in both lists.

| To... | Do this |
|---|---|
| **Add an item** | Insert a row. Fill in `name`, `area` (`kitchen`, `foh` or `shared`; required) and `category` (spelled exactly like the existing category, e.g. `Dairy`; Shared items use `Shared` and then show under the "Shared" heading in both lists), and a `sort_order` between the two items it sits between on the shelf (e.g. `75` between `70` and `80`). Leave `status` and `updated_at` empty: they default to `good` and now. Leave `id` empty too, so the Table Editor generates it. Set `tracking`, `unit` and `low_at` as on the manager page. |
| **Remove an item** | Set `active` to `false` (archive). Deleting the row only works for an item that has never been counted or tapped. |
| **Rename an item** | Edit `name`. |
| **Move an item** | Change its `sort_order`. |
| **Add a category** | Add an item with the new category name and a `sort_order` where that shelf section starts. |

Changes show up when the app is reloaded (Count) or the Dashboard is opened or refreshed.

## How it's built

- Plain HTML, CSS and JavaScript with no build step, hosted on **GitHub Pages** from the `main` branch.
- **supabase-js** is loaded from the jsDelivr CDN, **pinned to version 2.119.2** in `index.html` and `manage.html`, so the app only changes when we choose to update it. To update, change the version in the `<script>` tag, then retest on a phone (items load, a tap saves, the Dashboard loads, airplane mode shows "Didn't save, tap again").
- **Supabase** (Postgres) stores the `items` table. The staff page signs in **anonymously** in the background, only when the browser has no saved session, so each phone is one anonymous user. The manager page (`manage.html`) never signs in anonymously: managers sign in with email and password, saved under its own key (`cafe-inventory-manager`), apart from the staff session.
- Only the **publishable** key is in the front-end code. What a visitor can do is limited by the database permissions below. Never put a secret key (`sb_secret_...`) in this repo.

| File | What it is |
|---|---|
| `index.html` | Page structure: tabs, Count list, Dashboard, "Unknown area" screen |
| `script.js` | Which list (`?area`), sign-in, loading, saving, Dashboard, "X ago" times (commented section by section) |
| `manage.html` | The manager page: sign in, item list, item form, Archived items |
| `manage.js` | Manager sign-in (email and password, its own saved session), the item list, add / edit, Move up / Move down, archive and restore (commented section by section) |
| `style.css` | Phone-first, high-contrast styles; status colors are CSS variables at the top |
| `qr.html` | Printable QR code signs: `qr.html` prints the kitchen sign, `qr.html?area=foh` the front-of-house sign |
| `manifest-kitchen.webmanifest`, `manifest-foh.webmanifest`, `icons/` | Name, icon and start page of each list's home-screen app |
| `sw.js` | The service worker: a copy of the app's files for when there's no connection (always tries the website first) |
| `docs/install.html` | Printable guide: adding a list to an iPhone or Android home screen |
| `sql/` | Database changes, run in order in the Supabase SQL Editor |

### Database permissions (`sql/`)
| File | What it does |
|---|---|
| `00-schema.sql` | **New projects only.** Creates the `items` table (status check: out / low / good), turns on RLS, adds the read policy, and inserts the 46 items. Already done on the live project; see "Rebuild the database from scratch" below. |
| `01-grant-read.sql` | Signed-in users can **read** `items` |
| `02-update-status.sql` | Signed-in users can **update the `status` column only**, through an RLS update policy, plus a trigger that sets `updated_at` to the database time |
| `03-keep-manual-updated-at.sql` | The trigger keeps an `updated_at` typed in by hand (for testing). App taps still get the database time. |
| `04-revoke-extra-privileges.sql` | **Live project.** Removes TRUNCATE, REFERENCES and TRIGGER from app users (leftovers the app never used), so they can only read and change status. Not needed for a rebuild: `00` never grants them. |
| `05-add-area.sql` | Adds the `area` column: which list a row belongs to (`kitchen`, `foh` or `shared`). Existing rows get `kitchen`; after that there's no default, so every new row must name its area, and the database refuses any other value. App users can read `area` but not change it. **Live project:** run before merging the "Load one area from the link" change (#37). |
| `06-foh-items.sql` | Adds the 44 front-of-house items (7 categories, `area = 'foh'`) and moves Salt and Black Pepper, plus a new Honey, to a **Shared** heading (`area = 'shared'`, `sort_order` 1000 / 1010 / 1020) that shows at the bottom of both lists with one status. Salt and Black Pepper keep their status; Black Pepper is added if it's missing. A second run stops with an error and changes nothing. **Live project:** run only after #37 is merged and live. |
| `07-kitchen-items-nov27.sql` | **Already ran on the live project (Nov 27, added by hand).** A record for rebuilds: adds Strawberry Cream Cheese and Maple Walnut Cream Cheese (Dairy), Gloves (Cleaning) and Wrapping Paper (Packaging) to the kitchen list. Each item is only added if its name isn't there yet, so running it on the live project changes nothing. Runs after `06`. |
| `08-quantities.sql` | **Package 5.** Adds `quantity`, `unit`, `low_at` (the Low line) and `tracking` (`count` or `tap`) to `items`, and a `counts` table: one row per count or tap, the history. Signed-in users can read `counts` and add rows, nothing else. Triggers check each new row, work out Out / Low / Good from a count (0 = Out, 1 up to `low_at` = Low, above = Good), and copy the result onto the item. `updated_at` now only refreshes when a status is saved, not when a unit or Low line is edited. Keeps the old `update (status)` right, so the old code keeps working. **Live project:** run before any Package 5 code goes live. |
| `08-check.sql` | **Changes nothing.** Tests the rules from `08` on Eggs, Whole Milk and Salt, then undoes every test change. All good: a table that starts "All 9 tests PASS". Anything wrong: an error listing every test as PASS or FAIL. Run after `08` (and again any time). |
| `09-starter-units-pars.sql` | **Package 5.** Starter `unit`, `low_at` and `tracking` for all 96 items, from the "Units and Starter Pars" Sheet (Dec 5): 53 counted, 43 tapped. Doesn't touch `status` or `updated_at`. All or nothing: if the count isn't exactly 96 or a name matches no item, it stops with an error listing the names and changes nothing. **Live project:** run after `08`, before the Package 5 code goes live. |
| `daily-check.sql` | **Changes nothing; run any time.** Read-only queries for the morning check: a summary per list, what's Out or Low, new phones (anonymous sign-ins), a sanity check (empty = all good), activity per day, three tuning-week queries (usage of counted items, every rise, tapped items' history) for setting real Low lines, the item changes of the last 7 days (query 8: who added, changed, moved, archived or restored what), and notifications (query 9: alerts and refused texts of the last 7 days, and the last 10 report emails). Highlight one query at a time. The tuning queries start from a marked `TUNING START` line (7 days ago by default). |
| `10-lock-down-quantities.sql` | **Package 5, 1–2 days after launch**, once every phone has the new code: removes the old `update (status)` right and its policy, so every save goes through `counts`. In Package 2 it's also the staff limit: it must run before `14`, after the last shift of a day. |
| `11-managers.sql` | **Package 2.** Creates the `managers` table (one row per manager account) and `is_manager()` (true when the signed-in user is in it). Managers can read the table; staff phones see no rows; nobody using the app can add or remove a manager. The header has the one-line insert Carlos runs to add a manager after creating their account in Authentication. Staff see no change. |
| `11-managers-undo.sql` | **Not run. Only to undo `11`.** Drops the policy, `is_manager()` and the `managers` table. Run `14-manager-rules-undo.sql` first if `14` ran (it stops with a message otherwise). |
| `12-archive.sql` | **Package 2.** Adds `active` (true / false) to `items`. Every item starts active, so nothing disappears; `status`, `quantity` and `updated_at` don't change. Managers will archive items instead of deleting them, keeping their count history. |
| `12-archive-undo.sql` | **Not run. Only to undo `12`.** Drops `active`, so archived items come back on the lists. First revert `main` if the Package 2 staff app is live (it asks for `active`), and run `13-change-log-undo.sql` first if `13` ran (it stops with a message otherwise). |
| `13-change-log.sql` | **Package 2.** A quiet log, `item_changes`: one row for each new item and each change to the eight manager fields (`name`, `area`, `category`, `sort_order`, `unit`, `low_at`, `tracking`, `active`), with the action (`add`, `edit`, `archive`, `restore`), the fields before and after, who (the manager's account; empty for a change made in the SQL Editor) and when. Staff counts and taps are never logged. App users can't read or write it; Carlos reads it in the Table Editor or SQL Editor. |
| `13-change-log-undo.sql` | **Not run. Only to undo `13`. The log is lost** (export it to CSV first if needed). Drops the trigger, its functions and `item_changes`. |
| `13-check.sql` | **Changes nothing.** Tests `11`–`13` on a throwaway test item and one real counted item, then undoes every test change. All good: a table that starts "All 6 tests PASS". Anything wrong: an error listing every test as PASS or FAIL. Test 6 (every item active) is meant for right after `12`: once something is archived, it fails and lists the archived items. |
| `14-manager-rules.sql` | **Package 2.** What managers may change. Signed-in users get the right to add an item (`name`, `area`, `category`, `sort_order`, `unit`, `low_at`, `tracking`) and to change those seven plus `active`, and two rules ("Managers can add items", "Managers can update items") limit both to managers: a staff phone's update finds no rows and its insert is refused. Nobody can delete an item or change `status`, `quantity` or `updated_at` directly. Adds `move_item(item, 'up' / 'down')` for Move up / Move down: it swaps the item with the nearest active item in the same list and category, and does nothing at the ends. **Refuses to run until `10`, `11` and `12` have run** (before `10`, the old status rule would let staff phones use the new rights too). |
| `14-manager-rules-undo.sql` | **Not run. Only to undo `14`.** Drops both rules and `move_item`, and takes back the insert and update rights. Leaves `10` in place (its undo is `99-rollback-quantities.sql`). Run it first when undoing Package 2. |
| `14-check.sql` | **Changes nothing.** Pretends to be a staff phone and a manager (two real anonymous accounts, one made a manager only for the test) and runs 9 tests of `14`'s rules and Move up, then undoes every test change. All good: a table that starts "All 9 tests PASS". |
| `15-notifications.sql` | **Package 3.** The database side of notifications: `notification_recipients` (who gets texts and/or the email; the header has the one-line insert to add someone), `notification_settings` (one row: the texts and emails switches, **both off**, and `sms_hourly_cap`, 10 texts an hour), `alerts` (one pending row each time an item becomes Out; Out again adds nothing; archived items never), `sms_log` (every text tried) and `report_runs` (one row per 6:30 / 2:30 email, so none is sent twice). App users can't read or change any of the five. Staff see no change and nothing is sent. |
| `15-notifications-undo.sql` | **Not run. Only to undo `15`. Recipients, alerts and logs are lost.** Drops the Out trigger, its function and the five tables. Run `16-notification-jobs-undo.sql` first if `16` ran. To stop sending without losing anything, switch both off in `notification_settings` instead. |
| `15-check.sql` | **Changes nothing, sends nothing.** Tests the Out trigger on a throwaway item and one real counted item (Good → Out, Out again, Low → Out, archived item, a count of 0), the settings row, app users' permissions (none) and the functions' role `service_role` (from `17`), then undoes every test change. All good: a table that starts "All 8 tests PASS". Test 6 (both switches off) is meant for before launch. |
| `16-notification-jobs.sql` | **Package 3, after the send-alerts (#88) and daily-report (#89) functions are deployed** and the Vault secrets `project_url` and `cron_secret` exist (the header shows how). Turns on `pg_cron` and `pg_net` and adds two jobs: `send-alerts-every-minute` (calls send-alerts only when an alert has been pending over 60 seconds, so one walk's Outs make one text) and `daily-report-hourly` (at :30 each hour; the function sends only at 6:30 am and 2:30 pm New York). Both send the cron secret in `x-cron-secret`. |
| `16-notification-jobs-undo.sql` | **Not run. Only to undo `16`.** Stops both jobs. The extensions and Vault secrets stay. |
| `17-service-role-grants.sql` | **Package 3. Already ran on the live project.** Gives `service_role` (the key the send-alerts and daily-report functions use) the right to read, add, change and delete rows in the five tables from `15`, and to use their four id counters. Without it the functions stop with "permission denied". App users still get nothing. Safe to run again: it changes nothing the second time. |
| `17-service-role-grants-undo.sql` | **Not run. Only to undo `17`.** Takes the same rights back from `service_role`; both functions then stop working. Not needed before `15-notifications-undo.sql` (dropping the tables drops their rights). |
| `18-report-read-grants.sql` | **Package 3. Already ran on the live project.** Gives `service_role` the right to **read** `items` and `counts` (nothing else), which the daily-report function (#89) needs for the Out/Low list and the missed-walk warning. Without it the email stops with "permission denied for table items". App users' rights don't change. Safe to run again: it changes nothing the second time. |
| `18-report-read-grants-undo.sql` | **Not run. Only to undo `18`.** Takes back `service_role`'s read on `items` and `counts`; daily-report then stops working (send-alerts doesn't read them). `15-notifications-undo.sql` doesn't remove these rights, so run this when undoing Package 3 fully. |
| `19-notification-switches.sql` | **Package 2, after `11` and `15`, before its code goes live.** Lets managers turn texts and emails on and off from `manage.html`. Adds four columns to `notification_settings` (when each switch was last changed, and by which manager; an empty "by" = changed in the SQL Editor) and two functions, both for managers only: `get_notification_switches()` and `set_notification_switch('sms' / 'email', on)`. App users still can't read or change the table itself, and `sms_hourly_cap` can't be changed from the app. Flips nothing. |
| `19-notification-switches-undo.sql` | **Not run. Only to undo `19`.** Drops both functions and the four columns; the switches stay as they are. Take the Notifications section off the page first, and run this before `15-notifications-undo.sql` or `11-managers-undo.sql`. |
| `19-check.sql` | **Changes nothing, sends nothing.** Pretends to be a staff phone and a manager (as `14-check.sql` does) and runs 7 tests of `19`: who may use the functions, each switch on its own, the table still closed, the hourly limit unchanged. All good: a table that starts "All 7 tests PASS". |
| `99-rollback-foh.sql` | **Not run. Only to undo the front-of-house launch**, before reverting the code: see "Undo the front-of-house launch" below. |
| `99-rollback-quantities.sql` | **Not run. Only to undo the Package 5 launch:** first revert `main` to the commit before the Package 5 merge, then run this only if `10` already ran. Gives back the `update (status)` right and policy; keeps the new columns and the `counts` history. |

**Package 5 run order (live project):** `08-quantities.sql` → `08-check.sql` (all PASS) → `09-starter-units-pars.sql` → (merge `package-5` into `main` at launch) → `10-lock-down-quantities.sql` after 1–2 days. `99-rollback-quantities.sql` only for a rollback.

**Package 2 run order (live project):** `11-managers.sql` → `12-archive.sql` → `13-change-log.sql` → `13-check.sql` (all PASS) → (after the last shift of a day) `10-lock-down-quantities.sql` → `14-manager-rules.sql` → `14-check.sql` (all PASS) → (merge `package-2` into `main` at launch). `11`, `12` and `13` change nothing staff can see. **Undo order:** `14` → `13` → `12` → `11` (each file's `-undo.sql`; `12-archive-undo.sql` only after `main` is reverted).

**Package 3 run order (live project):** `15-notifications.sql` → `17-service-role-grants.sql` → `18-report-read-grants.sql` → `15-check.sql` (all PASS) → (deploy the functions from #88 and #89, set their secrets, create the Vault secrets) → `16-notification-jobs.sql`. Switches on only at launch (#90). **To stop sending:** `update public.notification_settings set sms_enabled = false, email_enabled = false;` **Undo order:** `16` → `18` → `15` (each file's `-undo.sql`; `17-service-role-grants-undo.sql` only to keep the tables but shut the functions out).

Row Level Security is on. Staff phones can't add, change or delete items: after `08` and `10`, the one thing they can add is a row in `counts` (a count or tap), and they can never change or delete one. After `14`, managers (accounts in `managers`) can add items and change their seven details and `active`, but never delete an item or change `status`, `quantity` or `updated_at` directly. Nobody using the app can delete an item.

### Rebuild the database from scratch
If the Supabase project is ever lost or paused for good, everything can be rebuilt from this repo:

1. Create a **new** Supabase project (free tier).
2. Turn on anonymous sign-ins: **Authentication** → **Sign In / Providers** → **Allow anonymous sign-ins**.
3. In the **SQL Editor**, run the files in `sql/` in order, one at a time: `00-schema.sql`, `01-grant-read.sql`, `02-update-status.sql`, `03-keep-manual-updated-at.sql`, `05-add-area.sql`, `06-foh-items.sql`, `07-kitchen-items-nov27.sql`. After `00`, its check queries should show 46 items in 10 categories. `05`, `06` and `07` run after `03` (`04` isn't needed): the project gets `00`'s 46 kitchen items, then `06` adds Black Pepper, Honey and the front-of-house items, and `07` adds the four kitchen items from Nov 27, so `07`'s check queries should show `kitchen` 49, `foh` 44, `shared` 3.
4. Copy the new project's URL and **publishable** key (**Project Settings** → **API Keys**) into `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` at the top of `script.js`, then commit to `main`.
5. Retest: items load, a tap saves, the Dashboard loads.

Every item starts as **Good** in the new project, so do a full walk to set the real statuses. Never run `00-schema.sql` on the live project: it would stop at "relation items already exists" and change nothing.

### Undo the front-of-house launch
Only if the front-of-house (FOH) list has to come out. Do these **in this order**:

1. **Run `sql/99-rollback-foh.sql`** in the Supabase SQL Editor. It deletes the 44 FOH items and moves Salt, Black Pepper and Honey back into the kitchen list (Dry Goods / Spices and Condiments / Sauces), keeping their statuses. Its check query should show only `kitchen`, 52 items (49 kitchen + Salt, Black Pepper, Honey).
2. **Then revert the code:** revert the FOH pull requests on GitHub, newest first, or revert `main` to the commit before #37's merge (PR #44).
3. **Kitchen check on a phone:** the kitchen QR opens "Kitchen Inventory" with Salt, Black Pepper and Honey back in their categories, a tap saves, and the Dashboard loads. Take the FOH QR sign down from the barista station.

The SQL has to go first: the old code loads every row, so reverting the code first would put all 44 FOH items on the kitchen phones until the SQL ran. The `area` column stays (the old code ignores it), so FOH can be tried again later by running `06` once the code is back.

### Run it locally
Serve the folder with any static server and open http://localhost:8000:

```bash
python3 -m http.server 8000
```
