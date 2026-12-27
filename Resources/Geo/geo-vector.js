/* Offline Natural Earth lines. The index is decoded once; point runs only
   when selected by the current viewport. All geographic coordinates in degrees. */
(()=>{
 'use strict';
 const packs=[],pending=new Set();
 const rad=Math.PI/180,W=4096,H=2048;
 const failAt=new Map();
 let mask;
 function bytes(data){
   const binary=atob(data),buf=new Uint8Array(binary.length);
   for(let i=0;i<buf.length;i++)buf[i]=binary.charCodeAt(i);
   return buf;
 }
 function unpackMask(data){
   const view=new DataView(bytes(data).buffer),raster=new Uint8Array(W*H);
   for(let y=0,i=0;y<H;y++){
     const n=view.getUint16(i,true);i+=2;
     for(let j=0;j<n;j+=2,i+=4)raster.fill(255,y*W+view.getUint16(i,true),y*W+view.getUint16(i+2,true));
   }
   return raster;
 }
 function unpack(data){
   const raw=bytes(data),dv=new DataView(raw.buffer);
   const groups=[[],[]],deg=i=>dv.getInt32(i,true)/10000;
   for(let i=0;i<raw.length;){
     const kind=raw[i],n=raw[i+1],len=dv.getUint16(i+2,true);
     const left=deg(i+4),bottom=deg(i+8),right=deg(i+12),top=deg(i+16);
     groups[kind].push({start:i+20,n,left,right,top,bottom,
       u:(left+right)/2,v:(bottom+top)/2,span:rad*.5*Math.hypot(right-left,top-bottom),points:null});
     i+=28+len;
   }
   function points(chunk){
     if(chunk.points)return chunk.points;
     let i=chunk.start,x=dv.getInt32(i,true),y=dv.getInt32(i+4,true);
     const xy=new Float64Array(chunk.n*2);
     xy[0]=x/10000;xy[1]=y/10000;i+=8;
     function diff(){
       let value=0,shift=0,b;
       do{b=raw[i++];value|=(b&127)<<shift;shift+=7}while(b&128);
       return (value>>>1)^-(value&1);
     }
     for(let j=2;j<xy.length;j+=2){
       x+=diff();y+=diff();xy[j]=x/10000;xy[j+1]=y/10000;
     }
     return chunk.points=xy;
   }
   return {groups,points};
 }
 window.SHVectorPack=(level,encoded,land)=>{
   if(land)mask=unpackMask(land);
   packs[level]=unpack(encoded);pending.delete(level);
   if(level)window.dispatchEvent(new Event('geo:lines-ready'));
 };
 function select(scale,fast){
   let level=scale<2.4?0:scale<8?1:2;
   if(fast)level=0;
   if(level&&!packs[level]&&!pending.has(level)&&Date.now()>(failAt.get(level)||0)){
     const target=level,s=document.createElement('script');
     pending.add(target);
     s.src='geo-vector-'+target+'.js';
     s.onerror=()=>{pending.delete(target);failAt.set(target,Date.now()+30000);s.remove()};
     s.onload=()=>s.remove();document.head.append(s);
   }
   while(level>0&&!packs[level])level--;
   return level;
 }
 function flat(g,x,y,z,width,height){
   if(!packs[0])return null;
   const level=select(z,false),{groups,points}=packs[level];
   const left=-x/z*360/width-180,right=left+360/z,top=90+y/z*180/height,bottom=top-180/z;
   let n=0;
   g.save();g.lineJoin='round';
   for(let kind=0;kind<groups.length;kind++){
     g.beginPath();
     for(const chunk of groups[kind]){
       if(chunk.right<left||chunk.left>right||chunk.top<bottom||chunk.bottom>top)continue;
       const a=points(chunk);n+=chunk.n;
       g.moveTo((a[0]+180)*width/360,(90-a[1])*height/180);
       for(let i=2;i<a.length;i+=2)g.lineTo((a[i]+180)*width/360,(90-a[i+1])*height/180);
     }
     g.strokeStyle=kind?'#f1dfaf96':'#98d4dcad';
     g.lineWidth=(kind?.86:1.06)/z;
     g.stroke();
   }
   g.restore();
   return {level,points:n};
 }
 function globe(ctx,zoom,fast,project,radius,width,height,exaggeration){
   if(!packs[0])return null;
   const level=select(zoom,fast),{groups,points}=packs[level];
   let n=0;
   ctx.save();ctx.lineJoin='round';
   for(let kind=0;kind<groups.length;kind++){
     ctx.beginPath();
     for(const chunk of groups[kind]){
       // Chord distance never exceeds angular distance. Include displaced
       // terrain in the bound, even at the limb of the tilted globe.
       const [x,y,z]=project(chunk.u,chunk.v,true);
       const margin=radius*(chunk.span+(kind?exaggeration*9000:0))+2;
       if(z < -chunk.span || x < -margin || y < -margin || x > width+margin || y > height+margin)continue;
       const a=points(chunk);n+=chunk.n;
       let up=true;
       for(let i=0;i<a.length;i+=2){
         const [px,py,pz]=project(a[i],a[i+1],!kind);
         if(pz<=0){up=true;continue}
         if(up)ctx.moveTo(px,py);else ctx.lineTo(px,py);
         up=false;
       }
     }
     ctx.strokeStyle=kind?'#ffedc480':'#b0f0f7b8';
     ctx.lineWidth=kind?.8:1;ctx.stroke();
   }
   ctx.restore();
   return {level,points:n};
 }
 window.SHCoast={flat,globe,get mask(){return mask},width:W,height:H};
})();
