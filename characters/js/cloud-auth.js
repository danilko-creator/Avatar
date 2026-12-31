'use strict';
// The legacy local mode remains available until the backend is configured.
(() => {
  const cfg = window.AVATAR_CLOUD || {};
  if (!cfg.url || !cfg.publishableKey) { render(); return; }
  const consentVersion='registration-v1';
  const legacy = db;
  const GUEST_KEY='avatarGuestCharacters.v1', GUEST_ID='local-guest';
  let guest={chars:[],claimOwner:null}, guestStorageError=false;
  try {const g=JSON.parse(localStorage.getItem(GUEST_KEY));if(g&&Array.isArray(g.chars))guest=g;} catch{}
  const isGuest=()=>db.active===GUEST_ID;
  function persistGuest(){try{localStorage.setItem(GUEST_KEY,JSON.stringify(guest));guestStorageError=false;return true;}catch{guestStorageError=true;originalNotify('Не удалось сохранить гостевых героев. Скачай JSON перед выходом.');return false;}}
  function enterGuest(){if(guest.claimOwner){originalNotify('Перенос ожидает завершения. Войди в тот же аккаунт.');return;}db={profiles:[{id:GUEST_ID,name:'Гость',chars:guest.chars}],active:GUEST_ID};selected=guest.chars[0]?.id??null;tab='main';rollText='';render();}
  function guestAuth(mode){if(!persistGuest())return;db={profiles:[],active:null};selected=null;authMode=mode;renderAuth();}
  async function claimGuest(u){
    if(!guest.chars.length)return null;
    if(guest.claimOwner&&guest.claimOwner!==u.id){originalNotify('Гостевые герои ожидают переноса в другой аккаунт.');return null;}
    guest.claimOwner=u.id;
    if(!persistGuest())throw Error('guest storage');
    const {data,error}=await client.rpc('avatar_claim_guest',{guest_characters:guest.chars});
    if(error||!Array.isArray(data)||!guest.chars.every(g=>data.some(c=>c.id===g.id)))throw Error('guest transfer');
    const count=guest.chars.length;
    const previous=guest;guest={chars:[],claimOwner:null};
    if(!persistGuest()){guest=previous;throw Error('guest storage cleanup');}
    return {characters:data,count};
  }
  db = {profiles:[],active:null};
  let client, accountId = null, pending = null, timerId, writing = null, dirty = false, loading = false, recovery = false, baseSheets = [], refreshing = false;
  const originalRender = render, originalNotify = notify;
  const notice = $('accountNotice');
  const setStatus = (message) => { const el = $('saveState'); if(el) el.textContent=message; };
  const waitScreen = (message) => { roleRoot.hidden=true; $('account').innerHTML=''; $('app').innerHTML='<div class="panel auth"><p>'+esc(message)+'</p></div>'; };
  const redirect = () => location.origin+location.pathname.replace(/index\.html$/,'');
  const fail = (message) => { dirty=true; setStatus('Не сохранено в облаке'); originalNotify(message); };
  const snapshot = () => { const p=profile(); return p&&p.id===accountId ? {owner:accountId,characters:JSON.parse(JSON.stringify(p.chars))} : null; };
  async function flush(){
    clearTimeout(timerId);
    if(writing){await writing; if(pending) return flush(); return !dirty;}
    if(!pending) return !dirty;
    const row=pending; pending=null;
    if(row.owner!==accountId)return false;
    writing=(async()=>{
      try{
        const {data,error}=await client.rpc('avatar_save_sheets',{expected:baseSheets,replacement:row.characters});
        if(error) throw error;
        if(accountId!==row.owner)return;baseSheets=JSON.parse(JSON.stringify(data));dirty=!!pending;setStatus(dirty?'Сохранение…':'Сохранено в облаке');
      }catch(e){if(accountId!==row.owner)return;if(!pending)pending=row;fail(String(e.message).includes('SHEET_CONFLICT')?'Данные изменились на сервере. Скачай JSON несохранённых изменений и перезагрузи страницу.':'Не удалось сохранить персонажей. Повтори сохранение или скачай JSON.');}
    })();
    await writing;writing=null;
    if(pending&&!dirty)return flush();
    return !dirty;
  }
  save = function(){
    if(isGuest()){guest.chars=profile().chars;const ok=persistGuest();setStatus(ok?'Сохранено в этом браузере':'Не сохранено — скачай JSON');return ok;}
    const row=snapshot(); if(!row)return false;
    pending=row;dirty=true;setStatus('Сохранение…');clearTimeout(timerId);timerId=setTimeout(()=>flush(),650);return true;
  };
  render = function(){
    originalRender();
    if(isGuest()){
      notice.innerHTML='<b>Гостевой режим.</b> Герои сохранены в этом браузере. Войди или зарегистрируйся, чтобы автоматически перенести их в аккаунт.';
      $('account').innerHTML='<span class="muted">Гость</span><button id="guestLogin">Войти</button><button id="guestRegister" class="primary">Регистрация</button>';
      $('guestLogin').onclick=()=>guestAuth('login');$('guestRegister').onclick=()=>guestAuth('register');
      setStatus(guestStorageError?'Не сохранено — скачай JSON':'Сохранено в этом браузере');
      return;
    }
    if(profile()){notice.innerHTML='<b>Облачный личный кабинет.</b> Персонажи сохраняются в аккаунте.';setStatus(dirty?'Есть несохранённые изменения':'Сохранено в облаке');
      const side=$('saveState');if(side&&!$('cloudRetry')){const b=document.createElement('button');b.id='cloudRetry';b.textContent='Сохранить в облако';b.style.cssText='width:100%;margin-top:8px';b.onclick=async()=>{save();if(await flush())originalNotify('Сохранено в облаке')};side.after(b);}
      if($('saveState')&&legacy.profiles.some(p=>!p.demo&&p.chars?.length)&&!$('legacyTransfer')){
        const side=$('saveState');const b=document.createElement('button');b.id='legacyTransfer';b.textContent='Перенести локальных героев';b.style.cssText='width:100%;margin-top:8px';b.onclick=()=>{
          const candidates=legacy.profiles.filter(p=>!p.demo&&p.chars?.length);
          if(!candidates.length)return originalNotify('Нет локальных персонажей для переноса.');
          const list=candidates.map((p,i)=>(i+1)+'. '+p.name+' ('+p.chars.length+')').join('\n');
          const choice=prompt('Выбери номер своего старого профиля. Герои будут скопированы в текущий аккаунт.\n'+list);
          const p=candidates[Number(choice)-1];if(!p)return;
          if(!confirm('Скопировать персонажей профиля «'+p.name+'» в этот аккаунт?'))return;
          const dest=profile();for(const x of p.chars)if(!dest.chars.some(c=>c.id===x.id))dest.chars.push(x.recordKind==='simple'?normalizeNpc(JSON.parse(JSON.stringify(x))):['creatures','items','encounters'].includes(x.recordKind)?normalizeWorkshopRecord(x.recordKind,JSON.parse(JSON.stringify(x))):normalize(JSON.parse(JSON.stringify(x))));
          selected=dest.chars[0]?.id??null;commit();originalNotify('Герои скопированы; проверь статус сохранения.');
        };side?.after(b);
      }
    }
  };
  renderAuth = function(){
    roleRoot.hidden=true;workspace='player';
    $('account').innerHTML='';
    notice.innerHTML='<b>Личный кабинет.</b> Можно создать героя без регистрации и позже перенести его в аккаунт.';
    const mode=recovery?'recovery':authMode;
    const title=mode==='register'?'Регистрация':mode==='reset'?'Восстановление пароля':mode==='recovery'?'Новый пароль':'Вход в аккаунт';
    const register=mode==='register', reset=mode==='reset', recover=mode==='recovery';
    $('app').innerHTML='<div class="panel auth"><div class="eyebrow">Личный кабинет</div><h2>'+title+'</h2><p class="muted">Персонажи сохраняются в твоём аккаунте.</p><p class="mini muted">Регистрация и восстановление пароля требуют подтверждения по почте. Пока отправка писем может быть ограничена настройками сервиса.</p>'+
      (recover?'':'<div class="tabs"><button type="button" id="cloudLogin">Вход</button><button type="button" id="cloudRegister">Регистрация</button></div>')+
      '<form id="cloudForm" class="stack">'+
      (register?'<label>Имя игрока<input id="cloudName" maxlength="60" required autocomplete="nickname"></label>':'')+
      (recover?'':'<label>Электронная почта<input id="cloudEmail" type="email" required autocomplete="email" maxlength="254"></label>')+
      (reset?'':'<label>Пароль<input id="cloudPassword" type="password" required '+(register||recover?'minlength="8" autocomplete="new-password"':'autocomplete="current-password"')+'></label>')+
      (register?'<label class="registration-consent"><input type="checkbox" id="cloudConsent" name="personalDataConsent" autocomplete="off" required><span>Я даю согласие на обработку моих персональных данных (имени игрока и адреса электронной почты) для создания и обслуживания аккаунта.</span></label>':'')+
      '<button class="primary" type="submit"'+(register?' disabled':'')+'>'+(register?'Создать аккаунт':reset?'Отправить письмо':recover?'Сохранить пароль':'Войти')+'</button></form>'+
      (recover?'':'<button id="cloudReset" style="width:100%;margin-top:12px">Забыли пароль?</button>')+
      '<p id="cloudMessage" class="mini" role="status"></p>'+
      (recover?'':'<hr><button id="enterGuest" style="width:100%" '+(guest.claimOwner?'disabled':'')+'>'+(guest.chars.length?'Продолжить как гость ('+guest.chars.length+')':'Продолжить как гость')+'</button><p class="mini muted">Гостевые персонажи автоматически переносятся в аккаунт при входе с этого браузера.</p>')+'</div>';
    if(!recover)$('enterGuest').onclick=enterGuest;
    if(!recover){$('cloudLogin').onclick=()=>{authMode='login';renderAuth()};$('cloudRegister').onclick=()=>{authMode='register';renderAuth()};$('cloudReset').onclick=()=>{authMode='reset';renderAuth()};}
    const form=$('cloudForm'),submit=form.querySelector('button[type="submit"]'),message=$('cloudMessage');
    const consent=register?form.querySelector('#cloudConsent'):null;
    let sending=false;
    const syncSubmit=()=>{submit.disabled=sending||(register&&!consent?.checked)};
    if(consent){
      consent.checked=false;
      consent.onchange=()=>{syncSubmit();if(consent.checked)message.textContent=''};
      form.onreset=()=>queueMicrotask(syncSubmit);
    }
    syncSubmit();
    form.onsubmit=async e=>{
      e.preventDefault();
      if(sending||!form.isConnected)return;
      if(register&&!consent?.checked){
        syncSubmit();message.textContent='Для регистрации нужно согласие на обработку персональных данных.';
        consent?.focus();return;
      }
      if(!client)return originalNotify('Сервис аккаунтов недоступен.');
      sending=true;syncSubmit();if(consent)consent.disabled=true;message.textContent='';
      const email=$('cloudEmail')?.value.trim(),password=$('cloudPassword')?.value;
      try{
        let result;
        if(register)result=await client.auth.signUp({email,password,options:{data:{name:$('cloudName').value.trim(),personal_data_consent:true,consent_version:consentVersion},emailRedirectTo:redirect()}});
        else if(reset)result=await client.auth.resetPasswordForEmail(email,{redirectTo:redirect()});
        else if(recover)result=await client.auth.updateUser({password});
        else result=await client.auth.signInWithPassword({email,password});
        if(result.error)throw result.error;
        if(recover){recovery=false;await openSession((await client.auth.getSession()).data.session);}
        else if(register&&!result.data.session)message.textContent='Если регистрация доступна, на почту придёт письмо с подтверждением.';
        else if(reset)message.textContent='Если аккаунт существует, на почту придёт ссылка восстановления.';
        else if(result.data.session)await openSession(result.data.session);
      }catch(e){message.textContent=({email_address_not_authorized:'Отправка писем на этот адрес пока не разрешена. Обратись к администратору сайта.',email_not_confirmed:'Подтверди электронную почту по ссылке из письма.',invalid_credentials:'Неверная почта или пароль.',over_email_send_rate_limit:'Лимит отправки писем исчерпан. Попробуй позже.'}[e.code]||'Не удалось выполнить запрос. Проверь данные или попробуй позже.');}finally{sending=false;if(consent)consent.disabled=false;syncSubmit();}
    };
  };
  async function openSession(session){
    if(recovery||loading||!session?.user||accountId===session.user.id)return;
    loading=true;waitScreen('Загрузка персонажей…');
    try{
      const u=session.user;if(!u.email_confirmed_at){await client.auth.signOut();clearAccount();originalNotify('Подтверди электронную почту перед входом.');return;}const {data,error}=await client.from('avatar_character_sheets').select('characters').eq('owner',u.id).maybeSingle();
      if(error)throw error;
      const live=(await client.auth.getSession()).data.session;
      if(!live||live.user.id!==u.id)return;
      let chars=Array.isArray(data?.characters)?data.characters:[];
      const claimed=await claimGuest(u);
      if(claimed)chars=claimed.characters;
      const stillLive=(await client.auth.getSession()).data.session;
      if(!stillLive||stillLive.user.id!==u.id)return;
      baseSheets=JSON.parse(JSON.stringify(chars));accountId=u.id;db={profiles:[{id:u.id,name:String(u.user_metadata?.name||u.email||'Игрок'),chars}],active:u.id};
      selected=db.profiles[0].chars[0]?.id??null;tab='main';dirty=false;pending=null;render();window.avatarCampaignResume?.restore();
      if(claimed)originalNotify('Гостевые персонажи перенесены в аккаунт: '+claimed.count);
    }catch(e){waitScreen('Не удалось загрузить или перенести персонажей. Гостевые данные сохранены в браузере.');const b=document.createElement('button');b.textContent='Повторить';b.onclick=()=>location.reload();$('app').querySelector('.panel').append(b);originalNotify('Ошибка облачного аккаунта.');}finally{loading=false;}
  }
  function clearAccount(){window.avatarCampaignResume?.forget();recovery=false;clearTimeout(timerId);pending=null;dirty=false;baseSheets=[];accountId=null;db={profiles:[],active:null};selected=null;rollText='';authMode='login';renderAuth();}
  document.addEventListener('click',async e=>{
    const b=e.target.closest('button[data-action="logout"]');if(!b)return;
    e.preventDefault();e.stopImmediatePropagation();b.disabled=true;
    if(window.avatarCampaignEditor&&!(await window.avatarCampaignEditor.flush())){b.disabled=false;return originalNotify('Сначала сохрани изменения листа кампании или экспортируй JSON.');}
    if(!(await flush())){b.disabled=false;return originalNotify('Сначала сохрани изменения или экспортируй JSON.');}
    const {error}=await client.auth.signOut();if(error){b.disabled=false;return originalNotify('Не удалось выйти из аккаунта.');}clearAccount();
  },true);

  window.avatarCampaignCloud={
    ready:()=>!!accountId&&profile()?.id===accountId&&!recovery,
    watch(onChange){
      const owner=accountId;if(!this.ready()||!client)return ()=>{};
      let disposed=false;const channel=client.channel('avatar-campaign-'+owner)
        .on('postgres_changes',{event:'INSERT',schema:'public',table:'avatar_campaign_signals',filter:'owner=eq.'+owner},()=>{if(!disposed&&accountId===owner)onChange();})
        .on('postgres_changes',{event:'UPDATE',schema:'public',table:'avatar_campaign_signals',filter:'owner=eq.'+owner},()=>{if(!disposed&&accountId===owner)onChange();})
        .subscribe(status=>{if(status==='SUBSCRIBED'&&!disposed&&accountId===owner)onChange();});
      return ()=>{if(disposed)return;disposed=true;client.removeChannel(channel).catch(()=>{});};
    },
    async syncSheets(){
      const owner=accountId;if(!owner||refreshing||dirty||pending||writing)return false;
      refreshing=true;
      try{
        const {data,error}=await client.from('avatar_character_sheets').select('characters').eq('owner',owner).maybeSingle();
        if(error)throw error;
        if(owner!==accountId||dirty||pending||writing||profile()?.id!==owner)return false;
        const remote=data?.characters||[];
        if(JSON.stringify(remote)===JSON.stringify(baseSheets))return true;
        baseSheets=JSON.parse(JSON.stringify(remote));profile().chars=JSON.parse(JSON.stringify(remote));if(!window.avatarCampaignEditor?.hero())render();return true;
      }finally{refreshing=false;}
    },
    async call(action,args={}){
      const owner=accountId;if(!this.ready())throw Error('AUTH_REQUIRED');
      if(action!=='list'&&action!=='view'&&action!=='map_view'&&action!=='map_move'){
        if(!(await flush()))throw Error('UNSAVED_SHEETS');
        if(owner!==accountId)throw Error('AUTH_REQUIRED');
      }
      const {data,error}=await client.rpc('avatar_campaign',{action,args});
      if(error)throw error;
      if(owner!==accountId)throw Error('AUTH_REQUIRED');
      if(action!=='list'&&action!=='view'&&action!=='map_view'&&action!=='map_move')await this.syncSheets().catch(()=>false);
      return data;
    }
  };
  window.addEventListener('beforeunload',e=>{if(dirty||guestStorageError){e.preventDefault();e.returnValue='';}});
  window.addEventListener('online',()=>{if(pending)flush()});
  document.querySelector('.site-back')?.addEventListener('click',async e=>{if(!dirty)return;e.preventDefault();const href=e.currentTarget.href;if(await flush())location.href=href;else originalNotify('Не удалось сохранить изменения. Скачай JSON перед выходом.');});
  notice.innerHTML='<b>Облачный личный кабинет.</b> Вход по почте; персонажи сохраняются в аккаунте. Для резервной копии доступен JSON.';
  waitScreen('Подключение к аккаунту…');
  const sdk=document.createElement('script');sdk.src='https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.120.0';
  sdk.onerror=()=>{waitScreen('Не удалось подключиться к сервису аккаунтов.');const b=document.createElement('button');b.textContent='Продолжить как гость';b.onclick=enterGuest;$('app').querySelector('.panel').append(b);};
  sdk.onload=()=>{
    try{
      client=window.supabase.createClient(cfg.url,cfg.publishableKey);
      client.auth.onAuthStateChange((event,session)=>{
        if(event==='PASSWORD_RECOVERY'){recovery=true;renderAuth();return;}
        if(event==='SIGNED_OUT'){clearAccount();return;}
        if(event==='INITIAL_SESSION'||event==='SIGNED_IN')setTimeout(()=>{if(session)openSession(session);else if(!recovery&&!accountId&&!isGuest()){authMode='login';renderAuth()}},0);
      });
    }catch(e){waitScreen('Ошибка настройки сервиса аккаунтов.');}
  };
  document.head.append(sdk);
})();
