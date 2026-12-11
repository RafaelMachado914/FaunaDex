import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const read=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('2.0: criação de sala automática e entrada numérica',()=>{
 const js=read('public/app.js'),sql=read('BIOTRIX-2.0.sql');
 assert.doesNotMatch(js,/id="createCode"/);
 assert.match(js,/case 'arena-create':return arenaAction\('create',\{p_animal:chosen\}\)/);
 assert.match(sql,/generated_code:=lpad/);
 assert.match(sql,/on conflict \(code\) do nothing/);
 assert.match(js,/id="arenaCode"/);
});
test('1.6: catálogo em duas colunas, direcionais e legenda de voltar',()=>{
 const html=read('public/index.html'),css=read('public/style.css'),js=read('public/app.js');
 assert.match(html,/id="selectBtn" aria-label="Voltar"><\/button><small>VOLTAR<\/small>/);
 assert.match(css,/\.animal-list\{display:grid;grid-template-columns:repeat\(2,minmax\(0,1fr\)\)/);
 assert.match(css,/\.dpad button,\.dpad \.center\{background:#30333a;box-shadow:none/);
 assert.match(js,/index\+cols<cards.length/);
});
