/* StudyHelper P1-B · browser build of local planning functions */
(function(){
'use strict';
function choose(items, minutes, maxCount) {
  if (!minutes || !items.length) return [];
  const cap=Math.min(minutes,items.reduce((s,x)=>s+x.minutes,0));
  if (cap>1440) throw new RangeError('Budget exceeds one day');
  const levels=maxCount ?? 1;
  const dp=Array.from({length:levels+1},()=>new Array(cap+1));
  dp[0][0]={score:0};
  let best=dp[0][0];
  for (const item of items) {
    for(let k=levels;k>=1;k--) {
      for(let m=cap;m>=item.minutes;m--) {
        const prev=(maxCount ? dp[k-1] : dp[1])[m-item.minutes] || (!maxCount && m===item.minutes ? dp[0][0] : null);
        if (!prev) continue;
        const score=prev.score+item.score;
        if (dp[k][m] && score<=dp[k][m].score) continue;
        const entry={prev,item,score};
        dp[k][m]=entry;
        if (score>best.score || (score===best.score && !best.item)) best=entry;
      }
    }
  }
  const picked=[];
  for(let n=best;n.item;n=n.prev) picked.push(n.item);
  return picked.reverse();
}
function scoreTask(task) {
  const { mastery = 0.5, confidence = 0, subjectWeight = 0.5,
    errorRate = 0, examDays = Infinity, dueReviews = 0 } = task;

  const factors = [
    ['mastery_gap', 35 * (1 - mastery) * confidence],
    ['diagnostic', task.kind === 'diagnostic' ? 18 * (1 - confidence) : 0],
    ['review_due', 6 * Math.min(5, dueReviews)],
    ['exam_proximity', 20 * Math.max(0, 1 - examDays / 30)],
    ['subject_priority', 15 * subjectWeight],
    ['historical_errors', 15 * errorRate * confidence],
  ];

  return {
    id: task.id,
    minutes: task.minutes,
    score: factors.reduce((total, [, weight]) => total + weight, 0),
    reasons: factors.filter(([, weight]) => weight > 0).map(([reason]) => reason),
  };
}

function validateTask(task) {
  if (!task || typeof task.id !== 'string' || !task.id.trim() ||
      !Number.isSafeInteger(task.minutes) || task.minutes <= 0 ||
      !['practice', 'review', 'diagnostic', 'fallback'].includes(task.kind)) {
    throw new TypeError('Invalid recommendation task');
  }
  for (const value of [task.mastery, task.confidence, task.subjectWeight, task.errorRate]) {
    if (value !== undefined && (!Number.isFinite(value) || value < 0 || value > 1)) {
      throw new RangeError('Recommendation fractions must be in [0, 1]');
    }
  }
  for (const count of [task.examDays, task.dueReviews]) {
    if (count !== undefined && (!Number.isSafeInteger(count) || count < 0)) {
      throw new RangeError('Recommendation counts must be nonnegative integers');
    }
  }
}

function check(v,field) { if(!v) throw new RangeError(field); }
function day(s){
  check(typeof s==='string' && /^\d{4}-\d\d-\d\d$/.test(s) && Number.isFinite(Date.parse(s)) &&
    new Date(s).toISOString().slice(0,10)===s,'date');
  return Date.parse(s)/86400000;
}
function integer(n,max){return Number.isSafeInteger(n) && n>=0 && n<=max;}
function available(d){
  const {start,end,reserve=0,busy=[]}=d;
  check(integer(start,1440)&&integer(end,1440)&&end>=start&&integer(reserve,1440),'window');
  check(Array.isArray(busy)&&busy.length<=128,'busy');
  const slots=[];
  let pos=start;
  for(const pair of busy){
    check(Array.isArray(pair)&&pair.length===2&&pair.every(n=>integer(n,1440))&&pair[0]<=pair[1],'busy');
  }
  for (const [a,b] of [...busy].sort((x,y)=>x[0]-y[0])){
    if (a===b||b<=pos||a>=end) continue;
    if (a>pos) slots.push([pos,a]);
    pos=Math.min(end,Math.max(pos,b));
  }
  if(pos<end)slots.push([pos,end]);
  let left=reserve;
  for(let i=slots.length-1;i>=0 && left;i--){
    const cut=Math.min(left,slots[i][1]-slots[i][0]);slots[i][1]-=cut;left-=cut;
  }
  return slots.filter(([a,b])=>a<b);
}
function estimate(t,history){
  // Match edition and use case. Never learn from a timer with unknown task coverage.
  const fallback={minutes:t.minutes,samples:0,source:'manual'};
  if(!t.bookId||!t.purpose||!t.questionType||!integer(t.questions,1000)||!t.questions||t.manualDuration)return fallback;
  const rates=history.filter(r=>r && r.bookId===t.bookId && r.purpose===t.purpose &&
    r.questionType===t.questionType && r.completed===true && !r.interrupted && !r.estimated &&
    integer(r.questions,1000)&&r.questions>0&&Number.isFinite(r.netMinutes)&&r.netMinutes>0&&r.netMinutes<=1440)
    .slice(-20).map(r=>r.netMinutes/r.questions).sort((a,b)=>a-b);
  const n=rates.length;
  if(!n)return fallback;
  const median=(rates[(n-1)>>1]+rates[n>>1])/2;
  const minutes=Math.ceil((n*median*t.questions+5*t.minutes)/(n+5));
  return {minutes,samples:n,source:n<5?'low-confidence':'history'};
}
function weekPreview(input){
  const {days,tasks,history=[],energy='medium',switchMin=0,breakMin=0,focusMin=45,pressure='normal'}=input;
  check(Array.isArray(history)&&history.length<=5000,'history');
  check(integer(switchMin,15)&&integer(breakMin,30)&&integer(focusMin,180)&&focusMin>=10,'pacing');
  check(['normal','high'].includes(pressure),'pressure');
  const max=pressure==='high'?20:energy==='low'?25:energy==='medium'?45:1440;
  check(Array.isArray(days)&&days.length>=1&&days.length<=7 && days.every(d=>d&&typeof d==='object'),'days');
  check(Array.isArray(tasks)&&tasks.length<=1000,'tasks');
  check(['low','medium','high'].includes(energy),'energy');
  const first=day(days[0].date);
  // A task that already started keeps every remaining reservation. Intersect with
  // the user's current window before calculating free time, never clone the task.
  const reserved=new Map(days.map(d=>[d.date,[]])), retained=new Set();
  for(const t of tasks){
    if(!t||t.completed||!Array.isArray(t.weekSegments)||t.weekSegments.length<2||
       !(t.fixed||t.locked||t.started||t.date<days[0].date))continue;
    check(t.weekSegments.length<=144,'segments');
    let last;
    for(const p of t.weekSegments){
      check(p&&integer(p.start,1439)&&integer(p.end,1440)&&p.end>p.start &&
        (!last||day(p.date)>day(last.date)||(p.date===last.date&&p.start>=last.end)),'segment order');
      last=p;
      const onDay=reserved.get(p.date);
      if(onDay)onDay.push({id:t.id,name:t.name,start:p.start,end:p.end,minutes:p.end-p.start,originalDate:t.date,locked:true});
    }
    retained.add(t.id);
  }
  const result=days.map((d,i)=>{
    check(day(d.date)===first+i,'consecutive days');
    const held=reserved.get(d.date).sort((a,b)=>a.start-b.start);
    const slots=available(held.length?{...d,busy:[...(d.busy||[]),...held.map(x=>[x.start,x.end])]}:d);
    return {date:d.date,slots,...(held.length?{held}:{}),capacity:slots.reduce((n,[a,b])=>n+b-a,0),used:0,plan:[]};
  });
  const ids=new Set(),waiting=new Map(),unplaced=[],alternatives=[];
  const ordered=(a,b)=>a.due-b.due || a.latest-b.latest || b.score-a.score || a.index-b.index;
  function windowEnd(d,t,end){return d.date===t.deadlineDay?Math.min(end,t.latest):end}
  for(const [index,t] of tasks.entries()){
    check(t && typeof t==='object' && !Array.isArray(t),'task');
    validateTask(t);
    check(!ids.has(t.id)&&t.id.length<=256&&t.minutes<=1440,'task id or duration');
    ids.add(t.id);
    for(const k of ['locked','started','fixed','required','completed','allowEarly'])check(t[k]===undefined||typeof t[k]==='boolean',k);
    if(t.completed||retained.has(t.id))continue;
    const date=t.date??days[0].date;
    const target=day(date), due=t.dueDate?day(t.dueDate):Infinity;
    const clock=t.dueDate&&t.dueTime?String(t.dueTime):'';
    check(!clock||/^([01]?\d|2[0-3]):[0-5]\d$/.test(clock),'deadline');
    const latest=clock?Number(clock.split(':')[0])*60+Number(clock.slice(-2)):1440;
    const locked=!!(t.fixed||t.started||t.locked);
    const earliest=Math.max(first,t.earliestStart?day(t.earliestStart):first,t.allowEarly&&!locked?first:target);
    const pin=locked?Math.max(first,target):null;
    if(t.fixedStart!==undefined)check(locked&&integer(t.fixedStart,1439),'fixedStart');
    const {score,reasons}=scoreTask(t);
    const duration=locked?{minutes:t.minutes,samples:0,source:'manual'}:estimate(t,history);
    check(integer(duration.minutes,1440)&&duration.minutes>0,'duration');
    const splittable=t.splittable===true && !locked && t.wholePaper!==true &&
      !/整卷|模拟卷|综合卷|试卷|考试/.test(t.name||'') && t.purpose!=='exam';
    const minimum=t.minSegment??10;
    check(integer(minimum,180)&&minimum>=1,'minSegment');
    const entry={id:t.id,index,name:String(t.name||t.id).slice(0,200),minutes:duration.minutes,duration,splittable,minimum,locked,required:!!t.required,
      subject:String(t.subject||'综合'),date,earliest,due,latest,deadlineDay:t.dueDate,pin,fixedStart:t.fixedStart,score:score+1,reasons};
    if(t.kind==='fallback'&&!locked&&!t.required)alternatives.push(entry);
    else waiting.set(t.id,entry);
  }
  function fail(t,reason,shortfall=0){
    unplaced.push({id:t.id,name:t.name,reason,locked:t.locked,required:t.required,shortfall});
    waiting.delete(t.id);
  }
  function place(d,t,i,start,why){
    const [a,b]=d.slots[i],end=start+t.minutes;
    const split=[];
    if(a<start)split.push([a,start]);if(end<b)split.push([end,b]);
    d.slots.splice(i,1,...split);
    d.plan.push({id:t.id,name:t.name,subject:t.subject,start,end,minutes:t.minutes,duration:t.duration,locked:t.locked,required:t.required,
      reason:why,signals:t.reasons,originalDate:t.date});
    d.used+=t.minutes;
    waiting.delete(t.id);
  }
  const blocked=new Set();
  for(const [index,d] of result.entries()){
    const now=first+index;
    const fixed=[...waiting.values()].filter(t=>t.pin===now)
      .sort((a,b)=>Number(b.fixedStart!==undefined)-Number(a.fixedStart!==undefined)||ordered(a,b));
    for(const t of fixed){
      if(t.earliest>now||t.due<now){fail(t,'DATE_CONFLICT');continue;}
      const i=d.slots.findIndex(([a,b])=>(t.fixedStart??a)>=a && (t.fixedStart??a)+t.minutes<=windowEnd(d,t,b));
      if(i<0){fail(t,'LOCK_CONFLICT',Math.max(0,t.minutes-Math.max(0,...d.slots.map(([a,b])=>b-a))));continue;}
      place(d,t,i,t.fixedStart??d.slots[i][0],'LOCKED');
    }
    // Leave conflicting time for the user to resolve. Do not fill it with electives.
    if(fixed.some(t=>!d.plan.some(x=>x.id===t.id)))blocked.add(index);
  }
  // Pacing is a preference; exact locked starts are never shifted.
  function fit(d,i,t,limit,allowPart){
    const [a,b]=d.slots[i];
    const prev=d.plan.filter(x=>x.end<=a).sort((x,y)=>y.end-x.end);
    const last=prev[0];
    let streak=0,edge=a;
    for(const p of prev){
      if(edge-p.end>=breakMin)break;
      streak+=p.minutes;edge=p.start;
    }
    const change=last&&last.subject!==t.subject?switchMin:0;
    const rest=streak>=focusMin?breakMin:0;
    const start=last?Math.max(a,last.end+Math.max(change,rest)):a;
    const room=windowEnd(d,t,b)-start;
    if(room<=0)return null;
    const cap=allowPart?Math.min(limit,room,breakMin?focusMin:1440):room;
    let n=Math.min(cap,t.minutes);
    if(n<t.minutes){
      if(!allowPart)return null;
      if(t.minutes-n<t.minimum)n=t.minutes-t.minimum;
      if(n<t.minimum)return null;
    }
    return {start,n,gap:start-a};
  }
  function put(d,i,t,f,why){
    // Consume transition time once, so later tasks cannot use the break.
    d.slots[i][0]=f.start;
    d.pause=(d.pause||0)+f.gap;
    place(d,{...t,minutes:f.n},i,f.start,why);
    const x=d.plan[d.plan.length-1];x.pauseBefore=f.gap;
  }
  function placeTask(t,limit,why){
    const parts=[];
    let left=t.minutes;
    for(const [index,d] of result.entries()){
      if(blocked.has(index)||first+index<t.earliest||first+index>t.due)continue;
      for(let i=0;i<d.slots.length && left>0;i++){
        let cursor=d.slots[i][0], availableEnd=d.slots[i][1];
        while(cursor<availableEnd && left>0){
          const f=fit({...d,slots:[[cursor,availableEnd]]},0,{...t,minutes:left},limit,t.splittable);
          if(!f)break;
          parts.push({d,cursor,f});
          left-=f.n;
          cursor=f.start+f.n+breakMin;
        }
      }
      if(!left)break;
    }
    if(left)return false;
    // Stage every segment before reserving any time. A failed split leaves no fragments.
    for(const [idx,{d,cursor,f}] of parts.entries()){
      const i=d.slots.findIndex(([a,b])=>a<=cursor && b>cursor);
      const gap=f.start-d.slots[i][0];
      put(d,i,t,{...f,gap},parts.length>1?'SEGMENT':why);
      const row=d.plan[d.plan.length-1];row.segment=idx+1;row.segmentCount=parts.length;
    }
    return true;
  }
  const movable=[...waiting.values()].filter(t=>!t.locked).sort(ordered);
  for(const t of movable.filter(t=>t.required))placeTask(t,max,'REQUIRED');
  for(const t of movable.filter(t=>!t.required&&t.splittable))placeTask(t,max,'VALUE');
  for(const [index,d] of result.entries()){
    if(blocked.has(index))continue;
    const now=first+index;
    const pending=[...waiting.values()].filter(t=>!t.locked&&t.earliest<=now&&t.due>=now);
    for(const [start,end] of [...d.slots]){
      const pool=pending.filter(t=>waiting.has(t.id)&&!t.required&&!t.splittable&&t.minutes<=max&&t.minutes<=windowEnd(d,t,end)-start)
        .map(t=>({...t,score:t.score+(t.due===now?40:0)+(t.date===d.date?3:0)})).sort(ordered);
      let pos=start;
      let ranked=choose(pool,end-start);
      if(switchMin || breakMin || pool.some(t=>t.due===now&&t.latest<1440)){
        const ids=new Set(ranked.map(t=>t.id));
        ranked.push(...pool.filter(t=>!ids.has(t.id)));
      }
      while(ranked.length && pos<end){
        const i=d.slots.findIndex(x=>x[0]===pos);
        if(i<0)break;
        const last=d.plan.filter(x=>x.end<=pos).sort((a,b)=>b.end-a.end)[0];
        if(switchMin || ranked.some(t=>t.due===now&&t.latest<1440)){
          ranked.sort((a,b)=>(a.due===now?a.latest:1440)-(b.due===now?b.latest:1440)||
            (switchMin && last?Number(b.subject===last.subject)-Number(a.subject===last.subject):0));
        }
        const t=ranked.shift(),f=fit(d,i,t,max,false);
        if(!f)continue;
        put(d,i,t,f,t.date>d.date?'EARLY':t.due===now?'DUE':'VALUE');
        pos=f.start+t.minutes;
      }
    }
  }
  for(const t of waiting.values()){
    fail(t,t.earliest>first+days.length-1?'NOT_OPEN':t.due<first?'PAST_DUE':
      (!t.splittable&&!t.required&&!t.locked&&t.minutes>max)?'ENERGY_LIMIT':'NO_SLOT');
  }
  for(const d of result){
    d.plan.sort((a,b)=>a.start-b.start);
    d.pause=d.pause||0;d.free=d.capacity-d.used-d.pause;
    delete d.slots;
  }
  const alt=alternatives.filter(t=>t.earliest<=first&&t.due>=first&&t.minutes<=max&&
    result[0].plan.some(x=>!x.locked && !x.required && x.minutes>=t.minutes && x.start+t.minutes<=windowEnd(result[0],t,x.end))).sort(ordered)[0];
  return {algorithm:'week-preview-v1',readOnly:true,days:result,unplaced,
    fallback:alt?{id:alt.id,name:alt.name,minutes:alt.minutes}:null};
}

// Samples are attached to confirmed completions, never inferred from a school estimate.
function materialAdvice(t,history){
  const fallback={minutes:Math.min(1440,Math.max(1,Number(t.minutes)||30)),samples:0,source:'manual',period:''};
  if(!Array.isArray(history)||!t.bookId||!t.purpose||!t.questionType||!integer(t.questions,1000)||t.questions<1)return fallback;
  const rows=history.slice(-500).filter(r=>r&&r.covered===true&&r.bookId===t.bookId&&r.questionType===t.questionType&&
    r.purpose===t.purpose&&!r.interrupted&&!r.estimated&&r.completed===true&&integer(r.questions,1000)&&r.questions>0&&
    Number.isFinite(r.netMinutes)&&r.netMinutes>=1&&r.netMinutes<=1440).slice(-20);
  const x=estimate({...t,minutes:fallback.minutes,manualDuration:false},rows);
  if(!x.samples)return fallback;
  const groups=['上午','下午','晚间'].map(period=>({period,rates:[]}));
  for(const row of rows)if(integer(row.hour,23)&&row.hour>=6)groups[row.hour<12?0:row.hour<18?1:2].rates.push(row.netMinutes/row.questions);
  const sortable=groups.filter(g=>g.rates.length>=3).map(g=>{
    const r=g.rates.sort((a,b)=>a-b),n=r.length;
    return {period:g.period,rate:(r[(n-1)>>1]+r[n>>1])/2};
  }).sort((a,b)=>a.rate-b.rate);
  const period=sortable.length>=2&&sortable[0].rate<=sortable[1].rate*.9?sortable[0].period:'';
  return {...x,minutes:Math.min(1440,x.minutes),period};
}
window.SHMaterialAdvice=materialAdvice;
window.SHWeekPreview=weekPreview;
})();
