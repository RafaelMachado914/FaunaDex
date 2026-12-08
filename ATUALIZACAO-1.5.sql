-- FaunaDex 1.5: execute no SQL Editor antes de publicar os arquivos.
-- Não altera animais, fotografias nem autenticação existentes.
begin;
create table if not exists public.fd15_progress (
  user_id uuid primary key references auth.users(id) on delete cascade,
  total_xp bigint not null default 0 check(total_xp >= 0)
);
create table if not exists public.fd15_duels (
  id uuid primary key default gen_random_uuid(),
  code text not null unique default upper(substr(replace(gen_random_uuid()::text,'-',''),1,12)),
  p1 uuid not null references auth.users(id) on delete cascade,
  p2 uuid references auth.users(id) on delete cascade,
  animal1 jsonb not null, animal2 jsonb,
  hp1 integer not null default 100 check(hp1 between 0 and 100),
  hp2 integer not null default 100 check(hp2 between 0 and 100),
  heals1 integer not null default 2 check(heals1 between 0 and 2),
  heals2 integer not null default 2 check(heals2 between 0 and 2),
  item1 text not null check(item1 in ('boost','skip','heal')),
  item2 text check(item2 in ('boost','skip','heal')),
  used1 boolean not null default false, used2 boolean not null default false,
  turn integer not null default 1 check(turn in (1,2)),
  revision integer not null default 0,
  status text not null default 'waiting' check(status in ('waiting','active','finished','cancelled')),
  winner uuid, last_log text not null default 'Aguardando adversário.',
  updated_at timestamptz not null default now(),
  check(p2 is null or p2 <> p1)
);
create index if not exists fd15_duels_p1 on public.fd15_duels(p1,updated_at desc);
create index if not exists fd15_duels_p2 on public.fd15_duels(p2,updated_at desc);
alter table public.fd15_progress enable row level security;
alter table public.fd15_duels enable row level security;
revoke all on public.fd15_progress,public.fd15_duels from public,anon,authenticated;
-- Sem acesso direto às tabelas: somente a função abaixo pode conceder XP ou alterar a partida.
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
  message text; victory uuid; finished boolean := false;
begin
  if uid is null then raise exception 'Entre na sua conta.'; end if;
  if p_action = 'profile' then
    select coalesce((select total_xp from public.fd15_progress where user_id=uid),0) into xp;
    return jsonb_build_object('total_xp',xp);
  end if;
  if p_action = 'list' then
    select coalesce(jsonb_agg(to_jsonb(q) order by q.updated_at desc),'[]'::jsonb) into rooms
    from (select id,code,status,updated_at,case when p1=uid then animal1->>'name' else animal2->>'name' end as animal,
      case when p1=uid then animal2->>'name' else animal1->>'name' end as opponent,
      (winner=uid) as won
      from public.fd15_duels where (p1=uid or p2=uid) and status<>'cancelled'
      order by (status in ('active','waiting')) desc,updated_at desc limit 30) q;
    select coalesce((select total_xp from public.fd15_progress where user_id=uid),0) into xp;
    return jsonb_build_object('rooms',rooms,'total_xp',xp);
  end if;
  if p_action in ('create','join') then
    -- Serializa a criação/entrada de uma mesma conta. Um duelo aberto por vez.
    perform pg_advisory_xact_lock(hashtextextended(uid::text,15));
    if exists(select 1 from public.fd15_duels where (p1=uid or p2=uid) and status in ('waiting','active')) then
      raise exception 'Você já possui uma sala aberta. Retome ou encerre essa sala.';
    end if;
    select jsonb_build_object('id',id,'name',card->>'name','type',card->>'type','power',(card->>'power')::integer,'image',image)
      into a from public.animals where id=p_animal and user_id=uid;
    if a is null then raise exception 'Escolha um animal da sua própria coleção.'; end if;
    special := (array['boost','skip','heal'])[1+floor(random()*3)::integer];
    if p_action='create' then
      insert into public.fd15_duels(p1,animal1,item1) values(uid,a,special) returning * into r;
    else
      select * into r from public.fd15_duels where code=upper(btrim(p_code)) for update;
      if not found or r.status<>'waiting' or r.p1=uid then raise exception 'Sala indisponível ou código inválido.'; end if;
      update public.fd15_duels set p2=uid,animal2=a,item2=special,status='active',turn=1+floor(random()*2)::integer,
        revision=revision+1,last_log='Duelo iniciado. O primeiro turno foi sorteado.',updated_at=now() where id=r.id returning * into r;
    end if;
  elsif p_action in ('read','attack','heal','item','cancel','surrender') then
    select * into r from public.fd15_duels where id=p_room and (p1=uid or p2=uid) for update;
    if not found then raise exception 'Sala não encontrada.'; end if;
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
        if p_action='surrender' then
          victory:=case when me=1 then r.p2 else r.p1 end; finished:=true; message:='Um jogador desistiu do duelo.';
        elsif p_action='heal' or (p_action='item' and special='heal') then
          if p_action='heal' and cures=0 then raise exception 'Você não tem mais curas.'; end if;
          if p_action='item' and used then raise exception 'Item já utilizado.'; end if;
          if myhp=100 then raise exception 'A vida já está completa.'; end if;
          healed:=least(25,100-myhp); myhp:=myhp+healed;
          if p_action='heal' then cures:=cures-1; else used:=true; end if;
          message:=(own_animal->>'name')||' recuperou '||healed||' PV.';
        elsif p_action='item' and special='skip' then
          if used then raise exception 'Item já utilizado.'; end if;
          used:=true; skip_turn:=true; message:=(own_animal->>'name')||' bloqueou o próximo turno adversário.';
        else
          if p_action='item' and used then raise exception 'Item já utilizado.'; end if;
          mult:=case when (own_animal->>'type',foe_animal->>'type') in (('agua','terra'),('terra','ar'),('ar','hibrido'),('hibrido','agua')) then 1.30
            when (foe_animal->>'type',own_animal->>'type') in (('agua','terra'),('terra','ar'),('ar','hibrido'),('hibrido','agua')) then 0.80 else 1.00 end;
          if p_action='item' then used:=true; mult:=mult*1.5; end if;
          dmg:=least(theirhp,greatest(1,round((own_animal->>'power')::numeric * mult)::integer));
          theirhp:=theirhp-dmg;
          message:=(own_animal->>'name')||case when p_action='item' then ' usou impulso: ' else ' atacou: ' end||dmg||' de dano.';
          if theirhp=0 then finished:=true; victory:=uid; end if;
        end if;
        if me=1 then r.hp1:=myhp; r.hp2:=theirhp; r.heals1:=cures; r.used1:=used;
        else r.hp2:=myhp; r.hp1:=theirhp; r.heals2:=cures; r.used2:=used; end if;
        update public.fd15_duels set hp1=r.hp1,hp2=r.hp2,heals1=r.heals1,heals2=r.heals2,used1=r.used1,used2=r.used2,
          turn=case when skip_turn then me else foe end,status=case when finished then 'finished' else 'active' end,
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
  select coalesce((select total_xp from public.fd15_progress where user_id=uid),0) into xp;
  return jsonb_build_object('id',r.id,'code',r.code,'status',r.status,'revision',r.revision,'my_turn',r.turn=me,
    'player',case when me=1 then r.animal1 else r.animal2 end,'enemy',case when me=1 then r.animal2 else r.animal1 end,
    'hp',case when me=1 then r.hp1 else r.hp2 end,'enemy_hp',case when me=1 then r.hp2 else r.hp1 end,
    'heals',case when me=1 then r.heals1 else r.heals2 end,'item',case when me=1 then r.item1 else r.item2 end,
    'item_used',case when me=1 then r.used1 else r.used2 end,'log',r.last_log,'won',r.winner=uid,'total_xp',xp);
end;
$$;
revoke all on function public.faunadex_arena(text,uuid,text,uuid,integer) from public,anon,authenticated;
grant execute on function public.faunadex_arena(text,uuid,text,uuid,integer) to authenticated;
commit;
