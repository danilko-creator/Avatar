'use strict';
/* Camera is local; only map configuration and token coordinates are shared. */
window.AvatarTableMap=(()=>{
 const S=window.AvatarSizes;
 const clamp=(n,a,b)=>Math.min(b,Math.max(a,n)), unit=64, sqrt3=Math.sqrt(3);
 const safeImage=x=>typeof x==='string'&&/^data:image\/(?:png|jpeg|webp|gif);base64,[A-Za-z0-9+/]+=*$/.test(x)?x:'';
 function snap(x,y,grid){
  if(grid!=='hex')return {x:Math.floor(x)+.5,y:Math.floor(y)+.5};
  const r=1/sqrt3,q=x-y/(3*r),v=2*y/(3*r),s=-q-v;let iq=Math.round(q),iv=Math.round(v),is=Math.round(s);
  const dq=Math.abs(iq-q),dv=Math.abs(iv-v),ds=Math.abs(is-s);
  if(dq>dv&&dq>ds)iq=-iv-is;else if(dv>ds)iv=-iq-is;
  return {x:iq+iv/2,y:iv*1.5*r};
 }
 const conditions=[['blinded','Ослепление','#6b7280'],['charmed','Очарование','#db2777'],['deafened','Оглушение (слух)','#64748b'],['exhaustion','Истощение','#9a6324'],['frightened','Испуг','#9333ea'],['grappled','Захват','#b45309'],['incapacitated','Недееспособность','#374151'],['invisible','Невидимость','#0ea5e9'],['paralyzed','Паралич','#eab308'],['petrified','Окаменение','#78716c'],['poisoned','Отравление','#16a34a'],['prone','Сбит с ног','#ea580c'],['restrained','Опутанность','#0891b2'],['stunned','Ошеломление','#dc2626'],['unconscious','Без сознания','#4338ca']];
 const cleanPoint=p=>({x:Math.round(clamp(p.x,-4999,4999)*10000)/10000,y:Math.round(clamp(p.y,-4999,4999)*10000)/10000});
 const dist=(a,b,grid)=>{const x=b.x-a.x,y=b.y-a.y;return grid==='hex'?Math.max(Math.abs(x-y/sqrt3),Math.abs(2*y/sqrt3),Math.abs(x+y/sqrt3)):Math.max(Math.abs(x),Math.abs(y));};
 const routeFeet=(p,grid)=>Math.round(p.slice(1).reduce((n,b,i)=>n+dist(p[i],b,grid)*5,0)*10)/10;
 function tokenSnap(x,y,grid,t){
  if(grid!=='hex'&&S.width(t)%2===0)return {x:Math.round(x),y:Math.round(y)};
  return snap(x,y,grid)
 }
 function extendRoute(path,end,grid,t){const start=path[path.length-1],n=Math.min(300,Math.max(1,Math.round(dist(start,end,grid))));for(let i=1;i<=n&&path.length<300;i++){const p=cleanPoint(tokenSnap(start.x+(end.x-start.x)*i/n,start.y+(end.y-start.y)*i/n,grid,t)),last=path[path.length-1];if(Math.hypot(last.x-p.x,last.y-p.y)>.001){if(path.length>1&&Math.hypot(path[path.length-2].x-p.x,path[path.length-2].y-p.y)<.001)path.pop();else path.push(p);}}return path;}
 function proportional(w,h,dx,dy){const scale=clamp((w*(w+dx)+h*(h+dy))/(w*w+h*h),Math.max(.25/w,.25/h),Math.min(1000/w,1000/h));return {w:w*scale,h:h*scale};}
 function constrained(a,b,ctrl){if(!ctrl)return cleanPoint(b);const dx=b.x-a.x,dy=b.y-a.y,d=Math.max(Math.abs(dx),Math.abs(dy));return cleanPoint({x:a.x+(dx<0?-d:d),y:a.y+(dy<0?-d:d)});}
 const ringUnit=(z,t)=>z*Math.min(1,S.width(t));
 function ringMetrics(z,n){const count=Math.max(1,n),band=z*Math.min(.25/Math.sqrt(count),.58/count),gap=z*.018/Math.sqrt(count);return {band,gap,font:band*.75,extent:n?gap+n*(band+gap):0};}
 function drawRings(ctx,p,r,z,fx){const m=ringMetrics(z,fx.length);fx.forEach((c,i)=>{const rr=r+m.gap+m.band/2+i*(m.band+m.gap);ctx.save();ctx.strokeStyle=c[2];ctx.lineWidth=m.band;ctx.beginPath();ctx.arc(p.x,p.y,rr,0,Math.PI*2);ctx.stroke();ctx.translate(p.x,p.y);ctx.font='bold '+m.font+'px system-ui';ctx.textBaseline='middle';ctx.textAlign='center';const chars=[...c[1]],widths=chars.map(ch=>ctx.measureText(ch).width+m.font*.08),total=widths.reduce((a,b)=>a+b,0),scale=Math.min(1,Math.PI*1.65*rr/Math.max(total,.001));let cursor=-total*scale/2;for(let j=0;j<chars.length;j++){const advance=widths[j]*scale;ctx.save();ctx.rotate((cursor+advance/2)/rr);ctx.translate(0,-rr);ctx.scale(scale,1);ctx.fillStyle='#fff7e9';ctx.strokeStyle='#0009';ctx.lineWidth=m.font*.09;ctx.strokeText(chars[j],0,0);ctx.fillText(chars[j],0,0);ctx.restore();cursor+=advance;}ctx.restore();});}
 function drawingBounds(d){const p=d.points;return {l:Math.min(...p.map(v=>v.x)),r:Math.max(...p.map(v=>v.x)),t:Math.min(...p.map(v=>v.y)),b:Math.max(...p.map(v=>v.y))};}
 function drawingHit(d,p,tol){const b=drawingBounds(d),a=d.points[0],c=d.points[1];if(p.x<b.l-tol||p.x>b.r+tol||p.y<b.t-tol||p.y>b.b+tol)return false;
  if(d.kind==='rect')return true;
  if(d.kind==='ellipse'){const rx=(b.r-b.l)/2+tol,ry=(b.b-b.t)/2+tol;return ((p.x-(b.l+b.r)/2)/rx)**2+((p.y-(b.t+b.b)/2)/ry)**2<=1;}
  const pts=d.kind==='triangle'?[{x:(a.x+c.x)/2,y:a.y},c,{x:a.x,y:c.y}]:d.points,closed=d.kind==='triangle'||d.closed;let inside=false;
  for(let i=0;i<pts.length;i++){const u=pts[i],v=pts[(i+1)%pts.length];if(i===pts.length-1&&!closed)break;const dx=v.x-u.x,dy=v.y-u.y,k=clamp(((p.x-u.x)*dx+(p.y-u.y)*dy)/(dx*dx+dy*dy||1),0,1);if(Math.hypot(p.x-u.x-k*dx,p.y-u.y-k*dy)<=tol)return true;if(closed&&(u.y>p.y)!==(v.y>p.y)&&p.x<(v.x-u.x)*(p.y-u.y)/(v.y-u.y)+u.x)inside=!inside;}return inside;
 }
 function transformDrawing(d,dx,dy,resize,ctrl){const b=drawingBounds(d);if(!resize)return d.points.map(p=>cleanPoint({x:p.x+dx,y:p.y+dy}));const w=b.r-b.l,h=b.b-b.t;let sx=w>.0001?Math.max(.05,(w+dx)/w):1,sy=h>.0001?Math.max(.05,(h+dy)/h):1;if(ctrl){const k=Math.max(.05,(w*(w+dx)+h*(h+dy))/(w*w+h*h||1));sx=sy=k;}return d.points.map(p=>cleanPoint({x:b.l+(p.x-b.l)*sx,y:b.t+(p.y-b.t)*sy}));}
 // Exact squared Euclidean distance transform, at a bounded raster resolution.
function fogDistance(mask,width,height,feather){
 const n=width*height,dist=new Float32Array(n),max=Math.max(width,height),line=new Float32Array(max),out=new Float32Array(max),sites=new Int32Array(max),cuts=new Float64Array(max+1),INF=1e9;
 function edt(len){let k=0;sites[0]=0;cuts[0]=-Infinity;cuts[1]=Infinity;for(let q=1;q<len;q++){let p=sites[k],v=((line[q]+q*q)-(line[p]+p*p))/(2*(q-p));while(v<=cuts[k]&&k>0){p=sites[--k];v=((line[q]+q*q)-(line[p]+p*p))/(2*(q-p));}sites[++k]=q;cuts[k]=v;cuts[k+1]=Infinity;}k=0;for(let q=0;q<len;q++){while(cuts[k+1]<q)k++;const delta=q-sites[k];out[q]=delta*delta+line[sites[k]];}}
 for(let y=0;y<height;y++){const row=y*width;for(let x=0;x<width;x++)line[x]=mask[(row+x)*4+3]>0?0:INF;edt(width);dist.set(out.subarray(0,width),row);}
 for(let x=0;x<width;x++){for(let y=0;y<height;y++)line[y]=dist[y*width+x];edt(height);for(let y=0;y<height;y++){const i=(y*width+x)*4,t=Math.min(1,Math.sqrt(out[y])/feather);mask[i]=18;mask[i+1]=24;mask[i+2]=32;mask[i+3]=Math.round(255*(1-t*t*(3-2*t)));}}
 return mask;
}
function paintFeatherMask(raw,rawCtx,output,outCtx,w,h,radius,patches,enabled,screen){
 const scale=Math.min(1,Math.sqrt(480000/Math.max(1,w*h))),cw=Math.ceil(w*scale),ch=Math.ceil(h*scale),pad=Math.ceil(radius*scale)+3;
 raw.width=cw+2*pad;raw.height=ch+2*pad;rawCtx.setTransform(scale,0,0,scale,pad,pad);rawCtx.globalCompositeOperation='source-over';rawCtx.fillStyle='#121820';
 if(enabled)rawCtx.fillRect(-pad/scale,-pad/scale,raw.width/scale,raw.height/scale);
 for(const q of patches){const a=screen(q.l,q.t),b=screen(q.r,q.b);rawCtx.globalCompositeOperation=q.reveal?'destination-out':'source-over';rawCtx.fillRect(a.x,a.y,b.x-a.x,b.y-a.y);}
 rawCtx.globalCompositeOperation='source-over';rawCtx.setTransform(1,0,0,1,0,0);const pixels=rawCtx.getImageData(0,0,raw.width,raw.height);fogDistance(pixels.data,raw.width,raw.height,Math.max(1,radius*scale));rawCtx.putImageData(pixels,0,0);
 output.width=cw;output.height=ch;outCtx.drawImage(raw,-pad,-pad);
}

function mount(host,api){
  host.innerHTML='<div class="vtt-map"><canvas aria-label="Интерактивная карта"></canvas><div class="vtt-map-tools"><button data-map="minus" title="Отдалить">−</button><span data-map-zoom>100%</span><button data-map="plus" title="Приблизить">+</button><button data-map="center">Центр</button>'+(api.master()?'<button data-map="scenes" data-scene-name>Карты</button>':'')+'<button data-map="place">+ Фишка</button><button data-map="settings">Карта ⚙</button><button data-map="zones">Ауры и зоны</button><button data-map="quick">Действия</button><button data-map="conditions">Состояния</button><button data-map="structures">Зоны и конструкции</button>'+(api.master()?'<button data-map="reserve-log">Сводка</button><button class="vtt-eye" data-map="preview" data-preview-eye aria-pressed="false" aria-label="Вид игрока" title="Вид игрока"><svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12Z"/><circle cx="12" cy="12" r="3"/></svg></button>':'')+'</div><div class="vtt-preview-banner" data-preview-banner hidden><span></span><button data-map="preview">Выйти из вида игрока</button></div><div class="vtt-map-config" hidden></div><div class="vtt-map-hint">Колесо — масштаб · пустое поле — перемещение · перетащи свою фишку</div><div class="vtt-map-status" role="status">Подключение к карте…</div></div>';
  const wrap=host.firstElementChild,canvas=wrap.querySelector('canvas'),ctx=canvas.getContext('2d'),cfg=wrap.querySelector('.vtt-map-config'),status=wrap.querySelector('.vtt-map-status'),zoomText=wrap.querySelector('[data-map-zoom]');
  let state={grid:'square',tokens:[],image_version:-1,revision:0,image_x:0,image_y:0,image_w:20,image_h:15},cam={x:0,y:0,z:1},w=1,h=1,dpr=1,gesture=null,pending=false,disposed=false,req=0,pic=null,picVersion=-1,portraitCache=new Map(),placing=null,editingImage=false,configMode='settings',raf=0,reading=false,moving=false,queuedMoves=new Map(),optimistic=new Map(),layerKey='',layer=document.createElement('canvas'),layerCtx=layer.getContext('2d'),tool='select',color='#b45309',poly=[],hover=null,selectedToken=null,measure=null,holdTimer=null,animations=new Map(),lastRoute=null,closing=false,selectedDrawing=null,drawingPreview=null,sceneChoice=null,drawLayer='drawing',visibleLayers=new Set(['decoration','drawing','actors','gm','pins']),fogCanvas=document.createElement('canvas'),fogCtx=fogCanvas.getContext('2d'),fogKey='',pinPlace=false,previewUser=null,previewReturn=null,previewBusy=false,rawFog=document.createElement('canvas'),rawFogCtx=rawFog.getContext('2d',{willReadFrequently:true}),lightingCanvas=document.createElement('canvas'),lightingCtx=lightingCanvas.getContext('2d'),lightingKey='',lightDataRevision=0;
  const master=()=>api.master()&&!previewUser,readonly=()=>api.archived()||!!previewUser;
  const sceneArgs=()=>state.scene_id?{scene_id:state.scene_id}:{},readScene=()=>previewUser?{preview_user:previewUser}:master()&&sceneChoice?{scene_id:sceneChoice}:{};
  const logical=(x,y)=>({x:(x-cam.x)/(unit*cam.z),y:(y-cam.y)/(unit*cam.z)}),screen=(x,y)=>({x:cam.x+x*unit*cam.z,y:cam.y+y*unit*cam.z});
  const point=e=>{const r=canvas.getBoundingClientRect();return {x:e.clientX-r.left,y:e.clientY-r.top};};
  const schedule=()=>{if(!disposed&&!raf)raf=requestAnimationFrame(()=>{raf=0;draw();});};
  function resize(){const r=wrap.getBoundingClientRect();const oldW=w,oldH=h;w=Math.max(1,r.width);h=Math.max(1,r.height);dpr=Math.min(2,devicePixelRatio||1);canvas.width=Math.round(w*dpr);canvas.height=Math.round(h*dpr);if(oldW===1){cam.x=w/2;cam.y=h/2;}else{cam.x+=(w-oldW)/2;cam.y+=(h-oldH)/2;}schedule();}
  const observer=new ResizeObserver(resize);observer.observe(wrap);
  function loadImage(url,done){const im=new Image();im.onload=()=>{if(!disposed){done(im);schedule();}};im.onerror=()=>{if(!disposed)status.textContent='Не удалось загрузить изображение';};im.src=url;return im;}
  function portrait(t){const url=t.portrait;if(!url)return null;let entry=portraitCache.get(t.id);if(!entry||entry.url!==url){entry={url,im:safeImage(url)?loadImage(url,()=>{}):null};portraitCache.set(t.id,entry);if(portraitCache.size>250)portraitCache.delete(portraitCache.keys().next().value);}const im=entry.im;return im?.complete&&im.naturalWidth?im:null;}
  const fxUI=window.AvatarConditions.create({slot:api.fxSlot,wrap,canvas,get:()=>state,master,readonly,mutate,select:()=>{chooseTool('select');closePanel()},openToken:showToken,button:controlButton,canPick:()=>!gesture&&!reserve&&tool==='select'&&!placing&&!editingImage,metrics:ringMetrics,point,logical,schedule,hit,openCalc:openReserve});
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
   function drawShape(d){const pts=d.points||[];if(pts.length<2)return;const a=screen(pts[0].x,pts[0].y),b=screen(pts[1].x,pts[1].y);ctx.save();ctx.strokeStyle=d.color||color;ctx.fillStyle=(d.color||color)+'22';ctx.lineWidth=2.5;ctx.lineJoin='round';ctx.lineCap='round';ctx.beginPath();if(d.kind==='rect')ctx.rect(a.x,a.y,b.x-a.x,b.y-a.y);else if(d.kind==='ellipse')ctx.ellipse((a.x+b.x)/2,(a.y+b.y)/2,Math.abs(b.x-a.x)/2||.01,Math.abs(b.y-a.y)/2||.01,0,0,Math.PI*2);else if(d.kind==='triangle'){ctx.moveTo((a.x+b.x)/2,a.y);ctx.lineTo(b.x,b.y);ctx.lineTo(a.x,b.y);ctx.closePath();}else{pts.forEach((v,i)=>{const p=screen(v.x,v.y);if(!i)ctx.moveTo(p.x,p.y);else ctx.lineTo(p.x,p.y);});if(d.closed)ctx.closePath();}if(d.closed||['rect','ellipse','triangle'].includes(d.kind))ctx.fill();ctx.stroke();ctx.restore();}
   for(const d of [...(state.drawings||[])].sort((a,b)=>['decoration','drawing','gm'].indexOf(a.layer)-['decoration','drawing','gm'].indexOf(b.layer))){if(!visibleLayers.has(d.layer||'drawing'))continue;ctx.save();if(d.layer==='gm')ctx.globalAlpha=.55;drawShape(gesture?.kind==='editDrawing'&&gesture.drawing.id===d.id?{...d,points:gesture.points}:drawingPreview?.id===d.id?drawingPreview:d);ctx.restore();}
   const marked=gesture?.kind==='editDrawing'?{...gesture.drawing,points:gesture.points}:drawingPreview?.id===selectedDrawing?drawingPreview:(state.drawings||[]).find(d=>d.id===selectedDrawing);if(marked&&marked.editable&&visibleLayers.has(marked.layer||'drawing')){const b=drawingBounds(marked),a=screen(b.l,b.t),c=screen(b.r,b.b);ctx.save();ctx.strokeStyle='#17678c';ctx.lineWidth=1.5;ctx.setLineDash([5,3]);ctx.strokeRect(a.x-3,a.y-3,c.x-a.x+6,c.y-a.y+6);ctx.setLineDash([]);for(const p of [{x:c.x,y:c.y}]){ctx.fillStyle='#fff7e9';ctx.fillRect(p.x-4,p.y-4,8,8);ctx.strokeRect(p.x-4,p.y-4,8,8);}ctx.restore();}
   if(gesture?.kind==='draw')drawShape({kind:tool,points:gesture.points,color});
   if(poly.length)drawShape({kind:'poly',points:hover?[...poly,hover]:poly,color});
   function drawPath(points,feet){if(!points||points.length<2)return;ctx.save();ctx.strokeStyle='#167c9b';ctx.lineWidth=3;ctx.setLineDash([6,4]);ctx.beginPath();points.forEach((v,i)=>{const p=screen(v.x,v.y);i?ctx.lineTo(p.x,p.y):ctx.moveTo(p.x,p.y);});ctx.stroke();ctx.setLineDash([]);for(const v of points){const p=screen(v.x,v.y);ctx.beginPath();ctx.arc(p.x,p.y,3,0,Math.PI*2);ctx.fillStyle='#167c9b';ctx.fill();}const p=screen(points.at(-1).x,points.at(-1).y);ctx.font='bold 13px system-ui';const label=feet+' фт.',ww=ctx.measureText(label).width;ctx.fillStyle='#fff7e9';ctx.fillRect(p.x+10,p.y-25,ww+14,23);ctx.fillStyle='#17465c';ctx.textAlign='left';ctx.textBaseline='middle';ctx.fillText(label,p.x+17,p.y-13);ctx.restore();}
   if(gesture?.kind==='route')drawPath(gesture.path,routeFeet(gesture.path,state.grid));else if(lastRoute)drawPath(lastRoute.points,lastRoute.feet);
   if(measure)drawPath(measure.points,measure.feet??routeFeet(measure.points,state.grid));
   for(const [id,a] of animations){const t=Math.max(0,(performance.now()-a.start)/a.duration);if(t>=1||!Number.isFinite(t)){animations.delete(id);continue;}const n=t*(a.points.length-1),i=Math.floor(n),u=a.points[i],v=a.points[i+1];a.position={x:u.x+(v.x-u.x)*(n-i),y:u.y+(v.y-u.y)*(n-i)};schedule();}
   if(editingImage&&pic){const p=screen(im.image_x,im.image_y),ww=im.image_w*z,hh=im.image_h*z;ctx.strokeStyle='#2a647b';ctx.lineWidth=2;ctx.setLineDash([6,4]);ctx.strokeRect(p.x,p.y,ww,hh);ctx.setLineDash([]);ctx.fillStyle='#2a647b';ctx.fillRect(p.x+ww-6,p.y+hh-6,12,12);}
   drawLighting();if(state.structures?.length)window.AvatarReserve.structures(ctx,screen,z,state);reserve?.paint(ctx,screen,z);drawFog();drawBarriers();
   if(visibleLayers.has('pins'))for(const pin of state.pins||[]){const p=screen(pin.x,pin.y),r=Math.max(7,Math.min(16,z*.22));ctx.save();ctx.globalAlpha=pin.visible?1:.55;ctx.fillStyle='#b77928';ctx.strokeStyle='#fff2ca';ctx.lineWidth=1.5;ctx.beginPath();ctx.moveTo(p.x,p.y+r);ctx.lineTo(p.x-r,p.y);ctx.lineTo(p.x,p.y-r);ctx.lineTo(p.x+r,p.y);ctx.closePath();ctx.fill();ctx.stroke();ctx.fillStyle='#352519';ctx.font='600 11px system-ui';ctx.textAlign='center';ctx.fillText(pin.name,p.x,p.y-r-5,130);ctx.restore();}
   paintObjects18(ctx,screen,z);const live176=state.tokens.map(t=>({...t,...optimistic.get(t.id)?.position,...animations.get(t.id)?.position,...(gesture?.token?.id===t.id?gesture.preview:null)}));
   fxUI.paintZones(ctx,screen,z,live176.filter(t=>visibleLayers.has(t.layer||'actors')));
   const visible=[];for(const token of [...state.tokens.filter(t=>t.id!==gesture?.token?.id),...state.tokens.filter(t=>t.id===gesture?.token?.id)]){const t=gesture?.kind==='token'&&gesture.token.id===token.id?{...token,...gesture.preview}:{...token,...optimistic.get(token.id)?.position,...animations.get(token.id)?.position},p=screen(t.x,t.y),r=z*.40*S.width(t)*(S.rank(t)===1?.86:1);if(!visibleLayers.has(t.layer||'actors')||p.x<-r-100||p.y<-r-100||p.x>w+r+100||p.y>h+r+100)continue;fxUI.augment(t,live176);const fx=(t.effects||[]).map(id=>conditions.find(c=>c[0]===id)).filter(Boolean);visible.push({t,p,r,fx});}

   fxUI.reset();
   for(const {t,p,r} of visible)if(fxUI.marked(t.id)){ctx.save();ctx.strokeStyle='#ff8928';ctx.lineWidth=5;ctx.beginPath();ctx.arc(p.x,p.y,r+6,0,Math.PI*2);ctx.stroke();ctx.restore()}
   // Every ring is painted before any token, regardless of token order.
   for(const {t,p,r,fx} of visible){ctx.save();ctx.globalAlpha=t.hidden||t.layer==='gm'?.55:1;drawRings(ctx,p,r,ringUnit(z,t),fxUI.rings(t,p,r,ringUnit(z,t),fx));ctx.restore();}
   for(const {t,p,r} of visible){
    reserve?.outline(ctx,t,p,r);const colors={water:'#315d79',earth:'#647c45',fire:'#a24d39',air:'#af8b49',martial:'#565c68',avatar:'#79619a'};
    ctx.save();ctx.globalAlpha=t.hidden||t.layer==='gm'?.55:1;ctx.shadowColor='#19130f66';ctx.shadowBlur=6;ctx.beginPath();ctx.arc(p.x,p.y,r,0,Math.PI*2);ctx.fillStyle=colors[t.classId]||'#74624c';ctx.fill();ctx.shadowBlur=0;ctx.clip();const image=portrait(t);
    if(image){const crop=Math.min(image.naturalWidth,image.naturalHeight);ctx.drawImage(image,(image.naturalWidth-crop)/2,(image.naturalHeight-crop)/2,crop,crop,p.x-r,p.y-r,r*2,r*2);}else{ctx.fillStyle='#fff6e6';ctx.font='bold '+Math.max(9,r*.92)+'px system-ui';ctx.textAlign='center';ctx.textBaseline='middle';ctx.fillText((t.name||'?').trim().slice(0,1).toUpperCase(),p.x,p.y);}ctx.restore();
    ctx.beginPath();ctx.arc(p.x,p.y,r,0,Math.PI*2);ctx.lineWidth=t.movable?2.5:1.5;ctx.strokeStyle=t.movable?'#f7d58f':'#f1e5c8';ctx.stroke();
   }
   for(const {t,p,r,fx} of visible){
    ctx.font='600 '+clamp(z*.18,10,15)+'px system-ui';ctx.textAlign='center';ctx.textBaseline='top';ctx.lineWidth=3;ctx.strokeStyle='#292118';ctx.strokeText(t.name||'Фишка',p.x,p.y+r+ringMetrics(ringUnit(z,t),fx.length).extent+5,Math.max(70,z*2.2));ctx.fillStyle='#fff8e7';ctx.fillText(t.name||'Фишка',p.x,p.y+r+ringMetrics(ringUnit(z,t),fx.length).extent+5,Math.max(70,z*2.2));

    const info=api.tokenInfo?.(t)||t;
    const hp=info.hp,max=info.maxHp;if(Number.isFinite(hp)&&Number.isFinite(max)&&max>0&&(hp<max||selectedToken===t.id)){const bw=Math.max(22,r*2),yy=p.y-r-14-ringMetrics(ringUnit(z,t),fx.length).extent;ctx.fillStyle='#7f2929';ctx.fillRect(p.x-bw/2,yy,bw,7);ctx.fillStyle='#32a05d';ctx.fillRect(p.x-bw/2,yy,bw*clamp(hp/max,0,1),7);ctx.strokeStyle='#fff7e9';ctx.lineWidth=1;ctx.strokeRect(p.x-bw/2,yy,bw,7);ctx.font='bold 10px system-ui';ctx.fillStyle='#292118';ctx.textBaseline='bottom';ctx.fillText(hp+'/'+max,p.x,yy-1);}
   }
   paintFX18(ctx,screen,z,w,h,gesture,schedule,live176.filter(t=>visibleLayers.has(t.layer||'actors')));const sceneLabel=wrap.querySelector('[data-scene-name]');if(sceneLabel)sceneLabel.textContent=state.scene_name||'Карты';const zoomLabel=Math.round(cam.z*100)+'%';if(zoomText.textContent!==zoomLabel)zoomText.textContent=zoomLabel;
  }

 // Current visibility is computed by the server. Never reconstruct it from hidden geometry on a player client.
 function cellRect(c){const x=(Math.floor(c/20001)-10000)/2,y=(c%20001-10000)/2,a=screen(x,y),b=screen(x+.5,y+.5);return {x:a.x,y:a.y,w:b.x-a.x,h:b.y-a.y};}
 function paintCells(context,cells,style,mode='source-over'){
  context.globalCompositeOperation=mode;context.fillStyle=style;
  for(const c of cells||[]){const r=cellRect(c);if(r.x+r.w<0||r.y+r.h<0||r.x>w||r.y>h)continue;context.fillRect(Math.floor(r.x*dpr)/dpr,Math.floor(r.y*dpr)/dpr,(Math.ceil((r.x+r.w)*dpr)-Math.floor(r.x*dpr))/dpr,(Math.ceil((r.y+r.h)*dpr)-Math.floor(r.y*dpr))/dpr);}
  context.globalCompositeOperation='source-over';
 }
 function barrierSegment(b){return {kind:b.kind,open:b.opened,a:{x:b.ax,y:b.ay},b:{x:b.bx,y:b.by}};}
 const geom=()=>window.AvatarMapLightingGeometry;
 let lightDraft=null;
 function displayedLights(){
  const lights=state.lights||[];
  if(!master()||!lightDraft||cfg.hidden||configMode!=='light-edit')return lights;
  return lightDraft.id?lights.map(l=>l.id===lightDraft.id?lightDraft:l):[...lights,lightDraft];
 }
 function lightHit(p){
  let nearest=null,limit=Math.max(10,8*cam.z);
  for(const l of displayedLights()){
   const q=screen(l.x,l.y),d=Math.hypot(q.x-p.x,q.y-p.y);
   if(d<=limit){nearest=l;limit=d;}
  }
  return nearest;
 }
 function drawLighting(){
  if(master() || !state.dynamic_vision){
   const night=state.ambient==='night',dusk=state.ambient==='dusk';
   ctx.save();if(night||dusk){ctx.fillStyle=night?'rgba(10,18,44,.81)':'rgba(105,49,59,.41)';ctx.fillRect(0,0,w,h);}
   const walls=[...(state.barriers||[]),...(state.collision_edges||[])].map(barrierSegment),sources=[...displayedLights().filter(l=>l.enabled&&l.brightness>0),...state.tokens.filter(t=>t.portable_on&&t.layer!=='gm').map(t=>({...t,...(gesture?.kind==='token'&&gesture.token.id===t.id?gesture.preview:optimistic.get(t.id)?.position||animations.get(t.id)?.position),radius_feet:t.portable_feet,brightness:1,color:'#ffdb8a'}))];
   for(const l of sources){const r=l.radius_feet/5,p=screen(l.x,l.y),rad=r*unit*cam.z;if(!rad)continue;const poly=geom()?.polygon(l,r,walls)||[];if(!poly.length)continue;ctx.save();ctx.beginPath();poly.forEach((v,i)=>{const q=screen(v.x,v.y);i?ctx.lineTo(q.x,q.y):ctx.moveTo(q.x,q.y);});ctx.closePath();ctx.clip();const grad=ctx.createRadialGradient(p.x,p.y,0,p.x,p.y,rad);grad.addColorStop(0,l.color);grad.addColorStop(.38,l.color+"aa");grad.addColorStop(1,l.color+'00');ctx.globalAlpha=l.brightness*(night?.95:dusk?.72:.42);ctx.fillStyle=grad;ctx.fillRect(p.x-rad,p.y-rad,rad*2,rad*2);ctx.restore();}
   ctx.restore();return;
  }
  const key=[lightDataRevision,w,h,dpr,cam.x,cam.y,cam.z].join('|');
  if(key!==lightingKey){
   lightingKey=key;lightingCanvas.width=canvas.width;lightingCanvas.height=canvas.height;lightingCtx.setTransform(dpr,0,0,dpr,0,0);lightingCtx.fillStyle='#121820';lightingCtx.fillRect(0,0,w,h);
   paintCells(lightingCtx,state.explored_cells,'#fff','destination-out');paintCells(lightingCtx,state.explored_cells,'rgba(18,24,32,.76)');
   paintCells(lightingCtx,state.visible_cells,'#fff','destination-out');
   const shade=state.ambient==='night'?.74:state.ambient==='dusk'?.39:0;
   if(shade)paintCells(lightingCtx,state.visible_cells,(state.ambient==='dusk'?'rgba(105,49,59,':'rgba(10,18,44,')+shade+')');
   // Soften the server's half-cell intensities inside its visibility mask.
   if(state.lighting_tints?.length){
    const surface=document.createElement('canvas');surface.width=canvas.width;surface.height=canvas.height;
    const glow=surface.getContext('2d');glow.setTransform(dpr,0,0,dpr,0,0);
    lightingCtx.save();lightingCtx.beginPath();
    for(const t of state.lighting_tints){
     const rgb=[1,3,5].map(i=>parseInt(t.color.slice(i,i+2),16));
     const alpha=(state.ambient==='night'?.94:state.ambient==='dusk'?.72:.42)*clamp((t.strength-1)/7,0,1);
     paintCells(glow,t.cells,'rgba('+rgb.join(',')+','+alpha+')');
     for(const id of t.cells){const r=cellRect(id);lightingCtx.rect(r.x,r.y,r.w,r.h);}
    }
    lightingCtx.clip();lightingCtx.filter='blur('+Math.min(48,unit*cam.z*dpr*.29)+'px)';
    lightingCtx.drawImage(surface,0,0,w,h);lightingCtx.restore();
   }
  }
  ctx.drawImage(lightingCanvas,0,0,w,h);
 }
 function drawBarriers(){const list=state.barriers||[];ctx.save();for(const b of list){if(!master()&&b.kind!=='door')continue;const a=screen(b.ax,b.ay),c=screen(b.bx,b.by);ctx.strokeStyle=b.kind==='wall'?'#534138':b.kind==='window'?'#4aa6cf':b.locked?'#ad4135':b.opened?'#72ab65':'#b9894b';ctx.lineWidth=(b.kind==='wall'?5:4)*cam.z;ctx.lineCap='round';ctx.setLineDash(b.opened?[5*cam.z,5*cam.z]:[]);ctx.beginPath();ctx.moveTo(a.x,a.y);ctx.lineTo(c.x,c.y);ctx.stroke();ctx.setLineDash([]);if(b.kind==='door'){ctx.fillStyle='#fff1cd';ctx.font='bold '+11*cam.z+'px system-ui';ctx.textAlign='center';ctx.fillText(b.locked?'Заперта':b.opened?'Открыта':'Дверь',(a.x+c.x)/2,(a.y+c.y)/2-7*cam.z);}}
  if(master()){for(const l of displayedLights()){const p=screen(l.x,l.y);
   if(l===lightDraft){
    ctx.beginPath();ctx.arc(p.x,p.y,11*cam.z,0,Math.PI*2);ctx.strokeStyle='#fff4c5';ctx.lineWidth=2*cam.z;ctx.stroke();
   }
   ctx.beginPath();ctx.arc(p.x,p.y,7*cam.z,0,Math.PI*2);ctx.fillStyle=l.enabled?l.color:'#6d7074';ctx.fill();ctx.strokeStyle='#504133';ctx.lineWidth=1.5*cam.z;ctx.stroke();}}
  if(gesture?.kind==='barrier'){const [a,b]=gesture.points.map(v=>screen(v.x,v.y));ctx.strokeStyle='#ba7834';ctx.lineWidth=4*cam.z;ctx.setLineDash([5*cam.z,4*cam.z]);ctx.beginPath();ctx.moveTo(a.x,a.y);ctx.lineTo(b.x,b.y);ctx.stroke();}ctx.restore();
 }
 function barrierHit(world){return [...(state.barriers||[])].reverse().find(b=>(master()||b.kind==='door')&&geom()?.distanceToSegment(world,barrierSegment(b))<=Math.max(.12,9/(unit*cam.z)));}
 function field(label,value,min,max,step=1,type='number'){const l=el('label',label),n=el('input');n.type=type;n.value=value;if(type==='number'){n.min=min;n.max=max;n.step=step===.01&&Math.abs(value*100-Math.round(value*100))>1e-7?'any':step;}l.append(n);return [l,n];}
 function check(label,value){const l=el('label',label),n=el('input');n.type='checkbox';n.checked=!!value;n.style.width='auto';l.append(n);return [l,n];}
 function validInputs(...inputs){return inputs.every(n=>n.reportValidity());}
 function showBarrier(b){configMode='barrier-edit';cfg.hidden=false;cfg.replaceChildren(el('strong',({wall:'Стена',door:'Дверь',window:'Окно'})[b.kind]));if(master()&&!readonly()){
   const [a,ax]=field('Начало X',b.ax,-4999,4999,.01),[c,ay]=field('Начало Y',b.ay,-4999,4999,.01),[d,bx]=field('Конец X',b.bx,-4999,4999,.01),[e,by]=field('Конец Y',b.by,-4999,4999,.01),[o,opened]=check('Открыта',b.opened),[l,locked]=check('Заперта',b.locked);cfg.append(a,c,d,e);if(b.kind==='door'){cfg.append(o,l);locked.onchange=()=>{if(locked.checked)opened.checked=false;};opened.onchange=()=>{if(opened.checked)locked.checked=false;};}
   cfg.append(controlButton('Сохранить препятствие',async()=>{if(validInputs(ax,ay,bx,by)&&await mutate('map_barrier_save',{barrier_id:b.id,revision:b.revision,kind:b.kind,ax:+ax.value,ay:+ay.value,bx:+bx.value,by:+by.value,opened:opened.checked,locked:locked.checked}))showWalls();}),controlButton('Удалить препятствие',async()=>{if(confirm('Удалить препятствие?')&&await mutate('map_barrier_delete',{barrier_id:b.id,revision:b.revision}))showWalls();}));}
  if(b.kind==='door')cfg.append(controlButton(b.locked?'Дверь заперта':b.opened?'Закрыть дверь':'Открыть дверь',async()=>{if(await mutate('map_door_toggle',{barrier_id:b.id,revision:b.revision}))closePanel();},readonly()||b.locked));cfg.append(controlButton('Закрыть',closePanel));
 }
 function alignOpening(kind,a,b){
   let best=.24;
   const result={kind,ax:a.x,ay:a.y,bx:b.x,by:b.y};
   if(kind==='wall')return result;
   for(const w of state.barriers||[]){
    if(w.kind!=='wall')continue;
    const dx=w.bx-w.ax,dy=w.by-w.ay,len=Math.hypot(dx,dy);
    const project=p=>clamp(((p.x-w.ax)*dx+(p.y-w.ay)*dy)/(len*len),0,1);
    let u=project(a),v=project(b);
    const error=Math.max(geom().distanceToSegment(a,barrierSegment(w)),geom().distanceToSegment(b,barrierSegment(w)));
    if(error>best||Math.abs(u-v)*len<.05||Math.abs((b.x-a.x)*dy-(b.y-a.y)*dx)>.4*len*Math.hypot(b.x-a.x,b.y-a.y))continue;
    best=error;
    const edge=t=>t*len<.05?0:(1-t)*len<.05?1:t;
    u=edge(u);v=edge(v);
    Object.assign(result,{ax:w.ax+u*dx,ay:w.ay+u*dy,bx:w.ax+v*dx,by:w.ay+v*dy,wall_id:w.id,wall_revision:w.revision});
   }
   return result;
 }
 function showWalls(){if(!master())return;configMode='walls';cfg.hidden=false;cfg.replaceChildren(el('strong','Стены и препятствия'),el('small','Выбери тип и протяни сегмент по карте. Ctrl — привязка к целым клеткам.'));for(const [kind,name] of [['wall','Стена'],['door','Дверь'],['window','Окно']])cfg.append(controlButton('+ '+name,()=>{chooseTool('barrier-'+kind);cfg.hidden=true;},readonly()));const list=el('details'),title=el('summary','Уже существующие объекты ('+(state.barriers||[]).length+')');list.append(title);cfg.append(list);for(const b of state.barriers||[])list.append(controlButton((b.kind==='wall'?'Стена':b.kind==='door'?'Дверь':'Окно')+' · '+Number(b.ax).toFixed(1)+', '+Number(b.ay).toFixed(1),()=>showBarrier(b)));cfg.append(controlButton('Курсор',()=>{chooseTool('select');closePanel();}));}
 function showLight(l){if(!master())return;configMode='light-edit';cfg.hidden=false;cfg.replaceChildren(el('strong','Источник света'));const [a,x]=field('X',l.x,-4999,4999,.01),[b,y]=field('Y',l.y,-4999,4999,.01),[c,r]=field('Радиус (фт.)',l.radius_feet,5,150,1),[d,power]=field('Яркость (%)',Math.round(l.brightness*100),0,100,1),[e,color]=field('Цвет',l.color,0,0,1,'color'),[g,on]=check('Включён',l.enabled);const slider=el('input');slider.type='range';slider.min=0;slider.max=100;slider.step=1;slider.value=power.value;
 slider.title='Яркость (%)';
 lightDraft={...l};schedule();
 const preview=()=>{
  if(readonly()||configMode!=='light-edit'||cfg.hidden)return;
  const number=(input,old)=>input.value!==''&&input.validity?.valid!==false?+input.value:old;
  lightDraft={...l,x:number(x,l.x),y:number(y,l.y),radius_feet:number(r,l.radius_feet),brightness:number(power,100*l.brightness)/100,color:color.value,enabled:on.checked};
  schedule();
 };
 for(const input of [x,y,r,power,slider,color,on]){input.disabled=readonly();input.oninput=preview;}
 on.onchange=preview;
 slider.oninput=()=>{power.value=slider.value;preview();};
 power.oninput=()=>{slider.value=power.value;preview();};
 cfg.append(g,d,slider,e,c,a,b,el('small',readonly()?'Только просмотр':'Изменения видны на карте сразу. Нажми «Сохранить свет», чтобы их увидели игроки.'),
 controlButton('Сохранить свет',async()=>{if(validInputs(x,y,r,power)&&await mutate('map_light_save',{...(l.id?{light_id:l.id,revision:l.revision}:{}),x:+x.value,y:+y.value,radius_feet:+r.value,brightness:+power.value/100,color:color.value,enabled:on.checked}))showLights();},readonly()));if(l.id)cfg.append(controlButton('Удалить свет',async()=>{if(confirm('Удалить источник?')&&await mutate('map_light_delete',{light_id:l.id,revision:l.revision}))showLights();},readonly()));cfg.append(controlButton(readonly()?'Закрыть':'Отмена',closePanel));}
 function showLights(){if(!master())return;lightDraft=null;schedule();configMode='lights';cfg.hidden=false;cfg.replaceChildren(el('strong','Динамическое освещение'));const [a,on]=check('Включить индивидуальную видимость',state.dynamic_vision),ambient=makeSelect([['day','День'],['dusk','Вечер'],['night','Ночь']],state.ambient||'day',()=>{});cfg.append(a,el('small','Общее освещение'),ambient,controlButton('Применить освещение',async()=>{if(await mutate('map_lighting_settings',{enabled:on.checked,ambient:ambient.value,revision:state.lighting_revision??0}))showLights();},readonly()),controlButton('+ Источник света',()=>{chooseTool('light-place');cfg.hidden=true;},readonly()));for(const l of state.lights||[])cfg.append(controlButton((l.enabled?'● ':'○ ')+l.radius_feet+' фт. · '+Number(l.x).toFixed(1)+', '+Number(l.y).toFixed(1),()=>showLight(l)));cfg.append(controlButton('Сбросить исследованные области',async()=>{if(confirm('Сбросить память исследования всех игроков на этой карте?')&&await mutate('map_exploration_reset',{}))showLights();},readonly()),controlButton('Курсор',()=>{chooseTool('select');closePanel();}));}
 function portableControls(t,container,after){const [a,on]=check('Переносной источник света',t.portable_on),[b,r]=field('Радиус освещения (фт.)',t.portable_feet??20,5,150,1);container.append(a,b,controlButton('Применить источник света',async()=>{if(validInputs(r)&&await mutate('map_portable_light',{token_id:t.id,revision:t.revision,enabled:on.checked,radius_feet:+r.value}))after();},readonly()));}
 function showSight(t){configMode='sight-edit';cfg.hidden=false;cfg.replaceChildren(el('strong',t.name||'Персонаж'));if(master()){const [a,r]=field('Радиус обзора (фт.)',t.sight_feet??60,5,150,1),[b,d]=field('Зрение в темноте (фт.)',t.dark_feet??0,0,150,1);cfg.append(a,b,controlButton('Сохранить зрение',async()=>{if(validInputs(r,d)&&await mutate('map_sight',{token_id:t.id,revision:t.revision,sight_feet:+r.value,dark_feet:+d.value}))showVision();},readonly()));}if(master()||t.own&&t.kind==='player')portableControls(t,cfg,()=>showVision());cfg.append(controlButton('Закрыть',closePanel));}
 function showVision(){configMode='vision';cfg.hidden=false;cfg.replaceChildren(el('strong',master()?'Зрение и переносные источники':'Переносной источник света'));const ts=state.tokens.filter(t=>master()||t.own&&t.kind==='player');if(!ts.length)cfg.append(el('p','Сначала размести фишку персонажа на активной карте.'));for(const t of ts)cfg.append(controlButton(t.name||'Персонаж',()=>showSight(t)));cfg.append(controlButton('Закрыть',closePanel));}

  function drawFog(){
   if(!state.fog_enabled&&gesture?.kind!=='fog')return;
   const patches=state.fog||[],key=JSON.stringify([w,h,dpr,cam.x,cam.y,cam.z,state.fog_enabled,patches]);
   if(key!==fogKey){
    fogKey=key;
    // Smoothstep distance field: no abrupt alpha edge, rounded contours on concave/convex corners.
    const radius=clamp(unit*cam.z*.60,28,72);
    paintFeatherMask(rawFog,rawFogCtx,fogCanvas,fogCtx,w,h,radius,patches,state.fog_enabled,screen);
   }
   ctx.save();ctx.globalAlpha=master()?.57:1;ctx.drawImage(fogCanvas,0,0,w,h);ctx.restore();
   if(gesture?.kind==='fog'){const [a,b]=gesture.points.map(p=>screen(p.x,p.y));ctx.save();ctx.strokeStyle=tool==='fog-reveal'?'#6ee7b7':'#f87171';ctx.lineWidth=2;ctx.setLineDash([5,4]);ctx.strokeRect(a.x,a.y,b.x-a.x,b.y-a.y);ctx.restore();}
  }
  function update(next){if(!next||disposed)return;const old=state;if(next.scene_id&&old.scene_id!==next.scene_id){const keep=configMode==='scenes'&&!cfg.hidden;chooseTool('select');closePanel();animations.clear();optimistic.clear();cam={x:w/2,y:h/2,z:1};layerKey=fogKey='';if(keep){configMode='scenes';cfg.hidden=false;}}if(old.scene_id!==next.scene_id)fxUI.cancelQ();state={...old,...next};sync18(old);lightDataRevision++;fxUI.update();if(next.fxMessage)fxUI.pop(next.fxMessage);
   if(configMode==='structure'&&JSON.stringify(old.structures)!==JSON.stringify(state.structures)){const b=state.structures?.find(o=>o.id===structureSelected);if(b)showStructure(b);else closePanel()}
   if(reserve){const actor=state.tokens.find(t=>t.id===reserve.id);if(!reserve.validFor(actor)||old.grid!==state.grid){closePanel();if(actor&&!readonly())showToken(actor.id)}else reserve.draw()}
   const placeButton=wrap.querySelector('[data-map="place"]');if(placeButton)placeButton.hidden=!master()&&!!state.gm_place_only;if(master()&&state.scene_id)sceneChoice=state.scene_id;if(configMode==='scenes'&&!cfg.hidden&&!cfg.contains(document.activeElement)&&JSON.stringify(old.scenes)!==JSON.stringify(state.scenes))showScenes();for(const t of state.tokens){const prev=old.tokens.find(x=>x.id===t.id);if(prev&&(prev.x!==t.x||prev.y!==t.y)&&t.route?.length>1&&!optimistic.has(t.id))animateRoute(t.id,t.route);}if(configMode==='token'&&!cfg.hidden&&!cfg.contains(document.activeElement)&&selectedToken)showToken(selectedToken);if(configMode==='draw'&&!cfg.hidden&&JSON.stringify(old.drawings)!==JSON.stringify(state.drawings))drawTools();if(selectedDrawing&&configMode==='drawing-edit'&&!cfg.hidden&&!gesture&&!pending&&!cfg.contains(document.activeElement)&&JSON.stringify(old.drawings)!==JSON.stringify(state.drawings))showDrawing(selectedDrawing);if(Object.hasOwn(next,'image')&&next.image_version!==picVersion){picVersion=next.image_version;pic=null;const v=picVersion,url=safeImage(next.image);if(url)loadImage(url,im=>{if(v===picVersion){pic=im;if(!cfg.hidden&&configMode==='settings')renderConfig();}});}schedule();if(!cfg.hidden&&configMode==='settings'&&!cfg.contains(document.activeElement)&&!gesture&&old.revision!==state.revision)renderConfig();}
  async function refresh(){if(disposed||previewBusy||pending||gesture||moving||queuedMoves.size||reading)return;reading=true;const seq=++req;try{const data=await api.call('map_view',{...readScene(),image_version:picVersion});if(!disposed&&seq===req&&!pending&&!gesture&&!moving&&!queuedMoves.size){update(data);status.textContent=previewUser?'Вид игрока · только просмотр':readonly()?'Архив · только просмотр':'Карта синхронизирована';}}catch(e){if(!disposed&&seq===req&&!moving&&!pending)status.textContent='Карта недоступна · '+(e.message||'ошибка');}finally{reading=false;}}
  function closePanel(){clearReserve();lightDraft=null;pinPlace=false;cfg.hidden=true;selectedDrawing=null;selectedToken=null;placing=null;editingImage=false;configMode='';schedule();}
  async function mutate(action,args){if(disposed||previewBusy||readonly()||!state.scene_id)return false;if(pending||moving||queuedMoves.size){status.textContent='Сначала завершится сохранение перемещения.';return false;}pending=true;++req;status.textContent='Сохранение карты…';try{update(await api.call(action,{...sceneArgs(),...args,image_version:picVersion}));status.textContent='Карта синхронизирована';return true;}catch(e){status.textContent=e.message?.includes('MOVE_LIMIT')?'Недостаточно перемещения.':e.message?.includes('FLOOR_DUPLICATE')?'На этаже уже есть эта фишка.':e.message?.includes('OUT_OF_REACH')?'Подойди ближе.':e.message?.includes('ACTION_ALREADY_USED')?'Действие уже потрачено или бой приостановлен.':e.message?.includes('MAP_SIZE_BLOCKED')?'Для увеличения отодвинь фишку от стены.':e.message?.includes('RESERVE_CONFLICT')?'Лист или цели изменились. Проверь расчёт ещё раз.':e.message?.includes('RESERVE_LIMIT')?'Недостаточно резерва или превышена нагрузка.':e.message?.includes('DOOR_LOCKED')?'Дверь заперта.':e.message?.includes('MAP_GM_PLACE')?'Размещать фишки здесь может только мастер.':e.message?.includes('MAP_CONFLICT')?'Карта изменилась. Повтори действие.':e.message||'Ошибка сохранения';return false;}finally{pending=false;await refresh();}}
  // A drop is immediately visible locally. Serialize writes and coalesce further drops of the same token.
 function animateRoute(id,points){animations.set(id,{points,start:performance.now(),duration:Math.min(5000,Math.max(220,(points.length-1)*180)),position:points[0]});schedule();}
 function enqueueMove(token,position,route=null){
  const existing=optimistic.get(token.id),job={token_id:token.id,revision:existing?.revision??token.revision,position,route};
  optimistic.set(token.id,job);queuedMoves.set(token.id,job);++req;schedule();drainMoves();
 }
 async function drainMoves(){
  if(moving||pending||disposed)return;moving=true;status.textContent='Сохранение фишек…';let failure='';
  try{
   while(queuedMoves.size&&!disposed){
    const [id,job]=queuedMoves.entries().next().value;queuedMoves.delete(id);
    try{
     const data=await api.call('map_move',{stop_at_wall:true,free:master()&&free18,token_id:id,revision:job.revision,...job.position,...(job.route?{route:job.route}:{}),...sceneArgs(),image_version:picVersion});
     if(disposed)return;update(data);
     const next=queuedMoves.get(id),confirmed=state.tokens.find(t=>t.id===id);
     if(confirmed&&gesture?.kind==='token'&&gesture.token.id===id)gesture.token={...gesture.token,revision:confirmed.revision};
     if(confirmed&&job.route&&Math.hypot(confirmed.x-job.position.x,confirmed.y-job.position.y)>.0002){
      animations.delete(id);lastRoute=null;
     }
     if(next&&confirmed){next.revision=confirmed.revision;}
     else if(next){queuedMoves.delete(id);optimistic.delete(id);}
     else if(optimistic.get(id)===job)optimistic.delete(id);
    }catch(e){
     if(disposed)return;queuedMoves.delete(id);optimistic.delete(id);animations.delete(id);
     if(gesture?.token?.id===id){const pointer=gesture.id;gesture=null;clearTimeout(holdTimer);if(canvas.hasPointerCapture(pointer))canvas.releasePointerCapture(pointer);canvas.style.cursor='grab';}
     failure=e.message?.includes('FLOOR_DUPLICATE')?'На другом этаже уже есть эта фишка.':e.message?.includes('PENDING_STRIKE')?'Сначала завершите атаку.':e.message?.includes('MAP_BLOCKED')?'Движение заблокировано препятствием.':e.message?.includes('MAP_CONFLICT')?'Фишка изменена другим участником. Позиция обновлена.':'Не удалось сохранить перемещение фишки.';
    }
    schedule();
   }
  }finally{moving=false;if(!disposed){status.textContent=failure||'Карта синхронизирована';if(failure){await refresh();if(!disposed)status.textContent=failure;}else if(!gesture)refresh();}}
 }
 function setZoom(next,p={x:w/2,y:h/2}){const world=logical(p.x,p.y);cam.z=clamp(next,.2,3.5);cam.x=p.x-world.x*unit*cam.z;cam.y=p.y-world.y*unit*cam.z;schedule();}
  function ruler(g,p){
   const a=g.firstToken,b=hit(p);
   if(!a&&!b)return {points:g.points};
   const u=a||g.points[0],v=b||g.points[1],d=Math.hypot(v.x-u.x,v.y-u.y);
   const ra=a?S.width(a)/2:0,rb=b?S.width(b)/2:0;
   const along=n=>({x:u.x+(v.x-u.x)*n/(d||1),y:u.y+(v.y-u.y)*n/(d||1)});
   const start=Math.min(d,ra);
   return {points:[along(start),along(Math.max(start,d-rb))],feet:Math.round(Math.max(0,d-ra-rb)*50)/10}
  }
  function hit(p){return [...state.tokens].reverse().find(t=>{if(!visibleLayers.has(t.layer||'actors'))return false;const pos=animations.get(t.id)?.position||optimistic.get(t.id)?.position||t,s=screen(pos.x,pos.y);return Math.hypot(p.x-s.x,p.y-s.y)<=unit*cam.z*.40*S.width(t);});}
  canvas.addEventListener('wheel',e=>{e.preventDefault();if(!gesture)setZoom(cam.z*Math.exp(-e.deltaY*.0015),point(e));},{passive:false});
  canvas.addEventListener('pointerdown',e=>{if(e.button!==0&&e.button!==1&&e.button!==2||gesture||previewBusy||!state.scene_id)return;const p=point(e),world=logical(p.x,p.y),t=hit(p);lastRoute=null;if(e.button===0&&reserve){gesture={kind:'rs-aim',id:e.pointerId};canvas.setPointerCapture(e.pointerId);reserve.aim(world);e.preventDefault();return;}if(e.button===0&&master()&&!readonly()&&tool.startsWith('barrier-')){const v=e.ctrlKey?{x:Math.round(world.x),y:Math.round(world.y)}:cleanPoint(world);gesture={kind:'barrier',id:e.pointerId,start:p,points:[v,v]};canvas.setPointerCapture(e.pointerId);e.preventDefault();return;}if(e.button===0&&master()&&!readonly()&&tool==='light-place'){chooseTool('select');showLight({x:+cleanPoint(world).x.toFixed(2),y:+cleanPoint(world).y.toFixed(2),radius_feet:20,brightness:.75,color:'#ffdb8a',enabled:true});return;}if(e.button===0&&tool==='select'&&!t&&!placing&&!editingImage&&!pinPlace){const position=snap(world.x,world.y,state.grid);
   const build=state.structures?.find(b=>b.cells.some(q=>Math.hypot(q.x-position.x,q.y-position.y)<.01));
   if(build){showStructure(build);e.preventDefault();return}
   const lamp=master()&&lightHit(p);
   if(lamp){if(lamp!==lightDraft){chooseTool('select');showLight(lamp);}e.preventDefault();return;}
   const b=barrierHit(world);if(b){showBarrier(b);return;}}if(e.button===0&&pinPlace&&master()&&!readonly()){pinPlace=false;showPin({x:world.x,y:world.y,name:'',description:'',visible:false});return;}if(e.button===0&&tool==='select'&&!t&&visibleLayers.has('pins')){const pin=[...(state.pins||[])].reverse().find(q=>{const v=screen(q.x,q.y);return Math.hypot(v.x-p.x,v.y-p.y)<16;});if(pin){showPin(pin);return;}}if(e.button===0&&['fog-reveal','fog-hide'].includes(tool)&&master()&&!readonly()){gesture={kind:'fog',id:e.pointerId,start:p,points:[cleanPoint(world),cleanPoint(world)]};canvas.setPointerCapture(e.pointerId);e.preventDefault();return;}if(e.button===0&&tool==='poly'&&!readonly()){const a=cleanPoint(world);if(poly.length>=3&&Math.hypot(p.x-screen(poly[0].x,poly[0].y).x,p.y-screen(poly[0].x,poly[0].y).y)<14){finishPoly(true);}else if(poly.length<300)poly.push(a);schedule();return;}if(e.button===0&&tool!=='select'&&tool!=='poly'&&(!readonly()||tool==='measure')){const a=cleanPoint(world);gesture={kind:tool==='measure'?'measure':'draw',firstToken:t,id:e.pointerId,start:p,points:[tool==='measure'?cleanPoint(snap(a.x,a.y,state.grid)):a,a]};canvas.setPointerCapture(e.pointerId);e.preventDefault();return;}if(e.button===0&&placing&&!pending&&!moving&&!queuedMoves.size){const loc=snap(world.x,world.y,state.grid),selected=placing;placing=null;canvas.style.cursor='grab';mutate('map_place',{...selected,...loc});return;}
   if(e.button===0&&editingImage&&pic&&!state.background_locked&&!pending&&!moving&&!queuedMoves.size&&!readonly()){const a=screen(state.image_x,state.image_y),b=screen(state.image_x+state.image_w,state.image_y+state.image_h);if(Math.hypot(p.x-b.x,p.y-b.y)<15||(p.x>=a.x&&p.x<=b.x&&p.y>=a.y&&p.y<=b.y)){gesture={kind:'image',id:e.pointerId,start:world,original:{...state},preview:{...state},resize:Math.hypot(p.x-b.x,p.y-b.y)<15};}}
   if(!gesture&&e.button===0&&tool==='select'&&!t&&!pending&&!moving&&!queuedMoves.size&&!readonly()){const d=(state.drawings||[]).find(x=>x.id===selectedDrawing&&x.editable&&visibleLayers.has(x.layer||'drawing')),bounds=d?drawingBounds(d):null,handle=bounds?screen(bounds.r,bounds.b):null,resize=!!handle&&Math.hypot(p.x-handle.x,p.y-handle.y)<=12;const target=resize?d:[...(state.drawings||[])].reverse().find(x=>x.editable&&visibleLayers.has(x.layer||'drawing')&&drawingHit(x,world,8/(unit*cam.z)));if(target){selectedDrawing=target.id;selectedToken=null;gesture={kind:'editDrawing',id:e.pointerId,drawing:target,points:target.points,start:world,startScreen:p,resize};showDrawing(target.id);}}if(!gesture&&e.button===0&&t&&t.movable&&!pending&&!readonly()){const pos=optimistic.get(t.id)?.position||animations.get(t.id)?.position||t,wasAnimating=animations.has(t.id);animations.delete(t.id);gesture={kind:'token',id:e.pointerId,token:t,start:p,pressedAt:performance.now(),allowRoute:!wasAnimating&&!moving&&!optimistic.has(t.id),origin:{x:pos.x,y:pos.y},offset:{x:pos.x-world.x,y:pos.y-world.y},preview:{x:pos.x,y:pos.y}};}
   if(!gesture)gesture={kind:'pan',id:e.pointerId,start:p,x:cam.x,y:cam.y,token:t};if(gesture.kind==='token'&&gesture.allowRoute){const g=gesture;holdTimer=setTimeout(()=>activateRoute(g),450);}
   canvas.setPointerCapture(e.pointerId);canvas.style.cursor='grabbing';e.preventDefault();
  });
  function activateRoute(g){if(gesture!==g||g.kind!=='token'||g.moved||!g.allowRoute)return false;clearTimeout(holdTimer);g.kind='route';g.path=[cleanPoint(g.token)];status.textContent='Маршрут: веди курсор по клеткам';schedule();return true;}
  function stopAtWall(from,to,token){
   const walls=[...(state.barriers||[]),...(state.collision_edges||[])].map(barrierSegment).filter(geom().blocksMove);
   const at=t=>({x:from.x+(to.x-from.x)*t,y:from.y+(to.y-from.y)*t});
   const safe=t=>{
    const p=at(t),line={a:from,b:p};
    return walls.every(s=>{
     const r=Math.min(.40*S.width(token),geom().distanceToSegment(from,s));
     const clearance=Math.max(0,r-1e-9);
     return geom().canMove(from,p,[s],clearance)&&geom().distanceToSegment(s.a,line)>=clearance&&geom().distanceToSegment(s.b,line)>=clearance;
    });
   };
   if(!walls.length||safe(1))return to;
   let lo=0,hi=1;
   for(let i=0;i<26;i++){const mid=(lo+hi)/2;if(safe(mid))lo=mid;else hi=mid;}
   return cleanPoint(at(lo));
  }
  function dragTarget(g,p){
   const a=logical(p.x,p.y);
   return cleanPoint({x:a.x+g.offset.x,y:a.y+g.offset.y});
  }
  // Sweep only the new part of the drag. Keep bends required by the server.
  function advanceDrag(g,p,release=false){
   const checkWall=(a,b)=>stopAtWall(a,b,g.token);
   const from=g.preview,target=dragTarget(g,p);
   const path=g.trail??=[cleanPoint(g.origin)];
   let next=checkWall(from,target);
   if(release&&next===target){
    const cell=cleanPoint(tokenSnap(target.x,target.y,state.grid,g.token));
    const near=[...(state.barriers||[]),...(state.collision_edges||[])].map(barrierSegment)
     .some(s=>geom().blocksMove(s)&&geom().distanceToSegment(target,s)<1.12);
    if(!near&&checkWall(next,cell)===cell)next=cell;
   }
   if(next.x===from.x&&next.y===from.y)return;
   // A shortcut may only replace a bend if the entire token fits.
   while(path.length>1&&checkWall(path.at(-2),next)===next)path.pop();next=clipped18(g.token,[...path,next]).pts.at(-1);
   if(path.length===300){status.textContent='Отпусти фишку, чтобы сохранить длинный путь.';return;}
   if(next.x!==path.at(-1).x||next.y!==path.at(-1).y)path.push(next);
   g.preview=next;
  }
  function dropPoint(g,p){
   const checkWall=(a,b)=>stopAtWall(a,b,g.token);
   const target=dragTarget(g,p),contact=checkWall(g.origin,target);
   if(contact!==target)return contact;
   const cell=cleanPoint(tokenSnap(target.x,target.y,state.grid,g.token));
   // Never snap backwards into the starting cell beside a barrier.
   if(checkWall(g.origin,cell)!==cell)return target;
   if(Math.hypot(cell.x-g.origin.x,cell.y-g.origin.y)<.71){
    const near=[...(state.barriers||[]),...(state.collision_edges||[])].map(barrierSegment)
     .some(s=>geom().blocksMove(s)&&geom().distanceToSegment(target,s)<1.12);
    if(near)return target;
   }
   return cell;
  }
  function routePoint(g,p){
   const checkWall=(a,b)=>stopAtWall(a,b,g.token);
   const target=dragTarget(g,p);
   if(g.contact){g.path.pop();g.contact=false;}
   const path=g.path,prior=path.length;
   extendRoute(path,cleanPoint(tokenSnap(target.x,target.y,state.grid,g.token)),state.grid,g.token);
   for(let i=1;i<path.length;i++){
    const start=path[i-1],stop=checkWall(start,path[i]);
    if(stop===path[i])continue;
    path.length=i;
    const end=checkWall(start,target);
    const finish=end!==target||Math.hypot(target.x-start.x,target.y-start.y)<Math.hypot(stop.x-start.x,stop.y-start.y)?end:stop;
    if(Math.hypot(finish.x-start.x,finish.y-start.y)>.0001){path.push(finish);g.contact=true;}
    break;
   }
   if(prior===1&&path.length===1&&Math.hypot(p.x-g.start.x,p.y-g.start.y)>3){
    const q=dropPoint(g,p);
    if(Math.hypot(q.x-g.origin.x,q.y-g.origin.y)>.0001){path.push(q);g.contact=true;}
   }
   path.splice(0,path.length,...clipped18(g.token,path).pts);g.moved=path.length>1;
  }
  canvas.addEventListener('pointermove',e=>{const p=point(e);
   if(!gesture&&tool==='select'&&!placing&&!editingImage&&!pinPlace&&master())canvas.style.cursor=!hit(p)&&lightHit(p)?'pointer':'grab';
   if(tool==='poly'&&poly.length){hover=cleanPoint(logical(p.x,p.y));schedule();}if(gesture?.id!==e.pointerId)return;const g=gesture;if(g.kind==='rs-aim'){reserve?.aim(logical(p.x,p.y));return;}if(g.kind==='token'&&g.allowRoute&&!g.moved&&performance.now()-g.pressedAt>=450)activateRoute(g);if(g.kind==='barrier'){const v=logical(p.x,p.y);g.points[1]=e.ctrlKey?{x:Math.round(v.x),y:Math.round(v.y)}:cleanPoint(v);}else if(g.kind==='fog'){g.points[1]=cleanPoint(logical(p.x,p.y));g.moved=Math.hypot(p.x-g.start.x,p.y-g.start.y)>3;}else if(g.kind==='editDrawing'){const a=logical(p.x,p.y);g.moved=Math.hypot(p.x-g.startScreen.x,p.y-g.startScreen.y)>3;g.points=transformDrawing(g.drawing,a.x-g.start.x,a.y-g.start.y,g.resize,e.ctrlKey);}else if(g.kind==='route'){routePoint(g,p);}else if(g.kind==='draw'||g.kind==='measure'){const a=cleanPoint(logical(p.x,p.y));g.moved=Math.hypot(p.x-g.start.x,p.y-g.start.y)>3;if(g.kind==='measure'){g.points[1]=cleanPoint(snap(a.x,a.y,state.grid));measure=ruler(g,p);}else if(tool==='free'){if(g.points.length<300&&Math.hypot(a.x-g.points.at(-1).x,a.y-g.points.at(-1).y)>.035)g.points.push(a);}else g.points[1]=constrained(g.points[0],a,e.ctrlKey&&['rect','triangle','ellipse'].includes(tool));}else if(g.kind==='pan'){cam.x=g.x+p.x-g.start.x;cam.y=g.y+p.y-g.start.y;g.moved=Math.hypot(p.x-g.start.x,p.y-g.start.y)>3;}else if(g.kind==='token'){if(g.moved||Math.hypot(p.x-g.start.x,p.y-g.start.y)>3){
    clearTimeout(holdTimer);g.moved=true;
    for(const sample of e.getCoalescedEvents?.()||[])advanceDrag(g,point(sample));
    advanceDrag(g,p);
   }}else{const a=logical(p.x,p.y),dx=a.x-g.start.x,dy=a.y-g.start.y;g.moved=true;if(g.resize){g.preview.image_w=clamp(g.original.image_w+dx,.25,1000);g.preview.image_h=clamp(g.original.image_h+dy,.25,1000);if(e.ctrlKey){const size=proportional(g.original.image_w,g.original.image_h,dx,dy);g.preview.image_w=size.w;g.preview.image_h=size.h;}}else{g.preview.image_x=clamp(g.original.image_x+dx,-5000,5000);g.preview.image_y=clamp(g.original.image_y+dy,-5000,5000);}}schedule();});
  function end(e,cancel=false){if(gesture?.id!==e.pointerId)return;const g=gesture;gesture=null;clearTimeout(holdTimer);canvas.style.cursor=placing||tool!=='select'?'crosshair':'grab';schedule();if(g.kind==='rs-aim')return;if(cancel){measure=null;status.textContent='Перемещение отменено';return;}if(g.kind==='barrier'){const a=g.points[0],v=logical(point(e).x,point(e).y),b=e.ctrlKey?{x:Math.round(v.x),y:Math.round(v.y)}:cleanPoint(v);if(Math.hypot(a.x-b.x,a.y-b.y)>.05){mutate('map_barrier_save',alignOpening(tool.slice(8),a,b));if(tool!=='barrier-wall')chooseTool('select');}return;}if(g.kind==='fog'){const a=g.points[0],p=point(e),b=cleanPoint(logical(p.x,p.y));if(Math.abs(a.x-b.x)>.02&&Math.abs(a.y-b.y)>.02)mutate('map_fog_patch',{l:Math.min(a.x,b.x),r:Math.max(a.x,b.x),t:Math.min(a.y,b.y),b:Math.max(a.y,b.y),reveal:tool==='fog-reveal'});return;}if(g.kind==='editDrawing'){const p=point(e),a=logical(p.x,p.y);if(g.moved||Math.hypot(p.x-g.startScreen.x,p.y-g.startScreen.y)>3){const points=transformDrawing(g.drawing,a.x-g.start.x,a.y-g.start.y,g.resize,e.ctrlKey);saveDrawing(g.drawing,{points});}return;}if(g.kind==='measure'){measure=ruler(g,point(e));return;}if(g.kind==='draw'){if(g.moved)mutate('map_draw',{kind:tool,points:g.points,color,layer:drawLayer,closed:['rect','triangle','ellipse'].includes(tool)});return;}if(g.kind==='route'){routePoint(g,point(e));if(g.path.length>1){const position=g.path.at(-1);lastRoute={points:g.path,feet:routeFeet(g.path,state.grid)};animateRoute(g.token.id,g.path);enqueueMove(g.token,position,g.path);}else showToken(g.token.id);return;}if(g.kind==='token'&&!g.moved&&Math.hypot(point(e).x-g.start.x,point(e).y-g.start.y)>3)g.moved=true;if(!g.moved){if(g.token)showToken(g.token.id);else if(g.kind==='pan'&&e.button===0&&tool==='select'&&!placing&&!editingImage){closePanel();if(!closing){closing=true;Promise.resolve(api.onBlank?.()).catch(e=>{status.textContent=e.message||'Не удалось закрыть окно';}).finally(()=>closing=false);}}return;}if(g.kind==='token'){advanceDrag(g,point(e),true);
    const position=g.preview,old=optimistic.get(g.token.id)?.position||g.token;
    if(position.x!==old.x||position.y!==old.y)enqueueMove(g.token,position,g.trail.length>2?g.trail:null);}if(g.kind==='image')mutate('map_image_transform',{revision:g.original.revision,x:g.preview.image_x,y:g.preview.image_y,w:g.preview.image_w,h:g.preview.image_h});}
  canvas.addEventListener('pointerup',e=>end(e));canvas.addEventListener('pointercancel',e=>end(e,true));canvas.addEventListener('lostpointercapture',e=>end(e,true));canvas.addEventListener('contextmenu',e=>e.preventDefault());
  canvas.addEventListener('dblclick',e=>{if(previewUser||previewBusy||tool!=='select'||placing||editingImage)return;const t=hit(point(e));if(t)api.openToken?.(t);});
  const el=(tag,text)=>{const n=document.createElement(tag);if(text!=null)n.textContent=text;return n;};
  function chooseTool(next){if(reserve||configMode==='rs-log')closePanel();pinPlace=false;selectedDrawing=null;tool=next;placing=null;editingImage=false;poly=[];hover=null;measure=null;lastRoute=null;canvas.style.cursor=next==='select'?'grab':'crosshair';schedule();}
 function finishPoly(closed){const pts=poly;poly=[];hover=null;if(pts.length>=(closed?3:2))mutate('map_draw',{kind:'poly',points:pts,color,layer:drawLayer,closed});schedule();}
 const drawingNames={rect:'Прямоугольник',triangle:'Треугольник',ellipse:'Эллипс',line:'Прямая',free:'Свободная линия',poly:'Ломаная / многоугольник'};
 async function saveDrawing(d,patch){if(pending||moving||queuedMoves.size||disposed||readonly())return;const next={...d,...patch};drawingPreview=next;schedule();const ok=await mutate('map_edit_drawing',{drawing_id:d.id,revision:d.revision,points:next.points,color:next.color,closed:next.closed});drawingPreview=null;if(selectedDrawing===d.id&&configMode==='drawing-edit'&&!cfg.hidden)showDrawing(d.id);schedule();return ok;}
 function showDrawing(id){const d=(state.drawings||[]).find(x=>x.id===id&&(x.editable||master()&&x.manageable));if(!d||readonly()){closePanel();return;}selectedDrawing=id;selectedToken=null;configMode='drawing-edit';cfg.hidden=false;cfg.replaceChildren(el('strong',drawingNames[d.kind]||'Рисунок'),el('small','Перетаскивай фигуру, чтобы переместить. Нижний правый маркер — размер, Ctrl сохраняет пропорции.'));const c=el('input');c.type='color';c.value=d.color;const label=el('label','Цвет');label.append(c);c.disabled=!d.editable;c.onchange=()=>saveDrawing(d,{color:c.value});cfg.append(label);if(master())layerControls(d,'drawing');if(d.kind==='poly'&&d.points.length>=3){const b=el('button',d.closed?'Разомкнуть':'Замкнуть');b.disabled=!d.editable;b.onclick=()=>saveDrawing(d,{closed:!d.closed});cfg.append(b);}const del=el('button','Удалить рисунок');del.disabled=!d.editable;del.onclick=()=>eraseDrawing(d);const done=el('button','Закрыть');done.onclick=closePanel;cfg.append(del,done);schedule();}
 async function eraseDrawing(d){if(pending||moving||queuedMoves.size||readonly())return;if(await mutate('map_erase',{drawing_id:d.id,revision:d.revision})){if(selectedDrawing===d.id)closePanel();else if(configMode==='draw'&&!cfg.hidden)drawTools();}}
 function drawTools(){configMode='draw';cfg.hidden=false;cfg.replaceChildren(el('strong','Рисование на поле'));const c=el('input');c.type='color';c.value=color;c.oninput=()=>{color=c.value;};cfg.append(c);if(master()){const l=makeSelect([['drawing','Рисунки'],['decoration','Декорации'],['gm','Скрытый слой мастера']],drawLayer,v=>drawLayer=v);cfg.append(l);}else drawLayer='drawing';for(const [k,label] of [['select','Курсор'],['rect','Прямоугольник / квадрат'],['triangle','Треугольник'],['ellipse','Эллипс / круг'],['line','Прямая'],['free','Свободная линия'],['poly','Ломаная / многоугольник']]){const b=el('button',(tool===k?'✓ ':'')+label);b.disabled=readonly()&&k!=='select';b.onclick=()=>{chooseTool(k);drawTools();};cfg.append(b);}const end=el('button','Завершить ломаную'),close=el('button','Замкнуть фигуру');end.onclick=()=>finishPoly(false);close.onclick=()=>finishPoly(true);cfg.append(end,close,el('small','Ctrl — равные ширина и высота. Многоугольник: щёлкай по вершинам, замкни первой точкой или кнопкой.'));for(const d of state.drawings||[]){if(d.editable||master()&&d.manageable){const b=el('button','Выбрать: '+(drawingNames[d.kind]||'Рисунок'));b.style.borderLeft='5px solid '+d.color;b.disabled=readonly();b.onclick=()=>{chooseTool('select');showDrawing(d.id);};cfg.append(b);}}const done=el('button','Закрыть / курсор');done.onclick=()=>{chooseTool('select');cfg.hidden=true;};cfg.append(done);}
 let structureSelected=null;
 function showStructures(){
  chooseTool('select');closePanel();configMode='structures';cfg.hidden=false;
  cfg.replaceChildren(el('strong','Зоны и конструкции на карте'));
  if(!state.structures?.length)cfg.append(el('small','На видимой части поля нет зон и конструкций.'));
  for(const b of state.structures||[])cfg.append(controlButton((b.type||'Конструкция')+' · '+b.cells.length+' кл.',()=>showStructure(b)));
  cfg.append(controlButton('Закрыть',closePanel))
 }
 function showStructure(b){
  chooseTool('select');closePanel();configMode='structure';structureSelected=b.id;cfg.hidden=false;
  cfg.replaceChildren(el('strong',b.type||'Конструкция'),el('small',(b.creator?b.creator+' · ':'')+b.cells.length+' кл.'));
  if(b.dims)cfg.append(el('small','Ширина × высота × толщина · '+[b.dims.w,b.dims.h,b.dims.d].map(x=>Number(x).toLocaleString('ru-RU')).join(' × ')+' фт.'));
  if(b.details)cfg.append(el('small',b.details));
  if(!readonly()&&b.manage){
   if(b.keep){
    const t=state.tokens.find(t=>t.reserve?.id===b.hero&&b.own);
    cfg.append(el('small','Поддержание · '+b.keep+' за ход'));
    if(t)cfg.append(controlButton(b.paid?'Ход оплачен':'Поддержать · −'+b.keep,async()=>{
     if(await mutate('map_reserve',{operation:'maintain',structure_id:b.id,token_id:t.id,expected:t.reserve,revision:t.revision,state:{}}))closePanel()
    },b.paid));
    else cfg.append(el('small','Оплатить поддержание может создатель со своей фишки на этой карте.'))
   }
   cfg.append(controlButton('Убрать с карты',async()=>{
    if(confirm(b.element==='lava'?'Убрать лаву без возврата резерва?':'Удалить конструкцию без возврата резерва?')&&await mutate('map_structure_remove',{structure_id:b.id}))closePanel()
   }))
  }
  cfg.append(controlButton('Все конструкции',showStructures),controlButton('Закрыть',closePanel));schedule()
 }
 let reserve=null;
 function clearReserve(){
  reserve=null;cfg.classList.remove('rs-panel');cfg.inert=false;schedule()
 }
 function openReserve(t,initialMode){
  if(readonly()||pending||moving||!t.reserve)return;
  chooseTool('select');selectedToken=null;configMode='reserve';cfg.hidden=false;cfg.classList.add('rs-panel');
  reserve=window.AvatarReserve.create({root:cfg,actor:t,initialMode,distribute:fxUI.distribute,getMap:()=>({...state,gm:master()}),snap,schedule,back:()=>{closePanel();showToken(t.id)},submit:async args=>{
   if(readonly()||!reserve||pending||moving)return;
   const panel=reserve;
   if(await mutate(args.strikes?'map_quick':'map_reserve',args)){
    if(args.strikes)fxUI.afterQ(t.id);else if(args.effect)fxUI.pop(master()?'Состояние наложено на цели.':'Запрос на состояние передан мастеру.');
    if(panel===reserve){closePanel();showToken(t.id)}
    status.textContent=args.operation==='apply'?(args.tech==='lava'?'Лавовая зона создана':args.cells?'Конструкция создана':'Техника в сводке мастера'):args.operation==='resetRound'?'Начался новый ход':'Резерв обновлён';
   }else if(panel===reserve){closePanel();showToken(t.id)}
  }});
  schedule()
 }
 async function reserveLog(){
  if(!master()||pending||previewBusy||!state.scene_id)return;
  chooseTool('select');selectedToken=null;configMode='rs-log';cfg.hidden=false;cfg.classList.add('rs-panel');cfg.textContent='Загрузка…';
  const sid=state.scene_id;
  try{
   const items=await api.call('map_reserve_log',sceneArgs());
   if(configMode==='rs-log'&&master()&&state.scene_id===sid&&!disposed)window.AvatarReserve.reports(cfg,items,closePanel)
  }catch{if(configMode==='rs-log')cfg.textContent='Не удалось загрузить сводку. Открой её повторно.'}
 }
  function sizeControls(t){
  const base=t.sizeBase??2,current=S.rank(t);
  cfg.append(el('p','Размер фишки · '+S.label(current)));
  if(readonly()||!(master()||t.own&&t.movable))return;
  const setRank=async rank=>{
   if(rank===current)return;
   await mutate('map_size',{token_id:t.id,revision:t.revision,base,rank});
   if(configMode==='token'&&selectedToken===t.id)showToken(t.id)
  };
  if(master()){
   const label=el('label','Размер на карте '),select=el('select');
   for(const [v,title] of S.options){const option=el('option',title);option.value=v;select.append(option)}
   select.value=String(current);select.onchange=()=>setRank(+select.value);label.append(select);cfg.append(label)
  }else{
   const row=el('div');row.style.display='flex';row.style.gap='6px';
   for(const d of [-1,1]){
    const next=clamp(current+d,base-1,base+1);
    row.append(controlButton(d<0?'− Размер':'+ Размер',()=>setRank(next),next<0||next>5||next===current||(next-current)*d<=0))
   }
   cfg.append(row)
  }
  cfg.append(controlButton('Вернуть · '+S.label(base),()=>setRank(base),base===current));
 }
 function showToken(id){selectedDrawing=null;const t=state.tokens.find(t=>t.id===id);selectedToken=id;configMode='token';cfg.hidden=false;cfg.replaceChildren();if(!t){cfg.hidden=true;return;}const n=api.tokenInfo?.(t)||t;cfg.append(el('strong',t.name||'Фишка'));movement18(t);fxUI.panel(t,cfg);sizeControls(t);if(n.level!=null)cfg.append(el('p','Уровень: '+n.level));if(n.hp!=null)cfg.append(el('p','Хиты: '+n.hp+(n.maxHp!=null?' / '+n.maxHp:'')));if(n.resource!=null)cfg.append(el('p','Ресурс: '+n.resource+' / '+n.maxResource));if(state.structures?.length)cfg.append(controlButton('Зоны и конструкции',showStructures));if(t.reserve&&!readonly()&&(master()?t.kind==='npc':t.kind==='player'&&t.own))cfg.append(controlButton('Использовать резерв',()=>openReserve(t)));if(t.feet)cfg.append(el('p','Последний маршрут: '+t.feet+' фт.'));if(master()||t.own&&t.kind==='player')cfg.append(controlButton('Переносной источник света / зрение',()=>showSight(t),readonly()));if(master()&&!readonly())layerControls(t,'token');const open=el('button','Открыть лист / сведения');open.hidden=!!previewUser;open.onclick=()=>{if(!previewUser)api.openToken?.(t);};const done=el('button','Закрыть');done.onclick=()=>{selectedToken=null;cfg.hidden=true;schedule();};cfg.append(open,done);schedule();}
 function renderConfig(){configMode='settings';
   cfg.replaceChildren();const gm=master(),title=el('strong','Настройка карты');cfg.append(title);
   const close=el('button','Закрыть');close.onclick=()=>{cfg.hidden=true;editingImage=false;schedule();};cfg.append(close);
   if(!gm){cfg.append(el('p',state.grid==='hex'?'Гексагональная сетка':'Квадратная сетка'));return;}
   const lock=el('button',state.background_locked?'Разблокировать фон':'Заблокировать фон');lock.disabled=readonly();lock.onclick=async()=>{if(await mutate('map_background_lock',{locked:!state.background_locked}))renderConfig();};cfg.append(lock);const grid=el('select');for(const [v,l] of [['square','Квадраты'],['hex','Шестиугольники']]){const o=el('option',l);o.value=v;grid.append(o);}grid.value=state.grid;grid.disabled=readonly()||state.background_locked;grid.onchange=()=>mutate('map_grid',{grid:grid.value,revision:state.revision});cfg.append(grid);
   const file=el('input');file.type='file';file.accept='image/png,image/jpeg,image/webp';file.disabled=readonly()||state.background_locked;file.onchange=async()=>{const f=file.files[0],uploadScene=state.scene_id;if(!f)return;try{if(f.size>30*1024*1024)throw Error('Файл больше 30 МБ');const image=await createImageBitmap(f),cn=document.createElement('canvas'),scale=Math.min(1,2048/Math.max(image.width,image.height));cn.width=Math.max(1,Math.round(image.width*scale));cn.height=Math.max(1,Math.round(image.height*scale));cn.getContext('2d').drawImage(image,0,0,cn.width,cn.height);image.close();let data=cn.toDataURL('image/webp',.82);if(data.length>2200000)data=cn.toDataURL('image/jpeg',.65);if(data.length>2200000)throw Error('Изображение слишком большое после сжатия');if(uploadScene!==state.scene_id)throw Error('Карта изменилась во время загрузки');const center=logical(w/2,h/2),ww=20,hh=ww*cn.height/cn.width;await mutate('map_image',{image:data,revision:state.revision,x:Math.round(center.x-ww/2),y:Math.round(center.y-hh/2),w:ww,h:hh});}catch(e){status.textContent=e.message||'Не удалось открыть изображение';}};cfg.append(el('small','Загрузить фон (PNG, JPG, WebP)'),file);
   if(pic){const dimensions={};for(const [k,label,key] of [['x','X','image_x'],['y','Y','image_y'],['w','Ширина в клетках','image_w'],['h','Высота в клетках','image_h']]){const l=el('label',label),i=el('input');i.type='number';i.step='.25';i.value=state[key];dimensions[k]=i;l.append(i);cfg.append(l);}
    const apply=el('button','Применить размер');apply.onclick=()=>mutate('map_image_transform',{revision:state.revision,...Object.fromEntries(Object.entries(dimensions).map(([k,v])=>[k,Number(v.value)]))});const move=el('button',editingImage?'Закончить настройку':'Подогнать на карте');move.onclick=()=>{editingImage=!editingImage;renderConfig();schedule();};const remove=el('button','Удалить фон');remove.onclick=()=>{if(confirm('Удалить изображение карты?'))mutate('map_image',{image:'',revision:state.revision,x:0,y:0,w:20,h:15});};for(const b of [apply,move,remove]){b.disabled=readonly()||state.background_locked;cfg.append(b);}}
  }
  function placePanel(){if(!master()&&state.gm_place_only){status.textContent='Размещение на карте с препятствиями — только мастер';return;}chooseTool('select');configMode='place';editingImage=false;schedule();cfg.hidden=false;cfg.replaceChildren(el('strong','Фишки персонажей'));const close=el('button','Закрыть');close.onclick=()=>{cfg.hidden=true;placing=null;canvas.style.cursor='grab';};cfg.append(close);
   for(const subject of api.subjects()){const token=state.tokens.find(t=>t.kind===subject.kind&&t.subject===subject.subject);const button=el('button',(token?'Убрать: ':'Разместить: ')+subject.name);button.disabled=readonly()||!!token?.locked;button.onclick=()=>{if(token){mutate('map_remove',{token_id:token.id,revision:token.revision});cfg.hidden=true;}else{placing={kind:subject.kind,subject:subject.subject};cfg.hidden=true;canvas.style.cursor='crosshair';status.textContent='Нажми на клетку для размещения фишки';}};cfg.append(button);}
   if(!api.subjects().length)cfg.append(el('p','Сначала привяжи персонажа к кампании.'));
  }
   function makeSelect(options,value,onChange){const n=el('select');for(const [v,l] of options){const o=el('option',l);o.value=v;n.append(o);}n.value=value;n.onchange=()=>onChange(n.value);return n;}
 function controlButton(name,fn,disabled=false){const b=el('button',name);b.disabled=disabled;b.onclick=fn;return b;}
 function layerControls(obj,kind){const options=kind==='token'?[['actors','Персонажи'],['gm','Скрытый слой']]:[['drawing','Рисунки'],['decoration','Декорации'],['gm','Скрытый слой']];const layer=makeSelect(options,obj.layer||options[0][0],()=>{}),locked=el('input');locked.type='checkbox';locked.checked=!!obj.locked;locked.style.width='auto';const l=el('label','Блокировка перемещения');l.append(locked);cfg.append(el('small','Слой объекта'),layer,l,controlButton('Сохранить слой / блокировку',async()=>{if(await mutate(kind==='token'?'map_token_layer':'map_drawing_layer',{[kind==='token'?'token_id':'drawing_id']:obj.id,revision:obj.revision,layer:layer.value,locked:locked.checked})){if(kind==='token')showToken(obj.id);else showDrawing(obj.id);}},readonly()));}
 async function browseScene(id){if(!master()||pending||moving||gesture||queuedMoves.size)return;pending=true;const seq=++req;try{const data=await api.call('map_view',{scene_id:id,image_version:picVersion});if(!disposed&&seq===req){sceneChoice=id;update(data);showScenes();}}catch(e){status.textContent=e.message||'Не удалось открыть карту';}finally{pending=false;}}
 function showScenes(){if(!master())return;configMode='scenes';cfg.hidden=false;cfg.replaceChildren(el('strong','Карты кампании'));for(const sc of state.scenes||[]){const b=controlButton((sc.id===state.scene_id?'✓ ':'')+sc.name+(sc.active?' · основная':''),()=>browseScene(sc.id),!master()||sc.id===state.scene_id);cfg.append(b);}if(master()&&!readonly()){const n=el('input');n.placeholder='Название новой карты';cfg.append(n,controlButton('Создать карту',async()=>{if(n.value.trim()&&await mutate('map_scene_create',{name:n.value.trim()}))showScenes();}));const rename=el('input');rename.value=state.scene_name||'';cfg.append(rename,controlButton('Переименовать',async()=>{if(rename.value.trim()&&await mutate('map_scene_rename',{name:rename.value.trim()}))showScenes();}),controlButton('Перевести игроков на эту карту',async()=>{if(await mutate('map_scene_activate',{}))showScenes();},state.scene_id===state.active_scene));}cfg.append(controlButton('Закрыть',closePanel));}
 function showLayers(){configMode='layers';cfg.hidden=false;cfg.replaceChildren(el('strong','Слои карты'),el('small','Фон → декорации → рисунки → персонажи. Скрытый слой доступен только мастеру.'));for(const [id,name] of [['decoration','Декорации'],['drawing','Рисунки'],['actors','Персонажи'],['gm','Скрытый слой'],['pins','Точки интереса']]){if(id==='gm'&&!master())continue;const l=el('label',name),c=el('input');c.type='checkbox';c.checked=visibleLayers.has(id);c.style.width='auto';c.onchange=()=>{c.checked?visibleLayers.add(id):visibleLayers.delete(id);schedule();};l.append(c);cfg.append(l);}cfg.append(controlButton('Закрыть',closePanel));}
 function showFog(){if(!master())return;configMode='fog';cfg.hidden=false;cfg.replaceChildren(el('strong','Туман войны'),el('small','Выделяй прямоугольные области мышью. Мастер видит затемнение, игроки — закрытые участки.'));const busy=readonly();cfg.append(controlButton(state.fog_enabled?'Отключить туман':'Включить туман',async()=>{if(await mutate('map_fog_toggle',{enabled:!state.fog_enabled}))showFog();},busy),controlButton('Открыть область',()=>{chooseTool('fog-reveal');cfg.hidden=true;},busy),controlButton('Скрыть область',()=>{chooseTool('fog-hide');cfg.hidden=true;},busy),controlButton('Скрыть всю карту',async()=>{if(confirm('Закрыть все открытые области?')&&await mutate('map_fog_reset',{}))showFog();},busy),controlButton('Курсор',()=>{chooseTool('select');closePanel();}));}
 function showPins(){configMode='pins';cfg.hidden=false;cfg.replaceChildren(el('strong','Точки интереса'));for(const p of state.pins||[])cfg.append(controlButton(p.name+(p.visible?'':' · скрыта'),()=>showPin(p)));if(master()&&!readonly())cfg.append(controlButton('+ Поставить отметку',()=>{chooseTool('select');pinPlace=true;cfg.hidden=true;canvas.style.cursor='crosshair';}));cfg.append(controlButton('Закрыть',closePanel));}
 function showPin(p){configMode='pin';cfg.hidden=false;cfg.replaceChildren(el('strong',p.name||'Новая точка'));if(master()&&!readonly()){const n=el('input'),d=el('textarea'),x=el('input'),y=el('input'),v=el('input');n.value=p.name;d.value=p.description;x.type=y.type='number';x.step=y.step='.1';x.value=p.x;y.value=p.y;v.type='checkbox';v.checked=p.visible;v.style.width='auto';const l=el('label','Видна игрокам');l.append(v);cfg.append(el('small','Название'),n,el('small','Описание'),d,el('small','X / Y'),x,y,l,controlButton('Сохранить',async()=>{if(n.value.trim()&&await mutate('map_pin_save',{...(p.id?{pin_id:p.id,revision:p.revision}:{}),name:n.value,description:d.value,x:Number(x.value),y:Number(y.value),visible:v.checked}))showPins();}));if(p.id)cfg.append(controlButton('Удалить отметку',async()=>{if(confirm('Удалить точку?')&&await mutate('map_pin_delete',{pin_id:p.id,revision:p.revision}))showPins();}));}else{const desc=el('p',p.description||'Нет описания');desc.style.whiteSpace='pre-wrap';cfg.append(desc);}cfg.append(controlButton('Закрыть',closePanel));}
 function showPreview(){if(!api.master()||previewBusy||pending||moving||gesture||queuedMoves.size)return;chooseTool('select');configMode='preview';cfg.hidden=false;cfg.replaceChildren(el('strong','Вид игрока'),el('small','Активная карта и открытые сведения выбранного игрока. Изменения отключены.'));const players=api.previewPlayers?.()||[];if(!players.length)cfg.append(el('p','В кампании пока нет одобренных игроков.'));for(const p of players)cfg.append(controlButton(p.name,()=>changePreview(p.id)));cfg.append(controlButton('Закрыть',closePanel));}
 async function changePreview(user){if(!api.master()||disposed||previewBusy||pending||moving||gesture||queuedMoves.size)return;previewBusy=true;const seq=++req,oldUser=previewUser,oldReturn=previewReturn;
  try{if(user&&!oldUser&&api.beforePreview&&!(await api.beforePreview()))return;if(disposed||seq!==req)return;
   const back=oldUser?oldReturn:{scene:state.scene_id,camera:{...cam},layers:[...visibleLayers]};
   const args=user?{preview_user:user}:{...(back?.scene?{scene_id:back.scene}: {})};
   const next=await api.call('map_view',{...args,image_version:picVersion});if(disposed||seq!==req)return;
   chooseTool('select');closePanel();animations.clear();optimistic.clear();previewUser=user;previewReturn=user?back:null;visibleLayers=new Set(user?['decoration','drawing','actors','pins']:back?.layers||['decoration','drawing','actors','gm','pins']);
   update(next);if(!user&&back?.camera&&next.scene_id===back.scene)cam={...back.camera};fogKey=layerKey='';schedule();
   const label=(api.previewPlayers?.()||[]).find(p=>p.id===user)?.name||'Игрок';wrap.classList.toggle('vtt-player-preview',!!user);const banner=wrap.querySelector('[data-preview-banner]');banner.hidden=!user;banner.querySelector('span').textContent='Вид игрока: '+label;const eye=wrap.querySelector('[data-preview-eye]');if(eye){eye.setAttribute('aria-pressed',String(!!user));eye.title=user?'Выйти из вида игрока':'Вид игрока';eye.setAttribute('aria-label',eye.title);}api.previewChanged?.(!!user);status.textContent=user?'Вид игрока · только просмотр':'Карта синхронизирована';
  }catch(e){status.textContent=e.message||'Не удалось переключить вид';}finally{previewBusy=false;}
 }
 function handleTool(a){if(a){place18=null;dock18();fxUI.cancelZ();fxUI.cancelQ()}if(a==='quick'){if(!previewBusy){chooseTool('select');closePanel();fxUI.overviewQ()}return}if(a==='zones'){if(!previewBusy)fxUI.zoneList();return}if(a==='conditions'){if(!previewBusy)fxUI.all();return;}if(a==='structures'){showStructures();return;}if(a==='reserve-log'){reserveLog();return;}if(a==='select'){chooseTool('select');closePanel();return;}if(['walls','lights'].includes(a)&&!master())return;if(a==='scenes'&&!master())return;if(a==='preview'){if(reserve||configMode==='rs-log')closePanel();if(!api.master())return;if(previewUser)changePreview(null);else showPreview();return;}if(previewBusy||previewUser&&!['plus','minus','center','measure','pins'].includes(a))return;if(['scenes','layers','fog','pins','walls','lights','vision'].includes(a)){chooseTool('select');if(a==='scenes')showScenes();if(a==='layers')showLayers();if(a==='fog')showFog();if(a==='pins')showPins();if(a==='walls')showWalls();if(a==='lights')showLights();if(a==='vision')showVision();return;}if(a==='drawtools'){chooseTool('select');drawTools();return;}if(a==='measure'){chooseTool(tool==='measure'?'select':'measure');cfg.hidden=true;status.textContent=tool==='measure'?'Линейка: проведи от клетки до клетки':'Курсор';return;}if(a==='plus')setZoom(cam.z*1.2);if(a==='minus')setZoom(cam.z/1.2);if(a==='center'){cam.x=w/2;cam.y=h/2;cam.z=1;schedule();}if(a==='settings'){chooseTool('select');cfg.hidden=configMode==='settings'?!cfg.hidden:false;if(!cfg.hidden)renderConfig();else{editingImage=false;schedule();}}if(a==='place'){if(!pending&&!moving&&!queuedMoves.size)placePanel();}}
  wrap.addEventListener('click',e=>handleTool(e.target.closest('[data-map]')?.dataset.map));
 let free18=false,place18=null,chosen18=null,channel18='all',unread18=0;
 const props18=()=>state.objects18||[],ft18=n=>Number.isFinite(n)?Math.round(n*10)/10+' фт':'свободно';
 const budget18=t=>!t.limited||master()&&free18?Infinity:Math.max(0,t.pace*(t.dash?2:1)-t.spent);
 function clipped18(t,path){
  let left=budget18(t),used=0,pts=[cleanPoint(t)];
  for(const p of path){
   const a=pts.at(-1),d=dist(a,p,state.grid)*5;
   if(d<.00001)continue;if(left<=.00001)break;
   const q=Math.min(left,d),f=q/d;
   pts.push(f===1?p:cleanPoint({x:a.x+(p.x-a.x)*f,y:a.y+(p.y-a.y)*f}));left-=q;used+=q;if(f<1)break
  }return {pts,used}
 }
 const bar18=el('div'),feed18=el('div'),types18={gate:'Лестница',chest:'Сундук',note:'Записка',trap:'Ловушка'};
 bar18.className='bar18';feed18.className='feed18';wrap.append(bar18);
 function center18(t){cam.x=w/2-t.x*unit*cam.z;cam.y=h/2-t.y*unit*cam.z;schedule()}
 function dock18(){
  bar18.replaceChildren();
  if(!state.scene_id||previewUser)return;
  bar18.append(master()?controlButton('▱ '+state.scene_name,showScenes):el('span',state.scene_name));
  if(!readonly())bar18.append(controlButton('⚄ Кости',()=>chat18(true)));

  if(place18)bar18.append(controlButton('Отмена',()=>{place18=null;dock18();status.textContent='Размещение отменено'}));
  else if(free18)bar18.append(controlButton('Завершить расстановку',()=>{free18=false;dock18();list18();closePanel()}));
  else {const t=state.tokens.find(t=>t.id===chosen18&&t.movable)||state.tokens.find(t=>t.own);if(t)bar18.append(controlButton(t.name+' · '+ft18(budget18(t)),()=>{center18(t);showToken(t.id)}))}
 }
 function panel18(title,mode='world18'){
  fxUI.cancelQ();fxUI.cancelZ();chooseTool('select');closePanel();place18=null;dock18();
  configMode=mode;cfg.hidden=false;cfg.replaceChildren(el('strong',title),controlButton('Закрыть',closePanel))
 }
 function input18(label,value,type='text',min,max,root=cfg){
  const l=el('label',label),n=el(type==='textarea'?'textarea':'input');if(type!=='textarea')n.type=type;
  if(type==='checkbox')n.checked=!!value;else n.value=value??'';
  if(min!=null){n.min=min;n.max=max;n.step='any';n.required=true}
  l.append(n);root.append(l);return n
 }
 function select18(label,items,v,root=cfg){
  const l=el('label',label),s=el('select');for(const [id,n] of items){const o=el('option',n);o.value=id;s.append(o)}
  if(items.some(([id])=>id===v))s.value=v;l.append(s);root.append(l);return s
 }
 function drawerObjects18(on){
  const pane=api.objectDrawer?.();if(!pane)return;
  pane.hidden= !on;api.objectButton?.()?.setAttribute('aria-expanded',String(on));
  if(on)list18()
 }
 function list18(){
  const cfg=api.objectSlot?.();if(!cfg)return;cfg.replaceChildren();
  if(previewUser)return;
  cfg.append(el('strong',state.scene_name||'Карта'));
  if(!props18().length)cfg.append(el('small','На этом этаже пока нет доступных объектов.'));
  if(master()&&!readonly())cfg.append(controlButton('+ Объект',()=>edit18()),controlButton(free18?'Завершить расстановку':'Свободная расстановка',()=>{free18=!free18;dock18();list18()}));
  cfg.append(el('small','Встань на лестницу, чтобы перейти на другой этаж. Сундук можно открыть с соседней клетки.'));
  for(const o of props18()){
   const row=el('div');row.className='row';
   row.append(controlButton((o.hidden?'◌ ':'')+o.name+(o.spent?' ✓':''),()=>{center18(o);inspect18(o)}));
   if(master()&&!readonly())row.append(controlButton(o.hidden?'Показать':'Скрыть',()=>change18(o,'hide',list18)));
   cfg.append(row)
  }
 }
 async function change18(o,op,done=list18){if(await mutate('map_object18',{object:o.id,rev:o.rev,op})){if(configMode==='world18')closePanel();done()}}
 function placeObject18(data){
  drawerObjects18(false);closePanel();chooseTool('select');place18=data;dock18();status.textContent='Нажми на клетку для размещения · Esc для отмены'
 }
 function edit18(o={}){
  panel18(o.id?'Изменить объект':'Новый объект');
  const k=select18('Тип',Object.entries(types18),o.k),name=input18('Название',o.name),hidden=input18('Скрыть от игроков',o.hidden,'checkbox'),
  body=input18('Содержимое или текст',o.body,'textarea'),power=input18('Урон',o.power??5,'number',0,999),
  dest=select18('Этаж назначения',(state.scenes||[]).filter(s=>s.id!==state.scene_id).map(s=>[s.id,s.name]),o.dest),
  tx=input18('Выход X',o.tx??.5,'number',-4999,4999),ty=input18('Выход Y',o.ty??.5,'number',-4999,4999),
  hint=el('small');cfg.append(hint);
  body.maxLength=800;name.maxLength=60;power.step='1';
  function sync(){
   for(const n of [dest,tx,ty])n.parentElement.hidden=k.value!=='gate';
   body.parentElement.hidden=!['note','chest'].includes(k.value);power.parentElement.hidden=k.value!=='trap';
   hint.textContent=k.value==='gate'?(dest.value?'Даже скрытая лестница срабатывает, когда фишка встаёт на неё.':'Сначала создай второй этаж через «Карты».'):''
  }
  k.onchange=sync;sync();
  cfg.append(controlButton(o.id?'Сохранить':'Разместить на карте',async()=>{
   if(k.value==='gate'&&(!dest.value||!tx.reportValidity()||!ty.reportValidity())||k.value==='trap'&&!power.reportValidity())return;
   const data={k:k.value,name:name.value.trim()||types18[k.value],hidden:hidden.checked,body:body.value,power:k.value==='trap'?+power.value:5,dest:dest.value,tx:+tx.value,ty:+ty.value};
   if(o.id){if(await mutate('map_object18',{...data,object:o.id,rev:o.rev,x:o.x,y:o.y})){closePanel();list18()}}else placeObject18(data)
  }))
 }
 function person18(t,op,data={}){
  return mutate('map_person18',{op,token_id:t.id,revision:t.revision,free:master()&&free18,...data})
 }
 function inspect18(o){
  panel18(o.name);cfg.append(el('small',types18[o.k]+(o.hidden?' · скрыто от игроков':'')+(o.spent?' · использовано':'')));
  if(o.body)cfg.append(el('p',o.body));else if(o.k==='note'&&!master())cfg.append(el('p','Подойди ближе, чтобы прочитать.'));
  if(o.k==='gate')cfg.append(el('p','Встань на клетку лестницы для автоматического перехода.'));
  if(readonly())return;
  const near=state.tokens.filter(t=>t.movable&&t.alt<=5&&Math.max(Math.abs(o.x-t.x),Math.abs(o.y-t.y))<=1);
  if(o.k!=='note'&&!o.spent){
   if(!near.length)cfg.append(el('small','Подойди на соседнюю клетку.'));
   for(const t of near)cfg.append(controlButton(({gate:'Перейти',chest:'Забрать',trap:'Обезвредить'})[o.k]+' · '+t.name,async()=>{
    if(await person18(t,'take',{object:o.id,rev:o.rev})){chosen18=t.id;closePanel();dock18();if(o.k==='chest')showToken(t.id)}
   }))
  }
  if(master()){
   cfg.append(controlButton(o.hidden?'Показать игрокам':'Скрыть от игроков',()=>change18(o,'hide')),controlButton('Изменить',()=>edit18(o)),controlButton('Переместить',()=>placeObject18({...o,object:o.id,id:undefined})));
   if(o.spent)cfg.append(controlButton('Восстановить',()=>change18(o,'renew')));
   cfg.append(controlButton('Удалить',()=>{if(confirm('Удалить объект «'+o.name+'»?'))change18(o,'delete')}))
  }
 }
 function movement18(t){
  if(!t.movable||readonly()||t.pace==null)return;
  chosen18=t.id;dock18();
  cfg.append(el('small','Скорость '+ft18(t.pace)+' · Осталось '+ft18(budget18(t))+' · Высота '+ft18(t.alt)));
  const row=el('div');row.className='row';
  for(const [op,title,v] of [['alt','Высота',t.alt],['speed','Скорость',t.pace]]){
   if(!master()&&op==='speed')continue;
   row.append(controlButton(title,()=>{
    panel18(t.name+' · '+title);
    const n=input18('Футы',v,'number',0,500);n.step='1';
    cfg.append(controlButton('Сохранить',async()=>{if(n.reportValidity()&&await person18(t,op,{n:+n.value}))showToken(t.id)}))
   }))
  }
  if(t.limited)row.append(controlButton('Рывок',async()=>{if(await person18(t,'dash'))showToken(t.id)},t.dash||!!t.slots?.action));
  if(master())row.append(controlButton('Этаж',()=>{panel18('Перенести · '+t.name);for(const s of state.scenes)if(s.id!==state.scene_id)cfg.append(controlButton(s.name,()=>person18(t,'transfer',{dest:s.id})));cfg.append(controlButton('Карты',showScenes))}));
  cfg.append(row);if(t.bag?.length)cfg.append(el('p','Из сундуков · '+t.bag.join(', ')))
 }
 canvas.addEventListener('pointerdown',async e=>{
  if(e.button!==0||previewBusy||previewUser||gesture)return;
  const p=point(e),q=logical(p.x,p.y);
  if(place18&&master()){
   e.stopImmediatePropagation();const data=place18;place18=null;dock18();
   if(await mutate('map_object18',{...data,...cleanPoint(snap(q.x,q.y,state.grid))}))list18();return
  }
  if(tool!=='select'||placing||pinPlace||reserve||editingImage||hit(p))return;
  const o=props18().find(o=>Math.hypot(q.x-o.x,q.y-o.y)<.42);if(!o)return;
  e.stopImmediatePropagation();inspect18(o)
 },true);
 let chatOpen18=false,draft18='',jump18;
 function badge18(){
  const badge=api.badge?.();if(badge)badge.textContent=unread18?String(unread18):'';
  api.chatButton?.()?.setAttribute('aria-expanded',String(chatOpen18))
 }
 function bottom18(){feed18.scrollTop=feed18.scrollHeight;unread18=0;jump18.hidden=true;badge18()}
 function closeChat18(){chatOpen18=false;const pane=api.chatSlot?.();if(pane){pane.hidden=true;pane.replaceChildren()}badge18()}
 function messages18(force=false){
  const pos=feed18.scrollTop,stick=force||feed18.scrollHeight-feed18.clientHeight-pos<35;
  feed18.replaceChildren();
  if(!state.chat18?.length)feed18.append(el('p','Сообщений пока нет.'));
  for(const m of [...(state.chat18||[])].reverse()){
   const entry=el('article'),target=m.dest?state.contacts18.find(v=>v.id===m.dest)?.name:'';
   entry.append(el('small',m.author+' · '+(m.secret?'Скрыто':m.personal?'Лично'+(target?' → '+target:''):'Всем')+' · '+new Date(m.stamp).toLocaleTimeString('ru',{hour:'2-digit',minute:'2-digit'})),el('div',m.body));
   entry.className=(m.mine?'mine18 ':'')+(m.personal?'private18':'');feed18.append(entry)
  }
  if(stick)bottom18();else{feed18.scrollTop=pos;jump18.hidden=false;badge18()}
 }
 function chat18(dice){
  if(previewUser||previewBusy||!state.scene_id)return;
  const pane=api.chatSlot?.();if(!pane)return;
  if(dice)panel18('Бросок костей','dice18');
  else{
   chatOpen18=true;pane.hidden=false;const top=el('div');top.className='head18';
   const close=controlButton('×',closeChat18);close.setAttribute('aria-label','Закрыть чат');top.append(el('strong','Чат кампании'),close);
   jump18=controlButton('Новые сообщения ↓',bottom18);jump18.id='jump18';
   feed18.setAttribute('role','log');feed18.onscroll=()=>{if(feed18.scrollHeight-feed18.scrollTop-feed18.clientHeight<24){unread18=0;jump18.hidden=true;badge18()}};
   pane.replaceChildren(top,feed18,jump18)
  }
  if(!readonly()){
   const box=dice?cfg:el('div');if(!dice){box.className='compose18';pane.append(box)}
   const dest=select18('Кому',[['all','Всем'],['secret',master()?'Скрыто':'Вслепую мастеру'],...(state.contacts18||[]).map(p=>[p.id,'Лично · '+p.name])],channel18,box);
   dest.onchange=()=>{if(!dice)channel18=dest.value};
   if(dice){
    const count=input18('Количество',1,'number',1,50),die=select18('Кость',[4,6,8,10,12,20].map(n=>[String(n),'к'+n]),'20'),bonus=input18('Модификатор',0,'number',-999,999);
    count.step=bonus.step='1';
    cfg.append(controlButton('Бросить',async()=>{if(count.reportValidity()&&bonus.reportValidity()&&await mutate('map_chat18',{die:+die.value,count:+count.value,bonus:+bonus.value,to:dest.value})){closePanel();if(dest.value==='secret'&&!master())status.textContent='Передано мастеру'}}))
   }else{
    box.append(controlButton('⚄ Кости',()=>chat18(true)));
    const msg=el('textarea');msg.maxLength=800;msg.rows=2;msg.value=draft18;msg.placeholder='Написать сообщение…';msg.setAttribute('aria-label','Сообщение');msg.oninput=()=>draft18=msg.value;
    const submit=async()=>{
     const body=msg.value.trim(),to=dest.value;if(!body||send.disabled)return;
     const m=/^\/r(?:oll)?\s+(\d{0,2})[кkd](4|6|8|10|12|20)\s*([+-]\d{1,3})?$/i.exec(body);
     if(!m&&/^\/r(?:oll)?\b/i.test(body)){status.textContent='Пример · /roll 2к6+3';return}
     send.disabled=true;
     try{if(await mutate('map_chat18',m?{die:+m[2],count:+(m[1]||1),bonus:+(m[3]||0),to}:{body,to})){
      if(to==='secret'&&!master())status.textContent='Передано мастеру';
      if(draft18.trim()===body)draft18=msg.value='';
      if(chatOpen18){bottom18();msg.focus()}
     }}finally{send.disabled=false}
    };
    msg.onkeydown=e=>{if(e.key==='Enter'&&!e.shiftKey&&!e.isComposing){e.preventDefault();submit()}};
    const send=controlButton('Отправить',submit);send.className='primary';box.append(msg,el('span','Shift + Enter для переноса'),send);msg.focus()
   }
  }
  if(!dice)messages18(true)
 }
 function sync18(old){
  if(previewUser){drawerObjects18(false);if(chatOpen18)closeChat18()}
  if(old.scene_id!==state.scene_id||previewUser||JSON.stringify(old.objects18)!==JSON.stringify(state.objects18))list18();
  if(chatOpen18&&JSON.stringify(old.contacts18)!==JSON.stringify(state.contacts18)){closeChat18();chat18(false)}
  if(old.scene_id!==state.scene_id||previewUser){
   free18=false;place18=null;toss18=null;effects18=[];chosen18=null;list18();
   const mine=state.tokens.find(t=>t.own&&t.kind==='player');
   if(mine&&old.scene_id)center18(mine)
  }
  const msg=state.chat18?.[0];
  if(msg&&msg.id!==old.chat18?.[0]?.id&&old.scene_id&&!previewUser){
   unread18+=(state.chat18||[]).filter(m=>!m.mine&&m.id>(old.chat18?.[0]?.id||0)).length;if(chatOpen18)messages18(msg.mine);else badge18();
   if(msg.rolls?.length)showDice18(msg.rolls,msg.author+' · '+msg.body.split(' · ')[0])
  }
  if(old.scene_id===state.scene_id&&!previewUser){
   const get=id=>state.tokens.find(t=>t.id===id);
   for(const q of state.strikes||[])if(!old.strikes?.some(o=>o.id===q.id)){
    showDice18(q.rows.flatMap(r=>r.rolls.map(a=>({s:+a.die,n:a.roll}))),q.name+' · урон')
   }
   for(const q of old.strikes||[])if(!state.strikes?.some(o=>o.id===q.id)){
    const a=get(q.src);for(const r of q.rows){const b=get(r.id);if(a&&b)fx18(a,b,q.element,'')}
   }
   for(const t of state.tokens){
    const b=old.tokens.find(x=>x.id===t.id);
    if(Number.isFinite(t.hp)&&Number.isFinite(b?.hp)&&b.hp!==t.hp)fx18(t,t,t.hp>b.hp?'heal':'hurt',(t.hp>b.hp?'+':'')+(t.hp-b.hp),300)
   }
   const line=state.qlog?.[0];if(line&&line!==old.qlog?.[0]){
    const m=/ · к20 (\d+)(?: \/ (\d+))? →/.exec(line);if(m)showDice18(m.slice(1).filter(Boolean).map(n=>({s:20,n:+n})),line)
   }
  }
  dock18()
 }
let effects18=[],toss18=null;
function fx18(a,b,k,label,delay=0){
 
 effects18.push({a:{x:a.x,y:a.y},b:{x:b.x,y:b.y},k,label,start:performance.now()+delay,floor:state.scene_id});schedule()
}
function showDice18(rolls,title){
 if(!rolls.length)return;
 toss18={rolls,title,start:performance.now()};schedule()
}
function paintObjects18(c,screen,u){
 for(const o of props18()){
  const p=screen(o.x,o.y);c.save();c.translate(p.x,p.y);c.scale(u/50,u/50);c.globalAlpha=o.spent?.55:1;
  c.lineWidth=2;c.strokeStyle='#38291f';c.fillStyle=o.hidden?'#913722':'#ffedbc';
  c.beginPath();c.arc(0,0,20,0,7);c.fill();c.stroke();
  function box(x,y,w,h,color){c.fillStyle=color;c.fillRect(x,y,w,h);c.strokeRect(x,y,w,h)}
  if(o.k==='chest'){box(-14,-4,28,15,'#91452b');box(-14,o.spent?-16:-10,28,8,'#ce7639');box(-4,-5,8,8,'#ffda64')}
  if(o.k==='note'){c.rotate(-.25);box(-10,-13,20,26,'#fffbdd');for(let i=-6;i<8;i+=5)c.fillRect(-6,i,12,2),c.fillStyle='#775632'}
  if(o.k==='gate'){for(let i=0;i<4;i++)box(-13+i*7,6-i*5,7,5+i*5,'#57817c')}
  if(o.k==='trap'){c.fillStyle=o.hidden?'#ffe098':'#a33426';c.beginPath();c.moveTo(0,-14);c.lineTo(14,10);c.lineTo(-14,10);c.fill();c.fillStyle='#38291f';c.fillRect(-1,-5,3,7);c.fillRect(-1,4,3,3)}
  if(o.hidden){
   c.fillStyle='#322d2a';c.beginPath();c.arc(14,-14,10,0,7);c.fill();
   c.strokeStyle='#ffedbc';c.lineWidth=1.6;c.beginPath();c.ellipse(14,-14,6,3.5,0,0,7);c.moveTo(9,-9);c.lineTo(19,-19);c.stroke()
  }
  c.restore()
 }
}
function paintFX18(c,screen,u,w,h,g,schedule,ts){
 const now=performance.now(),tau=2*Math.PI;
 c.save();c.textAlign='center';c.textBaseline='middle';c.lineJoin='round';
 function label(x,y,s,color='#fff9dc',size=14){c.font='bold '+size+'px system-ui';c.lineWidth=4;c.strokeStyle='#30251f';c.strokeText(s,x,y);c.fillStyle=color;c.fillText(s,x,y)}
 for(const t of ts)if(t.alt){const p=screen(t.x,t.y);label(p.x+u*.48,p.y-u*.56,'↑ '+ft18(t.alt),'#b6f3ff',12)}
 if(g?.kind==='route'&&g.path.length){const p=g.path.at(-1),v=screen(p.x,p.y);label(v.x,v.y-u*.88,free18?'Расстановка':'Осталось '+ft18(Math.max(0,budget18(g.token)-clipped18(g.token,g.path).used)))}
 if(g?.kind==='token'&&g.preview&&g.token){
  const p=screen(g.preview.x,g.preview.y),left=budget18(g.token)-clipped18(g.token,[...(g.path||g.trail||[]),g.preview]).used;
  label(p.x,p.y-u*.92,free18?'Расстановка':'Осталось '+ft18(Math.max(0,left)),left<.01?'#ffab79':'#ddffeb')
 }
 effects18=effects18.filter(e=>now-e.start<1350&&e.floor===state.scene_id);
 for(const e of effects18){
  schedule();if(now<e.start)continue;
  const a=screen(e.a.x,e.a.y),b=screen(e.b.x,e.b.y),v=(now-e.start)/1350,q=Math.min(1,v*2.85),tone=({water:'#5ae0ff',earth:'#dfb275',air:'#c6fff0',fire:'#ff8a2e',heal:'#68ffae',hurt:'#ff8166',temp:'#87c7ff'})[e.k]||'#fff3be';
  c.save();c.globalAlpha=Math.min(1,(1-v)*2);c.fillStyle=c.strokeStyle=c.shadowColor=tone;c.shadowBlur=9;
  if(q<1&&(a.x!==b.x||a.y!==b.y)){
   for(let j=0;j<20;j++){
    const f=Math.max(0,q-j*.018),x=a.x+(b.x-a.x)*f,y=a.y+(b.y-a.y)*f-u*Math.sin(f*Math.PI)*.52,r=u*.1*(1-j/21);
    c.save();c.translate(x,y);c.rotate(f*23);
    if(e.k==='earth')c.fillRect(-r,-r,r*2,r*2);
    else if(e.k==='air'){c.beginPath();c.arc(0,0,2*r,0,4);c.stroke()}
    else {c.beginPath();c.arc(e.k==='fire'?j%4*r:e.k==='water'?r:0,0,r,0,tau);c.fill()}
    c.restore()
   }
  }else{
   const r=(.42+v*.65)*u;c.lineWidth=2;c.beginPath();c.arc(b.x,b.y,r,0,tau);c.stroke();
   for(let j=0;j<14;j++){const f=j*tau/14+v;c.fillRect(b.x+r*Math.cos(f),b.y+r*Math.sin(f),3,3)}
   if(e.label)label(b.x,b.y-u*(.5+v),e.label,tone,20)
  }
  c.restore()
 }
 if(toss18){
  const age=now-toss18.start,p=Math.min(1,age/750),n=Math.min(10,toss18.rolls.length),d=Math.min(54,(w-30)/n),y=h-116;
  c.globalAlpha=Math.max(0,Math.min(1,(3500-age)/500));
  toss18.rolls.slice(0,n).forEach(({s,n:value},i)=>{
   const x=w/2+(i-(n-1)/2)*d,edges=({4:3,6:4,8:4,10:5,12:5,20:6})[s]||6;
   c.save();c.translate(x+(1-p)*(i%2?-1:1)*115,y-(1-p)*(h*.24+Math.abs(Math.sin(p*11))*70));c.rotate((1-p)*9);
   c.fillStyle=s===20?'#814333':'#215653';c.lineWidth=2;c.strokeStyle='#ffdc96';c.beginPath();
   for(let j=0;j<edges;j++){const a=j*tau/edges-(s===6?Math.PI/4:Math.PI/2);c.lineTo(Math.cos(a)*d*.48,Math.sin(a)*d*.48)}
   c.closePath();c.fill();c.stroke();label(0,s===4?3:0,String(p===1?value:1+Math.floor(age/57+i)%s),'#fff8df',Math.min(17,d*.36));c.restore();
   label(x,y+31,'к'+s,'#ffe7bb',11)
  });
  const title=toss18.title+(toss18.rolls.length>n?' · ещё '+(toss18.rolls.length-n):'');
  label(w/2,y+52,title.slice(0,Math.max(14,w/8)));
  if(age>=3500)toss18=null;else schedule()
 }
 c.restore()
}
  const keydown=e=>{if(e.key==='Escape'){place18=null;dock18()}if((e.key==='Delete'||e.key==='Backspace')&&selectedDrawing&&!gesture&&!['INPUT','TEXTAREA','SELECT'].includes(document.activeElement?.tagName)&&!document.activeElement?.isContentEditable){const d=(state.drawings||[]).find(x=>x.id===selectedDrawing&&x.editable);if(d&&!readonly()){e.preventDefault();eraseDrawing(d);}return;}if(e.key==='Escape'){if(gesture){const pointer=gesture.id;gesture=null;clearTimeout(holdTimer);if(canvas.hasPointerCapture(pointer))canvas.releasePointerCapture(pointer);}chooseTool('select');closePanel();}else if(e.key==='Enter'&&tool==='poly'&&poly.length&&!['INPUT','TEXTAREA','SELECT'].includes(document.activeElement?.tagName)){e.preventDefault();finishPoly(false);}};window.addEventListener('keydown',keydown);const timer=setInterval(refresh,4000);resize();refresh();return {chat18:()=>chatOpen18?closeChat18():chat18(false),objects18:()=>{if(!previewUser&&!previewBusy)drawerObjects18(api.objectDrawer?.()?.hidden)},locate18(u){if(!u||previewUser)return;const t=state.tokens.find(t=>u.kind==='player'?t.kind==='player'&&t.subject===u.user_id:u.npc_id&&t.kind==='npc'&&t.subject===u.npc_id);if(t){center18(t);showToken(t.id)}else status.textContent='Фишка не видна на этом этаже'},due:fxUI.due,refresh,tool:handleTool,previewing:()=>!!previewUser||previewBusy,interacting:()=>!!gesture||moving||pending||previewBusy||queuedMoves.size>0,saving:()=>moving||pending||previewBusy||queuedMoves.size>0,dispose(){fxUI.dispose();disposed=true;++req;clearInterval(timer);clearTimeout(holdTimer);window.removeEventListener('keydown',keydown);observer.disconnect();cancelAnimationFrame(raf);host.replaceChildren();}};
 }
 return {mount,snap,dist,routeFeet,extendRoute,proportional,constrained,conditions,ringMetrics,drawingBounds,drawingHit,transformDrawing};
})();