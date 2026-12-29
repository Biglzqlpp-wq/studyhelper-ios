(()=>{
 'use strict';
 const by=id=>document.getElementById(id),panel=by('world27'),canvas=by('earth27'),sel=by('view27'),label=by('legend27');
 const layer=by('layer27'),season=by('season27'),chart=by('chart27'),pop=by('pop27'),block=by('block27');
 const input=by('search27'),results=by('results27'),examples=by('examples27');
 const g=canvas.getContext('2d'),W=1200,H=600,ratio=canvas.width/W;
 const xy=([lon,lat])=>[(lon+180)*W/360,(90-lat)*H/180];
 const name=row=>row[2].name_zh,format=n=>n.toLocaleString('zh-CN');
 const city=r=>r?.[0]==='Point',zone=r=>regions.get(r?.[2].code);
 const kinds=['地区','城镇','河流','湖泊'];
 const regions=new Map(),entries=new Map(),areas=new Map(),paths=[];
 let data,loading=false,active=null,origin=null,route=null,terrain=null,dots=[],resultsRows=[],current=0;
 let scale=1,cx=W/2,cy=H/2,frame=0;
 function el(tag,text,cls,parent){
  const node=document.createElement(tag);
  if(text!=null)node.textContent=text;
  if(cls)node.className=cls;
  if(parent)parent.append(node);
  return node
 }
 function button(text,fn,parent=chart,cls='',id=''){
  const node=el('button',text,cls,parent);node.type='button';node.onclick=fn;
  if(id)node.id=id;return node
 }
 const normalize=s=>s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f\s·’'.-]/g,'');
 function description(row){
  const {kind}=entries.get(row),p=row[2];
  return city(row)?[name(zone(row)),p.adm1,p.name].filter((x,i,a)=>x&&a.indexOf(x)===i&&x!==name(row)).join(' · '):kinds[kind]+' · '+p.name
 }
 function index(){
  for(const row of data[0]){regions.set(row[2].code,row);areas.set(row,[])}
  const frag=document.createDocumentFragment();
  data.forEach((rows,kind)=>{
   const group=el('optgroup',null,'',frag);group.label=kinds[kind]+' · '+format(rows.length);
   rows.forEach((r,j)=>{
    const p=r[2],id=kind+'/'+j;
    const keys=[name(r),p.name,p.en,p.ascii,kind===0?p.code:''].filter(Boolean).map(normalize);
    entries.set(r,{kind,id,keys});
    if(city(r))areas.get(zone(r)).push(r);
    group.append(new Option(name(r)+(city(r)?' · '+name(zone(r))+' / '+(p.adm1||p.name):''),id));
    if(city(r)||r[0]==='Label')return;
    const path=new Path2D(),bounds=[W,H,0,0];
    function line(coords){
     if(typeof coords[0][0]!=='number'){coords.forEach(line);return}
     coords.forEach((pt,k)=>{
      const [x,y]=xy(pt);path[k?'lineTo':'moveTo'](x,y);
      bounds[0]=Math.min(bounds[0],x);bounds[1]=Math.min(bounds[1],y);
      bounds[2]=Math.max(bounds[2],x);bounds[3]=Math.max(bounds[3],y)
     })
    }
    line(r[1]);paths.push({r,kind,path,bounds})
   })
  });
  sel.append(frag)
 }
 function ready(){
  loading=false;
  if(!window.NEWorld?.[0]?.[0]?.[2]?.code){failure();return}
  data=window.NEWorld;
if(window.GEO_WORLD_RIVERS_10M)data=[data[0],data[1],window.GEO_WORLD_RIVERS_10M.map(r=>['MultiLineString',r.l,{name:r.en,name_zh:r.n||r.en,rank:r.r}]),data[3]];
index();paint()
 }
 function failure(){
  loading=false;label.replaceChildren('图层未载入，请核对 world-natural.js。');
  button('重试',load,label)
 }
 let worldLoading=null;
function worldData(){
  if(window.NEWorld?.[0]?.[0]?.[2]?.code)return Promise.resolve(window.NEWorld);
  if(worldLoading)return worldLoading;
  const script=document.createElement('script');
  worldLoading=new Promise((resolve,reject)=>{
    script.onload=()=>window.NEWorld?.[0]?.[0]?.[2]?.code?resolve(window.NEWorld):reject(Error('atlas'));
    script.onerror=()=>reject(Error('atlas'));
    script.src='world-natural.js';document.head.append(script)
  }).finally(()=>{script.remove();worldLoading=null});
  return worldLoading
}
function load(){
  if(data){paint();return}
  if(loading)return;
  loading=true;worldData().then(()=>{if(!data)ready();else loading=false},failure)
}
function viewCity(r){
  window.SHCityModel.open({load:worldData,row:city(r)?r:null,locate:row=>{
    if(!panel.open)panel.showModal();
    if(!data)ready();
    single(row)
  }})
}
by('openCity').onclick=()=>viewCity(active);
function open(){
  if(!panel.open)panel.showModal();
  panel.scrollTop=0;load()
 }
 by('openWorld').onclick=open;
 by('closeWorld').onclick=()=>panel.close();
 panel.onclose=()=>hideResults(true);
 function hideResults(clear=false){
  results.hidden=true;resultsRows=[];input.setAttribute('aria-expanded','false');input.removeAttribute('aria-activedescendant');
  if(clear)input.value=''
 }
 function highlight(i){
  current=i;const opts=results.querySelectorAll('button');
  opts.forEach((b,j)=>b.setAttribute('aria-selected',String(i===j)));
  if(opts[i]){input.setAttribute('aria-activedescendant',opts[i].id);opts[i].scrollIntoView({block:'nearest'})}
 }
 function search(){
  if(!data)return;
  const q=normalize(input.value),hits=[[],[],[]];
  if(q){
   for(const [r,{keys}] of entries){
    if(origin&&(!city(r)||r===origin))continue;
    const score=keys.includes(q)?0:keys.some(k=>k.startsWith(q))?1:keys.some(k=>k.includes(q))?2:-1;
    if(score>=0&&hits[score].length<32)hits[score].push(r)
   }
   resultsRows=hits.flat().slice(0,32)
  }else resultsRows=['重庆','成都','悉尼','北京','伦敦','开罗','东京','洛杉矶'].map(find).filter(r=>r!==origin);
  results.replaceChildren();results.hidden=false;
  input.setAttribute('aria-expanded','true');input.removeAttribute('aria-activedescendant');
  if(!resultsRows.length){el('p',origin?'没有匹配的另一座城市，试试英文名。':'没有匹配地点，试试更短的名称或英文名。','muted',results);return}
  resultsRows.forEach((r,i)=>{
   const b=button(null,()=>select(r),results,'','place27-'+i);
   b.setAttribute('role','option');b.tabIndex=-1;el('b',name(r),'',b);el('span',description(r),'',b)
  });
  results.scrollTop=0;highlight(0)
 }
 input.oninput=search;input.onclick=()=>{if(results.hidden)search()};
 input.onkeydown=e=>{
  if(e.isComposing)return;
  if(e.key==='Tab'){hideResults(true);return}
  if(e.key==='Escape'&&!results.hidden){e.preventDefault();hideResults(true);return}
  if(e.key==='Enter'){e.preventDefault();if(resultsRows.length)select(resultsRows[current]);else hideResults();return}
  if(e.key==='ArrowDown'||e.key==='ArrowUp'){
   e.preventDefault();if(results.hidden){search();return}
   if(resultsRows.length)highlight((current+(e.key==='ArrowDown'?1:-1)+resultsRows.length)%resultsRows.length)
  }
 };
 panel.addEventListener('pointerdown',e=>{if(!e.target.closest('.finder'))hideResults(true)});
 function find(zh){return data[1].find(r=>name(r)===zh)}
 function adjust(x=W/2,y=H/2,z=1){
  scale=clamp(z,1,18);cx=(x%W+W)%W;cy=clamp(y,H/2/scale,H-H/2/scale)
 }
 function follow(r){
  if(!r){adjust();return}
  if(city(r)||r[0]==='Label'){adjust(...xy(r[1]),6.2);return}
  const {bounds:[x,y,u,v]}=paths.find(p=>p.r===r);
  const z=clamp(.72*Math.min(W/(u-x),H/(v-y)),1,13);
  adjust((x+u)/2,(y+v)/2,z)
 }
 function single(r){origin=null;select(r)}
 function select(r){
  hideResults(true);input.blur();layer.value='city';
  if(origin&&city(r)){
   if(r===origin){sel.value=active?entries.get(active).id:'';label.textContent='请再选一座不同的城市。';return}
   active=r;route=arcProfile(origin[1],active[1]);
   const [x,y]=xy(route.pts[96]),points=route.pts.map(xy);
   const dx=Math.max(...points.map(([a])=>Math.abs(delta(a-x))));
   const dy=Math.max(...points.map(([,b])=>Math.abs(b-y)));
   adjust(x,y,clamp(.40*Math.min(W/Math.max(1,dx),H/Math.max(1,dy)),1,12))
  }else{
   origin=null;route=null;active=r;follow(r)
  }
  sel.value=active?entries.get(active).id:'';
  panel.scrollTop=0;paint()
 }
 function pair(a,b){
  origin=a;route=null;active=null;
  if(b){select(b);return}
  adjust();sel.value='';paint();input.focus();search()
 }
 function home(){single(null)}
 by('home27').onclick=home;
 sel.onchange=()=>{const [i,j]=sel.value.split('/');select(data?.[i]?.[j]||null)};
 layer.onchange=season.onchange=paint;block.onchange=pop.onchange=paint;
 function textAt(str,lon,lat,color,size=17){
   const [x,y]=xy([lon,lat]);
   g.textAlign='center';g.font='bold '+size+'px "Microsoft YaHei",sans-serif';
   g.lineWidth=4;g.strokeStyle='#102030';g.strokeText(str,x,y);g.fillStyle=color;g.fillText(str,x,y)
 }
 function arrow(points,color){
   const pts=points.map(xy);
   g.strokeStyle=color;g.fillStyle=color;g.lineWidth=3.5;g.beginPath();
   pts.forEach(([x,y],j)=>j?g.lineTo(x,y):g.moveTo(x,y));g.stroke();
   const [x,y]=pts.at(-1),[a,b]=pts.at(-2);
   g.save();g.translate(x,y);g.rotate(Math.atan2(y-b,x-a));g.beginPath();
   g.moveTo(3,0);g.lineTo(-11,-7);g.lineTo(-11,7);g.fill();g.restore()
 }
 function ocean(){
   const warm='#ff9270',cold='#64deff',monsoon='#ffe47e';
   const routes=[
    ['墨西哥湾暖流',-87,38,warm,[-80,24],[-74,35],[-53,43]],
    ['北大西洋',-27,59,warm,[-50,43],[-24,49],[-6,60]],
    ['拉布拉多',-70,58,cold,[-60,62],[-56,52],[-49,45]],
    ['加那利',-27,30,cold,[-12,37],[-17,26],[-23,15]],
    ['北赤道',-46,17,warm,[-26,11],[-62,13]],
    ['巴西',-51,-26,warm,[-35,-9],[-40,-23],[-51,-36]],
    ['本格拉',-5,-24,cold,[16,-35],[10,-21],[9,-9]],
    ['秘鲁',-96,-20,cold,[-75,-40],[-80,-18],[-86,-5]],
    ['加利福尼亚',-149,30,cold,[-127,45],[-125,32],[-115,22]],
    ['日本',125,33,warm,[124,19],[138,33],[149,37]],
    ['千岛',143,55,cold,[162,55],[151,44],[144,39]],
    ['北太平洋',-155,49,warm,[-177,40],[-132,43]],
    ['东澳大利亚',143,-27,warm,[154,-14],[157,-27],[152,-39]],
    ['西澳大利亚',96,-28,cold,[111,-36],[108,-24],[105,-14]],
    ['厄加勒斯',37,-36,warm,[39,-23],[33,-31],[25,-38]],
    ['南赤道',-135,-5,warm,[-99,-10],[-165,-12]],
    ['北赤道',-149,18,warm,[-114,12],[-172,12]],
    ['西风漂流',0,-61,cold,[-163,-52],[-85,-52]]
   ];
   for(const [name,x,y,c,...pts] of routes){arrow(pts,c);textAt(name.endsWith("流")?name:name+(c===warm?"暖流":"寒流"),x,y,c,18)}
   for(const x of [-52,28,106])arrow([[x,-52],[x+65,-52]],cold);
   arrow([[151,37],[178,40]],warm);
   const ring=[[54,9],[72,8],[91,9],[91,2],[72,1],[52,2]];
   if(season.value==='winter')ring.reverse();
   for(let j=0;j<6;j++)arrow([ring[j],ring[(j+1)%6]],monsoon);
   textAt(season.value==='winter'?'冬 · 逆时针':'夏 · 顺时针',73,17,monsoon);
   label.textContent='教学示意  /  橙红暖流 · 蓝色寒流 · 黄色季风环流（方向概括，非实测流线）';
   chart.textContent=season.value==='winter'?'北半球冬季　东北季风 → 北印度洋北侧向西流，整体逆时针。':'北半球夏季　西南季风 → 北印度洋北侧向东流，整体顺时针。';
 }
 function belts(){
   const rows=['极地东风','中纬西风','东北信风','东南信风','中纬西风','极地东风'];
   const climate=['寒带','温带','热带','热带','温带','寒带'];
   for(let j=0;j<6;j++){
     const lat=75-30*j;
     g.fillStyle=['#62b6ff55','#60cf9955','#ffac5355'][Math.min(j,5-j)];const edges=[0,78,222,300,378,522,600];g.fillRect(0,edges[j],W,edges[j+1]-edges[j]);
     const east=j===1||j===4?1:-1,dy=lat>0?east:-east;
     for(const x of [-105,105])arrow([[x-15*east,lat-7*dy],[x+15*east,lat+7*dy]],'#fff4b0');
     textAt(rows[j],0,lat,'#fff4b0',21);
     textAt(climate[j]+'示意',-148,lat,'#fff');
   }
   for(let j=0;j<=6;j++){
     const lat=90-j*30;
     g.fillStyle='#112638da';g.fillRect(0,Math.min(574,Math.max(0,j*100-13)),W,26);
     const title=['极地高压','副极地低压','副热带高压','赤道低压'][Math.min(j,6-j)];
     textAt(Math.abs(lat)+'°'+(lat>0?'N':lat<0?'S':'')+'    '+title+(j%2?' ↑':' ↓'),0,Math.min(84,Math.max(-85,lat)),'#fff')
   }
   label.textContent='教学示意  /  七压六风 · 箭头表示近地面流向，↑ 上升，↓ 下沉';
   chart.textContent='底色按天文温度带概括，非气候区界。天文热带与寒带分界约为 23.5°、66.5°。气压带随直射点季节移动，实际气候还受海陆与地形影响。'
 }
 function climates(){
   const bands=[
    [0,10,'热带雨林 · 终年多雨'],[10,20,'热带草原 · 干湿季交替'],
    [20,30,'西岸荒漠 · 东岸季风影响'],[30,40,'西岸地中海 · 东岸亚热带季风'],
    [40,60,'西岸海洋性 · 内陆大陆性'],[60,70,'亚寒带针叶林 · 北半球典型'],[70,90,'极地 · 苔原与冰原']
   ];
   const colors=['#177057','#807430','#95592a','#674155','#265b72','#405885','#556381'];
   for(const [i,[lo,hi,title]] of bands.entries()){
     for(const sign of [1,-1]){
       if(lo===0&&sign<0)continue;
       const y=xy([0,sign>0?hi:-lo])[1],h=(hi-(lo||-hi))*H/180;
       g.fillStyle=colors[i]+'a6';g.fillRect(0,y,W,h);
       const lat=sign*(lo===0?0:(lo+hi)/2);
       textAt(lo+'–'+hi+'°',-145,lat,'#fff',18);
       textAt(sign<0&&lo===60?'南大洋为主 · 缺少连续陆地':title,0,lat,'#fff',19)
     }
   }
   label.textContent='纬度气候模式 · 教学概括，不代表当地实测气候';
   chart.textContent='比较同纬度大陆东西岸。纬度范围为近似值，结合海陆、风带、洋流和海拔判断。'
 }

 // Build relief once from the globe's grid. Boundaries remain vector paths at every zoom.
 function reliefImage(){
  if(terrain||!elevation)return terrain;
  terrain=document.createElement('canvas');terrain.width=demW;terrain.height=demH;
  const c=terrain.getContext('2d'),img=c.createImageData(demW,demH),p=img.data;
  for(let i=0;i<elevation.length;i++){
   const raster=window.SHCoast,land=raster?.mask;
    const isLand=land?land[Math.min(raster.height-1,Math.floor((Math.floor(i/demW)+.5)*raster.height/demH))*raster.width+Math.floor((i%demW)*raster.width/demW)]:elevation[i]>=0;
    const h=isLand?Math.max(0,elevation[i]):Math.min(-1,elevation[i]),d=clamp(1+h/5600,0,1),k=clamp(h/3600,0,1),s=clamp(shade[i]/198,.43,1.22);
   const snow=Math.abs(90-Math.floor(i/demW)/6)>68?22:0;
   p[4*i]=h<0?9+17*d:(47+118*k+snow)*s;
   p[4*i+1]=h<0?30+46*d:(99+44*k+snow)*s;
   p[4*i+2]=h<0?49+54*d:(96+16*k+snow)*s;
   p[4*i+3]=255
  }
  c.putImageData(img,0,0);return terrain
 }
 const delta=x=>x-W*Math.round(x/W);
 const screen=pt=>{const [x,y]=xy(pt);return [W/2+delta(x-cx)*scale,H/2+(y-cy)*scale]};
 const baseCanvas=document.createElement('canvas'),baseCtx=baseCanvas.getContext('2d');
 let baseKey='';
 function base(interactive){
  const cacheKey=[interactive,scale,cx,cy,origin?'pair':entries.get(active)?.id,canvas.clientWidth,!!elevation].join('/');
  if(baseKey!==cacheKey){
   if(baseCanvas.width!==canvas.width||baseCanvas.height!==canvas.height){
    baseCanvas.width=canvas.width;baseCanvas.height=canvas.height;
   }
   baseCtx.setTransform(ratio,0,0,ratio,0,0);
   rasterBase(baseCtx,interactive);
   baseKey=cacheKey;
  }
  g.drawImage(baseCanvas,0,0,W,H);
 }
 window.addEventListener('geo:lines-ready',()=>{baseKey='';scheduleMap()});
 function riverVisible(r,z){return r[2].rank<=(z<2?3:z<5?5:10)}
 function rasterBase(g,interactive){
  const image=reliefImage(),z=interactive?scale:1;
  const left=interactive?W/2-cx*z:0,top=interactive?H/2-cy*z:0;
  const focus=interactive&&!origin?(city(active)?zone(active):active):null;
  g.fillStyle='#102c45';g.fillRect(0,0,W,H);
  for(const offset of [-W,0,W]){
   const x=left+offset*z;if(x>=W||x+W*z<=0)continue;
   g.save();g.translate(x,top);g.scale(z,z);
   if(image)g.drawImage(image,0,0,W,H);
   const vector=window.SHCoast?.flat(g,x,top,z,W,H);
   if(vector){canvas.dataset.vectorLod=vector.level;canvas.dataset.vectorPoints=vector.points}
   for(const {r,kind,path,bounds:b} of paths){
    if(b[2]*z+x<0||b[0]*z+x>W||b[3]*z+top<0||b[1]*z+top>H)continue;
    if(kind===2&&r!==focus&&!riverVisible(r,z))continue;
    const lit=r===focus;
    if(kind===0&&vector&&image&&!lit)continue;
    if(kind!==2){
     g.fillStyle=lit?(kind===0?'#e4b96451':'#67e5fb'):kind===3?'#266892':image?'#36554d19':'#385b61';
     g.fill(path,'evenodd')
    }
    if(kind===0&&vector)continue;
    g.strokeStyle=lit?'#ffd77b':kind===0?'#acd0c799':'#64c8ebbb';
    g.lineWidth=(lit?(kind===2?3.6:1.9):kind===0?.85:1.2)/z;g.stroke(path)
   }
   g.restore()
  }
  if(!interactive){g.fillStyle='#07213e44';g.fillRect(0,0,W,H);return}
  const gap=scale>=7?5:scale>=2.6?10:30;
  g.font=(canvas.clientWidth<560?23:15)+'px Bahnschrift, sans-serif';g.textAlign='center';
  for(let lon=-180;lon<180;lon+=gap){
   const x=screen([lon,0])[0];
   if(x<0||x>W)continue;
   g.fillStyle='#e2f7ff20';g.fillRect(x,0,1,H);
   if(x>36&&x<W-36&&(canvas.clientWidth>=560||lon%(gap*2)===0)){g.fillStyle='#e7f4f9';g.lineWidth=3;g.strokeStyle='#0b2439';const tick=Math.abs(lon)+'°'+(lon===-180?'':lon<0?'W':lon>0?'E':'');g.strokeText(tick,x,H-9);g.fillText(tick,x,H-9)}
  }
  for(let lat=-85;lat<=85;lat++){
   if(lat%gap)continue;
   const y=screen([0,lat])[1];if(y<18||y>H-28)continue;
   g.fillStyle=lat?'#e2f7ff20':'#ffd4869e';g.fillRect(0,y,W,1);
   g.fillStyle=lat?'#e7f4f9':'#ffd486';g.lineWidth=3;g.strokeStyle='#0b2439';const tick=lat?Math.abs(lat)+'°'+(lat>0?'N':'S'):'赤道';g.strokeText(tick,34,y-5);g.fillText(tick,34,y-5)
  }
 }
 function arc(){
  if(!route)return;
  g.beginPath();let last;
  for(const p of route.pts){
   const [x,y]=screen(p);
   if(last==null||Math.abs(x-last)>W/2)g.moveTo(x,y);else g.lineTo(x,y);last=x
  }
  g.lineWidth=6;g.strokeStyle='#071a2ca6';g.stroke();
  g.lineWidth=3;g.strokeStyle='#ffda86';g.stroke()
 }
 const gold='#ffce73',blue='#90f1ff';
 let labels=[];
 function annotate(x,y,title,color,size,taken,row,priority=false){
  g.font='600 '+size+'px "Microsoft YaHei", sans-serif';g.textAlign='center';
  const w=g.measureText(title).width+14,h=size+10;
  const mid=clamp(x,w/2+3,W-w/2-3);
  for(const sign of [-1,1]){
   const b=clamp(y+sign*(h/2+11),h/2+4,H-h/2-4);
   if(taken.some(([a,c,u,v])=>Math.abs(mid-a)<(u+w)/2+4&&Math.abs(b-c)<(v+h)/2+3)&&(!priority||sign===-1))continue;
   taken.push([mid,b,w,h]);labels.push([mid,b,w,h,row]);
   g.fillStyle=priority?'#091c2af5':'#081f30ad';g.fillRect(mid-w/2,b-h/2,w,h);
   g.fillStyle=color;g.fillText(title,mid,b+size*.34);return true
  }
  return false
 }
 function drawCities(){
  const min=Number(pop.value),three=block.checked,small=canvas.clientWidth<560;
  labels=[];
  const taken=[],marked=[origin,active].filter(Boolean),muted=!!origin||!!active&&!city(active);
  dots=[];
  for(const row of data[1]){
   const n=row[2].pop_max;
   if(row===origin||row===active||n<min)continue;
   const [x,y]=screen(row[1]);
   if(x<-5||x>W+5||y<0||y>H+50)continue;
   const h=three?6+Math.log1p(n/500000)*7:0;dots.push([x,y,row,h])
  }
  // Screen cells represent population, never surveyed building heights.
  if(three){
   const cells=new Set(),size=clamp((small?39:32)/Math.sqrt(scale),14,40);
   dots=dots.sort((a,b)=>b[2][2].pop_max-a[2][2].pop_max).filter(([x,y])=>{
    const key=Math.floor(x/size)+':'+Math.floor(y/size);
    if(cells.has(key))return false;
    cells.add(key);return true;
   });
  }
  function prism(x,y,h,selected=false){
   const a=selected?4:clamp(2.5+scale*.12,2.5,4),b=a*1.18,depth=a*.75;
   const grad=g.createLinearGradient(x,y-h,x,y);
   grad.addColorStop(0,selected?'#fff2cc':'#ffe2a8');grad.addColorStop(1,selected?'#f49d4e':'#cd8f4c');
   g.fillStyle=grad;g.fillRect(x-a,y-h,2*a,h);
   g.fillStyle=selected?'#c16d35':'#9a693b';g.beginPath();g.moveTo(x+a,y);
   g.lineTo(x+a+b,y-depth);g.lineTo(x+a+b,y-h-depth);g.lineTo(x+a,y-h);g.fill();
   g.fillStyle=selected?'#fffdf7':'#ffedcb';g.beginPath();g.moveTo(x-a,y-h);
   g.lineTo(x-a+b,y-h-depth);g.lineTo(x+a+b,y-h-depth);g.lineTo(x+a,y-h);g.fill();
  }
  function skyline(x,y,h,selected=false){
   if(!selected&&scale<1.7){prism(x,y,h*.84);return}
   const rank=h>26?2:h>17?1:0;
   const detail=selected||scale>=3.4;
   const span=selected?1.35:Math.min(1,scale*.26);
   g.save();g.translate(x,y);g.scale(span,span);
   g.fillStyle='#1627374a';g.beginPath();g.ellipse(2,0,detail?23:14,6,-.12,0,Math.PI*2);g.fill();
   const shapes=[[-8,-3,.62],[6,-4,.75],[0,0,1.15],[-14,1,.35],[13,0,.41],[-6,3,.46],[8,4,.31]];
   const count=detail?5+rank:3;
   for(let j=0;j<count;j++){
    const [dx,dy,m]=shapes[j],tower=j===2;
    g.save();g.translate(dx,dy);g.scale(tower?.95:.65,1);
    prism(0,0,h*m,selected||tower);
    if(detail&&tower){
     prism(0,-h*m+1,Math.min(h*.21,6),true);
     g.fillStyle='#fffded';g.fillRect(1,-h*m-10,.9,9);
     g.fillStyle='#fff5dc9c';
     for(let n=5;n<h*m-2;n+=5)g.fillRect(-2,-n,4,1);
    }
    g.restore();
   }
   g.restore();
  }
  for(let i=dots.length-1;i>=0;i--){
   const [x,y,row,h]=dots[i],n=row[2].pop_max;
   g.globalAlpha=muted?.39:n<1000000?.60:.94;
   g.fillStyle=gold;
   if(three){
    g.globalAlpha*=.88;skyline(x,y,h);
   }else{
    const r=clamp(1.2+Math.sqrt(n/1e6)*.85,1.5,6.2)*(small&&min?1.65:1);
    g.beginPath();g.arc(x,y,r,0,2*Math.PI);g.fill();
    if(r>=3){g.strokeStyle='#432f24';g.lineWidth=1.2;g.stroke()}
   }
  }
  g.globalAlpha=1;arc();
  for(const r of marked){
   const color=r===active&&origin?blue:gold;
   let pt;
   if(city(r)||r[0]==='Label')pt=r[1];
   else if(r[2].pos)pt=r[2].pos;
   else{
    const {bounds:[x,y,u,v]}=paths.find(p=>p.r===r);
    pt=[(x+u)*180/W-180,90-(y+v)*90/H]
   }
   const [x,y]=screen(pt);if(x<0||x>W||y<0||y>H)continue;
   if(city(r)||r[0]==='Label'){
    if(three&&city(r))skyline(x,y,9+Math.log1p(r[2].pop_max/500000)*8,true);
    g.beginPath();g.arc(x,y,small?11:8,0,2*Math.PI);g.fillStyle='#152236';g.fill();
    g.lineWidth=2.6;g.strokeStyle=color;g.stroke();g.beginPath();g.arc(x,y,4,0,2*Math.PI);g.fillStyle=color;g.fill()
   }
   annotate(x,y,(origin?(r===origin?'A  ':'B  '):'')+name(r),color,small?37:22,taken,r,true)
  }
  const max=small?4:scale===1?11:9;
  if(!three&&!origin&&(!active||city(active)||zone(active))){
   for(const [x,y,r] of dots){
    if(taken.length>=max)break;
    if(x<45||x>W-38||y<28||y>H-35)continue;
    if(marked.some(m=>{const pt=screen(m[2].pos||m[1]);return Math.hypot(pt[0]-x,pt[1]-y)<48}))continue;
    annotate(x,y,name(r),'#f8f7ef',small?33:18,taken,r)
   }
  }
  label.textContent=origin&&!route?'已选 '+name(origin)+'，搜索或点选另一座城镇。':
   route?'金线为两地间的大圆短弧。':(three?'每格显示人口最多城市 · 对数高度':'金点为都市区历史人口样本')+' · 当前视野 '+format(dots.length+marked.filter(r=>city(r)&&screen(r[1]).every((v,i)=>v>=0&&v<=(i?H:W))).length)+' 处';
  by('scale27').textContent=Number(scale.toFixed(1))+'×';by('minus27').disabled=scale<=1;by('plus27').disabled=scale>=18
 }
 function draw(){
  if(!data||!panel.open)return;
  g.setTransform(ratio,0,0,ratio,0,0);
  const mode=layer.value;
  base(mode==='city');
  if(mode==='city')drawCities();
  if(mode==='ocean')ocean();
  if(mode==='wind')belts();
  if(mode==='climate')climates()
 }
 function scheduleMap(){if(!frame)frame=requestAnimationFrame(()=>{frame=0;draw()})}
 const add=(s,cls='',tag='p')=>el(tag,s,cls,chart);
 const count=n=>n>=1e8?(n/1e8).toFixed(2)+' 亿人':n>=1e4?format(Math.round(n/1000)/10)+' 万人':format(n)+' 人';
 function fact(k,v){
  const row=add(null,'atlasFact','div');el('span',k,'muted',row);el('b',v,'',row)
 }
 function list(rows,title){
  if(!rows.length)return;
  add(title,'','h3');
  for(const r of rows.slice(0,5)){
   const b=button('',()=>single(r),chart,'atlasBar');
   b.style.setProperty('--pct',100*r[2].pop_max/rows[0][2].pop_max+'%');
   el('span',name(r),'',b);el('span',count(r[2].pop_max),'',b)
  }
 }
 function overview(){
  add('全球概览','','h2');
  add(format(data[0].length)+' 个地区 · '+format(data[1].length)+' 个城镇样本','nameLine');
  const freq=new Map();
  for(const r of data[1]){
   const key=zone(r)[2].zone;
   freq.set(key,(freq.get(key)||0)+1)
  }
  const land=['亚洲','欧洲','非洲','北美洲','南美洲','大洋洲'];
  add('各洲收录的城镇数','','h3');
  const rows=add(null,'zoneGrid','div');
  for(const k of land){
   const row=el('div',null,'atlasFact',rows);el('span',k,'muted',row);el('b',format(freq.get(k)),'',row)
  }
  add('另含远洋岛屿 '+(freq.get('远洋岛屿')||0)+' 处、'+data[2].length+' 条河流和 '+data[3].length+' 个湖泊。','muted');
  list(data[1],'都市区人口参考 · 历史估算');
  add('各地统计年份不一，不能用作当前排名。','muted')
 }
 function day(r,m){return sunlight(r[1][1],m)}
 function duration(hours){
  const minutes=Math.round(hours*60);return Math.floor(minutes/60)+' 时 '+String(minutes%60).padStart(2,'0')+' 分'
 }
 function compareLight(rows){
  add('全年昼长 · 每月 15 日估算','','h3');
  const wrap=add(null,'','div');
  const x=m=>30+(m-1)*23,y=h=>98-h*3.7;
  const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');
  svg.setAttribute('role','img');svg.setAttribute('viewBox','0 0 299 120');
  function mark(tag,attrs,text){
   const s=document.createElementNS(svg.namespaceURI,tag);
   for(const [k,v] of Object.entries(attrs))s.setAttribute(k,v);
   if(text!=null)s.textContent=text;svg.append(s)
  }
  for(const h of [0,12,24]){
   mark('line',{x1:x(1),x2:x(12),y1:y(h),y2:y(h),stroke:'var(--sub)','stroke-opacity':.4,'stroke-dasharray':h===12?'4 3':'none'});
   mark('text',{x:22,y:y(h)+4,fill:'var(--sub)','font-size':11,'text-anchor':'end'},h+'h')
  }
  for(const m of [1,3,6,9,12])mark('text',{x:x(m),y:115,fill:'var(--sub)','font-size':11,'text-anchor':'middle'},m+'月');
  rows.forEach((r,i)=>{
   const color=i?'var(--sea)':'var(--sun)';
   const pts=Array.from({length:12},(_,j)=>[x(j+1),y(day(r,j+1))]);
   mark('polyline',{points:pts.join(' '),stroke:color,'stroke-width':2.4,fill:'none','stroke-dasharray':i?'5 3':'none'});
   for(const m of [6,12])mark('circle',{cx:x(m),cy:y(day(r,m)),r:3.3,fill:color});
   const line=add(null,'atlasPair '+(i?'second':'first'),'div');
   el('b',rows.length===2?(i?'B  ':'A  ')+name(r):name(r),'',line);
   el('span','6 月 '+duration(day(r,6)),'',line);
   el('span','12 月 '+duration(day(r,12)),'',line)
  });
  svg.setAttribute('aria-label',rows.map(r=>name(r)+'各月昼长 '+Array.from({length:12},(_,j)=>duration(day(r,j+1))).join('，')).join('。'));
  wrap.append(svg)
 }
 function study(a,b,sun=false){
  if(!mask){label.textContent='地球底图暂未就绪，请返回地球检查加载状态。';return}
  panel.close();studyLocation(a,b,sun)
 }
 let climateMonth=new Date().getMonth();
 function climatePlot(temps,rain,host=chart,domain={temps,rain},follow=null){
  const plot=el('section',null,'climatePlot',host);
  const header=el('div',null,'climateLegend',plot);
  el('span','月均温  °C','airTemp',header);el('span','降水  mm','rainSum',header);
  const lo=Math.min(0,Math.floor(Math.min(...domain.temps)/5)*5),
        hi=Math.max(5,Math.ceil(Math.max(...domain.temps)/5)*5),
        wet=Math.max(20,Math.ceil(Math.max(...domain.rain)/20)*20);
  const x=i=>38+22*i,ty=v=>140-(v-lo)*119/(hi-lo);
  const ticks=[0,.5,1].map(t=>`<path d="M28 ${140-t*119}H290" stroke="currentColor" opacity=".18"/>
   <text x="25" y="${144-t*119}" class="airTemp" text-anchor="end">${lo+(hi-lo)*t}</text>
   <text x="320" y="${144-t*119}" class="rainSum" text-anchor="end">${wet*t}</text>`);
  const bars=rain.map((v,i)=>`<g>
   <rect x="${x(i)-7}" y="${140-v*119/wet}" width="14" height="${v*119/wet}" rx="3" fill="var(--rainBar)" opacity=".76"/>
   <text x="${x(i)}" y="157" text-anchor="middle" fill="currentColor">${i+1}</text>
   </g>`);
  const pts=temps.map((v,i)=>x(i)+','+ty(v)).join(' ');
  const markers=temps.map((v,i)=>`<circle cx="${x(i)}" cy="${ty(v)}" r="2.5" fill="var(--airTemp)"/>`);
  const pane=el('div',null,'climatePane',plot);
  pane.innerHTML=`<svg viewBox="0 0 322 164" role="img" aria-label="月均温折线与月降水柱状图，选择月份可查具体数值">
   <rect class="cursor" y="10" width="20" height="153" fill="currentColor" opacity=".09" rx="5"/>
   ${ticks.join('')}${bars.join('')}<polyline points="${pts}" fill="none" stroke="var(--airTemp)" stroke-width="2.3" stroke-linejoin="round"/>${markers.join('')}</svg>`;
  const readout=el('output',null,'climateRead',plot);
  const range=el('input',null,'climateRange',plot);
  range.type='range';range.min=1;range.max=12;range.setAttribute('aria-label','查看气候月份');
  function setMonth(i){
   climateMonth=i;range.value=i+1;
   pane.querySelector('.cursor').setAttribute('x',x(i)-10);
   readout.textContent=(i+1)+' 月　'+temps[i].toFixed(1)+' °C　'+rain[i].toFixed(1)+' mm';
   range.setAttribute('aria-valuetext',readout.textContent);
  }
  pane.onclick=e=>{const rect=pane.getBoundingClientRect();(follow||setMonth)(clamp(Math.round(((e.clientX-rect.left)/rect.width*322-38)/22),0,11))};
  range.oninput=()=>(follow||setMonth)(Number(range.value)-1);setMonth(climateMonth);
  const peak=v=>v.indexOf(Math.max(...v))+1;
  const swing=(Math.max(...temps)-Math.min(...temps)).toFixed(1);
  const annual=Math.round(rain.reduce((sum,v)=>sum+v,0));
  if(follow){el('span','年雨量 '+format(annual)+' mm · 年较差 '+swing+' °C','muted',host);return setMonth}
  add('气温年较差 '+swing+' °C · 年降水约 '+format(annual)+' mm','muted');
  add('最暖月 '+peak(temps)+' 月，最湿月 '+peak(rain)+' 月。结合盛行风和迎背风坡，解释雨热峰值的关系。','muted');
 }
 function details(r){
  const p=r[2],kind=entries.get(r).kind;
  add(name(r),'','h2');
  add((p.en||p.name)+(kind===0?' · '+p.zone:kind>1?' · '+kinds[kind]:''),'nameLine');
  if(!kind){
   const rows=areas.get(r);
   if(p.pop_est>0)fact('人口估算 · '+p.pop_year+' 年',count(p.pop_est));
   if(p.gdp_md>0)fact('GDP · '+p.gdp_year+' 年',format(p.gdp_md)+' 百万美元');
   fact('收录城镇',rows.length+' 处');
   if(r[0]==='Label')add('本比例尺用定位点表示该地区。','muted');
   list(rows,'都市区人口参考 · 历史估算');
   if(rows.length>5)button('浏览全部 '+rows.length+' 个城镇',()=>{
    const parent=add(null,'atlasActions','div');
    for(const r of rows)button(name(r),()=>single(r),parent);
    parent.previousElementSibling.remove()
   },chart,'atlasLink');
   return
  }
  if(!city(r)){
   const {bounds:[x,y,u,v]}=paths.find(p=>p.r===r);
   const lat=n=>Math.abs(n).toFixed(1)+'°'+(n>=0?'N':'S');
   const lon=n=>Math.abs(n).toFixed(1)+'°'+(n>=0?'E':'W');
   fact('纬度范围',lat(90-v*180/H)+' – '+lat(90-y*180/H));
   fact('经度范围',lon(x*360/W-180)+' – '+lon(u*360/W-180));
   add('范围按当前简化图形的最外侧坐标计算。','muted');return
  }
  const area=zone(r);
  button('打开城市模型',()=>viewCity(r),chart,'primary','model27');
  button(area[2].zone+' / '+name(area)+'　查看地区',()=>single(area),chart,'atlasLink','area27');
  fact('坐标',geoText(r[1]));
  const lat=Math.abs(r[1][1]);
  fact('天文温度带',(r[1][1]<0?'南半球':r[1][1]>0?'北半球':'赤道')+' · '+(lat<23.44?'热带':lat<66.56?'温带':'寒带'));
  fact('都市区历史估算',count(p.pop_max));
  if(p.name==='Chongqing')add('另据重庆市统计局，2024 年末全市常住人口 3,190.47 万，含乡村人口。','muted');
  const acts=add(null,'atlasActions','div');
  button('比较两城',()=>pair(r),acts,'primary','compare27');
  button('三维地形',()=>study(r),acts,'','terrain27');
  button('日照模拟',()=>study(r,null,true),acts,'','sun27');
  const c=climateFor(r);
  if(c){add(c.source+' · 1991–2020','muted');climatePlot(c.temps,c.rain);add(explanation(r,c),'muted')}
  else add('附近无匹配气候站，月数据暂缺。','muted');
 }
 function climateFor(r){
  const p=r[2];
  const [lon0,lat0]=r[1],rad=Math.PI/180;
const urban=window.SHCityDem?.[r[1].join(',')];
const cityElev=urban??Math.max(0,readHeight(r[1]));
let station=null,dist=30,bestCost=Infinity;
for(const s of window.waveClimate||[]){
 if(Math.abs(s[1]-lat0)>.28)continue;
 const a=Math.sin((s[1]-lat0)*rad/2)**2+Math.cos(lat0*rad)*Math.cos(s[1]*rad)*Math.sin((s[0]-lon0)*rad/2)**2;
 const km=12742*Math.asin(Math.sqrt(Math.min(1,a)));
 const delta=Math.abs(s[5]-cityElev),cost=km+.045*delta;
 if(km<=30&&delta<=600&&cost<bestCost){station=s;dist=km;bestCost=cost}
}
const hk=p.name==='Hong Kong'||name(r)==='香港';
if(hk||station){
 const temps=hk?[16.5,17.1,19.5,23,26.3,28.3,28.9,28.7,27.9,25.7,22.2,18.2]:station[3];
 const rain=hk?[33.2,38.9,75.3,153,290.6,491.5,385.8,453.2,321.4,120.3,39.3,28.8]:station[4];
 return {temps,rain,source:(hk?'香港天文台':'WMO · '+station[2].replace(/_+/g,' ').trim()+' · 距市点 '+dist.toFixed(1)+' km · 站高 '+station[5]+' m · '+(urban==null?'区域格网 ':'城镇点 ')+cityElev+' m')};
 }
 return null;
 }
 function explanation(cityRow,c){
   const ref=window.studyClimateExamples.find(row=>row[0]===name(cityRow));
   if(ref)return ref[3]+' · '+ref[4];
   if(!c)return '缺少匹配站点，不推断类型。';
   const south=cityRow[1][1]<0,lat=Math.abs(cityRow[1][1]);
   const warm=c.rain.reduce((s,x,i)=>s+(((i>=3&&i<=8)!==south)?x:0),0);
   const total=c.rain.reduce((s,x)=>s+x,0);
   const lo=Math.min(...c.temps),hi=Math.max(...c.temps);

   const known={
    '成都':'亚热带季风气候 · 盆地东部水汽通道和周边山地影响降水，注意与重庆比较冬季均温。',
    '悉尼':'亚热带季风性湿润气候 · 沿岸暖流与向岸气流带来水汽，注意南北半球季节相反。',
    '东京':'亚热带季风气候 · 海洋调节使年温差小于同纬度内陆，暖季水汽供应较多。',
    '洛杉矶':'地中海气候 · 夏季副热带高压控制，冬季受西风带影响。',
    '香港':'亚热带季风气候 · 夏季盛行海洋气流，冬季偏干。'
   };
   if(known[name(cityRow)])return known[name(cityRow)];
   if(hi<10)return '寒冷型线索 · 最暖月不足 10 °C，先看纬度和站高。';
   if(total<200)return '干旱型线索 · 年雨量不足 200 mm，核对下沉气流、距海远近与背风坡。';
   if(lo>=18&&Math.min(...c.rain)>=60)return '热带雨林型线索 · 各月高温湿润，结合低纬辐合上升判断。';
   if(lat>25&&lat<46&&warm<.31*total&&lo>0)return '冬雨型线索 · 检查大陆西岸及西风带季节位移。';
   if(warm>.69*total)return '夏雨型线索 · 暖半年降水集中，结合季风、海陆位置和地形判断。';
   return hi-lo>25?'大陆性线索 · 气温年较差大，结合海陆位置与地形判断。':'全年较均匀 · 结合纬度、西风与沿岸洋流判断海洋影响。';
 }
 function compareClimate(a,b){
   const rows=[a,b],pairs=rows.map(climateFor),ok=pairs.filter(Boolean);
   const box=add(null,'pairedClimate','section');box.id='climatePair';
   el('h3','双城气候 · 1991–2020','',box);
   const grid=el('div',null,'pairPlots',box),slides=[];
   const bounds=ok.length?{temps:ok.flatMap(c=>c.temps),rain:ok.flatMap(c=>c.rain)}:null;
   rows.forEach((r,i)=>{
     const cell=el('div',null,'pairPlot',grid),c=pairs[i];
     el('strong',(i?'B  ':'A  ')+name(r),i?'second':'first',cell);
     if(c){
       el('p',c.source,'muted',cell);
       slides.push(climatePlot(c.temps,c.rain,cell,bounds,month=>slides.forEach(set=>set(month))));
     }else el('p','30 km 内无通过高差检查的站点，保留空缺。','muted',cell);
     el('p',explanation(r,c),'pairReason',cell);
   });
   if(ok.length===2){
     const mean=x=>x.temps.reduce((s,v)=>s+v,0)/12;
     const sum=x=>x.rain.reduce((s,v)=>s+v,0);
     el('p','A − B　月均温的算术平均差 '+(mean(ok[0])-mean(ok[1])).toFixed(1)+' °C　年降水差 '+Math.round(sum(ok[0])-sum(ok[1]))+' mm','muted',box);
   }
 }
 function compare(){
  if(!route){
   add(name(origin),'first','h2');add('选另一座城市，比较距离和昼长。','muted');
   button('取消对比',()=>single(origin),chart,'atlasLink');return
  }
  add('双城对比','','h2');
  [origin,active].forEach((r,i)=>{
   const row=add(null,'atlasPair','div');
   button((i?'B  ':'A  ')+name(r),()=>single(r),row,'atlasLink '+(i?'second':'first'));
   el('span',name(zone(r))+' · '+geoText(r[1]),'muted',row)
  });
  add(format(Math.round(route.km))+' km','distance');
  add('两地间的球面最短距离','muted');
  const acts=add(null,'atlasActions','div');
  button('查看三维剖面',()=>study(origin,active),acts,'primary','profile27');
  button('更换 B 城',()=>pair(origin),acts);
  button('结束对比',()=>single(origin),acts,'atlasLink');
  compareClimate(origin,active);
  compareLight([origin,active]);
  const months=[6,12].map(m=>day(origin,m)-day(active,m));
  const m=Math.abs(months[0])>=Math.abs(months[1])?6:12;
  const diff=day(origin,m)-day(active,m);
  add(Math.abs(diff)<1/60?'两城纬度相近，年内昼长变化接近。':
   m+' 月中旬，'+name(diff>0?origin:active)+'的白昼比'+name(diff>0?active:origin)+'约长 '+(Math.abs(diff)<1?Math.round(Math.abs(diff)*60)+' 分钟':duration(Math.abs(diff)))+'。','muted')
 }
 function paint(){
  if(!data)return;
  const interactive=layer.value==='city';
  block.title='示意楼群按城市人口与缩放层级绘制，不代表实测建筑';
  chart.replaceChildren();examples.replaceChildren();
  season.hidden=layer.value!=='ocean';
  pop.hidden=block.parentElement.hidden=by('zoom27').hidden=!interactive;
  input.placeholder=origin?'搜索另一座城市':'搜索城市、地区、河湖 · 中英文';
  canvas.style.touchAction=interactive?'none':'auto';
  if(interactive){
   if(origin)compare();else if(active)details(active);else overview();
   button('重庆',()=>single(find('重庆')),examples);
   for(const [a,b] of [['重庆','成都'],['重庆','悉尼'],['东京','洛杉矶']]){
    button(a+' — '+b,()=>pair(find(a),find(b)),examples)
   }
  }
  draw()
 }
 function singleOrCompare(row){
  if(row===origin&&active)single(origin);
  else if(row===active)single(active);
  else select(row)
 }
 function hit(x,y){
  const named=labels.find(([a,b,w,h])=>Math.abs(a-x)<w/2&&Math.abs(b-y)<h/2);
  if(named){singleOrCompare(named[4]);return}
  for(const row of [active,origin]){
   if(!city(row))continue;
   const [a,b]=screen(row[1]);
   if(Math.hypot(x-a,y-clamp(y,b-(block.checked?9+Math.log1p(row[2].pop_max/500000)*8:0),b))<14){singleOrCompare(row);return}
  }
  const tolerance=clamp(10*W/canvas.clientWidth,9,29);
  let best=tolerance,selected;
  for(const [a,b,r,h] of dots){
   const d=Math.hypot(x-a,y-clamp(y,b-h,b));
   if(d<best){best=d;selected=r}
  }
  if(selected){select(selected);return}
  if(origin)return;
  const a=((x-W/2)/scale+cx+W)%W,b=(y-H/2)/scale+cy;
  g.save();g.resetTransform();g.lineWidth=8/scale;
  const item=paths.find(p=>p.kind===2&&(p.r===active||riverVisible(p.r,scale))&&g.isPointInStroke(p.path,a,b))||
   paths.find(p=>p.kind===3&&g.isPointInPath(p.path,a,b,'evenodd'))||
   paths.find(p=>p.kind===0&&g.isPointInPath(p.path,a,b,'evenodd'));
  g.restore();
  if(item)select(item.r)
 }
 function zoomBy(mult,x=W/2,y=H/2){
  const z=clamp(scale*mult,1,18),d=1/scale-1/z;
  adjust(cx+(x-W/2)*d,cy+(y-H/2)*d,z);scheduleMap()
 }
 by('minus27').onclick=()=>zoomBy(1/1.6);
 by('plus27').onclick=()=>zoomBy(1.6);
 by('scale27').onclick=()=>{adjust();scheduleMap()};
 const pointer=e=>{const box=canvas.getBoundingClientRect();return [(e.clientX-box.left)*W/box.width,(e.clientY-box.top)*H/box.height]};
 canvas.onwheel=e=>{
  if(!data||layer.value!=='city')return;
  e.preventDefault();zoomBy(Math.exp(-.0025*clamp(e.deltaY,-165,165)),...pointer(e))
 };
 canvas.onkeydown=e=>{
  if(layer.value!=='city')return;
  const moves={ArrowRight:[65,0],ArrowLeft:[-65,0],ArrowUp:[0,-65],ArrowDown:[0,65]};
  if(Object.hasOwn(moves,e.key)){
   const [dx,dy]=moves[e.key];adjust(cx+dx/scale,cy+dy/scale,scale);scheduleMap()
  }else if(e.key==='+'||e.key==='=')zoomBy(1.6);
  else if(e.key==='-')zoomBy(1/1.6);
  else if(e.key==='Home')home();
  else return;
  e.preventDefault()
 };
 const fingers=new Map();
 let start,drag=false;
 function span(){
  const [p,q]=fingers.values();return Math.max(1,Math.hypot(p[0]-q[0],p[1]-q[1]))
 }
 canvas.onpointerdown=e=>{
  if(!data||layer.value!=='city'||e.button!==0||fingers.size>1)return;
  canvas.setPointerCapture(e.pointerId);start=pointer(e);fingers.set(e.pointerId,start);drag=fingers.size>1
 };
 canvas.onpointermove=e=>{
  const old=fingers.get(e.pointerId);if(!old)return;
  const p=pointer(e),dist=fingers.size>1?span():0;
  if(!drag&&Math.hypot(p[0]-start[0],p[1]-start[1])*canvas.clientWidth/W<4)return;
  drag=true;fingers.set(e.pointerId,p);
  if(dist){
   const [a,b]=fingers.values();zoomBy(span()/dist,(a[0]+b[0])/2,(a[1]+b[1])/2)
  }else{adjust(cx+(old[0]-p[0])/scale,cy+(old[1]-p[1])/scale,scale);scheduleMap()}
 };
 canvas.onpointerup=canvas.onpointercancel=canvas.onlostpointercapture=e=>{
  if(!fingers.delete(e.pointerId))return;
  if(e.type==='pointerup'&&!drag)hit(...pointer(e))
 };
 new ResizeObserver(scheduleMap).observe(canvas);
 new MutationObserver(()=>{if(panel.open)paint()}).observe(document.body,{attributes:true,attributeFilter:['class']});
 if(!elevation)new MutationObserver((_,observer)=>{if(mask){observer.disconnect();baseKey='';if(panel.open)paint()}}).observe(by('globe'),{attributes:true,attributeFilter:['data-ready']});
})();

