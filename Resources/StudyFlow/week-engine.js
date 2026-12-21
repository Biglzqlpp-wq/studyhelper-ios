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
  const advise=tasks.some(t=>t?.needsEstimate===true)
    ?window.SHWorkload.planEstimator({today:days[0].date,records:input.workloadRecords||[]}):null;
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
    let duration=locked?{minutes:t.minutes,samples:0,source:'manual'}:estimate(t,history);
    if(!locked && t.needsEstimate===true && !t.manualDuration && duration.source==='manual'){
      const hint=advise(t);
      if(hint.minutes>0)duration={minutes:hint.minutes,source:'estimate',samples:hint.samples,reason:hint.reason};
    }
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
      ...(t.duration?.source==='estimate'?{estimateHint:t.duration.reason}:{}),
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

// Shared by WebView2 and iOS JavaScriptCore. Never persist a second copy of a timer.
(function(){
'use strict';
  var SUBJECTS = ['语文', '数学', '英语', '物理', '化学', '生物', '地理', '历史', '政治'];
  var SUBJECT_PATTERNS = [
    ['语文', /文言文|古诗|古诗词|古文|名句|现代文|小说阅读|散文阅读|论述类|实用类|议论文|作文素材|病句|成语|语用|名著|红楼梦|乡土中国/i],
    ['英语', /单词|词汇|选必[一二三四]?\s*unit|unit\s*\d|完形|七选五|读后续写|应用文|听力|长难句|短文改错|语法填空|默写|english|vocab|dictation/i],
    ['数学', /函数|导数|求导|立体几何|解析几何|圆锥曲线|数列|三角函数|三角公式|解三角形|向量|不等式|概率统计|复数|二项式|微积分|椭圆|双曲线|抛物线|空间几何/i],
    ['物理', /受力|牛顿|力学|运动学|加速度|斜面|动能|势能|动量|冲量|机械能|电场|磁场|电磁|电路|欧姆|安培|洛伦兹|楞次|法拉第|光学|折射|干涉|衍射|波动|热力学|天体|万有引力|弹簧|滑块/i],
    ['化学', /化学式|方程式|氧化还原|离子|摩尔|物质的量|元素周期|有机化学|无机化学|烷烃|烯烃|羧酸|电解|原电池|电化学|沉淀|酸碱|盐类水解|平衡常数|滴定/i],
    ['地理', /经纬|地方时|区时|日界线|气压|风带|季风|洋流|气候|地形|地貌|岩石圈|板块|水循环|土壤|植被|城市化|区位|等高线|等压线|等温线|地球运动|正午太阳/i],
    ['生物', /细胞|有丝分裂|减数分裂|遗传|基因|dna|rna|蛋白质|光合作用|呼吸作用|神经调节|体液调节|免疫|生态系统|种群|群落|基因工程/i],
    ['历史', /朝代|纲要|辛亥|洋务|戊戌|改革开放|工业革命|文艺复兴|启蒙运动|殖民|条约|变法|宗法|分封|史料/i],
    ['政治', /哲学|唯物|辩证|矛盾观|经济生活|政治生活|文化生活|法律与生活|逻辑与思维|当代国际|人大|政协|宪法|思政/i]
  ];

const clamp=(n,a,b)=>Math.min(b,Math.max(a,n));
function classify(input) {
  const name=String(input.name||input.task||'').slice(0,160), type=String(input.type||input.kind||'');
  const explicit=input.subject||input['科目'];
  const all=SUBJECTS.concat(['信息技术','通用技术','其他']);
  const locked=input.subjectLocked===true && all.includes(explicit);
  const tags=[];
  for (const part of name.split(/[+＋、；;，,\/&\n]|(?:然后|再做|以及|和|与)(?=语文|数学|英语|物理|地理|化学|生物|历史|政治)/)){
    const direct=SUBJECTS.filter(s=>part.includes(s)).sort((a,b)=>part.indexOf(a)-part.indexOf(b));
    // "古诗默写" and "物理化学性质" are not mixed assignment lists.
    const hit=direct[0]||SUBJECT_PATTERNS.find(pair=>pair[1].test(part))?.[0];
    if(hit&&!tags.includes(hit))tags.push(hit);
  }
  const preset=all.includes(explicit)&&explicit!=='其他'?explicit:null;
  const primary=locked?explicit:((tags.length>1?tags[0]:preset)||tags[0]||SUBJECTS.find(x=>type.includes(x))||'其他');
  return {primary,tags:locked||tags.length<2?[primary]:tags,mixed:!locked&&tags.length>1};
}
function day(s) {
  const key=String(s||'').slice(0,10).replace(/\//g,'-');
  if(!/^\d{4}-\d\d-\d\d$/.test(key))return '';
  const d=new Date(key+'T00:00:00Z');
  return isFinite(d.getTime())&&d.toISOString().slice(0,10)===key?key:'';
}
function identity(r){
  return String(r.id||JSON.stringify([r.task,r.date,r.slot,r.type,r.completedAt||r.at]));
}
const good=n=>Number.isFinite(n)&&n>0&&n<=1440;
function history(input){
  const seen=new Set(), out=[], today=day(input.today);
  for(const r of input.records||[]){
    if(!r||!['done','completed','已完成'].includes(r.status))continue;
    const school=r.from==='school-v1', at=String(r.completedAt||r.at||'');
    const date=day(school?r.schoolDate||at:at);
    if(!date||date>today)continue;
    let minutes=Number(r.minutes??r.min);
    if(school&&r.schoolMode==='merge'&&good(Number(r.schoolMinutes)))minutes=(minutes||0)+Number(r.schoolMinutes);
    if(!good(minutes))continue;
    const id=identity(r);if(seen.has(id))continue;
    seen.add(id);
    const label=classify(r);
    out.push({id:'timer:'+id,taskId:String(r.taskId||''),date,subject:label.mixed?'多科待分':label.primary,minutes,source:school?'school':'timer',
      at,note:String(r.task||r.name||''),estimated:school||!!(r.estimated||r.studySampleV1?.estimated||r.interrupted||r.studySampleV1?.interrupted),
      ai:r.aiAssisted===true,kind:String(r.type||r.kind||''),slot:r.slot||''});
  }
  return out;
}
function ledger(input){
  const today=day(input.today);
  const data=history(input), ids=new Set(data.map(x=>x.id)),seen=new Set();
  const like=r=>[r.date,r.subject,Math.round(r.minutes)].join('|');
  const matches=new Map();
  for(const r of data)matches.set(like(r),1+(matches.get(like(r))||0));
  const manual=[];let idx=0;
  for(const r of input.manual||[]){
    if(!r||!day(r.date)||day(r.date)>today||!r.subject||!good(Number(r.minutes)))continue;
    const id=String(r.id||('manual:'+idx++));
    if(seen.has(id))continue;
    seen.add(id);
    const row={id,date:day(r.date),subject:String(r.subject),minutes:Number(r.minutes),source:String(r.source||'manual'),at:String(r.at||''),note:String(r.note||'')};
    if(row.source==='timer'){
      const key=like(row), count=matches.get(key)||0;
      if(ids.has(id)||ids.has('timer:'+(r.recordId||id))||(!r.recordId&&count)){
        if(count)matches.set(key,count-1);
        continue;
      }
    }
    manual.push(row);
  }
  // Round after summing fractions per day and subject. Keep small sessions together.
  const buckets=new Map();
  for(const e of data){
    const k=[e.date,e.subject,e.source].join('|');
    if(!buckets.has(k))buckets.set(k,{...e,minutes:0});
    buckets.get(k).minutes+=e.minutes;
  }
  const entries=manual.concat([...buckets.values()]).map(x=>({...x,minutes:Math.round(x.minutes)})).filter(x=>x.minutes>0);
  const gaps=SUBJECTS.filter(s=>entries.some(e=>e.subject===s)&&!entries.some(e=>e.subject===s&&(Date.parse(today)-Date.parse(e.date))<3*86400000));
  return {entries,gaps};
}
function fixedTime(text) {
  const t=text.normalize('NFKC').toLowerCase();
  const hour=t.match(/(?:^|[^\d.])(?:(\d{1,2}(?:\.\d+)?)\s*(?:个?小时|h)|半个?小时)(?:\s*(半|\d{1,2}(?=\s*(?:分钟?|min\b)))\s*(?:分钟?|min)?)?(?![a-z])/);
  if(hour){
    const m=Math.round((hour[1]===undefined ? 0.5 : Number(hour[1]))*60)+(hour[2]==='半'?30:Number(hour[2]||0));
    if(m>0)return m;
  }
  const m=t.match(/(?:^|[^\d.])(\d{1,4})\s*(?:分钟|min\b)/);
  return m?Number(m[1]):0;
}
function quantity(t,form){
  const standard=form==='词汇'?'词':'题';
  const range=t.match(/(?:^|[^\d.\-])(?:第\s*)?(\d{1,3})\s*[-~—–至到]\s*(\d{1,3})\s*(页|题|小题|道|篇|组)/) ||
    t.match(/(?:^|[^a-z])p(?:age)?\.?\s*(\d{1,3})\s*[-~—–至到]\s*p?\.?\s*(\d{1,3})(?!\d)/i);
  if(range) {
    const q=Number(range[2])-Number(range[1])+1;
    return {q:+range[1]>0&&q>0?q:0,unit:(range[3]||'页').replace(/小题|道/,'题')};
  }
  const list=t.match(/(?:第|做|订正|错题|重做|复练|刷)\s*((?:\d{1,3}\s*[,、]\s*)+\d{1,3})\s*题/);
  if(list)return {q:new Set(list[1].split(/[,、]/).map(Number).filter(n=>n>0)).size,unit:'题'};
  if(/第\s*\d+\s*(小题|题|页)/.test(t))return {q:1,unit:/第\s*\d+\s*页/.test(t)?'页':'题'};
  const match=t.match(/(?:^|[^\d第.])(\d{1,3})\s*(?:道|小题|个词|个单词|词|页|篇|题|组|套)/)
    || t.match(/(?:单词|词汇|错词|刷题|习题|大题|小题|选择题|填空题|阅读)\s*[×x:]?\s*(\d{1,3})(?!\d|[:.分时])/);
  const q=Number(match?.[1])||0;
  const unit=match?.[0]?.match(/页|篇|套|组/)?.[0]||standard;
  return {q,unit};
}
function detail(name,sub){
  const t=String(name).normalize('NFKC').toLowerCase().trim();
  const form=/上传|交卷|打印|扫描|拍照|发给老师|提交作业/.test(t)?'交材料':
    /单词|错词|词汇|vocab/.test(t)?'词汇':
    /大题|解答题|压轴|计算题|实验题/.test(t)?'大题':
    /选择|填空|小题|判断/.test(t)?'小题':
    /错题|重做|错因|订正|二刷|复练/.test(t)?'订正':
    /作文|续写|写作/.test(t)?'写作':
    /套卷|整卷|整套|限时卷|模拟卷/.test(t)?'套卷':
    /阅读|完形|七选五/.test(t)?'阅读':
    sub==='英语'&&/默写|听写|unit\s?\d/.test(t)?'词汇':
    /背诵|默写|早读|古诗|公式|过一遍/.test(t)?'记忆':'练习';
  const {q,unit}=quantity(t,form);
  const rates={交材料:1,词汇:0.46,大题:10,小题:2.6,订正:6,记忆:3,写作:34,套卷:100,阅读:9,练习:/数学|物理/.test(sub)?5:3.5};
  const base={交材料:5,词汇:12,大题:24,小题:18,订正:15,记忆:12,写作:36,套卷:100,阅读:18,练习:/数学|物理/.test(sub)?25:20};
  const rate=form==='交材料'?1:unit==='页'?7:unit==='篇'&&form!=='写作'?10:unit==='组'?12:unit==='套'?100:rates[form];
  return {q,unit,form,initial:q?2+q*rate:base[form],stem:t.replace(/[0-9\s+·._/-]+/g,'')};
}
// Keep all minutes in the ledger, but only one workload sample per task/day.
// Separate records without a stable task ID must not be merged by title.
function trainingRows(input){
  const buckets=new Map(),today=Date.parse(day(input.today));
  for(const row of history(input)){
    // A stage has the project quantity in its title but only one session of time.
    if(row.source!=='timer'||row.estimated||row.subject==='多科待分'||row.kind==='长期阶段'||
       / · \d+\/\d+ · (起步|推进|验收|完成)$/.test(row.note)||today-Date.parse(row.date)>90*86400000)continue;
    const key=row.taskId?JSON.stringify([row.date,row.subject,row.taskId]):row.id;
    const item=buckets.get(key);
    if(!item)buckets.set(key,{...row,parts:1});
    else {
      item.minutes+=row.minutes;item.parts++;
      item.ai=item.ai||row.ai;
      if(item.slot!==row.slot)item.slot='';
      if(item.note!==row.note)item.ambiguous=true;
    }
  }
  const records=[];
  for (const row of buckets.values()) {
    if(row.ambiguous||row.minutes<1.5||row.minutes>240)continue;
    records.push({...row,detail:detail(row.note,row.subject)});
  }
  return records;
}
function median(rows) {
  let left=rows.reduce((t,x)=>t+x.w,0)/2;
  for(const x of rows.slice().sort((a,b)=>a.v-b.v))if((left-=x.w)<=0)return x.v;
  return rows[0].v;
}
function goalTiming(normalized,goal){
  const repeat=goal&&/(?:每(?:日|天|晚|早|次|周)|一天一次)/.test(normalized);
  const total=normalized.match(/(?:合计|总共|总计|总用时|一共|共)\s*(?:需要|用时|约)?\s*((?:\d+(?:\.\d+)?\s*(?:个?小时|h|分钟|min)|半个?小时)(?:\s*(?:半|\d{1,2}\s*(?:分钟?|min)))?)/);
  let fixed=fixedTime(total?total[1]:normalized),reasonFixed='按任务中写的时长',perDay=0;
  if(repeat&&!total){
    const cycles=normalized.match(/(?:^|[^\d.])(\d{1,3})\s*(天|次|周)(?![一二三四五六日])/);
    const period=/每周/.test(normalized)?'周':/每次/.test(normalized)?'次':'天';
    if(!fixed||!cycles||cycles[2]!==period||+cycles[1]<1||/每周.{0,6}\d+\s*次/.test(normalized))
      return {invalid:'请补充总时长，或写清频次，如「每天 15 分钟，连续 7 天」。'};
    reasonFixed=period==='次'?'每次 ':period==='周'?'每周 ':'每天 ';
    reasonFixed+=fixed+' 分钟 × '+Number(cycles[1])+period;
    if(period==='天')perDay=fixed;
    fixed*=Number(cycles[1]);
  }
  return {fixed,reasonFixed,perDay};
}
function cadence({name,minutes}){
  const t=String(name||'').normalize('NFKC').toLowerCase();
  if(!/每(?:天|日|晚|早)/.test(t))return {perDay:0};
  const timing=goalTiming(t,true);
  // Changing the total manually takes priority over the duration in the title.
  return {perDay:timing.fixed===minutes?timing.perDay:0};
}
function suggest(input,prepared){
  const task=input.task||{}, label=classify(task), text=String(task.name||'').trim();
  const today=day(input.today),targetDay=day(task.date)||today;
  const fallback={...label,minutes:0,min:0,max:0,samples:0,reason:''};
  if(!text||!today)return fallback;
  if(label.mixed) return {...fallback,reason:'建议分开计时。合并保存会单列为「多科待分」，可点学科指定归属。'};
  const goal=task.longGoal===true,limit=goal?5400:1440;
  const normalized=text.normalize('NFKC').toLowerCase();
  const sub=label.primary,f=detail(normalized,sub);
  const splitHint={...fallback,reason:goal?'总量较大，请先拆出近期要完成的部分。':'总量较大，建议改为长期目标，分阶段安排。'};
  const {fixed,reasonFixed,invalid}=goalTiming(normalized,goal);
  if(invalid)return {...fallback,reason:invalid};
  if(fixed>limit)return splitHint;
  if(fixed)return {...fallback,minutes:fixed,min:fixed,max:fixed,reason:reasonFixed};
  if(goal&&!f.q)return {...fallback,reason:'补充总题量、页数或总时长，就能估算整个目标。'};
  if(goal&&f.initial>limit)return splitHint;
  const weekend=d=>[0,6].includes(new Date(d+'T00:00:00Z').getUTCDay());
  const samples=[];
  for(const row of prepared||trainingRows(input)){
    if(row.subject!==sub)continue;
    const age=(Date.parse(today)-Date.parse(row.date))/86400000;
    const old=row.detail;
    if(old.form!==f.form||(!f.q)!==(!old.q)||f.unit!==old.unit)continue;
    const same=f.stem===old.stem&&f.stem.length>=2;
    if(!same&&(!f.q&&(sub==='其他'||f.form==='练习')))continue;
    if(f.q&&(f.q/old.q>4||f.q/old.q<0.25))continue;
    const v=f.q?2+Math.max(0.25,row.minutes-2)*f.q/old.q:row.minutes;
    // Similar routines matter more; weekends are not intrinsically "faster".
    const w=(same?1.7:1)*(weekend(row.date)===weekend(targetDay)?1.35:1)*
      (row.slot&&row.slot===task.slot?1.15:1)*(row.ai?0.6:1)*Math.pow(0.5,age/35);
    samples.push({v,w,date:row.date,parts:row.parts,ai:row.ai,same,real:row.minutes});
  }
  let used=samples.sort((a,b)=>b.date.localeCompare(a.date)).slice(0,24);
  if(used.length>=4){
    const mid=median(used),mad=median(used.map(x=>({w:x.w,v:Math.abs(x.v-mid)})));
    used=used.filter(x=>Math.abs(x.v-mid)<=Math.max(4,0.45*mid,mad*3));
  }
  const n=used.length, ceiling=goal?limit:240, prior=clamp(f.initial,3,ceiling);
  const weight=used.reduce((sum,x)=>sum+Math.min(x.ai ? .6 : 1.25,x.w),0);
  // A repeated, same-sized routine is more useful than a broad subject prior.
  const exact=used.filter(x=>x.same&&!x.ai&&Math.abs(x.v-x.real)<0.1);
  const gain=weight/(weight+(exact.length ? 0.85 : 2));
  const sampleCentre=n?median(used):prior;
  const centre=clamp(sampleCentre,prior*(exact.length>=2 ? .2 : .35),prior*2.8)*gain+prior*(1-gain);
  if(goal&&centre>limit)return splitHint;
  const minutes=clamp(Math.round(centre),3,ceiling);
  const spread=clamp(n>=3?median(used.map(x=>({w:x.w,v:Math.abs(x.v-centre)})))*1.5:minutes*.3,Math.max(2,minutes*.14),minutes*.5+1);
  const parts=used.reduce((count,x)=>count+x.parts,0);
  let reason=(f.q?f.q+f.unit+' · ':'')+(n?'参考 '+n+' 次同科'+f.form+'实测':'按'+f.form+'起估，暂无同类实测');
  if(n && parts>n)reason+='（合并 '+parts+' 段）';
  if(n && used.every(x=>x.ai))reason+=' · 均用过 AI';
  if(n===1&&exact.length===1)reason+=' · 上次 '+Math.round(exact[0].real)+' 分';
  const reference=exact.length ? clamp(median(exact),prior*.25,prior*3) : minutes;
  const min=Math.max(1,Math.floor(Math.min(minutes-spread,reference)));
  const max=Math.min(limit,Math.ceil(Math.max(minutes+spread,reference)));
  if(!goal&&f.initial>240)reason='单次按上限 240 分钟起估，建议改为长期目标 · '+reason;
  if(goal)reason='总量 '+reason;
  return {...label,minutes,min,max,samples:n,reason};
}
function planEstimator(input){
  const samples=trainingRows(input);
  return task=>suggest({task,today:input.today},samples);
}
window.SHWorkload={classify,ledger,suggest,planEstimator,cadence};
})();
