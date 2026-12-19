-- =====================================================================
-- set-temp-password.sql  (Package 2, issue #85)
-- Temporary passwords for manager accounts.
--
-- NOT a migration: it changes no tables or columns. It's three small
-- snippets Carlos copies into the Supabase SQL Editor when he needs one:
--
--   Part 1  Mark an account as temporary (a new manager).
--   Part 2  Reset a forgotten password to a new temporary one.
--   Part 3  Check: who still has a temporary password (read-only).
--
-- How to run one part: SQL Editor -> New query -> paste ONLY that part
-- (the lines between its "-- Part" heading and the next one) -> replace
-- the placeholders -> Run.
--   name@example.com   -> the person's email, exactly as in
--                          Authentication -> Users
--   NEW-TEMP-PASSWORD  -> the new temporary password (Part 2 only)
--
-- What "temporary" means: the account's user_metadata gets
-- "temp_password": true. manage.html checks it after every sign-in and
-- every page load, and shows only "Set your own password" until the
-- person saves their own (which sets it back to false).
-- =====================================================================


-- ---------------------------------------------------------------------
-- Part 1. Mark an account as temporary
-- ---------------------------------------------------------------------
-- After creating the user in Authentication (email + temporary password,
-- Auto Confirm User on) and adding their row to `managers` (sql/11).
-- "UPDATE 1" means it worked; "UPDATE 0" means no account has that email.

update auth.users
set raw_user_meta_data = coalesce(raw_user_meta_data, '{}'::jsonb) || '{"temp_password": true}'::jsonb
where email = 'name@example.com';


-- ---------------------------------------------------------------------
-- Part 2. Reset a forgotten password to a new temporary one
-- ---------------------------------------------------------------------
-- Sets the new password AND marks it temporary, together: if either
-- line fails, neither changes.
--   - Use 12 or more characters, a different one for each person.
--   - Text it separately from the link to the manager page.
--   - At their next sign-in they'll be asked to pick their own.
-- Both lines should say "UPDATE 1", then "COMMIT".

begin;

update auth.users
set encrypted_password = extensions.crypt('NEW-TEMP-PASSWORD', extensions.gen_salt('bf'))
where email = 'name@example.com';

update auth.users
set raw_user_meta_data = coalesce(raw_user_meta_data, '{}'::jsonb) || '{"temp_password": true}'::jsonb
where email = 'name@example.com';

commit;


-- ---------------------------------------------------------------------
-- Part 3. Check (read-only: changes nothing)
-- ---------------------------------------------------------------------
-- One row per manager. temp_password:
--   true   still has a temporary password (asked to pick their own)
--   false  picked their own
--   (empty) never marked temporary
-- last_sign_in_at: when they last signed in (empty = never).

select
  u.email,
  u.raw_user_meta_data->>'temp_password' as temp_password,
  u.last_sign_in_at
from public.managers m
join auth.users u on u.id = m.user_id
order by u.email;
