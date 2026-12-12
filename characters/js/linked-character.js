'use strict';
// The existing account page stays open so its save queue remains active.
(()=>{
let owner=null,active=null,frame=null,overlay=null,picker=null,message=null,priorOverflow='';
const clone=x=>JSON.parse(JSON.stringify(x));
const available=()=>{const hero=window.avatarCampaignEditor?.hero();return hero?[hero]:roleChars(profile());};
const current=()=>profile()?.id===owner?available().find(c=>c.id===active):null;
function close(refresh=true){
  if(!overlay)return;const id=active;owner=null;active=null;overlay.remove();overlay=frame=picker=message=null;document.body.style.overflow=priorOverflow;
  if(refresh&&profile()){if(available().some(c=>c.id===id)){if(!window.avatarCampaignEditor?.hero())selected=id;tab='combat';}render();}
}
function getHero(){const c=current();if(!c)return null;return {...clone(normalize(c)),_maxhp:maxhp(c),_maxres:maxres(c)};}
function attach(){const h=getHero();if(!h){close(false);return;}try{const bridge=frame.contentWindow.avatarLinkedCalculator;if(!bridge)throw Error('calculator');bridge.attach(h);message.textContent='Связан: '+h.name+' · '+h.level+' ур. · сохранение в листе';}catch{message.textContent='Не удалось загрузить калькулятор. Закрой его и попробуй снова.';}}
window.avatarLinkedHost={
  getHero,
  commit(id,patch){const c=current();if(!c||c.id!==id||!patch||patch.calcState?.classId!==c.classId)return false;
    c.resource=clamp(patch.resource,0,maxres(c));c.shorts=clamp(patch.shorts,0,2);c.calcState=clone(patch.calcState);
    for(const k of ['hp','temp','deathOk','deathFail'])if(Object.hasOwn(patch,k)&&Number.isFinite(patch[k]))c[k]=Math.max(0,patch[k]);
    normalize(c);const ok=save();if(message)message.textContent=ok?'Изменения переданы в лист · статус сохранения в кабинете':'Не удалось сохранить. Вернись в лист и скачай JSON.';return ok;
  },
  back:()=>close()
};
function open(id){const p=profile();if(!p||!available().some(c=>c.id===id))return;if(overlay){active=id;picker.value=id;attach();return;}
  owner=p.id;active=id;priorOverflow=document.body.style.overflow;document.body.style.overflow='hidden';
  overlay=document.createElement('section');overlay.setAttribute('aria-label','Калькулятор персонажа');overlay.style.cssText='position:fixed;inset:0;z-index:1000;background:#ead5a8;display:flex;flex-direction:column';
  const bar=document.createElement('div');bar.style.cssText='display:flex;align-items:center;flex-wrap:wrap;gap:8px;padding:10px 14px;background:#f5e3bd;border-bottom:1px solid #ad9368';
  const back=document.createElement('button');back.textContent='← К листу';back.onclick=()=>close();bar.append(back);
  picker=document.createElement('select');picker.setAttribute('aria-label','Связанный персонаж');picker.style.cssText='width:auto;max-width:min(100%,300px)';for(const c of available())picker.add(new Option(c.name+' · '+c.level+' ур.',c.id));picker.value=id;picker.onchange=()=>{active=picker.value;attach();};bar.append(picker);
  const free=document.createElement('button');free.textContent='Свободный калькулятор';free.onclick=()=>{close();document.querySelector('.site-back')?.click();};if(!window.avatarCampaignEditor?.hero())bar.append(free);
  message=document.createElement('small');message.setAttribute('role','status');message.textContent='Загрузка калькулятора…';bar.append(message);
  frame=document.createElement('iframe');frame.title='Калькулятор связанного персонажа';frame.style.cssText='width:100%;flex:1;min-height:0;border:0';frame.addEventListener('load',()=>{if(overlay)attach();});overlay.append(bar,frame);frame.src='../?linked=1&v=linked1';document.body.append(overlay);
}
document.addEventListener('click',e=>{const b=e.target.closest('button[data-action="linked-calc"]');if(!b)return;e.preventDefault();e.stopImmediatePropagation();const c=char();if(c)open(c.id);},true);
document.addEventListener('keydown',e=>{if(e.key==='Escape'&&overlay)close();});
new MutationObserver(()=>{if(overlay&&!current())close(false);}).observe($('app'),{childList:true,subtree:true});
})();
