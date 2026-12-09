export const TYPES = ['agua','ar','terra','hibrido'];
export const LABEL = {agua:'Água',ar:'Ar',terra:'Terra',hibrido:'Híbrido'};
export const WINS = {agua:'terra',terra:'ar',ar:'hibrido',hibrido:'agua'};
export function multiplier(a,b){return WINS[a]===b?1.3:WINS[b]===a?0.8:1;}
export function fight(a,b,rng=Math.random){
  const score=c=>Math.max(1,Math.min(50,Number(c.power)||1));
  const aScore=score(a)*multiplier(a.type,b.type)*(0.9+rng()*0.2);
  const bScore=score(b)*multiplier(b.type,a.type)*(0.9+rng()*0.2);
  return {aScore:Math.round(aScore*10)/10,bScore:Math.round(bScore*10)/10,winner:Math.abs(aScore-bScore)<0.05?'draw':aScore>bScore?'a':'b'};
}

// A chave usa os dois primeiros termos do nome científico, ignorando subespécies.
export function speciesKey(value){
  const match=String(value??'').trim().toLowerCase().match(/^([a-z]+)\s+([a-z]+)(?:\s|$)/);
  if(!match||['sp','spp','cf','aff','indet','species'].includes(match[2]))return null;
  return `${match[1]} ${match[2]}`;
}
export function scanRejection(card){
  if(card?.source==='reproduction')return 'Foto recusada: foi identificada uma tela, revista, livro, ilustração ou outra reprodução. Fotografe um animal real.';
  if(!card?.found)return 'Nenhum animal claramente identificado. Tente outra foto.';
  if(card.source!=='real')return 'Não foi possível confirmar que a foto mostra um animal real diretamente. Tente outra foto com o ambiente visível.';
  if(card.confidence==='baixa'||!speciesKey(card.scientific))return 'Espécie incerta. Tire outra foto para confirmar a identificação.';
  return null;
}
export const MAX_HP=100;
export const MAX_HEALS=2;
export const HEAL_HP=25;
const power=c=>Math.max(1,Math.min(50,Number(c.power)||1));
export function damage(attacker,defender,rng=Math.random){
  return Math.max(1,Math.round((8+power(attacker)*.44)*multiplier(attacker.type,defender.type)*(.9+rng()*.2)));
}
export function startBattle(player,enemy){
  if(!player||!enemy||player.id===enemy.id)throw Error('Selecione dois animais diferentes.');
  return {player,enemy,hp:MAX_HP,enemyHp:MAX_HP,heals:MAX_HEALS,turn:1,status:'active',log:['Duelo iniciado. Escolha uma ação.']};
}
export function battleTurn(state,action,rng=Math.random){
  if(!state||state.status!=='active'||!['attack','heal','flee'].includes(action))return state;
  if(action==='heal'&&(state.heals<=0||state.hp===MAX_HP))return state;
  const next={...state,log:[]};
  if(action==='flee'){next.status='fled';next.log.push('Você fugiu. Duelo encerrado.');return next;}
  if(action==='attack'){
    const hit=Math.min(next.enemyHp,damage(next.player,next.enemy,rng));
    next.enemyHp-=hit;next.log.push(`${next.player.name} atacou: ${hit} de dano.`);
    if(!next.enemyHp){next.status='won';next.log.push('Você venceu!');return next;}
  }else{
    const heal=Math.min(HEAL_HP,MAX_HP-next.hp);next.hp+=heal;next.heals--;next.log.push(`Você recuperou ${heal} PV.`);
  }
  const hit=Math.min(next.hp,damage(next.enemy,next.player,rng));next.hp-=hit;next.log.push(`${next.enemy.name} atacou: ${hit} de dano.`);
  if(!next.hp){next.status='lost';next.log.push('Você perdeu o duelo.');}else next.turn++;
  return next;
}

export function petKey(c){const k=speciesKey(c?.scientific);const n=String(c?.name||'').toLowerCase();if(k==='canis familiaris'||k==='canis lupus'){if(k==='canis lupus'&&!/cachorro|cão|cao|pug|dog|pastor|labrador|bulldog|poodle|chihuahua|pinscher|rottweiler|beagle|shih|husky|golden|dachshund|vira.lata/.test(n)&&c?.domestic!==true)return null;return /chihuahua/.test(n)?'dog:chihuahua':/dachshund|salsicha/.test(n)?'dog:dachshund':/pug/.test(n)?'dog:pug':/bulldog/.test(n)?'dog:bulldog':'dog';}if(k==='felis catus'||k==='felis domesticus')return /sphynx|esfinge|sem pelo|sem pêlo/.test(n)?'cat:sphynx':'cat';return null;}
