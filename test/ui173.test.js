import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const read=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');

test('1.7.3: home menu uses symbols, no types option, achievements on home and start button labeled menu',()=>{
 const app=read('public/app.js');
 assert.match(app,/menu-symbol/);
 assert.match(app,/CONQUISTAS/);
 assert.doesNotMatch(app,/data-action=\"types\"/);
 assert.match(read('public/index.html'),/>MENU<\/small>/);
});

test('1.7.3: profile supports avatar selection and SQL upgrade persists avatar',()=>{
 const ui=read('public/social-ui.js'),sql=read('ATUALIZACAO-1.7.3.sql');
 assert.match(ui,/avatar-picker/);
 assert.match(ui,/social-avatar/);
 assert.match(sql,/add column if not exists avatar text/);
 assert.match(sql,/p_action='avatar'/);
});
