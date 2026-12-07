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
