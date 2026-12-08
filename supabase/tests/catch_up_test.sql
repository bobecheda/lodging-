-- story/desk-db-guards-3: the technician's one-time code and the catch-up
-- it opens (new_catch_up_code, desk_catch_up, desk_own_rows,
-- desk_finish_catch_up; lib/core/sync/restored_rows.dart).
-- Run by `supabase test db`.
begin;
create extension if not exists pgtap with schema extensions;
select plan(29);

-- ── Fixtures (as postgres) ─────────────────────────────────────────────

insert into auth.users (id, email, aud, role) values
  ('00000000-0000-0000-0000-0000000000d1', 'dev-1@desk.lodging.invalid',
   'authenticated', 'authenticated'),
  ('00000000-0000-0000-0000-0000000000d2', 'dev-2@desk.lodging.invalid',
   'authenticated', 'authenticated');
insert into app_private.devices (device_id, auth_user_id, first_upload_done_at)
values ('dev-1', '00000000-0000-0000-0000-0000000000d1', now()),
       ('dev-2', '00000000-0000-0000-0000-0000000000d2', now());

create schema tests_cu;
grant usage on schema tests_cu to anon, authenticated;

-- The code the technician reads out, for the desk to type.
create table tests_cu.code (n integer primary key, code text not null);
grant select on tests_cu.code to authenticated;

create function tests_cu.as_desk(p_n text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    '{"sub":"00000000-0000-0000-0000-0000000000d' || p_n || '",'
    '"role":"authenticated","app_metadata":{"role":"desk","device_id":"dev-'
    || p_n || '"}}', true);
  perform set_config('role', 'authenticated', true);
end $$;

create function tests_cu.as_anon() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  perform set_config('role', 'anon', true);
end $$;

create function tests_cu.code(p_n integer) returns text
language sql stable as $$ select c.code from tests_cu.code c where c.n = p_n $$;
grant execute on function tests_cu.code(integer) to authenticated;

insert into public.users (id, created_at, updated_at, device_id, full_name,
  username, role, must_change_password) values
  ('u-1', now(), now(), 'dev-1', 'Mary', 'mary', 'receptionist', false),
  ('u-2', now(), now(), 'dev-1', 'Peter', 'peter', 'supervisor', false),
  ('u-3', now(), now(), 'dev-1', 'Owner', 'owner', 'owner', false);
insert into public.audit_log (id, created_at, updated_at, device_id, at,
  operation_id, user_id, action, entity, entity_id, after_json) values
  ('a-1', now(), now(), 'dev-1', now(), 'op-1', 'u-1', 'user.login', 'users',
   'u-1', '{}'),
  ('a-phone', now(), now(), 'phone-1', now(), 'op-2', 'u-3', 'refund.reject',
   'refund_decisions', 'rd-1', '{}');

-- ── Making a code ──────────────────────────────────────────────────────

select throws_ok(
  $$ select app_private.new_catch_up_code() $$, 'P0001',
  'more than one desk: name it, new_catch_up_code(''<device id>'')',
  'with two desks connected, the technician names one');
insert into tests_cu.code values (1, app_private.new_catch_up_code('dev-1'));
select matches(tests_cu.code(1), '^[0-9]{6}$', '6 digits');
select is(
  (select c.code_hash from app_private.catch_up_codes c order by c.id desc limit 1),
  app_private.catch_up_hash('dev-1', tests_cu.code(1)),
  'only its hash is kept');

select tests_cu.as_desk('1');
select throws_ok(
  $$ select app_private.new_catch_up_code('dev-1') $$, '42501', null,
  'a desk can''t make a code');
select throws_ok(
  $$ select public.desk_own_rows('users', null, 10) $$, '42501',
  'No catch-up is open for this desk.', 'no rows before a catch-up opens');

-- ── Opening ────────────────────────────────────────────────────────────

select is(
  public.desk_catch_up('000000'),
  case when tests_cu.code(1) = '000000'
    then '{"ok": true}'::jsonb
    else '{"ok": false, "problem": "wrong", "tries_left": 4}'::jsonb end,
  'a wrong code says how many tries are left');
select tests_cu.as_desk('2');
select is(
  public.desk_catch_up(tests_cu.code(1)),
  '{"ok": false, "problem": "none"}'::jsonb,
  'the code works for its own desk only');
select tests_cu.as_desk('1');
select is(public.desk_catch_up(tests_cu.code(1)), '{"ok": true}'::jsonb,
  'the right code opens a catch-up');
select is(public.desk_catch_up(tests_cu.code(1)), '{"ok": true}'::jsonb,
  'the same code again while it is open: a retry');

-- ── The rows ───────────────────────────────────────────────────────────

select is(
  (select jsonb_agg(r ->> 'id') from jsonb_array_elements(
    public.desk_own_rows('users', null, 10)) r),
  '["u-1", "u-2", "u-3"]'::jsonb, 'every row of a table, in key order');
select is(
  (select jsonb_agg(r ->> 'id') from jsonb_array_elements(
    public.desk_own_rows('users', null, 2)) r),
  '["u-1", "u-2"]'::jsonb, 'a page at a time');
select is(
  (select jsonb_agg(r ->> 'id') from jsonb_array_elements(
    public.desk_own_rows('users', 'u-2', 2)) r),
  '["u-3"]'::jsonb, 'the next page after the last key');
select ok(
  not (public.desk_own_rows('users', null, 1) -> 0) ? 'server_seq',
  'rows as the desk takes them: no server_seq');
select is(
  (select jsonb_agg(r ->> 'id') from jsonb_array_elements(
    public.desk_own_rows('audit_log', null, 10)) r),
  '["a-1"]'::jsonb, 'of the audit log, this desk''s rows only');
select throws_ok(
  $$ select public.desk_own_rows('desk_status', null, 10) $$, '22023', null,
  'synced tables only');

select tests_cu.as_desk('2');
select throws_ok(
  $$ select public.desk_own_rows('users', null, 10) $$, '42501', null,
  'another desk gets nothing from this catch-up');

select tests_cu.as_desk('1');
select lives_ok($$ select public.desk_finish_catch_up() $$, 'the desk finishes');
select throws_ok(
  $$ select public.desk_own_rows('users', null, 10) $$, '42501', null,
  'finished: no more rows');
select is(
  public.desk_catch_up(tests_cu.code(1)),
  '{"ok": false, "problem": "used"}'::jsonb, 'the code works once');

-- ── Refused codes ──────────────────────────────────────────────────────

reset role;
insert into tests_cu.code values (2, app_private.new_catch_up_code('dev-1'));
update app_private.catch_up_codes c set created_at = now() - interval '31 minutes'
where c.id = (select max(id) from app_private.catch_up_codes);
select tests_cu.as_desk('1');
select is(
  public.desk_catch_up(tests_cu.code(2)),
  '{"ok": false, "problem": "expired"}'::jsonb, 'after 30 minutes');

reset role;
insert into tests_cu.code values (3, app_private.new_catch_up_code('dev-1'));
insert into tests_cu.code values (4, app_private.new_catch_up_code('dev-1'));
select tests_cu.as_desk('1');
select is(
  public.desk_catch_up(tests_cu.code(3)) ->> 'problem',
  case when tests_cu.code(3) = tests_cu.code(4) then null else 'wrong' end,
  'a newer code kills the older one');
select is(
  (select array_agg(public.desk_catch_up('wrong') ->> 'problem' order by g)
   from generate_series(1, 4) g),
  array['wrong', 'wrong', 'wrong', 'used'],
  'the fifth wrong try kills the code');
select is(
  public.desk_catch_up(tests_cu.code(4)),
  '{"ok": false, "problem": "used"}'::jsonb,
  'then the right code is refused too');

-- ── A dead disk: connect-desk's restore mode (the service key) ─────────

reset role;
insert into tests_cu.code values (5, app_private.new_catch_up_code('dev-1'));
select is(
  public.claim_catch_up_code(case when tests_cu.code(5) = '000002'
    then '000003' else '000002' end),
  '{"ok": false, "problem": "wrong", "tries_left": 4}'::jsonb,
  'a wrong code counts against the one desk with a live code');
select is(
  public.claim_catch_up_code(tests_cu.code(5)),
  '{"ok": true, "device_id": "dev-1"}'::jsonb,
  'the code names its desk');
select tests_cu.as_desk('1');
select is(
  public.desk_catch_up(tests_cu.code(5)), '{"ok": true}'::jsonb,
  'the desk, signed in with its new key, carries on with the same code');
select is(
  jsonb_array_length(public.desk_own_rows('users', null, 10)), 3,
  'and gets its rows back');
select throws_ok(
  $$ select public.claim_catch_up_code('123456') $$, '42501', null,
  'only connect-desk (the service key) may claim a code for a desk');

select tests_cu.as_anon();
select throws_ok(
  $$ select public.desk_catch_up('123456') $$, '42501', null,
  'no one without a desk''s sign-in may try a code');

reset role;
select * from finish();
rollback;
