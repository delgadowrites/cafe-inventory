-- =====================================================================
-- 09-starter-units-pars.sql  (issue #52, Package 5)
-- Run once in the Supabase SQL Editor for the LIVE "cafe-inventory"
-- project, AFTER 08-quantities.sql (and 08-check.sql all PASS), and
-- BEFORE the Package 5 code goes live.
--
--   !!!  RUN THE WHOLE FILE IN ONE GO: nothing highlighted, one Run.  !!!
--   Don't run it part by part. Part 1 puts the data in a temporary
--   table that disappears as soon as that run ends, so a separate run of
--   part 2 stops with: relation "starter" does not exist. That error
--   changes nothing; just run the whole file again, in one go.
--
--   If the SQL Editor asks about RLS ("run with or without RLS"), choose
--   RUN WITHOUT RLS. It asks because part 1 creates a table, but that
--   table is temporary: only this run can see it, no app user can reach
--   it, and it's deleted at the commit. `items` and `counts` keep their
--   RLS. Don't choose "Run and enable RLS": the extra statement it adds
--   can run after the temporary table is gone and cause an error.
-- =====================================================================
--
-- What this does:
-- Gives every one of the 96 items its starter settings, from Carlos's
-- "Units and Starter Pars" Sheet (Dec 5, revision 198):
--   * unit      the unit for 1, e.g. 'gallon' (the app shows "3 gallons")
--   * low_at    the Low line: 0 = Out, 1 up to low_at = Low, above = Good.
--               Starter rule is 1 (so 1 left = Low, 2 or more = Good),
--               with Carlos's overrides (e.g. cups 3, tea boxes 2).
--   * tracking  'count' = counted with the stepper (53 items)
--               'tap'   = Out / Low / Good buttons, like v1 (43 items:
--               single-container items such as syrups, bulk spices,
--               Sausage, Bacon, Flour, cleaning bottles)
--
-- What it doesn't change:
-- `status` and `updated_at` stay exactly as they are. (08's time rule
-- only refreshes `updated_at` when `status` is saved, and this file
-- never sets `status`.) No quantity is set: every counted item shows
-- "Not counted yet" until the launch walk.
--
-- Safety: all or nothing.
-- The whole file is one transaction (begin ... commit). After the
-- updates, a check stops it with an error if the number of items
-- updated isn't exactly 96, or if any name in the data matched no item
-- (e.g. a spelling difference). The error lists those names, and
-- nothing at all is changed. Items are matched on `name` only (names are
-- unique); the `area` column in the data is only there to make the list
-- easier to read.
--
-- Running it twice: it sets the same values again, so nothing changes.
-- (Only run it again BEFORE launch: once counts exist, switching an item
-- between 'count' and 'tap' clears its quantity; see 08, part 6.)
--
-- If the Sheet changes before this runs: update the table in issue #52
-- first, then this file to match.

begin;

-- ---------------------------------------------------------------------
-- 1. The data, exactly as in issue #52 (same order as the Sheet)
-- ---------------------------------------------------------------------
-- A temporary table that exists only while this file runs: it's dropped
-- automatically at the commit.
create temp table starter (
  area     text,     -- for reading only; not used to match
  name     text,
  unit     text,
  low_at   integer,
  tracking text
) on commit drop;

insert into starter (area, name, unit, low_at, tracking) values
  -- Front of house (?area=foh)
  ('foh',    'Heavy Cream',                'quart',     1, 'count' ),
  ('foh',    'Half and Half',              'quart',     1, 'count' ),
  ('foh',    'Coconut Milk',               'carton',    1, 'count' ),
  ('foh',    'Oat Milk',                   'carton',    1, 'count' ),
  ('foh',    'Almond Milk',                'carton',    1, 'count' ),
  ('foh',    'Whole Milk',                 'gallon',    1, 'count' ),
  ('foh',    'Skim Milk',                  'gallon',    1, 'count' ),
  ('foh',    'Maple Syrup',                'bottle',    1, 'count' ),
  ('foh',    'Caramel',                    'bottle',    0, 'tap'   ),
  ('foh',    'Mocha',                      'bottle',    0, 'tap'   ),
  ('foh',    'White Mocha',                'bottle',    0, 'tap'   ),
  ('foh',    'Vanilla',                    'bottle',    0, 'tap'   ),
  ('foh',    'Pistachio',                  'bottle',    0, 'tap'   ),
  ('foh',    'Hazelnut',                   'bottle',    0, 'tap'   ),
  ('foh',    'Lavender',                   'bottle',    0, 'tap'   ),
  ('foh',    'Coconut',                    'bottle',    0, 'tap'   ),
  ('foh',    'Rose',                       'bottle',    0, 'tap'   ),
  ('foh',    'Raspberry',                  'bottle',    0, 'tap'   ),
  ('foh',    'White Sugar',                'bag',       0, 'tap'   ),
  ('foh',    'Brown Sugar',                'bag',       0, 'tap'   ),
  ('foh',    'Cardamom',                   'jar',       0, 'tap'   ),
  ('foh',    'Cinnamon',                   'jar',       0, 'tap'   ),
  ('foh',    'Allspice',                   'jar',       0, 'tap'   ),
  ('foh',    'Nutmeg',                     'jar',       0, 'tap'   ),
  ('foh',    'Ginger',                     'jar',       0, 'tap'   ),
  ('foh',    'Cloves',                     'jar',       0, 'tap'   ),
  ('foh',    'Matcha',                     'bag',       1, 'count' ),
  ('foh',    'Chamomile',                  'box',       2, 'count' ),
  ('foh',    'Earl Grey',                  'box',       2, 'count' ),
  ('foh',    'Red Raspberry',              'box',       2, 'count' ),
  ('foh',    'Brazil',                     'bag',       3, 'count' ),
  ('foh',    '12 oz Hot Cups',             'sleeve',    3, 'count' ),
  ('foh',    '16 oz Hot Cups',             'sleeve',    3, 'count' ),
  ('foh',    'Hot Lids (Both Sizes)',      'sleeve',    3, 'count' ),
  ('foh',    'Cup Sleeves',                'pack',      3, 'count' ),
  ('foh',    '12 oz Iced Cups',            'sleeve',    3, 'count' ),
  ('foh',    '16 oz Iced Cups',            'sleeve',    3, 'count' ),
  ('foh',    'Cold Lids (Both Sizes)',     'sleeve',    3, 'count' ),
  ('foh',    'Cortado Cups / Lids',        'sleeve',    3, 'count' ),
  ('foh',    'Straws',                     'box',       0, 'tap'   ),
  ('foh',    'Stir Sticks',                'box',       0, 'tap'   ),
  ('foh',    'Drink Trays',                'stack',     2, 'count' ),
  ('foh',    'Napkins',                    'pack',      3, 'count' ),
  ('foh',    'Paper Bags',                 'bundle',    3, 'count' ),
  -- Kitchen
  ('kitchen', 'Arugula',                    'clamshell', 1, 'count' ),
  ('kitchen', 'Cherry Tomatoes',            'clamshell', 1, 'count' ),
  ('kitchen', 'Green Chile',                'jar',       0, 'tap'   ),
  ('kitchen', 'Potatoes (Box)',             'box',       0, 'tap'   ),
  ('kitchen', 'Blueberries',                'clamshell', 1, 'count' ),
  ('kitchen', 'Strawberries',               'clamshell', 1, 'count' ),
  ('kitchen', 'Whipped Cream Cheese',       'tub',       3, 'count' ),
  ('kitchen', 'Strawberry Cream Cheese',    'quart',     1, 'count' ),
  ('kitchen', 'Maple Walnut Cream Cheese',  'quart',     1, 'count' ),
  ('kitchen', 'Eggs',                       'box',       1, 'count' ),
  ('kitchen', 'Feta',                       'bag',       1, 'count' ),
  ('kitchen', 'Cheddar (Block)',            'block',     1, 'count' ),
  ('kitchen', 'Cheddar (Shredded)',         'bag',       3, 'count' ),
  ('kitchen', 'Greek Yogurt',               'quart',     2, 'count' ),
  ('kitchen', 'Vegan Cream Cheese',         'quart',     1, 'count' ),
  ('kitchen', 'Vegan Smoked Gouda',         'pack',      2, 'count' ),
  ('kitchen', 'Plant Based Sausage',        'tube',      1, 'count' ),
  ('kitchen', 'Plant Based Bacon',          'block',     1, 'count' ),
  ('kitchen', 'Vegan Mayo',                 'jar',       0, 'tap'   ),
  ('kitchen', 'Chorizo',                    'roll',      2, 'count' ),
  ('kitchen', 'Sausage',                    'box',       0, 'tap'   ),
  ('kitchen', 'Bacon',                      'box',       0, 'tap'   ),
  ('kitchen', 'Tortillas',                  'bag',       3, 'count' ),
  ('kitchen', 'Sourdough Bread',            'bag',       1, 'count' ),
  ('kitchen', 'Gluten Free Mix',            'bag',       3, 'count' ),
  ('kitchen', 'Plain Rolls (Bags)',         'bag',       3, 'count' ),
  ('kitchen', 'Avocado Pulp',               'bag',       2, 'count' ),
  ('kitchen', 'Whirl',                      'jug',       0, 'tap'   ),
  ('kitchen', 'Mayo',                       'tub',       0, 'tap'   ),
  ('kitchen', 'Sriracha',                   'bottle',    2, 'count' ),
  ('kitchen', 'Balsamic Vinaigrette',       'bottle',    1, 'count' ),
  ('kitchen', 'Syrup',                      'bottle',    1, 'count' ),
  ('kitchen', 'Minced Garlic',              'jar',       0, 'tap'   ),
  ('kitchen', 'Everything Seasoning',       'bag',       0, 'tap'   ),
  ('kitchen', 'Paprika',                    'jar',       0, 'tap'   ),
  ('kitchen', 'Garlic Powder',              'jar',       0, 'tap'   ),
  ('kitchen', 'Granola',                    'bag',       0, 'tap'   ),
  ('kitchen', 'Flour (Bags)',               'bag',       0, 'tap'   ),
  ('kitchen', 'Malt',                       'jar',       0, 'tap'   ),
  ('kitchen', 'Yeast',                      'pack',      1, 'count' ),
  ('kitchen', 'Topping Salt',               'bag',       0, 'tap'   ),
  ('kitchen', 'Grill Cleaner',              'bottle',    0, 'tap'   ),
  ('kitchen', 'Bleach',                     'bottle',    0, 'tap'   ),
  ('kitchen', 'Windex',                     'bottle',    0, 'tap'   ),
  ('kitchen', 'Dish Soap',                  'bottle',    0, 'tap'   ),
  ('kitchen', 'Black Garbage Liners',       'box',       0, 'tap'   ),
  ('kitchen', 'Gloves',                     'box',       2, 'count' ),
  ('kitchen', 'Brown Boxes',                'bundle',    1, 'count' ),
  ('kitchen', 'Wrapping Paper',             'box',       0, 'tap'   ),
  -- Shared (both lists)
  ('shared', 'Salt',                       'box',       1, 'count' ),
  ('shared', 'Black Pepper',               'jar',       0, 'tap'   ),
  ('shared', 'Honey',                      'jug',       0, 'tap'   )
;

-- ---------------------------------------------------------------------
-- 2. Update the items, then check: exactly 96, every name matched
-- ---------------------------------------------------------------------
-- Any error raised here cancels the whole transaction: nothing changes.
do $$
declare
  data_rows integer;
  updated   integer;
  problem   text;
begin
  -- The data itself: 96 rows, no name twice.
  select count(*) into data_rows from starter;
  select string_agg(name, ', ') into problem
  from (select name from starter group by name having count(*) > 1) as twice;
  if data_rows <> 96 or problem is not null then
    raise exception '09: the data has % rows (expected 96); names listed twice: %. Nothing was changed.',
      data_rows, coalesce(problem, 'none');
  end if;

  -- Only unit, low_at and tracking are set. Never status or updated_at.
  update public.items as i
  set unit     = s.unit,
      low_at   = s.low_at,
      tracking = s.tracking
  from starter as s
  where i.name = s.name;

  get diagnostics updated = row_count;

  -- Names in the data that matched no item (e.g. spelled differently).
  select string_agg(s.name, ', ' order by s.name) into problem
  from starter as s
  where not exists (select 1 from public.items as i where i.name = s.name);

  if updated <> 96 or problem is not null then
    raise exception '09: % items updated (expected 96); names that matched no item: %. Nothing was changed.',
      updated, coalesce(problem, 'none');
  end if;
end;
$$;

commit;

-- ---------------------------------------------------------------------
-- Optional checks (run after the file)
-- ---------------------------------------------------------------------
-- Items by tracking: expect count 53, tap 43.
select tracking, count(*) as items
from public.items
group by tracking
order by tracking;

-- Items with no unit: expect NO rows. (An item here was missing from
-- the data, e.g. one added by hand after Dec 5: give it a unit, Low line
-- and tracking in the Table Editor.)
select area, category, name
from public.items
where unit is null or unit = ''
order by area, sort_order;

-- The 43 tapped items, by list and shelf order.
select area, category, name, unit
from public.items
where tracking = 'tap'
order by area, sort_order;

-- Status and times are untouched: expect no item with updated_at in the
-- last few minutes (unless someone tapped an item while this ran).
select name, status, updated_at
from public.items
where updated_at > now() - interval '5 minutes'
order by updated_at desc;
