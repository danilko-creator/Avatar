'use strict';
(() => {
const app=$('app'),root=document.createElement('section');root.id='campaignRoot';root.hidden=true;app.before(root);
const css=document.createElement('style');css.textContent='#campaignRoot .panel{margin-bottom:14px}#campaignRoot .campaign-card{padding:14px;margin:10px 0;border:1px solid var(--line);border-radius:9px;background:#fff9ec;overflow-wrap:anywhere}#campaignRoot .campaign-card h3{margin-bottom:6px}#campaignRoot .campaign-hero-summary{width:100%;display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap;text-align:left;cursor:pointer;background:transparent;border:0;padding:6px}#campaignRoot .campaign-hero-summary .portrait{width:56px;height:56px;object-fit:cover;border-radius:8px}#campaignRoot .campaign-hero-summary p{margin:2px 0}#campaignRoot .campaign-hero-summary .row{flex:1}#campaignRoot form{display:grid;gap:8px;margin:12px 0}#campaignRoot form button{justify-self:start}#campaignRoot .tabs{flex-wrap:wrap}#campaignRoot .tabs button{flex:0 0 auto}#campaignRoot .tabs button.active{background:var(--accent);color:white}#campaignRoot .campaign-card p{white-space:pre-wrap}#campaignRoot [data-ca]{margin:3px 4px 3px 0}@media print{#campaignRoot{display:none!important}}';document.head.append(css);
let active=false,owner=null,cid=null,section='Отряд',model=null,busy=false,epoch=0,timer=null,editor=null,publicOpen=new Set();
let tabletop=null,tabletopId=null,npcWindowOpen=false,inspectUnit=null,inspectNpc=null,inspectHero=null,descriptionOpen=false;
const cloud=()=>window.avatarCampaignCloud, ready=()=>active&&owner===profile()?.id&&cloud()?.ready();
const itemContext=()=>ready()&&cid&&model?.master&&section==='Предметы'?{id:cid,archived:model.archived,recipients:model.members.filter(p=>p.status==='approved'&&p.character_id&&p.hero?.id&&!p.self)}:null;
let grantPending=null,grantBusy=false;
let historyBattle=null,combatArchive=null,combatDraft=null,combatWatch=null,combatOpen=new Set(['economy','effects']);
let battleOpen=new Set(),battleDisclosureOpen=new Set(),battleAddOpen=true,battleFormDirty=false,battlePlayerDraft={scope:'all',players:[]};
const battleContext=()=>ready()&&cid&&model?.master&&section==='Сражения'&&!model.archived&&(!model.battle||model.battle.status==='finished')?{id:cid,archived:false}:null;
window.avatarCampaignBattles={context:battleContext};
window.avatarCampaignCalculator.context=()=>ready()&&cid?{id:cid}:null;
let noteScope='public',noteDrafts={public:{name:'',description:''},private:{name:'',description:''}};
function resetNotes(){noteScope='public';noteDrafts={public:{name:'',description:''},private:{name:'',description:''}};}
let npcMode='detailed',npcPrevious=null,npcDraft=null,npcDraftKey=null,npcSaving=false,npcSavedMessage='';
const npcContext=()=>ready()&&cid&&model?.master&&section==='NPC'&&npcWindowOpen&&!model.archived;
const currentNpc=()=>npcMode==='simple'?simple():roleChars(profile()).find(c=>c.id===selected);
window.avatarCampaignItems={context:itemContext,async grant(item_id,user_id,quantity){const ctx=itemContext();if(!ctx||ctx.archived||grantBusy)throw Error('Выдача недоступна.');const k=JSON.stringify([ctx.id,item_id,user_id,quantity]);if(!grantPending||grantPending.key!==k)grantPending={key:k,id:crypto.randomUUID()};grantBusy=true;try{await cloud().call('grant_item',{id:ctx.id,item_id,user_id,quantity,request_id:grantPending.id});grantPending=null;}catch(err){throw Error(errorText(err));}finally{grantBusy=false;} }};
const errorText=err=>{if(err?.message?.includes('PENDING_STRIKE'))return 'Мастер должен подтвердить атаку. Откройте «Действия» на карте.';if(err?.message?.includes('FX_SAVE_DUE'))return 'Остался спасбросок. Открой «Состояния» или подтверди пропуск при завершении хода.';const s=String(err?.message||err);return Object.entries({AUTH_REQUIRED:'Войди в свой аккаунт.',CAMPAIGN_NOT_FOUND:'Кампания не найдена. Проверь код.',ACCESS_DENIED:'Нет доступа.',CAMPAIGN_ARCHIVED:'Кампания архивирована.',INVALID_CHARACTER:'Персонаж недоступен.',CHARACTER_ALREADY_BOUND:'Персонаж уже привязан.',INSUFFICIENT_ITEMS:'Недостаточно предметов для передачи.',INSUFFICIENT_GOLD:'Недостаточно монет для передачи.',INVALID_ITEM:'Предмет не найден в редакторе мастера.',INVALID_QUANTITY:'Укажи количество от 1 до 999.',INVALID_ASSIGNEES:'Выбери хотя бы одного подтверждённого игрока.',INVALID_QUEST:'Задание не найдено.',BATTLE_ALREADY_ACTIVE:'В кампании уже идёт сражение.',BATTLE_CONFLICT:'Бой изменился на сервере. Обнови данные и повтори действие.',BATTLE_NEEDS_INITIATIVE:'Сначала назначь инициативу всем участникам.',BATTLE_NO_LIVING:'Нет участников с положительным здоровьем.',INVALID_DICE:'Формула костей: например 1d20+5 или 2к8+3.',NOT_YOUR_TURN:'Сейчас ход другого участника.',ACTION_ALREADY_USED:'Действие этого типа уже использовано.',MOVE_LIMIT:'Превышена скорость перемещения.',INSUFFICIENT_RESOURCE:'Недостаточно ресурса.',INVALID_TARGET:'Цель недоступна.',STALE_COMBAT_ACTION:'Ход уже изменился.',UNDO_CONFLICT:'Отмена невозможна: после действия изменились данные.',BATTLE_NOT_RUNNING:'Начни первый ход.',BATTLE_PAUSED:'Сражение на паузе.',BATTLE_ALREADY_RUNNING:'Бой уже начался.',BATTLE_NOT_ACTIVE:'Сражение завершено или недоступно.',INVALID_BATTLE_PLAYERS:'Выбери участников с привязанными персонажами.',INVALID_BATTLE_TEMPLATE:'Выбери или создай боевую встречу.',INVALID_BATTLE_UNIT:'Некорректные параметры участника.',BATTLE_LIMIT:'Превышен лимит участников или размер встречи.',NPC_ALREADY_IN_BATTLE:'Этот NPC уже участвует в сражении. Добавь отдельную копию, если нужен второй противник.',NPC_BATTLE_CONFLICT:'NPC изменился в кабинете. Обнови бой перед редактированием.',INVALID_NPC:'NPC не найден в кабинете мастера.',INVALID_NPC_CONFIG:'Проверь сведения и названия фактов.',NPC_SAVE_UNCONFIRMED:'Сервер не подтвердил изменение видимости NPC.',TRADE_UNAVAILABLE:'Передача уже обработана.',UNSAVED_SHEETS:'Сначала сохрани изменения в листе.',SHEET_CONFLICT:'Лист изменился на сервере. Сохрани резервную копию и обнови страницу.',INVALID_RECIPIENT:'Получатель недоступен.'}).find(([k])=>s.includes(k))?.[1]||'Не удалось выполнить операцию. Проверь соединение или доступность сетевой версии.';};
const btn=(label,action,value='')=>'<button type="button" data-ca="'+esc(action)+'" data-v="'+esc(value)+'">'+esc(label)+'</button>';
const field=(name,label,type='text',value='')=>'<label>'+esc(label)+'<input required name="'+name+'" type="'+type+'" value="'+esc(value)+'" '+(type==='number'?'min="0" max="1000000" step="1"':'maxlength="160"')+'></label>';
const area=(name,label)=>'<label>'+label+'<textarea name="'+name+'" maxlength="20000"></textarea></label>';
const form=(action,body,label)=>'<form data-cf="'+action+'">'+body+'<button class="primary" type="submit">'+label+'</button></form>';
const options=rows=>rows.map(([k,v])=>'<option value="'+esc(k)+'">'+esc(v)+'</option>').join('');
const selectField=(name,label,rows)=>'<label>'+label+'<select name="'+name+'" required>'+options(rows)+'</select></label>';
const hidden=(name,value)=>'<input type="hidden" name="'+name+'" value="'+esc(value)+'">';
const card=html=>'<article class="campaign-card">'+html+'</article>';
const list=(rows,fn)=>rows?.length?rows.map(fn).join(''):'<p class="muted">Пока пусто.</p>';
// Per-tab navigation state; saved only after the server authorizes the campaign.
const resumeKey='avatar.openCampaign.v1';
function readResume(user){try{const v=JSON.parse(sessionStorage.getItem(resumeKey)||'null');return v?.user===user&&typeof v.id==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v.id)?v.id:null;}catch{return null;}}
function rememberCampaign(){try{if(ready()&&cid)sessionStorage.setItem(resumeKey,JSON.stringify({user:owner,id:cid}));}catch{}}
function forgetCampaign(){try{sessionStorage.removeItem(resumeKey);}catch{}}
function leave(){destroyTabletop();historyBattle=null;combatOpen=new Set(['economy','effects']);combatWatch?.();combatWatch=null;combatArchive=null;combatDraft=null;window.avatarCampaignCalculator?.close();combatArchive=null;combatDraft=null;battleAddOpen=true;battleFormDirty=false;battleOpen.clear();battleDisclosureOpen.clear();battlePlayerDraft={scope:'all',players:[]};resetNotes();exitNpcEditor();if(editor){clearTimeout(editor.timer);editor=null;window.avatarLinkedHost?.back();}publicOpen.clear();active=false;owner=null;cid=null;model=null;epoch++;busy=false;clearInterval(timer);root.hidden=true;root.innerHTML='';app.hidden=false;}
const prevNav=roleNav;roleNav=function(){prevNav();const p=profile();if(!p||roleRoot.hidden){leave();return;}if(active&&owner!==p.id)leave();const row=roleRoot.querySelector('.role-tabs');if(!row)return;
 const b=document.createElement('button');b.id='roleCampaigns';b.type='button';b.textContent='Кампании';b.setAttribute('aria-pressed',String(active));b.onclick=()=>{forgetCampaign();enter();};
 if(active){row.querySelectorAll('button').forEach(x=>x.setAttribute('aria-pressed','false'));const m=roleRoot.querySelector('.master-tabs');if(m)m.hidden=true;app.hidden=!npcContext();root.hidden=false;}row.append(b);};
const prevSwitch=switchMode;switchMode=async function(m){if(!(await closeEditor()))return;forgetCampaign();leave();return prevSwitch(m);};const prevAuth=renderAuth;renderAuth=function(){leave();return prevAuth();};
new MutationObserver(()=>{if(active&&roleRoot.hidden)leave();}).observe(roleRoot,{attributes:true,attributeFilter:['hidden']});
async function enter(resumeId=null){if(!profile()||!(await closeEditor()))return;leave();active=true;owner=profile().id;cid=resumeId;section='Отряд';roleNav();if(!ready()){root.innerHTML='<div class="panel"><h2>Кампании</h2><p>Войди в облачный аккаунт для участия в сетевой кампании. Гостевой режим не поддерживается.</p></div>';return;}root.innerHTML='<div class="panel">'+(resumeId?'Восстановление кампании…':'Загрузка кампаний…')+'</div>';load();combatWatch=cloud()?.watch?.(()=>{refreshCampaign();});timer=setInterval(refreshCampaign,6000);}
window.avatarCampaignResume={restore(){if(active||!cloud()?.ready())return;const id=readResume(profile()?.id);if(id)enter(id);},forget:forgetCampaign};
function refreshCampaign(){if(!ready())return;tabletop?.refresh();if(tabletop?.interacting())return;if(editor){refreshBattleEditor();return;}if(!busy&&!editor&&!grantBusy&&!itemContext()&&!npcContext()&&!battleContext()&&!(section==='Сражения'&&battleFormDirty)&&((section==='NPC'&&model&&!model.master)||(section==='Сражения'&&!['INPUT','TEXTAREA','SELECT'].includes(document.activeElement?.tagName))||!root.contains(document.activeElement))&&!(section==='Задания'&&model?.master&&root.querySelector('details[open]'))){load(true);cloud().syncSheets().catch(()=>{});}}
async function refreshBattleEditor(){
 const d=editor;if(!d||busy||battleFormDirty||d.writing||dirtyEditor(d)||['INPUT','TEXTAREA','SELECT'].includes(document.activeElement?.tagName)||!ready())return;
 const seq=++epoch,camp=cid;busy=true;
 try{
  const data=await cloud().call('view',{id:camp});
  if(!ready()||cid!==camp||seq!==epoch||editor!==d||d.writing||dirtyEditor(d)||['INPUT','TEXTAREA','SELECT'].includes(document.activeElement?.tagName))return;
  const member=data.members?.find(x=>x.user_id===d.user),included=section!=='Сражения'||data.battle?.units?.some(u=>u.kind==='player'&&u.user_id===d.user);
  if(!included||!member?.hero){clearTimeout(d.timer);editor=null;if($('vttHeroWindow'))$('vttHeroWindow').hidden=true;window.avatarLinkedHost?.back();tab=d.previousTab;rollText=d.previousRoll;model=data;paint();return;}
  const changed=JSON.stringify(data)!==JSON.stringify(model);
  if(JSON.stringify(member.hero)!==JSON.stringify(d.base)){d.base=cloneHero(member.hero);d.draft=editableHero(member.hero);}
  d.readonly=!!data.archived||(section==='Сражения'&&data.battle?.status!=='active');
  model=data;if(changed)paint();
 }catch{}finally{if(seq===epoch)busy=false;}
}
async function load(silent=false){if(!ready()||busy||editor)return;const seq=++epoch,requestId=cid;busy=true;try{const data=await cloud().call(cid?'view':'list',cid?{id:cid}:{});if(!ready()||seq!==epoch||cid!==requestId)return;const changed=JSON.stringify(model)!==JSON.stringify(data);model=data;if(cid)rememberCampaign();if(!silent||changed)paint();}catch(err){if(ready()&&seq===epoch&&cid&&/ACCESS_DENIED|CAMPAIGN_NOT_FOUND|NOT_MEMBER|NOT_APPROVED|FORBIDDEN/i.test(String(err?.message||err))){forgetCampaign();destroyTabletop();cid=null;model=null;busy=false;notify('Кампания недоступна. Открыт список кампаний.');await load();return;}if(ready()&&seq===epoch&&!silent){destroyTabletop();root.innerHTML='<div class="panel"><h2>Кампании</h2><p class="notice">'+esc(errorText(err))+'</p>'+btn('Обновить','refresh')+btn('Мои кампании','back')+'</div>';}}finally{if(seq===epoch)busy=false;}}
async function mutate(action,args){if(!ready()||busy)return;const seq=++epoch;busy=true;try{const result=await cloud().call(action,cid?{...args,id:cid}:args);if(!ready()||seq!==epoch)return;if(action==='create')cid=result.id;if(action==='join')cid=null;if(action==='record'&&args.kind==='notes'&&Object.hasOwn(noteDrafts,args.visibility))noteDrafts[args.visibility]={name:'',description:''};if(action==='npc_config'){npcDraft=null;npcDraftKey=null;}if(action.startsWith('battle_')||action.startsWith('combat_'))battleFormDirty=false;if(action==='combat_propose'){combatDraft=null;combatOpen.delete('proposal');combatOpen.add('journal');notify('Действие отправлено мастеру.');}if(action==='combat_roll')combatOpen.add('journal');if(action==='combat_reward'&&combatArchive){combatArchive=await cloud().call('combat_archive',{id:cid,battle_id:combatArchive.id});}if(action==='battle_update'&&args.patch?.revealed)notify('Сведения сохранены. Игроки увидят обновление.');if(action==='battle_start'||action==='battle_finish'){battleOpen.clear();battleDisclosureOpen.clear();battleAddOpen=true;}model=null;busy=false;await load();}catch(err){if(ready()&&seq===epoch){notify(errorText(err));busy=false;}}finally{if(seq===epoch)busy=false;}}
const cloneHero=x=>JSON.parse(JSON.stringify(x));
function editableHero(raw){
 const defaults=fresh();const h={...defaults,...cloneHero(raw)};
 if(!Object.hasOwn(DATA.classes,h.classId))h.classId='water';
 for(const k of ['name','nation','mainSub','secondSub','native','combat','style','conditions','age','background','appearance','bio','notes'])h[k]=typeof h[k]==='string'?h[k]:String(defaults[k]??'');
 for(const k of ['level','hp','resource','hpBonus','resBonus','speed','temp','shorts','deathOk','deathFail','gold','xp'])if(h[k]!==null||!['hp','resource'].includes(k))h[k]=Number.isFinite(Number(h[k]))?Number(h[k]):defaults[k];
 h.acOverride=h.acOverride===''?'':Number.isFinite(Number(h.acOverride))?Number(h.acOverride):'';
 h.stats=Object.fromEntries(Object.keys(attrs).map(k=>[k,Number(h.stats?.[k])||defaults.stats[k]]));
 h.skills=h.skills&&typeof h.skills==='object'&&!Array.isArray(h.skills)?h.skills:{};
 h.inventory=(Array.isArray(h.inventory)?h.inventory:[]).filter(x=>x&&typeof x==='object').map(x=>({...x,qty:clamp(x.qty,1,999)}));
 h.custom=(Array.isArray(h.custom)?h.custom:[]).filter(x=>x&&typeof x==='object');
 h.recordKind='player';return normalize(h);
}
function archetypes(h){const all=Object.values(DATA.classes).flatMap(k=>k.subs);return [h.mainSub,h.secondSub].filter(Boolean).map(id=>all.find(x=>x.id===id)?.title).filter(Boolean).join(' / ')||'Не выбран';}
function heroHtml(m,master){
 const h=m.hero;if(!h?.id)return '';
 const full=master||m.self,klass=Object.hasOwn(DATA.classes,h.classId)?h.classId:'water';
 const heading='<div class="row">'+portraitMarkup({...h,classId:klass})+'<div><h3>'+esc(h.name||'Без имени')+'</h3><p>'+esc(DATA.classes[klass].title)+' · '+esc(h.level)+' ур.</p><small>Архетип: '+esc(archetypes(h))+'</small></div></div>';
 if(!full)return '<button type="button" class="campaign-hero-summary" data-ca="vtt-public-hero" data-v="'+esc(m.user_id)+'">'+heading+'<span class="tag">Сведения</span></button>';
 let health='—';try{const d=editableHero(h);health=String(d.hp)+' / '+maxhp(d);}catch{}
 return '<button type="button" class="campaign-hero-summary" data-ca="hero" data-v="'+esc(m.user_id)+'" aria-expanded="'+String(editor?.user===m.user_id)+'">'+heading+'<span class="tag">Хиты: '+esc(health)+'</span><span class="tag">'+(editor?.user===m.user_id?'Свернуть лист ↑':'Открыть лист ↓')+'</span></button>'+(master&&section==='Отряд'&&!model.archived&&!editor?form('reward',hidden('user_id',m.user_id)+'<div class="grid">'+field('xp','Опыт','number','0')+field('gold','Монеты','number','0')+'</div>','Начислить'):'');
}
const baseSave=save,baseRender=render;
const dirtyEditor=d=>!!d&&d.version!==d.saved;
function status(text){const el=$('campaignSheetStatus');if(el)el.textContent=text;}
function markEditor(){const d=editor;if(!d||d.readonly)return false;d.version++;status('Есть несохранённые изменения');clearTimeout(d.timer);d.timer=setTimeout(()=>flushEditor(),650);return true;}
save=function(){return editor?markEditor():baseSave();};
render=function(){if(editor&&ready())return renderEditor();if(npcContext())return renderNpcEditor();if(battleContext()&&$('campaignEncounterSlot'))return W.renderCampaignEncounters();if(itemContext()&&$('campaignItemsSlot'))return W.renderCampaignItems();return baseRender();};
async function flushEditor(){
 const d=editor;if(!d||d.readonly)return true;
 clearTimeout(d.timer);
 if(d.writing)return d.writing;
 if(!dirtyEditor(d))return true;
 if(!ready()||editor!==d)return false;
 const task=(async()=>{
  while(editor===d&&dirtyEditor(d)){
   const version=d.version,replacement=cloneHero(d.draft);
   status('Сохранение…');
   try{
    const result=await cloud().call('sheet_update',{id:d.campaign,user_id:d.user,expected:d.base,replacement});
    d.base=cloneHero(result);d.saved=version;
    if(editor===d)status(dirtyEditor(d)?'Есть несохранённые изменения':'Сохранено в листе персонажа');
   }catch(err){if(editor===d)status(errorText(err));return false;}
  }
  return !dirtyEditor(d);
 })();
 d.writing=task;
 try{return await task;}finally{if(d.writing===task)d.writing=null;}
}
window.avatarCampaignEditor={hero:()=>editor&&ready()?editor.draft:null,flush:flushEditor};
window.addEventListener('beforeunload',ev=>{if(dirtyEditor(editor)){ev.preventDefault();ev.returnValue='';}});
async function closeEditor(discard=false){
 const d=editor;if(!d)return true;
 if(discard&&d.writing)await d.writing;
 if(!discard&&!(await flushEditor())){notify('Не удалось сохранить лист. Экспортируй JSON или повтори сохранение.');return false;}
 if(editor!==d)return false;
 clearTimeout(d.timer);editor=null;if($('vttHeroWindow'))$('vttHeroWindow').hidden=true;window.avatarLinkedHost?.back();
 tab=d.previousTab;rollText=d.previousRoll;app.innerHTML='';baseRender();
 if(ready()){paint();try{await cloud().syncSheets();}catch{}}return true;
}
async function openEditor(user){
 if(editor?.user===user){if(await closeEditor())load();return;}
 if(!(await closeEditor())||busy||!ready())return;
 if(npcWindowOpen&&!closeNpcWindow())return;
 const m=model?.members?.find(x=>x.user_id===user&&x.character_id&&(model.master||x.self));if(!m||(section==='Сражения'&&!model.battle?.units.some(u=>u.kind==='player'&&u.user_id===user)))return;
 const request=++epoch;busy=true;
 try{
  const raw=await cloud().call('sheet_read',{id:cid,user_id:user});
  if(!ready()||request!==epoch)return;
  editor={campaign:cid,user,base:cloneHero(raw),draft:editableHero(raw),readonly:!!model.archived||(section==='Сражения'&&model.battle?.status!=='active'),version:0,saved:0,writing:null,timer:null,previousTab:tab,previousRoll:rollText};
  tab='main';rollText='';app.innerHTML='';paint();
 }catch(err){notify(errorText(err));}finally{if(request===epoch)busy=false;}
}
function renderEditor(){
 const d=editor,slot=$('campaignEditorSlot');if(!d||!slot)return;const win=$('vttHeroWindow');if(win){win.hidden=false;win.querySelector('.vtt-float-title').textContent=d.draft.name||'Лист персонажа';}
 slot.innerHTML='<div class="section"><div class="row between"><small id="campaignSheetStatus" role="status">'+(d.readonly?'Архив · только просмотр':dirtyEditor(d)?'Есть несохранённые изменения':'Сохранено в листе персонажа')+'</small><div class="row">'+(d.readonly?'':btn('Сохранить','sheet-save')+btn('Отменить несохранённое','sheet-discard'))+btn('Свернуть','hero',d.user)+'</div></div><section id="sheet" class="panel">'+sheet(d.draft)+'</section></div>';
 const area=$('sheet');area.querySelector('button[data-action="delete"]')?.remove();bindSheet();
 if(d.readonly)area.querySelectorAll('input,textarea,select,button').forEach(el=>{if(el.matches('button[data-action="tab"],button[data-action="export"],button[data-action="print"],button[data-cp-choose]'))return;el.disabled=true;});
}
function questRecipients(players,assigned=null){
 const set=new Set(assigned||[]);
 return '<fieldset class="campaign-quest-recipients" style="border:1px solid var(--line);border-radius:8px;padding:12px;min-width:0"><legend>Кому назначить</legend><label>Получатели<select name="scope" data-quest-scope><option value="all">Весь отряд</option><option value="selected" '+(set.size?'selected':'')+'>Выбранные игроки</option><option value="private" '+(assigned!==null&&!set.size?'selected':'')+'>Только мастер (черновик)</option></select></label><div data-quest-choices '+(set.size?'':'hidden')+'>'+players.map(p=>'<label class="check"><input type="checkbox" name="assignee" value="'+esc(p.user_id)+'" '+(set.has(p.user_id)?'checked':'')+'> '+esc(p.hero?.name?p.hero.name+' · '+p.label:p.label)+'</label>').join('')+(!players.length?'<p class="muted">Пока нет подтверждённых игроков.</p>':'')+'</div></fieldset>';
}
function questPanel(m,party){
 const players=party.filter(p=>!(m.master&&p.self));
 const names=ids=>(ids||[]).map(id=>{const p=players.find(x=>x.user_id===id);return p?.hero?.name||p?.label||'Участник';}).join(', ');
 const records=m.records.filter(r=>r.kind==='quests');
 let body=m.master&&!m.archived?card('<h3>Новое задание</h3>'+form('quest_create',field('name','Название')+area('description','Описание')+questRecipients(players),'Назначить задание')):'';
 body+=list(records,r=>{
  const assignees=r.assigned_users||[];
  const info=m.master?(assignees.length?'Назначено: '+names(assignees):'Черновик · только мастер'):'Назначено вам';
  let actions='';
  if(m.master&&!m.archived){
   actions='<details><summary>Изменить получателей</summary>'+form('quest_assign',hidden('record_id',r.id)+questRecipients(players,assignees),'Сохранить получателей')+'</details>';
   if(r.status!=='done')actions+=btn('Завершить','finish',r.id);
  }
  return card('<h3>'+esc(r.name)+'</h3><p style="white-space:pre-wrap">'+esc(r.description)+'</p><small>'+esc(info)+' · '+(r.status==='done'?'Завершено':'В процессе')+'</small>'+actions);
 });
 return body;
}
const npcFields=[['name','Имя'],['portrait','Портрет'],['health','Здоровье (текущие / максимальные хиты)'],['class','Класс'],['level','Уровень'],['appearance','Внешность'],['nation','Народ'],['occupation','Род занятий / предыстория'],['location','Местоположение'],['attitude','Отношение к отряду'],['ac','Класс доспеха'],['resource','Ресурс'],['conditions','Состояния'],...Object.entries(attrs).map(([k,v])=>['stat:'+k,v])];
function exitNpcEditor(){
 if(app.parentNode!==root.parentNode)root.after(app);if($('vttNpcWindow'))$('vttNpcWindow').hidden=true;npcWindowOpen=false;
 if(npcPrevious){workspace=npcPrevious.workspace;selected=npcPrevious.selected;tab=npcPrevious.tab;rollText=npcPrevious.rollText;npcSelected=npcPrevious.npcSelected;npcPrevious=null;}
 npcDraft=null;npcDraftKey=null;npcSavedMessage='';app.hidden=active;
}
function renderNpcEditor(){
 if(!npcContext())return;
 if(!npcPrevious){npcPrevious={workspace,selected,tab,rollText,npcSelected};workspace=npcMode;selected=null;npcSelected=null;tab='main';rollText='';}
 if(workspace!==npcMode){workspace=npcMode;selected=null;tab='main';rollText='';}
 const win=$('vttNpcWindow');if(win){win.hidden=false;const slot=$('vttNpcApp');if(slot&&app.parentNode!==slot)slot.append(app);}app.hidden=false;baseRender();app.hidden=false;renderNpcDisclosure();
}
function readNpcDraft(){
 const f=$('npcDisclosureForm');if(!f||!npcDraft)return;
 // Visibility is set by the explicit publish/hide submit action, not by a separate checkbox.
 const rendered=new Set([...f.querySelectorAll('[name="npc_field"]')].map(e=>e.value));npcDraft.fields=[...npcDraft.fields.filter(k=>!rendered.has(k)),...f.querySelectorAll('[name="npc_field"]:checked')].map(e=>typeof e==='string'?e:e.value);
 npcDraft.facts=[...f.querySelectorAll('[data-npc-fact]')].map(el=>({title:el.querySelector('[name="fact_title"]').value,text:el.querySelector('[name="fact_text"]').value,visible:el.querySelector('[name="fact_visible"]').checked}));
}
function renderNpcDisclosure(reset=false){
 const slot=$('npcDisclosureSlot');if(!slot||!npcContext())return;
 const n=currentNpc();
 if(!n){slot.innerHTML='<p class="muted">Создай или выбери NPC в редакторе ниже.</p>';npcDraft=null;npcDraftKey=null;return;}
 const key=cid+':'+n.id;
 if(reset||npcDraftKey!==key||!npcDraft){const link=(model.npcs||[]).find(x=>x.npc_id===n.id);npcDraftKey=key;npcSavedMessage='';npcDraft={npc_id:n.id,visible:!!link?.visible,fields:[...(link?.fields||[])],facts:cloneHero(link?.facts||[])};}
 const d=npcDraft,saved=(model.npcs||[]).find(x=>x.npc_id===n.id),fields=npcFields.filter(([k])=>npcMode==='detailed'? !['location','attitude'].includes(k):!['class','level'].includes(k)).concat((n.npcCombatActions||[]).map(a=>['action:'+a.id,'Способность: '+a.name]));
 const facts=d.facts.map((x,i)=>'<div class="feature" data-npc-fact><div class="row between"><b>Сведение '+(i+1)+'</b>'+btn('Удалить сведение','npc-fact-remove',String(i))+'</div><label>Название<input required maxlength="160" name="fact_title" value="'+esc(x.title)+'"></label><label>Содержание<textarea name="fact_text" maxlength="20000">'+esc(x.text)+'</textarea></label><label class="check"><input type="checkbox" name="fact_visible" '+(x.visible?'checked':'')+'> Открыто игрокам</label></div>').join('');
 slot.innerHTML=card('<h3>Сведения для игроков · '+esc(n.name)+'</h3><p class="muted mini">Отметь сведения, которые должны увидеть игроки, затем нажми «Сохранить и показать игрокам». Чтобы спрятать карточку целиком, нажми «Сохранить и скрыть». Закрытые заметки и полный лист остаются у мастера.</p><p role="status" id="npcVisibilityStatus"><b>'+esc(npcSavedMessage||(saved?.visible?'Карточка открыта игрокам':'Карточка скрыта от игроков'))+'</b></p><form id="npcDisclosureForm" data-cf="npc_config" novalidate><div class="grid">'+fields.map(([k,title])=>'<label class="check"><input type="checkbox" name="npc_field" value="'+k+'" '+(d.fields.includes(k)?'checked':'')+'> '+esc(title)+'</label>').join('')+'</div><h3>Отдельные сведения</h3>'+facts+btn('+ Добавить сведение','npc-fact-add')+'<div class="row"><button type="submit" name="npc_intent" value="publish" class="primary" '+(npcSaving?'disabled':'')+'>Сохранить и показать игрокам</button><button type="submit" name="npc_intent" value="hide" '+(npcSaving?'disabled':'')+'>Сохранить и скрыть</button></div></form>');
}
async function saveNpcVisibility(f,intent){
 if(!npcContext()||busy||npcSaving||!npcDraft||!['publish','hide'].includes(intent))return;
 readNpcDraft();
 const d=cloneHero(npcDraft),camp=cid,key=npcDraftKey;
 d.visible=intent==='publish';
 // Blank draft rows must not prevent hiding an NPC. Ignore only completely empty drafts.
 d.facts=d.facts.filter(x=>x.title.trim()||x.text.trim());
 if(d.facts.some(x=>!x.title.trim())){notify('Укажи название каждого непустого сведения.');return;}
 npcSaving=true;busy=true;
 const seq=++epoch;
 const status=$('npcVisibilityStatus');if(status)status.textContent='Сохраняю на сервере…';
 f.querySelectorAll('button').forEach(b=>b.disabled=true);
 try{
  await cloud().call('npc_config',{...d,id:camp});
  const fresh=await cloud().call('view',{id:camp});
  if(!ready()||cid!==camp||seq!==epoch)return;
  const saved=fresh.npcs?.find(x=>x.npc_id===d.npc_id);
  if(!saved||saved.visible!==d.visible)throw Error('NPC_SAVE_UNCONFIRMED');
  model=fresh;
  if(npcDraftKey===key){npcDraft={npc_id:d.npc_id,visible:saved.visible,fields:[...saved.fields],facts:cloneHero(saved.facts)};npcSavedMessage=saved.visible?'Сохранено на сервере · карточка открыта игрокам':'Сохранено на сервере · карточка скрыта';}
  notify(saved.visible?'NPC открыт игрокам.':'NPC скрыт от игроков.');
 }catch(err){if(ready()&&cid===camp&&seq===epoch){npcSavedMessage='Не удалось подтвердить сохранение. Повтори операцию.';notify(errorText(err));}}
 finally{npcSaving=false;if(seq===epoch){busy=false;if(npcContext())renderNpcDisclosure();}}
}
function publicNpc(n){
 const rows=[];
 if(Object.hasOwn(n,'class'))rows.push(['Класс',DATA.classes[n.class]?.title||'Не указан']);
 if(Object.hasOwn(n,'level'))rows.push(['Уровень',n.level]);
 if(Object.hasOwn(n,'health'))rows.push(['Здоровье',n.health.hp+' / '+n.health.max+(n.health.temp?' · врем. '+n.health.temp:'')]);
 if(Object.hasOwn(n,'ac'))rows.push(['КД',n.ac]);if(Object.hasOwn(n,'resource'))rows.push(['Ресурс',n.resource.current+' / '+n.resource.max]);if(Object.hasOwn(n,'conditions'))rows.push(['Состояния',n.conditions]);for(const [k,v] of Object.entries(attrs))if(Object.hasOwn(n.stats||{},k))rows.push([v,n.stats[k]]);
 if(Object.hasOwn(n,'nation'))rows.push(['Народ',DATA.nations.find(x=>x.id===n.nation)?.title||'Не указан']);
 if(Object.hasOwn(n,'occupation'))rows.push(['Род занятий / предыстория',n.occupation]);
 if(Object.hasOwn(n,'location'))rows.push(['Местоположение',n.location]);
 if(Object.hasOwn(n,'attitude'))rows.push(['Отношение',attitudes.find(x=>x[0]===n.attitude)?.[1]||'Неизвестно']);
 const img=safePortrait(n.portrait);
 return card('<div class="row">'+(img?'<img class="portrait" src="'+esc(img)+'" alt="Портрет NPC">':'')+'<h3>'+esc(n.name||'Неизвестный NPC')+'</h3></div>'+rows.map(([k,v])=>'<p><b>'+esc(k)+':</b> '+esc(v)+'</p>').join('')+(Object.hasOwn(n,'appearance')?'<h3>Внешность</h3><p>'+esc(n.appearance)+'</p>':'')+(n.facts||[]).map(f=>'<details class="feature"><summary>'+esc(f.title)+'</summary><p>'+esc(f.text)+'</p></details>').join('')+(n.actions||[]).map(a=>'<details class="feature"><summary>'+esc(a.name)+'</summary><p>'+esc(a.text)+'</p>'+(a.dice?'<p>Урон: '+esc(a.dice)+'</p>':'')+(a.dc?'<p>СЛ '+esc(a.dc)+'</p>':'')+'</details>').join(''));
}
function npcPanel(m){
 const legacy=m.records.filter(r=>r.kind==='npcs');
 let body=m.master?(m.archived?'<p>Архив · редактирование NPC в кампании недоступно.</p>':'<p class="muted mini">Открой редактор NPC в отдельном окне.</p>'+btn('Важные NPC','vtt-npc-editor','detailed')+btn('Обычные NPC','vtt-npc-editor','simple')+list((profile()?.chars||[]).filter(n=>['detailed','simple'].includes(n.recordKind)),n=>card('<b>'+esc(n.name)+'</b>'+btn('Открыть лист','vtt-npc-sheet',n.id)))):list(m.npcs||[],n=>card('<h3>'+esc(n.name||'Неизвестный NPC')+'</h3>'+btn('Открыть сведения','vtt-public-npc',n.id)));
 if(legacy.length)body+='<h3>Ранее созданные записи NPC</h3>'+list(legacy,r=>card('<h3>'+esc(r.name)+'</h3><p>'+esc(r.description)+'</p>'+(m.master&&!m.archived?form('npc_legacy_visibility',hidden('record_id',r.id)+hidden('visibility',r.visibility==='public'?'private':'public'),r.visibility==='public'?'Скрыть запись':'Открыть запись'):'')));
 return body;
}
function notesPanel(m){
 const scope=noteScope,personal=scope==='private',title=personal?'Личная заметка':'Общая заметка';
 const notes=(m.records||[]).filter(r=>r.kind==='notes'&&r.visibility===scope&&(!personal||r.author===owner));
 const draft=noteDrafts[scope];
 const nav='<nav class="tabs" aria-label="Тип заметок">'+[['public','Общая заметка'],['private','Личная заметка']].map(([k,t])=>'<button type="button" data-ca="note-scope" data-v="'+k+'" class="'+(scope===k?'active':'')+'" aria-pressed="'+(scope===k)+'">'+t+'</button>').join('')+'</nav>';
 const explain=personal?'Доступны только тебе. Другие игроки и мастер не видят твои личные заметки.':'Доступны всем подтверждённым участникам кампании, включая мастера.';
 const create=m.archived?'':card('<h3>Создать · '+title+'</h3>'+form('record',hidden('kind','notes')+hidden('visibility',scope)+field('name','Название','text',draft.name)+'<label>Описание<textarea name="description" maxlength="20000">'+esc(draft.description)+'</textarea></label>','Добавить заметку'));
 const entries=list(notes,r=>card('<h3>'+esc(r.name)+'</h3><p>'+esc(r.description)+'</p>'));
 return nav+'<h3>'+title+'</h3><p class="muted mini">'+explain+'</p>'+create+entries;
}
const battleFields=[['name','Имя'],['portrait','Портрет'],['description','Описание'],['classId','Класс'],['level','Уровень'],['health','Здоровье'],['ac','Класс доспеха'],['resource','Ресурс'],['initiative','Инициатива'],['conditions','Состояния'],['nation','Народ'],['occupation','Род занятий / предыстория'],['location','Местоположение'],['attitude','Отношение'],...Object.entries(attrs).map(([k,v])=>['stat:'+k,v])];
function battleArgs(extra={}){const b=model?.battle,u=b.units.find(x=>x.id===extra.unit_id);return {battle_id:b.id,revision:b.revision,...(u?.npc_version?{npc_version:u.npc_version}:{}),...extra};}
function battleButton(label,action,unit=''){return btn(label,action,unit);}
function battleEnemy(u,b,m,fullWindow=false){
 const editable=m.master&&!m.archived&&b.status==='active',current=b.turn_id===u.id;
 const known=(k)=>Object.hasOwn(u,k),rows=[];
 if(known('classId')&&u.classId)rows.push(['Класс',DATA.classes[u.classId]?.title||u.classId]);
 if(known('level')&&u.level!=null)rows.push(['Уровень',u.level]);
 if(known('hp'))rows.push(['Здоровье',u.hp+' / '+u.maxHp+(u.temp?' · врем. '+u.temp:'')]);
 if(known('ac'))rows.push(['КД',u.ac]);
 if(known('resource'))rows.push(['Ресурс',u.resource+' / '+u.maxResource]);
 if(known('initiative'))rows.push(['Инициатива',u.initiative??'—']);
 if(known('conditions')&&u.conditions)rows.push(['Состояния',u.conditions]);if(known('nation')&&u.nation)rows.push(['Народ',DATA.nations.find(n=>n.id===u.nation)?.title||u.nation]);if(known('occupation')&&u.occupation)rows.push(['Род занятий',u.occupation]);if(known('location')&&u.location)rows.push(['Местоположение',u.location]);if(known('attitude')&&u.attitude)rows.push(['Отношение',attitudes.find(a=>a[0]===u.attitude)?.[1]||u.attitude]);
 for(const [k,v] of Object.entries(attrs))if(Object.hasOwn(u.stats||{},k))rows.push([v,u.stats[k]]);
 const pic=safePortrait(u.portrait),name=u.name||u.label||'Неизвестный противник';
 const actions=(u.actions||[]).map(a=>'<details class="feature"><summary>'+esc(a.name)+'</summary><p>'+esc(a.kind||'')+'</p><p>'+esc(a.text)+'</p>'+ (a.dice?'<p>Урон: '+esc(a.dice)+'</p>':'')+(a.dc?'<p>СЛ '+esc(a.dc)+'</p>':'')+(editable?'<div class="row">'+btn('Бросок атаки','battle-roll-attack',u.id+':'+a.id)+(a.dice?btn('Бросок урона','battle-roll-damage',u.id+':'+a.id):'')+btn('Удалить способность','battle-ability-remove',u.id+':'+a.id)+'</div>':'')+'</details>').join('');
 let details=rows.map(([k,v])=>'<p><b>'+esc(k)+':</b> '+esc(v)+'</p>').join('')+(u.description?'<p>'+esc(u.description)+'</p>':'')+actions+(u.facts||[]).filter(f=>m.master||f.visible!==false).map(f=>'<details class="feature"><summary>'+esc(f.title)+'</summary><p>'+esc(f.text)+'</p>'+(m.master?'<small>'+ (f.visible&&u.npc_visible?'Открыто':'Скрыто')+'</small>':'')+'</details>').join('');
 if(!details)details='<p class="muted">Пока нет известных сведений.</p>';
 if(editable){
  const numbers=[['hp','Хиты',0,9999],['maxHp','Макс. хиты',1,9999],['temp','Временные хиты',0,9999],['ac','КД',0,99],['resource','Ресурс',0,9999],['maxResource','Макс. ресурс',0,9999],['initMod','Модификатор инициативы',-30,30],['level','Уровень',1,20]];
  const nf=(k,label,lo,hi,val)=>'<label>'+esc(label)+'<input name="'+esc(k)+'" type="number" min="'+lo+'" max="'+hi+'" step="1" value="'+esc(val??'')+'"></label>';
  details+='<details class="feature"><summary>Редактировать параметры</summary>'+form('battle_update',hidden('unit_id',u.id)+hidden('revision',b.revision)+(u.npc_version?hidden('npc_version',u.npc_version):'')+'<div class="grid">'+field('name','Имя','text',u.name)+numbers.map(([k,l,lo,hi])=>nf(k,l,lo,hi,u[k])).join('')+(u.npc_linked&&u.classId?'<label>Класс<select name="classId">'+Object.entries(DATA.classes).map(([k,v])=>'<option value="'+esc(k)+'" '+(k===u.classId?'selected':'')+'>'+esc(v.title)+'</option>').join('')+'</select></label>':u.npc_linked?'':field('classId','Класс','text',u.classId||'').replace(' required',''))+field('conditions','Состояния','text',u.conditions||'').replace(' required','')+Object.entries(attrs).map(([k,v])=>nf('stat:'+k,v,1,u.npc_linked?30:40,u.stats?.[k])).join('')+'</div><label>Описание<textarea name="description">'+esc(u.description||'')+'</textarea></label><label>Заметки мастера<textarea name="notes">'+esc(u.notes||'')+'</textarea></label>','Сохранить параметры')+'</details>';
  details+=form('battle_damage',hidden('unit_id',u.id)+hidden('revision',b.revision)+selectField('mode','Действие',[['damage','Урон'],['heal','Лечение']])+field('amount','Величина','number','1'),'Применить');
  if(!b.turn_id)details+=form('battle_initiative',hidden('unit_id',u.id)+hidden('revision',b.revision)+nf('value','Инициатива',-100,100,u.initiative),'Назначить инициативу')+btn('Бросить к20','battle-roll-init',u.id);
  details+='<details class="feature"><summary>Новая способность</summary>'+form('battle_ability_add',hidden('unit_id',u.id)+hidden('revision',b.revision)+field('name','Название')+selectField('kind','Тип',[['Действие','Действие'],['Бонусное действие','Бонусное действие'],['Реакция','Реакция'],['Пассивное','Пассивное'],['Особое','Особое']])+nf('bonus','Бонус атаки',-30,30,0)+field('dice','Кости урона','text','').replace(' required','')+nf('dc','СЛ',0,40,0)+area('text','Описание'),'Добавить способность')+'</details>'+(current?'':btn('Убрать участника','battle-remove',u.id));
  if(!u.npc_linked){const candidates=(profile()?.chars||[]).filter(n=>['simple','detailed'].includes(n.recordKind)&&!b.units.some(x=>x.npc_id===n.id));if(candidates.length)details+='<details class="feature"><summary>Связать с существующим NPC</summary><p class="muted mini">Выбранный NPC станет оригиналом: его текущие параметры и видимость заменят параметры копии. Используй только для того же самого персонажа.</p>'+form('battle_link_npc',hidden('unit_id',u.id)+hidden('revision',b.revision)+selectField('npc_id','NPC из кабинета',[['','Выбери NPC'],...candidates.map(n=>[n.id,n.name])]),'Связать с NPC')+'</details>';}
 } 
 const disclosure=editable?'<div class="section"><div class="row between">'+(u.npc_linked?'<small class="muted">Связан с оригиналом NPC · '+(u.npc_visible?'карточка открыта':'карточка скрыта')+'</small>':'<small class="muted">Открыто сведений: '+(u.revealed||[]).length+'</small>')+btn(battleDisclosureOpen.has(u.id)?'Свернуть сведения':'Видимость для игроков','battle-disclose',u.id)+'</div>'+(battleDisclosureOpen.has(u.id)?'<div class="feature"><h3>Сведения для игроков</h3><p class="muted mini">'+(u.npc_linked?'Настройки синхронизируются с карточкой NPC в кампании.':'Отмеченные сведения будут доступны игрокам после сохранения.')+'</p>'+form('battle_reveal',hidden('unit_id',u.id)+hidden('revision',b.revision)+(u.npc_version?hidden('npc_version',u.npc_version):'')+'<div class="grid">'+battleFields.filter(([k])=>u.npc_linked||!['nation','occupation','location','attitude'].includes(k)).concat((u.actions||[]).map(a=>['action:'+a.id,'Способность: '+a.name])).map(([k,v])=>'<label class="check"><input type="checkbox" name="reveal" value="'+esc(k)+'" '+((u.revealed||[]).includes(k)?'checked':'')+'> '+esc(v)+'</label>').join('')+'</div>'+(u.npc_linked&&u.facts?.length?'<h3>Отдельные сведения NPC</h3><div class="grid">'+u.facts.map((f,i)=>'<label class="check"><input type="checkbox" name="reveal_fact" value="'+i+'" '+(u.npc_visible&&f.visible?'checked':'')+'> '+esc(f.title)+'</label>').join('')+'</div>':'')+(u.npc_linked?hidden('fact_count',(u.facts||[]).length):'') ,'Сохранить видимость')+'</div>':'')+'</div>':'';

 if(!fullWindow)return card('<div class="campaign-hero-summary"><div class="row">'+(pic?'<img class="portrait" src="'+esc(pic)+'" alt="">':'')+'<div><h3>'+esc(name)+'</h3><small>'+esc(u.side==='ally'?'Союзник':'Противник')+(current?' · Текущий ход':'')+'</small></div></div>'+(known('hp')?'<span class="tag">Хиты: '+esc(u.hp)+' / '+esc(u.maxHp)+'</span>':'')+'</div>'+btn('Открыть лист','vtt-enemy',u.id));
 return card('<details data-battle-unit="'+esc(u.id)+'" '+(battleOpen.has(u.id)?'open':'')+'><summary class="campaign-hero-summary '+(current?'w-turn':'')+'"><div class="row">'+(pic?'<img class="portrait" src="'+esc(pic)+'" alt="">':'')+'<div><h3>'+esc(name)+'</h3><small>'+esc(({enemy:'Противник',ally:'Союзник',neutral:'Нейтральный'})[u.side]||'Участник')+(current?' · Текущий ход':'')+'</small></div></div>'+(known('hp')?'<span class="tag">Хиты: '+esc(u.hp)+' / '+esc(u.maxHp)+'</span>':'')+(known('initiative')&&u.initiative!=null?'<span class="tag">Иниц. '+esc(u.initiative)+'</span>':'')+'</summary><div class="section">'+details+'</div></details>'+disclosure);
}

const combatLabels={roll:'Бросок',proposal:'Действие',reward:'Награда',pending:'Ожидает',approved:'Подтверждено',rejected:'Отклонено',expired:'Истекло',undone:'Отменено'};
const combatRequest=()=>crypto.randomUUID();
function combatUnitLabel(u,m){if(!u)return 'Участник';if(u.kind==='player')return m.members.find(p=>p.user_id===u.user_id)?.hero?.name||'Игрок';return u.name||u.label||'Противник';}
function combatNum(name,label,value,min=0,max=9999){return '<label>'+esc(label)+'<input type="number" required name="'+name+'" value="'+esc(value)+'" min="'+min+'" max="'+max+'" step="1"></label>';}
function combatText(name,label,value='',placeholder=''){return '<label>'+esc(label)+'<input name="'+name+'" value="'+esc(value)+'" maxlength="160" placeholder="'+esc(placeholder)+'"></label>';}
function combatEvents(events,b,m,interactive=false){
 return list(events||[],e=>{
  const p=e.payload||{},actor=b?.units?.find(u=>u.id===e.unit_id),target=b?.units?.find(u=>u.id===e.target_id);
  const dice=x=>x?esc(x.dice)+': '+esc((x.rolls||[]).join(' + '))+' → <b>'+esc(x.total)+'</b>':'';
  let body='<div class="row between"><b>'+esc(combatLabels[e.kind]||e.kind)+(p.name?' · '+esc(p.name):'')+'</b><small>'+esc(combatLabels[e.status]||e.status)+'</small></div><small>Раунд '+esc(e.round)+(e.hidden?' · Скрыто':'')+'</small>';
  if(actor)body+='<p>'+esc(combatUnitLabel(actor,m))+(target?' → '+esc(combatUnitLabel(target,m)):'')+'</p>';
  if(e.kind==='roll')body+='<p>'+(p.label?esc(p.label)+' · ':'')+dice(p)+'</p>';
  if(e.kind==='proposal'&&Object.hasOwn(p,'cost'))body+='<p>Ресурс: '+esc(p.cost)+(p.recovery?' · Восстановление: '+esc(p.recovery):'')+' · '+esc(({damage:'Урон',heal:'Лечение',effect:'Эффект',none:'Без воздействия'})[p.effect])+' · '+esc(p.amount)+(p.condition?' · '+esc(p.condition)+' ('+esc(p.duration)+' р.)':'')+'</p>'+(p.attack?'<p>Атака: '+dice(p.attack)+'</p>':'')+(p.effect_roll?'<p>Воздействие: '+dice(p.effect_roll)+'</p>':'')+(m.master&&p.private_result?'<small>Применено: '+esc(p.private_result.amount)+'</small>':'');
  if(e.kind==='reward'&&m.master)body+='<p>Опыт: '+esc(p.xp)+' · монеты: '+esc(p.gold)+(p.item_id?' · предмет выдан':'')+'</p>';
  if(interactive&&m.master&&e.status==='pending')body+=form('battle_auto_approve',hidden('event_id',e.id)+hidden('revision',b.revision)+combatNum('amount','Итоговое значение',p.amount||0)+selectField('outcome','Результат',[['auto','По броску и КД'],['hit','Применить вручную'],['miss','Промах / без эффекта']])+(p.effect==='effect'?'<label class="check"><input type="checkbox" name="public_effect"> Показать состояние игрокам</label>':''),'Подтвердить')+btn('Отклонить','combat-reject',e.id);
  if(interactive&&m.master&&e.status==='approved'&&e.kind==='proposal'&&Number(e.applied_revision)===Number(b.revision))body+=btn('Отменить это действие','combat-undo',e.id);
  return card(body);
 });
}

function historyPanel(m){
 const entries=m.history||[];
 let html=list(entries,r=>{
  const date=new Date(r.created_at),when=Number.isNaN(date.getTime())?'':date.toLocaleString('ru');
  if(r.kind!=='battle')return card('<small>'+esc(when)+'</small><p>'+esc(r.message)+'</p>');
  const finished=r.battle_status==='finished';
  return card('<div class="row between"><small>'+esc(when)+(r.event==='legacy_finished'?' · дата создания':'')+'</small><span class="tag">Сражение · '+(finished?'Завершено':'Активно')+'</span></div><p><b>'+esc(r.message)+'</b></p>'+(r.round!=null?'<p class="muted mini">Раундов: '+esc(r.round)+'</p>':'')+btn(finished?'Открыть журнал боя':'Перейти к сражению',finished?'history-battle-open':'history-battle-active',r.battle_id));
 });
 if(historyBattle&&historyBattle.campaign===cid){
  const a=historyBattle.data;
  html=card('<div class="row between"><h3>'+esc(a.name)+'</h3>'+btn('Закрыть','history-battle-close')+'</div><p class="muted mini">Завершённое сражение · раундов: '+esc(a.round)+'</p><h3>Сетевой журнал</h3>'+combatEvents(a.events,null,m)+(m.master&&a.log?.length?'<details><summary>Журнал мастера</summary>'+a.log.map(x=>'<p>'+esc(x)+'</p>').join('')+'</details>':'')) + html;
 }
 return html;
}
function combatArchivePanel(m){
 const archive=m.combat?.archive||[];let html='<h3>Архив сражений</h3>'+list(archive,a=>card('<div class="row between"><div><b>'+esc(a.name)+'</b><p class="muted mini">'+esc(a.location||'')+' · '+esc(a.round)+' раундов</p></div>'+btn('Открыть','combat-archive',a.id)+'</div>'));
 if(combatArchive&&archive.some(a=>a.id===combatArchive.id)){
  const a=combatArchive;html+=card('<div class="row between"><h3>'+esc(a.name)+'</h3>'+btn('Закрыть','combat-archive-close')+'</div>'+combatEvents(a.events,null,m)+(m.master&&a.log?.length?'<details><summary>Журнал мастера</summary>'+a.log.map(x=>'<p>'+esc(x)+'</p>').join('')+'</details>':''));
  if(m.master&&!m.archived&&a.participants?.length){const items=(profile()?.chars||[]).filter(x=>x.recordKind==='items');html+=card('<h3>Награды за сражение</h3><p class="muted mini">Выбери участника. Награды сразу сохраняются в его листе.</p>'+form('battle_auto_reward',hidden('battle_id',a.id)+hidden('request_id',combatRequest())+selectField('user_id','Получатель',a.participants.map(p=>[p.user_id,p.name]))+combatNum('xp','Опыт',0,0,1000000)+combatNum('gold','Монеты',0,0,1000000)+selectField('item_id','Предмет (необязательно)',[['','Без предмета'],...items.map(i=>[i.id,i.name])]).replace(' required','')+combatNum('quantity','Количество предметов',1,1,999),'Выдать награду'));}
 }
 return html;
}
function combatPanel(m,b){
 const data=m.combat;if(!data||data.battle_id!==b.id)return '';
 const own=b.units.find(u=>u.kind==='player'&&m.members.some(p=>p.self&&p.user_id===u.user_id)),actors=m.master?b.units:own?[own]:[],targets=b.units,active=!m.archived&&b.status==='active';
 const labels=units=>units.map(u=>[u.id,combatUnitLabel(u,m)]),d=combatDraft?.battle===b.id?combatDraft:null;
 const selected=(name,label,rows,value)=>'<label>'+esc(label)+'<select name="'+name+'">'+rows.map(([k,l])=>'<option value="'+esc(k)+'" '+(k===value?'selected':'')+'>'+esc(l)+'</option>').join('')+'</select></label>';
 const actorDefault=d?.unit_id|| (m.master?b.turn_id:own?.id)||actors[0]?.id;
 let html='<h3>Боевые действия · 1.4</h3>';
 if(active&&actors.length){
  html+=card('<details data-combat-panel="roll" '+(combatOpen.has('roll')?'open':'')+'><summary><b>Сетевой бросок костей</b></summary>'+form('battle_auto_roll',hidden('request_id',combatRequest())+selected('unit_id','Кто бросает',labels(actors),actorDefault)+combatText('dice','Кости','1d20','2d6+3')+(m.master?'<label class="check"><input type="checkbox" name="hidden" checked> Скрытый бросок мастера</label>':''),'Бросить')+'</details>');
  if(b.turn_id&&!b.paused)html+=card('<details data-combat-proposal data-combat-panel="proposal" '+(d||combatOpen.has('proposal')?'open':'')+'><summary><b>+ Предложить боевое действие</b></summary><p class="muted mini">Ресурс и эффект применяются только после подтверждения мастером. Укажи формулу костей или фиксированное значение.</p>'+form('battle_auto_propose',hidden('request_id',d?.request_id||combatRequest())+(d?.calc?hidden('unit_id',d.unit_id)+'<p><b>Исполнитель:</b> '+esc(combatUnitLabel(actors.find(u=>u.id===d.unit_id),m))+'</p>':selected('unit_id','Исполнитель',labels(actors),actorDefault))+selected('target_id','Цель',[['','Без цели'],...labels(targets)],d?.target_id||'')+combatText('name','Способность / действие',d?.name||'')+selected('slot','Тип действия',[['action','Основное'],['bonus','Бонусное'],['reaction','Реакция'],['move','Перемещение'],['free','Свободное']],d?.slot||'action')+selected('effect','Воздействие',[['damage','Урон'],['heal','Лечение'],['effect','Состояние'],['none','Без воздействия']],d?.effect||'damage')+(d?.calc?hidden('cost',d.cost)+'<p>Расход основного ресурса: '+esc(d.cost)+(d.calc.recovery?' · Восстановление: '+esc(d.calc.recovery):'')+'</p>':combatNum('cost','Расход ресурса',d?.cost||0))+combatText('attack_dice','Бросок атаки',d?.attack_dice||'','1d20+5 или пусто')+combatText('effect_dice','Кости урона / лечения',d?.effect_dice||'','2d8+3 или пусто')+(d?.notes?'<p class="muted mini">'+esc(d.notes)+'</p>':'')+combatNum('amount','Фиксированное значение',d?.amount||0)+combatNum('move','Перемещение, футов',0,0,300)+combatText('condition','Состояние','')+combatNum('duration','Длительность, раундов',1,1,100)+(m.master?'<label class="check"><input type="checkbox" name="hidden" checked> Скрытое действие</label><label class="check"><input type="checkbox" name="public_effect"> Показать состояние игрокам</label>':''),'Отправить на подтверждение')+'</details>');
 }
 const econ=data.economy||{};html+=card('<details data-combat-panel="economy" '+(combatOpen.has('economy')?'open':'')+'><summary><b>Экономика действий</b></summary>'+list(actors,u=>{const e=econ[u.id]||{};return '<p><b>'+esc(combatUnitLabel(u,m))+'</b> · действие '+(e.action?'✓':'—')+' · бонус '+(e.bonus?'✓':'—')+' · реакция '+(e.reaction?'✓':'—')+' · движение '+esc(e.move||0)+' фт.</p>';})+'</details>');
 html+=card('<details data-combat-panel="effects" '+(combatOpen.has('effects')?'open':'')+'><summary><b>Активные эффекты · '+(data.effects||[]).length+'</b></summary>'+list(data.effects||[],e=>'<div class="row between"><span>'+esc(combatUnitLabel(targets.find(u=>u.id===e.unit_id),m))+' · '+esc(e.name)+' · до раунда '+esc(e.until_round)+'</span>'+(m.master&&active?btn('Снять','combat-remove-effect',e.id):'')+'</div>')+'</details>');
 if(m.master){const pending=(data.events||[]).filter(e=>e.status==='pending');html+=card('<details data-combat-panel="pending" '+(pending.length||combatOpen.has('pending')?'open':'')+'><summary><b>Подтверждение действий · '+pending.length+'</b></summary>'+combatEvents(pending,b,m,active)+'</details>');}
 html+=card('<details data-combat-panel="journal" '+(combatOpen.has('journal')?'open':'')+'><summary><b>Сетевой журнал · '+(data.events||[]).length+'</b></summary>'+combatEvents((data.events||[]).filter(e=>!m.master||e.status!=='pending'),b,m,active)+'</details>');
 return html;
}
function submitCombat(f,args){
 const action=f.dataset.cf.replace('battle_auto_','combat_'),b=model?.battle;
 if(action==='combat_reward')return mutate(action,{battle_id:args.battle_id,request_id:args.request_id,user_id:args.user_id,xp:Number(args.xp),gold:Number(args.gold),item_id:args.item_id,quantity:Number(args.quantity)});
 if(!b||b.status!=='active')return;
 const payload={battle_id:b.id,revision:args.revision==null?b.revision:Number(args.revision),...args};
 for(const k of ['cost','amount','move','duration','revision'])if(payload[k]!==undefined)payload[k]=Number(payload[k]);
 payload.hidden=args.hidden==='on';payload.public_effect=args.public_effect==='on';
 if(action==='combat_propose'&&payload.effect!=='none'&&!payload.target_id)return notify('Выбери цель.');if(action==='combat_propose'&&combatDraft?.request_id===payload.request_id&&combatDraft.calc){if(payload.unit_id!==combatDraft.unit_id)return notify('Расчёт относится к другому персонажу.');payload.calc=combatDraft.calc;payload.cost=combatDraft.cost;}
 if(action==='combat_roll'&&!payload.dice?.trim())return notify('Укажи формулу костей.');
 return mutate(action,payload);
}
window.avatarCampaignCombat={
 context(){const b=model?.battle;if(!ready()||section!=='Сражения'||model.archived||b?.status!=='active'||!b.turn_id)return null;const unit=editor?b.units.find(u=>u.kind==='player'&&u.user_id===editor.user):model.master?b.units.find(u=>u.id===b.turn_id):b.units.find(u=>u.kind==='player'&&u.user_id===owner);return {battle:b.id,unit:unit?.id||null,linked:!!editor,paused:!!b.paused};},
 async roll(dice,label=''){const context=this.context();if(!context?.unit||!context.linked||busy)throw Error('Бой обновляется. Повтори бросок.');if(!(await flushEditor()))throw Error('Не удалось сохранить лист.');const res=await cloud().call('combat_roll',{id:cid,battle_id:context.battle,unit_id:context.unit,request_id:combatRequest(),dice,label,hidden:model.master&&confirm('Скрыть бросок от игроков?')});if(!res?.roll)throw Error('Не удалось получить бросок');refreshCampaign();return res.roll;},
 draft(info){const context=this.context();if(!context?.unit||context.paused||busy|| (info.calc&&!context.linked))return false;combatDraft={...info,battle:context.battle,unit_id:context.unit,request_id:combatRequest()};const show=()=>{if(!ready()||model?.battle?.id!==context.battle)return;paint();combatOpen.add('proposal');root.querySelector('[data-combat-proposal]')?.scrollIntoView({block:'center',behavior:'smooth'});notify('Расчёт перенесён. Выбери цель и отправь мастеру.');};if(editor){closeEditor().then(ok=>{if(ok)show();else combatDraft=null;});}else show();return true;}
};
function battlePanel(m,party){
 const b=m.battle,available=party.filter(p=>!p.self&&p.hero?.id&&p.character_id);
 if(!b||b.status==='finished'){
  const previous=b?'<p class="muted">Последнее сражение завершено: '+esc(b.name)+'</p>':'';
  if(!m.master||m.archived)return previous+'<p class="muted">Сейчас нет активного сражения для тебя.</p>';
  return previous+card('<h3>Подготовка сражения</h3><p>Создай новую боевую встречу или выбери сохранённую ниже. Участники-игроки подключаются из отряда, не копируются из шаблона.</p><p id="campaignBattleTemplateStatus" role="status">Выбери встречу.</p>'+form('battle_start', '<label>Участники<select name="scope" data-battle-scope><option value="all" '+(battlePlayerDraft.scope==='all'?'selected':'')+'>Весь отряд</option><option value="selected" '+(battlePlayerDraft.scope==='selected'?'selected':'')+'>Выбранные игроки</option></select></label><div data-battle-choices '+(battlePlayerDraft.scope==='selected'?'':'hidden')+'>'+available.map(p=>'<label class="check"><input type="checkbox" name="player" value="'+esc(p.user_id)+'" '+(battlePlayerDraft.players.includes(p.user_id)?'checked':'')+'> '+esc(p.hero.name||p.label)+'</label>').join('')+'</div>'+(!available.length?'<p class="muted">Нет игроков с привязанными персонажами.</p>':''),'Создать сетевое сражение'))+'<div id="campaignEncounterSlot"></div>';
 }
 const live=!m.archived&&b.status==='active',self=b.units.find(u=>u.kind==='player'&&party.some(p=>p.self&&p.user_id===u.user_id)),turn=b.units.find(u=>u.id===b.turn_id);
 const current=turn?(turn.kind==='player'?party.find(p=>p.user_id===turn.user_id)?.hero?.name||'Игрок':turn.name||turn.label||'Противник'):'Инициатива ещё не определена';
 let controls='';
 if(live&&m.master)controls='<div class="row">'+(!b.turn_id?btn('Бросить инициативу всем','battle-init-all')+btn('Начать первый ход','battle-begin'):(b.paused?'':btn('Следующий ход','battle-next'))+btn(b.paused?'Продолжить бой':'Пауза','battle-pause'))+btn('Сбросить инициативу','battle-reset')+btn('Завершить сражение','battle-finish')+'</div>';
 if(live&&!m.master&&self){if(!b.turn_id)controls+=btn('Бросить свою инициативу','battle-roll-init',self.id);else if(b.turn_id===self.id&&!b.paused)controls+=btn('Завершить свой ход','battle-end-turn');}
 if(live){controls+=btn('Состояния на карте','battle-fx-all')+'<div style="width:100%" id="fxTurnList"></div>';if(m.master&&b.canBack&&!b.paused)controls+=btn('Вернуть предыдущий ход','battle-back')}
 let body=card('<h3>'+esc(b.name)+'</h3><p>'+esc(b.location||'')+'</p><div class="row between"><b>Раунд '+esc(b.round)+'</b><span class="tag">'+(b.paused?'Пауза · ':'')+'Ход: '+esc(current)+'</span></div>'+controls)+combatPanel(m,b);
 if(live&&m.master){
  const src=W.battleSources(),beasts=cpBook.filter(p=>cpSpecies(p.id));
  const sides=[['enemy','Противник'],['ally','Союзник'],['neutral','Нейтральный']];
  const number=(key,label,value,min,max)=>'<label>'+esc(label)+'<input required type="number" name="'+key+'" value="'+value+'" min="'+min+'" max="'+max+'" step="1"></label>';
  body+=card('<details data-battle-add '+(battleAddOpen?'open':'')+'><summary><b>+ Добавить врага / подкрепление</b></summary><p class="muted mini">Добавление не сбрасывает текущий ход или раунд. После начала ходов инициатива нового участника определяется автоматически. Сведения скрыты до раскрытия мастером.</p><div class="grid"><div class="feature"><h3>Из заготовок</h3>'+form('battle_add_source','<label>Поиск NPC и существ<input type="search" data-battle-source-search placeholder="Название…"></label><label>Источник<select name="source" data-battle-source required>'+options([['','Выбери заготовку'],...src.map(x=>[x.id,x.label])])+'</select></label>'+selectField('side','Сторона',sides),'Добавить выбранного')+'</div><div class="feature"><h3>Из бестиария</h3>'+form('battle_add_beast','<label>Поиск в бестиарии<input type="search" data-battle-beast-search></label><label>Существо<select name="species" data-battle-beast>'+options(beasts.map(p=>[p.id,p.title]))+'</select></label><label>Вариант<select name="variant" data-battle-variant>'+options((cpSpecies(beasts[0]?.id)?.profiles||[]).map((p,i)=>[i,p.name]))+'</select></label>'+number('level','Уровень',1,1,10)+selectField('side','Сторона',sides),'Добавить из бестиария')+'</div></div><details class="feature"><summary>Создать нового противника вручную</summary>'+form('battle_add_custom',field('name','Имя / название')+'<div class="grid">'+number('maxHp','Максимум хитов',10,1,9999)+number('ac','Класс доспеха',10,0,99)+number('initMod','Модификатор инициативы',0,-30,30)+number('maxResource','Максимум ресурса',0,0,9999)+'</div>'+selectField('side','Сторона',sides)+area('description','Описание'),'Создать и добавить в бой')+'</details></details>');
 }
 body+='<h3>Порядок инициативы</h3>'+list(b.units,u=>{
  if(u.kind!=='player')return battleEnemy(u,b,m);
  const p=party.find(x=>x.user_id===u.user_id);if(!p?.hero)return '';
  const init=live&&!b.turn_id&&(m.master||p.self)?btn('Бросить инициативу','battle-roll-init',u.id)+(m.master?form('battle_initiative',hidden('unit_id',u.id)+hidden('revision',b.revision)+'<label>Инициатива<input name="value" type="number" min="-100" max="100" required value="'+esc(u.initiative??'')+'"></label>','Назначить'):''):'';
  return card('<div class="row between"><small>Игрок · Иниц. '+esc(u.initiative??'—')+'</small>'+(b.turn_id===u.id?'<span class="tag">Текущий ход</span>':'')+'</div>'+heroHtml(p,m.master)+init+(live&&(m.master||p.self)?btn('Боевой калькулятор','combat-linked',p.user_id):''));
 });
 if(m.master&&b.log?.length)body+=card('<details><summary>Журнал боя</summary><div class="w-log">'+b.log.map(t=>'<div>'+esc(t)+'</div>').join('')+'</div></details>');
 return body;
}
function submitBattle(f,args,fd){
 const action=f.dataset.cf;if(action.startsWith('battle_auto_'))return submitCombat(f,args);
 if(action==='battle_start'){const t=W.selectedEncounter();if(!t)return notify('Выбери или создай боевую встречу.');const players=fd.getAll('player');if(args.scope==='selected'&&!players.length)return notify('Выбери игроков.');return mutate(action,{template_id:t.id,scope:args.scope,players});}
 const b=model?.battle;if(!b||b.status!=='active')return;
 const base=battleArgs({unit_id:args.unit_id,revision:args.revision==null?b.revision:Number(args.revision),...(args.npc_version?{npc_version:args.npc_version}:{})});
 if(action==='battle_update'){const patch={};const stats={};for(const [k,v] of Object.entries(args)){if(['unit_id','revision','npc_version'].includes(k))continue;if(k.startsWith('stat:')){if(v!=='')stats[k.slice(5)]=Number(v);}else if(['hp','maxHp','temp','ac','resource','maxResource','initMod','level'].includes(k)){if(v!=='')patch[k]=Number(v);}else patch[k]=v;}patch.stats=stats;return mutate(action,{...base,patch});}
 if(action==='battle_ability_add')return mutate(action,{...base,ability:{name:args.name,kind:args.kind,text:args.text,bonus:Number(args.bonus),dice:args.dice,dc:Number(args.dc)}});
 if(action==='battle_link_npc'){if(!args.npc_id)return notify('Выбери NPC.');if(!confirm('Связать с оригинальным NPC? Текущие параметры оригинала будут использованы в бою.'))return;return mutate(action,{...base,npc_id:args.npc_id});}
 if(action==='battle_reveal'){const patch={revealed:fd.getAll('reveal')};if(args.fact_count!=null){const selected=new Set(fd.getAll('reveal_fact'));patch.factVisibility=Array.from({length:Math.min(100,Number(args.fact_count)||0)},(_,i)=>selected.has(String(i)));}return mutate('battle_update',{...base,patch});}
 if(action==='battle_damage')return mutate(action,{...base,mode:args.mode,amount:Number(args.amount)});
 if(action==='battle_initiative'){if(args.value==='')return notify('Укажи инициативу.');return mutate(action,{...base,value:Number(args.value)});}
 if(action==='battle_add_beast'){const u=W.battleBeast(args.species,Number(args.variant),Number(args.level));if(!u)return notify('Выбери существо.');return mutate('battle_add',battleArgs({unit:{...u,side:args.side}}));}
 if(action==='battle_add_custom'){const n=Number(args.maxHp),r=Number(args.maxResource);if(!args.name?.trim()||!Number.isInteger(n)||n<1||n>9999||!Number.isInteger(r)||r<0||r>9999)return notify('Проверь параметры нового противника.');return mutate('battle_add',battleArgs({unit:{name:args.name.trim(),side:args.side,maxHp:n,hp:n,ac:Number(args.ac),initMod:Number(args.initMod),maxResource:r,resource:r,description:args.description,stats:{str:10,dex:10,con:10,int:10,wis:10,cha:10}}}));}
 if(action==='battle_add_source'){const u=W.battleSources().find(x=>x.id===args.source)?.make();if(!u)return notify('Источник недоступен.');return mutate('battle_add',battleArgs({unit:{...u,side:args.side}}));}
}

function dragWindow(win){
 const bar=win.querySelector('.vtt-float-bar');let drag=null;const fit=()=>{win.style.left=Math.max(0,Math.min(innerWidth-win.offsetWidth,win.offsetLeft))+'px';win.style.top=Math.max(0,Math.min(innerHeight-win.offsetHeight,win.offsetTop))+'px';};
 bar.addEventListener('pointerdown',e=>{if(e.button!==0||e.target.closest('button'))return;drag={id:e.pointerId,x:e.clientX-win.offsetLeft,y:e.clientY-win.offsetTop};bar.setPointerCapture(e.pointerId);e.preventDefault();});
 bar.addEventListener('pointermove',e=>{if(drag?.id!==e.pointerId)return;win.style.left=(e.clientX-drag.x)+'px';win.style.top=(e.clientY-drag.y)+'px';fit();});
 const end=e=>{if(drag?.id===e.pointerId)drag=null;};for(const event of ['pointerup','pointercancel','lostpointercapture'])bar.addEventListener(event,end);
 win.addEventListener('pointerdown',()=>{for(const p of root.querySelectorAll('.vtt-float'))p.style.zIndex='100';win.style.zIndex='110';});
 const ro=new ResizeObserver(()=>{if(!win.hidden)fit();});ro.observe(win);win._disposeVtt=()=>ro.disconnect();
}
function floatHtml(id,title,close,content){return '<section class="vtt-float" id="'+id+'" hidden><div class="vtt-float-bar"><b class="vtt-float-title">'+title+'</b>'+btn('Закрыть',close)+'</div><div class="vtt-float-body">'+content+'</div></section>';}
function destroyTabletop(){root.classList.remove('vtt-preview-mode');
 if(!tabletopId&&!root.classList.contains('vtt-workspace'))return;
 tabletop?.dispose();tabletop=null;tabletopId=null;inspectUnit=inspectNpc=inspectHero=null;descriptionOpen=false;exitNpcEditor();
 for(const w of root.querySelectorAll('.vtt-float'))w._disposeVtt?.();
 root.classList.remove('vtt-workspace');document.body.classList.remove('vtt-active');root.replaceChildren();
}
function closeNpcWindow(){if(npcSaving)return false;if(npcDraft&& !confirm('Закрыть редактор NPC? Несохранённые настройки видимости будут сброшены.'))return false;exitNpcEditor();return true;}
function openNpcWindow(mode,id=null){if(!model?.master||model.archived)return;section='NPC';npcWindowOpen=true;npcMode=mode;paint();if(id){if(mode==='simple')npcSelected=id;else selected=id;renderNpcEditor();}}
function inspectRender(){
 const win=$('vttInspectWindow');if(!win)return;let content='',title='';
 if(inspectUnit){const u=model?.battle?.units?.find(x=>x.id===inspectUnit&&x.kind!=='player');if(u){title=u.name||u.label||'Противник';battleOpen.add(u.id);content=battleEnemy(u,model.battle,model,true);}}
 else if(inspectNpc){const n=model?.npcs?.find(x=>x.id===inspectNpc);if(n&&!model.master){title=n.name||'NPC';content=publicNpc(n);}}
 else if(inspectHero){const p=model?.members?.find(x=>x.user_id===inspectHero);if(p?.hero){const h=p.hero;title=h.name||'Персонаж';content=card('<div class="row">'+portraitMarkup({...h,classId:DATA.classes[h.classId]?h.classId:'water'})+'<div><h3>'+esc(h.name)+'</h3><p>'+esc(DATA.classes[h.classId]?.title||'')+' · '+esc(h.level)+' ур.</p><p>'+esc(archetypes(h))+'</p></div></div><h3>Внешность</h3><p>'+esc(h.appearance||'Не описана')+'</p>');}}
 win.hidden=!content;if(content){win.querySelector('.vtt-float-title').textContent=title;win.querySelector('.vtt-float-body').innerHTML=content;}
}
function setupTabletop(m){
 if(tabletopId===cid)return;
 destroyTabletop();tabletopId=cid;document.body.classList.add('vtt-active');root.classList.add('vtt-workspace');
 root.innerHTML='<aside class="vtt-left"><button data-ca="vtt-return"><span class="vtt-symbol">←</span>Кабинет</button><button data-ca="campaign-calculator"><span class="vtt-symbol">∑</span>Калькулятор</button><button data-ca="vtt-sheets"><span class="vtt-symbol">▤</span>Листы</button><button data-ca="vtt-draw"><span class="vtt-symbol">✎</span>Рисование</button><button data-ca="vtt-measure"><span class="vtt-symbol">↔</span>Линейка</button>'+(m.master?'<button data-ca="vtt-scenes"><span class="vtt-symbol">▧</span>Карты</button>':'')+'<button data-ca="vtt-layers"><span class="vtt-symbol">▱</span>Слои</button>'+(m.master?'<button data-ca="vtt-fog"><span class="vtt-symbol">◐</span>Туман</button><button data-ca="vtt-walls"><span class="vtt-symbol">▥</span>Стены</button><button data-ca="vtt-lights"><span class="vtt-symbol">☼</span>Свет</button><button data-ca="vtt-vision"><span class="vtt-symbol">◉</span>Зрение</button>':'')+'<button data-ca="vtt-pins"><span class="vtt-symbol">◆</span>Метки</button><button data-ca="vtt-objects" id="openObjects18" aria-expanded="false" aria-controls="objectsDrawer18"><span class="vtt-symbol">◇</span>Объекты</button><div class="vtt-spacer"></div><button data-ca="refresh"><span class="vtt-symbol">↻</span>Обновить</button></aside><aside id="objectsDrawer18" aria-label="Объекты" hidden><div class="row between"><strong>Объекты</strong><button type="button" data-ca="vtt-objects" id="hideObjects18" aria-label="Закрыть объекты">×</button></div><div id="objects18"></div></aside><section id="mapFrame18"><div id="track18" hidden></div><div id="vttMapHost" class="vtt-map-host"></div></section><aside class="vtt-right"><div id="vttHeading" class="vtt-campaign-heading"></div><button type="button" data-ca="vtt-chat" id="openChat18" aria-expanded="false" aria-controls="drawer18">✉　Чат <span id="count18chat"></span></button><section id="drawer18" aria-label="Чат кампании" hidden></section><nav id="vttNav" class="vtt-nav"></nav><div id="vttSection" class="vtt-section"></div></aside>'+floatHtml('vttHeroWindow','Лист персонажа','vtt-close-hero','<div id="campaignEditorSlot"></div>')+floatHtml('vttNpcWindow','Редактор NPC','vtt-close-npc','<div class="tabs">'+btn('Важные NPC','npc-mode','detailed')+btn('Обычные NPC','npc-mode','simple')+'</div><div id="npcDisclosureSlot"></div><div id="vttNpcApp"></div>')+floatHtml('vttInspectWindow','Сведения','vtt-close-inspect','')+floatHtml('vttRulesWindow','Правила кампании','vtt-close-rules','<div id="campaignRulesContent"></div>');
 for(const w of root.querySelectorAll('.vtt-float'))dragWindow(w);
 const mapId=cid;
 tabletop=window.AvatarTableMap.mount($('vttMapHost'),{chatSlot:()=>$('drawer18'),badge:()=>$('count18chat'),chatButton:()=>$('openChat18'),objectSlot:()=>$('objects18'),objectDrawer:()=>$('objectsDrawer18'),objectButton:()=>$('openObjects18'),fxSlot:()=>$('fxTurnList'),call:async(action,args)=>{if(!ready()||cid!==mapId)throw Error('Кампания закрыта');return cloud().call(action,{...args,id:mapId});},master:()=>!!model?.master,archived:()=>!!model?.archived,previewPlayers:()=>model?.master?(model.members||[]).filter(p=>p.status==='approved'&&!p.self&&p.user_id).map(p=>({id:p.user_id,name:p.hero?.name||p.label||'Игрок'})):[],beforePreview:async()=>{if(busy||!ready()||cid!==mapId)return false;if(battleFormDirty&&!confirm('Закрыть параметры боя без сохранения?'))return false;if(editor&&!(await closeEditor()))return false;if(npcWindowOpen&&!closeNpcWindow())return false;battleFormDirty=false;inspectUnit=inspectNpc=inspectHero=null;inspectRender();window.avatarCampaignCalculator?.close();window.avatarLinkedHost?.back();return true;},previewChanged:on=>{root.classList.toggle('vtt-preview-mode',on);const right=root.querySelector('.vtt-right');if(right)right.inert=on;for(const btn of root.querySelectorAll('.vtt-left button')){if(!['vtt-preview','vtt-return','vtt-measure','vtt-pins'].includes(btn.dataset.ca))btn.disabled=on;}},onBlank:async()=>{if(!ready()||cid!==mapId||busy)return;const rules=$('vttRulesWindow');if(rules)rules.hidden=true;if(battleFormDirty&&(inspectUnit||inspectNpc||inspectHero)){if(!confirm('Закрыть без сохранения параметров?'))return;battleFormDirty=false;}if(editor&&!(await closeEditor()))return;if(npcWindowOpen&&!closeNpcWindow())return;inspectUnit=inspectNpc=inspectHero=null;inspectRender();window.avatarCampaignCalculator?.close();window.avatarLinkedHost?.back();if(npcWindowOpen===false&&section==='NPC')paint();},subjects:()=>{const heroes=(model?.members||[]).filter(p=>p.status==='approved'&&p.character_id&&p.hero&&(model.master||p.self)).map(p=>({kind:'player',subject:p.user_id,name:p.hero.name||'Персонаж'}));const companions=(model?.members||[]).filter(p=>p.status==='approved'&&p.character_id&&p.hero&&(model.master||p.self)).flatMap(p=>(p.hero.companions||[]).map(c=>({kind:'companion',subject:p.user_id+':'+c.id,name:c.name||'Компаньон'})));return heroes.concat(companions).concat(model?.master?(profile()?.chars||[]).filter(n=>['simple','detailed'].includes(n.recordKind)).map(n=>({kind:'npc',subject:n.id,name:n.name||'NPC'})):[]);},tokenInfo:t=>{if(t.kind!=='companion'||!t.subject||!Object.hasOwn(t,'hp'))return t;const user=t.subject.slice(0,36),id=t.subject.slice(37),h=model?.members?.find(p=>p.user_id===user)?.hero,c=h?.companions?.find(x=>x.id===id);if(!c)return t;try{return {...t,maxHp:cpStats(h,c).maxHp};}catch{return t;}},openToken:t=>{if(t.kind==='companion'){const user=t.subject?.slice(0,36);if(user&&(model?.master||user===owner))openEditor(user);return;}if(t.kind==='player'){const p=model?.members?.find(x=>x.user_id===t.subject);if(p&&(model.master||p.self))openEditor(p.user_id);else if(p){inspectHero=p.user_id;inspectNpc=inspectUnit=null;inspectRender();}}else if(model?.master&&t.subject){const n=(profile()?.chars||[]).find(x=>x.id===t.subject);if(n&&!editor)openNpcWindow(n.recordKind,n.id);}}});
}
function track18(m){
 const bar=$('track18'),b=m.battle;
 if(!bar)return;
 bar.hidden=!b||b.status!=='active'||tabletop?.previewing()||m.archived;
 if(bar.hidden){bar.replaceChildren();return}
 const self=b.units.find(u=>u.kind==='player'&&m.members.some(p=>p.self&&p.user_id===u.user_id)),pos=bar.scrollLeft;
 const run=b.turn_id&&!b.paused;
 const actions=m.master?(!b.turn_id?btn('Бросить всем','battle-init-all')+btn('Начать','battle-begin'):run?btn('Следующий ход','battle-next'):'')+(b.canBack&&run?btn('↶','battle-back'):''):self?(!b.turn_id?btn('Бросить к20','battle-roll-init',self.id):run&&b.turn_id===self.id?btn('Завершить ход','battle-end-turn'):''):'';
 bar.innerHTML=btn((b.paused?'Пауза · ':'')+'Раунд '+b.round,'vtt-section','Сражения')+actions+
 b.units.map(u=>'<button type="button" class="'+(u.id===b.turn_id?'now18':'')+'" data-ca="locate18" data-v="'+esc(u.id)+'">'+(u.id===b.turn_id?'▶ ':'')+esc(combatUnitLabel(u,m))+' · '+esc(u.initiative??'—')+'</button>').join('');
 bar.scrollLeft=pos
}
function paintTabletop(m,body){
 setupTabletop(m);track18(m);
 $('vttHeading').innerHTML='<h2>'+esc(m.name)+'</h2><div class="row"><small>'+(m.master?'Мастер':'Игрок')+(m.archived?' · Архив':'')+'</small>'+btn(descriptionOpen?'Скрыть описание':'Описание','vtt-description')+'</div>'+(descriptionOpen?'<p style="white-space:pre-wrap;overflow-wrap:anywhere">'+esc(m.description||'Описание не задано')+'</p>':'');
 const sections=['Отряд',m.master?'Предметы':'Обмен','Задания','NPC','Заметки','Сражения','Журнал','История','Настройки'];
 const nav=$('vttNav'),scroll=$('vttSection').parentElement,old=scroll.scrollTop;
 nav.innerHTML=sections.map(s=>'<div><button type="button" data-ca="vtt-section" data-v="'+s+'" class="'+(section===s?'active':'')+'">'+s+'<span>'+(section===s?'▾':'›')+'</span></button>'+(section===s?'<div id="vttInlineSection"></div>':'')+'</div>').join('');
 const target=$('vttInlineSection')||$('vttSection');target.classList.add('vtt-section');target.innerHTML=body;$('vttSection').hidden=target!==$('vttSection');scroll.scrollTop=old;
 if(editor)renderEditor();else $('vttHeroWindow').hidden=true;
 if(itemContext()){app.innerHTML='';W.renderCampaignItems();}
 if(battleContext()){app.innerHTML='';W.renderCampaignEncounters();}
 if(npcContext())renderNpcEditor();else app.hidden=true;
 inspectRender();tabletop?.refresh();
}
function paint(){if(!model||!ready())return;if(!npcContext()&&npcPrevious)exitNpcEditor();if(!cid){if(tabletopId)destroyTabletop();root.innerHTML='<div class="panel"><div class="row between"><h2>Мои кампании</h2>'+btn('Обновить','refresh')+'</div>'+list(model,m=>card('<h3>'+esc(m.name)+'</h3><p>'+esc(m.description)+'</p><small>'+(m.role==='master'?'Мастер':'Игрок')+' · '+(m.status==='pending'?'Ожидает подтверждения':m.archived?'Архив':'Активна')+'</small><div>'+(m.status==='approved'?btn('Открыть','open',m.id):'')+'</div>'))+'</div><div class="panel"><h2>Создать кампанию</h2>'+form('create',field('name','Название')+area('description','Описание'),'Создать')+'</div><div class="panel"><h2>Присоединиться</h2>'+form('join',field('code','Код приглашения'),'Отправить заявку')+'</div>';return;}
 const m=model,party=m.members.filter(x=>x.status==='approved'),self=party.find(x=>x.self);if(m.master&&section==='Обмен')section='Предметы';if(!m.master&&section==='Предметы')section='Обмен';let body='';
 if(section==='Отряд'){const heroesInParty=party.filter(p=>p.character_id&&p.hero?.id);body=heroesInParty.length?list(heroesInParty,p=>card('<small>'+esc(p.label)+'</small>'+heroHtml(p,m.master))):'<p class="muted">В отряде пока нет игровых персонажей.</p>';if(!m.archived)body+=card('<h3>Переносной источник света</h3><p>Включение и индивидуальный радиус освещения размещённого персонажа.</p>'+btn('Настроить источник света','vtt-vision'));if(!m.master&&!self?.character_id&&!m.archived){const heroes=(profile()?.chars||[]).filter(c=>!c.recordKind||c.recordKind==='player');body+=heroes.length?form('bind',selectField('character_id','Твой персонаж',heroes.map(h=>[h.id,h.name])),'Привязать персонажа'):'<p>Сначала создай персонажа в режиме «Игрок».</p>';}}
 else if(section==='Предметы'&&m.master){body='<p class="muted mini">Общий редактор мастера: заготовки сохраняются в личном кабинете, получатели — персонажи этой кампании.</p><div id="campaignItemsSlot"></div>';}
 else if(section==='Обмен'&&!m.master){
 const items=self?.hero?.inventory||[],recipients=party.filter(p=>!p.self&&p.character_id&&p.hero?.id),choices=recipients.map(p=>[p.user_id,p.hero.name||p.label]);
 const history=list(m.trades,t=>card('<h3>'+esc(t.item_name)+' ×'+esc(t.quantity)+'</h3><p>'+esc(party.find(p=>p.user_id===t.sender)?.hero?.name||party.find(p=>p.user_id===t.sender)?.label||'Игрок')+' → '+esc(party.find(p=>p.user_id===t.recipient)?.hero?.name||party.find(p=>p.user_id===t.recipient)?.label||'Игрок')+'</p><small>'+({pending:'Ожидает',accepted:'Передано',cancelled:'Отменено'}[t.status])+'</small><div>'+(!m.archived&&t.status==='pending'?(t.recipient===owner?btn('Принять','accept',t.id)+btn('Отклонить','cancel',t.id):t.sender===owner?btn('Отменить','cancel',t.id):''):'')+'</div>'));
 body='<p class="muted mini">Передача предметов, расходников, материалов и золотых монет между личными инвентарями. Получатель подтверждает передачу.</p>';
 if(!m.archived&&self?.hero?.id&&choices.length){
 if(items.length)body+=card('<h3>Передать предмет</h3>'+form('offer',selectField('item_id','Предмет',items.map(i=>[i.id,i.name+' ×'+i.qty]))+selectField('user_id','Получатель',choices)+field('quantity','Количество','number','1'),'Предложить передачу'));
 if(Number(self.hero.gold)>0)body+=card('<h3>Передать золото</h3><p>Доступно: '+esc(self.hero.gold)+' зм.</p>'+form('offer_gold',selectField('user_id','Получатель',choices)+field('quantity','Количество монет','number','1'),'Предложить передачу'));
 if(!items.length&&!(Number(self.hero.gold)>0))body+='<p>Нет предметов или монет для передачи.</p>';
 }else if(!m.archived)body+='<p>Для обмена нужны два привязанных игровых персонажа.</p>';
 body+='<h3>История обмена</h3>'+history;
 }
 else if(section==='Задания'){body=questPanel(m,party);}
 else if(section==='NPC'){body=npcPanel(m);}
 else if(section==='Заметки'){body=notesPanel(m);}
 else if(section==='Сражения'){body=battlePanel(m,party)+combatArchivePanel(m);}
 else if(section==='Настройки'){body=(m.master?'<p>Код приглашения: <b>'+esc(m.code)+'</b></p>'+btn('Скопировать код','copy',m.code)+btn(m.archived?'Восстановить':'Архивировать','archive')+'<h3>Заявки</h3>'+list(m.members.filter(p=>p.status==='pending'),p=>card(esc(p.label)+' '+btn('Принять','approve',p.user_id)+btn('Отклонить','deny',p.user_id))):'<p>Ты участвуешь как игрок.</p>')+card('<h3>Правила кампании</h3><p>Назначение кнопок, управление картой и порядок действий.</p>'+btn('Открыть правила','vtt-rules'));}
 else if(section==='История'){body=historyPanel(m);}
 else if(!section){body='';}else{const kind=({Задания:'quests',Журнал:'sessions',NPC:'npcs',Заметки:'notes',Сражения:'encounters'})[section];body=(!m.archived&&(m.master||kind==='notes')?form('record',hidden('kind',kind)+field('name','Название')+area('description','Описание')+selectField('visibility','Видимость',[['public','Для отряда'],['private','Личная / скрытая']]),'Добавить'):'')+list(m.records.filter(r=>r.kind===kind),r=>card('<h3>'+esc(r.name)+'</h3><p>'+esc(r.description)+'</p><small>'+(r.visibility==='private'?'Скрыто':'Общее')+' · '+(r.status==='done'?'Завершено':'В процессе')+'</small><div>'+(!m.archived&&r.author===owner&&r.status!=='done'&&['quests','sessions','encounters'].includes(kind)?btn('Завершить','finish',r.id):'')+'</div>'));}
 paintTabletop(m,body);}

root.addEventListener('submit',async ev=>{const f=ev.target.closest('[data-cf]');if(!f)return;ev.preventDefault();if(busy){if(f.dataset.cf.startsWith('battle_'))notify('Бой обновляется. Повтори сохранение.');return;}if(editor){if(!f.dataset.cf.startsWith('battle_'))return;const fd=new FormData(f),args=Object.fromEntries(fd);if(!(await closeEditor()))return;submitBattle(f,args,fd);return;}if(f.dataset.cf==='npc_config'){saveNpcVisibility(f,ev.submitter?.value||'publish');return;}const fd=new FormData(f),args=Object.fromEntries(fd);if(f.dataset.cf.startsWith('battle_')){submitBattle(f,args,fd);return;}if(['quest_create','quest_assign'].includes(f.dataset.cf)){args.assignees=fd.getAll('assignee');delete args.assignee;if(args.scope==='selected'&&!args.assignees.length){notify('Выбери хотя бы одного игрока.');return;}}mutate(f.dataset.cf,args);});
root.addEventListener('input',ev=>{if(section==='Сражения'&&model?.battle?.status==='active'&&ev.target.closest('form[data-cf^="battle_"]'))battleFormDirty=true;if(ev.target.matches('[data-battle-source-search]')){const f=ev.target.closest('form'),sel=f.querySelector('[data-battle-source]'),q=ev.target.value.toLocaleLowerCase('ru').replace(/ё/g,'е').trim(),old=sel.value;sel.innerHTML=options([['','Выбери заготовку'],...W.battleSources().filter(p=>p.label.toLocaleLowerCase('ru').replace(/ё/g,'е').includes(q)).map(p=>[p.id,p.label])]);if([...sel.options].some(o=>o.value===old))sel.value=old;else if(sel.options.length===2)sel.selectedIndex=1;}if(ev.target.matches('[data-battle-beast-search]')){const f=ev.target.closest('form'),sel=f.querySelector('[data-battle-beast]'),q=ev.target.value.toLocaleLowerCase('ru');sel.innerHTML=options(cpBook.filter(p=>cpSpecies(p.id)&&p.title.toLocaleLowerCase('ru').includes(q)).map(p=>[p.id,p.title]));sel.dispatchEvent(new Event('change',{bubbles:true}));}if(ev.target.closest('#npcDisclosureForm'))readNpcDraft();if(section==='Заметки'){const f=ev.target.closest('form[data-cf="record"]');if(f?.querySelector('[name="kind"]')?.value==='notes'){const scope=f.querySelector('[name="visibility"]')?.value;if(Object.hasOwn(noteDrafts,scope)&&['name','description'].includes(ev.target.name))noteDrafts[scope][ev.target.name]=ev.target.value;}}});
root.addEventListener('change',ev=>{if(section==='Сражения'&&model?.battle?.status==='active'&&ev.target.closest('form[data-cf^="battle_"]'))battleFormDirty=true;if(ev.target.matches('[data-battle-beast]')){const sel=ev.target.closest('form').querySelector('[data-battle-variant]');sel.innerHTML=options((cpSpecies(ev.target.value)?.profiles||[]).map((p,i)=>[i,p.name]));}if(ev.target.closest('#npcDisclosureForm'))readNpcDraft();if(ev.target.closest('form[data-cf="battle_start"]')){const f=ev.target.closest('form'),fd=new FormData(f);battlePlayerDraft={scope:fd.get('scope'),players:fd.getAll('player')};const choices=f.querySelector('[data-battle-choices]');if(choices)choices.hidden=battlePlayerDraft.scope!=='selected';}const sel=ev.target.closest('[data-quest-scope]');if(sel){const choices=sel.closest('fieldset')?.querySelector('[data-quest-choices]');if(choices)choices.hidden=sel.value!=='selected';}});
root.addEventListener('toggle',ev=>{const d=ev.target;if(d.matches?.('[data-combat-panel]')){if(d.open)combatOpen.add(d.dataset.combatPanel);else combatOpen.delete(d.dataset.combatPanel);}if(d.matches?.('[data-battle-add]'))battleAddOpen=d.open;if(d.matches?.('[data-battle-unit]')){if(d.open)battleOpen.add(d.dataset.battleUnit);else battleOpen.delete(d.dataset.battleUnit);}if(d.matches?.('[data-public-hero]')){if(d.open)publicOpen.add(d.dataset.publicHero);else publicOpen.delete(d.dataset.publicHero);}},true);
root.addEventListener('click',async ev=>{const b=ev.target.closest('[data-ca]');if(!b)return;const a=b.dataset.ca,v=b.dataset.v;if(a==='locate18'){tabletop?.locate18(model?.battle?.units?.find(u=>u.id===v));return}if(a==='vtt-objects'){tabletop?.objects18();return}if(a==='vtt-chat'){tabletop?.chat18();return}if(a==='vtt-preview'){tabletop?.tool('preview');return;}if(tabletop?.previewing()&&!['vtt-return','vtt-measure','vtt-pins'].includes(a))return;if(a.startsWith('vtt-')){if(['vtt-draw','vtt-measure','vtt-scenes','vtt-layers','vtt-fog','vtt-pins','vtt-walls','vtt-lights','vtt-vision'].includes(a)){tabletop?.tool(a==='vtt-draw'?'drawtools':a.slice(4));return;}if(busy)return;if(a==='vtt-rules'){if(!ready()||!cid)return;const win=$('vttRulesWindow');if(!win||!window.AvatarCampaignRules)return;win.hidden=false;for(const p of root.querySelectorAll('.vtt-float'))p.style.zIndex='100';win.style.zIndex='110';window.AvatarCampaignRules.mount($('campaignRulesContent'),!!model.master);win.querySelector('input[type="search"]')?.focus();return;}if(a==='vtt-close-rules'){const win=$('vttRulesWindow');if(win)win.hidden=true;return;}if(a==='vtt-description'){descriptionOpen=!descriptionOpen;paint();return;}if(a==='vtt-close-hero'){await closeEditor();return;}if(a==='vtt-close-npc'){if(closeNpcWindow())paint();return;}if(a==='vtt-close-inspect'){if(battleFormDirty&&!confirm('Закрыть без сохранения параметров?'))return;battleFormDirty=false;inspectUnit=inspectNpc=inspectHero=null;inspectRender();return;}if(a==='vtt-enemy'||a==='vtt-public-npc'||a==='vtt-public-hero'){if(battleFormDirty&&!confirm('Открыть другой лист без сохранения параметров?'))return;battleFormDirty=false;inspectUnit=a==='vtt-enemy'?v:null;inspectNpc=a==='vtt-public-npc'?v:null;inspectHero=a==='vtt-public-hero'?v:null;inspectRender();return;}if(a==='vtt-npc-editor'||a==='vtt-npc-sheet'){if(editor&&!(await closeEditor()))return;const n=a==='vtt-npc-sheet'?(profile()?.chars||[]).find(x=>x.id===v):null;openNpcWindow(n?n.recordKind:v,n?.id);return;}if(a==='vtt-return'){if(tabletop?.saving()){notify('Перемещение сохраняется. Повтори выход после синхронизации.');return;}if(battleFormDirty&&!confirm('Выйти без сохранения параметров боя?'))return;if(editor&&!(await closeEditor()))return;if(npcWindowOpen&&!closeNpcWindow())return;forgetCampaign();leave();roleNav();baseRender();return;}if(a==='vtt-section'||a==='vtt-sheets'){if(editor&&!(await closeEditor()))return;if(battleFormDirty&&!confirm('Переключить раздел без сохранения параметров боя?'))return;if(npcWindowOpen&&!closeNpcWindow())return;battleFormDirty=false;inspectUnit=inspectNpc=inspectHero=null;section=a==='vtt-sheets'?'Отряд':section===v?'':v;if(section)await load();else paint();return;}}if(a==='campaign-calculator'){window.avatarCampaignCalculator?.open();return;}if(a.startsWith('history-battle-')){if(section!=='История'||busy||!ready())return;if(a==='history-battle-close'){historyBattle=null;paint();return;}const entry=(model?.history||[]).find(r=>r.kind==='battle'&&r.battle_id===v);if(!entry)return;if(a==='history-battle-active'){section='Сражения';model=null;await load();return;}if(a==='history-battle-open'){const camp=cid;busy=true;try{const data=await cloud().call('combat_archive',{id:camp,battle_id:v});if(ready()&&cid===camp&&section==='История'){historyBattle={campaign:camp,data};paint();root.scrollIntoView({block:'start',behavior:'smooth'});}}catch(e){notify(errorText(e));}finally{busy=false;}return;}}if(a.startsWith('combat-')){if(busy||section!=='Сражения')return;if(a==='combat-linked'){if(editor?.user!==v)await openEditor(v);if(editor?.user===v)window.avatarLinkedHost?.open?.(editor.draft.id);return;}if(editor&&!(await closeEditor()))return;if(a==='combat-archive-close'){combatArchive=null;paint();return;}if(a==='combat-archive'){const camp=cid;busy=true;try{const data=await cloud().call('combat_archive',{id:camp,battle_id:v});if(ready()&&cid===camp){combatArchive=data;paint();}}catch(e){notify(errorText(e));}finally{busy=false;}return;}if(!model?.master||!model.battle)return;if(a==='combat-reject')return mutate('combat_reject',battleArgs({event_id:v}));if(a==='combat-undo'){if(confirm('Отменить последнее подтверждённое действие?'))return mutate('combat_undo',battleArgs({event_id:v}));return;}if(a==='combat-remove-effect')return mutate('combat_remove_effect',battleArgs({effect_id:v}));return;}if(a==='battle-disclose'){if(busy)return notify('Обновление боя, повтори нажатие.');if(!model?.master||section!=='Сражения')return;if(battleFormDirty&&!confirm('Есть несохранённые параметры. Переключить панель без сохранения?'))return;battleFormDirty=false;if(battleDisclosureOpen.has(v))battleDisclosureOpen.delete(v);else battleDisclosureOpen.add(v);paint();return;}if(a==='npc-mode'){if(!npcContext()||busy||npcSaving)return;readNpcDraft();npcMode=v==='simple'?'simple':'detailed';npcDraft=null;npcDraftKey=null;renderNpcEditor();return;}if(a==='npc-fact-add'||a==='npc-fact-remove'){if(!npcContext()||!npcDraft||busy||npcSaving)return;readNpcDraft();if(a==='npc-fact-add'){if(npcDraft.facts.length>=100)return notify('Максимум 100 сведений.');npcDraft.facts.push({title:'',text:'',visible:false});}else npcDraft.facts.splice(Number(v),1);renderNpcDisclosure();return;}if(a==='hero'){if(!busy)await openEditor(v);return;}if(a==='sheet-save'){await flushEditor();return;}if(a==='sheet-discard'){if(confirm('Отменить только несохранённые изменения?')){await closeEditor(true);load();}return;}if(editor&&!(await closeEditor()))return;if(a==='copy'){navigator.clipboard.writeText(v).then(()=>notify('Код скопирован')).catch(()=>notify('Не удалось скопировать'));return;}if(busy||grantBusy)return;if(a.startsWith('battle-')){if(battleFormDirty&&!['battle-roll-attack','battle-roll-damage'].includes(a)&&!confirm('Есть несохранённые изменения параметров боя. Продолжить без них?'))return;const battle=model?.battle;if(!battle||battle.status!=='active')return;if(a==='battle-init-all')return mutate('battle_initiative',battleArgs());if(a==='battle-roll-init')return mutate('battle_initiative',battleArgs({unit_id:v}));if(a==='battle-begin')return mutate('battle_begin',battleArgs());if(a==='battle-fx-all')return tabletop?.tool('conditions');
 if(a==='battle-back'){if(confirm('Вернуть предыдущий ход и таймеры состояний?'))return mutate('battle_back',battleArgs());return}
 if(a==='battle-next'||a==='battle-end-turn'){
  const due=tabletop?.due();
  if(due&&!confirm('Остались спасброски. Пропустить их и завершить ход? Нажми «Отмена», чтобы открыть состояния.')){tabletop.tool('conditions');return}
  return mutate(a==='battle-next'?'battle_next':'battle_end_turn',battleArgs({skip_saves:!!due}))
 }if(a==='battle-pause')return mutate('battle_pause',battleArgs());if(a==='battle-reset'){if(confirm('Сбросить порядок инициативы и раунд? Хиты и ресурсы сохранятся.'))return mutate('battle_reset',battleArgs());return;}if(a==='battle-finish'){if(confirm('Завершить сражение? Изменения листов игроков сохранятся.'))return mutate('battle_finish',battleArgs());return;}if(a==='battle-remove'){if(confirm('Убрать участника из боя?'))return mutate('battle_remove',battleArgs({unit_id:v}));return;}if(a==='battle-ability-remove'){const [unit,act]=v.split(':');if(confirm('Удалить способность?'))return mutate('battle_ability_remove',battleArgs({unit_id:unit,ability_id:act}));return;}if(a==='battle-roll-attack'||a==='battle-roll-damage'){const [unit,act]=v.split(':'),x=battle.units.find(u=>u.id===unit)?.actions?.find(y=>y.id===act);if(!x||!model.master)return;const formula=a==='battle-roll-attack'?'1d20'+(x.bonus>0?'+'+x.bonus:x.bonus<0?String(x.bonus):''):x.dice;if(!formula)return notify('Нет формулы броска.');return mutate('combat_roll',battleArgs({unit_id:unit,dice:formula,hidden:true,request_id:combatRequest()}));}return;}if(a==='note-scope'){if(section==='Заметки'&&Object.hasOwn(noteDrafts,v)){noteScope=v;paint();}return;}if(a==='tab'){if(section==='Сражения'&&v!=='Сражения'&&battleFormDirty){if(!confirm('Покинуть сражение без сохранения изменений параметров?'))return;battleFormDirty=false;}if(section==='NPC'&&v!=='NPC')exitNpcEditor();section=v;if(section==='Предметы'||section==='NPC'||section==='Сражения'){model=null;await load();}else paint();return;}if(a==='open'||a==='back'){if(battleFormDirty&&!confirm('Покинуть сражение без сохранения изменений параметров?'))return;destroyTabletop();window.avatarCampaignCalculator?.close();historyBattle=null;combatArchive=null;combatDraft=null;battleAddOpen=true;battleFormDirty=false;battleOpen.clear();battleDisclosureOpen.clear();battlePlayerDraft={scope:'all',players:[]};resetNotes();exitNpcEditor();forgetCampaign();cid=a==='open'?v:null;section='Отряд';model=null;load();return;}if(a==='refresh'){if(battleFormDirty&&!confirm('Обновить бой без сохранения текущих параметров?'))return;battleFormDirty=false;if(npcContext()){npcDraft=null;npcDraftKey=null;}load();cloud()?.syncSheets().catch(()=>{});return;}if(a==='archive'){if(confirm('Изменить статус кампании?'))mutate(a,{});return;}if(['approve','deny'].includes(a))mutate(a,{user_id:v});if(['accept','cancel'].includes(a))mutate(a,{trade_id:v});if(a==='finish')mutate(a,{record_id:v});});
if(profile()&&!roleRoot.hidden)roleNav();
})();