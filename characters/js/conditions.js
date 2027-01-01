'use strict';
window.AvatarConditions=(()=>{
 const conditions=window.AvatarTableMap.conditions;
 const descriptions=[
 'Существо не видит. Его атаки совершаются с помехой, атаки по нему — с преимуществом.',
 'Нельзя атаковать источник очарования. Источник получает преимущество в социальных проверках против цели.',
 'Существо не слышит и проваливает проверки, требующие слуха.',
 'Действуют ограничения текущей степени истощения. Степень определяет мастер.',
 'Пока источник страха виден, атаки и проверки характеристик совершаются с помехой. Нельзя добровольно приближаться к источнику.',
 'Скорость становится равна нулю до освобождения от захвата.',
 'Существо не может совершать действия и реакции.',
 'Без особого чувства существо нельзя увидеть. Следы и звуки могут выдать его положение.',
 'Нельзя действовать, двигаться и говорить. Спасброски Силы и Ловкости автоматически провалены.',
 'Существо превращено в камень. Оно не может действовать и получает сопротивление урону.',
 'Помеха на атаки и проверки характеристик.',
 'Можно ползти или потратить половину скорости, чтобы встать. Собственные атаки совершаются с помехой.',
 'Скорость равна нулю. Помеха на атаки и спасброски Ловкости. Атаки по цели совершаются с преимуществом.',
 'Нельзя действовать или двигаться. Спасброски Силы и Ловкости автоматически провалены. Атаки по цели с преимуществом.',
 'Существо падает, роняет предметы, не может действовать и не осознаёт происходящее.'
];
 const attrNames={str:'Сила',dex:'Ловкость',con:'Телосложение',int:'Интеллект',wis:'Мудрость',cha:'Харизма'};
 const definitions=Object.fromEntries(conditions.map(([k,name,color],i)=>[k,{name,color,description:descriptions[i]}]));
 const duration=f=>f.left==null?'До снятия':f.unit==='min'&&f.left%10===0?f.left/10+' мин.':f.left+' раунд'+(f.left%100>=11&&f.left%100<=14?'ов':f.left%10===1?'':[2,3,4].includes(f.left%10)?'а':'ов');
 const safe=v=>String(v??'').replace(/[&<>"']/g,x=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[x]));
 function opts(list,current){return list.map(([v,label])=>'<option value="'+safe(v)+'" '+(String(current)===String(v)?'selected':'')+'>'+safe(label)+'</option>').join('')}
 function create({slot,wrap,canvas,get,master,readonly,mutate,select,openToken,button,canPick,metrics,point,logical,schedule}){
  let areas=[],active=false,last='',noticeTimer;
  const tip=document.createElement('div'),menu=document.createElement('dialog'),notice=document.createElement('div');
  tip.className='fx175-tip';menu.className='fx175-modal';notice.className='fx175-notice';tip.hidden=notice.hidden=true;notice.setAttribute('role','status');wrap.append(tip,menu,notice);
  const tokens=()=>get().tokens||[],find=id=>tokens().find(t=>t.id===id);
  const list=t=>t.fx||(t.effects||[]).map(k=>({k}));
  const source=f=>f.src?find(f.src)?.name||'Источник недоступен':f.unknown?'Скрытый источник':'Окружение';
  const saveText=f=>f.attr?attrNames[f.attr]+' · Сл '+f.dc:'';
  const summary=f=>f.zone?f.zone+' · пока внутри':duration(f)+' · '+source(f)+(f.attr?' · '+saveText(f):'');
  const due=()=>tokens().some(t=>t.fxTurn&&list(t).some(f=>f.attr&&!f.rolled));
 const zones=()=>get().zones||[],adminZ=()=>master()&&!readonly();
 let placement=null,ghost=null;
 const canSee=(z,t,ts=tokens())=>{
  const c=z.aura?ts.find(p=>p.id===z.src):z,same=(t.kind==='npc')===z.npc;
  if(!c||z.off||z.group==='enemy'&&same||z.group==='ally'&&!same||z.group==='others'&&t.id===z.src)return false;
  const w=AvatarSizes.width(t)/2,x=Math.max(0,Math.abs(c.x-t.x)-w),y=Math.max(0,Math.abs(c.y-t.y)-w);
  return (z.square?Math.max(x,y):Math.hypot(x,y))<z.r
 };
 function augment(t,ts){
  if(!t.effects)return;
  t.fx=[...list(t)];t.effects=[...t.effects];
  for(const z of zones())if(z.k&&!t.effects.includes(z.k)&&canSee(z,t,ts)){
   t.fx.push({k:z.k,src:z.src,left:z.left,zone:z.name});t.effects.push(z.k)
  }
 }
 function zoneList(){
  select();cancelZ();
  const links={aura:()=>zoneEditor(-1,true),fixed:()=>zoneEditor(-1,false)},rev=get().zrev;
  let html=head('Ауры и зоны')+(adminZ()&&tokens().length?'<div class="row">'+action('+ Аура','aura','primary')+action('+ Область','fixed')+'</div>':'');
  if(!zones().length)html+='<p>'+(tokens().length?'На этой карте пока нет активных областей.':'Сначала размести фишки на карте.')+'</p>';
  zones().forEach((z,i)=>{
   const names=tokens().filter(t=>canSee(z,t)&&t.effects).map(t=>safe(t.name)+(t.hp!=null?' '+t.hp+'/'+t.maxHp:''));
   html+='<div class="fx175-box" style="border-left:5px solid '+z.color+'"><strong>'+safe(z.name)+'</strong> · '+(z.off?'Пауза':duration(z))+'<small>'+(z.aura?'Аура':'Область')+' · '+safe(source(z))+' · '+(z.square?'сторона '+10*z.r:'радиус '+5*z.r)+' фт</small>'+
   [z.hp?(z.hp>0?'+':'')+z.hp+' ХП '+times176[z.at]:'',z.k?definitions[z.k].name:''].filter(Boolean).join(' · ')+'<small>'+groups176[z.group]+' · '+(names.join(', ')||'Нет видимых целей')+'</small>';
   if(adminZ()){
    html+='<div class="row">'+action('Изменить','e'+i)+action(z.off?'Включить':'Пауза','t'+i)+(z.aura?'':action('Перенести','m'+i))+'</div>';
    links['e'+i]=()=>zoneEditor(i,z.aura);links['t'+i]=()=>saveZ(z,'toggle',rev);links['m'+i]=()=>placeZ(z,rev)
   }
   html+='</div>'
  });
  open(html+'<small>Аура движется с фишкой. Состояние действует внутри зоны. Игроки и спутники составляют одну сторону, NPC — другую. Отсчёт раундов идёт в бою на активной карте.</small>');bind(links)
 }
 async function saveZ(zone,op,zrev){
  if(!adminZ())return;menu.close();
  if(await mutate('map_zone',{zone,op,zrev})){pop('Ауры и зоны обновлены');if(op!=='place')zoneList()}
  else pop('Изменение не сохранено. Проверь карту и повтори.')
 }
 function cancelZ(){if(placement){placement=ghost=null;canvas.style.cursor='';schedule()}}
 function placeZ(z,rev){menu.close();select();placement={z,rev,sid:get().scene_id};canvas.style.cursor='crosshair';pop('Укажи центр области на карте · Esc для отмены')}
 function snapZ(e){const p=point(e),q=logical(p.x,p.y);return {...placement.z,...AvatarTableMap.snap(q.x,q.y,get().grid)}}
 canvas.addEventListener('pointermove',e=>{if(placement){ghost=snapZ(e);schedule()}});
 canvas.addEventListener('pointerleave',()=>{ghost=null;schedule()});
 function keyZ(e){if(e.key==='Escape')cancelZ()}
 document.addEventListener('keydown',keyZ);
const times176={entry:'при входе',start:'в начале хода',end:'в конце хода'},groups176={all:'Все',ally:'Союзники и источник',enemy:'Противники',others:'Все, кроме источника'};
function paintZones(ctx,screen,u,ts){
 for(const z of [...zones(),...(ghost?[ghost]:[])]){
 if(z.off)continue;
 const c=z.aura?ts.find(t=>t.id===z.src):z;if(!c)continue;const p=screen(c.x,c.y),r=u*z.r;
 ctx.save();ctx.translate(p.x,p.y);ctx.beginPath();
 if(z.square)ctx.rect(-r,-r,r*2,r*2);else ctx.arc(0,0,r,0,Math.PI*2);
 ctx.fillStyle=z.color;ctx.globalAlpha=.21;ctx.fill();ctx.globalAlpha=.94;
 ctx.strokeStyle=z.color;ctx.lineWidth=u*.055;ctx.stroke();
 ctx.strokeStyle='#fff5cf';ctx.lineWidth=u*.019;ctx.setLineDash([u*.14,u*.1]);ctx.stroke();ctx.setLineDash([]);
 if(!z.aura){ctx.beginPath();ctx.arc(0,0,u*.10,0,7);ctx.fill();ctx.stroke()}
 ctx.font='bold '+u*.19+'px system-ui';ctx.textAlign='center';ctx.textBaseline='middle';
 const w=Math.min(r*2,ctx.measureText(z.name).width+u*.36);
 ctx.fillRect(-w/2,-r-u*.17,w,u*.34);ctx.fillStyle='#fff9e9';ctx.fillText(z.name,0,-r,w-u*.15);ctx.restore()
 }
}
function zoneEditor(j,aura=true,src=tokens()[0]?.id){
 if(!adminZ()||!src)return;
 const rev=get().zrev,$=id=>menu.querySelector('#'+id),options=opts,line=(...x)=>'<div class="row">'+x.join('')+'</div>',btn=action;
 const z=zones()[j]||{aura,at:aura?'start':'end',r:2,color:aura?'#137897':'#bd421c',hp:0,group:'all',left:null,src,name:aura?'Новая аура':'Новая область',k:'',last:{}};
 const sel=(label,id,arr,v)=>'<label>'+label+'<select id="'+id+'">'+options(arr,v)+'</select></label>';
 const num=(label,id,v,min,max,step=1)=>'<label>'+label+'<input required type="number" id="'+id+'" min="'+min+'" max="'+max+'" step="'+step+'" value="'+v+'"></label>';
 open('<h2>'+(z.aura?'Аура персонажа':'Область на карте')+'</h2><form id="form176"><div class="grid"><label>Название<input id="zn" maxlength="30" required value="'+safe(z.name)+'"></label>'+sel('Источник','zs',tokens().map(t=>[t.id,t.name]),z.src)+(j>=0&&!z.aura?sel('Привязка','zanchor',[['fixed','Оставить на карте'],['aura','Аура вокруг источника']],'fixed'):'')+sel('Форма','zf',[[0,'Круг'],[1,'Квадрат']],+!!z.square)+num('От центра до края, фт','zr',z.r*5,5,60,5)+sel('Цели','zg',Object.entries(groups176),z.group)+sel('Состояние внутри','zk',[['','Без состояния'],...conditions],z.k)+num('ХП (+ лечение, − урон)','zh',z.hp,-999,999)+sel('Изменять ХП','zt',Object.entries(times176),z.at)+num('Раунды (0 — до снятия)','zl',z.left||0,0,99)+'<label>Цвет<input id="zc" type="color" value="'+z.color+'"></label></div><p>В бою хиты меняются не чаще раза за раунд для каждой цели. Вход определяется после размещения фишки или области.</p>'+line(btn('Отмена','close'),j>=0?btn('Удалить','zdelete:'+j,'danger'):'','<button class="primary" type="submit">'+(j<0&&!aura?'На карту':'Сохранить')+'</button>')+'</form>');
 bind({['zdelete:'+j]:()=>saveZ(z,'delete',rev)});$('form176').onsubmit=e=>{
 e.preventDefault();if(!adminZ())return;
 const v=id=>$(id).value;
 const n={...z,aura:z.aura||(j>=0&&v('zanchor')==='aura'),name:v('zn').trim()||z.name,src:v('zs'),square:!!+v('zf'),r:+v('zr')/5,group:v('zg'),k:v('zk'),hp:+v('zh'),at:v('zt'),left:+v('zl')||null,color:v('zc')};
 if(j<0&&!aura)placeZ(n,rev);else saveZ(n,'save',rev)
 }
}
  function pop(text){clearTimeout(noticeTimer);notice.textContent=text;notice.hidden=false;noticeTimer=setTimeout(()=>notice.hidden=true,5500)}
  function reset(){areas=[]}
  function rings(t,p,r,z,fx){
   const m=metrics(z,fx.length);
   return fx.map(([k,name,c],i)=>{
    const f=list(t).find(x=>x.k===k)||{k};
    areas.push({id:t.id,f,x:p.x,y:p.y,r:r+m.gap+m.band/2+i*(m.band+m.gap),width:m.band});
    return [k,name+' · '+(f.left??'∞'),c]
   })
  }
  function hover(e){
   tip.hidden=true;if(!canPick())return;
   const p=point(e),a=areas.find(x=>Math.abs(Math.hypot(p.x-x.x,p.y-x.y)-x.r)<=x.width/2);
   if(!a||!find(a.id))return;
   const d=definitions[a.f.k];tip.style.borderTopColor=d.color;
   tip.innerHTML='<b>'+safe(d.name)+'</b><small>'+safe(summary(a.f))+'</small>'+safe(d.description);
   tip.hidden=false;
   tip.style.left=Math.max(4,Math.min(wrap.clientWidth-tip.offsetWidth-5,p.x+15))+'px';
   tip.style.top=Math.max(4,Math.min(wrap.clientHeight-tip.offsetHeight-5,p.y+15))+'px';return a
  }
  canvas.addEventListener('pointermove',hover);
  canvas.addEventListener('pointerleave',()=>tip.hidden=true);
  canvas.addEventListener('pointerdown',e=>{
   if(placement&&e.button===0){e.stopImmediatePropagation();const z=snapZ(e),rev=placement.rev;cancelZ();saveZ(z,'place',rev);return}
   const a=hover(e);tip.hidden=true;
   if(a&&e.button===0){e.stopImmediatePropagation();a.f.zone?zoneList():show(a.id,a.f.k)}
  },true);
  function open(html){
   menu.innerHTML=html;if(!menu.open)menu.showModal();menu.scrollTop=0
  }
  function action(text,key,cls=''){return '<button type="button" class="'+cls+'" data-fx="'+key+'">'+safe(text)+'</button>'}
  const head=title=>'<div class="row between"><h2>'+safe(title)+'</h2>'+action('Закрыть','close')+'</div>';
  function show(id,key){
   const t=find(id);if(!t)return;
   const d=definitions[key],editable=master()&&!readonly(),f=list(t).find(x=>x.k===key);
   open(head(t.name||'Фишка')+'<div class="fx175-box" style="border-color:'+d.color+'"><b>'+safe(d.name)+'</b><small>'+safe(f?summary(f):'')+'</small>'+safe(d.description)+'</div>'+(!readonly()&&f?.attr&&!f.rolled&&t.fxTurn?action('Спасбросок · '+saveText(f),'save','primary'):'')+(editable?'<div class="row">'+action('Изменить','edit')+action('Снять','remove','danger')+'</div>':''));
   bind({save:()=>execute(t,'save',key),edit:()=>edit(t,f),remove:()=>execute(t,'remove',key)})
  }
  function bind(actions){
   menu.onclick=e=>{const b=e.target.closest('[data-fx]');if(!b)return;const k=b.dataset.fx;if(k==='close')menu.close();else actions[k]?.()}
  }
  function edit(t,f){
   if(!master()||readonly())return;
   const k=f?.k||conditions.find(([x])=>!list(t).some(o=>o.k===x))?.[0]||conditions[0][0];
   const u=f&&f.left==null?'manual':f?.unit==='min'&&f.left%10===0?'min':'round';
   open(head(f?'Изменить состояние':'Наложить состояние')+'<form><b>'+safe(t.name)+'</b>'+
    '<label>Состояние<select name="key" '+(f?'disabled':'')+'>'+opts(conditions,k)+'</select></label><small data-description></small>'+
    '<label>Источник<select name="src">'+opts([['','Окружение'],...tokens().map(o=>[o.id,o.name||'Фишка'])],f?.src||'')+'</select></label>'+
    '<div class="grid"><label>Длительность<select name="unit">'+opts([['round','Раунды'],['min','Минуты'],['manual','До снятия']],u)+'</select></label><label>Количество<input name="count" type="number" min="1" required value="'+(u==='min'?f.left/10:f?.left||2)+'"></label></div>'+
    '<div class="grid"><label>Спасбросок<select name="attr">'+opts([['','Без броска'],...Object.entries(attrNames)],f?.attr||'')+'</select></label><label>Сложность<input type="number" name="dc" min="1" max="40" required value="'+(f?.dc||14)+'"></label></div>'+
    '<small data-warn></small><button class="primary">Сохранить</button></form>');
   bind({});
   const form=menu.querySelector('form'),v=form.elements;
   const sync=()=>{menu.querySelector('[data-description]').textContent=definitions[v.key.value].description;
    v.count.disabled=v.unit.value==='manual';v.count.max=v.unit.value==='min'?99:990;v.dc.disabled=!v.attr.value;
    menu.querySelector('[data-warn]').textContent=!f&&list(t).some(o=>o.k===v.key.value)?'Состояние уже действует. Его параметры будут заменены.':'1 минута = 10 раундов.'};
   sync();form.onchange=sync;
   form.onsubmit=e=>{e.preventDefault();const unit=v.unit.value;execute(t,'set',v.key.value,{fx:{k:v.key.value,unit,left:unit==='manual'?null:Number(v.count.value)*(unit==='min'?10:1),src:v.src.value||null,attr:v.attr.value||null,dc:+v.dc.value}})}
  }
  async function execute(t,op,key,extra={}){
   if(active||readonly()||(!master()&&op!=='save'))return;
   active=true;
   try{
    const ok=await mutate('map_fx_'+op,{token_id:t.id,revision:t.revision,key,battle:t.fxTurn,round:t.fxRound,...extra});
    if(ok){menu.close();if(find(t.id))openToken(t.id)}
    else pop('Данные изменились. Открой фишку ещё раз.')
   }finally{active=false}
  }
  function panel(t,cfg){
   const admin=master()&&!readonly();
   if(admin)cfg.append(button('+ Создать ауру',()=>{select();zoneEditor(-1,true,t.id)}));
   for(const z of zones())if(t.effects&&canSee(z,t))cfg.append(button('◎ '+z.name,zoneList));
   const section=document.createElement('div');section.className='fx175-section';
   section.append(Object.assign(document.createElement('strong'),{textContent:'Состояния · '+list(t).length}));
   for(const f of list(t)){
    const d=definitions[f.k];if(!d)continue;
    const block=document.createElement('div');block.className='fx175-box';block.style.borderColor=d.color;
    block.innerHTML='<details><summary>'+safe(d.name)+' · '+duration(f)+'</summary>'+safe(d.description)+'</details><small>Источник · '+safe(source(f))+'</small>';
    if(f.attr)block.append(Object.assign(document.createElement('small'),{textContent:saveText(f)+(f.rolled?' · бросок выполнен':'')}));
    if(f.attr&&!f.rolled&&t.fxTurn&&!readonly())block.append(button('Спасбросок · к20',()=>execute(t,'save',f.k)));
    if(admin){const row=document.createElement('div');row.className='row';row.append(button('Изменить',()=>edit(t,f)),button('Снять',()=>execute(t,'remove',f.k)));block.append(row)}
    section.append(block)
   }
   if(admin){
    for(const f of t.fxRequests||[]){
     const block=document.createElement('div');block.className='fx175-box';block.style.borderColor=definitions[f.k].color;
     block.innerHTML='<b>Запрос · '+safe(definitions[f.k].name)+'</b><small>'+safe(summary(f))+'</small>';
     block.append(button('Принять',()=>execute(t,'accept',f.k,{src:f.src})),button('Отклонить',()=>execute(t,'deny',f.k,{src:f.src})));
     section.append(block)
    }
    section.append(button('+ Наложить состояние',()=>edit(t)))
   }
   if(admin||list(t).length)cfg.append(section)
  }
  function all(){
   select();const links={};
   let html=head('Состояния на карте')+'<small>Таймер меняется в конце хода цели на активной карте. Спутники следуют ходу владельца. Для фишек вне инициативы отсчёт идёт по раундам.</small>';
   for(const t of tokens()){
    if(!master()&&!list(t).length)continue;
    const key='t'+Object.keys(links).length;
    links[key]=()=>{menu.close();openToken(t.id)};
    html+='<div class="fx175-box">'+action(t.name||'Фишка',key)+(t.fxRequests?.length?'<b>Запросы · '+t.fxRequests.length+'</b>':'');
    for(const f of list(t)){
     html+='<small>'+safe(definitions[f.k].name)+' · '+safe(summary(f))+'</small>';
     if(t.fxTurn&&f.attr&&!f.rolled&&!readonly()){
      const id='r'+Object.keys(links).length;links[id]=()=>execute(t,'save',f.k);
      html+=action('Спасбросок · '+saveText(f),id,'primary')
     }
    }
    html+='</div>'
   }
   if(!Object.keys(links).length)html+='<p>На видимых фишках нет состояний.</p>';
   open(html);bind(links)
  }
  function renderTurn(){
   const root=slot?.();if(!root)return;
   root.replaceChildren();
   if(readonly())return;
   for(const t of tokens()){
    if(!t.fxTurn&&!t.fxRequests?.length)continue;
    if(!list(t).length&&!t.fxRequests?.length)continue;
    const block=document.createElement('div');block.className='fx175-turn';
    block.append(button(t.name||'Фишка',()=>{select();openToken(t.id)}));
    if(t.fxRequests?.length)block.append(Object.assign(document.createElement('small'),{textContent:'Запросы · '+t.fxRequests.length}));
    for(const f of list(t)){
     const d=definitions[f.k];
     const row=button(d.name+' · '+duration(f),()=>show(t.id,f.k));row.style.borderLeft='5px solid '+d.color;block.append(row);
     if(t.fxTurn&&f.attr&&!f.rolled)block.append(button('Спасбросок · '+saveText(f),()=>execute(t,'save',f.k)))
    }
    root.append(block)
   }
  }
  function update(){
   if(placement&&(!adminZ()||placement.sid!==get().scene_id))cancelZ();
   renderTurn();
   tip.hidden=true;
   const n=tokens().reduce((sum,t)=>sum+(t.fxRequests?.length||0)+Number(!!t.fxTurn&&list(t).some(f=>f.attr&&!f.rolled)),0);
   const b=wrap.querySelector('[data-map="conditions"]');if(b){b.textContent='Состояния'+(n?' · '+n:'');b.classList.toggle('fx175-mark',!!n)}
   const hash=get().zrev+JSON.stringify(tokens().map(t=>[t.id,t.fxTurn,t.fxRound,t.revision]));
   if(last&&hash!==last&&menu.open&&!active&&!menu.querySelector('form'))menu.close();
   last=hash
  }
  return {zoneList,augment,paintZones,cancelZ,rings,reset,panel,all,due,pop,update,dispose(){document.removeEventListener('keydown',keyZ);clearTimeout(noticeTimer);menu.close()}}
 }
 return {create}
})();
