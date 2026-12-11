// Biotrix: regras de apresentação e trilha original de batalha.
export const MOVES = {
  terra: ['Investida baixa','Impacto terrestre','Abalo sísmico'],
  agua: ['Onda defensiva','Jato aquático','Turbilhão'],
  ar: ['Voo rasante','Rajada de vento','Vendaval'],
  hibrido: ['Esquiva ativa','Ataque adaptativo','Força híbrida']
};
export const MOVE_IDS=['defensive','balanced','powerful'];
export const MOVE_HINTS=['65% · defesa 50%','90–110% de dano','150% · 75% acerto'];
export function movesFor(animal){return (MOVES[animal?.type]||MOVES.hibrido).map((name,i)=>({id:MOVE_IDS[i],name,hint:MOVE_HINTS[i]}));}
export function hpState(hp){const n=Math.min(100,Math.max(0,Number(hp)||0));return {value:n,level:n>50?'green':n>25?'yellow':'red'};}
export function rollPower(value,rng=Math.random){const base=Math.max(1,Math.min(50,Math.round(Number(value)||1)));const low=Math.max(1,base-8),high=Math.min(50,base+8);return low+Math.min(high-low,Math.max(0,Math.floor(rng()*(high-low+1))));}
// Original 16-step chiptune motif; no external assets or licensed samples.
const lead=[76,0,79,81,79,76,74,0,72,74,76,0,79,77,74,0,76,0,79,83,81,79,76,0,74,76,77,0,79,76,74,0];
const bass=[48,48,55,48,50,50,57,50,53,53,60,53,55,55,62,55];
export function createBattleMusic(prefs){
 let ctx=null, master=null, timer=null, step=0, desired=false, next=0, duckUntil=0, voices=new Set();
 const hz=n=>440*Math.pow(2,(n-69)/12);
 function note(n,t,d,v,wave){if(!n)return;const o=ctx.createOscillator(),g=ctx.createGain();o.type=wave;o.frequency.value=hz(n);g.gain.setValueAtTime(.0001,t);g.gain.linearRampToValueAtTime(v,t+.012);g.gain.exponentialRampToValueAtTime(.0001,t+d);o.connect(g).connect(master);voices.add(o);o.onended=()=>{voices.delete(o);o.disconnect();g.disconnect();};o.start(t);o.stop(t+d+.005);}
 function schedule(){if(!desired||!ctx||ctx.state!=='running')return;const now=ctx.currentTime;if(next<now)next=now+.025;while(next<now+.15){const i=step++%lead.length;note(lead[i],next,.13,.11,'square');if(i%2===0)note(bass[(i/2)%bass.length],next,.24,.16,'triangle');if(i%4===2)note(36,next,.06,.08,'triangle');next+=.15;}}
 function stop(){if(timer!==null){clearInterval(timer);timer=null;}for(const o of voices)try{o.stop();}catch{}voices.clear();if(master&&ctx){master.gain.cancelScheduledValues(ctx.currentTime);master.gain.setValueAtTime(0,ctx.currentTime);duckUntil=0;}step=0;}
 function start(){if(!desired||!ctx||ctx.state!=='running')return;master.gain.setTargetAtTime(.24*prefs.volume/100*(ctx.currentTime<duckUntil?.28:1),ctx.currentTime,.02);if(timer===null){next=ctx.currentTime+.035;timer=setInterval(schedule,60);schedule();}}
 function sync(active){desired=Boolean(active&&prefs.sound&&prefs.volume>0&&!document.hidden);if(desired)start();else stop();}
 function unlock(){try{if(!prefs.sound)return;const Audio=window.AudioContext||window.webkitAudioContext;if(!Audio)return;if(!ctx){ctx=new Audio();master=ctx.createGain();master.gain.value=0;master.connect(ctx.destination);}if(ctx.state==='suspended')ctx.resume().then(start).catch(()=>{});else start();}catch{}}
 function duck(ms=1200){if(!ctx||!master)return;duckUntil=ctx.currentTime+ms/1000;master.gain.cancelScheduledValues(ctx.currentTime);master.gain.setTargetAtTime(.067*prefs.volume/100,ctx.currentTime,.02);master.gain.setTargetAtTime(desired?.24*prefs.volume/100:0,duckUntil,.08);}
 return {sync,unlock,stop,duck};
}

// Regras de apresentação do catálogo 2.1. O banco valida novamente toda evolução.
export function maxHP(card){return Math.round(Math.max(50,Math.min(100,Number(card?.max_hp)||100)));}
export function hpRatioState(current,card){const max=maxHP(card),value=Math.min(max,Math.max(0,Number(current)||0));return {...hpState(value/max*100),current:value,max};}
export function rollHP(rng=Math.random){return 50+Math.max(0,Math.min(35,Math.floor(rng()*36)));}
export function evolutionStats(card){return {power:Math.min(50,Math.max(1,Number(card?.power)||1)+3),max_hp:Math.min(100,maxHP(card)+5)};}
export function availableCharges(data){return data&&Number.isFinite(data.remaining)&&Number.isFinite(data.global_remaining)?Math.max(0,Math.min(data.remaining,data.global_remaining)):null;}
