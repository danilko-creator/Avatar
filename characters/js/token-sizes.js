'use strict';
window.AvatarSizes=(()=>{
 const widths=[.5,1,1,2,3,4],labels=['Крошечный','Маленький','Средний','Большой','Огромный','Громадный'];
 const rank=t=>t?.sizeRank??2,width=t=>widths[rank(t)]??1;
 const label=i=>labels[i]+' · '+String(widths[i]).replace('.',',')+' × '+String(widths[i]).replace('.',',')+' кл.';
 const options=labels.map((_,i)=>[String(i),label(i)]);
 const edge=(a,b)=>Math.max(0,Math.hypot(a.x-b.x,a.y-b.y)-width(a)/2-(b.sizeRank==null?0:width(b)/2));
 function overlaps(t,p,hex){
  const dx=Math.abs(t.x-p.x),dy=Math.abs(t.y-p.y);
  if(hex)return Math.hypot(dx,dy)<(width(t)+1)/2-.0001;
  const n=Math.ceil(width(t)),left=Math.floor(t.x-n/2+.5),top=Math.floor(t.y-n/2+.5);
  return p.x>=left&&p.x<left+n&&p.y>=top&&p.y<top+n;
 }
 return {rank,width,label,options,edge,overlaps};
})();
