const fs=require('fs'),assert=require('assert'),vm=require('vm')
let frames=[],fills=[],gradients=[],nodes={}
const ctx=new Proxy({measureText(){return {width:55}},createRadialGradient(...a){gradients.push(a);return {addColorStop(){}}},fillRect(){fills.push(this.fillStyle)}},{get:(o,k)=>o[k]||(()=>{})})
class Element{
 constructor(){this.style={};this.children=[];this.classList={toggle(){}}}
 get firstElementChild(){return this}
 querySelector(k){return nodes[k]??=new Element()}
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
for(const name of ['map-lighting-geometry','table-map']) vm.runInThisContext(fs.readFileSync(__dirname+'/../characters/js/'+name+'.js','utf8'))
const demo={scene_id:'demo',revision:1,grid:'square',ambient:'day',dynamic_vision:false,image_version:-1,tokens:[{id:1,revision:1,kind:'player',movable:true,name:'Test',x:1.5,y:.5}],lights:[],barriers:[],drawings:[],pins:[]}
const app=AvatarTableMap.mount(new Element(),{master:()=>true,archived:()=>false,subjects:()=>[],call:async(action,p)=>{
 if(action==='map_move')Object.assign(demo.tokens[0],{x:p.x,y:p.y,route:p.route})
 return structuredClone(demo)
}})
const c=nodes.canvas,panel=nodes['.vtt-map-config']
async function tick(){await new Promise(r=>setImmediate(r));frames.splice(0).forEach(f=>f())}
function pointer(type,x,y){c['pointer'+type]({pointerId:1,button:0,clientX:500+64*x,clientY:300+64*y,preventDefault(){}})}
;(async()=>{
 await tick()
 demo.tokens[0].x=1.5;demo.tokens[0].y=.5
 demo.barriers=[{kind:'wall',ax:0,ay:0,bx:0,by:3},{kind:'door',ax:0,ay:3,bx:-2,by:3,opened:true}]
 await app.refresh();await tick()
 const arcs=[];ctx.arc=(x,y,r)=>{if(Math.abs(r-25.6)<.01)arcs.push([(x-500)/64,(y-300)/64])}
 const samples=[[898,392],[886,501],[861,580],[845,648],[805,722],[775,762],[734,797],[690,825]]
 pointer('down',1.5,.5)
 let worst=0
 for(let i=1;i<samples.length;i++){
  const [a,b]=samples[i-1],[d,e]=samples[i]
  for(let n=1;n<=10;n++){
   const x=1.5+(a+(d-a)*n/10-898)/108,y=.5+(b+(e-b)*n/10-392)/108
   pointer('move',x,y);await tick()
   const [rx,ry]=arcs.at(-1);worst=Math.max(worst,Math.hypot(rx-x,ry-y))
  }
 }
 console.log('before release',arcs.at(-1),'max deviation',worst)
 pointer('up',1.5-208/108,.5+433/108);await tick();await app.refresh();await tick()
 console.log('after refresh',demo.tokens[0].x,demo.tokens[0].y,JSON.stringify(demo.tokens[0].route))
 assert(worst<.001);assert(demo.tokens[0].route.length>2);assert.equal(demo.tokens[0].x,-.5)
})().catch(e=>{console.error(e);process.exitCode=1})
