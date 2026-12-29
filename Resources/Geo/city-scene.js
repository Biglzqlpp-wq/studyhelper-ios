/* Orthographic city viewer. Coordinates below are fractions of the sampled square.
   No hidden render loop; the only animation is a short camera settle on explicit input. */
(()=>{
'use strict';
const $=id=>document.getElementById(id), panel=$('cityModel'),cv=$('cmCanvas'),ctx=cv.getContext('2d');
const prefers=matchMedia('(prefers-reduced-motion: reduce)');
const reduced=()=>document.documentElement.dataset.motion?document.documentElement.dataset.motion==='off':prefers.matches;
const clamp=(v,lo,hi)=>Math.max(lo,Math.min(hi,v));
let data=null,mode='3d',frame=0,settle=0,soft=false,animation=null,tip=null;
let w=0,h=0,projection=null,theme=null,texture=null,items=[],lastPrecision='';
let yaw=-.53,pitch=.68,zoom=1,dx=0,dy=0;
const ctxTiles=document.createElement('canvas');ctxTiles.width=ctxTiles.height=80;
const map=ctxTiles.getContext('2d');
const tonesDark=[['#49a89f','#287575','#1e585f'],['#64cfba','#379984','#246f6a'],['#a4e3be','#68a891','#3d7d72'],['#ffdc94','#d79e58','#a06a39'],['#f6a464','#ce6f46','#994533'],['#ff7867','#d04d3f','#973139'],['#b6c6d3','#70899c','#4d6b85']];
const tonesLight=[['#2e908d','#20636c','#224953'],['#51b6a1','#2b867c','#196166'],['#91d4aa','#589987','#357062'],['#fed082','#ca8b4a','#995d30'],['#f69b57','#cd6340','#963e2c'],['#e76548','#bf3e34','#882a2d'],['#9daebc','#637e98','#416079']];
const toneIndex=m=>m<0?6:m<4?0:m<8?1:m<12?2:m<18?3:m<26?4:5;
function colorHex(value){return [1,3,5].map(i=>parseInt(value.slice(i,i+2),16))}
function buildTexture(){
  const css=getComputedStyle(panel),rgb=k=>colorHex(css.getPropertyValue('--cm'+k).trim());
  const land=rgb('Land'),sea=rgb('Sea'),blank=rgb('Blank');
  const textureData=map.createImageData(80,80);
  data.cells(80).forEach(({l,c},i)=>{
    const k=clamp(l/100,0,1);
    for(let j=0;j<3;j++){
      let v=l<0?blank[j]:land[j]*k+sea[j]*(1-k);
      if(c>0)v+=Math.min(c/8,6)*(theme?-1:1);
      textureData.data[4*i+j]=v
    }
    textureData.data[4*i+3]=255
  });
  map.putImageData(textureData,0,0);texture=ctxTiles
}
function clear(){
  if(frame)cancelAnimationFrame(frame);
  frame=0;clearTimeout(settle);animation=null;
  pointers.clear();items=[];data=texture=tip=projection=gesture=null;ctx.clearRect(0,0,w,h);
  cv.width=cv.height=1;delete cv.dataset.ready;delete cv.dataset.level;delete cv.dataset.mode
}
function schedule(quick=false){
  soft=quick;
  if(!data||!panel.open||document.hidden)return;
  if(quick){clearTimeout(settle);settle=setTimeout(()=>schedule(),115)}
  if(!frame)frame=requestAnimationFrame(render)
}
function stopMotion(){animation=null}
function transition(go){
  const from=[yaw,pitch,zoom,dx,dy];stopMotion();
  if(reduced()){[yaw,pitch,zoom,dx,dy]=go;schedule();return}
  from[0]=go[0]+Math.atan2(Math.sin(yaw-go[0]),Math.cos(yaw-go[0]));
  animation={from,go,start:performance.now()};schedule()
}
function reset(immediate=false){
  const go=mode==='2d'?[0,Math.PI/2,1,0,0]:[-.53,mode==='terrain'?.74:.68,1,0,0];
  if(!immediate){transition(go);return}
  stopMotion();[yaw,pitch,zoom,dx,dy]=go;schedule()
}
function setMode(next,instant=false){
  mode=next;tip=null;
  for(const k of ['2d','3d','terrain'])$('cm'+k).setAttribute('aria-pressed',String(mode===k));
  $('cmCanvas').setAttribute('aria-label',(mode==='terrain'?'地形网格':'建成区网格')+'。拖动旋转，按 Shift 拖动平移，滚轮缩放，点选查看数据。方向键平移，数字 0 复位。');
  panel.dataset.view=mode;lastPrecision='';panel.dispatchEvent(new CustomEvent('cityview',{detail:{mode,grid:data}}));
  explain();reset(instant)
}
function present(grid){
  data=grid;texture=null;
  setMode(grid.footprints?'3d':'terrain',true)
}
function explain(){
  const terrain=mode==='terrain',node=$('cmInspect');node.replaceChildren();
  const emphasis=document.createElement('strong');node.append(emphasis);
  if(!tip){
    emphasis.textContent=terrain?'地形起伏 · 含河湖及近海':mode==='3d'?'拖动旋转 · 滚轮缩放':'北向俯视 · 拖动平移';
    node.append(terrain?'点选网格，查看该处的高程估计。':'点选网格查看数据，双击居中放大。');return
  }
  const {cell,side}=tip;
  if(terrain){
    emphasis.textContent='地表高程约 '+Math.round(cell.z)+' m';
    node.append('海平面以下为负值，近海格可能包含海底。');return
  }
  const distance=80*data.step/side;
  emphasis.textContent='已选 '+distance+' m 格 · '+(cell.c<0?'建成比例未知':cell.c===0?'未检出建成面':'建成 '+pct(cell.c));
  node.append((cell.h>0?'净高度约 '+cell.h.toFixed(1)+' m':'暂无有效高度')+(cell.l>=0?' · 陆地 '+Math.round(cell.l)+'%':''))
}
function pct(n){return n>0&&n<.1?'<0.1%':n.toFixed(1)+'%'}
function polygon(a,b,c,d,color){
  ctx.beginPath();ctx.moveTo(a.x,a.y);ctx.lineTo(b.x,b.y);ctx.lineTo(c.x,c.y);ctx.lineTo(d.x,d.y);ctx.closePath();
  ctx.fillStyle=color;ctx.fill()
}
function render(now){
  frame=0;
  if(!data||!panel.open||document.hidden)return;
  const r=cv.getBoundingClientRect();
  if(r.width<1||r.height<1)return;
  w=r.width;h=r.height;
  const dpr=Math.min(devicePixelRatio||1,2,Math.sqrt(1950000/(w*h)));
  if(cv.width!==Math.round(w*dpr)||cv.height!==Math.round(h*dpr)){
    cv.width=Math.round(w*dpr);cv.height=Math.round(h*dpr)
  }
  const day=document.body.classList.contains('light');
  if(!texture||day!==theme){theme=day;buildTexture()}
  ctx.setTransform(dpr,0,0,dpr,0,0);ctx.clearRect(0,0,w,h);
  if(animation){
    const t=reduced()?1:clamp((now-animation.start)/190,0,1);
    [yaw,pitch,zoom,dx,dy]=animation.go.map((v,i)=>v+(animation.from[i]-v)*Math.pow(1-t,3));
    if(t>=1)animation=null;else schedule()
  }
  const cos=Math.cos(yaw),sin=Math.sin(yaw),rise=Math.cos(pitch),depth=Math.sin(pitch);
  const size=Math.min((w-24)*.96,(h-48)*.96/(depth+(mode==='terrain'?.19:.055)))/(Math.abs(cos)+Math.abs(sin))*zoom;
  const cx=w*.5+dx,cy=h*(.5+.038*rise)+dy;
  const at=(x,y,z=0)=>({x:cx+size*(cos*x-sin*y),y:cy+size*(depth*(sin*x+cos*y)-rise*z)});
  const inverse=(x,y)=>({x:((x-cx)*cos+(y-cy)*sin/depth)/size,y:((y-cy)*cos/depth-(x-cx)*sin)/size});
  const side=soft||animation?20:(zoom>=1.45||size>740?80:40);
  const amp=mode==='2d'?0:clamp(1250/Math.max(data.top,20),12,36);
  projection={at,inverse,size,side};
  items=[];
  // The edges give the sampled square thickness without pretending to add bathymetry.
  const a=at(-.5,-.5),b=at(.5,-.5),c=at(.5,.5),d=at(-.5,.5);
  const down=p=>({x:p.x,y:p.y+Math.min(12,size*.022)*rise});
  ctx.save();ctx.shadowColor=theme?'#274f6835':'#0006';ctx.shadowBlur=soft?0:22;ctx.shadowOffsetY=10;
  polygon(down(a),down(b),down(c),down(d),theme?'#93b3c0':'#061725');ctx.restore();
  for(const [p,q] of [[a,b],[b,c],[c,d],[d,a]])if(p.y+q.y>=2*cy)polygon(p,q,down(q),down(p),theme?'#7999a5':'#071b2d');
  ctx.save();ctx.transform(size*cos,size*sin*depth,-size*sin,size*cos*depth,cx,cy);
  ctx.imageSmoothingEnabled=true;ctx.drawImage(texture,-.5,-.5,1,1);ctx.restore();
  if(mode==='terrain')drawRelief(at,sin,cos);else drawBlocks(at,side,amp,sin,cos);
  if(tip&&!tip.face){
    // Preserve the inspected ground point across grid changes, not the old cell average.
    if(tip.side!==side&&!soft&&!animation){
      const x=clamp(Math.floor((tip.anchorX+.5)*side),0,side-1);
      const y=clamp(Math.floor((tip.anchorY+.5)*side),0,side-1);
      tip.cell=data.cells(side)[y*side+x];tip.side=side;
      tip.x=(x+.5)/side-.5;tip.y=(y+.5)/side-.5;
      explain()
    }
    tip.z=Math.max(0,tip.cell.h)*amp/(80*data.step)
  }
  if(tip)marker(at);
  const scale=80*data.step/size;
  const dist=[5000,2000,1000,500,200,100,50,20].find(k=>k/scale<Math.min(95,w*.24))||10;
  $('cmScaleLine').style.width=(dist/scale).toFixed(1)+'px';
  $('cmScaleText').textContent=dist>=1000?dist/1000+' km':dist+' m';
  $('cmNorth').firstElementChild.nextElementSibling.style.transform='rotate('+Math.atan2(sin,cos*depth)+'rad)';
  $('cmPlus').disabled=zoom>=4.99;$('cmMinus').disabled=zoom<=.806;
  const precision=mode==='terrain'?'30″ 地形 · 纵向夸张':(80*data.step/side)+' m / 格'+(mode==='3d'?' · 纵向约 ×'+Math.round(amp):' · 北向');
  if(lastPrecision!==precision){$('cmPrecision').textContent=precision;lastPrecision=precision}
  cv.dataset.level=mode==='terrain'?'16':String(side);cv.dataset.mode=mode;cv.dataset.ready='1'
}
function drawBlocks(at,side,amp,sin,cos){
  const palette=theme?tonesLight:tonesDark;
  const cells=data.cells(side),spacing=1/side;
  const index=(x,y)=>(cos>=0?y:side-1-y)*side+(sin>=0?x:side-1-x);
  const xSign=sin>=0?1:-1,ySign=cos>=0?1:-1;
  for(let row=0;row<side;row++)for(let col=0;col<side;col++){
    const cell=cells[index(col,row)];
    if(cell.c<=0)continue;
    const x=(cell.x+.5)*spacing-.5,y=(cell.y+.5)*spacing-.5;
    const p=at(x,y);
    const pad=projection.size*spacing*1.35;
    if(p.x<-pad||p.x>w+pad||p.y<-pad||p.y>h+pad+projection.size*.2)continue;
    const half=Math.max(.032,Math.sqrt(cell.c/100))*.49*spacing;
    const ix=half*xSign,iy=half*ySign;
    const z=Math.max(0,cell.h)*amp/(80*data.step);
    const t=palette[toneIndex(cell.h)];
    const near=at(x+ix,y+iy,z),left=at(x-ix,y+iy,z),right=at(x+ix,y-iy,z),back=at(x-ix,y-iy,z);
    if(z){
      const base=at(x+ix,y+iy);
      polygon(near,left,at(x-ix,y+iy),base,t[sin*cos>=0?1:2]);
      polygon(near,right,at(x+ix,y-iy),base,t[sin*cos>=0?2:1])
    }
    polygon(near,left,back,right,t[0]);
    if(!soft&&!animation)items.push({x,y,z,half,cell,side})
  }
}
function drawRelief(at,sin,cos){
  const field=data.terrain,min=Math.min(...field),max=Math.max(...field),range=Math.max(max-min,110);
  const mesh=[],faces=[],cells=data.cells(80);
  for(let i=0;i<289;i++){
    const x=i%17/16-.5,y=Math.floor(i/17)/16-.5,z=(field[i]-min)/range*.20;
    mesh.push({...at(x,y,z),z,raw:field[i]})
  }
  for(let j=0;j<16;j++)for(let i=0;i<16;i++){
    const n=j*17+i,a=mesh[n],b=mesh[n+1],c=mesh[n+18],d=mesh[n+17];
    const x=(i+.5)/16-.5,y=(j+.5)/16-.5;
    const z=(a.raw+b.raw+c.raw+d.raw)/4;
    const f=clamp((z-min)/range,0,1);
    const light=clamp(((a.z-c.z)+(b.z-d.z)*.35)*170,-20,20);
    const land=cells[(j*5+2)*80+i*5+2].l;
    const color=z<0&&land>=0&&land<35?'hsl(202 60% '+(34+light+f*12)+'%)':
      'hsl('+(167-130*f)+' '+(35-8*f)+'% '+(35+f*38+light+(theme?6:0))+'%)';
    faces.push({a,b,c,d,x,y,z,color,depth:x*sin+y*cos})
  }
  // Seal exposed terrain edges down to the base so relief never floats over water.
  for(const [n,stride,stepX] of [[sin>=0?16:0,17,false],[cos>=0?272:0,1,true]]){
    for(let i=0;i<16;i++){
      const start=n+i*stride,end=start+stride;
      const base=k=>at((k%17)/16-.5,Math.floor(k/17)/16-.5);
      const low=base(start),next=base(end);
      low.y+=1;next.y+=1;
      polygon(mesh[start],mesh[end],next,low,stepX?(theme?'#749286':'#274c50'):(theme?'#657f78':'#193a41'));
      ctx.strokeStyle=theme?'#536e6452':'#14363c62';ctx.lineWidth=.6;ctx.stroke()
    }
  }
  faces.sort((a,b)=>a.depth-b.depth);
  ctx.lineWidth=.65;
  for(const f of faces){
    polygon(f.a,f.b,f.c,f.d,f.color);ctx.strokeStyle=theme?'#19395347':'#051d3138';ctx.stroke();
    if(!soft&&!animation)items.push({x:f.x,y:f.y,z:(f.z-min)/range*.2,half:1/32,cell:{z:f.z},side:16,face:f})
  }
}
function marker(at){
  const p=at(tip.x,tip.y,tip.z);ctx.save();
  ctx.beginPath();ctx.arc(p.x,p.y,7,0,Math.PI*2);
  ctx.strokeStyle='#142942';ctx.lineWidth=4;ctx.stroke();ctx.strokeStyle='#fff';ctx.lineWidth=2;ctx.stroke();
  ctx.fillStyle='#ff693a';ctx.beginPath();ctx.arc(p.x,p.y,4,0,Math.PI*2);ctx.fill();ctx.restore()
}
function inside(x,y,f){
  const poly=[f.a,f.b,f.c,f.d];
  let yes=false;
  for(let j=3,i=0;i<4;j=i++){
    const p=poly[i],q=poly[j];
    if((p.y>y)!==(q.y>y)&&x<(q.x-p.x)*(y-p.y)/(q.y-p.y)+p.x)yes=!yes
  }
  return yes
}
function inspect(x,y){
  if(!projection||animation)return;
  const {inverse,at,side}=projection;
  tip=null;
  for(let i=items.length-1;i>=0;i--){
    const item=items[i];
    if(item.face){if(inside(x,y,item.face)){tip=item;break}continue}
    const foot=at(item.x,item.y),roof=at(item.x,item.y,item.z);
    const p=inverse(x,clamp(foot.y-y,0,foot.y-roof.y)+y);
    if(Math.abs(p.x-item.x)<=item.half&&Math.abs(p.y-item.y)<=item.half){tip=item;break}
  }
  const p=inverse(x,y);
  if(!tip&&mode!=='terrain'&&p.x>=-.5&&p.x<.5&&p.y>=-.5&&p.y<.5){
    const col=Math.floor((p.x+.5)*side),row=Math.floor((p.y+.5)*side);
    tip={x:(col+.5)/side-.5,y:(row+.5)/side-.5,z:0,side,cell:data.cells(side)[col+row*side]}
  }
  if(tip&&!tip.face){
    // A roof click is above the ground; project to the clicked face before anchoring.
    const base=at(tip.x,tip.y),roof=at(tip.x,tip.y,tip.z);
    const ground=inverse(x,y+clamp(base.y-y,0,base.y-roof.y));
    const limit=.4999/tip.side;
    tip.anchorX=clamp(ground.x,tip.x-limit,tip.x+limit);
    tip.anchorY=clamp(ground.y,tip.y-limit,tip.y+limit)
  }
  explain();schedule()
}
function move(x,y){
  const space=projection?.size||0;
  dx=clamp(x,-Math.min(space*.55,w*.5+space*.35),Math.min(space*.55,w*.5+space*.35));
  dy=clamp(y,-Math.min(space*.5,h*.5+space*.28),Math.min(space*.5,h*.5+space*.28))
}
function magnify(factor,x=w/2,y=h/2,center=false){
  if(!data)return;stopMotion();
  const z=clamp(zoom*factor,.8,5),k=z/zoom;
  const bx=w/2,by=h*(.5+.038*Math.cos(pitch));
  move((center?0:x-bx)-(x-bx-dx)*k,(center?0:y-by)-(y-by-dy)*k);
  zoom=z;schedule(true)
}
const pointers=new Map();
let gesture=null;
function startGesture(e){
  const [a,b]=pointers.values();
  if(!a){gesture=null;return}
  gesture={x:a.x,y:a.y,yaw,pitch,dx,dy,pan:e.shiftKey||e.button===2||mode==='2d',moved:false};
  if(b){gesture.dist=Math.hypot(a.x-b.x,a.y-b.y);gesture.moved=true}
}
function local(e){const r=cv.getBoundingClientRect();return{x:e.clientX-r.left,y:e.clientY-r.top}}
cv.oncontextmenu=e=>e.preventDefault();
cv.onpointerdown=e=>{
  if(!data||!projection||pointers.size>=2)return;
  stopMotion();cv.setPointerCapture(e.pointerId);pointers.set(e.pointerId,local(e));startGesture(e)
};
cv.onpointermove=e=>{
  if(!gesture||!pointers.has(e.pointerId))return;
  const p=local(e);pointers.set(e.pointerId,p);
  if(pointers.size===2){
    const [a,b]=pointers.values(),dist=Math.hypot(a.x-b.x,a.y-b.y);
    if(gesture.dist>1&&dist>1)magnify(dist/gesture.dist,(a.x+b.x)/2,(a.y+b.y)/2);
    gesture.dist=dist;return
  }
  const x=p.x-gesture.x,y=p.y-gesture.y;
  if(!gesture.moved&&Math.hypot(x,y)<4)return;
  gesture.moved=true;
  if(gesture.pan)move(gesture.dx+x,gesture.dy+y);
  else{yaw=gesture.yaw+x*.009;pitch=clamp(gesture.pitch-y*.005,.32,1.36)}
  schedule(true)
};
function end(e){
  if(!pointers.delete(e.pointerId))return;
  if(!pointers.size&&gesture&&!gesture.moved&&e.type==='pointerup'){
    const {x,y}=local(e);inspect(x,y)
  }
  startGesture(e);if(gesture)gesture.moved=true;else schedule()
}
cv.onlostpointercapture=cv.onpointercancel=cv.onpointerup=end;
cv.ondblclick=e=>{const p=local(e);magnify(1.75,p.x,p.y,true)};
cv.addEventListener('wheel',e=>{
  if(e.ctrlKey||!data)return;
  e.preventDefault();const {x,y}=local(e);magnify(Math.exp(clamp(-e.deltaY/560,-.35,.35)),x,y)
},{passive:false});
cv.onkeydown=e=>{
  if(e.altKey||e.ctrlKey||e.metaKey||!data)return;
  if(e.key==='0')reset();
  else if(e.key==='+'||e.key==='=')magnify(1.35);
  else if(e.key==='-')magnify(1/1.35);
  else if(e.key.startsWith('Arrow')){
    stopMotion();
    move(dx+(e.key==='ArrowLeft'?28:e.key==='ArrowRight'?-28:0),dy+(e.key==='ArrowUp'?28:e.key==='ArrowDown'?-28:0));schedule()
  }else return;
  e.preventDefault()
};
$('cmPlus').onclick=()=>magnify(1.42);$('cmMinus').onclick=()=>magnify(1/1.42);$('cmReset').onclick=()=>reset();
for(const k of ['2d','3d','terrain'])$('cm'+k).onclick=()=>{if(data&&k!==mode)setMode(k)};
new ResizeObserver(()=>schedule()).observe(cv);
function appearanceChanged(){
  if(!panel.open||!data)return;
  if(mode==='terrain')panel.dispatchEvent(new CustomEvent('cityview',{detail:{mode,grid:data}}));
  schedule()
}
new MutationObserver(appearanceChanged).observe(document.body,{attributeFilter:['class']});
new MutationObserver(appearanceChanged).observe(document.documentElement,{attributeFilter:['data-ui-style','data-motion']});
document.addEventListener('visibilitychange',()=>{if(!document.hidden)schedule()});
window.SHCityScene=Object.freeze({present,clear})
})();