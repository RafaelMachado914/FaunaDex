import test from 'node:test';import assert from 'node:assert/strict';import {multiplier,fight,TYPES,WINS} from '../public/rules.js';
test('todos os tipos têm vantagem e desvantagem',()=>{for(const a of TYPES){assert.equal(multiplier(a,WINS[a]),1.3);assert.equal(multiplier(WINS[a],a),0.8);assert.equal(multiplier(a,a),1);}});
test('vantagem decide confronto de poder igual',()=>{assert.equal(fight({type:'agua',power:25},{type:'terra',power:25},()=>.5).winner,'a');});
test('empate e limites',()=>{const a={type:'ar',power:70},b={type:'ar',power:50};assert.deepEqual(fight(a,b,()=>.5),{aScore:50,bScore:50,winner:'draw'});});
