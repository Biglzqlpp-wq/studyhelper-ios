const path=require('node:path'),a=require('node:assert/strict');
const base=process.argv[2]||path.join(__dirname,'../../Resources/StudyFlow/');
for(const file of ['study-schedule.js','study-clock.js'])require(path.resolve(base,file));
const {start,frame,digest,act,minutesByDate,invoke}=SHStudyClock;
const t=new Date(2026,11,17,23,59,15).getTime();
let s=start({mode:'free',style:'rounds',rounds:2,minutes:1,rest:1},t,'first');
const doAt=(op,n,x={})=>{s=act({op,at:t+n,session:structuredClone(s),...x});return s};
a.equal(frame(s,t+50).elapsed,50);
doAt('mark',2000);
a.equal(s.splits[0].seconds,2);
doAt('pause',10000);a.equal(frame(s,t+60000).elapsed,10000);
doAt('play',20000);doAt('sync',100000);
a.equal(s.phase,'due');a.equal(s.bank,60000);a.equal(frame(s,t+190000).elapsed,60000);
a.deepEqual(minutesByDate([s]),{'2026-12-17':35000,'2026-12-18':25000});
doAt('next',100000);a.equal(s.phase,'ready');a.equal(s.index,1);
doAt('play',100000);doAt('sync',160000);doAt('next',160000);doAt('play',160000);
doAt('mark',169000);a.equal(s.splits[1].seconds,9);
doAt('finish',220000);
a.equal(s.phase,'finished');a.equal(frame(s,t+220000).total,120000);
a.deepEqual(minutesByDate([s]),{'2026-12-17':35000,'2026-12-18':85000});
const rounds=s;
s=start({mode:'drill',subject:'地理',target:90,count:2,first:6},t,'second');
doAt('mark',130000,{mark:'stuck',note:'坡度'});
a.equal(s.splits[0].number,6);a.throws(()=>doAt('mark',130100));
doAt('pause',140000);doAt('play',145000);
doAt('mark',175000);a.equal(s.splits[1].seconds,40);a.equal(s.phase,'due');
doAt('undo',190000);a.equal(s.phase,'paused');
doAt('play',195000);doAt('mark',200000);a.equal(s.splits[1].seconds,45);
doAt('finish',220000);
const drill=s;
let d=digest({at:t+240000,records:[drill,rounds],daily:{'2026-12-17':15}});
a.equal(d.total,1195000);a.equal(d.missing,3);a.equal(d.stuck,1);a.equal(d.retry,drill.id);
s=start({mode:'drill',numbers:[6],prior:'second',subject:'地理'},t+240000,'redo');
doAt('mark',270000);doAt('finish',270000);
d=digest({at:t+300000,records:[s,drill,rounds]});
a.equal(d.recovered,1);a.equal(d.stuck,0);a.equal(d.attempts,3);
s=start({mode:'evening',budget:40,steps:[{kind:'task',id:'one',name:'数学',minutes:20},{kind:'break',minutes:5},{kind:'geo',name:'地理',minutes:8}]},t,'third');
doAt('linked',0,{base:360000,elapsed:360000});
doAt('linked',1200000,{elapsed:1560000});
doAt('next',1200000);doAt('play',1200000);doAt('next',1500000);doAt('play',1500000);
doAt('finish',2300000);
a.deepEqual(minutesByDate([s]),{'2026-12-18':480000});
a.equal(frame(s,t+2300000).total,1680000);
s=start({mode:'free',minutes:5},t,'fourth');
doAt('extend',475000);a.equal(frame(s,t+485000).elapsed,310000);
doAt('sync',975000);a.equal(s.phase,'due');a.equal(s.bank,600000);
a.equal(JSON.parse(invoke('frame',JSON.stringify({session:s,at:t+990000}))).elapsed,600000);
a.equal(frame(start({mode:'free',style:'up'},t,'fifth'),t+24*3600000).elapsed,6*3600000);
console.log('Clock PASS. Pause, midnight, breaks, countdown, extend, laps, undo, retry, dashboard, native task exclusion, JSON.');
// Shared iOS/Windows deadline allocation, including year rollover, scarce evenings and stale input.
{
 const check=require('node:assert/strict');
 const build=(args)=>JSON.parse(globalThis.SHStudyClock.invoke('phases',JSON.stringify({start:'2026-12-30',due:'2027-01-03',daily:60,minutes:116,...args})));
 const taken={'2026-12-30':60,'2027-01-01':42};
 for(let i=2;i<=198;i++){
  const stages=build({load:taken,minutes:i}), sum={};
  check.equal(stages.reduce((x,s)=>x+s.minutes,0),i);
  for(const row of stages){
   check.ok(row.date>='2026-12-30'&&row.date<='2027-01-03'&&row.minutes>0&&row.minutes<=45);
   sum[row.date]=(sum[row.date]||0)+row.minutes;
   check.ok(sum[row.date]+(taken[row.date]||0)<=60);
  }
 }
 check.throws(()=>build({minutes:199,load:taken}),/还差 1/);
 check.throws(()=>build({due:'2027-02-29'}),/日期/);
 check.throws(()=>build({due:'2026-12-29'}),/截止/);
}

{
 const topics = require(path.resolve(base,'catalog.json'));
 a.equal(new Set(topics.map(t=>t.id)).size,topics.length);
 a.ok(topics.length>200);
 for(const t of topics){
  a.ok(t.subject && t.title && t.sections.length>0);
  for(const link of t.related)a.ok(topics.some(t=>t.id===link));
 }
 require(path.resolve(base,'study-practice.js'));
 const one={id:'fixture',stem:'选出结果',subject:'物理',type:'single',knowledge:['牛顿第二定律'],options:['1','2'],answer:'B'};
 const drill=(subject,focus)=>SHStudyBank.pick({rows:[one],subject,focus,count:1}).available;
 a.equal(drill('物理','牛顿第二定律'),1);
 a.equal(drill('数学','牛顿第二定律'),0);
 a.equal(drill('物理','动量守恒'),0);
 for(let topic=0;topic<9;topic++)a.equal(SHStudyBank.pick({rows:[],subject:'地理',topic}).available,3);
}
