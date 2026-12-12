'use strict';
const geo={manual:false,shape:'compact',units:1,thickness:1,material:'normal',custom:null,signature:''};
function geoSpec(c,a,r){
 const stat=(key)=>{let x=r.stats.find(([k])=>k===key);return x?Number(x[1]):0};
 let count=0,layer=1,volume=0,title='',kind='cells',safe=0,rad=0,half=false;
 if(geo.manual){volume=geo.units*material(c,geo.material);layer=geo.thickness;count=Math.floor(volume/(25*layer)+1e-9);title='Измерение объёма и площади';return {count,layer,volume,title,kind,safe,rad,half};}
 switch(active.id){
 case 'area':count=stat('Клетки (слой 1 фут)');volume=avVolume(c,a,material(c,a.mat));layer=count?volume/(25*count):1;title='Массовая атака';safe=c.e==='fire'&&c.sub(0)>=6||c.e==='air'&&c.sub(0)?Math.max(1,c.mod):0;break;
 case 'move':if(a.kind==='mass'){count=stat('Клетки волны');volume=a.v*material(c,'normal');layer=1;title='Отталкивающая волна';safe=c.sub(0)&&c.e==='air'?Math.max(1,c.mod):0;}break;
 case 'plants':count=stat('Клетки');title=a.kind==='mud'?'Грязевая область':'Участки растений';layer=a.kind==='mud'?1:null;break;
 case 'mist':count=stat('Клетки');layer=5;title='Облако тумана / пара';break;
 case 'lava':count=stat('Клетки (6 дюймов)');layer=.5;volume=a.v*(c.sub(3)>=14?50:25);title='Лавовая зона';break;
 case 'sand':if(['light','dense','storm'].includes(a.kind)){count=stat('Клетки завесы');layer=5;title='Песчаная завеса';}else{volume=a.kind==='convert'?a.v*125:a.v*material(c,'sand');count=Math.floor(volume/25);title='Песок · слой 1 фут';}break;
 case 'firezone':count=stat('Клетки');volume=a.v*(c.avatar?avUnit():125);layer=count?volume/(25*count):1;title='Огненная зона';safe=c.sub(0)>=6?Math.max(1,c.mod):0;break;
 case 'lightning':if(a.kind==='line'){count=3*a.v;layer=null;title='Линия молнии';kind='line';}else if(a.kind==='conduct'){count=2*a.v;layer=null;title='Проводящая область';}break;
 case 'blast':if(!a.weak){rad=5+a.r*5;half=!!a.half&&c.sub(3)>=6;layer=null;title=half?'Направленная детонация':'Сферическая детонация';kind='circle';}break;
 case 'hurricane':count=stat('Клетки');layer=5;title='Ураган';safe=c.sub(0)>=14?Math.max(1,c.mod):0;break;
 case 'sound':if(['area','quiet','silence'].includes(a.kind)){count=stat('Клетки');layer=5;title='Акустическая область';safe=c.sub(2)>=14?Math.max(1,c.mod):0;}break;
 case 'void':volume=a.v*(c.sub(3)>=14?250:125);layer=5;count=volume/125;title='Объём пустоты';break;
 case 'av_space':rad=avTier(0)>=14?15:10;layer=null;title='Защитное пространство';kind='circle';break;
 case 'dome':count=stat('Защищаемые клетки');layer=null;title='Внутренняя площадь купола';break;
 case 'hold':volume=avVolume(c,a,material(c,a.mat));count=Math.floor(volume/25);title='Конструкция · слой 1 фут';break;
 case 'ice':volume=avVolume(c,a,c.avatar?avUnit():125);layer=a.thick;count=Math.floor(volume/(25*layer));title='Ледяная конструкция';break;
 case 'press':volume=62.5*a.v;count=Math.floor(volume/25);title='Спрессованный материал · слой 1 фут';break;
 case 'metal':volume=a.v*(c.sub(2)>=14?10:5);layer=1/12;count=Math.floor(volume/(25*layer));title='Лист металла · толщина 1 дюйм';break;
 case 'glass':volume=a.v*(c.sub(3)>=14?50:25);count=Math.floor(volume/25);title='Стекло · слой 1 фут';break;
 }
 return {count,layer,volume,title,kind,safe,rad,half};
}
function geoConnected(cells){if(!cells.length)return true;let keys=new Set(cells.map(p=>p.join(','))),seen=new Set(),q=[cells[0]];while(q.length){let [x,y]=q.pop(),k=x+','+y;if(seen.has(k)||!keys.has(k))continue;seen.add(k);q.push([x+1,y],[x-1,y],[x,y+1],[x,y-1]);}return seen.size===cells.length;}
function geometry(c,a,r){
 const root=$('geometryPanel');if(!root)return;if(!mat(c).options.some(([v])=>v===geo.material))geo.material='normal';const g=geoSpec(c,a,r);let n=Math.max(0,Math.floor(g.count||0));
 const signature=[s.e,active.id,g.kind,n,g.rad,g.half,geo.manual,geo.shape].join(':');if(geo.signature!==signature){geo.custom=null;geo.signature=signature;}
 const materials=mat(c).options;if(!materials.some(([v])=>v===geo.material))geo.material='normal';
 let controls=`<div class="geo-top"><label class="check"><input type="checkbox" id="geoManual" ${geo.manual?'checked':''}> Свободное измерение</label><small>1 клетка = 5 × 5 футов</small></div>`;
 if(geo.manual){controls+=`<div class="fields geo-fields"><label>Объём<select id="geoMat">${materials.map(([v,l])=>`<option value="${esc(v)}" ${v===geo.material?'selected':''}>${esc(l)}</option>`).join('')}</select></label><label>Единицы объёма<input id="geoUnits" type="number" min="1" max="${c.avatar?c.cap:7}" value="${geo.units}"></label><label>Толщина слоя<select id="geoThickness">${[[1/12,'1 дюйм'],[.25,'3 дюйма'],[.5,'6 дюймов'],[1,'1 фут'],[2,'2 фута'],[5,'5 футов']].map(([v,l])=>`<option value="${v}" ${v===geo.thickness?'selected':''}>${l}</option>`).join('')}</select></label></div>`;}
 if(!g.title){root.innerHTML=controls+'<p class="muted">Для текущей манипуляции площадь не определяется. Выберите массовую атаку или включите свободное измерение, чтобы построить форму из объёма.</p>';wireGeo();return;}
 let shape=g.kind==='line'?'line':geo.shape;
 if(g.kind==='cells'){controls+=`<label>Форма на сетке<select id="geoShape"><option value="compact" ${shape==='compact'?'selected':''}>Компактная область</option><option value="line" ${shape==='line'?'selected':''}>Линия / стена</option><option value="cone" ${shape==='cone'?'selected':''}>Расширяющаяся волна</option><option value="custom" ${shape==='custom'?'selected':''}>Своя форма — нажимайте клетки</option></select></label>`;}
 let cells=[],w=0,h=0,draw=[],keys=new Set(),isCircle=g.kind==='circle',maxVisual=700;
 if(isCircle){const q=g.rad/5;w=h=q*2+3;const center=(w-1)/2;for(let y=0;y<h;y++)for(let x=0;x<w;x++){let dx=x-center,dy=y-center;if(dx*dx+dy*dy<=q*q+1e-9&&(!g.half||dx>=0))cells.push([x,y]);}n=cells.length;}
 else if(shape==='custom'){w=Math.max(12,Math.ceil(Math.sqrt(n))+4);h=Math.max(10,Math.ceil(n/w)+4);if(!geo.custom){let ww=Math.max(1,Math.ceil(Math.sqrt(n)));geo.custom=Array.from({length:Math.min(n,maxVisual)},(_,i)=>[i%ww,Math.floor(i/ww)]);}cells=geo.custom;}
 else if(shape==='line'){w=Math.max(1,n);h=1;cells=Array.from({length:Math.min(n,maxVisual)},(_,i)=>[i,0]);}
 else if(shape==='cone'){let i=0,x=0;while(i<Math.min(n,maxVisual)){for(let y=-x;y<=x&&i<Math.min(n,maxVisual);y++){cells.push([x,y]);i++;}x++;}let low=Math.min(0,...cells.map(p=>p[1]));cells=cells.map(([x,y])=>[x,y-low]);w=Math.max(1,x);h=Math.max(1,...cells.map(p=>p[1]+1));}
 else {w=Math.max(1,Math.ceil(Math.sqrt(n)));h=Math.max(1,Math.ceil(n/w));cells=Array.from({length:Math.min(n,maxVisual)},(_,i)=>[i%w,Math.floor(i/w)]);}
 keys=new Set(cells.map(p=>p.join(',')));const scale=30,pad=12,connected=geoConnected(cells),chosen=cells.length;
 const sw=w*scale+2*pad,sh=h*scale+2*pad;
 // Avoid enormous SVGs for exceptionally thin layers; show the numerical size separately.
 if(w*h<=1400&&n<=maxVisual){for(let y=0;y<h;y++)for(let x=0;x<w;x++){let k=x+','+y,filled=keys.has(k),safe=filled&&g.safe>0&&cells.findIndex(p=>p[0]===x&&p[1]===y)>=Math.max(0,chosen-g.safe);draw.push(`<rect ${shape==='custom'&&!isCircle?`data-cell="${x},${y}" tabindex="0" role="button" aria-label="Клетка ${x+1}, ${y+1}" aria-pressed="${filled}"`:''} x="${pad+x*scale}" y="${pad+y*scale}" width="${scale-1}" height="${scale-1}" rx="2" fill="${safe?'#6caa82':filled?'var(--accent)':'#d3c2a2'}" fill-opacity="${filled ? .68 : .4}" stroke="#8c795c" stroke-width=".6"/>`);}
 if(isCircle){const center=pad+w*scale/2,rr=g.rad/5*scale;draw.push(g.half?`<path d="M${center} ${center-rr} A${rr} ${rr} 0 0 1 ${center} ${center+rr}Z" fill="none" stroke="var(--accent)" stroke-width="2" stroke-dasharray="5 4"/>`:`<circle cx="${center}" cy="${center}" r="${rr}" fill="none" stroke="var(--accent)" stroke-width="2" stroke-dasharray="5 4"/>`);draw.push(`<circle cx="${center}" cy="${center}" r="4" fill="#292118"/>`);}
 }
 const xs=cells.map(p=>p[0]),ys=cells.map(p=>p[1]),bounds=chosen?`${(Math.max(...xs)-Math.min(...xs)+1)*5} × ${(Math.max(...ys)-Math.min(...ys)+1)*5} фт.`:'—';
 let actual=shape==='custom'&&!isCircle?chosen:n;let area=actual*25;let caption=isCircle?'Вид сверху. Клетка включена, если её центр попадает в радиус. На игровом поле мастер определяет точное попадание в сферу и влияние укрытий.':g.layer===5?'Показан один горизонтальный слой кубических клеток высотой 5 футов.':'Изображение — вид сверху; форма может быть изменена в пределах оплаченной площади.';
 let rem=g.volume&&g.layer?Math.max(0,g.volume-n*25*g.layer):0;
 root.innerHTML=controls+`<h3 class="geo-title">${esc(g.title)}</h3><div class="geo-legend"><span><i></i> Область</span>${g.safe?'<span><i class="safe"></i> Безопасные клетки (пример)</span>':''}</div>`+(draw.length?`<div class="geo-scroll"><svg class="geo-svg" viewBox="0 0 ${sw} ${sh}" width="${sw}" height="${sh}" aria-label="Сетка области покорения">${draw.join('')}</svg></div>`:'<p class="muted">Масштаб слишком велик для одной сетки; используйте численные параметры ниже.</p>')+statsHtml([[isCircle?'Радиус':'Клетки',isCircle?`${g.rad} фт.`:`${actual}${shape==='custom'?` / ${n}`:''}`],['Площадь клеток',`${fmt(area)} фут²`],['Габариты',bounds],...(g.layer?[['Толщина / высота',`${fmt(g.layer)} фт.`]]:[]),...(g.volume?[['Доступный объём',`${fmt(g.volume)} фут³`]]:[]),...(rem>.0001?[['Остаток объёма',`${fmt(rem)} фут³`]]:[])])+(!connected?'<div class="warning">Выбранные клетки должны образовывать связанную область.</div>':'')+(shape==='custom'&&!isCircle?'<button id="geoReset">Восстановить исходную форму</button>':'')+`<p class="booknote">${caption} Сетка не списывает ресурс и не изменяет формулу урона. ${geo.manual?'Свободное измерение показывает геометрию, а не разрешение на конкретную манипуляцию.':''}</p>`;
 wireGeo();root.querySelectorAll('[data-cell]').forEach(el=>{const toggle=()=>{let [x,y]=el.dataset.cell.split(',').map(Number),i=geo.custom.findIndex(p=>p[0]===x&&p[1]===y);if(i>=0)geo.custom.splice(i,1);else if(geo.custom.length<n)geo.custom.push([x,y]);geometry(ctx(),s.values[valueKey()],current);};el.onclick=toggle;el.onkeydown=e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();toggle()}};});
}
function wireGeo(){const bind=(id,fn)=>{let el=$(id);if(el)el.onchange=()=>{fn(el);geometry(ctx(),s.values[valueKey()],current);verticalPanel(ctx(),s.values[valueKey()]);};};bind('geoManual',e=>geo.manual=e.checked);bind('geoMat',e=>geo.material=e.value);bind('geoUnits',e=>geo.units=clamp(Math.round(Number(e.value)||1),1,s.e==='avatar'?avCap():7));bind('geoThickness',e=>geo.thickness=Number(e.value));bind('geoShape',e=>geo.shape=e.value);if($('geoReset'))$('geoReset').onclick=()=>{geo.custom=null;geometry(ctx(),s.values[valueKey()],current)};}

