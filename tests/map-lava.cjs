const fs=require('fs'),assert=require('assert'),vm=require('vm')
let frames=[],fills=[],gradients=[],nodes={}
const ctx=new Proxy({measureText(){return {width:55}},createRadialGradient(...a){gradients.push(a);return {addColorStop(){}}},fillRect(){fills.push(this.fillStyle)}},{get:(o,k)=>o[k]||(()=>{})})
class Element{
 constructor(){this.style={setProperty(){}};this.children=[];this.classList={toggle(){},add(){},remove(){}}}
 get firstElementChild(){return this}
 set innerHTML(html){
   this.html=html
   for(const [,id] of html.matchAll(/\bid=["']?([\w-]+)/g)) {
     const node=new Element();node.parentElement=this;nodes['#'+id]=node
   }
 }
 querySelectorAll(){return []}
 insertAdjacentHTML(){}
 querySelector(k){if(k.startsWith('#'))return nodes[k]||null;return nodes[k]??=new Element()}
 getBoundingClientRect(){return {left:0,top:0,width:1000,height:600}}
 getContext(){return ctx}
 setPointerCapture(){}
 addEventListener(k,f){this[k]=f}
 append(...args){this.children.push(...args)}
 replaceChildren(...args){this.children=args}
 contains(){return false}
 setAttribute(){}
 reportValidity(){return true}
}
Object.assign(global,{window:global,document:Object.assign(new Element(),{createElement:()=>new Element(),createTextNode:String}),devicePixelRatio:1,ResizeObserver:class{observe(){}},setInterval(){},addEventListener(){},requestAnimationFrame:f=>frames.push(f)})
// A missing panel ID must yield null, as it does in the browser.
global.AvatarRules={
 elements:{earth:{name:'Земля',color:'#775132',res:'Твёрдость',subs:['Каменный страж','Теневой корень','Сгибающий металл','Сила вулкана']},fire:{name:'Огонь',color:'#a34520',res:'Накал',subs:['Воин солнца','Дикое пламя']}},
 limits:Array(20).fill(5),reserves:Array(20).fill(19),mainAttr:()=>'cha',mod:()=>3,
 baseDice:()=>3,pb:()=>5,dc:()=>16,range:()=>75,maxResource:()=>19,shortRecovery:()=>5
}
if(!process.argv[2]){
 for(const role of ['player','gm'])require('child_process').execFileSync(process.execPath,[__filename,role],{stdio:'inherit'})
 process.exit(0)
}
const gm=process.argv.includes('gm')
for(const name of ['map-lighting-geometry','map-reserve','table-map']) vm.runInThisContext(fs.readFileSync(__dirname+'/../characters/js/'+name+'.js','utf8'))
const demo={scene_id:'demo',revision:1,grid:'square',ambient:'day',dynamic_vision:false,image_version:-1,tokens:[{id:1,revision:1,kind:gm?'npc':'player',own:!gm,reserve:{level:13,classId:'earth',mainSub:'earth-3',stats:{wis:16},resource:16},movable:true,name:'Test',x:1.5,y:.5}],lights:[],barriers:[],drawings:[],pins:[]}
const app=AvatarTableMap.mount(new Element(),{master:()=>gm,archived:()=>false,subjects:()=>[],call:async(action,p)=>{
 if(action==='map_reserve'){
  assert.equal(p.tech,'lava');assert.equal(p.cells.length,2);assert.equal(p.cost,2);assert.equal(p.report.generic,false)
  demo.structures=[{id:'lava1',element:'lava',cells:p.cells}];demo.tokens[0].reserve.resource-=p.cost
 }
 if(action==='map_move')Object.assign(demo.tokens[0],{x:p.x,y:p.y,route:p.route})
 return structuredClone(demo)
}})
const c=nodes.canvas,panel=nodes['.vtt-map-config']
async function tick(){await new Promise(r=>setImmediate(r));frames.splice(0).forEach(f=>f())}
function pointer(type,x,y){c['pointer'+type]({pointerId:1,button:0,clientX:500+64*x,clientY:300+64*y,preventDefault(){}})}
;(async()=>{
 await tick()

 pointer('down',1.5,.5);pointer('up',1.5,.5);await tick()
 const use=panel.children.find(n=>n.textContent==='Использовать резерв')
 assert(use);use.onclick()
 const rects=[];ctx.rect=(...a)=>rects.push(a)
 await tick();assert(rects.length>0);assert(nodes['#hint'].textContent)
 const first=rects.slice();rects.length=0
 pointer('down',1.5,3.5);pointer('up',1.5,3.5);await tick()
 assert(rects.length);assert.notDeepEqual(rects,first)
 nodes['#mode'].value='hold';nodes['#mode'].onchange();await tick()
 rects.length=0
 pointer('down',2.5,2.5);pointer('up',2.5,2.5);await tick();assert(rects.length)
 assert(!nodes['#send'].disabled)
 nodes['#mode'].value='lava';nodes['#mode'].onchange();await tick()
 pointer('down',3.5,2.5);pointer('up',3.5,2.5);await tick()
 let labels=0;ctx.fillText=str=>{if(str==='Лава')labels++}
 assert(!nodes['#send'].disabled);await nodes['#send'].onclick();await tick()
 assert(labels>0);labels=0;await app.refresh();await tick();assert(labels>0)
 console.log('PASS',gm?'gm':'player',nodes['#hint'].textContent)
})()
