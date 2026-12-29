(()=>{
'use strict';
const $=id=>document.getElementById(id),panel=$('cityModel'),input=$('cmSearch'),list=$('cmList');
const scene=window.SHCityScene,loader=window.SHCityPacks;
let cities,regions,lookup,chosen=-1,results=[],highlight=0,generation=0,api=null,lastQuery='',retry=null;
const normalize=s=>String(s||'').normalize('NFD').toLowerCase().replace(/[\u0300-\u036f\s·’'.-]/g,'');
const cn=p=>p.name_zh||p.name;
const meta=p=>[cn(regions.get(p.code)||{}),p.adm1,p.name].filter((s,i,a)=>s&&s!==cn(p)&&a.indexOf(s)===i).join(' · ');
const pct=x=>x===null?'—':x>0&&x<.1?'<0.1%':x.toFixed(1)+'%';
function text(node,t){node.textContent=t}
function add(parent,tag,value){
  const el=document.createElement(tag);if(value!==undefined)text(el,value);parent.append(el);return el
}
function placeMenu(){
  const container=$('cmPlaces');container.replaceChildren();
  for(const name of ['重庆','上海','东京','伦敦','开罗','拉萨']){
    const i=cities.findIndex(p=>cn(p[2])===name);if(i<0)continue;
    const btn=add(container,'button',name);btn.dataset.place=i;btn.onclick=()=>select(i)
  }
}
function hideSearch(){
  list.hidden=true;input.setAttribute('aria-expanded','false');input.removeAttribute('aria-activedescendant');
  results=[];highlight=0
}
function highlightRow(i){
  if(!results.length)return;
  highlight=(i+results.length)%results.length;
  Array.from(list.children).forEach((row,j)=>row.setAttribute('aria-selected',String(j===highlight)));
  const row=list.children[highlight];
  input.setAttribute('aria-activedescendant',row.id);
  if(row.offsetTop<list.scrollTop)list.scrollTop=row.offsetTop;
  if(row.offsetTop+row.offsetHeight>list.scrollTop+list.clientHeight)list.scrollTop=row.offsetTop+row.offsetHeight-list.clientHeight
}
function showSearch(){
  if(!cities||input.disabled)return;
  const q=normalize(input.value);
  if(!q){hideSearch();return}
  if(lastQuery===q&&!list.hidden)return;
  lastQuery=q;
  if(!lookup)lookup=cities.map(([,coords,p])=>[cn(p),p.name,p.code,p.adm1,cn(regions.get(p.code)||{})].map(normalize));
  const matches=[[],[],[]];
  lookup.forEach((keys,i)=>{
    if(keys[0]===q||keys[1]===q)matches[0].push(i);
    else if(keys[0].startsWith(q)||keys[1].startsWith(q))matches[1].push(i);
    else if(keys.some(t=>t.includes(q)))matches[2].push(i)
  });
  results=matches.flat().slice(0,45);
  list.replaceChildren();list.hidden=false;input.setAttribute('aria-expanded','true');input.removeAttribute('aria-activedescendant');
  if(!results.length){add(list,'div','没有匹配的城市，试试英文名或地区名。');return}
  for(const i of results){
    const p=cities[i][2],row=add(list,'div',cn(p));row.id='cmRow'+i;row.setAttribute('role','option');
    add(row,'small',meta(p));row.onclick=()=>select(i)
  }
  list.scrollTop=0;highlightRow(0)
}
input.oninput=e=>{if(!e.isComposing)showSearch()};input.oncompositionend=showSearch;input.onfocus=showSearch;input.onclick=showSearch;
input.onkeydown=e=>{
  if(e.isComposing||e.keyCode===229)return;
  if(e.key==='Escape'&&!list.hidden){e.preventDefault();e.stopPropagation();hideSearch();input.value='';return}
  if(e.key==='ArrowDown'||e.key==='ArrowUp'){
    e.preventDefault();if(list.hidden)showSearch();else highlightRow(highlight+(e.key==='ArrowDown'?1:-1))
  }
  if(e.key==='Enter'&&!list.hidden&&results.length){e.preventDefault();select(results[highlight])}
  if(e.key==='Tab')hideSearch()
};
panel.addEventListener('pointerdown',e=>{if(!e.target.closest('.cmFind'))hideSearch()});
panel.addEventListener('cancel',e=>{if(!list.hidden){hideSearch();e.preventDefault()}});
function source(expand){
  $('cmSource').hidden=!expand;$('cmCredit').setAttribute('aria-expanded',String(expand));
  if(expand)$('cmSource').scrollIntoView({block:'nearest'})
}
function message(s='',action=null){
  retry=action;text($('cmMessage'),s);$('cmRetry').hidden=!retry;$('cmStatus').hidden=!s;
  panel.setAttribute('aria-busy',String(!!s&&!action));
  for(const key of ['cm3d','cm2d','cmterrain','cmReset','cmMinus','cmPlus'])$(key).disabled=!!s
}
function stat(key,value,unit){
  const target=$(key);text(target,value);
  if(value!=='—')add(target,'span',unit)
}
function profile(grid){
  const field=grid.terrain,lo=Math.min(...field),hi=Math.max(...field),mid=field.slice(136,153);
  stat('cmBuilt',String(lo),'m');stat('cmHigh',String(hi),'m');
  text($('cmRange'),grid.step*8/100+' km');
  const box=$('cmBands');box.replaceChildren();
  const line=add(box,'canvas');line.width=560;line.height=152;line.className='cmSlice';
  line.setAttribute('aria-label','过中心的东西向剖面，最低 '+Math.min(...mid)+' 米，最高 '+Math.max(...mid)+' 米');
  const ctx=line.getContext('2d');
  const ink=getComputedStyle(line).color;
  const vertices=Array.from(mid,(height,i)=>[i*35,138-(height-lo)/Math.max(1,hi-lo)*125]);
  ctx.beginPath();vertices.forEach(([x,y],i)=>i?ctx.lineTo(x,y):ctx.moveTo(x,y));ctx.lineJoin='round';ctx.lineWidth=4;ctx.strokeStyle=ink;ctx.stroke();
  ctx.lineTo(560,152);ctx.lineTo(0,152);ctx.closePath();ctx.globalAlpha=.18;ctx.fillStyle=ink;ctx.fill();
  ctx.globalAlpha=1;ctx.beginPath();ctx.arc(...vertices[8],6,0,Math.PI*2);ctx.fill();
  const labels=add(box,'div');labels.className='cmEnds';
  for(const value of ['西', '中心 '+mid[8]+' m','东'])add(labels,'span',value)
}
panel.addEventListener('cityview',({detail:{mode,grid}})=>{
  const terrain=mode==='terrain';
  $('cmBuilt').previousElementSibling.textContent=terrain?'最低高程':'建成占比';
  $('cmHigh').previousElementSibling.textContent=terrain?'最高高程':'平均净高度';
  $('cmRange').previousElementSibling.textContent=terrain?'东西向剖面':'中心到外围';
  const note=!grid.footprints?'未检出建成面。':grid.step>100?'中心稀疏，取较大范围。':'';
  text($('cmNote'),note+(terrain?'地表高程 · NOAA ETOPO 2022':'高度 2018 · 建成面 2020 · 网格估计'));
  if(terrain){profile(grid);return}

  const km=grid.step/100;
  stat('cmBuilt',pct(grid.meanCover).replace('%',''),'%');
  stat('cmHigh',grid.meanHeight===null?'—':grid.meanHeight.toFixed(1),'m');
  text($('cmRange'),km*8+' km 见方');
  const bands=$('cmBands');bands.replaceChildren();
  grid.rings.forEach((value,j)=>{
    const row=add(bands,'div',j*km+'–'+(j+1)*km+' km');row.className='cmBand';
    add(row,'i').style.setProperty('--fill',(value||0)+'%');add(row,'span',pct(value))
  });
});
function describe(grid){
  $('cm3d').disabled=!grid.footprints;
  scene.present(grid)
}
function disableControls(on){
  for(const key of ['cmPrev','cmNext','cmLocate','cmSearch'])$(key).disabled=on
}
async function select(i){
  if(!cities||!panel.open||!cities[i])return;
  const current=++generation;
  scene.clear();hideSearch();source(false);panel.scrollTop=0;
  chosen=i;
  const [_,coords,p]=cities[i];
  input.value='';input.blur();
  text($('cmTitle'),cn(p));$('cmTitle').title=cn(p)+' · '+meta(p);
  text($('cmRegion'),meta(p));$('cmRegion').title=meta(p);
  text($('cmIndex'),(i+1)+' / '+cities.length);
  for(const btn of $('cmPlaces').children)btn.setAttribute('aria-current',String(+btn.dataset.place===i));
  for(const id of ['cmBuilt','cmHigh','cmRange','cmBands','cmNote','cmInspect','cmPrecision','cmScaleText'])text($(id),'');
  message('正在载入本地网格…');disableControls(false);
  try{
    const grid=await loader.city(i,coords);if(current!==generation||!panel.open)return;
    message();describe(grid)
  }catch(err){
    if(current!==generation||!panel.open)return;
    const info=err.message==='deflate'?'当前浏览器不支持网格解压，请升级系统浏览器。':
      err.message==='position'?'城市索引与模型版本不同，请更新完整地图资源。':'本地网格未载入，请重试或补齐地图资源。';
    message(info,()=>select(i))
  }
}
async function open({load,row,locate}){
  const current=++generation;api={load,row,locate};
  if(!panel.open)panel.showModal();
  disableControls(true);message('正在载入城镇索引…');text($('cmTitle'),'城市模型');text($('cmRegion'),'');
  try{
    if(!cities){
      const data=await load();if(current!==generation||!panel.open)return;
      cities=data[1];regions=new Map(data[0].map(r=>[r[2].code,r[2]]));placeMenu()
    }
    const i=row?cities.indexOf(row):chosen;
    await select(i<0?Math.max(0,cities.findIndex(r=>cn(r[2])==='重庆')):i)
  }catch(_){
    if(current===generation&&panel.open)message('城镇索引未载入，请检查本地地图资源。',()=>open(api))
  }
}
$('cmNext').onclick=()=>select((chosen+1)%cities.length);
$('cmPrev').onclick=()=>select((chosen+cities.length-1)%cities.length);
$('cmCredit').onclick=()=>source($('cmSource').hidden);
$('cmRetry').onclick=()=>retry?.();
$('cmLocate').onclick=()=>{
  const locate=api?.locate,place=cities?.[chosen];
  if(!locate||!place)return;
  panel.close();locate(place)
};
$('cmClose').onclick=()=>panel.close();
panel.addEventListener('close',()=>{
  if(panel.open)return;
  generation++;retry=api=null;hideSearch();input.value='';source(false);scene.clear()
});
window.SHCityModel=Object.freeze({open})
})();