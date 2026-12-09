-- story/desk-db-guards-4: what a catch-up sorts out when work the desk had
-- not sent yet clashes with the cloud (docs/sync.md, "Catching up"). The
-- desk's v13 has the same columns. Nothing here is new to the desk's
-- push: the rows arrive through upsert_row as before.
--
-- * A receipt number the cloud had given to another payment: the desk's
--   unsent payment (or refund payout) gets the next free number and keeps
--   the one first printed in first_receipt_number.
-- * Two open shifts: the older one is open "after restore". It takes no
--   money, and a supervisor closes it, always to review. The one-open-shift
--   rule leaves it out.
-- * A bed let twice: the later check-in keeps the bed, the other stay is
--   closed, and the bed carries a plain warning until someone at the desk
--   checks it.

alter table public.payments add column first_receipt_number text;
alter table public.refunds add column first_receipt_number text;
alter table public.shifts add column after_restore boolean not null default false;
alter table public.beds add column restore_warning text;

drop index public.shifts_one_open_per_device;
create unique index shifts_one_open_per_device on public.shifts (device_id)
  where status = 'open' and not after_restore;

-- The desk's open shift: the one taking money, not one open after a
-- restore.
create or replace function public.desk_cloud_state()
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_device text := app_private.require_desk();
begin
  return jsonb_build_object(
    'recent_audit_ids', coalesce((
      select jsonb_agg(r.id order by r.created_at desc) from (
        select a.id, a.created_at from public.audit_log a
        where a.device_id = v_device
        order by a.created_at desc
        limit 50) r), '[]'::jsonb),
    'last_audit_at', (
      select max(a.created_at) from public.audit_log a
      where a.device_id = v_device),
    'top_receipt', (
      select r.receipt_number from (
        select p.receipt_number from public.payments p
        where p.device_id = v_device
        union all
        select f.receipt_number from public.refunds f
        where f.device_id = v_device and f.receipt_number is not null) r
      order by substring(r.receipt_number from '(\d+)$')::bigint desc nulls last
      limit 1),
    'open_shift', (
      select s.id from public.shifts s
      where s.device_id = v_device and s.status = 'open'
      order by s.after_restore, s.opened_at desc
      limit 1));
end $$;

revoke execute on function public.desk_cloud_state() from public, anon;
grant execute on function public.desk_cloud_state() to authenticated;
