-- BIOTRIX 2.1.4. Requer banco 2.1.3. Não apaga dados nem altera BioCargas.
begin;
alter table public.fd15_duels add column if not exists team_mode boolean not null default false;
alter table public.fd15_duels add column if not exists team1 jsonb not null default '[]'::jsonb;
alter table public.fd15_duels add column if not exists team2 jsonb not null default '[]'::jsonb;
alter table public.fd15_duels add column if not exists team_pos1 integer not null default 0;
alter table public.fd15_duels add column if not exists team_pos2 integer not null default 0;
alter table public.fd15_duels add column if not exists team_budget1 jsonb not null default '{"heal":2,"boost":1,"skip":1,"switch":2}'::jsonb;
alter table public.fd15_duels add column if not exists team_budget2 jsonb not null default '{"heal":2,"boost":1,"skip":1,"switch":2}'::jsonb;
create or replace function public.fd214_team_summary(t jsonb) returns jsonb language sql immutable set search_path='' as $team214$
  select coalesce(jsonb_agg(e-'image' order by ord),'[]'::jsonb) from jsonb_array_elements(t) with ordinality as x(e,ord);
$team214$;
revoke all on function public.fd214_team_summary(jsonb) from public,anon,authenticated;
create or replace function public.faunadex_arena(
  p_action text, p_room uuid default null, p_code text default null,
  p_animal uuid default null, p_revision integer default null
) returns jsonb language plpgsql security definer set search_path = '' as $arena21$
declare
  uid uuid := auth.uid();
  r public.fd15_duels%rowtype;
  a jsonb; roster jsonb; own_team jsonb; foe_team jsonb; own_budget jsonb; foe_budget jsonb; ids uuid[]; member_id uuid; own_pos integer; foe_pos integer; next_pos integer; own_max integer; own_animal jsonb; foe_animal jsonb;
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
      if p_code='team' and (select count(*) from public.animals where user_id=uid)<3 then raise exception 'Você precisa de três animais para uma equipe.'; end if;
      for attempt in 1..40 loop
        generated_code:=lpad(floor(random()*1000000)::integer::text,6,'0');
        insert into public.fd15_duels(p1,animal1,item1,code,team_mode) values(uid,'{}'::jsonb,'heal',generated_code,coalesce(p_code='team',false)) on conflict (code) do nothing returning * into r;
        exit when found;
      end loop;
      if r.id is null then raise exception 'Não foi possível gerar um código. Tente novamente.'; end if;
    else
      r := (select d from public.fd15_duels d where d.code=upper(btrim(p_code)) for update);
      if r.id is null or r.status<>'waiting' or r.p1=uid or r.p2 is not null then raise exception 'Sala indisponível ou código inválido.'; end if;
      if r.team_mode and (select count(*) from public.animals where user_id=uid)<3 then raise exception 'Você precisa de três animais para entrar nesta sala.'; end if;
      update public.fd15_duels set p2=uid,animal2='{}'::jsonb,item2='heal',revision=revision+1,last_log='Adversário entrou. Escolham seus animais.',updated_at=now() where id=r.id returning * into r;
    end if;
  elsif p_action in ('select','select-team') then
    perform pg_advisory_xact_lock(hashtextextended(uid::text,15));
    r:=(select d from public.fd15_duels d where d.id=p_room and (d.p1=uid or d.p2=uid) for update);
    if r.id is null or r.status<>'waiting' then raise exception 'Sala indisponível.'; end if;
    if p_revision is distinct from r.revision then raise exception 'A sala mudou. Aguarde a atualização e confirme novamente.'; end if;
    if (r.p1=uid and r.animal1 ? 'id') or (r.p2=uid and r.animal2 ? 'id') then raise exception 'Animal já confirmado.'; end if;
    if r.team_mode then
      if p_action<>'select-team' or p_code is null then raise exception 'Selecione três animais diferentes.'; end if;
      ids:=string_to_array(p_code,',')::uuid[];
      if cardinality(ids)<>3 or (select count(distinct x) from unnest(ids) x)<>3 then raise exception 'Selecione três animais diferentes.'; end if;
      roster:='[]'::jsonb;
      foreach member_id in array ids loop
        a:=(select jsonb_build_object('id',id,'name',coalesce(nullif(card->>'nickname',''),card->>'name'),'max_hp',public.fd21_hp(card),'hp',public.fd21_hp(card),'type',card->>'type','power',(card->>'power')::integer)||public.fd213_stats(card) from public.animals where id=member_id and user_id=uid);
        if a is null then raise exception 'Escolha somente animais da sua coleção.'; end if;
        roster:=roster||jsonb_build_array(a);
      end loop;
      if r.p1=uid then r.team1:=roster; else r.team2:=roster; end if;
      a:=(roster->0)||jsonb_build_object('image',(select image from public.animals where id=ids[1] and user_id=uid));
    else
      if p_action<>'select' then raise exception 'Esta sala é individual.'; end if;
      a:=(select jsonb_build_object('id',id,'name',coalesce(nullif(card->>'nickname',''),card->>'name'),'max_hp',public.fd21_hp(card),'type',card->>'type','power',(card->>'power')::integer,'image',image)||public.fd213_stats(card) from public.animals where id=p_animal and user_id=uid);
      if a is null then raise exception 'Escolha um animal da sua própria coleção.'; end if;
    end if;
    if r.p1=uid then r.animal1:=a; r.hp1:=public.fd21_hp(a); else r.animal2:=a; r.hp2:=public.fd21_hp(a); end if;
    if r.p2 is not null and r.animal1 ? 'id' and r.animal2 ? 'id' then
      r.status:='active';
      r.turn:=case when (public.fd213_stats(r.animal1)->>'speed')::integer>(public.fd213_stats(r.animal2)->>'speed')::integer then 1 when (public.fd213_stats(r.animal1)->>'speed')::integer<(public.fd213_stats(r.animal2)->>'speed')::integer then 2 else 1+floor(random()*2)::integer end;
      r.last_log:='Duelo iniciado. O animal mais veloz começa (empate por sorteio).';
    else r.last_log:='Animal confirmado. Aguardando o adversário.'; end if;
    update public.fd15_duels set team1=r.team1,team2=r.team2,animal1=r.animal1,animal2=r.animal2,hp1=r.hp1,hp2=r.hp2,status=r.status,turn=r.turn,last_log=r.last_log,revision=revision+1,updated_at=now() where id=r.id returning * into r;
  elsif p_action in ('read','attack','heal','item','cancel','surrender','switch') then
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
        if r.team_mode then
          own_team:=case when me=1 then r.team1 else r.team2 end;
          foe_team:=case when me=1 then r.team2 else r.team1 end;
          own_pos:=case when me=1 then r.team_pos1 else r.team_pos2 end;
          foe_pos:=case when me=1 then r.team_pos2 else r.team_pos1 end;
          own_budget:=case when me=1 then r.team_budget1 else r.team_budget2 end;
          foe_budget:=case when me=1 then r.team_budget2 else r.team_budget1 end;
        end if;
        if p_action='surrender' then
          victory:=case when me=1 then r.p2 else r.p1 end; finished:=true; message:='Um jogador desistiu do duelo.';
        elsif p_action='switch' then
          if not r.team_mode then raise exception 'Troca disponível apenas em equipes.'; end if;
          if p_code is null or p_code !~ '^[012]$' then raise exception 'Escolha um animal da equipe.'; end if;
          next_pos:=p_code::integer;
          if next_pos=own_pos or coalesce((own_team->next_pos->>'hp')::integer,0)<=0 then raise exception 'Animal indisponível.'; end if;
          if coalesce((own_budget->>'switch')::integer,0)<=0 then raise exception 'Limite de trocas voluntárias atingido.'; end if;
          own_budget:=jsonb_set(own_budget,'{switch}',to_jsonb((own_budget->>'switch')::integer-1));
          own_team:=jsonb_set(own_team,array[own_pos::text,'hp'],to_jsonb(myhp));
          own_pos:=next_pos;own_animal:=(own_team->own_pos)||jsonb_build_object('image',(select image from public.animals where id=(own_team->own_pos->>'id')::uuid and user_id=uid));myhp:=(own_animal->>'hp')::integer;
          boosted:=false;guarded:=false;message:='TROCA: '||(own_animal->>'name')||' entrou na arena.';
        elsif p_action in ('heal','item') then
          special:=case when p_action='heal' then 'heal' else p_code end;
          if special is null or special not in ('heal','boost','skip') then raise exception 'Item inválido.'; end if;
          if special='heal' and myhp>=own_max then raise exception 'A vida já está completa.'; end if;
          if special='boost' and boosted then raise exception 'Impulso já ativo.'; end if;
          if special='skip' and guarded then raise exception 'Defesa já ativa.'; end if;
          if r.team_mode then
            if coalesce((own_budget->>special)::integer,0)<=0 then raise exception 'Limite de itens desta equipe atingido.'; end if;
            own_budget:=jsonb_set(own_budget,array[special],to_jsonb((own_budget->>special)::integer-1));
          end if;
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
            if r.team_mode then dmg:=least(theirhp,greatest(8,round((own_animal->>'power')::numeric*mult*1.35)::integer)); end if;
            theirhp:=theirhp-dmg;
            message:=(own_animal->>'name')||' · '||move_name||' ('||strength||'): '||dmg||' de dano.';
            if move_id='defensive' then guarded:=true;message:=message||' Defesa ativada.';end if;
          end if;
          if theirhp=0 then
            if r.team_mode then
              foe_team:=jsonb_set(foe_team,array[foe_pos::text,'hp'],'0'::jsonb);
              next_pos:=(select min(i) from generate_series(0,2) i where (foe_team->i->>'hp')::integer>0);
              if next_pos is not null then
                foe_pos:=next_pos;foe_animal:=(foe_team->foe_pos)||jsonb_build_object('image',(select image from public.animals where id=(foe_team->foe_pos->>'id')::uuid and user_id=case when me=1 then r.p2 else r.p1 end));theirhp:=(foe_animal->>'hp')::integer;
                enemy_guard:=false;if me=1 then r.boost2:=false;else r.boost1:=false;end if;
                message:=message||' · Próximo animal: '||(foe_animal->>'name')||'.';
              else finished:=true;victory:=uid;end if;
            else finished:=true;victory:=uid;end if;
          end if;
        end if;
        if r.team_mode then
          own_team:=jsonb_set(own_team,array[own_pos::text,'hp'],to_jsonb(myhp));
          foe_team:=jsonb_set(foe_team,array[foe_pos::text,'hp'],to_jsonb(theirhp));
          if me=1 then r.team1:=own_team;r.team2:=foe_team;r.team_pos1:=own_pos;r.team_pos2:=foe_pos;r.team_budget1:=own_budget;r.team_budget2:=foe_budget;r.animal1:=own_animal;r.animal2:=foe_animal;
          else r.team2:=own_team;r.team1:=foe_team;r.team_pos2:=own_pos;r.team_pos1:=foe_pos;r.team_budget2:=own_budget;r.team_budget1:=foe_budget;r.animal2:=own_animal;r.animal1:=foe_animal;end if;
        end if;
        if me=1 then r.boost1:=boosted;r.guard1:=guarded;r.guard2:=enemy_guard;else r.boost2:=boosted;r.guard2:=guarded;r.guard1:=enemy_guard;end if;
        if me=1 then r.hp1:=myhp; r.hp2:=theirhp; r.heals1:=cures; r.used1:=used;
        else r.hp2:=myhp; r.hp1:=theirhp; r.heals2:=cures; r.used2:=used; end if;
        update public.fd15_duels set team1=r.team1,team2=r.team2,team_pos1=r.team_pos1,team_pos2=r.team_pos2,team_budget1=r.team_budget1,team_budget2=r.team_budget2,animal1=r.animal1,animal2=r.animal2,hp1=r.hp1,hp2=r.hp2,heals1=r.heals1,heals2=r.heals2,used1=r.used1,used2=r.used2,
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
    'player',case when me=1 then r.animal1 else r.animal2 end,'enemy',case when r.team_mode and r.status='waiting' then null when me=1 then r.animal2 else r.animal1 end,
    'hp',case when me=1 then r.hp1 else r.hp2 end,'enemy_hp',case when me=1 then r.hp2 else r.hp1 end,
    'heals',case when me=1 then r.heals1 else r.heals2 end,'item',case when me=1 then r.item1 else r.item2 end,
    'team_mode',r.team_mode,'team',public.fd214_team_summary(case when me=1 then r.team1 else r.team2 end),'enemy_team',case when r.team_mode and r.status='waiting' then '[]'::jsonb else public.fd214_team_summary(case when me=1 then r.team2 else r.team1 end) end,'team_pos',case when me=1 then r.team_pos1 else r.team_pos2 end,'enemy_pos',case when me=1 then r.team_pos2 else r.team_pos1 end,'switches',case when me=1 then (r.team_budget1->>'switch')::integer else (r.team_budget2->>'switch')::integer end,
    'inventory',(select case when r.team_mode then jsonb_build_object('heal',least(heal,((case when me=1 then r.team_budget1 else r.team_budget2 end)->>'heal')::integer),'boost',least(boost,((case when me=1 then r.team_budget1 else r.team_budget2 end)->>'boost')::integer),'skip',least(skip,((case when me=1 then r.team_budget1 else r.team_budget2 end)->>'skip')::integer)) else jsonb_build_object('heal',heal,'boost',boost,'skip',skip) end from public.fd19_items where user_id=uid),'boosted',case when me=1 then r.boost1 else r.boost2 end,'guarded',case when me=1 then r.guard1 else r.guard2 end,'item_used',case when me=1 then r.used1 else r.used2 end,'log',r.last_log,'won',r.winner=uid,'total_xp',xp);
end;
$arena21$;
revoke all on function public.faunadex_arena(text,uuid,text,uuid,integer) from public,anon,authenticated;
grant execute on function public.faunadex_arena(text,uuid,text,uuid,integer) to authenticated;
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
  if exists(select 1 from public.fd15_duels d where status in ('waiting','active') and ((p1=u and animal1->>'id' in (p_animal::text,p_other::text)) or (p2=u and animal2->>'id' in (p_animal::text,p_other::text)) or (d.team_mode and (d.p1=u or d.p2=u) and exists(select 1 from jsonb_array_elements(case when d.p1=u then d.team1 else d.team2 end) as m(c) where c->>'id' in (p_animal::text,p_other::text))))) then raise exception 'Encerre a batalha antes de evoluir.'; end if;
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

create or replace function public.fd18_privacy(p_action text) returns jsonb language plpgsql security definer set search_path='' as $privacy214$
declare u uuid:=auth.uid();
begin
 if u is null then raise exception 'Entre na conta.'; end if;
 if p_action='accept' then insert into public.fd18_acceptance(user_id,version) values(u,'1.0') on conflict(user_id) do update set version=excluded.version,accepted_at=now(); end if;
 if p_action in ('accept','status') then return jsonb_build_object('accepted',exists(select 1 from public.fd18_acceptance where user_id=u and version='1.0')); end if;
 if p_action='export' then return jsonb_build_object('profile',public.fd17_profile_data(u),'animals',coalesce((select jsonb_agg(to_jsonb(a)) from public.animals a where user_id=u),'[]'::jsonb),'friends',coalesce((select jsonb_agg(to_jsonb(f)) from public.fd17_friends f where sender=u or recipient=u),'[]'::jsonb),'duels',coalesce((select jsonb_agg(to_jsonb(d)-'animal1'-'animal2'-'team1'-'team2') from public.fd15_duels d where p1=u or p2=u),'[]'::jsonb),'inventory',(select to_jsonb(i) from public.fd19_items i where user_id=u),'acceptance',(select to_jsonb(a) from public.fd18_acceptance a where user_id=u)); end if;
 raise exception 'Ação inválida.';
end;$privacy214$;
revoke all on function public.fd18_privacy(text) from public,anon,authenticated;
grant execute on function public.fd18_privacy(text) to authenticated;
notify pgrst, 'reload schema';
rollback;
