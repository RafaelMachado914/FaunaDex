import test from 'node:test';import assert from 'node:assert/strict';import {multiplier,fight,TYPES,WINS} from '../public/rules.js';
test('todos os tipos têm vantagem e desvantagem',()=>{for(const a of TYPES){assert.equal(multiplier(a,WINS[a]),1.3);assert.equal(multiplier(WINS[a],a),0.8);assert.equal(multiplier(a,a),1);}});
test('vantagem decide confronto de poder igual',()=>{assert.equal(fight({type:'agua',power:25},{type:'terra',power:25},()=>.5).winner,'a');});
test('empate e limites',()=>{const a={type:'ar',power:70},b={type:'ar',power:50};assert.deepEqual(fight(a,b,()=>.5),{aScore:50,bScore:50,winner:'draw'});});

import {speciesKey,scanRejection,startBattle,battleTurn,damage,MAX_HP} from '../public/rules.js';
const player={id:'a',name:'Onça',type:'terra',power:35};
const enemy={id:'b',name:'Águia',type:'ar',power:35};
test('unicidade por espécie, não por tipo ou nome popular',()=>{
 assert.equal(speciesKey('  Panthera  ONCA '),'panthera onca');
 assert.equal(speciesKey('Panthera onca onca'),'panthera onca');
 assert.notEqual(speciesKey('Panthera leo'),speciesKey('Panthera onca'));
 assert.equal(speciesKey('Panthera sp.'),null);assert.equal(speciesKey(''),null);
});
test('scanner recusa reprodução, origem incerta e espécie incerta',()=>{
 const card={found:true,source:'real',scientific:'Panthera onca',confidence:'alta'};
 assert.equal(scanRejection(card),null);
 assert.match(scanRejection({...card,source:'reproduction'}),/Foto recusada/);
 assert.match(scanRejection({...card,source:'uncertain'}),/confirmar/);
 assert.match(scanRejection({...card,confidence:'baixa'}),/Espécie incerta/);
 assert.match(scanRejection({...card,scientific:''}),/Espécie incerta/);
 assert.match(scanRejection({...card,found:false}),/Nenhum animal/);
});
test('ataque por turnos aplica vantagem, resposta da CPU e não altera estado anterior',()=>{
 const state=startBattle(player,enemy);const next=battleTurn(state,'attack',()=>.5);
 assert.equal(state.hp,100);assert.equal(state.enemyHp,100);
 assert.equal(next.enemyHp,100-damage(player,enemy,()=>.5));
 assert.equal(next.hp,100-damage(enemy,player,()=>.5));
 assert.equal(next.turn,2);assert.ok(damage(player,enemy,()=>.5)>damage(enemy,player,()=>.5));
});
test('cura limitada, não excede vida máxima, consome turno e recebe contra-ataque',()=>{
 const s=startBattle(player,enemy);assert.equal(battleTurn(s,'heal'),s);
 const low={...s,hp:90};const healed=battleTurn(low,'heal',()=>.5);
 assert.equal(healed.hp,MAX_HP-damage(enemy,player,()=>.5));assert.equal(healed.heals,1);
 const twice=battleTurn(healed,'heal',()=>.5);assert.equal(twice.heals,0);
 assert.equal(battleTurn(twice,'heal'),twice);
});
test('fuga encerra duelo sem dano; vitória e derrota encerram combate',()=>{
 const s=startBattle(player,enemy);const fled=battleTurn(s,'flee');assert.equal(fled.status,'fled');assert.equal(fled.hp,100);assert.equal(battleTurn(fled,'attack'),fled);
 const won=battleTurn({...s,enemyHp:1},'attack',()=>.5);assert.equal(won.status,'won');assert.equal(won.hp,100);assert.equal(won.enemyHp,0);
 const lost=battleTurn({...s,hp:1},'attack',()=>.5);assert.equal(lost.status,'lost');assert.equal(lost.hp,0);
});
