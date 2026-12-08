import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {ACHIEVEMENTS,rarity} from '../public/social-rules.js';
const read=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('1.7: exactly 30 distinct achievements with criteria mirrored in SQL',()=>{
 assert.equal(ACHIEVEMENTS.length,30);assert.equal(new Set(ACHIEVEMENTS.map(a=>a.id)).size,30);
 const sql=read('ATUALIZACAO-1.7.sql');
 for(const a of ACHIEVEMENTS)assert.ok(sql.includes(`('${a.id}','${a.metric}',${a.goal})`),a.id);
 assert.equal([...sql.matchAll(/\('[a-z0-9_]+','[a-z0-9_]+',\d+\)/g)].length,30);
});
test('1.7: rarity boundaries',()=>{
 for(const [p,r] of [[0,'indefinida'],[1,'comum'],[15,'comum'],[16,'incomum'],[25,'incomum'],[26,'raro'],[35,'raro'],[36,'epico'],[44,'epico'],[45,'lendario'],[50,'lendario'],[51,'indefinida']])assert.equal(rarity(p),r);
});
test('1.7: private tables, unique rewards and trigger declarations',()=>{
 const sql=read('ATUALIZACAO-1.7.sql');assert.match(sql,/primary key\(user_id,achievement\)/);assert.match(sql,/on conflict\(user_id,achievement\) do nothing/);assert.match(sql,/values\(uid,n\*2\)/);assert.match(sql,/fd17_friend_pair/);assert.match(sql,/f\.recipient<>uid/);assert.match(sql,/f\.status<>'accepted'/);assert.match(sql,/revoke all on public\.fd17_profiles/);for(const t of ['animal','friend','duel'])assert.match(sql,new RegExp('create trigger fd17_award_'+t));
});
test('1.7: PWA serves and caches social modules; profile, toast and friend UI wired',()=>{
 const app=read('public/app.js'),sw=read('public/sw.js'),server=read('server.js'),ui=read('public/social-ui.js');
 for(const file of ['social-ui.js','social-rules.js']){assert.ok(sw.includes('/'+file));assert.ok(server.includes('/'+file));}
 assert.match(app,/social\.sync\(\)/);assert.match(app,/social\.invitePanel\(\)/);assert.match(ui,/CONQUISTA DESBLOQUEADA/);assert.match(ui,/p_value:item.id/);assert.match(read('public/index.html'),/id="achievementToast"/);
});

test('1.7.3: rarity helper still classifies all bands correctly',()=>{
  assert.equal(rarity(15),'comum');
  assert.equal(rarity(16),'incomum');
  assert.equal(rarity(26),'raro');
  assert.equal(rarity(36),'epico');
  assert.equal(rarity(45),'lendario');
});
