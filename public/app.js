import {TYPES,LABEL,WINS,multiplier,speciesKey,startBattle,battleTurn,MAX_HP,HEAL_HP} from './rules.js';
const $=s=>document.querySelector(s),view=$('#view'),title=$('#screenTitle'),foot=$('#screenFooter');
let collection=[],client=null,account=null,authReady=false,authError='',authGeneration=0;
let page='home',selected=0,stream=null,photo=null,current=null,busy=false,error='',pair=['',''],result=null,sort='recent',cameraTicket=0;
const esc=s=>String(s??'').replace(/[&<>"']/g,x=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[x]));
const validImage=c=>typeof c.image==='string'&&/^data:image\/(jpeg|png|webp);base64,[A-Za-z0-9+/]+={0,2}$/.test(c.image)?c.image:'';
const tag=t=>`<span class="tag type-${esc(t)}">${esc(LABEL[t]||t)}</span>`;
const btn=(text,action)=>`<button data-action="${action}">${text}</button>`;
async function loadAccount(session){
  const id=session?.user?.id||null;
  if(authReady&&account?.id===id)return;
  const generation=++authGeneration;stopCamera();account=null;collection=[];current=null;photo=null;result=null;busy=false;page='home';selected=0;error='';authReady=false;render();
  if(id){
    try{
      const {data,error:dbError}=await client.from('animals').select('id,card,image,created_at').order('created_at',{ascending:false});
      if(generation!==authGeneration)return;
      if(dbError)throw dbError;
      collection=(data||[]).map(row=>({...row.card,id:row.id,image:row.image,date:Date.parse(row.created_at)}));
      account=session.user;authError='';
    }catch(e){if(generation!==authGeneration)return;authError='Não foi possível carregar a coleção. Confira o banco de dados e tente novamente.';}
  }
  if(generation===authGeneration){authReady=true;render();}
}
async function boot(){
  render();try{
    const response=await fetch('/api/config');if(!response.ok||!response.headers.get('content-type')?.includes('application/json'))throw Error('Servidor iniciando ou sem conexão. Toque em entrar novamente.');const config=await response.json();
    if(!config.supabaseUrl||!config.supabaseKey)throw Error('Configure SUPABASE_URL e SUPABASE_PUBLISHABLE_KEY no servidor.');
    if(!window.supabase?.createClient)throw Error('Não foi possível carregar o serviço de login. Verifique sua internet.');
    client=window.supabase.createClient(config.supabaseUrl,config.supabaseKey,{auth:{flowType:'pkce',persistSession:true,autoRefreshToken:true,detectSessionInUrl:true}});
    client.auth.onAuthStateChange((event,session)=>{setTimeout(()=>loadAccount(session),0);});
  }catch(e){authReady=true;authError=e.message;render();}
}
async function login(){if(!client){location.reload();return;}authError='';render();const {error:e}=await client.auth.signInWithOAuth({provider:'google',options:{redirectTo:location.origin+'/'}});if(e){authError='Não foi possível entrar com Google: '+e.message;render();}}
async function logout(){if(!client)return;const {error:e}=await client.auth.signOut();if(e){error='Não foi possível sair. Tente novamente.';render();}}
async function saveAnimal(c){
  if(!account||!c)return false;
  if(!speciesKey(c.scientific)){error='Espécie incerta. Faça uma nova identificação.';return false;}
  if(collection.some(x=>speciesKey(x.scientific)===speciesKey(c.scientific))){error='Esta espécie já está registrada no seu catálogo.';return false;}
  const {id,image,date,...card}=c;
  const {error:e}=await client.from('animals').insert({id,user_id:account.id,card,image});
  if(e){error='Não foi possível salvar o animal. '+(e.code==='23505'?'Esta espécie já está registrada no seu catálogo.':'Verifique a conexão e a configuração do banco.');return false;}return true;
}
async function deleteAnimal(id){const {error:e}=await client.from('animals').delete().eq('id',id).eq('user_id',account.id);if(e){error='Não foi possível excluir o registro.';return false;}return true;}
function stopCamera(){cameraTicket++;if(stream){stream.getTracks().forEach(t=>t.stop());stream=null;}}
function navigate(p){if(busy||!account)return;if(p!=='scanner')stopCamera();page=p;selected=0;error='';if(p==='battle'){const roster=collection;pair=[roster[0]?.id||'',roster[1]?.id||''];result=null;}render();}
function back(){if(busy)return;if(page==='detail')navigate('collection');else navigate('home');}
function selectables(){return [...view.querySelectorAll('button:not([disabled]),select')];}
function highlight(scroll=false){const a=selectables();if(!a.length)return;selected=Math.max(0,Math.min(a.length-1,selected));a.forEach((el,i)=>el.classList.toggle('selected',i===selected));if(scroll)a[selected].scrollIntoView({block:'nearest'});}
function detail(c,saved=false){return `<div class="detail-top"><img class="portrait" alt="${esc(c.name)}" src="${validImage(c)}"><div><h2>${esc(c.name)}</h2><div class="scientific">${esc(c.scientific||'Espécie incerta')}</div><p>${tag(c.type)}</p><strong>PODER ${c.power}/50</strong><div class="meter"><i style="width:${c.power*2}%"></i></div></div></div><div class="detail-body"><p><b>HABITAT:</b> ${esc(c.habitat)}</p><p>${esc(c.description)}</p><p><b>HABILIDADE:</b> ${esc(c.ability)}</p><p class="note">Identificação estimada · confiança ${esc(c.confidence||'não informada')}. Poder fictício.</p></div><div class="actions">${saved?btn('EXCLUIR','delete')+btn('VOLTAR','collection'):btn('REGISTRAR','save')+btn('NOVO SCAN','scan')}</div>`;}
function render(){if(!authReady||!account){title.textContent='ACESSO';$('#screenCount').textContent='00 REG.';foot.textContent='FAUNADEX';view.innerHTML=authReady?`<div class="login-screen"><h2>FaunaDex</h2><p>Entre para criar sua coleção de animais.</p>${btn('ENTRAR COM GOOGLE','login')}${authError?`<p class="error" role="alert">${esc(authError)}</p>`:''}</div>`:'<p class="loading">CARREGANDO...</p>';highlight();return;}const headings={home:'MENU PRINCIPAL',scanner:'SCANNER ÓPTICO',collection:'CATÁLOGO',detail:'FICHA DO ANIMAL',preview:'NOVO REGISTRO',battle:'ARENA VIRTUAL',types:'GUIA DE TIPOS'};title.textContent=headings[page];$('#screenCount').textContent=String(collection.length).padStart(2,'0')+' REG.';foot.textContent=page==='scanner'?'CÂMERA CAPTURAR · A OK':'▲ ▼ NAVEGAR · A OK';
if(page==='home')view.innerHTML=`<div class="splash"><div class="mark">✳</div><div><h2>Explorador de fauna</h2><p>DESCUBRA / REGISTRE / COMPARE</p></div></div><div class="menu-list"><button data-action="scan">01 SCAN ANIMAL <small>ABRIR CÂMERA ›</small></button><button data-action="collection">02 CATÁLOGO <small>${collection.length} REG.</small></button><button data-action="battle">03 ARENA <small>COMBATE VIRTUAL</small></button><button data-action="types">04 TIPOS <small>VANTAGENS</small></button><button data-action="logout">05 SAIR <small>CONTA GOOGLE</small></button></div>`;
if(page==='scanner')view.innerHTML=`<div class="camera-frame">${photo?`<img alt="Foto para identificação" src="${photo}">`:stream?'<video id="video" playsinline autoplay muted></video><div class="cross"></div>':'<p>Enquadre um animal ou escolha uma imagem.</p>'}</div><div class="actions">${busy?'<p class="loading">ANALISANDO IMAGEM...</p>':photo?btn('IDENTIFICAR','identify')+btn('NOVA FOTO','retake'):btn('CÂMERA','camera')+btn('GALERIA','gallery')+(stream?btn('CAPTURAR','capture'):'')}</div><p class="note">A foto será enviada à API da OpenAI ao identificar. Fotografe animais reais, não telas ou revistas. Não perturbe animais.</p>`;
if(page==='preview'&&current)view.innerHTML=detail(current);
if(page==='detail'&&current)view.innerHTML=detail(current,true);
if(page==='collection'){let items=[...collection];if(sort==='power')items.sort((a,b)=>b.power-a.power);view.innerHTML=`<div class="actions" style="margin:0 0 8px"><button data-action="sort">ORDENAR: ${sort==='power'?'PODER':'RECENTES'}</button></div><div class="animal-list">${items.length?items.map(c=>`<button class="animal-row" data-action="entry" data-id="${esc(c.id)}"><img alt="" src="${validImage(c)}"><span class="entry">${esc(c.name)}<br><small>PODER ${c.power}/50</small></span>${tag(c.type)}</button>`).join(''):'<p>Nenhum animal registrado. Fotografe seu primeiro animal.</p>'+btn('ABRIR SCANNER','scan')}</div>`;}
if(page==='battle'){
 const roster=collection;
 const options=(id,other)=>roster.map(c=>`<option value="${esc(c.id)}" ${c.id===id?'selected':''} ${c.id===other?'disabled':''}>${esc(c.name)} · ${c.power}</option>`).join('');
 const card=(c,hp=null)=>c?`<div class="battle-card"><img alt="" src="${validImage(c)}"><strong>${esc(c.name)}</strong>${tag(c.type)}<p>PODER ${c.power}/50</p>${hp===null?'':`<div class="hp-label">PV ${hp}/${MAX_HP}</div><div class="meter" role="progressbar" aria-label="Pontos de vida" aria-valuemin="0" aria-valuemax="100" aria-valuenow="${hp}"><i style="width:${hp}%"></i></div>`}</div>`:'';
 if(roster.length<2)view.innerHTML='<h2>Arena virtual</h2><p>Registre ao menos dois animais para iniciar um duelo.</p>'+btn('ABRIR SCANNER','scan');
 else if(!result)view.innerHTML=`<div class="battle-grid"><div><label for="p0">SEU ANIMAL</label><select id="p0">${options(pair[0],pair[1])}</select>${card(roster.find(c=>c.id===pair[0]))}</div><div><label for="p1">ADVERSÁRIO (CPU)</label><select id="p1">${options(pair[1],pair[0])}</select>${card(roster.find(c=>c.id===pair[1]))}</div></div><div class="actions">${btn('INICIAR DUELO','fight')}</div><p class="note">Combate virtual por turnos contra o computador.</p>`;
 else {const r=result;const active=r.status==='active';const outcome={won:'VITÓRIA',lost:'DERROTA',fled:'FUGA',active:`TURNO ${r.turn}`}[r.status];view.innerHTML=`<div class="battle-grid"><div><label>SEU ANIMAL</label>${card(r.player,r.hp)}</div><div><label>ADVERSÁRIO (CPU)</label>${card(r.enemy,r.enemyHp)}</div></div><div class="battle-status" role="status" aria-live="polite"><b>${outcome}</b><div>${r.log.map(x=>esc(x)).join('<br>')}</div></div>${active?`<div class="actions battle-actions">${btn('ATACAR','attack')}<button data-action="heal" ${r.heals===0||r.hp===MAX_HP?'disabled':''}>CURAR (${r.heals})</button>${btn('FUGIR','flee')}</div><p class="note">Cura +${HEAL_HP} PV e consome o turno.</p>`:`<div class="actions">${btn('NOVO DUELO','newfight')}${btn('VOLTAR','home')}</div>`}`;}
}
if(page==='types')view.innerHTML=`<h2>Vantagens de habitat</h2><table class="type-table"><thead><tr><th>Tipo</th><th>Vantagem sobre</th></tr></thead><tbody>${TYPES.map(t=>`<tr><td>${tag(t)}</td><td>${tag(WINS[t])}</td></tr>`).join('')}</tbody></table><p>Vantagem: ×1,30. Desvantagem: ×0,80. Demais confrontos: ×1,00.</p><p>O poder base varia de 1 a 50. Cada ataque recebe uma variação aleatória de ±10%. Na arena, cada animal começa com 100 PV e o jogador tem duas curas por duelo.</p><p class="note">Regras inventadas para o jogo, não uma classificação científica.</p>`;
if(error)view.insertAdjacentHTML('beforeend',`<p role="alert" class="error">${esc(error)}</p>`);if(page==='scanner'&&stream&&!photo){const video=$('#video');if(video){video.srcObject=stream;video.play().catch(()=>{});}}
if(busy)view.querySelectorAll('button,select').forEach(x=>x.disabled=true);highlight();}
async function openCamera(){if(busy||!account)return;if(page!=='scanner')navigate('scanner');photo=null;error='';stopCamera();const ticket=++cameraTicket;render();if(!navigator.mediaDevices?.getUserMedia){$('#captureInput').click();return;}try{const s=await navigator.mediaDevices.getUserMedia({video:{facingMode:{ideal:'environment'}},audio:false});if(ticket!==cameraTicket||page!=='scanner'){s.getTracks().forEach(t=>t.stop());return;}stream=s;render();}catch{if(ticket!==cameraTicket)return;error='Câmera indisponível. Use a galeria ou a câmera do aparelho.';render();$('#captureInput').click();}}
function capture(){const v=$('#video');if(!v||!v.videoWidth){error='Aguarde a câmera iniciar.';render();return;}photo=compress(v,v.videoWidth,v.videoHeight,1000,.85);stopCamera();render();}
function compress(src,w,h,max=1000,q=.82){const scale=Math.min(1,max/Math.max(w,h));const canvas=document.createElement('canvas');canvas.width=Math.max(1,Math.round(w*scale));canvas.height=Math.max(1,Math.round(h*scale));canvas.getContext('2d').drawImage(src,0,0,canvas.width,canvas.height);return canvas.toDataURL('image/jpeg',q);}
async function readPhoto(file){if(!file||busy||!account)return;try{if(!file.type.startsWith('image/')||file.size>30*1024*1024)throw Error('Escolha uma imagem de até 30 MB.');const url=URL.createObjectURL(file);try{const img=new Image();img.src=url;await img.decode();stopCamera();page='scanner';selected=0;photo=compress(img,img.naturalWidth,img.naturalHeight);error='';render();}finally{URL.revokeObjectURL(url);}}catch(e){error=e.message||'Não foi possível abrir a imagem.';render();}}
async function identify(){if(!photo||busy||!account)return;const generation=authGeneration;busy=true;error='';render();try{const {data:{session}}=await client.auth.getSession();if(!session)throw Error('Sessão expirada. Entre novamente.');const res=await fetch('/api/identify',{method:'POST',headers:{'Content-Type':'application/json',Authorization:'Bearer '+session.access_token},body:JSON.stringify({image:photo})});if(!res.headers.get('content-type')?.includes('application/json'))throw Error('Servidor iniciando. Tente identificar novamente em instantes.');const data=await res.json();if(generation!==authGeneration)return;if(!res.ok)throw Error(data.error||'Falha na identificação.');if(!speciesKey(data.scientific))throw Error('Espécie incerta. Tente outra foto.');if(collection.some(c=>speciesKey(c.scientific)===speciesKey(data.scientific)))throw Error('Esta espécie já está registrada no seu catálogo.');const img=new Image();img.src=photo;await img.decode();if(generation!==authGeneration)return;current={...data,id:crypto.randomUUID(),image:compress(img,img.naturalWidth,img.naturalHeight,640,.8),date:Date.now()};page='preview';selected=0;}catch(e){if(generation===authGeneration)error=e.message;}finally{if(generation===authGeneration){busy=false;render();}}}
async function action(a,id){
 if(a==='login')return login();if(busy||!account)return;
 switch(a){
 case 'logout':return logout();
 case 'scan':case 'camera':case 'retake':return openCamera();
 case 'gallery':$('#fileInput').click();break;
 case 'capture':capture();break;
 case 'identify':return identify();
 case 'collection':case 'battle':case 'types':navigate(a);break;
 case 'entry':current=collection.find(c=>c.id===id);if(current)navigate('detail');break;
 case 'save':{if(!current)return;const item=current,generation=authGeneration;busy=true;error='';render();let ok=false;try{ok=await saveAnimal(item);}catch{error='Falha de conexão ao salvar.';}if(generation!==authGeneration)return;busy=false;if(ok){collection.unshift(item);photo=null;navigate('collection');}else render();break;}
 case 'delete':{if(!current||!confirm('Excluir este registro?'))return;const id=current.id,generation=authGeneration;busy=true;error='';render();let ok=false;try{ok=await deleteAnimal(id);}catch{error='Falha de conexão ao excluir.';}if(generation!==authGeneration)return;busy=false;if(ok){collection=collection.filter(c=>c.id!==id);current=null;navigate('collection');}else render();break;}
 case 'sort':sort=sort==='power'?'recent':'power';selected=0;render();break;
 case 'fight':{const a=collection.find(c=>c.id===pair[0]),b=collection.find(c=>c.id===pair[1]);if(a&&b&&a.id!==b.id){result=startBattle(a,b);selected=0;render();}break;}
 case 'attack':case 'heal':case 'flee':if(page==='battle'&&result){result=battleTurn(result,a);selected=0;render();}break;
 case 'newfight':navigate('battle');break;
 case 'home':navigate('home');break;
 }
}
view.addEventListener('click',e=>{const b=e.target.closest('button[data-action]');if(b)action(b.dataset.action,b.dataset.id);});view.addEventListener('change',e=>{if(e.target.id==='p0'||e.target.id==='p1'){pair[Number(e.target.id[1])]=e.target.value;result=null;render();}});
function dir(d){if(busy)return;const list=selectables();if(!list.length)return;const el=list[selected];if(el?.tagName==='SELECT'&&(d==='left'||d==='right')){const opts=[...el.options].filter(o=>!o.disabled);let i=opts.findIndex(o=>o.value===el.value);el.value=opts[(i+(d==='right'?1:opts.length-1))%opts.length].value;el.dispatchEvent(new Event('change',{bubbles:true}));highlight(true);return;}if(d==='up'||d==='left')selected=(selected-1+list.length)%list.length;else selected=(selected+1)%list.length;highlight(true);}
function aButton(){if(busy||!account)return;if(page==='scanner'&&stream&&!photo)capture();else if(page==='scanner'&&photo)identify();else openCamera();}
function bButton(){if(busy)return;const el=selectables()[selected];if(el?.tagName==='SELECT')dir('right');else el?.click();}
$('.dpad').addEventListener('click',e=>{const b=e.target.closest('[data-dir]');if(b)dir(b.dataset.dir);});$('#btnA').onclick=aButton;$('#btnB').onclick=bButton;$('#selectBtn').onclick=back;$('#startBtn').onclick=()=>navigate('home');for(const id of ['fileInput','captureInput'])$('#'+id).addEventListener('change',e=>{readPhoto(e.target.files[0]);e.target.value='';});
window.addEventListener('keydown',e=>{if(['SELECT','INPUT','TEXTAREA','BUTTON'].includes(document.activeElement?.tagName)&&!['Escape'].includes(e.key))return;const map={ArrowUp:'up',ArrowDown:'down',ArrowLeft:'left',ArrowRight:'right'};if(map[e.key]){e.preventDefault();dir(map[e.key]);}else if(e.key.toLowerCase()==='c')aButton();else if(e.key.toLowerCase()==='a'||e.key==='Enter')bButton();else if(e.key==='Escape')back();});window.addEventListener('pagehide',stopCamera);
boot();
