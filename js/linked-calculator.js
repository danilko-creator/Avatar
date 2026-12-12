'use strict';

function combatFormula(r){
 const groups=new Map();for(const d of r.ds||[]){if(!Number.isInteger(d.count)||d.count<1||![4,6,8,10,12,20,100].includes(d.die))continue;groups.set(d.die,(groups.get(d.die)||0)+d.count);}
 const spec=[...groups].map(([die,count])=>count+'d'+die).join('+');const bonus=Number(r.bonus)||0;
 return spec?spec+(bonus>0?'+'+bonus:bonus<0?String(bonus):''):'';
}
function combatDraftInfo(r){
 const title=active?.name||'Манипуляция',healing=/лечени|исцелени|восстановление хитов/i.test(title),formula=combatFormula(r);
 return {name:title,slot:'action',effect:formula?(healing?'heal':'damage'):'none',effect_dice:formula,amount:formula?0:Math.max(0,Number(r.bonus)||0),cost:Math.max(0,Number(r.cost)||0),notes:r.rerollWeapon||r.rollCap!==undefined?'Особый переброс или ограничение результата: мастер проверяет вручную.':''};
}

if(linkedFrame)(()=>{
  let host;try{host=parent.avatarLinkedHost;}catch{return;}if(!host)return;
  let linked=null,moonSpent=0,baseResource=0,baseMax=0,busy=false,lastPatch='';
  const copy=x=>JSON.parse(JSON.stringify(x));
  const originalCtx=ctx,originalRender=render,originalUpdate=update;
  const combatKeys=['used','capUsed','discountUsed','metalDiscount','lavaDiscount','surgeUses','healUsed','toughUsed','fanUsed','avRounds','avUses','avForm','avFlags','avSpiritRounds','avFlash','avFireUsed'];
  const stateKeys=[...combatKeys,'phase','cold','eclipse','school','mode','values'];
  const integer=(x,min,max)=>Math.max(min,Math.min(max,Math.floor(Number(x)||0)));
  const modFor=(h,k)=>AvatarRules.mod(h.stats[k]);
  const subIndex=(h,id,cl)=>h.level>=3&&typeof id==='string'&&new RegExp('^'+cl+'-[0-4]$').test(id)?Number(id.slice(-1)):-1;
  function buildState(h){
    const t=h.calcState?.classId===h.classId?h.calcState:{},state=copy(defaultState);
    for(const k of stateKeys)if(t[k]!==undefined&&(typeof t[k]===typeof state[k]||['metalDiscount','lavaDiscount','fanUsed','avFlash'].includes(k)))state[k]=copy(t[k]);
    if(!state.values||typeof state.values!=='object'||Array.isArray(state.values))state.values={};
    if(!state.avFlags||typeof state.avFlags!=='object'||Array.isArray(state.avFlags))state.avFlags={};
    for(const k of ['used','surgeUses','avRounds','avUses','avSpiritRounds','avFireUsed'])state[k]=integer(state[k],0,100000);
    if(!['day','night','full'].includes(state.phase))state.phase='day';
    if(!['normal','power','scale','guard'].includes(state.avForm))state.avForm='normal';
    moonSpent=integer(t.moonSpent,0,100000);
    const main=subIndex(h,h.mainSub,h.classId);
    let second=-1;if(h.level>=7){if(h.classId==='avatar'&&/^(water|earth|fire|air|martial)-[0-4]$/.test(h.secondSub||''))second=h.secondSub.replace('-',':');else if(h.classId!=='avatar')second=subIndex(h,h.secondSub,h.classId);}
    if(h.classId!=='avatar'&&second===main)second=-1;
    const stat=AvatarRules.mainAttr(h.classId,h.level,h.mainSub,h.combat);
    Object.assign(state,{e:h.classId,l:h.level,main,second,mod:modFor(h,stat),wis:modFor(h,'wis'),str:modFor(h,'str'),dex:modFor(h,'dex'),con:modFor(h,'con'),int:modFor(h,'int'),combatAttr:h.combat==='dex'?'dex':'str',native:['water','earth','fire','air'].includes(h.native)?h.native:'water',shorts:integer(h.shorts,0,2)});
    return state;
  }
  ctx=function(){const c=originalCtx();if(linked)c.max=baseMax+(c.moon||0);return c;};
  function syncSpent(){if(linked)s.spent=baseMax-baseResource+Math.min(moonSpent,ctx().moon||0);}
  function statePatch(){const t={classId:s.e,moonSpent};for(const k of stateKeys)if(s[k]!==undefined)t[k]=copy(s[k]);return {resource:baseResource,shorts:s.shorts,calcState:t};}
  function persist(extra={}){
    if(!linked||busy||host.combatContext?.()?.unit)return;const patch={...statePatch(),...extra},serialized=JSON.stringify(patch);
    if(serialized===lastPatch)return;
    if(host.commit(linked.id,patch))lastPatch=serialized;
    else $('linkedStatus').insertAdjacentHTML('beforeend','<p class="warning">Сохранение не подтверждено. Вернись в лист и проверь статус.</p>');
  }
  function lockedUI(){if(!linked)return;const c=ctx();
    $('tabs').querySelectorAll('button').forEach(b=>b.disabled=true);
    $('character').querySelectorAll('[data-key]').forEach(el=>{if(!['phase','cold','eclipse','school'].includes(el.dataset.key))el.disabled=true;});
    $('linkedStatus').innerHTML='<div class="chip">Связанный герой: <b>'+esc(linked.name)+'</b> · '+linked.level+' ур.</div><small>Параметры из листа. Основной ресурс: '+baseResource+' / '+baseMax+(c.moon?' · Лунный: '+Math.max(0,c.moon-moonSpent)+' / '+c.moon:'')+'.</small><div class="actions" style="margin:8px 0"><button id="linkedBack">К листу персонажа</button></div>';
    $('linkedBack').onclick=()=>host.back();const inBattle=!!host.combatContext?.()?.unit;$('apply').textContent=inBattle?'Передать в бой':'Учесть расход';if(inBattle){for(const key of ['rest','shortRest','capstone','resetRound'])$(key).disabled=true;$('linkedStatus').insertAdjacentHTML('beforeend','<p class="booknote">В бою расход и классовые эффекты применяются после подтверждения мастером. Ход сбрасывается сервером.</p>');}
  }
  save=function(){if(linked&&!busy)persist();};
  render=function(){if(linked&&!busy)syncSpent();originalRender();lockedUI();};
  update=function(){originalUpdate();lockedUI();};
  function applyCost(cost,recovery,moon){const spend=Math.max(0,Number(cost)||0),lunar=Math.min(Math.max(0,moon-moonSpent),spend);moonSpent+=lunar;baseResource=clamp(baseResource-(spend-lunar)+Math.max(0,Number(recovery)||0),0,baseMax);}
  for(const id of ['apply','rest','shortRest','capstone','resetRound']){
    const el=$(id),fn=el.onclick;el.onclick=function(e){if(!linked)return;if(el.disabled)return;const r=id==='apply'?current:null,oldShorts=s.shorts,oldCap=s.capUsed,oldMoon=ctx().moon||0;
      if(id==='apply'&&(!r||r.errors.length||r.cost<0||r.load<0))return;
      if(host.combatContext?.()?.unit){if(id!=='apply')return;const saved=copy(s),beforeBase=baseResource,beforeMoon=moonSpent,hero=host.getHero();if(!hero)return;let proposal;busy=true;try{fn.call(this,e);applyCost(r.cost,r.recovery,oldMoon);proposal={...combatDraftInfo(r),cost:Math.max(0,beforeBase-baseResource),calc:{expected_resource:hero.resource,expected_state:hero.calcState??null,state:statePatch().calcState,recovery:Math.max(0,baseResource-beforeBase)}};}finally{s=saved;baseResource=beforeBase;moonSpent=beforeMoon;syncSpent();update();busy=false;}if(!host.propose?.(proposal))$('linkedStatus').insertAdjacentHTML('beforeend','<p class="warning">Не удалось передать расчёт. Обнови лист и повтори.</p>');return;}
      busy=true;try{fn.call(this,e);}finally{busy=false;}
      const extra={};
      if(id==='apply')applyCost(r.cost,r.recovery,oldMoon);
      else if(id==='rest'){baseResource=baseMax;moonSpent=0;Object.assign(extra,{hp:linked._maxhp,temp:0,deathOk:0,deathFail:0});}
      else if(id==='shortRest'&&s.shorts>oldShorts)baseResource=clamp(baseResource+AvatarRules.shortRecovery(s.l),0,baseMax);
      else if(id==='capstone'&&!oldCap&&s.capUsed)baseResource=clamp(baseResource+6,0,baseMax);
      syncSpent();busy=true;try{update();}finally{busy=false;}persist(extra);
    };
  }
  const localRoll=$('roll').onclick;
  $('roll').onclick=function(e){const r=current;if(!host.combatContext?.()?.unit)return localRoll.call(this,e);if(!r||r.errors.length)return;const spec=combatFormula(r);if(!spec)return;const send=parent.avatarCampaignCombat;send.roll(spec,active?.name||'Манипуляция').then(x=>{$('rollout').textContent='Сетевой бросок: '+x.total+' ('+x.rolls.join(', ')+')'+(r.rerollWeapon||r.rollCap!==undefined?' · Особый переброс / предел проверяет мастер':'');}).catch(e=>{$('rollout').textContent=e.message||'Не удалось выполнить бросок';});};
  window.avatarLinkedCalculator={attach(h){
    linked=copy(h);baseMax=Math.max(0,Number(h._maxres)||0);baseResource=clamp(Number(h.resource)||0,0,baseMax);lastPatch='';s=buildState(h);syncSpent();
    busy=true;try{showView('calc');render();}finally{busy=false;}
    lastPatch=JSON.stringify(statePatch());
  }};
  document.querySelector('main > header').hidden=true;
  document.querySelector('main > footer').hidden=true;
  document.addEventListener('keydown',e=>{if(e.key==='Escape')host.back();});
})();

if(campaignCalcFrame){
  showView('calc');
  document.querySelector('main > header').hidden=true;
  document.querySelector('main > footer').hidden=true;
  document.querySelector('.appnav').hidden=true;
  const send=document.createElement('button');send.type='button';send.textContent='Передать расчёт в бой';send.onclick=()=>{if(!current||current.errors.length)return;try{if(parent.avatarCampaignCombat?.draft(combatDraftInfo(current)))parent.avatarCampaignCalculator?.close();else $('rollout').textContent='Нет активного сражения или доступного участника.';}catch{$('rollout').textContent='Не удалось передать расчёт.';}};$('apply').after(send);
  $('linkedStatus').innerHTML='<p class="booknote">Свободный калькулятор кампании. Расчёты не изменяют листы персонажей.</p>';
  document.addEventListener('keydown',e=>{if(e.key==='Escape'){try{parent.avatarCampaignCalculator?.close();}catch{}}});
}
