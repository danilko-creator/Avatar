const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm');
const source=fs.readFileSync(process.argv[2]||__dirname+'/../characters/js/cloud-auth.js','utf8');
const formScript=source.slice(source.indexOf('  renderAuth = function()'),source.indexOf('  async function openSession'));
let calls=[],elements={};
const $=id=>elements[id]??=({value:'example',isConnected:true,focus(){},querySelector:q=>q==='#cloudConsent'?$('cloudConsent'):$('submit')});
const ctx={$,roleRoot:{},notice:{},guest:{chars:[]},authMode:'register',recovery:false,enterGuest(){},redirect(){},queueMicrotask,consentVersion:'registration-v1',client:{auth:{async signUp(args){calls.push(args);return {data:{session:null}}}}}};
vm.runInNewContext(formScript,ctx);
(async()=>{
 ctx.renderAuth();
 assert.match($('app').innerHTML,/type="checkbox"[^>]+required/);
 const consent=$('cloudConsent'),submit=$('submit'),send=()=>$('cloudForm').onsubmit({preventDefault(){}});
 assert.equal(consent.checked,false);assert.equal(submit.disabled,true);
 await send();assert.equal(calls.length,0);
 for(const checked of [true,false,true]){consent.checked=checked;consent.onchange();assert.equal(submit.disabled,!checked)}
 await Promise.all([send(),send()]);assert.equal(calls.length,1);assert.equal(calls[0].options.data.personal_data_consent,true);
 for(const mode of ['login','reset','recovery']){ctx.recovery=mode==='recovery';ctx.authMode=mode;ctx.renderAuth();assert.doesNotMatch($('app').innerHTML,/cloudConsent/);assert.equal(submit.disabled,false)}
 ctx.recovery=false;ctx.authMode='register';ctx.renderAuth();assert.equal(consent.checked,false);assert.equal(submit.disabled,true);
 console.log('Registration checks passed')
})()
