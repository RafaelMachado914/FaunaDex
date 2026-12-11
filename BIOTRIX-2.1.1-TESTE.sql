-- Biotrix 2.1.1: execute depois da 2.1 no mesmo projeto. Nenhuma exclusao de dados.
begin;
alter table public.fd17_profiles add column if not exists equipped_title text not null default 'explorer';
alter table public.fd17_profiles add column if not exists featured_animal uuid references public.animals(id) on delete set null;
-- Historico de especies: os registros atuais sao o ponto de partida.
create table if not exists public.fd211_discovered(user_id uuid not null references auth.users(id) on delete cascade,species text not null,primary key(user_id,species));
alter table public.fd211_discovered enable row level security;
revoke all on public.fd211_discovered from public,anon,authenticated;
create or replace function public.fd211_species(c jsonb) returns text language sql immutable set search_path='' as $species211$
 select case when public.fd19_pet_key(c) like 'dog%' then 'canis familiaris' when public.faunadex_species_key(c->>'scientific')='felis domesticus' then 'felis catus' else public.faunadex_species_key(c->>'scientific') end;
$species211$;
insert into public.fd211_discovered(user_id,species) select distinct user_id,public.fd211_species(card) from public.animals where public.fd211_species(card) is not null on conflict do nothing;
create or replace function public.fd211_discover() returns trigger language plpgsql security definer set search_path='' as $discover211$
declare k text;
begin
 k:=public.fd211_species(new.card);
 if k is not null then insert into public.fd211_discovered(user_id,species) values(new.user_id,k) on conflict do nothing; end if;
 return new;
end;
$discover211$;
drop trigger if exists fd211_discover on public.animals;
create trigger fd211_discover after insert on public.animals for each row execute function public.fd211_discover();
-- Contabiliza evolucoes futuras sem perder as realizadas em animais consumidos.
create table if not exists public.fd211_evolutions(user_id uuid primary key references auth.users(id) on delete cascade,total bigint not null default 0 check(total>=0));
alter table public.fd211_evolutions enable row level security;
revoke all on public.fd211_evolutions from public,anon,authenticated;
insert into public.fd211_evolutions(user_id,total) select user_id,coalesce(sum(case when card->>'evolutions' ~ '^[0-9]{1,9}$' then (card->>'evolutions')::bigint else 0 end),0) from public.animals group by user_id on conflict do nothing;
create or replace function public.fd211_count_evolution() returns trigger language plpgsql security definer set search_path='' as $evolution211$
declare delta bigint;
begin
 delta:=coalesce((new.card->>'evolutions')::bigint,0)-coalesce((old.card->>'evolutions')::bigint,0);
 if delta>0 then insert into public.fd211_evolutions(user_id,total) values(new.user_id,delta) on conflict(user_id) do update set total=public.fd211_evolutions.total+excluded.total; end if;
 return new;
end;
$evolution211$;
drop trigger if exists fd211_count_evolution on public.animals;
create trigger fd211_count_evolution after update of card on public.animals for each row execute function public.fd211_count_evolution();
revoke all on function public.fd211_count_evolution() from public,anon,authenticated;
-- Mantem as metricas anteriores de conquistas; acrescenta contagens de perfil.
create or replace function public.fd17_profile_data(uid uuid) returns jsonb language sql stable security definer set search_path='' as $profile211$
 select jsonb_build_object('id',p.user_id,'nickname',p.nickname,'avatar',p.avatar,'friend_code',p.friend_code,'total_xp',coalesce(x.total_xp,0),'title',p.equipped_title,
 'metrics',public.fd17_metrics(uid)||jsonb_build_object('discovered',(select count(*) from public.fd211_discovered where user_id=uid),'evolutions',coalesce((select total from public.fd211_evolutions where user_id=uid),0)),
 'featured',(select a.card from public.animals a where a.id=p.featured_animal and a.user_id=uid),
 'achievements',coalesce((select jsonb_agg(jsonb_build_object('id',a.achievement,'date',a.unlocked_at,'notified',a.notified) order by a.unlocked_at,a.achievement) from public.fd17_achievements a where a.user_id=uid),'[]'::jsonb))
 from public.fd17_profiles p left join public.fd15_progress x on x.user_id=p.user_id where p.user_id=uid;
$profile211$;
revoke all on function public.fd17_profile_data(uuid),public.fd211_discover() from public,anon,authenticated;
create or replace function public.fd211_customize(p_action text,p_animal uuid default null,p_title text default null) returns jsonb language plpgsql security definer set search_path='' as $custom211$
declare u uuid:=auth.uid(); a public.animals%rowtype; p jsonb; m jsonb; allowed boolean;
begin
 if u is null or not exists(select 1 from public.fd18_acceptance where user_id=u and version='1.0') then raise exception 'Entre na conta e aceite os termos.'; end if;
 perform pg_advisory_xact_lock(hashtextextended(u::text,15));
 insert into public.fd17_profiles(user_id,nickname) values(u,'Explorador-'||substr(replace(u::text,'-',''),1,12)) on conflict(user_id) do nothing;
 if p_action in ('favorite','feature') then
  a:=(select z from public.animals z where z.id=p_animal and z.user_id=u for update);
  if a.id is null then raise exception 'Animal não encontrado.'; end if;
  if p_action='favorite' then
   a.card:=a.card||jsonb_build_object('favorite',not coalesce(a.card->'favorite'='true'::jsonb,false));
   if a.card->'favorite'='false'::jsonb then update public.fd17_profiles set featured_animal=null where user_id=u and featured_animal=a.id; end if;
  else
   a.card:=a.card||jsonb_build_object('favorite',true);
   update public.fd17_profiles set featured_animal=a.id where user_id=u;
  end if;
  update public.animals set card=a.card where id=a.id and user_id=u;
  return jsonb_build_object('id',a.id,'card',a.card);
 elsif p_action='title' then
  p:=public.fd17_profile_data(u);m:=p->'metrics';
  allowed:=case p_title when 'explorer' then true when 'naturalist' then (m->>'discovered')::bigint>=25 when 'arena' then (m->>'wins')::bigint>=50 when 'evolution' then (m->>'evolutions')::bigint>=25 when 'legend' then (p->>'total_xp')::bigint>=490 else false end;
  if not coalesce(allowed,false) then raise exception 'Título ainda bloqueado.'; end if;
  update public.fd17_profiles set equipped_title=p_title where user_id=u;
  return public.fd17_profile_data(u);
 end if;
 raise exception 'Ação inválida.';
end;
$custom211$;
revoke all on function public.fd211_customize(text,uuid,text) from public,anon,authenticated;
grant execute on function public.fd211_customize(text,uuid,text) to authenticated;
-- Somente participantes da sala podem consultar os titulos da apresentacao.
create or replace function public.fd211_duel_intro(p_room uuid) returns jsonb language sql stable security definer set search_path='' as $intro211$
 select jsonb_build_object('own_title',coalesce(p.equipped_title,'explorer'),'enemy_title',coalesce(q.equipped_title,'explorer'),'own_name',p.nickname,'enemy_name',q.nickname)
 from public.fd15_duels d left join public.fd17_profiles p on p.user_id=auth.uid() left join public.fd17_profiles q on q.user_id=case when d.p1=auth.uid() then d.p2 else d.p1 end
 where d.id=p_room and auth.uid() in (d.p1,d.p2) and d.status='active';
$intro211$;
revoke all on function public.fd211_duel_intro(uuid) from public,anon,authenticated;
grant execute on function public.fd211_duel_intro(uuid) to authenticated;
rollback;
