import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import {spawn} from 'node:child_process';
import {once} from 'node:events';
import {setTimeout as delay} from 'node:timers/promises';

async function listen(server){server.listen(0,'127.0.0.1');await once(server,'listening');return server.address().port;}
test('HTTP: saúde, configuração pública, autenticação e autorização do scanner',async t=>{
 const auth=http.createServer((req,res)=>{
   if(req.url==='/rest/v1/rpc/fd21_charges'&&req.headers.authorization==='Bearer service-test-key'){res.setHeader('Content-Type','application/json');return res.end(JSON.stringify({limit:10,remaining:7,global_remaining:83}));}
   if(req.url!=='/auth/v1/user'||req.headers.apikey!=='public-test-key'||!['Bearer allowed','Bearer denied'].includes(req.headers.authorization)){res.writeHead(401);return res.end('{}');}
   res.setHeader('Content-Type','application/json');res.end(JSON.stringify({id:'test-id',email:req.headers.authorization==='Bearer allowed'?'owner@example.com':'other@example.com',email_confirmed_at:'2026-01-01'}));
 });
 const authPort=await listen(auth);t.after(()=>auth.close());
 const probe=http.createServer();const port=await listen(probe);await new Promise(r=>probe.close(r));
 const child=spawn(process.execPath,['server.js'],{cwd:new URL('../',import.meta.url),env:{...process.env,PORT:String(port),HOST:'127.0.0.1',SUPABASE_URL:`http://127.0.0.1:${authPort}`,SUPABASE_PUBLISHABLE_KEY:'public-test-key',OPENAI_API_KEY:'private-test-key',SUPABASE_SERVICE_ROLE_KEY:'service-test-key',SCANS_PER_USER_PER_DAY:'10',SCANS_TOTAL_PER_DAY:'100',ALLOWED_EMAILS:'owner@example.com'},stdio:'ignore'});t.after(()=>child.kill());
 const url=`http://127.0.0.1:${port}`;
 let ready=false;for(let i=0;i<80;i++){try{ready=(await fetch(url+'/health')).ok;if(ready)break;}catch{}await delay(50);}assert.ok(ready);
 const config=await (await fetch(url+'/api/config')).json();assert.equal(config.supabaseKey,'public-test-key');assert.ok(!JSON.stringify(config).includes('private-test-key'));
 assert.equal((await fetch(url+'/config.js')).status,404);
 assert.equal((await fetch(url+'/api/charges')).status,401);
 assert.deepEqual(await (await fetch(url+'/api/charges',{headers:{Authorization:'Bearer allowed'}})).json(),{limit:10,remaining:7,global_remaining:83});
 assert.ok(!JSON.stringify(config).includes('service-test-key'));
 assert.equal((await fetch(url+'/')).status,200);
 const manifestResponse=await fetch(url+'/manifest.webmanifest');assert.equal(manifestResponse.status,200);assert.match(manifestResponse.headers.get('content-type'),/application\/manifest\+json/);const manifest=await manifestResponse.json();assert.equal(manifest.display,'fullscreen');for(const icon of manifest.icons){const response=await fetch(url+icon.src);assert.equal(response.status,200);assert.equal(response.headers.get('content-type'),'image/png');}
 for(const name of ['/sw.js','/pwa.js','/social-ui.js','/social-rules.js']){const response=await fetch(url+name);assert.equal(response.status,200);assert.match(response.headers.get('content-type'),/javascript/);}
 // Test the actual PWA shell over HTTP, including the user-provided JPEG.
 const sw=await (await fetch(url+'/sw.js')).text();
 assert.match(sw,/biotrix-shell-v2\.1\.5-fix1/);
 const shell=sw.match(/const SHELL = (\[[^\n]+\]);/)[1].replaceAll("'",'"');
 for(const asset of JSON.parse(shell)){const response=await fetch(url+asset);assert.equal(response.status,200,asset);await response.arrayBuffer();}
 const vulture=await fetch(url+'/training-vulture.jpg');assert.equal(vulture.status,200);assert.equal(vulture.headers.get('content-type'),'image/jpeg');
 const jpeg=Buffer.from(await vulture.arrayBuffer());assert.equal(jpeg.readUInt16BE(0),0xffd8);assert.equal(jpeg.readUInt16BE(jpeg.length-2),0xffd9);
 assert.match(sw,/const OPTIONAL_ASSETS = \['\/training-vulture.jpg'\]/);
 assert.match(await (await fetch(url+'/')).text(),/V\.2\.1\.5 FIX1/);
 assert.match(await (await fetch(url+'/social-ui.js')).text(),/friends-summary/);
 const scan=(token,image='data:image/jpeg;base64,YQ==')=>fetch(url+'/api/identify',{method:'POST',headers:{'Content-Type':'application/json',...(token?{Authorization:`Bearer ${token}`}:{})},body:JSON.stringify({image})});
 assert.equal((await scan()).status,401);assert.equal((await scan('bad')).status,401);assert.equal((await scan('denied')).status,403);assert.equal((await scan('allowed','invalid')).status,400);
});
