-- TESTE TRANSACIONAL: não grava as mudanças.
-- BIOTRIX 2.0 — base 1.9.4, com SQL 1.9 já instalado.
-- Atualiza apenas a RPC de arena e permite registros de mesma espécie.
-- Não recria tabelas, não transfere o banco, não altera contas ou registros existentes.
begin;
drop trigger if exists fd19_pet_guard on public.animals;
drop index if exists public.animals_owner_species_unique;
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
      -- Códigos numéricos gerados pelo banco. Ignora p_code ao criar.
      for attempt in 1..40 loop
        generated_code:=lpad(floor(random()*1000000)::integer::text,6,'0');
        insert into public.fd15_duels(p1,animal1,item1,code)
          values(uid,a,special,generated_code) on conflict (code) do nothing returning * into r;
        exit when found;
      end loop;
      if r.id is null then raise exception 'Não foi possível gerar um código. Tente novamente.'; end if;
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
          if move_id='powerful' and roll<0.25 then
            message:=(own_animal->>'name')||' · '||move_name||' ('||strength||'): ERROU!';
          else
            if enemy_guard then mult:=mult*0.5;enemy_guard:=false;end if;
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
  return jsonb_build_object('id',r.id,'code',r.code,'status',r.status,'revision',r.revision,'my_turn',r.turn=me,
    'player',case when me=1 then r.animal1 else r.animal2 end,'enemy',case when me=1 then r.animal2 else r.animal1 end,
    'hp',case when me=1 then r.hp1 else r.hp2 end,'enemy_hp',case when me=1 then r.hp2 else r.hp1 end,
    'heals',case when me=1 then r.heals1 else r.heals2 end,'item',case when me=1 then r.item1 else r.item2 end,
    'inventory',(select jsonb_build_object('heal',heal,'boost',boost,'skip',skip) from public.fd19_items where user_id=uid),'boosted',case when me=1 then r.boost1 else r.boost2 end,'guarded',case when me=1 then r.guard1 else r.guard2 end,'item_used',case when me=1 then r.used1 else r.used2 end,'log',r.last_log,'won',r.winner=uid,'total_xp',xp);
end;
$$;
revoke all on function public.faunadex_arena(text,uuid,text,uuid,integer) from public,anon,authenticated;
grant execute on function public.faunadex_arena(text,uuid,text,uuid,integer) to authenticated;

rollback;
