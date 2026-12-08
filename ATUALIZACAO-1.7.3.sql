-- FaunaDex 1.7: execute depois de 1.4, 1.5 e 1.6. Não apaga dados.
begin;
create table if not exists public.fd17_profiles (
 user_id uuid primary key references auth.users(id) on delete cascade,
 nickname text not null check(char_length(nickname) between 3 and 24),
 avatar text not null default '◆',
 friend_code text not null unique default upper(replace(gen_random_uuid()::text,'-',''))
);
create unique index if not exists fd17_nickname_unique on public.fd17_profiles(lower(nickname));
alter table public.fd17_profiles add column if not exists avatar text not null default '◆';
create table if not exists public.fd17_friends (
 sender uuid not null references auth.users(id) on delete cascade,
 recipient uuid not null references auth.users(id) on delete cascade,
 status text not null default 'pending' check(status in ('pending','accepted')),
 created_at timestamptz not null default now(),
 primary key(sender,recipient),check(sender<>recipient)
);
create unique index if not exists fd17_friend_pair on public.fd17_friends((least(sender,recipient)),(greatest(sender,recipient)));
create table if not exists public.fd17_achievements (
 user_id uuid not null references auth.users(id) on delete cascade,
 achievement text not null, unlocked_at timestamptz not null default now(), notified boolean not null default false,
 primary key(user_id,achievement)
);
create table if not exists public.fd17_challenges (
 room_id uuid not null references public.fd15_duels(id) on delete cascade,
 recipient uuid not null references auth.users(id) on delete cascade,
 primary key(room_id,recipient)
);
alter table public.fd17_profiles enable row level security;
alter table public.fd17_friends enable row level security;
alter table public.fd17_achievements enable row level security;
alter table public.fd17_challenges enable row level security;
revoke all on public.fd17_profiles,public.fd17_friends,public.fd17_achievements,public.fd17_challenges from public,anon,authenticated;
create or replace function public.fd17_rarity(power integer) returns text language sql immutable set search_path='' as $$
 select case when power between 1 and 15 then 'comum' when power between 16 and 25 then 'incomum' when power between 26 and 35 then 'raro' when power between 36 and 44 then 'epico' when power between 45 and 50 then 'lendario' else 'indefinida' end;
$$;
create or replace function public.fd17_metrics(uid uuid) returns jsonb language sql stable security definer set search_path='' as $$
 with a as (select card->>'type' as t, public.fd17_rarity(case when card->>'power' ~ '^[0-9]{1,2}$' then (card->>'power')::int else null end) as rarity from public.animals where user_id=uid),
 d as (select *, case when p1=uid then hp1 else hp2 end as own_hp,case when p1=uid then hp2 else hp1 end as foe_hp,case when p1=uid then animal1 else animal2 end as own_card,case when p1=uid then animal2 else animal1 end as foe_card from public.fd15_duels where (p1=uid or p2=uid) and status='finished')
 select (select jsonb_build_object('animals',count(*),'agua',count(*) filter(where t='agua'),'terra',count(*) filter(where t='terra'),'ar',count(*) filter(where t='ar'),'hibrido',count(*) filter(where t='hibrido'),'types',count(distinct t) filter(where t in ('agua','terra','ar','hibrido')),'comum',count(*) filter(where rarity='comum'),'incomum',count(*) filter(where rarity='incomum'),'raro',count(*) filter(where rarity='raro'),'epico',count(*) filter(where rarity='epico'),'lendario',count(*) filter(where rarity='lendario'),'rare_plus',count(*) filter(where rarity in ('raro','epico','lendario'))) from a)
 || (select jsonb_build_object('duels',count(*),'wins',count(*) filter(where winner=uid),'closewin',count(*) filter(where winner=uid and own_hp between 1 and 10 and foe_hp=0),'underdog',count(*) filter(where winner=uid and foe_hp=0 and (own_card->>'power')::int < (foe_card->>'power')::int)) from d)
 || jsonb_build_object('friends',(select count(*) from public.fd17_friends where (sender=uid or recipient=uid) and status='accepted'));
$$;
create or replace function public.fd17_award(uid uuid) returns integer language plpgsql security definer set search_path='' as $$
declare metrics jsonb; n integer;
begin
 -- O bloqueio e a chave primária impedem concessão dupla, inclusive em dispositivos diferentes.
 perform pg_advisory_xact_lock(hashtextextended(uid::text,17));
 metrics:=public.fd17_metrics(uid);
 insert into public.fd17_achievements(user_id,achievement)
 select uid,v.id from (values
    ('first','animals',1),
    ('five','animals',5),
    ('ten','animals',10),
    ('naturalist','animals',25),
    ('fifty','animals',50),
    ('hundred','animals',100),
    ('water','agua',10),
    ('earth','terra',10),
    ('air','ar',10),
    ('hybrid','hibrido',10),
    ('elements','types',4),
    ('common','comum',1),
    ('uncommon','incomum',1),
    ('rare','raro',1),
    ('epic','epico',1),
    ('legend','lendario',1),
    ('rare_five','rare_plus',5),
    ('win1','wins',1),
    ('win5','wins',5),
    ('win10','wins',10),
    ('win25','wins',25),
    ('win50','wins',50),
    ('duel1','duels',1),
    ('duel10','duels',10),
    ('duel25','duels',25),
    ('friend1','friends',1),
    ('friend3','friends',3),
    ('friend5','friends',5),
    ('closewin','closewin',1),
    ('underdog','underdog',1)
 ) as v(id,metric,goal) where coalesce((metrics->>v.metric)::bigint,0)>=v.goal
 on conflict(user_id,achievement) do nothing;
 get diagnostics n = row_count;
 if n>0 then
   insert into public.fd15_progress(user_id,total_xp) values(uid,n*2)
   on conflict(user_id) do update set total_xp=public.fd15_progress.total_xp+excluded.total_xp;
 end if;
 return n;
end; $$;
-- Estatísticas privadas: só o dono ou amigos aceitos podem consultar o perfil completo.
create or replace function public.fd17_profile_data(uid uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('id',p.user_id,'nickname',p.nickname,'avatar',p.avatar,'friend_code',p.friend_code,'total_xp',coalesce(x.total_xp,0),'metrics',public.fd17_metrics(uid),'achievements',coalesce((select jsonb_agg(jsonb_build_object('id',a.achievement,'date',a.unlocked_at,'notified',a.notified) order by a.unlocked_at,a.achievement) from public.fd17_achievements a where a.user_id=uid),'[]'::jsonb))
 from public.fd17_profiles p left join public.fd15_progress x on x.user_id=p.user_id where p.user_id=uid;
$$;
create or replace function public.faunadex_social(p_action text,p_target uuid default null,p_value text default null,p_room uuid default null) returns jsonb language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); f public.fd17_friends%rowtype; target uuid; outdata jsonb; roomrow public.fd15_duels%rowtype;
begin
 if uid is null then raise exception 'Entre na sua conta.'; end if;
 -- Nome inicial anônimo, sem expor o e-mail ou o nome Google.
 insert into public.fd17_profiles(user_id,nickname) values(uid,'Explorador-'||substr(replace(uid::text,'-',''),1,12)) on conflict(user_id) do nothing;
 if p_action='sync' then
   perform public.fd17_award(uid);
   return public.fd17_profile_data(uid);
 elsif p_action='ack' then
   update public.fd17_achievements set notified=true where user_id=uid and achievement=p_value;
   return jsonb_build_object('ok',true);
 elsif p_action='rename' then
   if p_value is null or char_length(btrim(p_value)) not between 3 and 24 or btrim(p_value) !~ '^[[:alnum:]_ -]+$' or lower(btrim(p_value)) like 'explorador-%' then raise exception 'Nome: 3 a 24 letras, números, espaços, _ ou -. Prefixo Explorador- reservado.'; end if;
   begin update public.fd17_profiles set nickname=btrim(p_value) where user_id=uid;
   exception when unique_violation then raise exception 'Esse nome já está em uso.'; end;
   return public.fd17_profile_data(uid);
 elsif p_action='avatar' then
   if p_value is null or p_value not in ('◆','◇','●','▲','■','✦','☼','♣') then raise exception 'Avatar inválido.'; end if;
   update public.fd17_profiles set avatar=p_value where user_id=uid;
   return public.fd17_profile_data(uid);
 elsif p_action='lookup' then
   select user_id into target from public.fd17_profiles where (friend_code=upper(btrim(p_value)) or lower(nickname)=lower(btrim(p_value))) and user_id<>uid limit 1;
   if target is null then raise exception 'Jogador não encontrado. Confira o nome ou código.'; end if;
   return (select jsonb_build_object('id',user_id,'nickname',nickname,'avatar',avatar) from public.fd17_profiles where user_id=target);
 elsif p_action='friends' then
   select coalesce(jsonb_agg(jsonb_build_object('id',p.user_id,'nickname',p.nickname,'avatar',p.avatar,'status',f1.status,'incoming',f1.recipient=uid) order by p.nickname),'[]'::jsonb) into outdata from public.fd17_friends f1 join public.fd17_profiles p on p.user_id=case when f1.sender=uid then f1.recipient else f1.sender end where f1.sender=uid or f1.recipient=uid;
   return jsonb_build_object('friends',outdata,'challenges',coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'code',d.code,'nickname',p.nickname,'avatar',p.avatar,'animal',d.animal1->>'name') order by d.updated_at desc) from public.fd17_challenges c join public.fd15_duels d on d.id=c.room_id join public.fd17_profiles p on p.user_id=d.p1 where c.recipient=uid and d.status='waiting' and exists(select 1 from public.fd17_friends f2 where f2.status='accepted' and least(f2.sender,f2.recipient)=least(uid,d.p1) and greatest(f2.sender,f2.recipient)=greatest(uid,d.p1))),'[]'::jsonb));
 elsif p_action in ('request','accept','remove','friend_profile','invite') then
   if p_target is null or p_target=uid or not exists(select 1 from public.fd17_profiles where user_id=p_target) then raise exception 'Jogador inválido.'; end if;
   if p_action='request' then
     insert into public.fd17_friends(sender,recipient) values(uid,p_target) on conflict do nothing;
     return jsonb_build_object('ok',true);
   end if;
   select * into f from public.fd17_friends where least(sender,recipient)=least(uid,p_target) and greatest(sender,recipient)=greatest(uid,p_target) for update;
   if not found then raise exception 'Amizade não encontrada.'; end if;
   if p_action='accept' then
     if f.recipient<>uid or f.status<>'pending' then raise exception 'Solicitação inválida.'; end if;
     update public.fd17_friends set status='accepted' where sender=f.sender and recipient=f.recipient;
   elsif p_action='remove' then
     delete from public.fd17_friends where sender=f.sender and recipient=f.recipient;
   elsif p_action='friend_profile' then
     if f.status<>'accepted' then raise exception 'Apenas amigos podem ver o perfil.'; end if;
     return public.fd17_profile_data(p_target);
   elsif p_action='invite' then
     if f.status<>'accepted' then raise exception 'Apenas amigos podem ser convidados.'; end if;
     select * into roomrow from public.fd15_duels where id=p_room and p1=uid and status='waiting';
     if not found then raise exception 'Crie uma sala antes de convidar.'; end if;
     insert into public.fd17_challenges(room_id,recipient) values(p_room,p_target) on conflict do nothing;
   end if;
   return jsonb_build_object('ok',true);
 elsif p_action='dismiss' then
   delete from public.fd17_challenges where recipient=uid and room_id=p_room;
   return jsonb_build_object('ok',true);
 else raise exception 'Ação inválida.';
 end if;
end; $$;
revoke all on function public.fd17_metrics(uuid),public.fd17_award(uuid),public.fd17_profile_data(uuid),public.fd17_rarity(integer),public.faunadex_social(text,uuid,text,uuid) from public,anon,authenticated;
grant execute on function public.faunadex_social(text,uuid,text,uuid) to authenticated;
-- Recompensas também são avaliadas na mesma transação da ação que as desbloqueia.
-- A sincronização retroativa continua cobrindo dados anteriores à migração.
create or replace function public.fd17_on_animal() returns trigger language plpgsql security definer set search_path='' as $$
begin perform public.fd17_award(new.user_id); return new; end; $$;
create or replace function public.fd17_on_friend() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.status='accepted' and old.status is distinct from new.status then
   perform public.fd17_award(least(new.sender,new.recipient));
   perform public.fd17_award(greatest(new.sender,new.recipient));
 end if;
 return new;
end; $$;
create or replace function public.fd17_on_duel() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.status='finished' and old.status is distinct from new.status and new.p2 is not null then
   perform public.fd17_award(least(new.p1,new.p2));
   perform public.fd17_award(greatest(new.p1,new.p2));
 end if;
 return new;
end; $$;
revoke all on function public.fd17_on_animal(),public.fd17_on_friend(),public.fd17_on_duel() from public,anon,authenticated;
drop trigger if exists fd17_award_animal on public.animals;
create trigger fd17_award_animal after insert on public.animals for each row execute function public.fd17_on_animal();
drop trigger if exists fd17_award_friend on public.fd17_friends;
create trigger fd17_award_friend after update of status on public.fd17_friends for each row execute function public.fd17_on_friend();
drop trigger if exists fd17_award_duel on public.fd15_duels;
create trigger fd17_award_duel after update of status on public.fd15_duels for each row execute function public.fd17_on_duel();
commit;
