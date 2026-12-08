import {fx,preferences,settingsHTML,applyTheme,changeSetting,legalHTML} from './extras.js';
import {socialUI} from './social-ui.js';
import {LABEL,speciesKey} from './rules.js';
const $=s=>document.querySelector(s),view=$('#view'),title=$('#screenTitle'),foot=$('#screenFooter');
let collection=[],client=null,account=null,authReady=false,authError='',authGeneration=0;
let page='home',selected=0,stream=null,photo=null,current=null,busy=false,error='',sort='recent',cameraTicket=0;
let totalXP=null,rooms=[],room=null,chosen='',invite='',createDraft='',creatingRoom=false,legacyInvite=false,arenaLoading=false,polling=false;
const specialNames={boost:'IMPULSO · +50% de dano neste ataque',skip:'BLOQUEIO · pule o turno adversário',heal:'CURA EXTRA · +25 PV'};
const esc=s=>String(s??'').replace(/[&<>"']/g,x=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[x]));
const validImage=c=>typeof c.image==='string'&&/^data:image\/(jpeg|png|webp);base64,[A-Za-z0-9+/]+={0,2}$/.test(c.image)?c.image:'';
const tag=t=>`<span class="tag type-${esc(t)}">${esc(LABEL[t]||t)}</span>`;
const btn=(text,action)=>`<button data-action="${action}">${text}</button>`;
const social=socialUI({client:()=>client,account:()=>account,applyXP,render,view,esc,btn,getPage:()=>page,onJoin:c=>{navigate('battle');invite=c.code;legacyInvite=c.code.length===12;render();}});
async function loadAccount(session){
  const id=session?.user?.id||null;
  if(authReady&&account?.id===id)return;
  const generation=++authGeneration;social.reset();stopCamera();account=null;collection=[];current=null;photo=null;room=null;rooms=[];chosen='';invite='';createDraft='';creatingRoom=false;legacyInvite=false;totalXP=null;arenaLoading=false;busy=false;page='home';selected=0;error='';authReady=false;render();
  if(id){
    try{
      const {data,error:dbError}=await client.from('animals').select('id,card,image,created_at').order('created_at',{ascending:false});
      if(generation!==authGeneration)return;
      if(dbError)throw dbError;
      collection=(data||[]).map(row=>({...row.card,id:row.id,image:row.image,date:Date.parse(row.created_at)}));
      account=session.user;authError='';
    }catch(e){if(generation!==authGeneration)return;authError='Não foi possível carregar a coleção. Confira o banco de dados e tente novamente.';}
  }
  if(generation===authGeneration){authReady=true;render();if(account){refreshXP();social.sync();}}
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
  const {data,error:e}=await client.rpc('fd18_save',{p_ticket:c.ticket});
  if(!e&&data){Object.assign(c,data.card,{id:data.id,image:data.image});delete c.ticket;}
  if(e){error='Não foi possível salvar o animal. '+(e.code==='23505'?'Esta espécie já está registrada no seu catálogo.':'Verifique a conexão e a configuração do banco.');return false;}return true;
}
async function deleteAnimal(id){const {error:e}=await client.from('animals').delete().eq('id',id).eq('user_id',account.id);if(e){error='Não foi possível excluir o registro.';return false;}return true;}
function stopCamera(){cameraTicket++;if(stream){stream.getTracks().forEach(t=>t.stop());stream=null;}}
function navigate(p){if(busy||!account)return;if(p!=='scanner')stopCamera();page=p;selected=0;error='';if(p==='battle'){room=null;chosen=collection.some(c=>c.id===chosen)?chosen:(collection[0]?.id||'');invite='';createDraft='';creatingRoom=false;legacyInvite=false;rooms=[];arenaLoading=true;render();refreshArena();return;}render();if(p==='home'){refreshXP();social.sync();}if(['profile','achievements','friends'].includes(p))social.open(p);}
function back(){if(busy)return;if(page==='battle'&&creatingRoom&&!room){creatingRoom=false;createDraft='';error='';selected=0;render();return;}if(page==='battle'&&room){navigate('battle');return;}if(['privacy','theme'].includes(page))navigate('settings');else if(page==='legal')navigate('privacy');else if(page==='detail')navigate('collection');else if(page==='achievements'||page==='friends')navigate('profile');else if(page==='friend-profile')navigate('friends');else navigate('home');}
function selectables(){return [...view.querySelectorAll('button:not([disabled]),select:not([disabled]),input:not([disabled])')];}
function scrollInLCD(el){if(!el)return;const outer=view.getBoundingClientRect(),inner=el.getBoundingClientRect();if(inner.top<outer.top)view.scrollTop+=inner.top-outer.top;else if(inner.bottom>outer.bottom)view.scrollTop+=inner.bottom-outer.bottom;}
function highlight(scroll=false){const a=selectables();if(!a.length)return;selected=Math.max(0,Math.min(a.length-1,selected));a.forEach((el,i)=>el.classList.toggle('selected',i===selected));if(scroll)scrollInLCD(a[selected]);}
function detail(c,saved=false){return `<div class="detail-top"><img class="portrait" alt="${esc(c.name)}" src="${validImage(c)}"><div><h2>${esc(c.name)}</h2><div class="scientific">${esc(c.scientific||'Espécie incerta')}</div><p>${tag(c.type)} ${social.rtag(c)}</p><strong>PODER ${c.power}/50</strong><div class="meter"><i style="width:${c.power*2}%"></i></div></div></div><div class="detail-body"><p><b>HABITAT:</b> ${esc(c.habitat)}</p><p>${esc(c.description)}</p><p><b>HABILIDADE:</b> ${esc(c.ability)}</p><p class="note">Identificação estimada · confiança ${esc(c.confidence||'não informada')}. Poder fictício.</p></div><div class="actions">${saved?btn('EXCLUIR','delete')+btn('VOLTAR','collection'):btn('REGISTRAR','save')+btn('NOVO SCAN','scan')}</div>`;}
function updateXP(){const el=$('#playerProgress');if(!el)return;el.hidden=!account||totalXP===null;if(!el.hidden)el.textContent=`NV ${1+Math.floor(totalXP/10)} · XP ${totalXP%10}/10`;}
async function arenaRPC(action,params={}){const {data,error:e}=await client.rpc('faunadex_arena',{p_action:action,...params});if(e){if(e.code==='PGRST202'||e.code==='42883')throw Error('Execute ATUALIZACAO-1.5.sql no Supabase.');throw Error(e.message||'Falha de conexão com a arena.');}if(!data)throw Error('Resposta vazia da arena.');return data;}
function applyXP(data){if(Number.isSafeInteger(Number(data.total_xp))&&data.total_xp!=null){const old=totalXP;totalXP=Math.max(totalXP??0,Number(data.total_xp));if(old!==null&&Math.floor(totalXP/10)>Math.floor(old/10))fx('level');applyTheme(totalXP);updateXP();}}
async function refreshXP(){if(!account||!client)return;const generation=authGeneration;try{const data=await arenaRPC('profile');if(generation===authGeneration)applyXP(data);}catch{/* A coleção permanece utilizável mesmo se a migração ainda não foi feita. */}}
async function refreshArena(){if(!account||page!=='battle'||room||busy)return;const generation=authGeneration;arenaLoading=true;error='';render();try{const data=await arenaRPC('list');if(generation!==authGeneration||page!=='battle'||room)return;rooms=data.rooms||[];applyXP(data);}catch(e){if(generation===authGeneration&&page==='battle')error=e.message;}finally{if(generation===authGeneration){arenaLoading=false;if(page==='battle'&&!room)render();}}}
async function arenaAction(action,params){if(!account||busy||page!=='battle')return;const generation=authGeneration;busy=true;error='';render();try{const data=await arenaRPC(action,params);if(generation!==authGeneration)return;applyXP(data);battleEffect(room,data);room=data;if(data.status==='finished')social.sync();creatingRoom=false;createDraft='';selected=0;}catch(e){if(generation===authGeneration)error=e.message;}finally{if(generation===authGeneration){busy=false;render();}}}
async function pollArena(){if(polling||busy||!account||page!=='battle'||!room||!['active','waiting'].includes(room.status)||document.hidden)return;polling=true;const generation=authGeneration,id=room.id,revision=room.revision;try{const data=await arenaRPC('read',{p_room:id,p_revision:revision});if(generation!==authGeneration||page!=='battle'||room?.id!==id||busy||room.revision!==revision)return;if(!data.unchanged){battleEffect(room,data);room=data;error='';applyXP(data);if(data.status==='finished')social.sync();render();}}catch(e){if(generation===authGeneration&&page==='battle'&&room?.id===id&&!busy&&room.revision===revision){if(error!==e.message){error=e.message;render();}}}finally{polling=false;}}
setInterval(pollArena,2200);
setInterval(()=>{if(account&&!document.hidden) social.sync();},15000);
document.addEventListener('visibilitychange',()=>{if(!document.hidden){pollArena();refreshXP();social.sync();}});
function battleEffect(old,next){if(!old||old.id!==next.id)return;if(next.status==='finished'&&old.status!=='finished')fx(next.won?'win':'lose');else if(next.hp<old.hp||next.enemy_hp<old.enemy_hp){fx('attack');if(preferences.anim)requestAnimationFrame(()=>view.querySelector('.battle-grid')?.animate([{transform:'translateX(-3px)'},{transform:'translateX(3px)'},{transform:'none'}],220));}else if(next.hp>old.hp||next.enemy_hp>old.enemy_hp)fx('heal');}
function renderArena(){
 const card=(c,hp)=>c?`<div class="battle-card"><img alt="${esc(c.name)}" src="${validImage(c)}"><strong>${esc(c.name)}</strong>${tag(c.type)}<p>PODER ${esc(c.power)}/50</p><div class="hp-label">PV ${hp}/100</div><div class="meter" role="progressbar" aria-label="Vida" aria-valuemin="0" aria-valuemax="100" aria-valuenow="${hp}"><i style="width:${hp}%"></i></div></div>`:'';
 if(!room){
  if(arenaLoading){view.innerHTML='<h2>Arena online</h2><p>Buscando salas...</p>';return;}
  const open=rooms.filter(r=>['active','waiting'].includes(r.status));const history=rooms.filter(r=>r.status==='finished').slice(0,5);
  view.innerHTML=`<h2>Arena online</h2>${arenaLoading?'<p>Buscando salas...</p>':''}${open.length?`<p>Você tem um duelo em andamento.</p>${open.map(r=>`<button class="room-row" data-action="arena-open" data-id="${esc(r.id)}">${r.status==='waiting'?'SALA '+esc(r.code):esc(r.animal)+' × '+esc(r.opponent)} ›</button>`).join('')}`:collection.length?`<label for="arenaAnimal" class="arena-label">SEU ANIMAL</label><select id="arenaAnimal" class="arena-select">${collection.map(c=>`<option value="${esc(c.id)}" ${c.id===chosen?'selected':''}>${esc(c.name)} · ${c.power}/50</option>`).join('')}</select>${creatingRoom?`<div class="arena-create"><label for="createCode" class="arena-label">CRIE UM CÓDIGO DE 6 DÍGITOS</label><input id="createCode" type="text" inputmode="numeric" pattern="[0-9]*" maxlength="6" placeholder="000000" value="${esc(createDraft)}" autocomplete="off" aria-label="Código da nova sala"><div class="actions">${btn('CONFIRMAR SALA','arena-confirm-create')}${btn('CANCELAR','arena-cancel-create')}</div></div>`:`<div class="actions">${btn('CRIAR SALA','arena-create')}</div><div class="arena-join"><label for="arenaCode" class="arena-label">CÓDIGO DO AMIGO</label><input id="arenaCode" type="text" inputmode="${legacyInvite?'text':'numeric'}" ${legacyInvite?'':'pattern="[0-9]*"'} value="${esc(invite)}" placeholder="${legacyInvite?'12 caracteres':'6 dígitos'}" maxlength="${legacyInvite?12:6}" autocomplete="off" autocapitalize="characters" spellcheck="false"><div class="actions">${btn('ENTRAR NA SALA','arena-join')}</div><button class="legacy-code" data-action="arena-legacy">${legacyInvite?'USAR CÓDIGO NUMÉRICO':'CÓDIGO ANTIGO (COM LETRAS)'}</button></div>`}`:'<p>Registre pelo menos um animal para batalhar contra um amigo.</p>'+btn('ABRIR SCANNER','scan')}${history.length?`<p class="arena-label">ÚLTIMOS DUELOS</p>${history.map(r=>`<button class="room-row" data-action="arena-open" data-id="${esc(r.id)}">${r.won?'VITÓRIA':'DERROTA'} · ${esc(r.opponent||'Adversário')}</button>`).join('')}`:''}<div class="actions">${btn('ATUALIZAR','arena-refresh')}</div>`;return;
 }
 const r=room;
 if(r.status==='waiting'){view.innerHTML=`<h2>Sala criada</h2><p>Envie este código ao seu amigo.</p><div class="invite-code">${esc(r.code)}</div><div class="actions">${btn('COPIAR','arena-copy')}</div><p class="note">Aguardando outro jogador. A partida começa automaticamente.</p>${card(r.player,r.hp)}${social.invitePanel()}<div class="actions">${btn('CANCELAR SALA','cancel')}${btn('VOLTAR','newfight')}</div>`;return;}
 if(r.status==='cancelled'){view.innerHTML='<h2>Sala cancelada</h2><div class="actions">'+btn('VOLTAR','newfight')+'</div>';return;}
 const active=r.status==='active',canAct=active&&r.my_turn&&!busy;
 const state=active?(r.my_turn?'SEU TURNO':'TURNO DO AMIGO'):(r.won?'VITÓRIA · +1 XP':'DERROTA');
 view.innerHTML=`<div class="battle-grid"><div><label>SEU ANIMAL</label>${card(r.player,r.hp)}</div><div><label>ADVERSÁRIO</label>${card(r.enemy,r.enemy_hp)}</div></div><div class="battle-status" role="status" aria-live="polite"><b>${state}</b><div>${esc(r.log)}</div></div>${active?`<div class="actions battle-actions"><button data-action="attack" ${canAct?'':'disabled'}>ATACAR</button><button data-action="heal" ${canAct&&r.heals>0&&r.hp<100?'':'disabled'}>CURAR (${r.heals})</button><button data-action="item" ${canAct&&!r.item_used&&!(r.item==='heal'&&r.hp===100)?'':'disabled'}>USAR ITEM</button></div><p class="note item-note">${r.item_used?'ITEM UTILIZADO':esc(specialNames[r.item])}</p><p class="note">Cura: +25 PV · ${r.heals}/2 restantes.</p><div class="actions arena-exit">${btn('DESISTIR','surrender')}${btn('VOLTAR','newfight')}</div>`:`<div class="actions">${btn('NOVO DUELO','newfight')}${btn('MENU','home')}</div>`}`;
}

function render(){updateXP();if(!authReady||!account){title.textContent='ACESSO';$('#screenCount').textContent='00 REG.';foot.textContent='FAUNADEX';view.innerHTML=authReady?`<div class="login-screen"><h2>FaunaDex</h2><p>Entre para criar sua coleção de animais.</p>${btn('ENTRAR COM GOOGLE','login')}${authError?`<p class="error" role="alert">${esc(authError)}</p>`:''}</div>`:'<p class="loading">CARREGANDO...</p>';highlight();return;}const headings={home:'MENU PRINCIPAL',scanner:'SCANNER ÓPTICO',collection:'CATÁLOGO',detail:'FICHA DO ANIMAL',preview:'NOVO REGISTRO',battle:'ARENA VIRTUAL',profile:'PERFIL',achievements:'CONQUISTAS',friends:'AMIGOS','friend-profile':'PERFIL DO AMIGO',settings:'CONFIGURAÇÕES',privacy:'PRIVACIDADE',legal:'TERMOS E PRIVACIDADE',theme:'PERSONALIZAÇÃO'};title.textContent=headings[page];$('#screenCount').textContent=String(collection.length).padStart(2,'0')+' REG.';foot.textContent=page==='scanner'?'CÂMERA CAPTURAR · A OK':'▲ ▼ NAVEGAR · A OK';
if(page==='home')view.innerHTML=`<div class="splash"><div class="mark">✳</div><div><h2>Explorador de fauna</h2><p>DESCUBRA / REGISTRE / COMPARE</p></div></div><div class="menu-list"><button data-action="scan"><span class="menu-symbol" aria-hidden="true">◉</span> SCAN ANIMAL <small>ABRIR CÂMERA ›</small></button><button data-action="collection"><span class="menu-symbol" aria-hidden="true">▦</span> CATÁLOGO <small>${collection.length} REG.</small></button><button data-action="battle"><span class="menu-symbol" aria-hidden="true">⚔</span> ARENA <small>COMBATE VIRTUAL</small></button><button data-action="achievements"><span class="menu-symbol" aria-hidden="true">★</span> CONQUISTAS <small>DESAFIOS E XP</small></button><button data-action="profile"><span class="menu-symbol" aria-hidden="true">☺</span> PERFIL <small>ESTATÍSTICAS</small></button><button data-action="friends"><span class="menu-symbol" aria-hidden="true">☍</span> AMIGOS <small>CONVITES</small></button><button data-action="settings"><span class="menu-symbol" aria-hidden="true">⚙</span> CONFIGURAÇÕES <small>AJUSTES</small></button></div>`;
if(page==='scanner')view.innerHTML=`<div class="camera-frame">${photo?`<img alt="Foto para identificação" src="${photo}">`:stream?'<video id="video" playsinline autoplay muted></video><div class="cross"></div>':'<p>Enquadre um animal real na câmera.</p>'}</div><div class="actions">${busy?'<p class="loading">ANALISANDO IMAGEM...</p>':photo?btn('IDENTIFICAR','identify')+btn('NOVA FOTO','retake'):(stream?btn('CAPTURAR','capture'):btn('CÂMERA','camera'))}</div><p class="note">A foto será enviada à API da OpenAI ao identificar. Fotografe animais reais, não telas ou revistas. Não perturbe animais.</p>`;
if(page==='preview'&&current)view.innerHTML=detail(current);
if(page==='detail'&&current)view.innerHTML=detail(current,true);
if(page==='collection'){let items=[...collection];if(sort==='power')items.sort((a,b)=>b.power-a.power);view.innerHTML=`<div class="actions" style="margin:0 0 8px"><button data-action="sort">ORDENAR: ${sort==='power'?'PODER':'RECENTES'}</button></div><div class="animal-list">${items.length?items.map(c=>`<button class="animal-row" data-action="entry" data-id="${esc(c.id)}"><img alt="" src="${validImage(c)}" loading="lazy"><span class="entry">${esc(c.name)}<small>PODER ${esc(c.power)}/50</small></span>${tag(c.type)}${social.rtag(c)}</button>`).join(''):'<div class="empty"><p>Nenhum animal registrado. Fotografe seu primeiro animal.</p>'+btn('ABRIR SCANNER','scan')+'</div>'}</div>`;}
if(page==='battle')renderArena();
if(['settings','theme','privacy'].includes(page))view.innerHTML=settingsHTML(page,totalXP??0);
if(page==='legal')view.innerHTML=legalHTML();
if(['profile','achievements','friends','friend-profile'].includes(page))social.renderPage(page);
if(error)view.insertAdjacentHTML('beforeend',`<p role="alert" class="error">${esc(error)}</p>`);if(page==='scanner'&&stream&&!photo){const video=$('#video');if(video){video.srcObject=stream;video.play().catch(()=>{});}}
if(busy)view.querySelectorAll('button,select,input').forEach(x=>x.disabled=true);highlight();}
async function openCamera(){if(busy||!account)return;const gen=authGeneration;try{const {data,error:e}=await client.rpc('fd18_privacy',{p_action:'status'});if(gen!==authGeneration)return;if(e)throw Error(e.message);if(!data?.accepted){navigate('legal');error='Leia e aceite os termos antes de utilizar o scanner.';render();return;}}catch(e){error='Não foi possível verificar os termos. Execute a migração 1.8.';render();return;}if(page!=='scanner')navigate('scanner');photo=null;error='';stopCamera();const ticket=++cameraTicket;render();if(!navigator.mediaDevices?.getUserMedia){error='A câmera ao vivo exige HTTPS ou localhost e um navegador compatível.';render();return;}try{const s=await navigator.mediaDevices.getUserMedia({video:{facingMode:{ideal:'environment'}},audio:false});if(ticket!==cameraTicket||page!=='scanner'){s.getTracks().forEach(t=>t.stop());return;}stream=s;render();}catch{if(ticket!==cameraTicket)return;error='Câmera indisponível. Autorize a câmera nas configurações do navegador e tente novamente.';render();}}
function capture(){const v=$('#video');if(!v||!v.videoWidth){error='Aguarde a câmera iniciar.';render();return;}fx('photo');photo=compress(v,v.videoWidth,v.videoHeight,1000,.85);stopCamera();render();}
function compress(src,w,h,max=1000,q=.82){const scale=Math.min(1,max/Math.max(w,h));const canvas=document.createElement('canvas');canvas.width=Math.max(1,Math.round(w*scale));canvas.height=Math.max(1,Math.round(h*scale));canvas.getContext('2d').drawImage(src,0,0,canvas.width,canvas.height);return canvas.toDataURL('image/jpeg',q);}
async function identify(){if(!photo||busy||!account)return;if(!confirm('Enviar esta fotografia à OpenAI para identificar o animal? Evite pessoas, documentos e placas.'))return;const generation=authGeneration;busy=true;error='';render();try{const {data:{session}}=await client.auth.getSession();if(!session)throw Error('Sessão expirada. Entre novamente.');const res=await fetch('/api/identify',{method:'POST',headers:{'Content-Type':'application/json',Authorization:'Bearer '+session.access_token},body:JSON.stringify({image:photo})});if(!res.headers.get('content-type')?.includes('application/json'))throw Error('Servidor iniciando. Tente identificar novamente em instantes.');const data=await res.json();if(generation!==authGeneration)return;if(!res.ok)throw Error(data.error||'Falha na identificação.');if(!speciesKey(data.scientific))throw Error('Espécie incerta. Tente outra foto.');if(collection.some(c=>speciesKey(c.scientific)===speciesKey(data.scientific)))throw Error('Esta espécie já está registrada no seu catálogo.');const img=new Image();img.src=photo;await img.decode();if(generation!==authGeneration)return;current={...data,id:data.ticket,image:photo,date:Date.now()};page='preview';selected=0;}catch(e){if(generation===authGeneration)error=e.message;}finally{if(generation===authGeneration){busy=false;render();}}}
async function action(a,id){
 if(a==='login')return login();if(busy||!account)return;if(a.startsWith('social-'))return social.handle(a,id,room,navigate);
 switch(a){
 case 'logout':return logout();
 case 'settings':case 'theme':case 'privacy':case 'legal':navigate(a);break;
 case 'setting':changeSetting(id,totalXP??0);render();break;
 case 'accept-terms':{const {error:e}=await client.rpc('fd18_privacy',{p_action:'accept'});error=e?e.message:'Termos aceitos.';render();break;}
 case 'export-data':{const {data,error:e}=await client.rpc('fd18_privacy',{p_action:'export'});if(e){error=e.message;render();break;}const u=URL.createObjectURL(new Blob([JSON.stringify({...data,email:account.email},null,2)],{type:'application/json'}));const link=document.createElement('a');link.href=u;link.download='faunadex-dados.json';link.click();setTimeout(()=>URL.revokeObjectURL(u),3000);break;}
 case 'delete-account':{if(!confirm('Excluir permanentemente a conta, animais, amizades e partidas?'))break;const {data:{session}}=await client.auth.getSession();try{const response=await fetch('/api/delete-account',{method:'POST',headers:{Authorization:'Bearer '+session.access_token}});if(!response.ok)throw Error('Não foi possível excluir. Contate o responsável.');await client.auth.signOut({scope:'local'});await loadAccount(null);}catch(e){error=e.message;render();}break;}
 case 'scan':case 'camera':case 'retake':return openCamera();
 case 'capture':capture();break;
 case 'identify':return identify();
 case 'collection':case 'battle':case 'profile':case 'achievements':case 'friends':navigate(a);break;
 case 'entry':current=collection.find(c=>c.id===id);if(current)navigate('detail');break;
 case 'save':{if(!current)return;const item=current,generation=authGeneration;busy=true;error='';render();let ok=false;try{ok=await saveAnimal(item);}catch{error='Falha de conexão ao salvar.';}if(generation!==authGeneration)return;busy=false;if(ok){fx('register');collection.unshift(item);photo=null;navigate('collection');social.sync();}else render();break;}
 case 'delete':{if(!current||!confirm('Excluir este registro?'))return;const id=current.id,generation=authGeneration;busy=true;error='';render();let ok=false;try{ok=await deleteAnimal(id);}catch{error='Falha de conexão ao excluir.';}if(generation!==authGeneration)return;busy=false;if(ok){collection=collection.filter(c=>c.id!==id);current=null;navigate('collection');}else render();break;}
 case 'sort':sort=sort==='power'?'recent':'power';selected=0;render();break;
 case 'arena-create':creatingRoom=true;createDraft='';error='';render();focusArenaInput('createCode');break;
 case 'arena-cancel-create':creatingRoom=false;createDraft='';error='';selected=0;render();break;
 case 'arena-confirm-create':if(!/^[0-9]{6}$/.test(createDraft)){error='Digite 6 números para criar a sala.';render();focusArenaInput('createCode');break;}return arenaAction('create',{p_animal:chosen,p_code:createDraft});
 case 'arena-legacy':legacyInvite=!legacyInvite;invite='';error='';render();focusArenaInput('arenaCode');break;
 case 'arena-join':if(!(/^[0-9]{6}$/.test(invite)||/^[0-9A-F]{12}$/i.test(invite))){error=legacyInvite?'Digite os 12 caracteres do código antigo.':'Digite os 6 números da sala.';render();focusArenaInput('arenaCode');break;}return arenaAction('join',{p_animal:chosen,p_code:invite.toUpperCase()});
 case 'arena-open':return arenaAction('read',{p_room:id});
 case 'arena-refresh':return refreshArena();
 case 'arena-copy':try{await navigator.clipboard.writeText(room.code);error='Código copiado.';render();}catch{error='Copie o código mostrado na tela.';render();}break;
 case 'attack':case 'heal':case 'item':case 'cancel':case 'surrender':
   if(room&&(!['cancel','surrender'].includes(a)||confirm(a==='cancel'?'Cancelar sala?':'Desistir e conceder a vitória ao adversário?')))return arenaAction(a,{p_room:room.id,p_revision:room.revision});break;
 case 'newfight':navigate('battle');break;
 case 'home':navigate('home');break;
 }
}
view.addEventListener('click',e=>{const b=e.target.closest('button[data-action]');if(b)action(b.dataset.action,b.dataset.id);});view.addEventListener('change',e=>{if(e.target.id==='arenaAnimal')chosen=e.target.value;});
function focusArenaInput(id){const el=$('#'+id);if(!el)return;selected=selectables().indexOf(el);highlight();el.focus({preventScroll:true});scrollInLCD(el);}
view.addEventListener('input',e=>{const el=e.target;social.input(el);if(el.id==='createCode'){createDraft=el.value.replace(/[^0-9]/g,'').slice(0,6);el.value=createDraft;}if(el.id==='arenaCode'){invite=legacyInvite?el.value.toUpperCase().replace(/[^0-9A-F]/g,'').slice(0,12):el.value.replace(/[^0-9]/g,'').slice(0,6);el.value=invite;}});
view.addEventListener('keydown',e=>{if(e.key==='Enter'&&['nicknameDraft','friendQuery'].includes(e.target.id)){e.preventDefault();action(e.target.id==='nicknameDraft'?'social-rename':'social-search');return;}if(e.key==='Enter'&&['createCode','arenaCode'].includes(e.target.id)){e.preventDefault();action(e.target.id==='createCode'?'arena-confirm-create':'arena-join');}});
function dir(d){if(busy)return;const list=selectables();if(!list.length)return;const el=list[selected];if(page==='collection'){
 const cards=[...view.querySelectorAll('.animal-row:not([disabled])')],index=cards.indexOf(el);
 if(cards.length&&index>=0){const cols=getComputedStyle(cards[0].parentElement).gridTemplateColumns.trim().split(/\s+/).length||2;let next=index;
 if(d==='left'&&index%cols>0)next=index-1;
 if(d==='right'&&index%cols<cols-1&&index+1<cards.length)next=index+1;
 if(d==='up')next=index-cols;
 if(d==='down'&&index+cols<cards.length)next=index+cols;
 selected=next<0?0:list.indexOf(cards[next]);highlight(true);return;
 }if(cards.length&&d==='down'){selected=list.indexOf(cards[0]);highlight(true);return;}
 }if(el?.tagName==='SELECT'&&(d==='left'||d==='right')){const opts=[...el.options].filter(o=>!o.disabled);let i=opts.findIndex(o=>o.value===el.value);el.value=opts[(i+(d==='right'?1:opts.length-1))%opts.length].value;el.dispatchEvent(new Event('change',{bubbles:true}));highlight(true);return;}if(d==='up'||d==='left')selected=(selected-1+list.length)%list.length;else selected=(selected+1)%list.length;highlight(true);}
function aButton(){if(busy||!account)return;if(page==='scanner'&&stream&&!photo)capture();else if(page==='scanner'&&photo)identify();else openCamera();}
function bButton(){if(busy)return;const el=selectables()[selected];if(el?.tagName==='SELECT')dir('right');else if(el?.tagName==='INPUT'){el.focus({preventScroll:true});scrollInLCD(el);}else el?.click();}
$('.dpad').addEventListener('click',e=>{const b=e.target.closest('[data-dir]');if(b)dir(b.dataset.dir);});$('#btnA').onclick=aButton;$('#btnB').onclick=bButton;$('#selectBtn').onclick=back;$('#startBtn').onclick=()=>navigate('home');
window.addEventListener('keydown',e=>{if(['SELECT','INPUT','TEXTAREA','BUTTON'].includes(document.activeElement?.tagName)&&!['Escape'].includes(e.key))return;const map={ArrowUp:'up',ArrowDown:'down',ArrowLeft:'left',ArrowRight:'right'};if(map[e.key]){e.preventDefault();dir(map[e.key]);}else if(e.key.toLowerCase()==='c')aButton();else if(e.key.toLowerCase()==='a'||e.key==='Enter')bButton();else if(e.key==='Escape')back();});window.addEventListener('pagehide',stopCamera);
document.addEventListener('click',e=>{if(e.target.closest('button'))fx('key');},true);window.addEventListener('fd-achievement',()=>fx('achievement'));applyTheme(0);boot();
