import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const read=p=>readFileSync(new URL(p.endsWith('.sql')&&!p.startsWith('BIOTRIX-2.1.3')?'./fixtures/'+p:'../'+p,import.meta.url),'utf8');
test('1.5: scanner usa câmera ao vivo e não oferece seleção de arquivos',()=>{
 const html=read('public/index.html'),js=read('public/app.js');
 assert.doesNotMatch(html,/type=["']file["']/i);
 assert.doesNotMatch(js,/fileInput|captureInput|GALERIA|readPhoto/);
 assert.match(js,/getUserMedia/);
});
test('1.5: progresso discreto, RPC da arena e versão PWA atual',()=>{
 assert.match(read('public/index.html'),/id="playerProgress"/);
 assert.match(read('public/app.js'),/client\.rpc\('faunadex_arena'/);
 assert.match(read('public/sw.js'),/v2\.1\.5/);
});
