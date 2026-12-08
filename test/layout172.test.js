import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const read=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('1.7.2: toast inside LCD, independent of scrolling view',()=>{
 const html=read('public/index.html');
 assert.match(html,/id="screen"[\s\S]*id="screenFooter"[^>]*>[^<]*<\/div><div id="achievementToast"[^>]*><\/div><\/div><div class="bezel-bottom"/);
 assert.equal(html.match(/id="achievementToast"/g).length,1);
 assert.match(read('public/style.css'),/\.achievement-toast\{position:absolute;/);
});
test('1.7.2: LCD-only scrolling and fresh shell',()=>{
 assert.match(read('public/app.js'),/function scrollInLCD/);
 assert.doesNotMatch(read('public/app.js'),/\.scrollIntoView\(/);
 assert.match(read('public/sw.js'),/cache:'reload'/);
 assert.match(read('public/pwa.js'),/updateViaCache:'none'/);
});
