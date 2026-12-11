-- BIOTRIX 2.1.3 | atualizacao do MESMO banco, requer 1.9 aplicada.
-- Inclui reparo das funcoes 2.1/2.1.1; nao apaga registros durante a instalacao.
-- Use o arquivo de TESTE antes. Nao rode os SQL antigos depois deste.
begin;
drop trigger if exists fd19_pet_guard on public.animals;
drop index if exists public.animals_owner_species_unique;

create or replace function public.fd21_hp(c jsonb) returns integer language sql immutable set search_path='' as $hp21$
 select case when c->>'max_hp' ~ '^[0-9]{1,3}$' then greatest(50,least(100,(c->>'max_hp')::integer)) else 100 end;
$hp21$;
create or replace function public.fd21_rarity(c jsonb) returns text language sql immutable set search_path='' as $rarity21$
 select case when c->>'rarity' in ('comum','incomum','raro','epico','lendario') then c->>'rarity' when public.fd19_pet_key(c) is not null then 'comum' else public.fd17_rarity(case when c->>'power' ~ '^[0-9]{1,2}$' then (c->>'power')::integer else null end) end;
$rarity21$;
-- Numeracao permanente por conta, sem reaproveitar numeros apos exclusao/fusao.
create table if not exists public.fd21_counter(user_id uuid primary key references auth.users(id) on delete cascade,last_number bigint not null default 0 check(last_number>=0));
alter table public.fd21_counter enable row level security;
revoke all on public.fd21_counter from public,anon,authenticated;
lock table public.animals in share row exclusive mode;
with existing as (select user_id,max(case when card->>'number' ~ '^[0-9]{1,15}$' then (card->>'number')::bigint else 0 end) n from public.animals group by user_id), missing as (select a.id,coalesce(e.n,0)+row_number() over(partition by a.user_id order by a.created_at,a.id) n from public.animals a join existing e on e.user_id=a.user_id where not coalesce(a.card->>'number' ~ '^[0-9]{1,15}$',false))
update public.animals a set card=a.card||jsonb_build_object('number',m.n) from missing m where a.id=m.id;
update public.animals set card=card||jsonb_build_object('max_hp',public.fd21_hp(card),'rarity',public.fd21_rarity(card),'evolutions',coalesce(card->'evolutions','0'::jsonb)) where not (card ? 'max_hp' and card ? 'rarity' and card ? 'evolutions');
insert into public.fd21_counter(user_id,last_number) select user_id,max((card->>'number')::bigint) from public.animals group by user_id on conflict(user_id) do update set last_number=greatest(public.fd21_counter.last_number,excluded.last_number);
create unique index if not exists fd21_animal_number on public.animals(user_id,((card->>'number')::bigint));
create or replace function public.fd21_number_animal() returns trigger language plpgsql security definer set search_path='' as $number21$
declare n bigint;
begin
 insert into public.fd21_counter(user_id,last_number) values(new.user_id,1) on conflict(user_id) do update set last_number=public.fd21_counter.last_number+1 returning last_number into n;
 new.card:=new.card||jsonb_build_object('number',n,'max_hp',case when new.card->>'max_hp' ~ '^[0-9]{1,3}$' then public.fd21_hp(new.card) else 50+floor(random()*36)::integer end,'rarity',public.fd21_rarity(new.card),'evolutions',0);
 return new;
end;
$number21$;
drop trigger if exists fd21_number_animal on public.animals;
create trigger fd21_number_animal before insert on public.animals for each row execute function public.fd21_number_animal();
revoke all on function public.fd21_number_animal() from public,anon,authenticated;
create or replace function public.fd18_save(p_ticket uuid) returns jsonb language plpgsql security definer set search_path='' as $save21$
declare t public.fd18_scans%rowtype; saved_card jsonb;
begin
 t:=(select s from public.fd18_scans s where id=p_ticket and user_id=auth.uid() and image is not null and card is not null and created_at>now()-interval '15 minutes' for update);
 if t.id is null then raise exception 'Scan inválido, utilizado ou expirado.'; end if;
 if not exists(select 1 from public.fd18_acceptance where user_id=t.user_id and version='1.0') then raise exception 'Aceite os termos.'; end if;
 insert into public.animals(id,user_id,card,image) values(t.id,t.user_id,t.card,t.image) returning card into saved_card;
 update public.fd18_scans set card=null,image=null where id=t.id;
 return jsonb_build_object('id',t.id,'card',saved_card,'image',t.image);
end;
$save21$;
revoke all on function public.fd18_save(uuid) from public,anon,authenticated;
grant execute on function public.fd18_save(uuid) to authenticated;
-- Mesma chave de bloqueio usada pela arena: nenhuma fusao durante duelo aberto.
create or replace function public.fd21_animal(p_action text,p_animal uuid,p_other uuid default null,p_name text default null) returns jsonb language plpgsql security definer set search_path='' as $animal21$
declare u uuid:=auth.uid(); a public.animals%rowtype; b public.animals%rowtype; c jsonb; k text; k2 text;
begin
 if u is null or not exists(select 1 from public.fd18_acceptance where user_id=u and version='1.0') then raise exception 'Entre na conta e aceite os termos.'; end if;
 perform pg_advisory_xact_lock(hashtextextended(u::text,15));
 a:=(select x from public.animals x where id=p_animal and user_id=u for update);
 if a.id is null then raise exception 'Animal não encontrado.'; end if;
 if p_action='rename' then
  if p_name is null or char_length(btrim(p_name))>24 or p_name ~ '[[:cntrl:]]' then raise exception 'Nome inválido (até 24 caracteres).'; end if;
  c:=a.card||jsonb_build_object('nickname',btrim(p_name));
 elsif p_action='evolve' then
  if p_other is null or p_other=p_animal then raise exception 'Escolha outro animal.'; end if;
  b:=(select x from public.animals x where id=p_other and user_id=u for update);
  if b.id is null then raise exception 'Animal secundário não encontrado.'; end if;
  k:=public.faunadex_species_key(a.card->>'scientific'); k2:=public.faunadex_species_key(b.card->>'scientific');
  if k='canis familiaris' or public.fd19_pet_key(a.card) like 'dog%' then k:='canis familiaris'; end if;
  if k2='canis familiaris' or public.fd19_pet_key(b.card) like 'dog%' then k2:='canis familiaris'; end if;
  if k='felis domesticus' then k:='felis catus'; end if;
  if k2='felis domesticus' then k2:='felis catus'; end if;
  if k is null or k2 is distinct from k then raise exception 'Apenas animais da mesma espécie podem evoluir juntos.'; end if;
  if exists(select 1 from public.fd15_duels d where status in ('waiting','active') and ((p1=u and animal1->>'id' in (p_animal::text,p_other::text)) or (p2=u and animal2->>'id' in (p_animal::text,p_other::text)))) then raise exception 'Encerre a batalha antes de evoluir.'; end if;
  if (a.card->>'power')::integer>=50 and public.fd21_hp(a.card)>=100 then raise exception 'Este animal já atingiu os limites.'; end if;
  c:=a.card||jsonb_build_object('power',least(50,(a.card->>'power')::integer+3),'max_hp',least(100,public.fd21_hp(a.card)+5),'evolutions',coalesce((a.card->>'evolutions')::integer,0)+1,'rarity',public.fd21_rarity(a.card));
  delete from public.animals where id=b.id and user_id=u;
 else raise exception 'Ação inválida.';
 end if;
 update public.animals set card=c where id=a.id and user_id=u;
 return jsonb_build_object('id',a.id,'card',c,'consumed',case when p_action='evolve' then b.id else null end);
end;
$animal21$;
revoke all on function public.fd21_animal(text,uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.fd21_animal(text,uuid,uuid,text) to authenticated;
-- Cota real usa a mesma virada UTC do fd18_reserve e respeita o limite global.
create or replace function public.fd21_charges(p_user uuid,p_limit integer,p_global integer) returns jsonb language sql stable security definer set search_path='' as $charge21$
 select jsonb_build_object('limit',p_limit,'remaining',greatest(0,p_limit-count(*) filter(where user_id=p_user)),'global_remaining',greatest(0,p_global-count(*))) from public.fd18_scans where created_at>=date_trunc('day',now() at time zone 'UTC') at time zone 'UTC';
$charge21$;
revoke all on function public.fd21_charges(uuid,integer,integer) from public,anon,authenticated;
grant execute on function public.fd21_charges(uuid,integer,integer) to service_role;
create or replace function public.fd21_avatar(p_avatar text) returns jsonb language plpgsql security definer set search_path='' as $avatar21$
declare u uuid:=auth.uid();
begin
 if u is null or not exists(select 1 from public.fd18_acceptance where user_id=u and version='1.0') then raise exception 'Entre na conta.'; end if;
 if p_avatar is null or p_avatar not in ('bear','rabbit','fish','cat','dog','bird') then raise exception 'Avatar inválido.'; end if;
 update public.fd17_profiles set avatar=p_avatar where user_id=u;
 if not found then raise exception 'Abra o perfil antes de escolher o avatar.'; end if;
 return public.fd17_profile_data(u);
end;
$avatar21$;
revoke all on function public.fd21_avatar(text) from public,anon,authenticated;
grant execute on function public.fd21_avatar(text) to authenticated;
create or replace function public.fd17_metrics(uid uuid) returns jsonb language sql stable security definer set search_path='' as $$
 with a as (select card->>'type' as t, public.fd21_rarity(card) as rarity from public.animals where user_id=uid),
 d as (select *, case when p1=uid then hp1 else hp2 end as own_hp,case when p1=uid then hp2 else hp1 end as foe_hp,case when p1=uid then animal1 else animal2 end as own_card,case when p1=uid then animal2 else animal1 end as foe_card from public.fd15_duels where (p1=uid or p2=uid) and status='finished')
 select (select jsonb_build_object('animals',count(*),'agua',count(*) filter(where t='agua'),'terra',count(*) filter(where t='terra'),'ar',count(*) filter(where t='ar'),'hibrido',count(*) filter(where t='hibrido'),'types',count(distinct t) filter(where t in ('agua','terra','ar','hibrido')),'comum',count(*) filter(where rarity='comum'),'incomum',count(*) filter(where rarity='incomum'),'raro',count(*) filter(where rarity='raro'),'epico',count(*) filter(where rarity='epico'),'lendario',count(*) filter(where rarity='lendario'),'rare_plus',count(*) filter(where rarity in ('raro','epico','lendario'))) from a)
 || (select jsonb_build_object('duels',count(*),'wins',count(*) filter(where winner=uid),'closewin',count(*) filter(where winner=uid and own_hp between 1 and 10 and foe_hp=0),'underdog',count(*) filter(where winner=uid and foe_hp=0 and (own_card->>'power')::int < (foe_card->>'power')::int)) from d)
 || jsonb_build_object('friends',(select count(*) from public.fd17_friends where (sender=uid or recipient=uid) and status='accepted'));
$$;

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

create or replace function public.fd213_stats(c jsonb) returns jsonb language sql immutable set search_path='' as $stats213$
 with p as (select greatest(1,least(50,case when c->>'power' ~ '^[0-9]{1,2}$' then (c->>'power')::integer else 1 end))/5 as bonus), b as (select case c->>'type' when 'terra' then array[32,14,24] when 'agua' then array[25,24,28] when 'ar' then array[15,36,30] else array[22,27,35] end as v)
 select jsonb_build_object('defense',least(50,v[1]+bonus),'speed',least(50,v[2]+bonus),'accuracy',least(50,v[3]+bonus)) from p,b;
$stats213$;
create or replace function public.faunadex_arena(
  p_action text, p_room uuid default null, p_code text default null,
  p_animal uuid default null, p_revision integer default null
) returns jsonb language plpgsql security definer set search_path = '' as $arena21$
declare
  uid uuid := auth.uid();
  r public.fd15_duels%rowtype;
  a jsonb; own_max integer; own_animal jsonb; foe_animal jsonb;
  me integer; foe integer; myhp integer; theirhp integer; cures integer; special text; used boolean;
  xp bigint; rooms jsonb; dmg integer; healed integer; mult numeric; skip_turn boolean := false;
  message text; roll numeric; strength text; move_id text; move_name text; generated_code text; attempt integer; boosted boolean; guarded boolean; enemy_guard boolean; victory uuid; finished boolean := false;
begin
  if uid is null then raise exception 'Entre na sua conta.'; end if;
  if not exists(select 1 from public.fd18_acceptance where user_id=uid and version='1.0') then raise exception 'Aceite os termos.'; end if;
  insert into public.fd19_items(user_id) values(uid) on conflict do nothing;
  if p_action = 'profile' then
    xp := coalesce((select total_xp from public.fd15_progress where user_id=uid),0);
    return jsonb_build_object('total_xp',xp);
  end if;
  if p_action = 'list' then
    rooms := (select coalesce(jsonb_agg(to_jsonb(q) order by q.updated_at desc),'[]'::jsonb)
    from (select id,code,status,updated_at,case when p1=uid then animal1->>'name' else animal2->>'name' end as animal,
      case when p1=uid then animal2->>'name' else animal1->>'name' end as opponent,
      (winner=uid) as won
      from public.fd15_duels where (p1=uid or p2=uid) and status<>'cancelled'
      order by (status in ('active','waiting')) desc,updated_at desc limit 30) q);
    xp := coalesce((select total_xp from public.fd15_progress where user_id=uid),0);
    return jsonb_build_object('rooms',rooms,'total_xp',xp);
  end if;
  if p_action in ('create','join') then
    perform pg_advisory_xact_lock(hashtextextended(uid::text,15));
    if exists(select 1 from public.fd15_duels where (p1=uid or p2=uid) and status in ('waiting','active')) then
      raise exception 'Você já possui uma sala aberta. Retome ou encerre essa sala.';
    end if;
    if not exists(select 1 from public.animals where user_id=uid) then raise exception 'Registre um animal antes de batalhar.'; end if;
    if p_action='create' then
      for attempt in 1..40 loop
        generated_code:=lpad(floor(random()*1000000)::integer::text,6,'0');
        insert into public.fd15_duels(p1,animal1,item1,code) values(uid,'{}'::jsonb,'heal',generated_code) on conflict (code) do nothing returning * into r;
        exit when found;
      end loop;
      if r.id is null then raise exception 'Não foi possível gerar um código. Tente novamente.'; end if;
    else
      r := (select d from public.fd15_duels d where d.code=upper(btrim(p_code)) for update);
      if r.id is null or r.status<>'waiting' or r.p1=uid or r.p2 is not null then raise exception 'Sala indisponível ou código inválido.'; end if;
      update public.fd15_duels set p2=uid,animal2='{}'::jsonb,item2='heal',revision=revision+1,last_log='Adversário entrou. Escolham seus animais.',updated_at=now() where id=r.id returning * into r;
    end if;
  elsif p_action='select' then
    perform pg_advisory_xact_lock(hashtextextended(uid::text,15));
    r:=(select d from public.fd15_duels d where d.id=p_room and (d.p1=uid or d.p2=uid) for update);
    if r.id is null or r.status<>'waiting' then raise exception 'Sala indisponível.'; end if;
    if p_revision is distinct from r.revision then raise exception 'A sala mudou. Aguarde a atualização e confirme novamente.'; end if;
    if (r.p1=uid and r.animal1 ? 'id') or (r.p2=uid and r.animal2 ? 'id') then raise exception 'Animal já confirmado.'; end if;
    a:=(select jsonb_build_object('id',id,'name',coalesce(nullif(card->>'nickname',''),card->>'name'),'max_hp',public.fd21_hp(card),'type',card->>'type','power',(card->>'power')::integer,'image',image)||public.fd213_stats(card) from public.animals where id=p_animal and user_id=uid);
    if a is null then raise exception 'Escolha um animal da sua própria coleção.'; end if;
    if r.p1=uid then r.animal1:=a; r.hp1:=public.fd21_hp(a); else r.animal2:=a; r.hp2:=public.fd21_hp(a); end if;
    if r.p2 is not null and r.animal1 ? 'id' and r.animal2 ? 'id' then
      r.status:='active';
      r.turn:=case when (public.fd213_stats(r.animal1)->>'speed')::integer>(public.fd213_stats(r.animal2)->>'speed')::integer then 1 when (public.fd213_stats(r.animal1)->>'speed')::integer<(public.fd213_stats(r.animal2)->>'speed')::integer then 2 else 1+floor(random()*2)::integer end;
      r.last_log:='Duelo iniciado. O animal mais veloz começa (empate por sorteio).';
    else r.last_log:='Animal confirmado. Aguardando o adversário.'; end if;
    update public.fd15_duels set animal1=r.animal1,animal2=r.animal2,hp1=r.hp1,hp2=r.hp2,status=r.status,turn=r.turn,last_log=r.last_log,revision=revision+1,updated_at=now() where id=r.id returning * into r;
  elsif p_action in ('read','attack','heal','item','cancel','surrender') then
    r := (select d from public.fd15_duels d where d.id=p_room and (d.p1=uid or d.p2=uid) for update);
    if r.id is null then raise exception 'Sala não encontrada.'; end if;
    if p_action='read' and p_revision=r.revision then return jsonb_build_object('unchanged',true); end if;
    if p_action<>'read' then
      if p_revision is distinct from r.revision then raise exception 'A partida mudou. Atualize e tente novamente.'; end if;
      me := case when r.p1=uid then 1 else 2 end; foe := 3-me;
      if p_action='cancel' then
        if r.status<>'waiting' then raise exception 'Esta sala não pode ser cancelada.'; end if;
        update public.fd15_duels set status='cancelled',revision=revision+1,last_log='Sala cancelada.',updated_at=now() where id=r.id returning * into r;
      else
        if r.status<>'active' then raise exception 'A batalha não está ativa.'; end if;
        if p_action<>'surrender' and r.turn<>me then raise exception 'Aguarde o seu turno.'; end if;
        if me=1 then own_animal:=r.animal1; foe_animal:=r.animal2; myhp:=r.hp1; theirhp:=r.hp2; cures:=r.heals1; special:=r.item1; used:=r.used1;
        else own_animal:=r.animal2; foe_animal:=r.animal1; myhp:=r.hp2; theirhp:=r.hp1; cures:=r.heals2; special:=r.item2; used:=r.used2; end if;
        own_max:=public.fd21_hp(own_animal);
        boosted:=case when me=1 then r.boost1 else r.boost2 end;
        guarded:=case when me=1 then r.guard1 else r.guard2 end;
        enemy_guard:=case when me=1 then r.guard2 else r.guard1 end;
        if p_action='surrender' then
          victory:=case when me=1 then r.p2 else r.p1 end; finished:=true; message:='Um jogador desistiu do duelo.';
        elsif p_action in ('heal','item') then
          special:=case when p_action='heal' then 'heal' else p_code end;
          if special is null or special not in ('heal','boost','skip') then raise exception 'Item inválido.'; end if;
          if special='heal' and myhp>=own_max then raise exception 'A vida já está completa.'; end if;
          if special='boost' and boosted then raise exception 'Impulso já ativo.'; end if;
          if special='skip' and guarded then raise exception 'Defesa já ativa.'; end if;
          update public.fd19_items set heal=heal-case when special='heal' then 1 else 0 end, boost=boost-case when special='boost' then 1 else 0 end, skip=skip-case when special='skip' then 1 else 0 end where user_id=uid and (case special when 'heal' then heal when 'boost' then boost else skip end)>0;
          if not found then raise exception 'Item indisponível no inventário.'; end if;
          if special='heal' then healed:=least(25,own_max-myhp);myhp:=myhp+healed;message:=(own_animal->>'name')||' recuperou '||healed||' PV.';
          elsif special='boost' then boosted:=true;message:='Impulso preparado para o próximo ataque.';
          else guarded:=true;message:='Defesa preparada para o próximo dano.'; end if;
        else
          mult:=case when (own_animal->>'type',foe_animal->>'type') in (('agua','terra'),('terra','ar'),('ar','hibrido'),('hibrido','agua')) then 1.30
            when (foe_animal->>'type',own_animal->>'type') in (('agua','terra'),('terra','ar'),('ar','hibrido'),('hibrido','agua')) then 0.80 else 1.00 end;
          -- Escolha do golpe feita no cliente, dano e efeitos decididos no banco.
          move_id:=coalesce(p_code,'balanced');
          if move_id not in ('defensive','balanced','powerful') then raise exception 'Ataque inválido.'; end if;
          move_name:=case own_animal->>'type'
            when 'terra' then (array['Investida baixa','Impacto terrestre','Abalo sísmico'])[case move_id when 'defensive' then 1 when 'balanced' then 2 else 3 end]
            when 'agua' then (array['Onda defensiva','Jato aquático','Turbilhão'])[case move_id when 'defensive' then 1 when 'balanced' then 2 else 3 end]
            when 'ar' then (array['Voo rasante','Rajada de vento','Vendaval'])[case move_id when 'defensive' then 1 when 'balanced' then 2 else 3 end]
            else (array['Esquiva ativa','Ataque adaptativo','Força híbrida'])[case move_id when 'defensive' then 1 when 'balanced' then 2 else 3 end] end;
          strength:=case move_id when 'defensive' then 'DEFENSIVO' when 'balanced' then 'EQUILIBRADO' else 'POTENTE' end;
          roll:=random();
          mult:=mult*case move_id when 'defensive' then 0.65 when 'balanced' then 0.9+0.2*roll else 1.5 end;
          if boosted then mult:=mult*1.5;boosted:=false;end if;
          if move_id='powerful' and roll>=(60+((public.fd213_stats(own_animal)->>'accuracy')::integer/2))/100.0 then
            message:=(own_animal->>'name')||' · '||move_name||' ('||strength||'): ERROU!';
          else
            if enemy_guard then mult:=mult*0.5;enemy_guard:=false;end if;
            mult:=mult*(1-(public.fd213_stats(foe_animal)->>'defense')::numeric/200.0);
            dmg:=least(theirhp,greatest(1,round((own_animal->>'power')::numeric * mult)::integer));
            theirhp:=theirhp-dmg;
            message:=(own_animal->>'name')||' · '||move_name||' ('||strength||'): '||dmg||' de dano.';
            if move_id='defensive' then guarded:=true;message:=message||' Defesa ativada.';end if;
          end if;
          if theirhp=0 then finished:=true;victory:=uid;end if;
        end if;
        if me=1 then r.boost1:=boosted;r.guard1:=guarded;r.guard2:=enemy_guard;else r.boost2:=boosted;r.guard2:=guarded;r.guard1:=enemy_guard;end if;
        if me=1 then r.hp1:=myhp; r.hp2:=theirhp; r.heals1:=cures; r.used1:=used;
        else r.hp2:=myhp; r.hp1:=theirhp; r.heals2:=cures; r.used2:=used; end if;
        update public.fd15_duels set hp1=r.hp1,hp2=r.hp2,heals1=r.heals1,heals2=r.heals2,used1=r.used1,used2=r.used2,
          boost1=r.boost1,boost2=r.boost2,guard1=r.guard1,guard2=r.guard2,turn=foe,status=case when finished then 'finished' else 'active' end,
          winner=victory,revision=revision+1,last_log=message,updated_at=now() where id=r.id returning * into r;
        -- O bloqueio da linha + status + revisão tornam a recompensa única e atômica.
        if finished then
          insert into public.fd15_progress(user_id,total_xp) values(victory,1)
          on conflict(user_id) do update set total_xp=public.fd15_progress.total_xp+1;
        end if;
      end if;
    end if;
  else raise exception 'Ação inválida.';
  end if;
  me:=case when r.p1=uid then 1 else 2 end;
  xp := coalesce((select total_xp from public.fd15_progress where user_id=uid),0);
  return jsonb_build_object('id',r.id,'code',r.code,'status',r.status,'revision',r.revision,'my_turn',r.turn=me,'host',r.p1=uid,
    'player',case when me=1 then r.animal1 else r.animal2 end,'enemy',case when me=1 then r.animal2 else r.animal1 end,
    'hp',case when me=1 then r.hp1 else r.hp2 end,'enemy_hp',case when me=1 then r.hp2 else r.hp1 end,
    'heals',case when me=1 then r.heals1 else r.heals2 end,'item',case when me=1 then r.item1 else r.item2 end,
    'inventory',(select jsonb_build_object('heal',heal,'boost',boost,'skip',skip) from public.fd19_items where user_id=uid),'boosted',case when me=1 then r.boost1 else r.boost2 end,'guarded',case when me=1 then r.guard1 else r.guard2 end,'item_used',case when me=1 then r.used1 else r.used2 end,'log',r.last_log,'won',r.winner=uid,'total_xp',xp);
end;
$arena21$;
revoke all on function public.faunadex_arena(text,uuid,text,uuid,integer) from public,anon,authenticated;
grant execute on function public.faunadex_arena(text,uuid,text,uuid,integer) to authenticated;



notify pgrst, 'reload schema';
rollback;
