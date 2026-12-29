/*
 * City grids · Natural Earth populated places (public domain), WGS84 centres.
 * European Commission JRC / Pesaresi & Politis, GHSL, CC BY 4.0
 * https://creativecommons.org/licenses/by/4.0/
 * GHS-BUILT-H ANBH 2018 https://doi.org/10.2905/85005901-3A49-48DD-9D19-6261354F56FE
 * GHS-BUILT-S 2020      https://doi.org/10.2905/9F06F36F-4B11-47EC-ABB0-4F8B7B1D72EA
 * GHS-LAND 2018 (incl. OpenStreetMap contributors)
 * https://doi.org/10.2905/AB7AD451-5ED5-44A6-A4D0-9F7A4E848CEE
 * NOAA NCEI ETOPO 2022 30" surface https://doi.org/10.25921/fd45-gt74
 * Reprojected, sampled, quantized and compressed for offline study.
 */
(()=>{
'use strict';
const SIDE=80, SIZE=SIDE*SIDE, BATCH=64, TERRAIN=17, START=1+SIZE*3;
const packs=new Map(),pending=new Map();
function accept(group,rows){
  const job=pending.get(group);
  if(!job||!Array.isArray(rows)||!rows.length||rows.length>BATCH)return;
  job.rows=rows;
}
function load(group){
  if(packs.has(group)){
    const hit=packs.get(group);packs.delete(group);packs.set(group,hit);
    return Promise.resolve(hit)
  }
  if(pending.has(group))return pending.get(group).promise;
  const script=document.createElement('script'),job={};
  job.promise=new Promise((resolve,reject)=>{
    const finish=()=>{
      clearTimeout(timer);script.onload=script.onerror=null;script.remove();pending.delete(group);
      if(!job.rows){reject(Error('pack'));return}
      if(packs.size>=2)packs.delete(packs.keys().next().value);
      packs.set(group,job.rows);resolve(job.rows)
    };
    const timer=setTimeout(finish,12000);
    script.src='geo-city-pack-'+String(group).padStart(3,'0')+'.js';
    script.onload=script.onerror=finish
  });
  pending.set(group,job);
  document.head.append(script);
  return job.promise
}
async function decode(item,position){
  if(typeof DecompressionStream!=='function')throw Error('deflate');
  if(typeof item!=='string'||item.length>33500)throw Error('payload');
  const bytes=Uint8Array.from(atob(item),c=>c.charCodeAt(0));
  const stream=new Blob([bytes]).stream().pipeThrough(new DecompressionStream('deflate'));
  const raw=new Uint8Array(await new Response(stream).arrayBuffer());
  if(raw.length!==START+8+TERRAIN*TERRAIN*2||raw[0]>2)throw Error('grid');
  const dv=new DataView(raw.buffer);
  if(!position.every((n,i)=>Math.abs(dv.getInt32(START+i*4,true)-n*1e5)<.501))throw Error('position');
  const step=100*(1<<raw[0]),terrain=Int16Array.from({length:TERRAIN*TERRAIN},(_,i)=>dv.getInt16(START+8+i*2,true));
  const height=new Float32Array(SIZE),cover=new Float32Array(SIZE),land=new Int16Array(SIZE);
  let top=0;
  for(let i=0;i<SIZE;i++){
    const h=raw[i+1],s=raw[i+1+SIZE],l=raw[i+1+2*SIZE];
    height[i]=h===255?-1:h>240?h-120:h/2;
    cover[i]=s===255?-1:s*s/400;
    land[i]=l===255?-1:l;
    if(cover[i]>0)top=Math.max(top,height[i])
  }
  const levels=new Map();
  function cells(side){
    if(levels.has(side))return levels.get(side);
    const stride=SIDE/side,tiles=[];
    for(let j=0;j<SIDE;j+=stride)for(let i=0;i<SIDE;i+=stride){
      let area=0,mass=0,weighted=0,count=0,dry=0,known=0;
      for(let y=j;y<j+stride;y++)for(let x=i;x<i+stride;x++){
        const z=x+y*SIDE,c=cover[z],h=height[z];
        if(c>=0){count++;area+=c;if(h>0){mass+=c;weighted+=h*c}}
        if(land[z]>=0){known++;dry+=land[z]}
      }
      tiles.push({x:i/stride,y:j/stride,c:count?area/count:-1,h:mass?weighted/mass:-1,l:known?dry/known:-1})
    }
    levels.set(side,tiles);return tiles
  }
  const rings=Array.from({length:4},()=>({sum:0,count:0}));
  let mass=0,weighted=0,area=0,count=0,footprints=0;
  for(let i=0;i<SIZE;i++){
    const c=cover[i],h=height[i];if(c<0)continue;
    area+=c;count++;
    if(c>0){footprints++;if(h>0){mass+=c;weighted+=h*c}}
    const band=Math.floor(Math.hypot(i%SIDE-39.5,Math.floor(i/SIDE)-39.5)/10);
    if(band<4){rings[band].sum+=c;rings[band].count++}
  }
  return {step,terrain,cells,top,footprints,meanHeight:mass?weighted/mass:null,
    meanCover:count?area/count:null,rings:rings.map(r=>r.count?r.sum/r.count:null)}
}
async function city(index,coords){
  if(!Number.isInteger(index)||index<0||index>=window.NEWorld[1].length)throw Error('index');
  const pack=await load(Math.floor(index/BATCH));return decode(pack[index%BATCH],coords)
}
window.SHCityPacks=Object.freeze({accept,city})
})();