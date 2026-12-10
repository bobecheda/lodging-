-- story/desk-db-guards-4: the columns a catch-up's fixes travel in, and the
-- one-open-shift rule leaving a shift open after a restore out
-- (lib/core/sync/restored_rows.dart). Run by `supabase test db`.
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

-- ── Fixtures (as postgres) ─────────────────────────────────────────────

insert into auth.users (id, email, aud, role) values
  ('00000000-0000-0000-0000-0000000000d1', 'dev-1@desk.lodging.invalid',
   'authenticated', 'authenticated');
insert into app_private.devices (device_id, auth_user_id, first_upload_done_at)
values ('dev-1', '00000000-0000-0000-0000-0000000000d1', now());

create schema tests_rc;
create function tests_rc.as_desk() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated",'
    '"app_metadata":{"role":"desk","device_id":"dev-1"}}', true);
  perform set_config('role', 'authenticated', true);
end $$;

-- A row as the desk sends it: [p_row] over [p_table]'s columns.
create function tests_rc.send(p_table text, p_row jsonb) returns void
language sql as $$ select app_private.upsert_row(p_table, p_row) $$;

insert into public.users (id, created_at, updated_at, device_id, full_name,
  username, role, must_change_password) values
  ('u-1', now(), now(), 'dev-1', 'Mary', 'mary', 'receptionist', false);
insert into public.shifts (id, created_at, updated_at, device_id, user_id,
  opened_at, opening_float, status) values
  ('s-lost', '2026-11-11T08:06:00Z', '2026-11-11T08:06:00Z', 'dev-1', 'u-1',
   '2026-11-11T08:06:00Z', 0, 'open');

select has_column('public', 'payments', 'first_receipt_number', 'payments');
select has_column('public', 'refunds', 'first_receipt_number', 'refunds');
select has_column('public', 'shifts', 'after_restore', 'shifts');
select has_column('public', 'beds', 'restore_warning', 'beds');

-- ── Two open shifts ────────────────────────────────────────────────────

select throws_ok(
  $$ select tests_rc.send('shifts', '{"id": "s-new", "created_at":
     "2026-11-24T06:51:00Z", "updated_at": "2026-11-24T06:51:00Z",
     "device_id": "dev-1", "user_id": "u-1", "opened_at":
     "2026-11-24T06:51:00Z", "opening_float": 0, "status": "open"}') $$,
  '23505', null, 'a second open shift is still refused');
select lives_ok(
  $$ select tests_rc.send('shifts', '{"id": "s-lost", "created_at":
     "2026-11-11T08:06:00Z", "updated_at": "2026-12-09T10:00:00Z",
     "device_id": "dev-1", "user_id": "u-1", "opened_at":
     "2026-11-11T08:06:00Z", "opening_float": 0, "status": "open",
     "after_restore": true}') $$,
  'the catch-up marks the older one open after a restore (it goes first)');
select lives_ok(
  $$ select tests_rc.send('shifts', '{"id": "s-new", "created_at":
     "2026-11-24T06:51:00Z", "updated_at": "2026-11-24T06:51:00Z",
     "device_id": "dev-1", "user_id": "u-1", "opened_at":
     "2026-11-24T06:51:00Z", "opening_float": 0, "status": "open"}') $$,
  'then the desk''s own open shift arrives');
select throws_ok(
  $$ select tests_rc.send('shifts', '{"id": "s-third", "created_at":
     "2026-11-24T07:00:00Z", "updated_at": "2026-11-24T07:00:00Z",
     "device_id": "dev-1", "user_id": "u-1", "opened_at":
     "2026-11-24T07:00:00Z", "opening_float": 0, "status": "open"}') $$,
  '23505', null, 'and one taking money is still the only one');

-- A desk not yet on v13 (or its old outbox rows) sends no after_restore:
-- the row keeps the flag it has, and a new one gets false.
select tests_rc.send('shifts', '{"id": "s-lost", "created_at":
  "2026-11-11T08:06:00Z", "updated_at": "2026-12-09T10:30:00Z",
  "device_id": "dev-1", "user_id": "u-1", "opened_at":
  "2026-11-11T08:06:00Z", "opening_float": 0, "status": "open"}');
select is((select after_restore from public.shifts where id = 's-lost'),
  true, 'a row without the flag keeps it');
select is((select after_restore from public.shifts where id = 's-new'),
  false, 'and a new one without it is false');

select tests_rc.as_desk();
select is(public.desk_cloud_state() ->> 'open_shift', 's-new',
  'the desk''s open shift is the one taking money');
reset role;

-- ── A receipt renumbered, a bed's warning ──────────────────────────────

select tests_rc.send('payments', '{"id": "p-1", "created_at":
  "2026-11-24T06:52:00Z", "updated_at": "2026-12-09T10:00:00Z", "device_id":
  "dev-1", "receipt_number": "R-000053", "shift_id": "s-new", "received_by":
  "u-1", "received_at": "2026-11-24T06:52:00Z", "amount": 700, "method":
  "cash", "print_count": 0, "first_receipt_number": "R-000051"}');
select is(
  (select first_receipt_number from public.payments where id = 'p-1'),
  'R-000051', 'a payment keeps the number first printed');

insert into public.rooms (id, created_at, updated_at, device_id, room_number)
values ('r-1', now(), '2026-11-01T00:00:00Z', 'dev-1', 'B1');
insert into public.bed_categories (id, created_at, updated_at, device_id,
  name, price_per_night, sort_order) values
  ('c-1', now(), now(), 'dev-1', 'Deluxe', 700, 1);
insert into public.beds (id, created_at, updated_at, device_id, room_id,
  label, category_id, cleanliness) values
  ('b-1', now(), '2026-11-01T00:00:00Z', 'dev-1', 'r-1', 'A', 'c-1', 'clean');
select tests_rc.send('beds', (select to_jsonb(b) - 'server_seq' from public.beds b
  where b.id = 'b-1') || '{"updated_at": "2026-12-09T10:00:00Z",
  "restore_warning": "Let here and in the cloud."}');
select is(
  (select restore_warning from public.beds where id = 'b-1'),
  'Let here and in the cloud.', 'a bed carries its warning');
select tests_rc.send('beds', (select to_jsonb(b) - 'server_seq' from public.beds b
  where b.id = 'b-1') || '{"updated_at": "2026-12-09T11:00:00Z",
  "restore_warning": null}');
select is(
  (select restore_warning from public.beds where id = 'b-1'), null,
  'until it is checked');

select * from finish();
rollback;
