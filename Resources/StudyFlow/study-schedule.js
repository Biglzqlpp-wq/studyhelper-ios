// Windows 和 iOS 共用。只接收当前账号的学习记录；不读网络、存储、身份信息或系统时间。
(function(root){
'use strict';
const clamp=(x,a,b)=>Math.min(b,Math.max(a,x));
const int=(x,d=0)=>Number.isFinite(+x)?Math.round(+x):d;
const subjects=['语文','数学','英语','物理','化学','地理','历史','政治','生物'];
const subject=name=>subjects.find(s=>String(name).includes(s))||'其他';
const paper=name=>/整卷|套卷|完整试卷|全真模拟|限时卷|模拟考|模拟卷/.test(name);
function minutes(s){
 if(typeof s==='number')return s>=0&&s<1440?Math.floor(s):null;
 const m=/^([01]?\d|2[0-3]):([0-5]\d)$/.exec(s||'');
 return m?Number(m[1])*60+Number(m[2]):null;
}
// Ranges are local wall-clock minutes. Dates, not the device's current zone, choose the routine.
function parseSlots(text){
 const raw=String(text||'').trim();
 if(!raw)return null;
 if(/^(休息|无|不排|off)$/i.test(raw))return [];
 const pieces=raw.replace(/：/g,':').split(/[,，;；、\n]+/);
 if(pieces.length>6)throw Error('一天最多填写 6 个时段。');
 const slots=pieces.map(line=>{
  const pair=line.trim().split(/\s*[-–—~～至]\s*/);
  const a=minutes(pair[0]),b=pair[1]==='24:00'?1440:minutes(pair[1]);
  if(pair.length!==2||a==null||b==null||a>=b)throw Error('时段示例 09:00-11:00，14:00-16:00。全天不排可填“休息”。');
  return [a,b];
 }).sort((a,b)=>a[0]-b[0]);
 for(let i=1;i<slots.length;i++)if(slots[i][0]<slots[i-1][1])throw Error('同一天的可用时间有重叠。');
 return slots;
}
const slotClock=n=>String(Math.floor(n/60)).padStart(2,'0')+':'+String(n%60).padStart(2,'0');
function dayWindow({date,options,now=0,limit=1440,blocks=[]}){
 const weekday=new Date(date+'T00:00:00Z').getUTCDay(),o=options||{};
 if(!Number.isFinite(weekday))throw Error('请选择正确的日期。');
 const separate=!!o.separateSchool,school=separate&&weekday!==0&&weekday!==6;
 const sat=parseSlots(o.saturday),sun=parseSlots(o.sunday),special=parseSlots(o.special);
 if(o.specialDate&&(!/^\d{4}-\d\d-\d\d$/.test(o.specialDate)||!Number.isFinite(Date.parse(o.specialDate))||
   new Date(o.specialDate+'T00:00:00Z').toISOString().slice(0,10)!==o.specialDate))throw Error('请用 YYYY-MM-DD 填写有效的临时日期。');
 const override=!!o.specialDate&&o.specialDate===date;
 if(o.specialDate&&!special)throw Error('请填写临时安排，或清除临时日期。');
 if(!o.specialDate&&special)throw Error('请选择临时安排的日期。');
 const useOverride=override?special:!separate?null:weekday===6?sat:weekday===0?sun:null;
 const normal=school?[o.schoolStart,o.schoolEnd]:[o.start,o.end];
 let ranges=useOverride??(options?[normal]:[[0,1440]]);
 if(!ranges.every(([a,b])=>Number.isInteger(a)&&Number.isInteger(b)&&a>=0&&a<b&&b<=1440))throw Error('请核对作息的开始和收工时间。');
 const start=clamp(int(now),0,1440),empty=ranges.length===0;
 const occupied=blocks.filter(b=>Array.isArray(b)&&b.length===2&&b.every(Number.isFinite)&&b[0]<b[1]).sort((a,b)=>a[0]-b[0]);
 const open=[];
 for(const [a,b] of ranges){
  let x=Math.max(a,start);
  for(const [u,v] of occupied){
   if(x>=b||u>=b)break;
   if(v<=x)continue;
   if(u>x)open.push([x,u]);
   x=Math.max(x,v);
  }
  if(x<b)open.push([x,b]);
 }
 // Apply the user's free-time limit across the open intervals, not across classes or lunch.
 let left=clamp(int(limit),0,1440);
 const slots=[];
 for(const [a,b] of open){
  const n=Math.min(left,b-a);if(n<=0)break;
  slots.push([a,a+n]);left-=n;
 }
 let reserve=clamp(int(o.reserve),0,120);
 for(let i=slots.length-1;reserve>0&&i>=0;i--){
  const [a,b]=slots[i],cut=Math.min(reserve,b-a);
  slots[i][1]-=cut;reserve-=cut;
  if(a===slots[i][1])slots.pop();
 }
 const busy=slots.slice(1).map(([a],i)=>[slots[i][1],a]);
 const total=slots.reduce((n,[a,b])=>n+b-a,0),first=slots[0];
 return {date,start:first?.[0]??start,end:slots[slots.length-1]?.[1]??start,busy,slots,empty,total,
  live:first?.[0]===start?first[1]-start:0,next:first?.[0]??-1,weekend:weekday===0||weekday===6,
  sunday:weekday===0,override,reserve:0};
}
function currentWindow(input){
 const blocks=(input.tasks||[]).filter(t=>t.fixed&&!t.completed&&t.status!=='running'&&minutes(t.time)!=null)
  .map(t=>[minutes(t.time),minutes(t.time)+Math.max(1,int(t.plan,1))]);
 return dayWindow({date:input.today,now:input.start,options:input.routine,blocks});
}
function phaseLoad(rows){
 const load={},blocks={};
 for(const t of rows||[]){
  if(!t.date||t.completed)continue;
  let used=clamp(int(t.used),0,525600);
  if(t.segments?.length){
   for(const s of t.segments){
    const n=Math.max(0,int(s.end)-int(s.start)),done=Math.min(n,used);
    used-=done;if(done<n)(blocks[s.date]??=[]).push([int(s.start)+done,int(s.end)]);
   }
   continue;
  }
  const at=minutes(t.time),remaining=Math.max(0,int(t.plan,25)-used);
  if(t.fixed&&at!=null)(blocks[t.date]??=[]).push([at,at+Math.max(1,int(t.plan,1))]);
  else load[t.date]=(load[t.date]||0)+remaining;
 }
 return {load,blocks};
}

function similarity(a,b){
 const stem=s=>String(s||'').replace(/[0-9０-９一二三四五六七八九十 \t·（）()【】.，、\-_:/]/g,'');
 return stem(a).length>=3&&stem(a)===stem(b);
}
// 先对“实际 / 原估”做有界、按相似性与新近程度加权的分位数估计。少量样本向原估时收缩。
function estimate(task,history){
 const rows=[],book=task.subject||subject(task.name);
 for(const h of history.slice(0,180)){
  if(!h||h.complete!==true||+h.age>56||+h.age<0||!(h.actual>=2&&h.actual<=480))continue;
  const priorGroup=h.group!=null;
  if(priorGroup&&(h.group!==family(task)||book!==h.subject||book==='其他'))continue;
  const same=priorGroup?!!h.slotIndex&&h.slotIndex===slotOf(task.slot):similarity(task.name,h.name);
  if(!same&&(book==='其他'||book!==(h.subject||subject(h.name))||paper(task.name)!==paper(h.name)))continue;
  const weight=(same?4:(task.type&&task.type===h.type?2:1))*(h.age<=7?4:h.age<=21?2:1);
  const ratio=h.plan>=2&&h.plan<=480?clamp(h.actual/h.plan,.55,2.1):0;
  rows.push({weight,ratio,actual:h.actual,same});
 }
 function q(data,field,p){
  let k=data.reduce((a,x)=>a+x.weight,0)*p;
  for(const r of data.slice().sort((a,b)=>a[field]-b[field])){
   k-=r.weight;if(k<=0)return r[field];
  }
  return 0;
 }
 const provided=+task.plan>0&&+task.plan<=1440?int(task.plan):0;
 const exact=rows.filter(r=>r.same);
 const prior=provided||(exact.length>=2?q(exact,'actual',.6):paper(task.name)?0:20);
 const fit=rows.filter(r=>r.ratio);
 const count=provided?fit.length:exact.length;
 const strength=Math.min(count/(count+4),.85);
 const factor=provided&&count>=2?1+strength*(q(fit,'ratio',.55)-1):1;
 const spread=provided&&count>=3?q(fit,'ratio',.8)-q(fit,'ratio',.3):0;
 const expected=Math.round(prior*factor);
 const risk=Math.round(prior*Math.min(.2,spread*.4)*strength);
 const total=Math.max(paper(task.name)?provided:0,expected+risk);
 return {total,expected,risk,samples:count,known:!!provided||exact.length>=2};
}
function plan(input){
 const asked=clamp(int(input.budget),0,480);
 const context=input.routine&&input.today?currentWindow(input):null;
 const budget=context?Math.min(asked,context.live):asked;
 const start=clamp(int(input.start),0,1439);
 const light=input.energy==='low',fresh=input.energy==='high';
 const breakMin=clamp(int(input.rest,5),1,20),maxFocus=light?20:fresh?48:35;
 const wrap=budget<12?0:Math.min(budget-5,clamp(int(input.wrap,3),0,15));
 const cap=budget-wrap;
 const history=input.habits?learned(input).history:(Array.isArray(input.history)?input.history:[]);
 const seen=new Set(),tasks=[],deferred=[];
 const blocked=(t,why)=>deferred.push({id:t.id,name:t.name,why});
 for(const raw of input.tasks||[]){
  if(!raw||!raw.id||!raw.name||raw.completed||seen.has(raw.id)||/^(done|stopped|已完成|已终止)$/.test(raw.status))continue;
  seen.add(raw.id);
  const t=Object.assign({},raw,{id:String(raw.id),name:String(raw.name),subject:raw.subject||subject(raw.name)});
  t.kind=t.kind||'task';
  t.whole=paper(t.name)||!!t.whole;
  t.required=!!t.required||/必交|必做|明天交|明早交|今晚交|明天检查/.test(t.name)||/^(作业|学校|校内|必做|考试)$/.test(t.type);
  t.paused=t.status==='paused'||!!t.paused;
  t.running=t.status==='running'||!!t.running;
  t.used=clamp(int(t.used),0,1440);
  t.est=estimate(t,t.kind==='task'?history:[]);
  t.slot=minutes(t.time);
  t.fixedStart=t.fixed?t.slot:null;
  t.after=Math.max(0,(minutes(t.earliest)||0)-start,(t.fixedStart||0)-start);
  t.due=t.due==null?null:int(t.due);
  t.deadline=t.due!=null&&(t.due<=start+budget||t.due<=1440);
  t.must=!!(t.locked||t.fixed||t.pinned||t.running);
  const pending=clamp(int(t.pending),0,480);
  const left=Math.max(0,t.est.total-t.used);
  t.over=!left&&t.est.known&&t.used>0;
  t.need=pending||left||(t.over?5:t.whole?0:light?8:15);
  t.need=Math.max(1,t.need);
  t.strict=!!pending||t.whole;
  if(!t.running){
   if(t.whole&&!pending&&!t.est.known){blocked(t,'整卷需要先填预计时长');continue}
   if(t.whole&&t.over&&!pending){blocked(t,'整卷已到预计时间，先核对交卷或补时');continue}
   if(t.after>=cap){blocked(t,'开始时间在本次自习之后');continue}
   if(t.strict&&t.need>cap-t.after){blocked(t,(pending?'上轮还剩 ':'整卷需连续 ')+t.need+' 分钟');continue}
   if(t.need>180&&t.strict){blocked(t,'连续计时超过 180 分钟，请单独安排');continue}
  }
  const urgency=t.deadline?12:t.due!=null&&t.due<=2880?6:0;
  const friction=light&&t.need>25&&!t.required?-3:0;
  t.rate=10+clamp(int(t.boost),0,2)+urgency+(t.required?8:0)+(t.paused?4:0)+clamp(int(t.dueReviews),0,4)+
    clamp(int(t.stuck),0,3)+(t.slot!=null&&t.slot<=start?2:0)+friction;
  t.rank=(t.running?1e7:0)+(t.pinned?1e6:0)+(t.must?1e5:0)+(t.deadline?10000:0)+t.rate*100;
  tasks.push(t);
 }
 tasks.sort((a,b)=>b.rank-a.rank||(a.slot==null?1440:a.slot)-(b.slot==null?1440:b.slot)||
   (a.id<b.id?-1:a.id>b.id?1:0));
 for(const t of tasks.splice(24))blocked(t,'优先处理前 24 项，结束后可重排');
 const initial={time:0,score:0,mask:0,work:clamp(int(input.continuous),0,240),last:'',items:[]};
 let beam=[initial],best=initial;
 // 每一步比较多条可执行路径。时间窗、整卷连续性和已暂停的轮次先做硬校验，再比较收益。
 const compare=(a,b)=>b.score-a.score||a.time-b.time||a.mask-b.mask;
 const addRest=(list,time,len)=>list.push({kind:'break',id:'',subject:'',name:'离座休息',offset:time,minutes:len,why:'休息不计入学习时间'});
 function expand(s,t,index,out){
  const bit=1<<index;
  if((s.mask&bit)!==0)return;
  if(t.running&&s.items.length)return;
  if(!s.items.length&&!t.running&&tasks[0].running)return;
  if(!s.items.length&&!t.pinned&&!t.running&&tasks[0].pinned&&tasks[0].after===0)return;
  let time=s.time,work=s.work,added=[];
  const switched=s.last&&s.last!==t.subject;
  if(!t.running&&work>0&&(work>=maxFocus||t.strict&&work+t.need>maxFocus||work>=maxFocus-5&&t.need>maxFocus-work)){
   addRest(added,time,breakMin);time+=breakMin;work=0;
  }
  if(!t.running&&time<t.after){
   added.push({kind:'wait',id:'',name:'等待固定时段',subject:'',offset:time,minutes:t.after-time,why:'按计划开始，可先处理其他事'});
   if(t.after-time>=breakMin)work=0;
   time=t.after;
  }
  if(!t.running&&t.fixedStart!=null&&t.fixedStart>=start&&start+time!==t.fixedStart)return;
  const room=cap-time;
  if(room<=0||!t.running&&t.strict&&t.need>room)return;
  const initialTime=time;
  const minWork=Math.min(t.need,t.floor||light||t.kind!=='task'?3:5);
  let worked=0,blockCount=0;
  while(time<cap&&worked<t.need){
   const left=t.need-worked;
   const n=Math.min(cap-time,left,t.strict?180:maxFocus-work);
   if(n<=0||n<Math.min(left,minWork)&&!t.running)break;
   const total=worked+n,finished=total===t.need;
   const reasons=[];
   if(t.running)reasons.push('正在计时');
   else if(t.pinned)reasons.push('手动优先');
   else if(t.fixedStart!=null)reasons.push('固定时间');
   else if(t.locked)reasons.push('已锁定');
   else if(t.deadline)reasons.push(t.due<=start?'已经到期':'今天到期');
   else if(t.required)reasons.push('必交或校内');
   if(t.paused&&worked===0)reasons.push('接上次断点');
   if(t.whole)reasons.push('整卷连续完成');
   if(t.over)reasons.push('已超原估时，先收尾');
   if(!t.est.known&&t.kind==='task')reasons.push('未填时长，先试做');
   if(t.stuck>0)reasons.push('近期卡住 '+int(t.stuck)+' 题');
   if(t.dueReviews>0)reasons.push('待复习 '+int(t.dueReviews)+' 题');
   if(t.est.samples>=2&&t.kind==='task')reasons.push('参考 '+t.est.samples+' 条用时');
   if(!finished&&t.floor)reasons.push('先做 '+String(t.floor).slice(0,40));
   if(light)reasons.push('低精力短段');
   if(!reasons.length)reasons.push(finished?'这段时间能做完':'按剩余时间拆分');
   const item={id:t.id,kind:t.kind,name:t.name,subject:t.subject,minutes:n,offset:time,
    why:reasons.slice(0,4).join(' · '),estimated:t.est.total,samples:t.est.samples,uncertainty:t.est.risk,
    partial:!finished,left:t.need-total};
   added.push(item);time+=n;work+=n;worked=total;blockCount++;
   const deadlineCost=t.due!=null&&t.due>start?Math.max(0,start+time-t.due)*8:0;
   const priority=(t.must?20000:0)+(t.running||t.pinned?50000:0)+(t.deadline?900:0);
   const handoff=(switched?18:0)+(s.last===t.subject&&s.work>maxFocus*.75?18:0);
   const effective=Math.floor(t.rate*worked*(1-.20*initialTime/Math.max(1,cap)));
   const finishValue=finished?(t.required?85:42):t.floor?10:-36;
   const fatigue=t.whole&&!t.deadline&&light?Math.min(350,worked*4):0;
   const drift=Math.floor((t.rate+(t.must?26:0))*initialTime*.14);
   const score=s.score+priority+effective+finishValue-handoff-deadlineCost-fatigue-drift-(time-s.time-worked);
   const state={time,score,mask:s.mask|bit,work,last:t.subject,items:s.items.concat(added)};
   if(compare(state,best)<0)best=state;
   if(time+2<cap)out.push(state);
   if(t.strict||finished||time+breakMin>=cap||blockCount>=12)break;
   addRest(added,time,breakMin);time+=breakMin;work=0;
  }
 }
 if(budget>0&&input.energy!=='rest'){
  for(let depth=0;depth<Math.min(12,tasks.length)&&beam.length;depth++){
   const options=[];
   for(const s of beam)for(let i=0;i<tasks.length;i++)expand(s,tasks[i],i,options);
   options.sort(compare);
   beam=[];const unique=new Set();
   for(const s of options){
    const key=s.mask+':'+s.time+':'+s.work+':'+s.last;
    if(unique.has(key))continue;
    unique.add(key);beam.push(s);
    if(beam.length===32)break;
   }
  }
 }
 const items=best.items;
 const count=items.filter(x=>!!x.id).reduce((n,x)=>n+x.minutes,0);
 for(const [i,t] of tasks.entries()){
  if(!(best.mask&(1<<i)))blocked(t,input.energy==='rest'?'已选择休息':t.fixed?'固定时间冲突':'留待下一段时间');
  else{
   const remaining=t.need-items.reduce((n,x)=>n+(x.id===t.id?x.minutes:0),0);
   if(remaining>0)blocked(t,'本次只安排一部分，还余 '+remaining+' 分钟');
  }
 }
 if(wrap&&count)items.push({kind:'wrap',id:'',subject:'',name:'收好资料，记下断点',offset:best.time,minutes:wrap,why:'核对完成项和明天要带的资料'});
 const total=best.time+(count?wrap:0);
 return {items,deferred,study:count,total,free:budget-total,budget};
}
// 同科同组的有效用时才参与复做对比。未打点、跳过或卡住的题不当成答对样本。
function pace(input){
 const now=clamp(int(input.current),0,86400),goal=clamp(int(input.goal,90),10,7200);
 const splits=input.splits||[],left=Math.max(1,int(input.count)-splits.length);
 const spent=splits.reduce((n,s)=>n+Math.max(0,int(s.seconds)),0);
 const prior=(input.previous||[]).filter(s=>s.mark==='ok'&&!s.assisted&&s.seconds>=5&&s.seconds<=goal*4).slice(0,60);
 const ok=splits.filter(s=>s.mark==='ok'&&!s.assisted&&s.seconds>=5&&s.seconds<=goal*4);
 const values=ok.concat(prior).map(s=>s.seconds).sort((a,b)=>a-b);
 const median=values.length?values[Math.floor(values.length/2)]:goal;
 const normal=Math.round((Math.min(12,values.length)*median+goal*4)/(Math.min(12,values.length)+4));
 const target=goal*int(input.count);
 const fair=Math.floor(Math.max(0,target-spent)/left);
 const next=clamp(fair,Math.ceil(goal*.55),Math.ceil(goal*1.35));
 const over=now>=goal;
 const stalled=now>=Math.max(goal+15,Math.round(normal*1.45));
 const eta=spent+Math.max(normal,now)+(left-1)*normal;
 const slow=splits.filter(s=>s.mark!=='ok'||s.seconds>goal).slice().sort((a,b)=>
  Number(a.mark==='ok')-Number(b.mark==='ok')||b.seconds-a.seconds||a.number-b.number);
 const hint=stalled?'记下卡点，先过下一题':over?'已到单题目标，可标记后再做':
  fair<goal*.75?'时间偏紧，优先拿有把握的分':ok.length>=3?'照目前节奏继续':'用打点记录每题用时';
 return {normal,over,stalled,next,eta,spent,remaining:target-spent-now,slow:slow.map(x=>x.number),hint};
}
// 两端只交换数值特征。年月日索引、任务指纹、科目、场景、时段、原估、实耗、作答、需复做。
// 指纹只负责同一计划去重，不作为安全凭据，传输沿用本人的加密库。
const habitSubjects=['其他',...subjects];
function habitKey(key){
 let x=17389,y=7151;
 for(const ch of String(key).normalize('NFKC')){
  const c=ch.codePointAt(0);x=(Math.imul(x,31)+c)>>>0;y=(Math.imul(y,131)+c)>>>0;
 }
 return (x&0xfffff)*4294967296+y;
}
function slotOf(s){
 const tag=String(s||'');
 if(/早|上午|晨读/.test(tag))return 1;
 if(/午|下午|中午/.test(tag))return 2;
 if(/晚|夜/.test(tag))return 3;
 return 0;
}
function dayID(s){
 if(typeof s!=='string'||!/^\d{4}-\d\d-\d\d$/.test(s))return NaN;
 const d=Date.parse(s+'T00:00:00Z');
 return Number.isFinite(d)&&new Date(d).toISOString().slice(0,10)===s?d/86400000:NaN;
}
function family(task){
 return paper(task.name)||task.whole?2:/复习|复做|重做|订正|错题|背诵/.test(task.name)?1:0;
}
function habitRows({today,history=[],drills=[],pools=[]}){
 const day=dayID(today),map=new Map();
 if(!Number.isFinite(day))throw Error('无法读取今天的日期。');
 function add(r){
  if(!Array.isArray(r)||r.length!==9||!r.every(Number.isSafeInteger))throw Error('学习习惯数据格式异常，已保留本地记录。');
  const [when,key,sub,group,slot,p,a,n,bad]=r;
  if(when<day-55||when>day)return;
  if(key<0||sub<0||sub>=habitSubjects.length||group<0||group>3||slot<0||slot>3||
     p<0||p>1440||a<0||a>480||bad<0||n<bad||n>200||
     (group===3?(!n||p||a):(n||bad||a<2)))throw Error('学习习惯数值异常，已保留本机记录。');
  const id=(group===3?'d':'t')+key;
  const old=map.get(id);
  // 先保留有计划分钟的完整样本，再取能观察到更多有效用时的一端，结果不依赖到达顺序。
  if(!old||Number(!!p)>Number(!!old[5])||(!!p===!!old[5]&&
    (n+a>old[6]+old[7]||n+a===old[6]+old[7]&&r.join(',')>old.join(','))))map.set(id,r);
 }
 for(const pool of pools){
  if(pool?.version!==1||!Array.isArray(pool.rows)||pool.rows.length>360)throw Error('学习习惯版本不一致，请更新另一端。');
  for(const row of pool.rows)add(row);
 }
 for(const h of history){
  if(!h.complete||h.interrupted||!h.name||!(h.actual>=2&&h.actual<=480)||!Number.isInteger(h.age)||h.age<0||h.age>55)continue;
  const planned=dayID(h.day),when=Number.isFinite(planned)&&planned<=day?planned:day-h.age;
  const slot=slotOf(h.slot);
  const key=habitKey([when,h.slot||'',h.name].join('|'));
  add([when,key,Math.max(0,habitSubjects.indexOf(subject(h.name))),family(h),slot,
   clamp(int(h.plan),0,1440),int(h.actual),0,0]);
 }
 for(const d of drills){
  const when=dayID(d.day);
  if(!d.id||!Number.isInteger(when)||!(d.n>=1&&d.n<=200&&d.bad>=0&&d.bad<=d.n))continue;
  add([when,habitKey(d.id),Math.max(0,habitSubjects.indexOf(d.subject)),3,0,0,0,int(d.n),int(d.bad)]);
 }
 return {version:1,rows:[...map.values()].sort((a,b)=>b[0]-a[0]||a[1]-b[1]||a[3]-b[3]).slice(0,360)};
}
function learned(input){
 const now=dayID(input.today);
 if(!Number.isFinite(now)||!input.habits)return {history:input.history||[],signals:{}};
 const {rows}=habitRows({today:input.today,pools:[input.habits]});
 const history=[],signals={};
 for(const [day,key,i,k,slot,plan,actual,n,bad] of rows){
  const book=habitSubjects[i],age=now-day;
  if(k!==3){
   history.push({name:k===2?'整卷':'',subject:book,slotIndex:slot,group:k,plan,actual,age,complete:true});
  }else if(age<=13&&i>0){
   const s=signals[book]||(signals[book]={n:0,bad:0,attempts:0});s.attempts+=n;
   const w=age<4?3:age<8?2:1;
   s.n+=w*n;s.bad+=w*bad;
  }
 }
 return {history,signals};
}
// 首步建议用与整段自习相同的约束。先收窄到最近固定安排，然后比较此刻就能开始的选项。
function guide(input){
 const start=clamp(int(input.start),0,1439),configured=clamp(int(input.budget),0,480);
 const tasks=(input.tasks||[]).filter(t=>t.id&&t.name&&!t.completed&&!/^(done|stopped|已完成|已终止)$/.test(t.status));
 const excluded=new Set(input.exclude||[]);
 const result=(kind,name,why,minutes=0,id='')=>({kind,name,why,minutes,id,subject:''});
 const running=tasks.find(t=>t.status==='running'||t.running);
 if(running)return {...result('active',running.name,'这项还在计时，先回到当前任务。',0,running.id),subject:running.subject||subject(running.name)};
 if(input.energy==='rest')return result('rest','留出休息时间','今天选择了休息，不追加练习。');
 const fixed=tasks.filter(t=>t.fixed&&minutes(t.time)!=null).sort((a,b)=>minutes(a.time)-minutes(b.time));
 const current=fixed.find(t=>minutes(t.time)<=start&&start<minutes(t.time)+Math.max(1,int(t.plan,1)));
 const next=fixed.find(t=>minutes(t.time)>start);
 const window=input.today?currentWindow({...input,tasks}):null;
 if(current)return result('plan',current.name,'正在固定安排中，不再叠加计时。'+(window?.next>start?'下一段空档从 '+slotClock(window.next)+' 开始。':''));
 const cap=Math.min(configured,window?window.live:1440-start,next?minutes(next.time)-start:1440);
 if(!cap){
  if(!configured)return result('plan','今天不再加任务','可用时间为零，保留原计划。');
  if(window?.next>start)return result('plan',slotClock(window.next)+' 再开始','这段时间已留给上课或休息。下一段有 '+(window.slots[0][1]-window.next)+' 分钟，先准备纸笔。');
  if(window?.sunday)return result('plan','收好返校材料','今天不再开计时。把要交的作业、订正页和明天的纸质练习放进书包。');
  return result('plan',window?.empty?'按安排休息':'今天到这里','已过可用时段或只剩预留时间，先记下断点。');
 }
 const edge=next&&minutes(next.time)-start===cap?'距「'+next.name+'」还有 '+cap+' 分钟。':
    window?.weekend&&input.routine?(window.override?'临时安排':'周末')+' · 本段还可用 '+window.live+' 分钟。':'';
 const ready=tasks.filter(t=>!excluded.has(t.id)&&(!t.fixed||minutes(t.time)==null));
 const prepared=learned(input);
 const pool=ready.map(t=>{
  const signal=prepared.signals[t.subject||subject(t.name)];
  const weak=signal&&signal.attempts>=6&&signal.bad/(signal.n+9)>=.26;
  return {...t,pinned:t.id===current?.id||!!t.pinned,boost:weak?2:0,stuck:signal?0:t.stuck};
 });
 const demand=pool.some(t=>t.required||t.locked||t.due!=null&&t.due<=1440||t.id===current?.id);
 const recent=clamp(int(input.continuous),0,480);
 if(!current&&recent>=(input.energy==='low'?25:50)&&cap>=5&&!excluded.has('$rest')){
  return result('rest','起来走动 5 分钟','已连续学习 '+recent+' 分钟。休息后再按剩余时间安排。',5,'$rest');
 }
 const choices=plan({...input,history:prepared.history,habits:null,wrap:0,continuous:0,
   tasks:pool,budget:cap});
 const step=choices.items.find(x=>x.id&&x.offset===0);
 if(step){
  const raw=pool.find(t=>t.id===step.id);
  if(step.kind==='task'&&!raw.whole&&!paper(raw.name)&&!raw.pending&&!raw.fixed){
   const limit=input.energy==='low'?Math.min(8,cap):Math.min(cap,45);
   if(step.minutes>limit){step.minutes=limit;step.partial=true}
  }
  const why=[edge,step.why.split(' · ').filter(x=>!x.startsWith('参考 ')).join(' · '),raw.boost?'近两周这科有反复卡题。':'',
    step.kind==='task'&&step.samples<2?(+raw.plan?'历史不足，先按计划估时。':''):'',
    step.kind==='task'&&step.samples>=2?'相似记录 '+step.samples+' 条，预计共 '+step.estimated+' 分钟。':'',
    step.partial?'本轮只做一段，结束时保留断点。':''].filter(Boolean);
  return {...step,why:why.join(' ')};
 }
 const block=choices.deferred.find(d=>/连续|上轮还剩|整卷|预计/.test(d.why));
 if(block&&window?.slots.length>1){
  const raw=tasks.find(t=>t.id===block.id),need=raw?.pending||Math.max(0,int(raw?.plan)-int(raw?.used));
  const later=window.slots.find(([a,b])=>a>start&&need>0&&b-a>=need);
  if(later)return result('plan',slotClock(later[0])+' 做「'+block.name+'」','当前连续时间不够。下段可用 '+(later[1]-later[0])+' 分钟，整卷不拆开。');
 }
 if(excluded.size&&tasks.some(t=>excluded.has(t.id)))return result('again','已看完本轮可选项',edge+'可恢复原建议，或调整可用时间。');
 if(next&&cap<5)return result('plan','准备下一项',edge+'现在不新开计时。');
 if(block)return result('plan','留出连续时间',edge+'「'+block.name+'」'+block.why+'，本轮不拆开。');
 if(tasks.length)return result('plan','核对下一个时段',edge+(demand?'有受时间限制的任务。':'此刻没有能直接开始的任务。'));
 if(input.done>0)return result('week','今天的任务已收尾','已完成 '+int(input.done)+' 项。看看本周卡题和下一次复练。');
 return result('add','先收一件待办','今天还没有计划，记下要交的作业和预计用时。');
}

// Local dates count whole school days. No timezone offset or system clock in scheduling.
function phases(input) {
 const {start,due,minutes,daily}=input, day=86400000;
 const {load,blocks}=input.existing?phaseLoad(input.existing):{load:input.load||{},blocks:{}};
 function parse(s) {
  if(!/^\d{4}-\d\d-\d\d$/.test(s))throw Error('请选择起止日期。');
  const ms=Date.parse(s+'T00:00:00Z');
  if(!Number.isFinite(ms)||new Date(ms).toISOString().slice(0,10)!==s)throw Error('日期无效。');
  return ms;
 }
 const a=parse(start),b=parse(due),days=1+(b-a)/day;
 if(days<1||days>366)throw Error('截止日不能早于开始日，最多安排 366 天。');
 if(!Number.isInteger(minutes)||minutes<2||!Number.isInteger(daily)||daily<5||daily>240)throw Error('请填写总分钟和每天可用的 5 到 240 分钟。');
 let free=0;
 const calendar=Array.from({length:days},(_,i)=>{
  const date=new Date(a+i*day).toISOString().slice(0,10);
   const now=date===input.today?int(input.now):0;
   const win=dayWindow({date,now,options:input.routine,blocks:blocks[date]||[]});
   const maxDaily=input.routine&&input.routine.later!=null&&date!==input.today?Math.min(daily,input.routine.later):daily;
   let skip=Math.max(0,Math.ceil(+load[date]||0));
   const capacity=input.today&&date<input.today?0:clamp(Math.min(maxDaily,win.total)-skip,0,daily);
   const ranges=win.slots.map(([a,b])=>{const used=Math.min(b-a,skip);skip-=used;return [a+used,b]}).filter(([a,b])=>b>a);
   free+=capacity;
   return {date,capacity,ranges,minutes:0};
 });
 const slots=calendar.filter(x=>x.capacity);
 if(input.perDay){
  const n=minutes/input.perDay;
  if(!Number.isInteger(input.perDay)||input.perDay<1||!Number.isInteger(n)||n>days)
   throw Error('按每天 '+input.perDay+' 分钟需连续 '+Math.ceil(n)+' 天，请核对起止日期。');
  for(const slot of calendar.slice(0,n)){
   if(slot.capacity<input.perDay)throw Error(slot.date.slice(5)+' 只能排 '+slot.capacity+' 分钟，未满每天 '+input.perDay+' 分钟。请调整起始日或当天安排。');
   slot.minutes=input.perDay;
  }
 }else{
  if(minutes>free)throw Error('已扣除待办，能排 '+free+' 分钟，还差 '+(minutes-free)+' 分钟。延后截止或调高每天可用时间。');
  // Prefer a few spaced sessions over a daily scatter of very short tasks. Avoid the deadline when slack permits.
  const needed=Math.ceil(minutes/Math.min(daily,35));
  const target=Math.min(slots.length,Math.max(needed,minutes>=20?2:1));
  const cutoff=slots.length>target && slots.slice(0,-1).reduce((n,s)=>n+s.capacity,0)>=minutes?slots.length-1:slots.length;
  const pool=slots.slice(0,cutoff);
  const picked=[];
  for(let i=0;i<target;i++){
   const l=Math.floor(i*cutoff/target),r=Math.floor((i+1)*cutoff/target);
   const best=pool.slice(l,r).sort((x,y)=>Math.min(y.capacity,Math.ceil(minutes/target))-Math.min(x.capacity,Math.ceil(minutes/target)))[0];
   picked.push(best);
  }
  let total=picked.reduce((n,x)=>n+x.capacity,0);
  for(const s of pool.filter(x=>!picked.includes(x)).sort((x,y)=>y.capacity-x.capacity)){
   if(total>=minutes)break;
   total+=s.capacity;picked.push(s);
  }
  let remaining=minutes;
  picked.sort((x,y)=>x.capacity-y.capacity).forEach((s,i)=>{
   s.minutes=Math.min(s.capacity,Math.ceil(remaining/(picked.length-i)));remaining-=s.minutes;
  });
 }
 const parts=[];
 for(const s of slots){
  let left=s.minutes;
   for(const [a,b] of s.ranges){
    let amount=Math.min(left,b-a),at=a;
    while(amount>0) {
     const n=Math.ceil(amount/Math.ceil(amount/45));
     parts.push({date:s.date,minutes:n,...(input.routine?{time:slotClock(at)}:{})});
     at+=n;amount-=n;left-=n;
    }
    if(left===0)break;
   }
   if(left)throw Error('连续时段不足，请核对作息。');
 }
 if(parts.length>120)throw Error('一次最多 120 段，请先安排最近的里程碑。');
 return parts.map((p,i)=>({...p,label:(i+1)+'/'+parts.length+' · '+(parts.length===1?'完成':i===0?'起步':i===parts.length-1?'验收':'推进')}));
}


function quizNumbers({input,maxNo}){
 const raw=String(input||'').normalize('NFKC').trim();
 if(raw.length>1200||!Number.isInteger(maxNo)||maxNo<1||maxNo>500)return {nos:[],invalid:!!raw};
 const parts=raw.replace(/(\d)\s*[-~到至—–]\s*(?=\d)/g,'$1-').split(/[\s，,、;；]+/).filter(Boolean);
 const picked=new Set();
 for(const part of parts){
   const m=/^(\d{1,3})(?:-(\d{1,3}))?$/.exec(part);
   if(!m)return {nos:[],invalid:true};
   const a=+m[1],b=Number(m[2]||m[1]);
   if(!a||!b||Math.max(a,b)>maxNo)return {nos:[],invalid:true};
   for(let n=Math.min(a,b);n<=Math.max(a,b);n++)picked.add(n);
 }
 return {nos:[...picked].sort((a,b)=>a-b),invalid:!!raw&&!picked.size};
}
function reviewTime({date,routine,tasks=[]}){
 const weekday=new Date(date+'T00:00:00Z').getUTCDay(),weekend=weekday===0||weekday===6;
 const options=routine||{},occupied=[];
 for(const t of tasks){
  if(t.date===date){
   const n=minutes(t.time);
   if(n!=null)occupied.push([n,n+clamp(int(t.minutes)||25,1,1440)]);
  }
  for(const part of (t.segments||[]))if(part.date===date)occupied.push([part.start,part.end]);
 }
 const special=options.specialDate===date&&!!options.special;
 const weekendSlots=options.separateSchool&&weekend&&(weekday===0?options.sunday:options.saturday);
 const morning=options.start>=0&&options.start<720;
 const defaultOpen=weekend?540:400;
 const prefer=(special||weekendSlots||morning)?options:
    {start:defaultOpen,end:weekend?690:430,reserve:0};
 const free=dayWindow({date,options:prefer,blocks:occupied}).slots;
 const window=free.find(([a,b])=>Math.min(b,720)-Math.max(360,a)>=10);
 return {time:window?slotClock(Math.max(360,window[0])):'',weekend,restricted:!!(special||weekendSlots)};
}

root.SHStudySchedule=Object.freeze({reviewTime,quizNumbers,dayWindow,phaseLoad,phases,plan,estimate,pace,subject,paper,habitRows,guide});
})(typeof globalThis!=='undefined'?globalThis:this);