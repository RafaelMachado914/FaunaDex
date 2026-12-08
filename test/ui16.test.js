import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const read=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('1.6: criação de sala com teclado numérico e foco no clique',()=>{
 const js=read('public/app.js'),sql=read('ATUALIZACAO-1.6.sql');
 assert.match(js,/id="createCode" type="text" inputmode="numeric"/);
 assert.match(js,/case 'arena-create':[^\n]+render\(\);focusArenaInput\('createCode'\)/);
 assert.match(js,/p_code:createDraft/);
 assert.match(sql,/p_code !~ '\^\[0-9\]\{6\}\$'/);
 assert.match(sql,/values\(uid,a,special,p_code\)/);
 assert.match(sql,/unique_violation/);
});
test('1.6: catálogo em duas colunas, direcionais e legenda de voltar',()=>{
 const html=read('public/index.html'),css=read('public/style.css'),js=read('public/app.js');
 assert.match(html,/id="selectBtn" aria-label="Voltar"><\/button><small>VOLTAR<\/small>/);
 assert.match(css,/\.animal-list\{display:grid;grid-template-columns:repeat\(2,minmax\(0,1fr\)\)/);
 assert.match(css,/\.dpad button,\.dpad \.center\{background:#30333a;box-shadow:none/);
 assert.match(js,/index\+cols<cards.length/);
});
