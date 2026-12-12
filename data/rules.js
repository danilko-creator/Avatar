'use strict';
// BOOK records are the canonical text. The sheet catalog is derived, never copied.
// Shared mechanical progression is defined here for every consumer.
function createRules(pages){
 const root=p=>{const t=document.createElement('template');t.innerHTML=p.html;return t.content;};
 const clean=s=>s.replace(/\s+/g,' ').trim();
 const profile=(node,selector='table.classprofile')=>{const out={};const t=node.querySelector(selector);if(!t)return out;for(const r of t.querySelectorAll('tr')){const cells=r.querySelectorAll('th,td');if(cells.length===2)out[clean(cells[0].textContent)]=clean(cells[1].textContent);}return out;};
 const featureText=s=>{const n=s.cloneNode(true);n.querySelector('h3')?.remove();n.querySelectorAll('br').forEach(x=>x.replaceWith('\n'));const rows=[];for(const e of n.children){if(e.matches('table')){for(const r of e.querySelectorAll('tr'))rows.push([...r.querySelectorAll('td,th')].map(c=>clean(c.textContent)).join(' · '));}else if(e.matches('ul,ol')){for(const li of e.querySelectorAll('li'))rows.push(clean(li.textContent));}else if(e.classList.contains('booklinks')){for(const c of e.children)rows.push(clean(c.textContent));}else{const text=clean(e.textContent);if(text)rows.push(text);}}return rows.join('\n');};
 const features=node=>[...node.querySelectorAll('section.classfeature')].map(s=>({level:Number(s.id.match(/^feature-(\d+)$/)?.[1]||1),title:clean(s.querySelector('h3')?.textContent||''),text:featureText(s)}));
 const ids=['water','earth','fire','air','martial','avatar'];
 const visual={water:['Вода','≈','#266181'],earth:['Земля','◆','#6a542e'],fire:['Огонь','✦','#a34520'],air:['Воздух','≋','#286864'],martial:['Боевые искусства','⚔','#78501f'],avatar:['Аватар','✧','#694786']};
 const attr={'Мудрость':'wis','Сила':'str','Ловкость':'dex','Харизма':'cha','Сила или Ловкость':'str'};
 const classes={},elements={},featureNames={};
 for(const id of ids){const page=pages.find(p=>p.id===id),node=root(page),pr=profile(node),subs=pages.filter(p=>new RegExp('^'+id+'-[0-4]$').test(p.id)).sort((a,b)=>a.id.localeCompare(b.id)).map(p=>({id:p.id,title:p.title,features:features(root(p))}));
 const f=features(node);classes[id]={title:page.title,resource:pr['Классовый ресурс'],main:attr[pr['Основная характеристика']],hit:Number(pr['Кость хитов']?.match(/\d+/)?.[0]),saves:pr['Спасброски'],skills:pr['Навыки'],profile:pr,features:f,subs};
 if(!classes[id].main||!classes[id].hit||f.length!==20||subs.length!==5)throw Error('Неверная структура класса '+id);
 const [name,icon,color]=visual[id];elements[id]={name,icon,color,res:classes[id].resource,main:id==='martial'?'Сила / Ловкость':pr['Основная характеристика'],subs:subs.map(s=>s.title)};
 featureNames[id]=f.map(x=>x.title.replace(/^\d+-й уровень\s*[—–-]\s*/,''));}
 const nations=pages.filter(p=>p.element==='nations'&&p.id.startsWith('nation-')).map(p=>{const node=root(p);return {id:p.id,title:p.title,profile:profile(node),features:features(node)};});
 const cats=Object.fromEntries(pages.filter(p=>p.element==='items'&&p.isCategory).map(p=>[p.itemType,p.title]));
 const items=pages.filter(p=>p.element==='items'&&p.itemType&&!p.isCategory).map(p=>({id:p.id,title:p.title,category:p.category||cats[p.itemType],type:p.itemType,subtitle:p.subtitle,stats:Object.fromEntries(Object.entries(profile(root(p),'table')).filter(([key])=>key!=='Параметр'))})).sort((a,b)=>a.id.localeCompare(b.id));
 const reserves=Object.freeze([4,5,6,7,9,10,11,12,14,15,16,17,19,20,21,22,24,26,28,30]),limits=Object.freeze([2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,6,6,6,7]);
 const pb=l=>2+Math.floor((l-1)/4),mod=v=>Math.floor((Number(v)-10)/2),baseDice=l=>l>=17?4:l>=11?3:l>=5?2:1,range=(e,l)=>(e==='earth'?[30,40,50,60,75,90]:e==='air'?[40,60,80,100,120,150]:[30,45,60,75,90,120])[l===20?5:l>=17?4:l>=13?3:l>=9?2:l>=5?1:0];
 return {pages,catalog:{classes,nations,items},elements,featureNames,reserves,limits,pb,mod,baseDice,range,dc:(l,m)=>8+pb(l)+m,maxResource:(l,bonus=0)=>Math.max(0,reserves[l-1]+Number(bonus||0)),shortRecovery:l=>pb(l)*(l>=18?2:1),attacks:l=>l>=20?4:l>=11?3:l>=5?2:1,martialDie:l=>l>=17?10:l>=11?8:l>=5?6:4,mainAttr:(id,l,sub,combat)=>id==='martial'?(combat==='dex'?'dex':'str'):id==='air'&&l>=3&&sub==='air-1'?'wis':classes[id].main};
}
const AvatarRules=createRules(BOOK);
