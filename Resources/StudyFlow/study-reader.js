(function(){'use strict';
// Only text and raster image entries are read. Never render content as markup.
const MB=1024*1024,utf=new TextDecoder('utf-8',{fatal:true});
const safeName=p=>p&&p.length<520&&!/[:\\\0-\x1f]/.test(p)&&!p.startsWith('/')&&!p.split('/').some(s=>s==='..'||s==='.');
function check(cond,msg='文件目录不完整，或格式暂不兼容。'){if(!cond)throw Error(msg)}
function crc32(bytes){let c=-1;for(const x of bytes){c^=x;for(let i=0;i<8;i++)c=(c>>>1)^((c&1)?0xedb88320:0)}return (c^-1)>>>0}
async function archive(file){
 const buf=await file.arrayBuffer(),d=new DataView(buf),n=d.byteLength;
 const u=i=>d.getUint16(i,true),v=i=>d.getUint32(i,true),entries=new Map();
 let e=n-22;
 for(;e>=Math.max(0,n-65557);e--)if(v(e)===0x06054b50&&e+22+u(e+20)===n)break;
 check(e>=Math.max(0,n-65557)&&!v(e+4)&&u(e+8)===u(e+10));
 const count=u(e+10),end=v(e+16);let p=end;
 check(count>0&&count<=3000&&p+v(e+12)===e,'暂不支持超大、分卷或损坏的书。');
 for(let i=0;i<count;i++){
  check(p+46<=e&&v(p)===0x02014b50);
  const len=u(p+28),mode=u(p+10),packed=v(p+20),size=v(p+24),loc=v(p+42),sum=v(p+16);
  check(p+46+len<=e&&len<=1024);
  const name=utf.decode(new Uint8Array(buf,p+46,len));
  check(safeName(name)&&!entries.has(name)&&!(u(p+8)&1),'包含重复、受保护或不安全的条目。');
  if(!name.endsWith('/'))entries.set(name,{mode,packed,size,loc,sum});
  p+=46+len+u(p+30)+u(p+32);
 }
 check(p===e);
 async function read(name,max=4*MB){
   const entry=entries.get(name);check(entry,'书中缺少可读章节。');
   const {mode,packed,size,loc,sum}=entry;
   check(size<=max&&packed<=max+65536&&loc+30<=end&&v(loc)===0x04034b50&&u(loc+8)===mode,'章节过大或目录无效。');
   const start=loc+30+u(loc+26)+u(loc+28);
   check(start+packed<=end&&utf.decode(new Uint8Array(buf,loc+30,u(loc+26)))===name);
   let bytes=new Uint8Array(buf,start,packed);
   if(mode===8){
     check(typeof DecompressionStream==='function','当前系统不支持解压，请使用 TXT 或单页图片。');
     const stream=new Blob([bytes]).stream().pipeThrough(new DecompressionStream('deflate-raw')).getReader();
     let out=new Uint8Array(size),pos=0;
     try{while(true){const {value,done}=await stream.read();if(done)break;check(pos+value.length<=size);out.set(value,pos);pos+=value.length}}
     finally{await stream.cancel().catch(()=>{})}
     check(pos===size);bytes=out;
   }else check(mode===0&&packed===size,'暂不支持该书使用的压缩方式。');
   check(crc32(bytes)===sum,'章节校验失败，请重新选择完整文件。');return bytes;
 }
 return {names:[...entries.keys()],read};
}
function resolvePath(base,href){
 const arr=base.split('/').slice(0,-1);
 for(const part of decodeURIComponent(href.split('#')[0]).split('/')){
   if(part==='..'){check(arr.length>0);arr.pop()}
   else if(part!=='.'){check(part);arr.push(part)}
 }
 const path=arr.join('/');check(safeName(path));return path;
}
const imageTypes={png:'image/png',jpg:'image/jpeg',jpeg:'image/jpeg',webp:'image/webp',gif:'image/gif'};
const imageType=name=>{const ext=name.split('.').pop().toLowerCase();return Object.hasOwn(imageTypes,ext)?imageTypes[ext]:null};
const textOf=buf=>{try{return utf.decode(buf)}catch{return new TextDecoder('gb18030').decode(buf)}};
function xml(buf){
 const s=utf.decode(buf);
 check(!/<!ENTITY|<!DOCTYPE[^>]*(?:SYSTEM|PUBLIC|\[)/i.test(s),'文档包含外部实体，已停止读取。');
 const doc=new DOMParser().parseFromString(s,'application/xml');
 check(!doc.querySelector('parsererror'),'这一章不是标准的 XHTML 文本。');
 return doc;
}
async function openBook(file){
 check(file&&file.size>0&&file.size<=64*MB,'单个文件需在 64 MB 以内，且不能为空。');
 const name=file.name,ext=name.split('.').pop().toLowerCase();
 const page=(type,data)=>({type,data});
 if(imageType(name)||ext==='pdf'){
   const type=ext==='pdf'?'application/pdf':imageType(name);
   if(ext==='pdf')check(new TextDecoder().decode(await file.slice(0,5).arrayBuffer())==='%PDF-','PDF 文件头无效。');
   return {name,count:1,get:async()=>page(ext==='pdf'?'pdf':'img',file.slice(0,file.size,type))};
 }
 if(['txt','md','log'].includes(ext)){
   check(file.size<=6*MB,'纯文本超过 6 MB，请分册打开。');
   const str=textOf(await file.arrayBuffer()).replace(/\r\n?/g,'\n');
   check(str.trim()&&!str.includes('\0'),'没有可识别的文本内容。');
   const pages=[];let start=0;
   while(start<str.length){
     let end=Math.min(str.length,start+2400);
     if(end<str.length){const split=str.lastIndexOf('\n',end);if(split>start+1300)end=split+1;else if(/[\ud800-\udbff]/.test(str[end-1]))end++}
     pages.push(str.slice(start,end));start=end;
   }
   return {name,count:pages.length,get:async i=>page('text',pages[i])};
 }
 check(['cbz','zip','epub'].includes(ext),'可打开 TXT、MD、EPUB、CBZ、图片 ZIP、PDF 和单页图片。');
 const zip=await archive(file);
 if(ext!=='epub'){
   const names=zip.names.filter(x=>imageType(x)&&!x.startsWith('__MACOSX/')).sort(new Intl.Collator('zh-CN',{numeric:true}).compare);
   check(names.length,'压缩包中没有支持的漫画图片。');
   return {name,count:names.length,get:async i=>page('img',new Blob([await zip.read(names[i],12*MB)],{type:imageType(names[i])}))};
 }
 const root=xml(await zip.read('META-INF/container.xml',256*1024)).getElementsByTagNameNS('*','rootfile')[0]?.getAttribute('full-path');
 check(safeName(root),'未找到有效的 EPUB 目录。');
 const opf=xml(await zip.read(root,MB)),manifest=new Map(),chapters=[];
 for(const x of opf.getElementsByTagNameNS('*','item')){
   if(x.getAttribute('media-type')==='application/xhtml+xml')manifest.set(x.getAttribute('id'),x.getAttribute('href'));
 }
 for(const x of opf.getElementsByTagNameNS('*','itemref')){
   const href=manifest.get(x.getAttribute('idref'));if(href)chapters.push(resolvePath(root,href));
 }
 check(chapters.length&&chapters.length<=3000,'没有可读取的 EPUB 正文章节。');
 return {name,count:chapters.length,unit:'章',get:async i=>{
   const doc=xml(await zip.read(chapters[i],2*MB)),body=doc.getElementsByTagNameNS('*','body')[0];check(body);
   check(body.getElementsByTagName('*').length<30000,'这一章节结构过大。');
   for(const x of body.querySelectorAll('script,style,iframe,object,svg,form'))x.remove();
   for(const x of body.querySelectorAll('p,div,br,h1,h2,h3,h4,li,tr,blockquote'))x.after(doc.createTextNode('\n'));
   const text=body.textContent.replace(/\n\s*\n+/g,'\n\n').trim();
   return page('text',text||'这一章不含可提取的文字。请切到下一章。')
 }};
}
window.SHReaderCore={archive,openBook,resolvePath};
if(typeof document==='undefined')return;
let root,books=[],slots=[null,null],size=18,serial=0,queue=0,active=0;
const $=id=>document.getElementById('bk'+id);
function dispose(p){
 if(p.blob)URL.revokeObjectURL(p.blob);
 p.blob='';p.stamp=++serial;
}
function clean(){
 queue++;
 for(const p of slots)if(p){dispose(p);p.area.replaceChildren();p.book=null;p.choose.replaceChildren()}
 books=[];hideRight();draw(0,0);$('Link').checked=false;
}
function hideRight(){
 dispose(slots[1]);slots[1].area.replaceChildren();slots[1].book=null;active=0;
 $('Pages').classList.remove('double');$('Pair').setAttribute('aria-pressed','false');
}
function pair(){
 $('Pages').classList.add('double');$('Pair').setAttribute('aria-pressed','true');
 if(!slots[1].book&&books.length)use(1,books.find(b=>b!==slots[0].book)||books[0]);
}
function renderOptions(){
 for(const p of slots){
   p.choose.replaceChildren();
   books.forEach((b,j)=>p.choose.add(new Option((j+1)+'　'+b.name,String(j))));
   p.choose.value=String(books.indexOf(p.book));
 }
}
function use(i,book){const p=slots[i];p.book=book;p.choose.value=String(books.indexOf(book));draw(i,book?.position||0)}
async function draw(i,index){
 const p=slots[i],book=p.book;
 dispose(p);const stamp=p.stamp;
 p.area.replaceChildren();p.area.scrollTop=0;p.area.scrollLeft=0;
 if(!book){p.area.textContent=i?'选择另一份资料。':'打开电子书、讲义或图片合集。';p.page.value='';p.total.textContent='';p.prev.disabled=p.next.disabled=true;return}
 p.at=Math.min(book.count-1,Math.max(0,Math.round(index)||0));book.position=p.at;
 p.page.value=String(p.at+1);p.page.max=book.count;p.total.textContent='/ '+book.count+' '+(book.unit||'页');
 p.prev.disabled=p.at<=0;p.next.disabled=p.at>=book.count-1;
 p.area.textContent='读取中…';
 try{
   const page=await book.get(p.at);if(p.stamp!==stamp)return;
   if(page.type==='text'){
     const x=document.createElement('div');x.className='bk-text';x.textContent=page.data;p.area.replaceChildren(x);
   }else{
     const pic=page.type==='img',x=document.createElement(pic?'img':'iframe');
     x.title=book.name;
     if(pic){x.alt=book.name+' 第 '+(p.at+1)+' 页';x.onerror=()=>{if(p.stamp===stamp)p.area.textContent='无法读取这张图片。'};}
     else{x.setAttribute('referrerpolicy','no-referrer');notice('PDF 由系统预览。若显示空白，请下载后用系统阅读器打开。')}
     p.blob=URL.createObjectURL(page.data);x.src=p.blob;p.area.replaceChildren(x);
   }
 }catch(e){if(p.stamp===stamp)p.area.textContent='这一页未能读取。'+e.message}
}
function flip(i,delta){
 const p=slots[i];if(!p.book)return;
 draw(i,p.at+delta);
 if($('Link').checked&&$('Pages').classList.contains('double')){const o=slots[1-i];if(o.book)draw(1-i,o.at+delta)}
}
function pane(i){
 const box=document.createElement('section');
 box.innerHTML='<div class="bk-strip"><select aria-label="选择文档"></select><button aria-label="移除此文档" title="移除此文档">×</button></div><div class="bk-paper" tabindex="0"></div><div class="bk-strip bk-paging"><button>上一页</button><input aria-label="页码或章号" type="number" min="1"><span></span><button>下一页</button></div>';
 const [remove,prev,next]=box.querySelectorAll('button'),page=box.querySelector('input'),choose=box.querySelector('select');
 const p={box,choose,area:box.querySelector('.bk-paper'),prev,next,page,total:box.querySelector('span'),at:0};
 slots[i]=p;$('Pages').append(box);
 box.onfocusin=box.onpointerdown=()=>active=i;
 choose.onchange=()=>use(i,books[Number(choose.value)]);
 prev.onclick=()=>flip(i,-1);next.onclick=()=>flip(i,1);page.onchange=()=>draw(i,page.valueAsNumber-1);
 remove.onclick=()=>{
   if(!p.book)return;const old=p.book;books=books.filter(b=>b!==old);renderOptions();
   slots.forEach((x,j)=>{if(x.book===old)use(j,books.find(b=>b!==slots[1-j].book)||books[0])});
   if(books.length<2){hideRight();if(!slots[0].book)use(0,books[0])}notice();
 };
 draw(i,0);
}
function notice(message){
 $('Status').textContent=message||(books.length?'打开 '+books.length+' 份 · 关闭阅读窗后释放文件。':'本机只读，不会上传。可打开 TXT、MD、文字 EPUB、CBZ、图片 ZIP、单页图片和 PDF。');
}
async function add(files){
 const ticket=++queue;let msg='',bytes=books.reduce((n,b)=>n+b.bytes,0);
 $('Local').disabled=true;
 try{
  for(const file of files){
    if(books.length>=5||bytes+file.size>96*MB){msg='最多同时打开 5 份，总计不超过 96 MB。';break}
    notice('正在打开 '+file.name);
    try{
      const book=await openBook(file);if(ticket!==queue)return;
      book.bytes=file.size;bytes+=file.size;books.push(book);renderOptions();
      if(books.length===1)use(0,book);
      else if(books.length===2||$('Pages').classList.contains('double')){use(1,book);pair()}
      else use(active,book);

    }catch(e){msg=file.name+' · '+e.message}
  }
 }finally{if(ticket===queue){$('Local').disabled=false;notice(msg)}}
}
function mount(){
 root=document.createElement(window.studyMobile?'main':'dialog');
 root.id='bkRoot';root.className='study-pane';root.setAttribute('aria-label','多开与对照阅读');
 root.innerHTML=`<header><div><small>LIBRARY　/　READ</small><strong>对照阅读</strong></div><button id="bkClose">关闭</button></header>
 <div id="bkTools">
 <button id="bkLocal" class="study-go">打开本地文件</button>
 <input type="file" id="bkFiles" accept=".txt,.md,.log,.pdf,.png,.jpg,.jpeg,.gif,.webp,.cbz,.zip,.epub" multiple hidden>
 <button id="bkPair" aria-pressed="false">对照</button><label><input type="checkbox" id="bkLink">联动翻页</label>
 <button id="bkMinus" aria-label="缩小字号">A−</button><button id="bkPlus" aria-label="放大字号">A+</button>
 <select id="bkFont" aria-label="字体"><option value="serif">宋体</option><option value="sans">黑体</option></select>
 <select id="bkTone" aria-label="纸张"><option value="auto">随主题</option><option value="paper">纸白</option><option value="warm">暖纸</option><option value="dark">夜读</option></select>
 </div><div id="bkStatus" role="status"></div><div id="bkPages"></div>`;
 document.body.append(root);pane(0);pane(1);
 if(window.studyMobile)$('Close').hidden=true;
 else{$('Close').onclick=()=>root.close();root.onclose=clean}
 $('Local').onclick=()=>$('Files').click();
 $('Files').onchange=()=>{const files=Array.from($('Files').files);$('Files').value='';if(files.length)add(files)};
 $('Pair').onclick=()=>{if($('Pages').classList.contains('double'))hideRight();else pair()};
 $('Font').onchange=()=>root.classList.toggle('sans',$('Font').value==='sans');
 $('Tone').onchange=()=>root.dataset.paper=$('Tone').value;
 function change(n){size=Math.max(14,Math.min(32,size+n));root.style.setProperty('--bk-size',size+'px')}
 $('Minus').onclick=()=>change(-2);$('Plus').onclick=()=>change(2);
 root.onkeydown=e=>{if(e.target.matches('select,input')||e.altKey||e.ctrlKey||e.metaKey)return;
  if(['ArrowLeft','ArrowRight'].includes(e.key)){e.preventDefault();flip(active,e.key==='ArrowLeft'?-1:1)}};
}
window.openReader=async file=>{
 if(!root)mount();
 if(!window.studyMobile&&!root.open)root.showModal();
 $('Local').disabled=false;notice();if(file)await add(Array.isArray(file)?file:[file]);
};
if(window.studyMobile==='reader')window.openReader();
})();
