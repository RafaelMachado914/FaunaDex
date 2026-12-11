const CACHE = 'biotrix-shell-v2.1.5-fix1';
const SHELL = ['/index.html','/style.css','/app.js','/rules.js','/battle20.js','/arena213.js','/polish211.js','/extras.js','/social-ui.js','/social-rules.js','/pwa.js','/manifest.webmanifest','/icon-192.png','/icon-512.png','/icon-maskable.png'];
const OPTIONAL_ASSETS = ['/training-vulture.jpg'];
const SDK = 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2';
async function updateConfig(cache) {
  const response = await fetch('/api/config', {cache:'no-store', credentials:'omit'});
  if (!response.ok || !response.headers.get('content-type')?.includes('application/json')) throw Error('Configuração indisponível');
  const {supabaseUrl, supabaseKey} = await response.clone().json();
  if (!supabaseUrl || !supabaseKey || supabaseKey.startsWith('sb_secret_')) throw Error('Configuração inválida');
  // Apenas configuração pública; nunca tokens, fotos, respostas de autenticação ou API de identificação.
  const safe = new Response(JSON.stringify({supabaseUrl,supabaseKey}), {headers:{'Content-Type':'application/json'}});
  await cache.put('/api/config', safe.clone());
  return safe;
}
self.addEventListener('install', event => {
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE);
    await cache.addAll(SHELL.map(path => new Request(path,{cache:'reload'})));
    await Promise.allSettled([updateConfig(cache), cache.add(new Request(SDK,{mode:'cors',credentials:'omit'})), ...OPTIONAL_ASSETS.map(path => cache.add(new Request(path,{cache:'reload'})))]);
    await self.skipWaiting();
  })());
});
self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    for (const key of await caches.keys()) if((key.startsWith('faunadex-shell-') || key.startsWith('biotrix-shell-')) && key!==CACHE) await caches.delete(key);
    await self.clients.claim();
  })());
});
self.addEventListener('fetch', event => {
  const req = event.request;
  if(req.method!=='GET') return;
  const url = new URL(req.url);
  if(req.url===SDK) {
    event.respondWith((async()=>{
      const cache=await caches.open(CACHE); const hit=await cache.match(SDK); if(hit) return hit;
      const response=await fetch(req); if(response.ok) await cache.put(SDK,response.clone()); return response;
    })()); return;
  }
  if(url.origin!==self.location.origin) return;
  if(url.pathname==='/api/config') {
    // A configuração pública local permite abrir o app sem esperar o cold start.
    const cachePromise=caches.open(CACHE);
    const refresh=cachePromise.then(updateConfig);
    event.waitUntil(refresh.catch(()=>{}));
    event.respondWith(cachePromise.then(async cache=>(await cache.match('/api/config'))||await refresh).catch(()=>new Response(JSON.stringify({error:'Configuração indisponível.'}),{status:503,headers:{'Content-Type':'application/json'}})));
    return;
  }
  if(req.mode==='navigate' && (url.pathname==='/'||url.pathname==='/index.html')) {
    // Não armazena parâmetros de OAuth. O navegador conserva a URL para o SDK processar o retorno.
    event.respondWith(caches.open(CACHE).then(async cache=>(await cache.match('/index.html'))||fetch(req))); return;
  }
  if(SHELL.includes(url.pathname) || OPTIONAL_ASSETS.includes(url.pathname)) {
    event.respondWith(caches.open(CACHE).then(async cache=>(await cache.match(url.pathname))||fetch(req))); return;
  }
});
