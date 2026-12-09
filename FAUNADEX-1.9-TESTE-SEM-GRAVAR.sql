-- TESTE: executa em transacao e reverte no final. Nao aplicar como atualizacao definitiva.
-- FaunaDex 1.9: atualizacao do banco existente, sem transferencia de dados.
-- Execute o arquivo inteiro em uma unica transacao.
begin;
-- Dependencia da versao 1.4, recriada sem restaurar o indice de unicidade antigo.
create or replace function public.faunadex_species_key(value text)
returns text language sql immutable strict set search_path = '' as $$
  select case when split_part(key, ' ', 2) in ('sp','spp','cf','aff','indet','species') then null else key end
  from (select regexp_replace(substring(lower(btrim(value)) from '^[a-z]+[[:space:]]+[a-z]+(?:[[:space:]]|$)'), '[[:space:]]+', ' ', 'g') as raw) a
  cross join lateral (select btrim(raw) as key) b;
$$;

create table if not exists public.fd19_items(user_id uuid primary key references auth.users(id) on delete cascade,heal integer not null default 2 check(heal>=0),boost integer not null default 1 check(boost>=0),skip integer not null default 1 check(skip>=0),last_claim date,claims integer not null default 0 check(claims>=0));
alter table public.fd19_items enable row level security;
revoke all on public.fd19_items from public,anon,authenticated;
alter table public.fd15_duels add column if not exists boost1 boolean not null default false,add column if not exists boost2 boolean not null default false,add column if not exists guard1 boolean not null default false,add column if not exists guard2 boolean not null default false;
create or replace function public.fd19_inventory(p_action text) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); r public.fd19_items%rowtype; today date:=(now() at time zone 'America/Sao_Paulo')::date; n integer; kind text; amount integer;
begin
 if u is null or not exists(select 1 from public.fd18_acceptance where user_id=u and version='1.0') then raise exception 'Aceite os termos.'; end if;
 if p_action is null or p_action not in ('status','claim') then raise exception 'Ação inválida.'; end if;
 insert into public.fd19_items(user_id) values(u) on conflict do nothing;
 r := (select i from public.fd19_items i where i.user_id=u for update);
 n:=case when r.last_claim=today then ((r.claims-1)%7)+1 else (r.claims%7)+1 end;
 kind:=(array['heal','boost','heal','skip','heal','boost','heal'])[n]; amount:=case when n in (5,7) then 2 else 1 end;
 if p_action='claim' then
  if r.last_claim=today then raise exception 'Recompensa já resgatada hoje.';end if;
  update public.fd19_items set heal=heal+case when kind='heal' then amount else 0 end,boost=boost+case when kind='boost' then amount else 0 end,skip=skip+case when kind='skip' then amount else 0 end,last_claim=today,claims=claims+1 where user_id=u returning * into r;
 end if;
 return jsonb_build_object('items',jsonb_build_object('heal',r.heal,'boost',r.boost,'skip',r.skip),'day',n,'reward',kind,'quantity',amount,'claimed',coalesce(r.last_claim=today,false));
end;$$;
revoke all on function public.fd19_inventory(text) from public,anon,authenticated;
grant execute on function public.fd19_inventory(text) to authenticated;
-- Apenas cães e gatos domésticos; exceções identificáveis por raça.
create or replace function public.fd19_pet_key(c jsonb) returns text language sql immutable set search_path='' as $$
 select case when k='canis familiaris' or (k='canis lupus' and (n ~ 'cachorro|cão|cao|pug|dog|pastor|labrador|bulldog|poodle|chihuahua|pinscher|rottweiler|beagle|shih|husky|golden|dachshund|vira.lata' or c->>'domestic'='true')) then case when n ~ 'chihuahua' then 'dog:chihuahua' when n ~ 'dachshund|salsicha' then 'dog:dachshund' when n ~ 'pug' then 'dog:pug' when n ~ 'bulldog' then 'dog:bulldog' else 'dog' end when k in ('felis catus','felis domesticus') then case when n ~ 'sphynx|esfinge|sem pelo|sem pêlo' then 'cat:sphynx' else 'cat' end else null end from (select public.faunadex_species_key(c->>'scientific') k,lower(coalesce(c->>'name','')) n) x;
$$;
drop index if exists public.animals_owner_species_unique;
-- Bloqueio transacional em vez de índice: preserva eventuais duplicatas históricas.
create or replace function public.fd19_pet_guard() returns trigger language plpgsql security definer set search_path='' as $$
declare k text:=public.fd19_pet_key(new.card);
begin if k is not null then perform pg_advisory_xact_lock(hashtextextended(new.user_id::text,19));if exists(select 1 from public.animals where user_id=new.user_id and id<>new.id and public.fd19_pet_key(card)=k) then raise exception 'Este cão/gato ou raça especial já está registrado.' using errcode='23505';end if;end if;return new;end;$$;
drop trigger if exists fd19_pet_guard on public.animals;
create trigger fd19_pet_guard before insert on public.animals for each row execute function public.fd19_pet_guard();
revoke all on function public.fd19_pet_guard() from public,anon,authenticated;
create or replace function public.fd17_metrics(uid uuid) returns jsonb language sql stable security definer set search_path='' as $$
 with a as (select card->>'type' as t, case when public.fd19_pet_key(card) is not null then 'comum' else public.fd17_rarity(case when card->>'power' ~ '^[0-9]{1,2}$' then (card->>'power')::int else null end) end as rarity from public.animals where user_id=uid),
 d as (select *, case when p1=uid then hp1 else hp2 end as own_hp,case when p1=uid then hp2 else hp1 end as foe_hp,case when p1=uid then animal1 else animal2 end as own_card,case when p1=uid then animal2 else animal1 end as foe_card from public.fd15_duels where (p1=uid or p2=uid) and status='finished')
 select (select jsonb_build_object('animals',count(*),'agua',count(*) filter(where t='agua'),'terra',count(*) filter(where t='terra'),'ar',count(*) filter(where t='ar'),'hibrido',count(*) filter(where t='hibrido'),'types',count(distinct t) filter(where t in ('agua','terra','ar','hibrido')),'comum',count(*) filter(where rarity='comum'),'incomum',count(*) filter(where rarity='incomum'),'raro',count(*) filter(where rarity='raro'),'epico',count(*) filter(where rarity='epico'),'lendario',count(*) filter(where rarity='lendario'),'rare_plus',count(*) filter(where rarity in ('raro','epico','lendario'))) from a)
 || (select jsonb_build_object('duels',count(*),'wins',count(*) filter(where winner=uid),'closewin',count(*) filter(where winner=uid and own_hp between 1 and 10 and foe_hp=0),'underdog',count(*) filter(where winner=uid and foe_hp=0 and (own_card->>'power')::int < (foe_card->>'power')::int)) from d)
 || jsonb_build_object('friends',(select count(*) from public.fd17_friends where (sender=uid or recipient=uid) and status='accepted'));
$$;
create or replace function public.faunadex_arena(
  p_action text, p_room uuid default null, p_code text default null,
  p_animal uuid default null, p_revision integer default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  r public.fd15_duels%rowtype;
  a jsonb; own_animal jsonb; foe_animal jsonb;
  me integer; foe integer; myhp integer; theirhp integer; cures integer; special text; used boolean;
  xp bigint; rooms jsonb; dmg integer; healed integer; mult numeric; skip_turn boolean := false;
  message text; roll numeric; strength text; boosted boolean; guarded boolean; enemy_guard boolean; victory uuid; finished boolean := false;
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
    -- Serializa a criação/entrada de uma mesma conta. Um duelo aberto por vez.
    perform pg_advisory_xact_lock(hashtextextended(uid::text,15));
    if exists(select 1 from public.fd15_duels where (p1=uid or p2=uid) and status in ('waiting','active')) then
      raise exception 'Você já possui uma sala aberta. Retome ou encerre essa sala.';
    end if;
    a := (select jsonb_build_object('id',id,'name',card->>'name','type',card->>'type','power',(card->>'power')::integer,'image',image)
      from public.animals where id=p_animal and user_id=uid);
    if a is null then raise exception 'Escolha um animal da sua própria coleção.'; end if;
    special := 'heal';
    if p_action='create' then
      if p_code is null then
        -- Compatibilidade com clientes 1.5 ainda em cache.
        insert into public.fd15_duels(p1,animal1,item1) values(uid,a,special) returning * into r;
      else
        if p_code !~ '^[0-9]{6}$' then raise exception 'Digite um código de 6 números.'; end if;
        insert into public.fd15_duels(p1,animal1,item1,code)
          values(uid,a,special,p_code) on conflict (code) do nothing returning * into r;
        if not found then raise exception 'Este código já foi utilizado. Escolha outros 6 números.'; end if;
      end if;
    else
      r := (select d from public.fd15_duels d where d.code=upper(btrim(p_code)) for update);
      if r.id is null or r.status<>'waiting' or r.p1=uid then raise exception 'Sala indisponível ou código inválido.'; end if;
      update public.fd15_duels set p2=uid,animal2=a,item2=special,status='active',turn=1+floor(random()*2)::integer,
        revision=revision+1,last_log='Duelo iniciado. O primeiro turno foi sorteado.',updated_at=now() where id=r.id returning * into r;
    end if;
  elsif p_action in ('read','attack','heal','item','cancel','surrender') then
    r := (select d from public.fd15_duels d where d.id=p_room and (d.p1=uid or d.p2=uid) for update);
    if r.id is null then raise exception 'Sala não encontrada.'; end if;
    if p_action='read' and p_revision=r.revision then return jsonb_build_object('unchanged',true); end if;
    if p_action<>'read' then
      if p_revision is distinct from r.revision then raise exception 'A partida mudou. Atualize e tente novamente.'; end if;
      me := case when r.p1=uid then 1 else 2 end; foe := 3-me;
      if p_action='cancel' then
        if r.status<>'waiting' or me<>1 then raise exception 'Esta sala não pode ser cancelada.'; end if;
        update public.fd15_duels set status='cancelled',revision=revision+1,last_log='Sala cancelada.',updated_at=now() where id=r.id returning * into r;
      else
        if r.status<>'active' then raise exception 'A batalha não está ativa.'; end if;
        if p_action<>'surrender' and r.turn<>me then raise exception 'Aguarde o seu turno.'; end if;
        if me=1 then own_animal:=r.animal1; foe_animal:=r.animal2; myhp:=r.hp1; theirhp:=r.hp2; cures:=r.heals1; special:=r.item1; used:=r.used1;
        else own_animal:=r.animal2; foe_animal:=r.animal1; myhp:=r.hp2; theirhp:=r.hp1; cures:=r.heals2; special:=r.item2; used:=r.used2; end if;
        boosted:=case when me=1 then r.boost1 else r.boost2 end;
        guarded:=case when me=1 then r.guard1 else r.guard2 end;
        enemy_guard:=case when me=1 then r.guard2 else r.guard1 end;
        if p_action='surrender' then
          victory:=case when me=1 then r.p2 else r.p1 end; finished:=true; message:='Um jogador desistiu do duelo.';
        elsif p_action in ('heal','item') then
          special:=case when p_action='heal' then 'heal' else p_code end;
          if special is null or special not in ('heal','boost','skip') then raise exception 'Item inválido.'; end if;
          if special='heal' and myhp=100 then raise exception 'A vida já está completa.'; end if;
          if special='boost' and boosted then raise exception 'Impulso já ativo.'; end if;
          if special='skip' and guarded then raise exception 'Defesa já ativa.'; end if;
          update public.fd19_items set heal=heal-case when special='heal' then 1 else 0 end, boost=boost-case when special='boost' then 1 else 0 end, skip=skip-case when special='skip' then 1 else 0 end where user_id=uid and (case special when 'heal' then heal when 'boost' then boost else skip end)>0;
          if not found then raise exception 'Item indisponível no inventário.'; end if;
          if special='heal' then healed:=least(25,100-myhp);myhp:=myhp+healed;message:=(own_animal->>'name')||' recuperou '||healed||' PV.';
          elsif special='boost' then boosted:=true;message:='Impulso preparado para o próximo ataque.';
          else guarded:=true;message:='Defesa preparada para o próximo dano.'; end if;
        else
          mult:=case when (own_animal->>'type',foe_animal->>'type') in (('agua','terra'),('terra','ar'),('ar','hibrido'),('hibrido','agua')) then 1.30
            when (foe_animal->>'type',own_animal->>'type') in (('agua','terra'),('terra','ar'),('ar','hibrido'),('hibrido','agua')) then 0.80 else 1.00 end;
          roll:=random(); strength:=case when roll<0.25 then 'FRACO' when roll<0.75 then 'MÉDIO' else 'FORTE' end;
          mult:=mult*case when roll<0.25 then 0.7 when roll<0.75 then 1.0 else 1.3 end;
          if boosted then mult:=mult*1.5;boosted:=false;end if;
          if enemy_guard then mult:=mult*0.5;enemy_guard:=false;end if;
          dmg:=least(theirhp,greatest(1,round((own_animal->>'power')::numeric * mult)::integer));
          theirhp:=theirhp-dmg;message:=(own_animal->>'name')||' · ataque '||strength||': '||dmg||' de dano.';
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
  return jsonb_build_object('id',r.id,'code',r.code,'status',r.status,'revision',r.revision,'my_turn',r.turn=me,
    'player',case when me=1 then r.animal1 else r.animal2 end,'enemy',case when me=1 then r.animal2 else r.animal1 end,
    'hp',case when me=1 then r.hp1 else r.hp2 end,'enemy_hp',case when me=1 then r.hp2 else r.hp1 end,
    'heals',case when me=1 then r.heals1 else r.heals2 end,'item',case when me=1 then r.item1 else r.item2 end,
    'inventory',(select jsonb_build_object('heal',heal,'boost',boost,'skip',skip) from public.fd19_items where user_id=uid),'boosted',case when me=1 then r.boost1 else r.boost2 end,'guarded',case when me=1 then r.guard1 else r.guard2 end,'item_used',case when me=1 then r.used1 else r.used2 end,'log',r.last_log,'won',r.winner=uid,'total_xp',xp);
end;
$$;
revoke all on function public.faunadex_arena(text,uuid,text,uuid,integer) from public,anon,authenticated;
grant execute on function public.faunadex_arena(text,uuid,text,uuid,integer) to authenticated;

create or replace function public.fd18_save(p_ticket uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare t public.fd18_scans%rowtype;
begin
 t := (select sc from public.fd18_scans sc where sc.id=p_ticket and sc.user_id=auth.uid() and sc.image is not null and sc.card is not null and sc.created_at>now()-interval '15 minutes' for update);
 if t.id is null then raise exception 'Scan inválido, utilizado ou expirado.'; end if;
 perform pg_advisory_xact_lock(hashtextextended(t.user_id::text,19));
 insert into public.animals(id,user_id,card,image) values(t.id,t.user_id,t.card,t.image);
 update public.fd18_scans set card=null,image=null where id=t.id;
 return jsonb_build_object('id',t.id,'card',t.card,'image',t.image);
end;$$;
create or replace function public.fd18_privacy(p_action text) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();
begin
 if u is null then raise exception 'Entre na conta.'; end if;
 if p_action='accept' then insert into public.fd18_acceptance(user_id,version) values(u,'1.0') on conflict(user_id) do update set version=excluded.version,accepted_at=now(); end if;
 if p_action in ('accept','status') then return jsonb_build_object('accepted',exists(select 1 from public.fd18_acceptance where user_id=u and version='1.0')); end if;
 if p_action='export' then return jsonb_build_object('profile',public.fd17_profile_data(u),'animals',coalesce((select jsonb_agg(to_jsonb(a)) from public.animals a where user_id=u),'[]'::jsonb),'friends',coalesce((select jsonb_agg(to_jsonb(f)) from public.fd17_friends f where sender=u or recipient=u),'[]'::jsonb),'duels',coalesce((select jsonb_agg(to_jsonb(d)-'animal1'-'animal2') from public.fd15_duels d where p1=u or p2=u),'[]'::jsonb),'inventory',(select to_jsonb(i) from public.fd19_items i where user_id=u),'acceptance',(select to_jsonb(a) from public.fd18_acceptance a where user_id=u)); end if;
 raise exception 'Ação inválida.';
end;$$;

rollback;
