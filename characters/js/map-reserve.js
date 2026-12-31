window.AvatarReserve=(()=>{
'use strict';
'use strict';
const E=AvatarRules.elements;
const {reserves,limits}=AvatarRules;
const defaultState={e:'water',l:7,main:0,second:1,mod:3,wis:2,phase:'day',cold:false,used:0,spent:0,shorts:0,capUsed:false,discountUsed:false,mode:'attack',values:{},str:3,dex:3,con:2,int:2,combatAttr:'dex',surgeUses:0,healUsed:false,toughUsed:false,native:'water',school:'water',eclipse:'none',avRounds:0,avUses:0,avForm:'normal',avFlags:{},avSpiritRounds:0,avFlash:null,avFireUsed:0};
const esc=t=>String(t).replace(/[&<>"']/g,a=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[a]));const clamp=(v,a,b)=>Math.max(a,Math.min(b,v)),fmt=n=>Number.isInteger(n)?String(n):Number(n).toLocaleString('ru-RU',{maximumFractionDigits:2});

const names={fire:['Накал','#a6371d','#ff762c','Воин солнца','Дикое пламя','Громовой дракон','Адепт взрыва','Повелитель жара'],water:['Поток','#175686','#38c6ff','Лунный целитель','Северный воин','Болотный хранитель','Хранитель тёплого бриза','Тёмная вода'],earth:['Твёрдость','#48632b','#9bd24c','Каменный страж','Теневой корень','Сгибающий металл','Сила вулкана','Пустынный разбойник'],air:['Дыхание','#3b6170','#b2eff3','Небесный странник','Духовный поток','Голос ветра','Путь пустоты','Неприкосновенный ветер']};
const shapes=['Конус','Круг','Линия','Квадрат','Прямоугольник','Свободная'].map(x=>[x]);
function create({root,actor,getMap,snap,schedule,submit,back}){
 const dist=(a,b)=>Math.hypot(a.x-b.x,a.y-b.y);
 const h=actor.reserve,hex=getMap().grid==='hex',G=window.AvatarMapLightingGeometry;
 const toCell=p=>{const q=snap(p.x,p.y,hex?'hex':'square'),y=Math.round(q.y*2/Math.sqrt(3));return hex?{x:Math.round(q.x-y/2),y}:{x:Math.floor(q.x),y:Math.floor(q.y)}};
 const center=p=>hex?{x:p.x+p.y/2,y:p.y*Math.sqrt(3)/2}:{x:p.x+.5,y:p.y+.5};
 const $=id=>root.querySelector('#rs_'+id),caster=toCell(actor),key=p=>p.x+','+p.y,inside=p=>Math.max(Math.abs(p.x),Math.abs(p.y))<4999;
 let point={x:caster.x+3,y:caster.y},shape=0,custom=[],protectedIds=new Set(),rules,valid,selection,active,fields=[],busy=false;
 const subIdx=id=>typeof id==='string'&&new RegExp('^'+h.classId+'-[0-4]$').test(id)?+id.slice(-1):-1;
 const prior=h.calcState?.classId===h.classId?h.calcState:{},attr=AvatarRules.mainAttr(h.classId,h.level,h.mainSub,h.combat);
 const mod=k=>AvatarRules.mod(h.stats?.[k]??10);
 const s={...defaultState,e:h.classId,l:+h.level,main:subIdx(h.mainSub),second:+h.level>=7?subIdx(h.secondSub):-1,mod:mod(attr),wis:mod('wis'),phase:prior.phase||'day',cold:!!prior.cold,used:+prior.used||0,discountUsed:!!prior.discountUsed,fanUsed:!!prior.fanUsed,values:{}};
 const moonLeft=Math.max(0,ctx().moon-(+prior.moonSpent||0));s.left=+h.resource+moonLeft;

function ctx(){if(s.e==='avatar')return avContext();let l=s.l,e=s.e,sub=i=>l>=3&&s.main===i?l:l>=7&&s.second===i?3:0,pb=AvatarRules.pb(l),phase=e==='water'?s.phase:'day',moon=phase==='full'?pb:phase==='night'?Math.ceil(pb/2):0,range=AvatarRules.range(e,l);let cap=limits[l-1]+(phase==='full'?1:0)-(e==='fire'&&l<15&&(s.phase==='night'||s.cold&&sub(4)<6)?1:0);return{l,e,sub,pb,moon,range:range+(phase==='full'?20:phase==='night'?10:0),cap,base:AvatarRules.baseDice(l),max:AvatarRules.maxResource(l)+moon,mod:e==='martial'?(s.combatAttr==='str'?s.str:s.dex):s.mod,spiritMod:e==='air'&&s.main!==1?s.wis:s.mod,phase};}
const num=(key,label,min,max,def= min)=>({key,label,min,max,def}),sel=(key,label,options,def=options[0][0])=>({key,label,options,def}),chk=(key,label,def=false)=>({key,label,check:true,def});const n=(key,label,def=1,max=7)=>num(key,label,0,max,def),v=()=>num('v','Единицы объёма',1,7,1),p=()=>n('p','Доп. сила / интенсивность',0),size=()=>sel('size','Размер цели',[[0,'Средний или меньше'],[1,'Большой'],[2,'Огромный']]),turns=()=>num('turns','Продолжительность, ходов',1,10,3),dice=(count,die)=>({count,die}),D=(...parts)=>parts.filter(x=>x.count>0),avg=(ds,bonus=0)=>ds.reduce((a,x)=>a+x.count*(x.die+1)/2,bonus),formula=(ds,bonus=0)=>ds.map(x=>`${x.count}к${x.die}`).join(' + ')+(bonus?` ${bonus>0?'+':'−'} ${Math.abs(bonus)}`:'')||'0';
let modes=[];function add(id,name,e,req,fields,calc,notes){modes.push({id,name,e,req,fields,calc,notes})}function result(cost,load,stats,ds=[],bonus=0,extra={}){return{cost,load,stats,ds,bonus,...extra}}function dm(cost,load,ds,stats=[],bonus=0,extra={}){return result(cost,load,[['Кости',formula(ds,bonus)],['Среднее',fmt(avg(ds,bonus))],...stats],ds,bonus,extra)}function solar(c,cost,eligible=true){return c.e==='fire'&&c.sub(0)&&eligible&&!s.discountUsed&&cost>=2?1:0}function avVolume(c,a,unit){return a.v*unit+(c.avatar&&!avActive()&&s.avFlash==='scale'&&a.v>0&&(!a.mat||a.mat==='normal')?unit:0)}function material(c,m){if(c.e==='earth'){if(m==='sand'&&c.sub(4))return c.sub(4)>=14?500:250;if(m==='metal'&&c.sub(2))return c.sub(2)>=14?10:5;if(m==='lava'&&c.sub(3))return c.sub(3)>=14?50:25;}if(c.e==='air'&&c.sub(0)>=14)return 250;return c.avatar?avUnit():125}
const mat=c=>c.e==='earth'?sel('mat','Материал',[['normal','Обычная земля'],...(c.sub(4)?[['sand','Песок']]:[]),...(c.sub(2)?[['metal','Металл']]:[]),...(c.sub(3)?[['lava','Лава']]:[])]):sel('mat','Материал',[['normal',c.e==='water'?'Вода':c.e==='fire'?'Пламя':'Воздух']]);

function field(f,value,scope){let id=scope+'_'+f.key,attr=`id="${esc(id)}" data-key="${esc(f.key)}" data-scope="${scope}"`;if(f.check)return `<label class="check wide"><input ${attr} type="checkbox" ${value?'checked':''}>${esc(f.label)}</label>`;if(f.options)return `<label>${esc(f.label)}<select ${attr}>${f.options.map(([v,l])=>`<option value="${esc(v)}" ${String(v)===String(value)?'selected':''}>${esc(l)}</option>`).join('')}</select></label>`;return `<label>${esc(f.label)}<input ${attr} type="number" inputmode="numeric" min="${f.min}" max="${f.max}" step="1" value="${esc(value)}"></label>`;}
function normalize(f,value){if(f.check)return !!value;if(f.options){let opt=f.options.find(([v])=>String(v)===String(value));return opt?opt[0]:f.def}let val=Number(value);return Number.isFinite(val)?clamp(Math.round(val),f.min,f.max):f.def}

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


add('attack','Одиночная атака',null,null,c=>[n('v','Атакующий объём',1),p(),n('effects','Дополнительные эффекты',0),mat(c),...(c.e==='water'?[n('freeze','Замораживаемые единицы',0)]:[]),...(c.e==='earth'?[n('press','Прессование / плавление',0)]:[]),...(c.e==='fire'&&c.sub(1)>=14?[chk('max','Предельный накал (к12)')]:[]),...(c.e==='air'?[chk('fan','Боевой веер (один раз за ход)'),chk('legendFan','Веера Аватара Киоши (настроены, +1к6 вместо +1к4)')]:[])],(c,a)=>{let V=a.v,P=a.p,F=a.freeze||0,Q=a.press||0,extra=a.effects,load=V+P+F+Q+extra,discount=0,ds=D(dice(c.base,8)),bonus=0,w=[];if(!V&&(P||F||Q||extra))w.push('Усиление и эффекты требуют оплаченного объёма.');if(F>V||Q>V)w.push('Число преобразований превышает объём.');if(c.e==='fire'){let wild=c.sub(1),special=wild>=14&&a.max&&P>=2?12:wild>=10?10:8,first=wild&&wild<10&&P?1:0;ds.push(...D(dice(V,6),dice(first,10),dice(P-first,special)));discount=solar(c,V+P);if(a.max&&P<2)w.push('Предельный накал требует не менее 2 интенсивности.');}else{let north=c.e==='water'?c.sub(1):0,guard=c.e==='earth'&&a.mat==='normal'?c.sub(0):0;ds.push(...D(dice(V+P+(north?F:0),north>=14||guard>=14?8:6),dice(guard?Q:0,guard>=14?10:8),dice(c.e==='earth'&&a.mat==='lava'?Q:0,6)));if(north){discount=F;bonus=F*(c.phase==='full'?2:c.phase==='night'?1:0)}}if(c.e==='air'&&(a.fan||a.legendFan)&&V>0&&!s.fanUsed)ds.push(dice(1,a.legendFan?6:4));if(c.e==='air'&&(a.fan||a.legendFan)&&(!V||s.fanUsed))w.push(!V?'Для бонуса веера необходим оплаченный объём.':'Бонус веера уже использован в этом ходу.');return dm(load-discount,load,ds,[['Объём',`${avVolume(c,a,material(c,a.mat))} фут³`]],bonus,{warn:w,discount:discount>0&&c.e==='fire',fanUse:c.e==='air'&&(a.fan||a.legendFan)&&V>0})},'Действие; бросок атаки. Вода/земля/воздух — физический урон, огонь — огненный. Плавление лавы добавляет огненные к6, замораживание северного воина считается условным Потоком. Давление не увеличивает объём.');
add('area','Массовая атака',null,null,c=>[v(),p(),mat(c),...(c.e==='water'?[n('freeze','Замороженные единицы',0)]:[]),...(c.e==='earth'?[chk('press','Прессование (1 единица)')]:[])],(c,a)=>{let F=a.freeze||0,N=c.e==='water'?c.sub(1):0,G=c.e==='earth'&&a.mat==='normal'&&c.sub(0),sun=c.e==='fire'?c.sub(0):0,up=sun>=10?a.p:sun&&a.p?1:0,load=a.v+a.p+F+(a.press?1:0),ds=D(dice(c.base+1+a.p-up+(N?F:0)+(G&&a.press?1:0),6),dice(up,8)),dis=N?F:solar(c,a.v+a.p),cells=Math.floor(avVolume(c,a,material(c,a.mat))/25);if(c.e==='fire'&&sun>=14)cells=7*a.v;if(c.e==='earth'&&a.mat==='lava')cells=a.v;return dm(load-dis,load,ds,[['Клетки (слой 1 фут)',cells],['Среднее при успехе',fmt(avg(ds)/2)]],0,{warn:[...(F>a.v?['Слишком много замороженных единиц.']:[]),...(a.press&&!G?['Прессование требует Каменного стража и обычной земли.']:[])],discount:!!sun&&dis>0})},'Спасбросок Ловкости, половина при успехе. Дополнительный объём расширяет область, а не урон. Клетки считаются связанными. Для лавы слой 1 фут, для металла площадь округляется вниз; тонкие формы определяет мастер.');
add('move','Перемещение и толчок',null,null,c=>[v(),sel('kind','Манипуляция',[['move','Собственное ускорение'],['up','Вертикальный прыжок'],['push','Отталкивание'],['pull','Притягивание'],['mass','Массовое отталкивание'],['fall','Смягчение падения']]),p(),size()],(c,a)=>{let air=c.e==='air',sky=air?c.sub(0):0,h=air?(sky?30:20):c.e==='fire'?10:15,z=air?(sky?15:10):c.e==='fire'?5:10,d=0,w=[];if(a.kind==='move')d=Math.min(c.range,h*a.v);if(a.kind==='up')d=Math.min(c.range,z*a.v);if(a.kind==='push')d=air?Math.min(sky?40:30,a.v*(sky?20:15)):c.e==='fire'?Math.min(15,5*a.v):10*a.v;if(a.kind==='pull'){d=air?Math.min(sky?40:30,a.v*(sky?15:10)):10*a.v;if(c.e==='fire')w.push('Огонь не притягивает.')}if(a.kind==='mass'){d=Math.min(sky>=14?50:sky?40:30,(sky?20:15)+a.p*(sky?10:5));if(!air)w.push('Этот режим массовой волны относится к воздуху.')}if(a.kind==='fall'){d=20*a.v/(2**a.size);if(!air)w.push('Смягчение падения по данной формуле доступно воздуху.')}if(['push','pull','mass'].includes(a.kind)&&a.v<2**a.size)w.push('Недостаточно объёма для размера цели.');return result(a.v+(a.kind==='mass'?a.p:0),a.v+(a.kind==='mass'?a.p:0),[['Дистанция',`${fmt(d)} фт.`],['Клетки волны',a.kind==='mass'?a.v*(c.avatar?Math.floor(avUnit()/25):sky>=14?10:5):'—']],[],0,{warn:w})},'Действие, кроме смягчения падения (реакция). Ускорение требует опоры и не даёт полёта; принудительное перемещение — спасбросок Силы.');
add('firezone','Огонь · опасная зона','fire',null,c=>[v(),turns(),chk('strong','Усиленная зона Воина солнца')],(c,a)=>{let t=c.sub(0),load=a.v+(a.strong?1:0),dis=solar(c,load),keep=load-(t>=6&&load>=2?1:0);return dm(load-dis,load,D(dice(a.strong?2:1,6)),[['Клетки',a.v*(c.avatar?Math.floor(avUnit()/25):t>=14?7:5)],['Поддержание',keep],['За срок',load-dis+keep*(a.turns-1)]],0,{discount:!!dis,warn:a.strong&&t<14?['Усиленная зона доступна с 14 уровня.']:[],total:load-dis+keep*(a.turns-1)})},'Урон при входе в свой ход / начале хода, Ловкость наполовину, максимум раз за раунд. Усиленная зона требует действия каждый ход.');
 root.innerHTML=`<button id="rs_exit">← К фишке</button><strong>${esc(actor.name)} · ур. ${s.l}</strong>
 <small>${esc(E[s.e].name)} · ${esc(E[s.e].subs[s.main]||'Без архетипа')} · Сл ${AvatarRules.dc(s.l,s.mod)}${moonLeft?' · Луна +'+moonLeft:''}</small>
 <label>Калькулятор резерва<select id="rs_tech">${['area','attack',...(s.e==='fire'?['firezone']:s.e==='air'?['move']:[])].map(id=>`<option value="${id}">${id==='move'?'Массовое отталкивание':modes.find(m=>m.id===id).name}</option>`).join('')}</select></label>
 <div id="rs_params"></div><div id="rs_shapePanel"><div class="rs-shapes">${shapes.map(([name],i)=>`<button data-shape="${i}">${name}</button>`).join('')}</div>
 <div id="rs_rect" hidden><label>Ширина в клетках<input type="number" id="rs_width" min="1" max="15" value="4"></label><label><input id="rs_rotate" type="checkbox"> Повернуть на 90°</label></div>
 <div id="rs_edits" hidden><button id="rs_back">Убрать клетку</button><button id="rs_empty">Очистить</button></div></div>
 <div id="rs_stats"></div><div id="rs_error" class="rs-error"></div><small id="rs_hint"></small><div id="rs_targets"></div>
 <button id="rs_send">Подтвердить</button><button id="rs_turn">Новый ход</button><details><summary>Правила расчёта</summary><p id="rs_notes"></p></details>`;
function pattern(aim){
 const n=rules.n,dx=aim.x-caster.x,dy=aim.y-caster.y;
 if(rules.single)return [aim];if(!n)return [];if(shape===5)return custom.slice();
 const pts=[],add=(x,y)=>pts.push({x,y}),angle=Math.atan2(dy,dx),dir=Math.round(angle/(Math.PI/4)),ax=Math.round(Math.cos(dir*Math.PI/4)),ay=Math.round(Math.sin(dir*Math.PI/4));
 if(shape===0){
  if(!ax||!ay){
   for(let i=1;pts.length<n;i++)for(let j=0;j<=2*(i-1)&&pts.length<n;j++){
    const k=(j%2?1:-1)*Math.ceil(j/2);
    add(caster.x+i*ax-k*ay,caster.y+i*ay+k*ax)
   }
  }else for(let i=1;pts.length<n;i++)for(let j=0;j<=i&&pts.length<n;j++){
   const u=Math.floor(i/2)+(j%2?1:-1)*Math.ceil(j/2);add(caster.x+ax*u,caster.y+ay*(i-u))
  }
 }else if(shape===2){
  let x=caster.x,y=caster.y,ix=0,iy=0;
  for(let i=0;i<n;i++){if(!dy||(ix+.5)*Math.abs(dy)<=(iy+.5)*Math.abs(dx)){x+=Math.sign(dx)||1;ix++}else{y+=Math.sign(dy);iy++}add(x,y)}
 }else if(shape===1){
  for(let x=-6;x<=6;x++)for(let y=-6;y<=6;y++)if(Math.PI*(x*x+y*y)<=n)add(aim.x+x,aim.y+y);
  pts.sort((a,b)=>dist(a,aim)-dist(b,aim));pts.length=Math.min(pts.length,n)
 }else{
  let wide=shape===3?Math.floor(Math.sqrt(n)):clamp(Math.trunc(+$('width').value)||1,1,n),high=shape===3?wide:Math.floor(n/wide);
  if(shape===4&&$('rotate').checked)[wide,high]=[high,wide];
  for(let i=0;i<wide;i++)for(let j=0;j<high;j++)add(aim.x+i-Math.floor(wide/2),aim.y+j-Math.floor(high/2))
 }
 return pts.filter(inside)
}
function setupParams(){
 active=modes.find(m=>m.id===$('tech').value);const c=ctx();
 fields=active.fields(c).filter(f=>!['kind','size'].includes(f.key)&&!(f.key==='mat'&&f.options.length===1)&&!(f.key==='strong'&&c.sub(0)<14));
 const vals=s.values[active.id]??={};
 $('params').innerHTML=fields.map(f=>{
  const def=f.key==='v'?(active.id==='area'?Math.min(4,Math.max(1,c.cap-s.used-1)):1):f.key==='p'&&active.id==='area'&&c.cap-s.used>1?1:f.def;
  vals[f.key]=normalize(f,vals[f.key]??def);return field(f,vals[f.key],'rs_param')
 }).join('');
 shape=active.id==='firezone'?1:0;custom=[];protectedIds.clear();
 $('shapePanel').hidden=active.id==='attack';$('notes').textContent=active.notes;refresh()
}
function refresh(){
 const a={mat:'normal',kind:'mass',size:0},c=ctx(),vals=s.values[active.id],errors=[];
 for(const f of fields){
  const n=$('param_'+f.key);if(!f.check&&(!n.checkValidity()||n.value===''))errors.push('Проверь поле «'+f.label+'».');
  a[f.key]=vals[f.key]=normalize(f,f.check?n.checked:n.value)
 }
 const r=active.calc(c,a),g=geoSpec(c,a,r),single=active.id==='attack',wave=active.id==='move',zone=active.id==='firezone',n=single?1:g.count,[res,color,tint]=names[s.e];
 rules={a,c,r,n,res,color,tint,safe:g.safe,single,wave,zone,dc:AvatarRules.dc(s.l,s.mod),title:wave?'Массовое отталкивание':active.name};
 if(r.load+s.used>c.cap)errors.push('Нагрузка превышена на '+(r.load+s.used-c.cap)+' ед. Уменьши затраты или начни новый ход.');
 if(r.cost>s.left)errors.push('Недостаточно резерва.');
 if(!single&&shape===4&&(!$('width').checkValidity()||!$('width').value||+$('width').value>n))errors.push('Укажи ширину от 1 до '+n+'.');
 errors.push(...(r.warn||[]));if(!n)errors.push('Добавь объём.');
 valid=!errors.length;$('error').textContent=errors.join(' ');
 root.style.setProperty('--ink',color);
 $('rect').hidden=shape!==4;$('edits').hidden=shape!==5;
 root.querySelectorAll('[data-shape]').forEach((b,i)=>b.classList.toggle('active',i===shape));
 const effect=wave?r.stats[0][1]:formula(r.ds,r.bonus);
 $('stats').innerHTML=`<div class="stats"><div><b>${effect}</b>${wave?'Толчок':'Урон'}</div><div><b>${r.cost} / ${s.left}</b>${res}</div><div><b>${s.used+r.load} / ${c.cap}</b>Нагрузка</div></div>${zone?'<p class="note">Поддержание за ход · '+r.stats.find(p=>p[0]==='Поддержание')[1]+'. Сейчас учитывается только создание.</p>':''}`;
 draw()
}
 function draw(){
  const m=getMap(),walls=[...(m.barriers||[]),...(m.collision_edges||[])].map(b=>({kind:b.kind,open:b.opened,a:{x:b.ax,y:b.ay},b:{x:b.bx,y:b.by}}));
  const ok=p=>Math.hypot(p.x-actor.x,p.y-actor.y)*5<=rules.c.range+.00001&&G.sightClear(actor,p,walls)&&(!m.fog_enabled||m.gm||G.fogVisible(p,true,m.fog||[]));
  const cells=pattern(point),clear=new Set(cells.filter(p=>ok(center(p))).map(key));
  const hits=m.tokens.filter(t=>t.id!==actor.id&&clear.has(key(toCell(t)))&&ok(t));
  for(const id of protectedIds)if(!hits.some(t=>t.id===id))protectedIds.delete(id);
  if(protectedIds.size>rules.safe)protectedIds.clear();
  const targets=hits.filter(t=>!protectedIds.has(t.id));
  selection={cells,clear,hits,targets};
  $('hint').textContent=(rules.single?'Нажми на цель.':shape===5?'Рисуй соседние клетки.':shape===0||shape===2?'Укажи направление на поле.':'Выбери центр на поле.')+' Дальность '+rules.c.range+' фт. · Клеток '+clear.size+' / '+rules.n+' · Целей '+targets.length;
  $('targets').innerHTML=hits.map(t=>`<div>${esc(t.name)} ${rules.safe?`<button data-safe="${esc(t.id)}" ${protectedIds.size>=rules.safe&&!protectedIds.has(t.id)?'disabled':''}>${protectedIds.has(t.id)?'Вернуть':'Исключить'}</button>`:''}</div>`).join('')+(targets.some(t=>actor.kind==='player'&&['companion','player'].includes(t.kind))?'<small class="rs-error">В области есть участник отряда.</small>':'');
  $('send').disabled=busy||!valid||!clear.size||!targets.length&&!rules.zone;
  $('send').textContent=(m.gm?'Применить':'Передать мастеру')+' · '+rules.res+' −'+rules.r.cost;
  schedule()
 }
 function paint(context,screen,z){
  const pos=screen(actor.x,actor.y),t=screen(center(point).x,center(point).y);
  context.save();context.beginPath();context.arc(pos.x,pos.y,rules.c.range*z/5,0,Math.PI*2);context.strokeStyle=rules.color;context.setLineDash([6,4]);context.lineWidth=2;context.stroke();
  if(shape!==5){context.beginPath();context.moveTo(pos.x,pos.y);context.lineTo(t.x,t.y);context.stroke()}
  context.setLineDash([]);
  for(const p of selection.cells){
   const q=center(p),u=screen(q.x,q.y),reachable=selection.clear.has(key(p));
   context.beginPath();
   if(hex){for(let i=0;i<6;i++){const a=i*Math.PI/3-Math.PI/6;context.lineTo(u.x+z*Math.cos(a)/Math.sqrt(3),u.y+z*Math.sin(a)/Math.sqrt(3))}context.closePath()}
   else context.rect(u.x-z/2,u.y-z/2,z,z);
   context.fillStyle=reachable?rules.tint:'#453b37';context.globalAlpha=reachable?.42:.23;context.fill();context.globalAlpha=1;
   context.strokeStyle=reachable?rules.color:'#72554b';context.lineWidth=1.6;context.stroke();
   if(!reachable){context.beginPath();context.moveTo(u.x-z*.25,u.y+z*.25);context.lineTo(u.x+z*.25,u.y-z*.25);context.stroke()}
  }
  context.restore()
 }
 function outline(context,t,p,r){
  const skipped=protectedIds.has(t.id);
  if(!selection.hits.some(a=>a.id===t.id)&&actor.id!==t.id)return;
  context.save();context.beginPath();context.arc(p.x,p.y,r*1.22,0,2*Math.PI);
  if(skipped)context.setLineDash([4,3]);context.lineWidth=6;context.strokeStyle='#fffae7';context.stroke();context.lineWidth=3;context.strokeStyle=skipped?'#537362':rules.color;context.stroke();context.restore()
 }
 function aim(pos){
  if(busy)return;
  const q=toCell(pos);
  if(shape===5){
   if(custom.length>=rules.n||custom.some(p=>key(p)===key(q))||custom.length&&!custom.some(p=>Math.hypot(center(p).x-center(q).x,center(p).y-center(q).y)<1.001))return;
   custom.push(q)
  }else point=q;
  draw()
 }
 async function save(turn){
  if(busy||!turn&&$('send').disabled)return;
  busy=true;root.inert=true;
  const {a,r,title,zone,wave,single,dc,res}=rules;
  const report={title,shape:single?'Одна цель':shapes[shape][0],school:E[s.e].name,zone,wave,single,dc,res,ds:r.ds,bonus:r.bonus,turns:a.turns,force:wave?r.stats[0][1]:null,n:selection.clear.size,blocked:selection.cells.length-selection.clear.size};
  const ids=list=>list.map(t=>({id:t.id,revision:t.revision}));
  try{await submit({token_id:actor.id,revision:actor.revision,expected:h,turn,tech:active.id,params:a,report,targets:ids(selection.targets),skipped:ids(selection.hits.filter(t=>protectedIds.has(t.id)))})}
  finally{root.inert=false;busy=false}
 }
 $('exit').onclick=back;$('tech').onchange=setupParams;$('params').oninput=refresh;$('rect').oninput=refresh;
 $('shapePanel').onclick=e=>{const b=e.target.closest('[data-shape]');if(b){shape=+b.dataset.shape;protectedIds.clear();refresh()}};
 $('back').onclick=()=>{custom.pop();draw()};$('empty').onclick=()=>{custom=[];draw()};
 $('targets').onclick=e=>{const id=e.target.dataset.safe;if(id){protectedIds.has(id)?protectedIds.delete(id):protectedIds.add(id);draw()}};
 $('send').onclick=()=>save(false);$('turn').onclick=()=>save(true);
 setupParams();
 return {aim,paint,outline,draw,id:actor.id,validFor:t=>t&&actor.revision===t.revision&&JSON.stringify(t.reserve)===JSON.stringify(h)}
}

function reports(root,items,close){const formula=(ds,b)=>ds.map(d=>d.count+'к'+d.die).join(' + ')+(b?' + '+b:'');
 let current=0;
 const display=()=>{
  root.replaceChildren();
  const add=(tag,text,parent=root)=>{const n=document.createElement(tag);n.textContent=text;parent.append(n);return n};
  add('strong','Сводка мастера');
  const rec=items[current];
  if(!rec)add('p','На этой карте пока никто не применял техники.');
  else{
   const choose=add('select','');
   items.forEach((v,i)=>{const opt=add('option',new Date(v.created).toLocaleString('ru-RU')+' · '+v.actor,choose);opt.value=i;opt.selected=i===current});
   choose.onchange=()=>{current=+choose.value;display()};
   add('b',rec.actor+' · '+rec.title);
   add('small',[rec.school,rec.shape,rec.n+' кл.',rec.res+' −'+rec.cost].join(' · '));
   if(rec.zone)add('small','Зона на '+rec.turns+' ход. Поддержание оплачивается отдельно.');
   if(rec.skipped.length)add('small','Исключены · '+rec.skipped.join(', '));
   if(rec.wave)add('p','Толчок '+rec.force+' · Сила, Сл '+rec.dc);
   else{
    add('p',formula(rec.ds,rec.bonus)+' · '+(rec.single?'Бросок атаки':'Ловкость, Сл '+rec.dc));
    if(rec.roll)add('strong','Урон '+rec.roll.total+' · кости '+rec.roll.dice.join(' + '));
    add('button',rec.roll?'Перебросить':'Бросить урон').onclick=()=>{
     const dice=rec.ds.flatMap(d=>Array.from({length:Math.min(50,d.count)},()=>1+Math.floor(Math.random()*d.die)));
     rec.roll={dice,total:dice.reduce((a,b)=>a+b,+rec.bonus||0)};display()
    }
   }
   for(const t of rec.targets){
    const row=add('div',t.name),select=add('select','',row);
    for(const [v,k] of [['wait','Не решён'],['fail',rec.single?'Попадание':'Провал'],['pass',rec.single?'Промах':'Успех']]){
     const o=add('option',k,select);o.value=v;o.selected=t.save===v
    }
    select.onchange=()=>{t.save=select.value;display()};
    if(t.save&&t.save!=='wait'&&(rec.roll||rec.wave))add('b',rec.wave?(t.save==='pass'?'0 фт.':rec.force):(t.save==='fail'?rec.roll.total:rec.single?0:Math.floor(rec.roll.total/2))+' урона',row)
   }
   add('small','Броски и результаты сохраняются до закрытия сводки. Хиты не меняются.')
  }
  add('button','Закрыть').onclick=close
 };display()
}

return {create,reports};})();