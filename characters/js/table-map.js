'use strict';
/* Camera is local; only map configuration and token coordinates are shared. */
window.AvatarTableMap=(()=>{
 const clamp=(n,a,b)=>Math.min(b,Math.max(a,n)), unit=64, sqrt3=Math.sqrt(3);
 const safeImage=x=>typeof x==='string'&&/^data:image\/(?:png|jpeg|webp|gif);base64,[A-Za-z0-9+/]+=*$/.test(x)?x:'';
 function snap(x,y,grid){
  if(grid!=='hex')return {x:Math.floor(x)+.5,y:Math.floor(y)+.5};
  const r=1/sqrt3,q=x-y/(3*r),v=2*y/(3*r),s=-q-v;let iq=Math.round(q),iv=Math.round(v),is=Math.round(s);
  const dq=Math.abs(iq-q),dv=Math.abs(iv-v),ds=Math.abs(is-s);
  if(dq>dv&&dq>ds)iq=-iv-is;else if(dv>ds)iv=-iq-is;
  return {x:iq+iv/2,y:iv*1.5*r};
 }
 function mount(host,api){
  host.innerHTML='<div class="vtt-map"><canvas aria-label="Интерактивная карта"></canvas><div class="vtt-map-tools"><button data-map="minus" title="Отдалить">−</button><span data-map-zoom>100%</span><button data-map="plus" title="Приблизить">+</button><button data-map="center">Центр</button><button data-map="place">+ Фишка</button><button data-map="settings">Карта ⚙</button></div><div class="vtt-map-config" hidden></div><div class="vtt-map-hint">Колесо — масштаб · пустое поле — перемещение · перетащи свою фишку</div><div class="vtt-map-status" role="status">Подключение к карте…</div></div>';
  const wrap=host.firstElementChild,canvas=wrap.querySelector('canvas'),ctx=canvas.getContext('2d'),cfg=wrap.querySelector('.vtt-map-config'),status=wrap.querySelector('.vtt-map-status'),zoomText=wrap.querySelector('[data-map-zoom]');
  let state={grid:'square',tokens:[],image_version:-1,revision:0,image_x:0,image_y:0,image_w:20,image_h:15},cam={x:0,y:0,z:1},w=1,h=1,dpr=1,gesture=null,pending=false,disposed=false,req=0,pic=null,picVersion=-1,portraitCache=new Map(),placing=null,editingImage=false,configMode='settings',raf=0,reading=false,moving=false,queuedMoves=new Map(),optimistic=new Map(),layerKey='',layer=document.createElement('canvas'),layerCtx=layer.getContext('2d');
  const logical=(x,y)=>({x:(x-cam.x)/(unit*cam.z),y:(y-cam.y)/(unit*cam.z)}),screen=(x,y)=>({x:cam.x+x*unit*cam.z,y:cam.y+y*unit*cam.z});
  const point=e=>{const r=canvas.getBoundingClientRect();return {x:e.clientX-r.left,y:e.clientY-r.top};};
  const schedule=()=>{if(!disposed&&!raf)raf=requestAnimationFrame(()=>{raf=0;draw();});};
  function resize(){const r=wrap.getBoundingClientRect();const oldW=w,oldH=h;w=Math.max(1,r.width);h=Math.max(1,r.height);dpr=Math.min(2,devicePixelRatio||1);canvas.width=Math.round(w*dpr);canvas.height=Math.round(h*dpr);if(oldW===1){cam.x=w/2;cam.y=h/2;}else{cam.x+=(w-oldW)/2;cam.y+=(h-oldH)/2;}schedule();}
  const observer=new ResizeObserver(resize);observer.observe(wrap);
  function loadImage(url,done){const im=new Image();im.onload=()=>{if(!disposed){done(im);schedule();}};im.onerror=()=>{if(!disposed)status.textContent='Не удалось загрузить изображение';};im.src=url;return im;}
  function portrait(t){const url=t.portrait;if(!url)return null;let entry=portraitCache.get(t.id);if(!entry||entry.url!==url){entry={url,im:safeImage(url)?loadImage(url,()=>{}):null};portraitCache.set(t.id,entry);if(portraitCache.size>250)portraitCache.delete(portraitCache.keys().next().value);}const im=entry.im;return im?.complete&&im.naturalWidth?im:null;}
  function draw(){
   ctx.setTransform(dpr,0,0,dpr,0,0);ctx.clearRect(0,0,w,h);
   const z=unit*cam.z,a=logical(0,0),b=logical(w,h),im=gesture?.kind==='image'?gesture.preview:state;
   const key=[w,h,dpr,cam.x,cam.y,cam.z,state.grid,picVersion,!!pic,im.image_x,im.image_y,im.image_w,im.image_h].join('|');
   if(layerKey!==key){layerKey=key;if(layer.width!==canvas.width||layer.height!==canvas.height){layer.width=canvas.width;layer.height=canvas.height;}layerCtx.setTransform(dpr,0,0,dpr,0,0);layerCtx.fillStyle='#d9cfb6';layerCtx.fillRect(0,0,w,h);
   if(pic&&pic.complete&&pic.naturalWidth){const p=screen(im.image_x,im.image_y);layerCtx.drawImage(pic,p.x,p.y,im.image_w*z,im.image_h*z);}
   layerCtx.strokeStyle='rgba(57,48,38,.25)';layerCtx.lineWidth=.8;layerCtx.beginPath();
   if(state.grid==='square'){for(let x=Math.floor(a.x);x<=b.x;x++){const p=screen(x,0).x;layerCtx.moveTo(p,0);layerCtx.lineTo(p,h);}for(let y=Math.floor(a.y);y<=b.y;y++){const p=screen(0,y).y;layerCtx.moveTo(0,p);layerCtx.lineTo(w,p);}}
   else{const rad=1/sqrt3,dy=rad*1.5;for(let row=Math.floor(a.y/dy)-2;row<=b.y/dy+2;row++){for(let col=Math.floor(a.x-row/2)-2;col<=b.x-row/2+2;col++){const p=screen(col+row/2,row*dy);for(let k=0;k<6;k++){const angle=(60*k-90)*Math.PI/180,xx=p.x+rad*z*Math.cos(angle),yy=p.y+rad*z*Math.sin(angle);if(!k)layerCtx.moveTo(xx,yy);else layerCtx.lineTo(xx,yy);}layerCtx.closePath();}}}
   layerCtx.stroke();
   }
   ctx.drawImage(layer,0,0,w,h);
   if(editingImage&&pic){const p=screen(im.image_x,im.image_y),ww=im.image_w*z,hh=im.image_h*z;ctx.strokeStyle='#2a647b';ctx.lineWidth=2;ctx.setLineDash([6,4]);ctx.strokeRect(p.x,p.y,ww,hh);ctx.setLineDash([]);ctx.fillStyle='#2a647b';ctx.fillRect(p.x+ww-6,p.y+hh-6,12,12);}
   for(const token of [...state.tokens.filter(t=>t.id!==gesture?.token?.id),...state.tokens.filter(t=>t.id===gesture?.token?.id)]){const t=gesture?.kind==='token'&&gesture.token.id===token.id?{...token,...gesture.preview}:{...token,...optimistic.get(token.id)?.position},p=screen(t.x,t.y),r=z*.40;if(p.x<-r-100||p.y<-r-100||p.x>w+r+100||p.y>h+r+100)continue;
    const colors={water:'#315d79',earth:'#647c45',fire:'#a24d39',air:'#af8b49',martial:'#565c68',avatar:'#79619a'};
    ctx.save();ctx.globalAlpha=t.hidden?.55:1;ctx.shadowColor='#19130f66';ctx.shadowBlur=6;ctx.beginPath();ctx.arc(p.x,p.y,r,0,Math.PI*2);ctx.fillStyle=colors[t.classId]||'#74624c';ctx.fill();ctx.shadowBlur=0;ctx.clip();const image=portrait(t);
    if(image){const crop=Math.min(image.naturalWidth,image.naturalHeight);ctx.drawImage(image,(image.naturalWidth-crop)/2,(image.naturalHeight-crop)/2,crop,crop,p.x-r,p.y-r,r*2,r*2);}else{ctx.fillStyle='#fff6e6';ctx.font='bold '+Math.max(9,r*.92)+'px system-ui';ctx.textAlign='center';ctx.textBaseline='middle';ctx.fillText((t.name||'?').trim().slice(0,1).toUpperCase(),p.x,p.y);}ctx.restore();
    ctx.beginPath();ctx.arc(p.x,p.y,r,0,Math.PI*2);ctx.lineWidth=t.movable?2.5:1.5;ctx.strokeStyle=t.movable?'#f7d58f':'#f1e5c8';ctx.stroke();ctx.font='600 '+clamp(z*.18,10,15)+'px system-ui';ctx.textAlign='center';ctx.textBaseline='top';ctx.lineWidth=3;ctx.strokeStyle='#292118';ctx.strokeText(t.name||'Фишка',p.x,p.y+r+4,Math.max(70,z*2.2));ctx.fillStyle='#fff8e7';ctx.fillText(t.name||'Фишка',p.x,p.y+r+4,Math.max(70,z*2.2));
   }
   const zoomLabel=Math.round(cam.z*100)+'%';if(zoomText.textContent!==zoomLabel)zoomText.textContent=zoomLabel;
  }
  function update(next){if(!next||disposed)return;const old=state;state={...old,...next};if(Object.hasOwn(next,'image')&&next.image_version!==picVersion){picVersion=next.image_version;pic=null;const v=picVersion,url=safeImage(next.image);if(url)loadImage(url,im=>{if(v===picVersion){pic=im;if(!cfg.hidden&&configMode==='settings')renderConfig();}});}schedule();if(!cfg.hidden&&configMode==='settings'&&!cfg.contains(document.activeElement)&&!gesture&&old.revision!==state.revision)renderConfig();}
  async function refresh(){if(disposed||pending||gesture||moving||queuedMoves.size||reading)return;reading=true;const seq=++req;try{const data=await api.call('map_view',{image_version:picVersion});if(!disposed&&seq===req&&!pending&&!gesture&&!moving&&!queuedMoves.size){update(data);status.textContent=api.archived()?'Архив · только просмотр':'Карта синхронизирована';}}catch(e){if(!disposed&&seq===req&&!moving&&!pending)status.textContent='Карта недоступна · '+(e.message||'ошибка');}finally{reading=false;}}
  async function mutate(action,args){if(disposed||api.archived())return;if(pending||moving||queuedMoves.size){status.textContent='Сначала завершится сохранение перемещения.';return;}pending=true;++req;status.textContent='Сохранение карты…';try{update(await api.call(action,{...args,image_version:picVersion}));status.textContent='Карта синхронизирована';}catch(e){status.textContent=e.message?.includes('MAP_CONFLICT')?'Карта изменилась. Повтори действие.':e.message||'Ошибка сохранения';}finally{pending=false;await refresh();}}
  // A drop is immediately visible locally. Serialize writes and coalesce further drops of the same token.
 function enqueueMove(token,position){
  const existing=optimistic.get(token.id),job={token_id:token.id,revision:existing?.revision??token.revision,position};
  optimistic.set(token.id,job);queuedMoves.set(token.id,job);++req;schedule();drainMoves();
 }
 async function drainMoves(){
  if(moving||pending||disposed)return;moving=true;status.textContent='Сохранение фишек…';let failure='';
  try{
   while(queuedMoves.size&&!disposed){
    const [id,job]=queuedMoves.entries().next().value;queuedMoves.delete(id);
    try{
     const data=await api.call('map_move',{token_id:id,revision:job.revision,...job.position,image_version:picVersion});
     if(disposed)return;update(data);
     const next=queuedMoves.get(id),confirmed=state.tokens.find(t=>t.id===id);
     if(confirmed&&gesture?.kind==='token'&&gesture.token.id===id)gesture.token={...gesture.token,revision:confirmed.revision};
     if(next&&confirmed){next.revision=confirmed.revision;}
     else if(next){queuedMoves.delete(id);optimistic.delete(id);}
     else if(optimistic.get(id)===job)optimistic.delete(id);
    }catch(e){
     if(disposed)return;queuedMoves.delete(id);optimistic.delete(id);
     if(gesture?.token?.id===id){gesture=null;canvas.style.cursor='grab';}
     failure=e.message?.includes('MAP_CONFLICT')?'Фишка изменена другим участником. Позиция обновлена.':'Не удалось сохранить перемещение фишки.';
    }
    schedule();
   }
  }finally{moving=false;if(!disposed){status.textContent=failure||'Карта синхронизирована';if(failure){await refresh();if(!disposed)status.textContent=failure;}else if(!gesture)refresh();}}
 }
 function setZoom(next,p={x:w/2,y:h/2}){const world=logical(p.x,p.y);cam.z=clamp(next,.2,3.5);cam.x=p.x-world.x*unit*cam.z;cam.y=p.y-world.y*unit*cam.z;schedule();}
  function hit(p){return [...state.tokens].reverse().find(t=>{const pos=optimistic.get(t.id)?.position||t,s=screen(pos.x,pos.y);return Math.hypot(p.x-s.x,p.y-s.y)<=unit*cam.z*.44;});}
  canvas.addEventListener('wheel',e=>{e.preventDefault();if(!gesture)setZoom(cam.z*Math.exp(-e.deltaY*.0015),point(e));},{passive:false});
  canvas.addEventListener('pointerdown',e=>{if(e.button!==0&&e.button!==1&&e.button!==2||gesture)return;const p=point(e),world=logical(p.x,p.y),t=hit(p);if(e.button===0&&placing&&!pending&&!moving&&!queuedMoves.size){const loc=snap(world.x,world.y,state.grid),selected=placing;placing=null;canvas.style.cursor='grab';mutate('map_place',{...selected,...loc});return;}
   if(e.button===0&&editingImage&&pic&&!pending&&!moving&&!queuedMoves.size&&!api.archived()){const a=screen(state.image_x,state.image_y),b=screen(state.image_x+state.image_w,state.image_y+state.image_h);if(Math.hypot(p.x-b.x,p.y-b.y)<15||(p.x>=a.x&&p.x<=b.x&&p.y>=a.y&&p.y<=b.y)){gesture={kind:'image',id:e.pointerId,start:world,original:{...state},preview:{...state},resize:Math.hypot(p.x-b.x,p.y-b.y)<15};}}
   if(!gesture&&e.button===0&&t&&t.movable&&!pending&&!api.archived()){const pos=optimistic.get(t.id)?.position||t;gesture={kind:'token',id:e.pointerId,token:t,start:p,offset:{x:pos.x-world.x,y:pos.y-world.y},preview:{x:pos.x,y:pos.y}};}
   if(!gesture)gesture={kind:'pan',id:e.pointerId,start:p,x:cam.x,y:cam.y};
   canvas.setPointerCapture(e.pointerId);canvas.style.cursor='grabbing';e.preventDefault();
  });
  canvas.addEventListener('pointermove',e=>{if(gesture?.id!==e.pointerId)return;const p=point(e),g=gesture;if(g.kind==='pan'){cam.x=g.x+p.x-g.start.x;cam.y=g.y+p.y-g.start.y;}else if(g.kind==='token'){if(Math.hypot(p.x-g.start.x,p.y-g.start.y)>3){g.moved=true;const a=logical(p.x,p.y);g.preview={x:clamp(a.x+g.offset.x,-4999,4999),y:clamp(a.y+g.offset.y,-4999,4999)};}}else{const a=logical(p.x,p.y),dx=a.x-g.start.x,dy=a.y-g.start.y;g.moved=true;if(g.resize){g.preview.image_w=clamp(g.original.image_w+dx,.25,1000);g.preview.image_h=clamp(g.original.image_h+dy,.25,1000);}else{g.preview.image_x=clamp(g.original.image_x+dx,-5000,5000);g.preview.image_y=clamp(g.original.image_y+dy,-5000,5000);}}schedule();});
  function end(e,cancel=false){if(gesture?.id!==e.pointerId)return;const g=gesture;gesture=null;canvas.style.cursor=placing?'crosshair':'grab';schedule();if(cancel||!g.moved)return;if(g.kind==='token'){const a=logical(point(e).x,point(e).y),position=snap(clamp(a.x+g.offset.x,-4999,4999),clamp(a.y+g.offset.y,-4999,4999),state.grid);const old=optimistic.get(g.token.id)?.position||g.token;if(position.x!==old.x||position.y!==old.y)enqueueMove(g.token,position);}if(g.kind==='image')mutate('map_image_transform',{revision:g.original.revision,x:g.preview.image_x,y:g.preview.image_y,w:g.preview.image_w,h:g.preview.image_h});}
  canvas.addEventListener('pointerup',e=>end(e));canvas.addEventListener('pointercancel',e=>end(e,true));canvas.addEventListener('lostpointercapture',e=>end(e,true));canvas.addEventListener('contextmenu',e=>e.preventDefault());
  canvas.addEventListener('dblclick',e=>{const t=hit(point(e));if(t)api.openToken?.(t);});
  const el=(tag,text)=>{const n=document.createElement(tag);if(text!=null)n.textContent=text;return n;};
  function renderConfig(){configMode='settings';
   cfg.replaceChildren();const gm=api.master(),title=el('strong','Настройка карты');cfg.append(title);
   const close=el('button','Закрыть');close.onclick=()=>{cfg.hidden=true;editingImage=false;schedule();};cfg.append(close);
   if(!gm){cfg.append(el('p',state.grid==='hex'?'Гексагональная сетка':'Квадратная сетка'));return;}
   const grid=el('select');for(const [v,l] of [['square','Квадраты'],['hex','Шестиугольники']]){const o=el('option',l);o.value=v;grid.append(o);}grid.value=state.grid;grid.disabled=api.archived();grid.onchange=()=>mutate('map_grid',{grid:grid.value,revision:state.revision});cfg.append(grid);
   const file=el('input');file.type='file';file.accept='image/png,image/jpeg,image/webp';file.disabled=api.archived();file.onchange=async()=>{const f=file.files[0];if(!f)return;try{if(f.size>30*1024*1024)throw Error('Файл больше 30 МБ');const image=await createImageBitmap(f),cn=document.createElement('canvas'),scale=Math.min(1,2048/Math.max(image.width,image.height));cn.width=Math.max(1,Math.round(image.width*scale));cn.height=Math.max(1,Math.round(image.height*scale));cn.getContext('2d').drawImage(image,0,0,cn.width,cn.height);image.close();let data=cn.toDataURL('image/webp',.82);if(data.length>2200000)data=cn.toDataURL('image/jpeg',.65);if(data.length>2200000)throw Error('Изображение слишком большое после сжатия');const center=logical(w/2,h/2),ww=20,hh=ww*cn.height/cn.width;await mutate('map_image',{image:data,revision:state.revision,x:Math.round(center.x-ww/2),y:Math.round(center.y-hh/2),w:ww,h:hh});}catch(e){status.textContent=e.message||'Не удалось открыть изображение';}};cfg.append(el('small','Загрузить фон (PNG, JPG, WebP)'),file);
   if(state.image_version>0&&pic){const dimensions={};for(const [k,label,key] of [['x','X','image_x'],['y','Y','image_y'],['w','Ширина в клетках','image_w'],['h','Высота в клетках','image_h']]){const l=el('label',label),i=el('input');i.type='number';i.step='.25';i.value=state[key];dimensions[k]=i;l.append(i);cfg.append(l);}
    const apply=el('button','Применить размер');apply.onclick=()=>mutate('map_image_transform',{revision:state.revision,...Object.fromEntries(Object.entries(dimensions).map(([k,v])=>[k,Number(v.value)]))});const move=el('button',editingImage?'Закончить настройку':'Подогнать на карте');move.onclick=()=>{editingImage=!editingImage;renderConfig();schedule();};const remove=el('button','Удалить фон');remove.onclick=()=>{if(confirm('Удалить изображение карты?'))mutate('map_image',{image:'',revision:state.revision,x:0,y:0,w:20,h:15});};for(const b of [apply,move,remove]){b.disabled=api.archived();cfg.append(b);}}
  }
  function placePanel(){configMode='place';editingImage=false;schedule();cfg.hidden=false;cfg.replaceChildren(el('strong','Фишки персонажей'));const close=el('button','Закрыть');close.onclick=()=>{cfg.hidden=true;placing=null;canvas.style.cursor='grab';};cfg.append(close);
   for(const subject of api.subjects()){const token=state.tokens.find(t=>t.kind===subject.kind&&t.subject===subject.subject);const button=el('button',(token?'Убрать: ':'Разместить: ')+subject.name);button.disabled=api.archived();button.onclick=()=>{if(token){mutate('map_remove',{token_id:token.id,revision:token.revision});cfg.hidden=true;}else{placing={kind:subject.kind,subject:subject.subject};cfg.hidden=true;canvas.style.cursor='crosshair';status.textContent='Нажми на клетку для размещения фишки';}};cfg.append(button);}
   if(!api.subjects().length)cfg.append(el('p','Сначала привяжи персонажа к кампании.'));
  }
  wrap.addEventListener('click',e=>{const a=e.target.closest('[data-map]')?.dataset.map;if(a==='plus')setZoom(cam.z*1.2);if(a==='minus')setZoom(cam.z/1.2);if(a==='center'){cam.x=w/2;cam.y=h/2;cam.z=1;schedule();}if(a==='settings'){cfg.hidden=configMode==='settings'?!cfg.hidden:false;if(!cfg.hidden)renderConfig();else{editingImage=false;schedule();}}if(a==='place'){if(!pending&&!moving&&!queuedMoves.size)placePanel();}});
  const timer=setInterval(refresh,4000);resize();refresh();return {refresh,interacting:()=>!!gesture||moving||pending||queuedMoves.size>0,saving:()=>moving||pending||queuedMoves.size>0,dispose(){disposed=true;++req;clearInterval(timer);observer.disconnect();cancelAnimationFrame(raf);host.replaceChildren();}};
 }
 return {mount,snap};
})();