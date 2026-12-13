# Cafe Inventory Tracker — PRD (v1)

Nov 21, 2026 · @Carlos Luis Delgado

## Overview

|  |  |
| --- | --- |
| **Product** | Cafe Inventory Tracker, a phone web app opened by scanning a QR code |
| **Version** | v1 (MVP) |
| **Status** | Draft |
| **Author / builder / maintainer** | Carlos |
| **Stakeholders** | Cafe owner (approval) · General manager (dashboard user, buys stock) · Kitchen staff (count entry) |
| **Demo date** | Wednesday, Nov 25, 2026 |
| **Cost to the cafe** | Free (built and maintained by Carlos) |

## Summary

The cafe's kitchen has no consistent way to track inventory or see what is running low, so ingredients run out unnoticed and menu items become unavailable. The Cafe Inventory Tracker is a phone web app that kitchen staff open by scanning a QR code; they tap Out, Low or Good for each item mid-shift, after restocking, and during the end-of-shift walk. The GM gets an up-to-date shopping list before each supply run without asking the cooks on shift, and can check before work that the end-of-shift update was done. Success means fewer menu items 86'd and a GM who says the app makes his job easier.

## Problem

At the end of each shift, a cook walked the kitchen with a paper inventory sheet and marked each item as good, low, or 86 (kitchen lingo for completely out). We once tried recording live counts of exactly what was in stock, but that wasn't sustainable across different staff, and we kept defaulting to out, low, or good. The cook then sent a photo of the sheet to a group chat with the owner, the general manager, and the kitchen staff.

Even then, checking our current inventory meant scrolling through photos and piecing it together: low on this on Monday, out of this on Tuesday, restocked on Wednesday. When the sheets ran out, staff improvised by texting only what was out or needed replacing. The chat no longer shows what is available, so the GM has to check in with staff before each supply run, and items get missed.

For example, we might run out of avocado, which several menu items need, and restock it. But if no one mentioned we were low on sourdough, we still can't make avocado toast. We're 86 on avocado toast, and we can't sell it.

## Goals and non-goals

**Goals (v1)**

1. Give the cafe one shared, up-to-date view of what is out, low, or in stock: ingredients, cleaning products and packaging (46 items in 10 categories).
2. Make updating an item fast enough to do mid-shift: one tap, no login.
3. Replace the end-of-shift paper count with a phone walk-through.
4. Give the GM a shopping list (red, then yellow) before each supply run.

**Non-goals (v1)**

- **Numeric counts and par levels.** Staff record a status (Out / Low / Good), not a quantity.
- **Ordering or purchasing.** The app shows what is needed; the GM still shops at Restaurant Depot and the supermarket.
- **Logins or roles.** Anyone with the link can update statuses.
- **Adding or removing items in the app.** Carlos manages the item list in the database.
- **Status history or reports.** Only the current status and its last-updated time are kept.
- **Live updates.** The dashboard loads fresh when opened; it does not change on screen by itself.
- **Spanish language.** English only in v1.
- **Notifications.** No texts, pushes, or alarms.
- **Front-of-house inventory.** Barista inventory is a separate system and is out of scope for v1. Kitchen cleaning products and packaging are in scope.

## Success metrics

Success means fewer menu items become unavailable because of missed or late restocks. All metrics are measured over the first two weeks after launch; v1 keeps no history, so each one uses a daily check or a weekly tally.

| Type | Metric | Target | How it's measured |
| --- | --- | --- | --- |
| **Primary** | Menu items 86'd because an ingredient was missed on a supply run | Fewer than before launch | Weekly tally with the GM; baseline from the GM before launch |
| **Supporting** | End-of-shift walks completed | After every shift | Each morning, every item's `updated_at` is from the previous night |
| **Supporting** | Items that reach Out | Fewer over time, as Low items are flagged earlier | Count of items marked Out at the morning check |
| **Supporting** | Inventory messages in the group chat | Emergencies only | Weekly count, before vs. after launch |
| **Guardrail** | Time to do the end-of-shift walk | No longer than the paper sheet | Timed during the test run, paper vs. app |
| **Supporting** | GM feedback | The GM says the app makes his job easier | Short check-in with the GM after two weeks |

Restocks can't always happen the day an item runs low. A clear, consistent Low status gives the GM and owner time to plan a restock before the item runs out.

**Added benefit:** no more printed inventory sheets, which saves paper and removes the "we ran out of sheets" failure.

## Users and use cases

v1 covers the kitchen (back of house) only. Kitchen staff use the app on their own phones, often in a busy kitchen. Carlos maintains it from the backend.

| User | When they use it | What they need |
| --- | --- | --- |
| **Cook, mid-shift** | They notice something is low or just ran out | Scan, find the item, tap Low or Out, get back to work in seconds |
| **Closing staff, end of shift** | Every shift, they walk the kitchen and check every item | Go down the list in shelf order and tap a status for each item, including Good |
| **General manager** | Before his daily supply run | See everything that is Out, then Low, grouped by category, as a shopping list. After restocking, tap Good |
| **Carlos (maintainer)** | When staff ask to add or remove an item | Change the item list in the database without touching the code |

## Requirements

### Functional requirements

| # | User story | Acceptance criteria |
| --- | --- | --- |
| R1 | As staff, I scan the QR code on the kitchen wall so I can open the tracker without typing anything. | The QR code opens one URL. The page opens on the Count tab. No login screen appears. |
| R2 | As staff, I see every item in the same order as the shelves so I can walk the kitchen top to bottom. | Items are grouped by category and ordered by `sort_order`, matching the cleaned-up paper sheet. |
| R3 | As staff, I tap Out, Low or Good on an item so everyone knows its status. | Each item has three buttons. The current status is highlighted in its color (red, yellow, green). |
| R4 | As closing staff, I tap Good on items that are still fine so the GM knows they were checked tonight. | Tapping the already-selected status saves again and refreshes its time. |
| R5 | As anyone, I see when each item was last updated so I know whether a status is fresh. | Each item shows how long ago it was updated (for example, "2h ago"). |
| R6 | As staff, I know whether my tap was saved so I can trust the app on spotty wifi. | The page changes only after the database confirms the save. Buttons are disabled while saving. A failed save shows a visible "Didn't save, tap again" message on that item. |
| R7 | As the GM, I open the Dashboard tab before shopping so I see what to buy. | Out items at the top, then Low, then Good, grouped by category inside each status. Data loads fresh every time the tab opens. |
| R8 | As the GM, I tap Refresh so I see updates made while the screen was open. | A Refresh button reloads the data from the database. |
| R9 | As the GM, I tap Good after restocking so the item leaves the shopping list. | Same buttons and rule as R3. |
| R10 | As the maintainer, I add, remove or reorder items without changing code. | Items are database rows. A new row appears in the app on the next load, in its `sort_order` position. |

### Non-functional requirements

| Area | Requirement |
| --- | --- |
| **Device** | Built for phone screens first; works in any modern mobile browser. Nothing to install. |
| **Readability** | Plain, high-contrast style. Large text, tap targets at least 44 px, strong red / yellow / green. Readable at arm's length mid-shift. |
| **Speed** | Updating one item takes one tap after the page loads. |
| **Reliability** | No status ever shows as saved unless the database saved it. If two people tap the same item, the last save wins. |
| **Security** | Anyone with the link can read items and change statuses only. No one can add, delete or rename items from the app (enforced by the database, not just the page). |
| **Cost** | Free: GitHub Pages hosting and the Supabase free tier. |
| **Language** | English. |

## Technical approach

A static front end on GitHub Pages talks directly to a Supabase Postgres database. Row Level Security (RLS) in the database decides what each request may do.

| Layer | Choice | Why |
| --- | --- | --- |
| Front end | HTML, CSS, vanilla JavaScript; repo `cafe-inventory` on GitHub Pages | Free, no build step, same stack as Carlos's other projects |
| Database | New Supabase project (Postgres), separate from Carlos's personal apps | One shared source of truth; the cafe doesn't depend on a personal project |
| Identity | Supabase anonymous sign-in; sign in only if there is no saved session | Gives each phone a signed-in session with no login screen |
| Access rules | RLS policies: signed-in users can **select** all items and **update** the status only; no insert or delete policies | A public link can't wipe or rename the list |
| Entry point | One printed QR code linking to the app's URL | One scan from the kitchen wall |

**Data model: `items` table**

| Column | Type | Holds |
| --- | --- | --- |
| `id` | uuid | Unique id |
| `name` | text | Item name, e.g. "Potatoes (Box)" |
| `category` | text | e.g. "Produce (Fresh)" |
| `sort_order` | integer | Position in the shelf / paper-sheet order |
| `status` | text | Only `out`, `low` or `good` (enforced by a check constraint) |
| `updated_at` | timestamptz | Time of the last tap |

**Save flow for one tap:** disable the item's buttons → send the update → if the database confirms, show the new status and time → if it fails, show "Didn't save, tap again" → re-enable the buttons.

## Milestones

1. **Sun, Nov 22 (night): build checkpoint.** Anything Carlos hasn't built by hand by now is built with AI help, chunk by chunk.
2. **Mon, Nov 23: working core.** Count tab saves to Supabase, dashboard sorts red / yellow / green, QR code opens the app. Basic styling. Introduce the concept to the owner (and the GM if he's in).
3. **Tue, Nov 24: polish.** Layout, colors, error messages, bug fixes. Load the cleaned-up item list.
4. **Wed, Nov 25: demo and launch.** Demo for the owner and GM. QR code goes on the kitchen wall. First full walk sets the real statuses. Walk Jose and the GM through using it.

## Risks and open questions

| Risk | Impact | Mitigation |
| --- | --- | --- |
| Staff don't adopt it and keep texting the group chat | The dashboard goes stale and the GM stops trusting it | One-tap updates, no login, hands-on walkthroughs at launch; owner and GM endorsement |
| The GM forgets to tap Good after restocking | Items stay red after they've been bought | Restocking is part of the GM walkthrough; the end-of-shift walk corrects statuses daily |
| Anyone with the URL can change statuses | Wrong statuses from outside the cafe | RLS allows status updates only; the list can't be deleted or renamed. Logins are planned for later. |
| Supabase pauses free projects after a period of no activity | The app stops loading | Daily use should keep it active; Carlos can restore the project if it pauses |
| Spotty cafe wifi | Taps fail to save | Save-first rule and a visible "tap again" message (R6) |
| Carlos leaves the cafe | No one on site can maintain it | Carlos stays the point of contact and maintainer |

**Open questions**

- [ ] Does the owner approve the QR code on the kitchen wall?
- [ ] Final cleaned-up item list (Carlos drafts, GM confirms).

## Version 2: Front of house

The barista station (front of house, FOH) gets its own QR code and list inside the same app and the same `items` table. It will be tested in the cafe on Fri, Nov 27, 2026. Decided Thu, Nov 26. The GM asked for it on Nov 23. This replaces the v1 non-goal "Front-of-house inventory".

### Problem (FOH)

Baristas write a manual list for every inventory, take a picture of it and text it to the GM. It is time-consuming, and nobody has timed it, so there is no baseline time yet. On Friday, a barista estimates how long the handwritten list usually takes.

### Decisions (Nov 26)

| # | Topic | Decision |
| --- | --- | --- |
| 1 | App | Same app and repo. The link decides the area: `?area=foh` = FOH. No `?area` = kitchen, so the posted kitchen QR keeps working |
| 2 | `area` column | `text not null`, check allows `kitchen`, `foh`, `shared`. Existing rows get `kitchen` through a default, then the default is dropped so every new row must name its area |
| 3 | Items both teams use | One row with `area = 'shared'`, shown in both apps with one status. Salt, Black Pepper, Honey (one container each, used by both teams) |
| 4 | Shared heading | Category "Shared", `sort_order` 1000 / 1010 / 1020, at the bottom of both apps |
| 5 | QR code and dashboard | Two QR codes printed from `qr.html` (plain = kitchen, `?area=foh` = FOH). Same Count and Dashboard tabs, filtered to the area plus Shared. Heading per area. Last tab remembered per area. Unknown area shows an "Unknown area" screen |
| 6 | Staff security | Unchanged: scan and tap, no login |

### Items

FOH: 44 items in 7 categories, from the GM's list (spelling fixed, Title Case, Black Pepper and Salt moved to Shared). Kitchen phones show 48 items (45 kitchen + 3 Shared). FOH phones show 47 (44 FOH + 3 Shared).

| Category | `sort_order` | Items, in order |
| --- | --- | --- |
| Milks | 10–70 | Heavy Cream, Half and Half, Coconut Milk, Oat Milk, Almond Milk, Whole Milk, Skim Milk |
| Sauces | 80–110 | Maple Syrup, Caramel, Mocha, White Mocha |
| Extracts | 120–180 | Vanilla, Pistachio, Hazelnut, Lavender, Coconut, Rose, Raspberry |
| Spices | 190–260 | White Sugar, Brown Sugar, Cardamom, Cinnamon, Allspice, Nutmeg, Ginger, Cloves |
| Tea | 270–300 | Matcha, Chamomile, Earl Grey, Red Raspberry |
| Beans | 310 | Brazil |
| Dry Goods / Packaging | 320–440 | 12 oz Hot Cups, 16 oz Hot Cups, Hot Lids (Both Sizes), Cup Sleeves, 12 oz Iced Cups, 16 oz Iced Cups, Cold Lids (Both Sizes), Cortado Cups / Lids, Straws, Stir Sticks, Drink Trays, Napkins, Paper Bags |
| Shared (both areas) | 1000–1020 | Salt, Black Pepper, Honey |

### Data model change

New column on `items`: `area` (text, not null; only `kitchen`, `foh` or `shared`, enforced by a check constraint). App users can read it but not change it: they still update `status` only.

The order matters, or the kitchen app breaks:

1. Carlos runs `sql/05-add-area.sql` (adds the column; the current kitchen code ignores it).
2. The filter code is merged (it needs the column to exist).
3. Carlos runs `sql/06-foh-items.sql` (FOH rows and the Shared switch go in only once the kitchen app filters them).

### Requirements (FOH)

| # | User story | Acceptance criteria |
| --- | --- | --- |
| R11 | As a barista, I scan the FOH QR code so I open the barista list. | `…/cafe-inventory/?area=foh` shows "Front of House Inventory" with FOH and Shared items only (47) |
| R12 | As kitchen staff, I scan the same kitchen QR code as before. | No `?area` shows "Kitchen Inventory" with kitchen and Shared items only (48). Everything else works as in v1 |
| R13 | As anyone, I see one status for a Shared item so both teams trust it. | A tap in one area shows in the other area after a refresh |
| R14 | As the GM, I open each area's Dashboard as its own shopping list. | Each Dashboard shows its area plus Shared, with the v1 layout (R7, R8) |
| R15 | As staff, my phone reopens each list on the tab I last used there. | Kitchen keeps the key `cafe-inventory:last-tab`; FOH uses `cafe-inventory:last-tab:foh` |
| R16 | As anyone with a mistyped link, I don't tap the wrong list. | An unknown area shows "Unknown area" with links to both lists, loads no items and saves nothing |
| R17 | As the maintainer, every item belongs to an area. | The database refuses a row with no area or any value other than `kitchen`, `foh`, `shared` |

### Rollout and Friday test

1. Thu night: run `05`, merge the filter PR, run `06`, merge the rest. Print the FOH sign and write Carlos's number on it by hand (the repo is public, so the number stays out of the code).
2. Fri, first thing: kitchen check (kitchen QR opens "Kitchen Inventory", 48 items, Shared at the bottom, last tab remembered).
3. Fri, first thing: FOH check (FOH QR opens "Front of House Inventory", 47 items, both tabs filtered).
4. During the shift: a barista taps Honey Low; the kitchen phone shows Low after a refresh, and the reverse.
5. End of shift: first FOH walk sets the real statuses (all FOH items start Good). Carlos times it; this is the FOH baseline.
6. Tell baristas that weak Wi-Fi can show "Still connecting..." for about 30 s.
7. If Friday goes wrong: run `sql/99-rollback-foh.sql` first (removes the FOH rows and moves the Shared items back to the kitchen), then revert the code. Reverting the code alone is not enough: the old kitchen code has no filter and would show every FOH row.

### Non-goals (v2 FOH)

History, GM sign-in with item management, Out alerts, reports, a combined dashboard and a Square connection are later work. Nothing in this version blocks them: GM item management would pick from the same three areas.

**Tracking:** GitHub Issues A–G (filed Nov 26).

## Version 3: Quantities and par levels (Package 5)

Staff enter **how many are left** for countable items, and the database sets Out / Low / Good from the count and the item's Low line. Items that can't be counted in whole containers keep the v1 status taps. Every count and tap is kept as history. Kitchen and front of house switch at the same time. Agreed with Colin on Dec 1, 2026; decided in detail Sat, Dec 5. Included in the approved scope at no extra charge.

### Problem (v3)

Out / Low / Good is one person's judgment at one moment. It doesn't say how many are left, so the GM can't tell "1 gallon" from "5 gallons", and there is no record of how fast anything is used. Colin asked on Dec 1 for quantities with a par per item, with the status set automatically (Whole Milk: 3 = Good, 1 = Low, 0 = Out).

The v1 note that numeric counts "didn't stick" came from one employee who wrote words or slashes in the paper sheet's blank spaces. A number-only input removes that option. Getting staff to count is management's job; this version builds the tool.

Some items can't be counted usefully in whole containers: the kitchen works from one bulk box of sausage, one jar of garlic powder, one bottle of each syrup at the station. Their count is 1 every day until it hits 0, so a count can't warn before Out. These items stay on status taps.

### Decisions (Dec 5)

| # | Topic | Decision |
| --- | --- | --- |
| 1 | Where status is worked out | In the database, by a trigger. For counted items: 0 = Out, at or below `low_at` = Low, above = Good. App users can't write a status for a counted item |
| 2 | How a count is saved | The app inserts a row into a new `counts` table; a trigger copies the result to `items` (`quantity`, `status`, `updated_at`). History can't be skipped |
| 3 | History table | `counts(id, item_id, quantity, status, area, created_by, created_at)`. Signed-in users insert and read; nobody updates or deletes. A wrong count is fixed by a new count |
| 4 | Columns on `items` | `quantity`, `unit`, `low_at` (default 1), `tracking`. A target `par` comes later, with a shopping list |
| 5a | Number type | Whole numbers only. An opened container counts as 1 |
| 5b | Saving a count | A ✓ Save button per counted item. One tap = one history row. Tapping ✓ Save on an unchanged number re-saves it and refreshes the time |
| 5c | Number box start | The last saved count. Never counted = "?" |
| 6 | Restocks | No Restock mode and no restock label: the button always says ✓ Save. Restocks are found afterwards by a query (a count that went up) |
| 7 | Dashboard | Out / Low / Good groups as now, with the count and unit under counted items. The Low line (`low_at`) is never shown |
| 8 | Switch-over | Items keep their old tapped status until their first count, marked "Not counted yet" |
| 9 | Starter units and pars | From Carlos's Sheet (Units and Starter Pars, Dec 5) into `sql/09`. The unit is typed for 1; the app adds "s" or "es" (after s, x, ch, sh) |
| 9c | Single-container items | Tracked by status taps, not counts: `tracking = 'tap'` (43 items, incl. Flour, the syrups, the bulk spices, Sausage, Bacon, Straws, Stir Sticks, the cleaning bottles); 53 items are counted |
| B2 | Tapped items | One tap saves, exactly as in v1 |
| UI | Count tab look | Joined stepper `[ − │ 3 │ + ]`, unit next to it, ✓ Save on the right, time centered above ✓ Save. No Out / Low / Good on counted rows. "Not saved yet" in black and white (dashed border). Josefin Sans capitals for the title, tabs and category bands |
| 10 | Rollout | Database first (`sql/08`, `sql/09`), then code, then a timed launch walk, then a lock-down (`sql/10`) after 1–2 days |
| 11 | Daily check | Seven read-only queries in `sql/daily-check.sql`, including tuning-week usage |
| 12 | Package 2 link | The manager back end will edit `unit`, `low_at` and `tracking`. Built today: the trigger handles a change of `low_at` or `tracking` |

### Count and Dashboard tabs

Each item is either **counted** or **tapped**, never both. Mockup: [Package 5 count screen mockup](https://claude.ai/artifact/QEa1RJ8GsDxcHtoRMmzAFX).

|  | Counted item (`tracking = 'count'`) | Tapped item (`tracking = 'tap'`) |
| --- | --- | --- |
| Count tab row | Name, time centered above ✓ Save. Joined stepper `[ − │ 3 │ + ]`, the unit ("gallons"), ✓ Save | Name, time. The v1 Out / Low / Good buttons |
| Who sets the status | The database, from the count and `low_at` | The person tapping |
| Saving | ✓ Save inserts a count. A changed, unsaved number shows a dashed border, a solid black ✓ Save and "Not saved yet: tap ✓ Save" | One tap inserts a tap row, as in v1 |
| Status on the Count tab | Not shown | The selected button |
| Before the first count | "?" in the stepper, "Not counted yet"; the old status stays | Works as in v1 |
| Dashboard line | Name, time; second line "1 quart" / "3 gallons" or "Not counted yet" | Name, time; no second line |

Both kinds keep the v1 save rules: save first, then update the page; "Saving…"; "Didn't save" with the failed-save flag on the category heading. Count tab category headings show the item total and the "didn't save" flag, without Out / Low counts, since counted rows show no status. The Dashboard keeps its Out → Low → Good groups and category subheadings.

### Data model change

**New columns on `items`** (`sql/08`):

| Column | Type | Meaning |
| --- | --- | --- |
| `quantity` | integer, ≥ 0, may be empty | Latest count, copied by the trigger. Empty = not counted yet, or a tapped item |
| `unit` | text, may be empty | Unit for 1 ("gallon"). Empty = the app shows just the number |
| `low_at` | integer, ≥ 0, not null, default 1 | Low line for counted items. 0 = never Low |
| `tracking` | text, not null, default `'count'`, only `'count'` or `'tap'` | How the item is tracked |

**New table `counts`** (one row per count or tap):

| Column | Filled by | Rule |
| --- | --- | --- |
| `id` | Database | `bigint`, generated |
| `item_id` | App | `uuid`, references `items(id)` (no cascade: an item with history can't be deleted) |
| `quantity` | App | Required for a counted item, empty for a tapped item. Whole number ≥ 0 |
| `status` | App (tapped) or trigger (counted) | Required for a tapped item. For a counted item the trigger overwrites it |
| `area` | App | `kitchen` or `foh`: the list it came from. Must match the item's area, or the item is `shared` |
| `created_by` | Database | `auth.uid()` of the anonymous phone |
| `created_at` | Database | `now()` |

**Triggers:**

1. Before a `counts` insert: check the row against the item's `tracking` and `area`; refuse a wrong combination. For a counted item, set `status` from `quantity` and `low_at`.
2. After a `counts` insert: copy `quantity`, `status` and `created_at` to the item (`updated_at` = the count's time). Runs with the owner's rights, so app users need no update right on `items`.
3. Before an `items` update of `low_at` or `tracking`: recalculate the status of a counted item that has a quantity. Switching `tracking` clears `quantity` (a newly counted item shows "Not counted yet").
4. The `updated_at` rule changes: a change to `unit`, `low_at`, `tracking`, `name`, `category` or `sort_order` no longer refreshes the time. Only a count or a tap does (and, until the lock-down, an old-code status tap).

**Permissions:** signed-in users may insert `item_id, quantity, status, area` into `counts` and read all of it. No update or delete. `sql/08` keeps the old "update `items.status`" grant so phones with old code keep working; `sql/10` removes it.

### Requirements (v3)

| # | User story | Acceptance criteria |
| --- | --- | --- |
| R18 | As a barista or cook, I enter how many of a countable item are left. | Counted items show `[ − │ n │ + ]` starting at the last saved count; − stops at 0; typing accepts whole numbers only; ✓ Save saves; nothing saves before ✓ Save |
| R19 | As staff, I can tell a number I haven't saved yet. | After −, + or typing, the stepper border turns dashed, ✓ Save turns solid black and "Not saved yet: tap ✓ Save" shows, until the save succeeds |
| R20 | As staff on weak Wi-Fi, I know when a count didn't save. | A failed save shows "Didn't save" and the heading flag (as v1); the unsaved number stays on screen to retry |
| R21 | As staff, I tap Out / Low / Good for items that can't be counted. | Tapped items look and save exactly as in v1; each tap is also kept in the history |
| R22 | As the GM, the status of a counted item comes from its count. | 0 = Out; 1 to `low_at` = Low; above = Good. A phone can't save a status for a counted item or a number for a tapped one (the database refuses) |
| R23 | As the GM, I see how many are left on my shopping list. | Dashboard counted items show "1 quart" / "3 gallons" (unit for 1, plus "s" or "es"), or "Not counted yet"; tapped items show no second line |
| R24 | As the maintainer, every count and tap is kept. | Each save adds one `counts` row with the item, number or status, area, phone and time; app users can't change or delete rows |
| R25 | As anyone, Shared items have one count for both lists. | A count on Salt in the kitchen shows on FOH after a refresh, and the reverse; the row records the area it came from |
| R26 | As the maintainer, I change a Low line without counting. | Changing `low_at` moves the item to the right group at once and doesn't change its "last updated" time |
| R27 | As staff, nothing goes blank on switch-over day. | Items keep their old status until their first count or tap; kitchen and FOH links and QR codes are unchanged |

### Rollout and rollback

The live app writes `items.status` directly, so the database keeps accepting that until every phone runs the new code. The code PRs merge into a `package-5` branch; `main` (the live site) changes only at step 3.

1. Carlos runs `sql/08` (columns, `counts`, triggers, grants). The old app keeps working; the new parts sit unused.
2. Carlos runs `sql/09` (units, `low_at`, `tracking` from the Sheet). The new code needs `tracking`.
3. Merge `package-5` into `main`. GitHub Pages is live in about a minute.
4. Launch walk in both areas: a full count and tap right away, timed (the guardrail metric). This clears "Not counted yet" and starts the history. The tuning week starts here.
5. After 1–2 days with no problems, Carlos runs `sql/10`: removes the old "update `items.status`" grant. From then on app users can only insert into `counts`.

**Testing before launch** writes real rows to the live database (Carlos tests locally against it after steps 1–2). The launch walk overwrites every item, and the usage query counts from the launch walk on.

**People:** Colin tells staff that counts replace taps for most items. Carlos walks JT, a barista and Jose through it on launch day.

**Rollback** (`sql/99-rollback-quantities.sql`, never run unless needed): revert `main` to the commit before the merge, and if step 5 already ran, give back the "update `items.status`" grant. The new columns and `counts` stay: the old code ignores them, and the history is kept.

### Non-goals and later ideas (v3)

- **Not in this version:** a target `par` and shopping list; a Restock button or label; halves or fractions; a "5 of 7 counted" walk counter; showing the Low line; editing units or pars in the app (Package 2's manager back end); reports beyond the daily check queries.
- **After the tuning week:** replace starter pars with pars from real usage (covered by maintenance).
- **Later idea:** color the counted item's number box by the status it will produce (red / yellow / green, live as you tap, with a word for readability), so counted and tapped rows look alike. Needs real pars first.
- **Later idea:** a backup container for single-container items (management's call) would let them move from taps to counts.

**Tracking:** GitHub Issues A–H (Package 5), filed Dec 5.

## Version 4: Manager back end (Package 2)

Colin and JT sign in on a manager page and add, edit, move, archive and restore items themselves. Guiding rule, in Carlos's words: "The point of the back end is to reduce reliance on texting me for changes." Plan: [Package 2 plan: Manager back end](https://claude.ai/artifact/AHdjUeegZJhWgcpqv66Jcn); issues and prompts: [Package 2 build pack](https://claude.ai/artifact/M8nmQpnrzfRC9urgDbBJLv).

### Problem (v4)

Every change to the item list goes through Carlos today: a new item, a rename, a unit or Low line, a new place on the shelf, an item the cafe stopped stocking. Staff and managers text him, and he edits the database by hand or writes a `.sql` file. Changes wait on his inbox. Package 5 added three more details per item (unit, Low line, counted or tapped), so there are more reasons to text.

### Starting point (checked Dec 12)

| What | Today |
| --- | --- |
| `items` | 96 rows: 53 counted, 43 tapped, 18 categories stored as text on each item. Names are unique in practice, with no database rule |
| `counts` | 118 rows of history. The database blocks deleting an item that has counts, which is why removing is an archive |
| Staff app | Saves only by adding `counts` rows (since #53). `script.js` writes nothing to `items` |
| Staff rights | `sql/10` has not run: signed-in phones still have `update (status)` on `items` and the policy "Signed-in users can update status" |
| Sign-ins | All anonymous staff phones |
| Repo | `main` at `7a3c86a` (Package 5 launch, PR #68). Last SQL file `sql/10`; Package 2 starts at `sql/11` |

### Decisions (v4)

| # | Decision | Settled |
| --- | --- | --- |
| 1 | Sign-in: email + password. Carlos creates the accounts in the Supabase dashboard, already confirmed, so no emails go out | Dec 9 |
| 2 | Its own page, `manage.html` + `manage.js`, in the same repo, with its own sign-in storage, so the staff app on the same phone stays a staff session | Dec 10 |
| 3 | Who is a manager: a `managers` table, checked by database rules (`is_manager()`) | Dec 10 |
| 4 | Removing an item = archive (`active = false`), not delete. Count history stays; a manager can restore it | Dec 10 |
| 5 | Managers edit all seven details: name, list, category, position, unit, Low line, counted or tapped | Dec 10 |
| 6 | Categories: pick from the list or add a new one | Dec 10 |
| 6b | New category names are capitalized word by word with spaces: "frozen desserts" saves as "Frozen Desserts", matching the current names | Dec 12 |
| 7 | "Seasonal / Special" is its own category, with a section at the top of each list, shown only while it has active items | Dec 10 |
| 8 | Change log: the database quietly records each add, edit, archive and restore in `item_changes`. Carlos reads it in Supabase. No screen | Dec 10 |
| 9 | A small "Manager" link at the bottom of the staff Dashboard. Staff can only reach the sign-in screen | Dec 10 |
| 10 | Go live in stages, with an undo file written before each database step | Dec 10 |
| 10b | Position: Move up / Move down buttons that swap the item with its neighbor in its category (no typed numbers) | Dec 12 |
| 10c | Staff limit = Package 5's `sql/10-lock-down-quantities.sql`, run after a shift and **before** the manager rules (`sql/14`). Until it runs, the old status policy would let staff phones use the manager update rights too | Dec 12 |

### Manager page

1. **Sign in.** Email, password, Sign in button. A wrong password shows a plain message. No sign-up link. A signed-in account that isn't in `managers` is signed out with "This account isn't set up as a manager. Text Carlos."
2. **Item list.** Kitchen, Front of house and Shared tabs, grouped by category in staff order, Seasonal / Special first. Each row: name, unit, Low line (counted only), Counted or Tapped. Tap a row to edit. Add item at the top; Archived items and Sign out at the bottom.
3. **Item form,** in this order: Name; List (Kitchen, Front of house, Both = shared); Category (dropdown + "Add new category"); Counted or tapped; Unit; Low line (only when counted); Position (Move up / Move down, edit only, saves at once); Save, Cancel, Archive (edit only, with a confirm step).
4. **Archived items.** Every archived item with its list and category, and a Restore button on each.

### Data model (v4)

| File | What it does | Undo file | When |
| --- | --- | --- | --- |
| `sql/11-managers.sql` | `managers (user_id, name, added_at)`; managers can read it, the app can't write it. `is_manager()` function | `11-managers-undo.sql` | Stage 1 |
| `sql/12-archive.sql` | `items.active boolean not null default true` | `12-archive-undo.sql` (after reverting `main`) | Stage 1 |
| `sql/13-change-log.sql` | `item_changes (item_id, changed_by, changed_at, action, before, after)`, filled by a trigger on the eight manager fields (the seven details + `active`) | `13-change-log-undo.sql` | Stage 1 |
| `sql/10-lock-down-quantities.sql` (exists) | Removes staff `update (status)` and its policy. After it, staff phones read `items` and add `counts`, nothing else | `99-rollback-quantities.sql` (exists) | After a shift, alone |
| `sql/14-manager-rules.sql` | Managers insert items and update the eight fields; no one deletes; `move_item()` swaps positions. Refuses to run before `sql/10` | `14-manager-rules-undo.sql` | Right after `sql/10` |

What no app user can do after Package 2: delete an item, change `status`, `quantity` or `updated_at` directly, write to `managers` or read `item_changes`. Counts still set status through the Package 5 triggers.

### Requirements (v4)

| # | User story | Acceptance criteria |
| --- | --- | --- |
| R28 | As a manager, I sign in with my email and password. | Wrong email or password shows a plain message; no sign-up link; the staff app on the same phone keeps its own session |
| R29 | As staff, the Manager link doesn't let me change anything. | Without a manager account only the sign-in screen is reachable; a non-manager account is signed out with a message; the database refuses item changes from non-managers |
| R30 | As a manager, I see every item by list. | Kitchen, Front of house and Shared tabs, by category in staff order, Seasonal first, with unit, Low line and Counted / Tapped |
| R31 | As a manager, I add an item. | It appears at the bottom of its category on the staff app after a refresh; a counted item shows "Not counted yet" |
| R32 | As a manager, I edit any of the seven details. | The staff app shows the change after a refresh; a Low line change moves the item's group without changing its time; switching to tapped clears the count |
| R33 | As a manager, I pick a category or add one. | New names save capitalized word by word; a name matching an existing category reuses it; "Seasonal / Special" is always offered |
| R34 | As a manager, I put items in shelf order. | Move up / Move down swap with the neighbor in the same list and category, save at once, and match the staff order |
| R35 | As a manager, I remove and bring back items. | Archive asks first and hides the item from staff; its count history stays; Restore returns it to its old place with its last count or status |
| R36 | As staff, seasonal items stand out. | A Seasonal / Special section shows at the top of each list only while it has active items |
| R37 | As the maintainer, I can see who changed what. | Each add, edit, archive and restore adds an `item_changes` row with who, when, before and after; staff counts and taps add none |
| R38 | As the maintainer, staff phones can't change the item list. | After `sql/10` and `sql/14`, staff phones only read items and add counts; no one deletes an item from the app |
| R39 | As a manager, I can't create a duplicate. | A name another item has (active or archived, any case) is refused, pointing to Archived items when it's archived |

### Rollout (v4)

Build PRs go into a `package-2` branch; `main` (the live app) changes only at launch.

0. Upgrade Supabase to Pro for daily backups.
1. Run `sql/11`, `12`, `13` and `13-check` (all PASS). Staff notice nothing.
2. Build issues B–G on `package-2`: one Claude Code session and one PR each.
3. After the last shift: run `sql/10` alone, then save one count and one tap from a staff phone on each link. If either fails, run `sql/99-rollback-quantities.sql` right away.
4. Run `sql/14` and `sql/14-check` (all PASS). Create your own manager account.
5. Manager test on a local copy of `package-2`: add, edit, move, archive and restore a test item; the staff app hides archived items; the Seasonal section appears and disappears; `item_changes` has rows.
6. Merge `package-2` into `main`.
7. Create Colin's and JT's accounts, add them to `managers`, and walk them through it.

**Undo:** pages, revert the merge on `main`. Database, newest first: `14-manager-rules-undo`, then the 13, 12 and 11 undo files only if needed (`12-archive-undo` only after `main` is reverted). `sql/99-rollback-quantities.sql` gives staff their old status right back if staff saves fail after `sql/10`.

### Non-goals (v4)

- A screen for the change log, reports or history.
- Deleting items, or editing counts and history.
- Managing manager accounts or passwords in the app (Carlos does it in the Supabase dashboard).
- Renaming or reordering whole categories in one step (categories follow their items' shelf order).
- Bulk edits, live updates, Spanish.

**Billing:** actual hours × $25, capped at 20 hours ($500). Hours log: Package "2 Manager back end", Billable "Yes".

**Tracking:** GitHub Issues with label `package-2` (issues A–H), PRs into `package-2`.

## Future versions

| Feature | What it adds |
| --- | --- |
| Spanish toggle | Full Spanish interface for Spanish-speaking staff |
| GM sign-in with permissions | The GM adds, removes and reorders items in the app: now Version 4 (see above), manager sign-in for Colin, JT and Carlos |
| Status history | A log of every change, to answer "what runs out most often?": now Version 3 (see above), every count and tap is kept in `counts` (daily-check queries 5–7); item changes are logged since Version 4 (query 8) |
| Live updates | The dashboard changes on screen when anyone taps (Supabase Realtime) |
| Numeric counts and par levels | Quantities with per-item thresholds that set Low automatically: now Version 3 (see above). A target par and shopping list are still to come |
| Front of house | Barista inventory: now Version 2 (see above), tested Fri, Nov 27 |
| Supplies | Front-of-house supplies |
| Whole-cafe inventory | Long-term: one inventory tracking system for the entire cafe |
