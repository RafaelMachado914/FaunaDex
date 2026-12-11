import {movesFor,maxHP} from './battle20.js';
import {multiplier,TYPES} from './rules.js';
const base={terra:[32,14,24],agua:[25,24,28],ar:[15,36,30],hibrido:[22,27,35]};
export function attributes(c){const p=Math.max(1,Math.min(50,Math.round(Number(c?.power)||1)));const b=base[c?.type]||base.hibrido;const add=Math.floor(p/5);return {defense:Math.min(50,b[0]+add),speed:Math.min(50,b[1]+add),accuracy:Math.min(50,b[2]+add)};}
export function accuracyChance(c){return 60+Math.floor(attributes(c).accuracy/2);}
export function firstTurn(a,b,rng=Math.random){const x=attributes(a).speed,y=attributes(b).speed;return x===y?(rng()<.5?1:2):x>y?1:2;}
export function resolveHit(a,b,move,boost=false,guard=false,rng=Math.random,team=false){if(!['defensive','balanced','powerful'].includes(move))throw Error('Golpe inválido');const roll=rng();const miss=move==='powerful'&&roll>=accuracyChance(a)/100;const mult=move==='defensive'?.65:move==='balanced'?.9+.2*roll:1.5;const power=Math.max(1,Math.min(50,Number(a.power)||1));return {miss,damage:miss?0:Math.max(team?8:1,Math.round(power*mult*multiplier(a.type,b.type)*(boost?1.5:1)*(guard?.5:1)*(1-attributes(b).defense/100*.5)*(team?1.35:1))),guard:move==='defensive'&&!miss};}
const TRAINING_FOE='Urubu de treino';
export function soloStart(c,difficulty='normal',rng=Math.random){if(!['easy','normal','hard'].includes(difficulty))throw Error('Dificuldade inválida');const type=TYPES[Math.min(3,Math.floor(rng()*4))],power=Math.max(1,Math.min(50,Math.round(Number(c.power)+(difficulty==='easy'?-12:difficulty==='hard'?7:0))));const enemy={name:TRAINING_FOE,type,power,max_hp:Math.max(50,Math.min(100,maxHP(c)+(difficulty==='easy'?-18:difficulty==='hard'?10:0))),cpu:true,image:'/training-vulture.jpg'};const player={...c,name:c.nickname?.trim()||c.name};const easyStart=difficulty==='easy'?true:firstTurn(player,enemy,rng)===1;return {id:'solo-'+Date.now(),cpu:true,difficulty,player,enemy,hp:maxHP(player),enemy_hp:maxHP(enemy),status:'active',my_turn:easyStart,revision:0,inventory:{heal:difficulty==='easy'?3:2,boost:1,skip:1},cpu_inventory:{heal:difficulty==='easy'?0:1,boost:difficulty==='hard'?1:0,skip:difficulty==='hard'?1:0},boosted:false,guarded:false,enemy_boost:false,enemy_guard:false,log:difficulty==='easy'?'Treino fácil iniciado. Você começa a partida.':'Treino iniciado. O mais veloz começa.'};}
export function soloStep(state,action,id,rng=Math.random){if(!state?.cpu||state.status!=='active')return state;const r={...state,inventory:{...state.inventory},cpu_inventory:{...state.cpu_inventory}};const own=r.my_turn,a=own?r.player:r.enemy,b=own?r.enemy:r.player,h=own?'hp':'enemy_hp',other=own?'enemy_hp':'hp',boost=own?'boosted':'enemy_boost',guard=own?'guarded':'enemy_guard',targetGuard=own?'enemy_guard':'guarded',inv=own?r.inventory:r.cpu_inventory;if(action==='surrender'){r.status='finished';r.won=false;r.log='Você encerrou o treino.';}else if(action==='item'){if(!['heal','boost','skip'].includes(id)||!inv[id]||(id==='heal'&&r[h]>=maxHP(a))||(id==='boost'&&r[boost])||(id==='skip'&&r[guard]))return state;inv[id]--;if(id==='heal'){const n=Math.min(25,maxHP(a)-r[h]);r[h]+=n;r.log=`${a.name} recuperou ${n} PV.`;}else{r[id==='boost'?boost:guard]=true;r.log=`${a.name}: ${id==='boost'?'Impulso':'Defesa'} preparado.`;}}else if(action==='attack'){const hit=resolveHit(a,b,id,r[boost],r[targetGuard],rng,!!r.team_mode);r[boost]=false;const label={defensive:'DEFENSIVO',balanced:'EQUILIBRADO',powerful:'POTENTE'}[id];r.log=`${a.name} · ${movesFor(a).find(x=>x.id===id).name} (${label}): `;if(hit.miss)r.log+='ERROU!';else{const damage=Math.min(r[other],hit.damage);r[other]-=damage;r[targetGuard]=false;if(hit.guard)r[guard]=true;r.log+=`${damage} de dano.`;if(!r[other]){r.status='finished';r.won=own;}}}else return state;r.revision++;r.my_turn=!own;return r;}
export function cpuChoice(r,rng=Math.random){const d=r.difficulty,inv=r.cpu_inventory;if(d!=='easy'&&inv.heal&&r.enemy_hp<=maxHP(r.enemy)*.35)return ['item','heal'];if(d==='hard'&&inv.boost&&!r.enemy_boost&&r.hp>r.enemy.power*1.3&&rng()<.3)return ['item','boost'];if(d==='hard'&&inv.skip&&!r.enemy_guard&&r.enemy_hp<maxHP(r.enemy)*.6&&rng()<.3)return ['item','skip'];if(d==='easy')return ['attack',rng()<.72?'defensive':'balanced'];if(d==='hard'&&r.hp<=resolveHit(r.enemy,r.player,'balanced',r.enemy_boost,r.guarded,()=>.5,!!r.team_mode).damage)return ['attack','balanced'];const n=rng();return ['attack',n<.25?'defensive':n<.65?'balanced':'powerful'];}

// Equipes: três integrantes distintos, vida individual, itens compartilhados e troca em um turno.
export function teamSoloStart(cards,difficulty='normal',rng=Math.random){
 if(cards.length!==3||new Set(cards.map(c=>c.id)).size!==3)throw Error('Escolha três animais diferentes.');
 const players=cards.map(c=>({...c,name:c.nickname?.trim()||c.name,hp:maxHP(c)}));
 const base=soloStart(cards[0],difficulty,rng);
 const enemies=cards.map((c,i)=>{const foe=soloStart(c,difficulty,rng).enemy;return {...foe,id:'cpu-'+i,hp:maxHP(foe)};});
 return {...base,team_mode:true,team:players,enemy_team:enemies,team_pos:0,enemy_pos:0,switches:2,player:players[0],enemy:enemies[0],hp:players[0].hp,enemy_hp:enemies[0].hp,my_turn:firstTurn(players[0],enemies[0],rng)===1,log:'Treino 3×3 iniciado. O mais veloz começa.'};
}
export function teamSoloStep(state,action,id,rng=Math.random){
 if(!state?.team_mode)return soloStep(state,action,id,rng);
 if(!state.cpu||state.status!=='active')return state;
 if(action==='switch'){
  const pos=Number(id);if(!state.my_turn||!Number.isInteger(pos)||pos<0||pos>2||pos===state.team_pos||!state.team[pos]?.hp||state.switches<=0)return state;
  const player=state.team[pos];return {...state,player,hp:player.hp,team_pos:pos,switches:state.switches-1,boosted:false,guarded:false,my_turn:false,revision:state.revision+1,log:'TROCA: '+player.name+' entrou na arena.'};
 }
 const next=soloStep(state,action,id,rng);if(next===state)return state;
 next.team=state.team.map((c,i)=>i===state.team_pos?{...c,hp:next.hp}:c);
 next.enemy_team=state.enemy_team.map((c,i)=>i===state.enemy_pos?{...c,hp:next.enemy_hp}:c);
 if(action==='attack'&&next.status==='finished'){
  const side=state.my_turn?'enemy_team':'team',pos=next[side].findIndex(c=>c.hp>0);
  if(pos>=0){const c=next[side][pos];next.status='active';delete next.won;next.log+=' · Próximo animal: '+c.name+'.';if(state.my_turn){next.enemy=c;next.enemy_pos=pos;next.enemy_hp=c.hp;next.enemy_boost=false;next.enemy_guard=false;}else{next.player=c;next.team_pos=pos;next.hp=c.hp;next.boosted=false;next.guarded=false;}}
 }
 return next;
}
export function battleDelta(old,next){
 const own=old.my_turn,other=own?'enemy':'own';
 const beforeOwn=old.hp,beforeEnemy=old.enemy_hp;
 const afterOwn=next.team_mode?(next.team?.[old.team_pos]?.hp??next.hp):next.hp;
 const afterEnemy=next.team_mode?(next.enemy_team?.[old.enemy_pos]?.hp??next.enemy_hp):next.enemy_hp;
 const log=String(next.log||'');const switched=log.startsWith('TROCA:');
 return {own,other,switched,damage:switched?0:Math.max(0,beforeOwn-afterOwn,beforeEnemy-afterEnemy),heal:switched?0:Math.max(0,afterOwn-beforeOwn,afterEnemy-beforeEnemy),miss:log.includes('ERROU'),buff:/preparad[oa]/i.test(log),defense:/Defesa preparad[oa]/i.test(log)};
}
