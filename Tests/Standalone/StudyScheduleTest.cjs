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