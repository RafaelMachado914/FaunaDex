-- BIOTRIX 2.1.5. Requer banco 2.1.4.
-- Corrige a virada diária das BioCargas para o horário de Brasília.
begin;
create or replace function public.fd215_scan_boundary() returns timestamptz language sql stable security definer set search_path='' as $fd215$
  select (((now() at time zone 'America/Sao_Paulo')::date)::timestamp at time zone 'America/Sao_Paulo');
$fd215$;
revoke all on function public.fd215_scan_boundary() from public,anon,authenticated;
grant execute on function public.fd215_scan_boundary() to service_role;

create or replace function public.fd18_reserve(p_user uuid,p_limit integer,p_global integer) returns uuid language plpgsql security definer set search_path='' as $fd18$
declare
  ticket uuid;
  boundary timestamptz:=public.fd215_scan_boundary();
begin
  perform pg_advisory_xact_lock(180018);
  if not exists(select 1 from public.fd18_acceptance where user_id=p_user and version='1.0') then
    raise exception 'Aceite os termos primeiro.';
  end if;
  delete from public.fd18_scans where created_at<now()-interval '2 days';
  update public.fd18_scans set card=null,image=null where created_at<now()-interval '15 minutes' and image is not null;
  if (select count(*) from public.fd18_scans where created_at>=boundary)>=p_global
     or (select count(*) from public.fd18_scans where created_at>=boundary and user_id=p_user)>=p_limit
     or exists(select 1 from public.fd18_scans where user_id=p_user and created_at>now()-interval '10 seconds') then
    raise exception 'Limite de scans atingido.';
  end if;
  insert into public.fd18_scans(user_id) values(p_user) returning id into ticket;
  return ticket;
end;
$fd18$;

create or replace function public.fd21_charges(p_user uuid,p_limit integer,p_global integer) returns jsonb language sql stable security definer set search_path='' as $charge21$
  select jsonb_build_object(
    'limit',p_limit,
    'remaining',greatest(0,p_limit-count(*) filter(where user_id=p_user)),
    'global_remaining',greatest(0,p_global-count(*))
  )
  from public.fd18_scans
  where created_at>=public.fd215_scan_boundary();
$charge21$;

revoke all on function public.fd18_reserve(uuid,integer,integer),public.fd21_charges(uuid,integer,integer) from public,anon,authenticated;
grant execute on function public.fd18_reserve(uuid,integer,integer),public.fd21_charges(uuid,integer,integer) to service_role;
rollback;
