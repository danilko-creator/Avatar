'use strict';
// Prototype geometry, in world coordinates (one unit = one square cell).
// Not loaded by the live campaign. Server must independently validate all movement and visibility.
(() => {
 const EPS=1e-7,TAU=2*Math.PI;
 const sub=(a,b)=>({x:a.x-b.x,y:a.y-b.y});
 const cross=(a,b)=>a.x*b.y-a.y*b.x;
 const dist=(a,b)=>Math.hypot(a.x-b.x,a.y-b.y);
 const blocksSight=s=>s.kind==='wall'||s.kind==='door'&&!s.open;
 const blocksMove=s=>s.kind==='wall'||s.kind==='window'||s.kind==='door'&&!s.open;
 function rayHit(o,d,s){const v=sub(s.b,s.a),q=sub(s.a,o),den=cross(d,v);if(Math.abs(den)<EPS)return Infinity;const t=cross(q,v)/den,k=cross(q,d)/den;return t>=EPS&&k>=-EPS&&k<=1+EPS?t:Infinity;}
 function distanceToSegment(p,s){const v=sub(s.b,s.a),q=sub(p,s.a),t=Math.max(0,Math.min(1,(v.x*q.x+v.y*q.y)/(v.x*v.x+v.y*v.y||1)));return dist(p,{x:s.a.x+v.x*t,y:s.a.y+v.y*t});}
 function polygon(o,r,walls){if(r<=0)return [];const blockers=walls.filter(blocksSight),angles=[];for(let i=0;i<120;i++)angles.push(i*TAU/120);for(const s of blockers)for(const p of [s.a,s.b]){const a=Math.atan2(p.y-o.y,p.x-o.x);for(const k of [-.0001,0,.0001])angles.push((a+k+TAU)%TAU);}angles.sort((a,b)=>a-b);return angles.map(a=>{const d={x:Math.cos(a),y:Math.sin(a)};let t=r;for(const s of blockers)t=Math.min(t,rayHit(o,d,s));return {x:o.x+d.x*t,y:o.y+d.y*t};});}
 function sightClear(from,to,walls){const d=dist(from,to);if(d<EPS)return true;const u={x:(to.x-from.x)/d,y:(to.y-from.y)/d};return !walls.filter(blocksSight).some(s=>rayHit(from,u,s)<d-.0125);}
 function canMove(from,to,walls,clearance=.25){const d=dist(from,to);if(d<EPS)return true;const u={x:(to.x-from.x)/d,y:(to.y-from.y)/d};return !walls.filter(blocksMove).some(s=>rayHit(from,u,s)<=d+EPS||distanceToSegment(to,s)<clearance);}
 function fogVisible(p,enabled,patches){if(!enabled)return true;let yes=false;for(const r of patches)if(p.x>=r.l&&p.x<=r.r&&p.y>=r.t&&p.y<=r.b)yes=r.reveal===true;return yes;}
 function visiblePoint(p,viewer,world){if(!fogVisible(p,world.fogEnabled,world.fog||[]))return false;if(!world.dynamic)return true;if(!viewer||dist(viewer,p)>viewer.vision||!sightClear(viewer,p,world.walls))return false;return world.ambient!=='night'||dist(viewer,p)<=viewer.dark||world.lights.some(l=>l.on&&l.brightness>0&&dist(l,p)<=l.radius&&sightClear(l,p,world.walls));}
 const api={blocksSight,blocksMove,rayHit,polygon,sightClear,canMove,distanceToSegment,fogVisible,visiblePoint};
 if(typeof module!=='undefined')module.exports=api;else window.AvatarMapLightingGeometry=api;
})();
