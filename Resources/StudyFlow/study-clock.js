// 动作才写入，显示时按绝对时刻还原。倒计时到点即停，始终由人确认开始下一段。
(function(root){
'use strict';
const maxActive=6*3600000;
const bound=(n,lo,hi,def)=>Number.isInteger(n)?Math.max(lo,Math.min(hi,n)):def;
const label=(x,n=80)=>String(x||'').trim().slice(0,n);
const counted=step=>['work','drill','review','geo'].includes(step.kind);
const current=s=>s.steps[s.index];
function start(c,at,id){
 const mode=c.mode,subject=label(c.subject,20)||'其他',name=label(c.name)||(mode==='drill'?subject+'练习':mode==='evening'?'晚自习':subject+'专注');
 const target=bound(c.target,10,3600,90);
 const numbers=Array.isArray(c.numbers)&&c.numbers.length?Array.from(new Set(c.numbers.filter(n=>Number.isInteger(n)&&n>0&&n<=9999))).slice(0,200):
  Array.from({length:bound(c.count,1,200,10)},(_,i)=>bound(c.first,1,9800,1)+i);
 let steps=[],deadline=0;
 if(mode==='evening'){
  steps=c.steps||[];deadline=at+bound(c.budget,1,480,90)*60000;
 }else if(mode==='drill'){
  steps.push({kind:'drill',subject,name,minutes:0});
 }else if(mode==='free'){
  const rounds=c.style==='rounds'?bound(c.rounds,2,12,4):1;
  for(let k=1;k<=rounds;k++){
   if(k>1)steps.push({kind:'break',name:'离座休息',subject:'',minutes:bound(c.rest,1,30,5)});
   steps.push({kind:'work',subject,name,minutes:c.style==='up'?0:bound(c.minutes,1,180,25)});
  }
 }
 if(!id||!steps.length||mode==='drill'&&!numbers.length)throw Error('请先核对计时内容');
 const questions=mode==='drill'&&Array.isArray(c.questions)?c.questions.slice(0,20):[];
 if(questions.length&&questions.length!==numbers.length)throw Error('题号与题库数量不一致，请重新选题。');
 const s={id,mode,name,subject,steps,index:0,created:at,deadline,phase:'ready',anchor:0,bank:0,extra:0,
  questions,assisted:false,revealed:false,feedback:false,target,numbers:mode==='drill'?numbers:[],splits:[],ranges:[],blocks:[],prior:label(c.prior,90),note:'',ended:0,base:0};
 if(mode!=='evening')begin(s,at);
 return s;
}
function frame(s,at){
 const step=current(s);
 const cap=step.minutes?step.minutes*60000+s.extra:maxActive+s.extra;
 const delta=s.phase==='running'?Math.max(0,(s.deadline?Math.min(s.deadline,at):at)-s.anchor):0;
 const elapsed=Math.min(cap,s.bank+delta);
 const last=s.splits[s.splits.length-1];
 const before=last&&last.index===s.index?last.elapsed:0;
 return {elapsed,cap,due:elapsed>=cap||!!s.deadline&&at>=s.deadline,
  current:Math.max(0,elapsed-before),total:s.blocks.reduce((n,x)=>n+x.ms,0)+(counted(step)||step.kind==='task'?elapsed:0)};
}
function begin(s,at){
 if(s.deadline&&at>=s.deadline)throw Error('已到收尾时间，结束后可再开一段');
 if(s.mode==='drill'&&s.splits.length===s.numbers.length)throw Error('全部题目已打点，可撤销或结束复盘');
 s.anchor=at;s.phase='running';
}
function settle(s,at){
 if(s.phase!=='running')return;
 const f=frame(s,at);
 if(counted(current(s))&&f.elapsed>s.bank){
  const last=s.ranges[s.ranges.length-1];
  const end=s.anchor+f.elapsed-s.bank;
  if(last&&last.end===s.anchor)last.end=end;
  else s.ranges.push({start:s.anchor,end});
 }
 s.bank=f.elapsed;s.anchor=0;s.phase=f.due?'due':'paused';
}
function commit(s){
 const step=current(s);
 if((counted(step)||step.kind==='task')&&s.bank>0){
  s.blocks.push({index:s.index,subject:step.subject||s.subject,name:step.name,kind:step.kind,ms:s.bank});
 }
 s.bank=0;s.extra=0;s.base=0;
}
function act(input){
 const {session:s,at,op}=input,step=current(s);
 if(!step||s.phase==='finished')throw Error('这次计时已经结束');
 const live=s.phase==='running',f=frame(s,at);
 if(op==='sync'){
  if(live&&f.due)settle(s,at);
  return s;
 }
 if(op==='pause'){
  settle(s,at);
 }else if(op==='play'){
  if(step.kind==='task')throw Error('请在任务计时器继续');
  if(s.phase!=='ready'&&s.phase!=='paused')return s;
  s.feedback=false;s.revealed=false;
  begin(s,at);
 }else if(op==='assist'){
  s.assisted=true;
 }else if(op==='reveal'){
  if(!s.questions?.length||s.feedback||!live||f.current<500)throw Error('先独立作答，再对照答案');
  settle(s,at);s.revealed=true;
 }else if(op==='linked'){
  if(step.kind!=='task')throw Error('任务已经切换');
  if(s.phase==='ready')s.base=Math.max(0,input.base||0);
  s.bank=Math.max(s.bank,Math.max(0,(input.elapsed||0)-s.base));s.phase='linked';
 }else if(op==='extend'){
  if(!step.minutes||step.kind==='task'||s.extra>=60*60000)throw Error('本段无法继续加时');
  if(s.phase==='ready')throw Error('先开始这一段');
  settle(s,at);s.extra+=5*60000;begin(s,at);
 }else if(op==='mark'){
  const drill=s.mode==='drill';
  if(!live&&!(s.phase==='paused'&&drill)&&!f.due)throw Error('请先开始计时');
  if(!['drill','work'].includes(step.kind))throw Error('此段不能打点');
  if(f.current<500)throw Error('刚刚已记录，稍后再打点');
  if(drill&&s.splits.length>=s.numbers.length||s.splits.length>=300)throw Error('打点已完成');
  if(s.feedback)throw Error('这一题已经记录');
  const question=s.questions?.[s.splits.length];
  let mark=['stuck','skip','ok','wrong'].includes(input.mark)?input.mark:'ok';
  let choice=label(input.choice,8);
  if(question&&mark!=='stuck'&&mark!=='skip'){
   if(question.type==='single'){
    if(!choice||!question.options.some(x=>x.k===choice))throw Error('请先选择一个答案');
    mark=choice===question.answer?'ok':'wrong';
   }else if(!s.revealed)throw Error('请先核对参考答案');
  }else if(!question&&mark==='wrong')throw Error('没有关联题目');
  const number=drill?s.numbers[s.splits.length]:s.splits.length+1;
  s.splits.push({number,mark,index:s.index,choice,assisted:s.assisted,note:label(input.note,100),elapsed:f.elapsed,seconds:Math.max(1,Math.round(f.current/1000)),at,saved:false});
  if(question){settle(s,at);s.feedback=true;s.revealed=false;s.assisted=false}
  if(drill&&s.splits.length===s.numbers.length){settle(s,at);s.phase='due'}
 }else if(op==='undo'){
  if(!s.splits.length)return s;
  if(s.splits[s.splits.length-1].saved)throw Error('已加入错题本，请在错题本中编辑');
  s.splits.pop();s.feedback=false;s.revealed=false;s.assisted=!!s.questions?.length;
  if(s.phase==='due'&&!f.due)s.phase='paused';
 }else if(op==='note'){
  s.note=label(input.note,120);
 }else if(op==='next'||op==='finish'){
  settle(s,at);commit(s);
  if(op==='finish'||s.index+1>=s.steps.length||s.deadline&&at>=s.deadline){
   s.phase='finished';s.ended=at;
  }else{
   s.index++;s.phase='ready';
  }
 }else if(op==='replan'){
  if(s.mode!=='evening'||live||!input.steps||!input.steps.length)throw Error('请先结束当前段，核对剩余时间');
  if(s.bank>0){commit(s);s.index++}
  s.extra=0;s.base=0;
  s.steps=s.steps.slice(0,s.index).concat(input.steps);
  s.phase='ready';
 }
 return s;
}
function dayStamp(t){
 const d=new Date(t);
 return [d.getFullYear(),String(d.getMonth()+1).padStart(2,'0'),String(d.getDate()).padStart(2,'0')].join('-');
}
// 跨午夜按实际专注区间切分，原任务的计时由任务账本提供，不将任务块再加一次。
function minutesByDate(records){
 const times={};
 for(const s of records)for(const span of s.ranges||[]){
  let cursor=span.start;
  if(!(span.end>cursor&&span.end<=cursor+12*3600000))continue;
  while(cursor<span.end){
   const d=new Date(cursor),day=dayStamp(d);
   const boundary=new Date(d.getFullYear(),d.getMonth(),d.getDate()+1).getTime();
   const end=Math.min(span.end,boundary);
   if(end<=cursor)break;
   times[day]=(times[day]||0)+(end-cursor);cursor=end;
  }
 }
 return times;
}
function digest(input){
 const now=new Date(input.at),records=input.records||[],native=input.daily||{},studio=minutesByDate(records);
 const first=new Date(now.getFullYear(),now.getMonth(),now.getDate()-(now.getDay()+6)%7);
 const day=k=>new Date(first.getFullYear(),first.getMonth(),first.getDate()+k);
 const today=dayStamp(now),key=dayStamp(first);
 let total=0,prior=0,missing=0,completed=0,stuck=0,skipped=0,wrong=0,assisted=0,slow=0,attempts=0;
 const days=[];
 for(let k=0;k<7;k++){
  const date=dayStamp(day(k)),prev=dayStamp(day(k-7));
  const future=date>today;
  const ms=future?0:(studio[date]||0)+Math.round(Math.max(0,+native[date]||0)*60000);
  if(!future){
   total+=ms;
   if(ms===0)missing++;
   prior+=(studio[prev]||0)+Math.round(Math.max(0,+native[prev]||0)*60000);
   completed+=Math.max(0,Number((input.done||{})[date])||0);
  }
  days.push({date,ms,future});
 }
 const points={};
 for(const r of records){
  if(r.mode!=='drill'||!r.ended)continue;
  for(const b of r.splits){
   const d=dayStamp(b.at),p=points[d]||(points[d]=[0,0]);
   p[0]++;if(b.mark==='ok'&&!b.assisted)p[1]++;
  }
 }
 const trend=[];
 for(let i=-13;i<=0;i++){
  const date=dayStamp(new Date(now.getFullYear(),now.getMonth(),now.getDate()+i));
  const ms=(studio[date]||0)+Math.round(Math.max(0,+native[date]||0)*60000);
  const count=Number((input.done||{})[date])||0;
  const [n,ok]=points[date]||[0,0];
  trend.push({date,minutes:ms>0?Math.max(1,Math.round(ms/60000)):null,done:count>0||ms>0?count:null,attempts:n||null,independent:n?ok:null});
 }
 const weak={};
 let retry='',retryLabel='',recovered=0;
 const fixed=new Set(),latest=new Set();
 let independent='',independentCount=0;
 // 同一道原题以最后一次作答为准。次日优先独立复做前次借助提示答对的题，跨周也保留。
 for(const s of records){
  if(s.mode!=='drill'||!s.ended)continue;
  for(let i=s.splits.length-1;i>=0;i--){
   const x=s.splits[i],id=s.questions?.[i]?.id||s.ids?.[i];
   if(!id||latest.has(id))continue;
   latest.add(id);
   if(x.mark==='ok'&&x.assisted&&dayStamp(x.at)<today&&input.at-x.at<28*86400000){
    if(!independent)independent=s.id;
    independentCount++;
   }
  }
 }
 for(const s of records){
  if(s.mode!=='drill'||!s.ended)continue;
  for(const x of s.splits){
   const stamp=dayStamp(x.at);
   if(stamp<key||stamp>today)continue;
   attempts++;
   if(x.mark==='ok'){
    if(x.assisted)assisted++;
    if(s.prior&&!x.assisted)fixed.add(s.prior+'|'+x.number);
    if(x.seconds>s.target)slow++;
    continue;
   }
   if(fixed.has(s.id+'|'+x.number)){recovered++;continue}
   if(x.mark==='stuck')stuck++;else if(x.mark==='wrong')wrong++;else skipped++;
   if(!retry){retry=s.id;retryLabel=s.name}
   weak[s.subject]=(weak[s.subject]||0)+1;
  }
 }
 return {key,today,days,trend,independent,independentCount,total,prior,missing,completed,stuck,skipped,wrong,assisted,attempts,recovered,slow,retry,retryLabel,
  weak:Object.keys(weak).sort((a,b)=>weak[b]-weak[a])[0]||'',due:input.due||0,geo:input.geo||0};
}
function invoke(method,text){
 const input=JSON.parse(text);
 const calls={dayWindow:root.SHStudySchedule.dayWindow,quizNumbers:root.SHStudySchedule.quizNumbers,reviewTime:root.SHStudySchedule.reviewTime,phases:root.SHStudySchedule.phases,habit:root.SHStudySchedule.habitRows,guide:root.SHStudySchedule.guide,pick:c=>root.SHStudyBank.pick(c),plan:root.SHStudySchedule.plan,pace:root.SHStudySchedule.pace,start:c=>start(c.config,c.at,c.id),act,digest,frame:c=>frame(c.session,c.at)};
 if(!Object.prototype.hasOwnProperty.call(calls,method))throw Error('不支持的计时操作');
 return JSON.stringify(calls[method](input));
}
root.SHStudyClock=Object.freeze({start,act,frame,dayStamp,minutesByDate,digest,invoke});
})(typeof globalThis!=='undefined'?globalThis:this);