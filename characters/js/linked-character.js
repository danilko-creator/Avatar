'use strict';
// The existing account page stays open so its save queue remains active.
(()=>{
let owner=null,active=null,frame=null,overlay=null,picker=null,message=null,priorOverflow='';
const clone=x=>JSON.parse(JSON.stringify(x));
let freeWindow=null,freeOwner=null,linkedBaseline=null;
const campaignMode=()=>!!window.avatarCampaignCalculator?.context?.();
function floating(panel,bar){
 panel.classList.add('campaign-calc-window');
 panel.style.cssText='position:fixed;z-index:1200;display:flex;flex-direction:column;left:0;top:0;width:min(860px,calc(100vw - 16px));height:min(740px,calc(100dvh - 16px));min-width:min(320px,calc(100vw - 16px));min-height:160px;max-width:calc(100vw - 8px);max-height:calc(100dvh - 8px);background:#ead5a8;border:1px solid #ad9368;border-radius:10px;box-shadow:0 10px 35px #0006;overflow:hidden;resize:both;';
 bar.style.cssText+=';cursor:move;touch-action:none;user-select:none;flex-shrink:0;';
 bar.tabIndex=0;bar.setAttribute('aria-label','Переместить окно калькулятора. Используй стрелки или перетащи заголовок.');
 const position=(x,y)=>{const maxX=Math.max(0,window.innerWidth-panel.offsetWidth),maxY=Math.max(0,window.innerHeight-panel.offsetHeight);panel.style.left=Math.max(0,Math.min(maxX,x))+'px';panel.style.top=Math.max(0,Math.min(maxY,y))+'px';};
 let drag=null;
 bar.addEventListener('pointerdown',e=>{if(e.button!==0||e.target.closest('button,select,input,a'))return;const r=panel.getBoundingClientRect();drag={id:e.pointerId,x:e.clientX-r.left,y:e.clientY-r.top};bar.setPointerCapture(e.pointerId);e.preventDefault();});
 bar.addEventListener('pointermove',e=>{if(drag?.id===e.pointerId)position(e.clientX-drag.x,e.clientY-drag.y);});
 const end=e=>{if(drag?.id===e.pointerId)drag=null;};
 bar.addEventListener('pointerup',end);bar.addEventListener('pointercancel',end);bar.addEventListener('lostpointercapture',end);
 bar.addEventListener('keydown',e=>{if(e.target!==bar||!['ArrowLeft','ArrowRight','ArrowUp','ArrowDown'].includes(e.key))return;e.preventDefault();position(panel.offsetLeft+(e.key==='ArrowRight'?16:e.key==='ArrowLeft'?-16:0),panel.offsetTop+(e.key==='ArrowDown'?16:e.key==='ArrowUp'?-16:0));});
 const fit=()=>position(panel.offsetLeft,panel.offsetTop);
 window.addEventListener('resize',fit);
 const ro=typeof ResizeObserver==='function'?new ResizeObserver(fit):null;ro?.observe(panel);
 panel._disposeFloating=()=>{window.removeEventListener('resize',fit);ro?.disconnect();};
 document.body.append(panel);position(window.innerWidth-panel.offsetWidth-16,Math.max(8,(window.innerHeight-panel.offsetHeight)/2));
}
function closeFree(){if(!freeWindow)return;freeWindow._disposeFloating?.();freeWindow.remove();freeWindow=freeOwner=null;}
function openFree(){
 const ctx=window.avatarCampaignCalculator?.context?.();if(!ctx||!profile())return;
 if(freeWindow){freeWindow.hidden=false;freeWindow.style.display='flex';freeWindow.style.zIndex='1202';return;}
 if(overlay)close(false);
 freeOwner=profile().id;
 const panel=document.createElement('section');panel.setAttribute('aria-label','Свободный калькулятор кампании');panel.setAttribute('role','region');
 const bar=document.createElement('div');bar.style.cssText='display:flex;align-items:center;gap:8px;padding:8px 10px;background:#f5e3bd;border-bottom:1px solid #ad9368';
 const title=document.createElement('strong');title.textContent='Калькулятор · свободный режим';title.style.flex='1';bar.append(title);
 const minimize=document.createElement('button');minimize.type='button';minimize.textContent='Свернуть';minimize.onclick=()=>{panel.hidden=true;panel.style.display='none';};bar.append(minimize);
 const closeBtn=document.createElement('button');closeBtn.type='button';closeBtn.textContent='Закрыть';closeBtn.onclick=closeFree;bar.append(closeBtn);
 const child=document.createElement('iframe');child.title='Боевой калькулятор кампании';child.style.cssText='width:100%;flex:1;min-height:0;border:0;background:#ead5a8';child.src='../?campaignCalc=1&v=14combat1';
 panel.append(bar,child);freeWindow=panel;floating(panel,bar);
}
window.avatarCampaignCalculator={context:()=>null,open:openFree,close:closeFree};
const available=()=>{const hero=window.avatarCampaignEditor?.hero();return hero?[hero]:roleChars(profile());};
const current=()=>profile()?.id===owner?available().find(c=>c.id===active):null;
function close(refresh=true){
  if(!overlay)return;const id=active;owner=null;active=null;linkedBaseline=null;overlay._disposeFloating?.();overlay.remove();overlay=frame=picker=message=null;document.body.style.overflow=priorOverflow;
  if(refresh&&profile()){if(available().some(c=>c.id===id)){if(!window.avatarCampaignEditor?.hero())selected=id;tab='combat';}render();}
}
function getHero(){const c=current();if(!c)return null;return {...clone(normalize(c)),_maxhp:maxhp(c),_maxres:maxres(c)};}
const fingerprint=c=>JSON.stringify([c.id,c.classId,c.level,c.mainSub,c.secondSub,c.combat,c.native,c.stats,c.hp,c.hpBonus,c.resource,c.resBonus,c.shorts,c.temp,c.deathOk,c.deathFail,c.calcState]);
function attach(){const h=getHero();if(!h){close(false);return;}try{const bridge=frame.contentWindow.avatarLinkedCalculator;if(!bridge)throw Error('calculator');linkedBaseline=fingerprint(h);bridge.attach(h);message.textContent='Связан: '+h.name+' · '+h.level+' ур. · сохранение в листе';}catch{message.textContent='Не удалось загрузить калькулятор. Закрой его и попробуй снова.';}}
window.avatarLinkedHost={
  getHero,
  open,
  combatContext:()=>{const c=window.avatarCampaignCombat?.context?.();return c?.linked?c:null;},
  propose(info){const c=current();if(!c||!window.avatarCampaignCombat?.context?.()?.unit)return false;if(linkedBaseline!==fingerprint(normalize(c))){if(message)message.textContent='Лист изменился. Обнови калькулятор из листа.';return false;}return window.avatarCampaignCombat.draft(info);},
  commit(id,patch){const c=current();if(!c||c.id!==id||!patch||patch.calcState?.classId!==c.classId)return false;if(campaignMode()&&linkedBaseline!==fingerprint(normalize(c))){if(message)message.textContent='Лист изменился. Нажми «Обновить из листа», чтобы продолжить.';return false;}
    c.resource=clamp(patch.resource,0,maxres(c));c.shorts=clamp(patch.shorts,0,2);c.calcState=clone(patch.calcState);
    for(const k of ['hp','temp','deathOk','deathFail'])if(Object.hasOwn(patch,k)&&Number.isFinite(patch[k]))c[k]=Math.max(0,patch[k]);
    normalize(c);const ok=save();if(ok)linkedBaseline=fingerprint(c);if(message)message.textContent=ok?'Изменения переданы в лист · статус сохранения в кабинете':'Не удалось сохранить. Вернись в лист и скачай JSON.';return ok;
  },
  back:()=>close()
};
function open(id){const p=profile();if(!p||!available().some(c=>c.id===id))return;if(overlay){active=id;picker.value=id;attach();return;}
  closeFree();owner=p.id;active=id;priorOverflow=document.body.style.overflow;const float=campaignMode();if(!float)document.body.style.overflow='hidden';
  overlay=document.createElement('section');overlay.setAttribute('aria-label','Калькулятор персонажа');overlay.style.cssText='position:fixed;inset:0;z-index:1000;background:#ead5a8;display:flex;flex-direction:column';
  const bar=document.createElement('div');bar.style.cssText='display:flex;align-items:center;flex-wrap:wrap;gap:8px;padding:10px 14px;background:#f5e3bd;border-bottom:1px solid #ad9368';
  const back=document.createElement('button');back.textContent=float?'Закрыть':'← К листу';back.onclick=()=>close();bar.append(back);
  picker=document.createElement('select');picker.setAttribute('aria-label','Связанный персонаж');picker.style.cssText='width:auto;max-width:min(100%,300px)';for(const c of available())picker.add(new Option(c.name+' · '+c.level+' ур.',c.id));picker.value=id;picker.onchange=()=>{active=picker.value;attach();};bar.append(picker);
  const free=document.createElement('button');free.textContent='Свободный калькулятор';free.onclick=()=>{close();document.querySelector('.site-back')?.click();};if(!window.avatarCampaignEditor?.hero())bar.append(free);if(float){const title=document.createElement('strong');title.textContent='Калькулятор персонажа';title.style.flex='1';bar.prepend(title);const reload=document.createElement('button');reload.type='button';reload.textContent='Обновить из листа';reload.onclick=attach;bar.append(reload);}
  message=document.createElement('small');message.setAttribute('role','status');message.textContent='Загрузка калькулятора…';bar.append(message);
  frame=document.createElement('iframe');frame.title='Калькулятор связанного персонажа';frame.style.cssText='width:100%;flex:1;min-height:0;border:0';frame.addEventListener('load',()=>{if(overlay)attach();});overlay.append(bar,frame);frame.src='../?linked=1&v=14combat1';if(float)floating(overlay,bar);else document.body.append(overlay);
}
document.addEventListener('click',e=>{const b=e.target.closest('button[data-action="linked-calc"]');if(!b)return;e.preventDefault();e.stopImmediatePropagation();const c=char();if(c)open(c.id);},true);
document.addEventListener('keydown',e=>{if(e.key==='Escape'&&overlay)close();else if(e.key==='Escape'&&freeWindow)closeFree();});
new MutationObserver(()=>{if(overlay&&!current())close(false);if(freeWindow&&(!campaignMode()||profile()?.id!==freeOwner))closeFree();}).observe($('app'),{childList:true,subtree:true});
})();
