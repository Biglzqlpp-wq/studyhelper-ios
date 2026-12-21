const path=require('node:path');
const a=require('node:assert/strict');
require(process.argv[2]?path.resolve(process.argv[2]):'../../Resources/StudyFlow/study-schedule.js');
const {plan,estimate,pace}=SHStudySchedule;
const math={name:'数学整卷',plan:120,id:'1'},geo={name:'地理等高线',plan:22,id:'2',paused:true},
 required={name:'英语明天交',id:'3',plan:18},review={name:'地理复习',id:'4',plan:6,kind:'review',dueReviews:3};
const schedule=(tasks,budget=90,extra={})=>plan({tasks,budget,start:19*60,...extra});
const works=result=>result.items.filter(t=>t.id);
const deferred=schedule([math,geo,required,review]);
a.deepEqual(new Set(works(deferred).map(t=>t.id)),new Set(['2','3','4']));
a.match(deferred.deferred[0].why,/120/);
a.equal(works(schedule([{...math,plan:0}],150)).length,0);
a.equal(works(schedule([math],123))[0].minutes,120);
a.equal(works(schedule([math],122)).length,0);
a.equal(works(schedule([{...math,pending:32,used:89}],36))[0].minutes,32);
a.equal(works(schedule([geo],90,{energy:'rest'})).length,0);
a.equal(works(schedule([geo],0)).length,0);
a.equal(works(schedule([geo,geo])).length,1);
a.equal(works(schedule([geo,{...required,status:'done'}]))[0].id,'2');
a.equal(works(schedule([geo,{...required,pinned:true}]))[0].id,'3');
a.equal(works(schedule([geo,{...required,status:'running'}]))[0].id,'3');
const fixed=works(schedule([geo,{...required,time:'19:30',fixed:true},review]));
a.equal(fixed.find(t=>t.id==='3').offset,30);
const sample=Array.from({length:9},(_,i)=>({...geo,age:i,complete:true,actual:i===4?470:33}));
a.ok(estimate(geo,sample).total<=33&&estimate(geo,sample).total>22);
a.equal(estimate(geo,sample.slice(0,1)).total,22);
a.equal(estimate(geo,sample.map(h=>({...h,complete:false}))).total,22);
a.equal(estimate(geo,sample.map(h=>({...h,age:90}))).total,22);
const p=pace({count:4,goal:90,current:135,splits:[{number:1,seconds:35,mark:'ok'},{number:2,seconds:120,mark:'stuck'}]});
a.equal(p.stalled,true);a.deepEqual(p.slow,[2]);a.equal(p.spent,155);a.equal(p.remaining,70);
let seed=129;
function rand(max){seed=(Math.imul(seed,1664525)+1013904223)>>>0;return Math.floor(seed/4294967296*max)}
const count=Number(process.argv[3]||1400);
let max=0;
for(let i=0;i<count;i++){
 const b=rand(301);
 const tasks=Array.from({length:rand(18)+1},(_,j)=>({
  id:'n'+j,name:['数学','语文背诵','地理','物理','化学','历史整卷'][rand(6)],plan:rand(151),used:rand(10),
  locked:!rand(10),fixed:!rand(12),time:1140+rand(100),paused:!rand(5),due:1140+rand(70),stuck:rand(5),
  required:!rand(3),status:rand(12)?'todo':'done'
 }));
 const input={tasks,budget:b,start:1140,wrap:rand(6),rest:rand(10),energy:rand(2)?'low':'normal',continuous:rand(45)};
 const t=Date.now(),r=plan(input);max=Math.max(max,Date.now()-t);
 if(i%50===0)a.deepEqual(r,plan(input));
 let total=0,study=0;
 for(const x of r.items){
  a.ok(x.minutes>0&&Number.isInteger(x.minutes));a.equal(x.offset,total);
  total+=x.minutes;
  if(x.id){
   const task=tasks.find(t=>t.id===x.id);
   a.ok(task&&task.status!=='done');study+=x.minutes;
   if(/整卷/.test(task.name))a.ok(!x.partial&&x.minutes===task.plan-task.used);
  }
 }
 a.equal(r.total,total);a.equal(study,r.study);
 a.ok(r.total<=b);a.equal(r.total+r.free,b);
 for(const task of tasks.filter(t=>t.status!=='done')){
  const done=r.items.some(x=>x.id===task.id),pending=r.deferred.some(x=>x.id===task.id);
  a.ok(done||pending);
 }
}
console.log('Schedule and pacing PASS. Seed 129, '+count+' schedules. Slowest case '+max+'ms');
{
const {dayWindow,guide,phases,phaseLoad,plan}=SHStudySchedule;
const saturday='2026-12-19',sunday='2026-12-20',monday='2026-12-21';
const routine={separateSchool:true,start:1170,end:1290,schoolStart:1200,schoolEnd:1250,reserve:10,later:180,saturday:'09:00-11:00，14:30-16:30',sunday:'9:30-10:05, 15:00-15:45'};
const base={options:routine,date:saturday},weekend=dayWindow({...base,now:9*60+15,blocks:[[550,575],[570,586],[900,920]]});
a.deepEqual(weekend.slots,[[586,660],[870,900],[920,980]]);
a.equal(weekend.total,164);a.equal(weekend.live,0);a.equal(weekend.next,586);
a.equal(dayWindow({...base,now:545}).live,115);
a.equal(dayWindow({...base,date:monday}).total,40);
a.equal(dayWindow({...base,limit:150}).total,140);
a.equal(dayWindow({...base,options:{...routine,specialDate:saturday,special:'休息'}}).total,0);
a.equal(dayWindow({...base,options:{...routine,specialDate:saturday,special:'17:00-18:00'}}).total,50);
for(const s of ['08:61-09:00','12:00-12:00','13:00-13:35,13:30-14:00','-','25:00-26:00']){
 a.throws(()=>dayWindow({...base,options:{...routine,sunday:s}}));
}
const paper={id:'p',name:'数学整卷',plan:60,whole:true};
const fixture={routine,today:sunday,start:570,budget:140,tasks:[paper]};
a.equal(guide(fixture).kind,'plan');
a.equal(guide({...fixture,today:saturday,start:540}).id,'p');
a.equal(guide({...fixture,start:960}).kind,'plan');
a.match(guide({...fixture,start:960}).name,/返校/);
a.match(guide({...fixture,start:650}).name,/15:00/);
a.equal(guide({...fixture,start:960,tasks:[{...paper,status:'running'}]}).kind,'active');
a.equal(guide({...fixture,start:570,tasks:[{id:'a',name:'补课',time:'09:20',plan:50,fixed:true},paper]}).name,'补课');
a.equal(plan(fixture).study,0);
a.equal(plan({...fixture,today:saturday,start:530}).budget,0);
const taken=[{segments:[{date:sunday,start:570,end:600},{date:monday,start:1200,end:1230}],used:45,date:sunday}];
a.deepEqual(phaseLoad(taken).blocks,{[monday]:[[1215,1230]]});
const phase={routine,start:sunday,due:sunday,minutes:70,daily:90,today:sunday,now:550};
const parts=phases(phase);
a.deepEqual(parts.map(x=>[x.time,x.minutes]),[['09:30',35],['15:00',35]]);
a.throws(()=>phases({...phase,minutes:71}));a.throws(()=>phases({...phase,now:650}));
a.throws(()=>phases({...phase,minutes:45,existing:[{fixed:true,time:'09:20',plan:60,date:sunday}]}));
a.throws(()=>phases({...phase,minutes:40,existing:[{plan:45,used:12,date:sunday}]}));

for(let k=0;k<361;k++){
 const now=500+2*k;
 const f=dayWindow({...base,now,blocks:[[562,617],[588,645],[884,932]]});
 a.equal(f.total,f.slots.reduce((n,[x,y])=>n+y-x,0));a.ok(f.live<=f.total);
 a.ok(f.slots.every(([x,y])=>x>=now&&y>x&&y<=990&&(y<=562||x>=645)&&(y<=884||x>=932)));
 if(f.total>0){
  const minutes=Math.min(120,f.total);if(minutes<2)continue;
  const rows=phases({...phase,start:saturday,due:saturday,today:saturday,now,minutes,daily:120,existing:[{date:saturday,fixed:true,time:562,plan:55},{date:saturday,fixed:true,time:588,plan:57},{date:saturday,fixed:true,time:884,plan:48}]});
  a.equal(rows.reduce((n,p)=>n+p.minutes,0),minutes);
  for(const p of rows){const [h,m]=p.time.split(':').map(Number);const start=h*60+m;a.ok(f.slots.some(([x,y])=>start>=x&&start+p.minutes<=y));}
 }
}
console.log('SLOTS_OK weekend, school, special date, handoff, whole papers, partial work, 361 minute boundaries');
}

const {phases}=SHStudySchedule;
const dailyGoal={start:'2026-12-28',due:'2027-01-03',today:'2026-12-27',daily:40,minutes:105,perDay:15};
const dailyParts=phases(dailyGoal);
a.equal(dailyParts.length,7);
a.equal(dailyParts[0].date,'2026-12-28');
a.equal(dailyParts[6].date,'2027-01-03');
a.ok(dailyParts.every(x=>x.minutes===15));
a.throws(()=>phases({...dailyGoal,due:'2027-01-02'}),/连续 7 天/);
a.throws(()=>phases({...dailyGoal,existing:[{date:'2026-12-30',plan:30}]}),/12-30 只能排 10 分钟/);
a.throws(()=>phases({...dailyGoal,today:'2026-12-29'}),/12-28 只能排 0 分钟/);
a.throws(()=>phases({...dailyGoal,perDay:-1}));
const twoLongDays=phases({...dailyGoal,daily:100,minutes:150,perDay:75});
for(const d of ['2026-12-28','2026-12-29'])a.equal(twoLongDays.filter(x=>x.date===d).reduce((s,x)=>s+x.minutes,0),75);
a.ok(twoLongDays.every(x=>x.minutes<=45));
console.log('Daily cadence PASS: no missed, merged or shifted days, cross year, overload and manual capacity.');
