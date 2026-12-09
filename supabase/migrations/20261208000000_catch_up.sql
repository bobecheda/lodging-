-- story/desk-db-guards-3: catching up with the cloud (docs/sync.md,
-- "Catching up"; docs/backup-restore.md, "A dead disk"). When the cloud
-- proves a desk's file behind it (an older copy put in its place), or after
-- a dead disk, the owner brings the desk's records back from here with a
-- one-time code from the technician:
--
-- 1. The technician makes a code in the SQL editor:
--      select app_private.new_catch_up_code();
--    6 digits for the one connected desk (name it when there are more:
--    new_catch_up_code('<device id>')). Only a hash is kept. It works once,
--    for that desk only, for 30 minutes; 5 wrong tries kill it; a new code
--    kills the older one. Neither the desk nor the phone can make one.
-- 2. The desk, with its own sign-in, opens a catch-up with the code
--    (desk_catch_up): the code is used up and, for 60 minutes or until the
--    desk finishes (desk_finish_catch_up), desk_own_rows answers.
-- 3. desk_own_rows gives back every row of a synced table, page by page
--    (of audit_log, the desk's own rows only). users never had a password
--    here: staff come back disabled, to be given new ones on the desk.
--
-- After a dead disk, a fresh install has no key: connect-desk's restore
-- mode checks the owner's email and password, claims the code
-- (claim_catch_up_code, which names the desk), re-keys that desk's account
-- and gives the install its device id; then steps 2 and 3 as above.

create table app_private.catch_up_codes (
  id bigint generated always as identity primary key,
  device_id text not null references app_private.devices (device_id),
  code_hash text not null,
  created_at timestamptz not null default now(),
  tries integer not null default 0 check (tries between 0 and 5),
  -- Killed by 5 wrong tries or by a newer code.
  dead_at timestamptz,
  -- Who used it and when: the desk, with its own sign-in.
  used_at timestamptz,
  open_until timestamptz,
  check ((used_at is null) = (open_until is null))
);
create index catch_up_codes_device on app_private.catch_up_codes (device_id, id desc);

create function app_private.catch_up_hash(p_device text, p_code text)
returns text language sql immutable set search_path = '' as $$
  select encode(extensions.digest(p_device || ':' || p_code, 'sha256'), 'hex')
$$;

-- The technician's code, from the SQL editor only (app_private isn't
-- reachable through the API).
create function app_private.new_catch_up_code(p_device text default null)
returns text language plpgsql set search_path = '' as $$
declare
  v_device text := p_device;
  v_bytes bytea := extensions.gen_random_bytes(4);
  v_code text;
begin
  if v_device is null then
    begin
      select d.device_id into strict v_device from app_private.devices d;
    exception
      when no_data_found then
        raise exception 'no desk is connected';
      when too_many_rows then
        raise exception 'more than one desk: name it, new_catch_up_code(''<device id>'')';
    end;
  elsif not exists (
    select 1 from app_private.devices d where d.device_id = v_device) then
    raise exception 'no desk %', v_device;
  end if;
  v_code := lpad((((get_byte(v_bytes, 0)::bigint << 24) | (get_byte(v_bytes, 1) << 16)
    | (get_byte(v_bytes, 2) << 8) | get_byte(v_bytes, 3)) % 1000000)::text, 6, '0');
  update app_private.catch_up_codes c set dead_at = now()
  where c.device_id = v_device and c.dead_at is null and c.used_at is null;
  insert into app_private.catch_up_codes (device_id, code_hash)
  values (v_device, app_private.catch_up_hash(v_device, v_code));
  return v_code;
end $$;

revoke all on function app_private.new_catch_up_code(text)
  from public, anon, authenticated;
revoke all on function app_private.catch_up_hash(text, text)
  from public, anon, authenticated;

-- The code check for desk p_device's newest code: {"ok": true}, or
-- {"ok": false, "problem": wrong|expired|used|none, "tries_left": n}. It
-- never raises for a wrong code, so the try is counted. The same code again
-- while its catch-up is open answers ok (a retry).
create function app_private.claim_catch_up(p_device text, p_code text)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_row app_private.catch_up_codes;
  v_hash text := app_private.catch_up_hash(p_device, coalesce(p_code, ''));
begin
  select * into v_row from app_private.catch_up_codes c
  where c.device_id = p_device order by c.id desc limit 1 for update;
  if not found then
    return jsonb_build_object('ok', false, 'problem', 'none');
  end if;
  if v_row.used_at is not null then
    if v_row.code_hash = v_hash and v_row.open_until > now() then
      return jsonb_build_object('ok', true);
    end if;
    return jsonb_build_object('ok', false, 'problem', 'used');
  end if;
  if v_row.dead_at is not null then
    return jsonb_build_object('ok', false, 'problem', 'used');
  end if;
  if v_row.created_at < now() - interval '30 minutes' then
    return jsonb_build_object('ok', false, 'problem', 'expired');
  end if;
  if v_row.code_hash <> v_hash then
    update app_private.catch_up_codes c
    set tries = c.tries + 1,
        dead_at = case when c.tries + 1 >= 5 then now() end
    where c.id = v_row.id;
    return jsonb_build_object(
      'ok', false,
      'problem', case when v_row.tries + 1 >= 5 then 'used' else 'wrong' end,
      'tries_left', 5 - (v_row.tries + 1));
  end if;
  update app_private.catch_up_codes c
  set used_at = now(), open_until = now() + interval '60 minutes'
  where c.id = v_row.id;
  return jsonb_build_object('ok', true);
end $$;

-- Opens a catch-up for the calling desk with the technician's code.
create function public.desk_catch_up(p_code text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  return app_private.claim_catch_up(app_private.require_desk(), p_code);
end $$;

-- A dead disk (connect-desk's restore mode, the service key only): the code
-- names the desk, the one whose newest code it is, or else the one desk
-- with a live code (a wrong try counts there). The answer is
-- claim_catch_up's, with that desk's device_id when it is ok.
create function public.claim_catch_up_code(p_code text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_device text;
  v_answer jsonb;
begin
  select c.device_id into v_device from app_private.catch_up_codes c
  where c.id = (select max(n.id) from app_private.catch_up_codes n
                where n.device_id = c.device_id)
    and c.code_hash = app_private.catch_up_hash(c.device_id, coalesce(p_code, ''))
  limit 1;
  if v_device is null then
    select c.device_id into v_device from app_private.catch_up_codes c
    where c.dead_at is null and c.used_at is null
      and c.id = (select max(n.id) from app_private.catch_up_codes n
                  where n.device_id = c.device_id)
    order by c.id desc limit 1;
  end if;
  if v_device is null then
    return jsonb_build_object('ok', false, 'problem', 'none');
  end if;
  v_answer := app_private.claim_catch_up(v_device, p_code);
  if v_answer ->> 'ok' = 'true' then
    v_answer := v_answer || jsonb_build_object('device_id', v_device);
  end if;
  return v_answer;
end $$;

-- Up to p_limit (at most 1000) rows of p_table after key p_after, in key
-- order (byte order, as the desk compares), while the calling desk has a
-- catch-up open.
create function public.desk_own_rows(p_table text, p_after text, p_limit integer)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_device text := app_private.require_desk();
  v_key text := case p_table when 'settings' then 'key' else 'id' end;
  v_rows jsonb;
begin
  if not exists (
    select 1 from app_private.catch_up_codes c
    where c.device_id = v_device and c.open_until > now()) then
    raise exception 'No catch-up is open for this desk.' using errcode = '42501';
  end if;
  if p_table is null or not p_table = any (app_private.synced_tables()) then
    raise exception 'No catch-up rows of %.', p_table using errcode = '22023';
  end if;
  execute format($q$
    select coalesce(jsonb_agg(x.j order by x.k collate "C"), '[]'::jsonb) from (
      select t.%1$I as k, to_jsonb(t) - 'server_seq' as j
      from public.%2$I t
      where t.%1$I collate "C" > coalesce($1, '')
        and (not $4 or t.device_id = $3)
      order by t.%1$I collate "C"
      limit $2) x
    $q$, v_key, p_table)
  into v_rows
  using p_after, least(greatest(coalesce(p_limit, 500), 1), 1000), v_device,
    p_table = 'audit_log';
  return v_rows;
end $$;

-- The desk has all it needs: its catch-up closes.
create function public.desk_finish_catch_up()
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_device text := app_private.require_desk();
begin
  update app_private.catch_up_codes c set open_until = now()
  where c.device_id = v_device and c.open_until > now();
end $$;

revoke execute on function public.desk_catch_up(text) from public, anon;
revoke execute on function public.desk_own_rows(text, text, integer) from public, anon;
revoke execute on function public.desk_finish_catch_up() from public, anon;
grant execute on function public.desk_catch_up(text) to authenticated;
grant execute on function public.desk_own_rows(text, text, integer) to authenticated;
grant execute on function public.desk_finish_catch_up() to authenticated;
revoke all on function app_private.claim_catch_up(text, text)
  from public, anon, authenticated;
revoke execute on function public.claim_catch_up_code(text)
  from public, anon, authenticated;
grant execute on function public.claim_catch_up_code(text) to service_role;
