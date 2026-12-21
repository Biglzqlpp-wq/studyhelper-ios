'use strict';
const {readFileSync}=require('node:fs'), vm=require('node:vm'), path=require('node:path'), a=require('node:assert/strict');
const ctx={window:{}};
vm.runInNewContext(readFileSync(process.argv[2]||path.join(__dirname,'../../Resources/StudyFlow/week-engine.js'),'utf8'),ctx);
const {classify,suggest,ledger}=ctx.window.SHWorkload;
const today='2027-01-02',mix='数学公式过一遍 + 英语单词 30';
const row=(id,m,task='英语单词 30',when=today)=>({id,completedAt:when+' 12:01:02',status:'已完成',task,minutes:m});
a.equal(classify({name:mix}).tags.join('/'),'数学/英语');
a.equal(classify({name:'古诗默写'}).primary,'语文');
a.equal(classify({name:'Unit 4 错词 19',type:'英语'}).primary,'英语');
a.equal(classify({name:'过一遍三角公式 + 求导法则'}).mixed,false);
a.equal(classify({name:mix,subjectLocked:true,subject:'物理'}).primary,'物理');
const records=[row('a',16),row('a',16),row('b',17),row('c',15),row('d',201),
 {...row('e',91),status:'已终止'},row('f',0),row('g',14,mix),
 {...row('h',21),from:'school-v1',schoolMode:'merge',schoolMinutes:8},
 row('i',30,'物理大题 3','2026/12/30'),row('j',10,'化学','2027-02-04'),
 row('k',10,'地理','2026-02-30'),row('l',.4,'数学'),row('m',.4,'数学')];
const manual=[{id:'timer:b',date:today,minutes:17,subject:'英语',source:'timer'},{id:'pen',date:today,subject:'英语',source:'manual',minutes:5}];
const view=ledger({manual,records,today});
a.equal(view.entries.filter(x=>x.subject==='英语'&&x.source==='timer').reduce((t,x)=>x.minutes+t,0),249);
a.equal(view.entries.find(x=>x.subject==='多科待分').minutes,14);
a.equal(view.entries.find(x=>x.source==='school').minutes,29);
a.equal(view.entries.find(x=>x.subject==='数学').minutes,1);
a.equal(view.gaps.join('/'),'物理');a.equal(view.entries.length,6);
const adv=(name,more={})=>suggest({today,records,task:{name,...more}});
a.equal(adv(mix).minutes,0);
a.equal(adv('英语单词30').samples,3);
a.equal(adv('英语单词30').minutes,16);
a.ok(adv('英语单词60').minutes>adv('英语单词30').minutes);
a.equal(adv('物理 · 第15题').samples,0);
a.equal(adv('英语单词 30 分钟').minutes,30);
a.equal(adv('英语 Unit 4 默写').samples,0);
for(let n=1;n<=250;n++){
 const r=adv('物理大题 '+n+' 道');
 a.ok(r.minutes>=3&&r.minutes<=240&&r.min<=r.minutes&&r.minutes<=r.max);
}
console.log('Workload PASS: 3 usable samples, school/AI separation, 250 bounds, year and day checks');

const base=path.dirname(process.argv[2]||path.join(__dirname,'../../Resources/StudyFlow/week-engine.js'));
for (const f of ['study-schedule','study-clock'])require(path.join(base,f+'.js'));
function test(method,payload){return JSON.parse(SHStudyClock.invoke(method,JSON.stringify(payload)));}
const numbers=input=>test('quizNumbers',{input,maxNo:80});
a.deepEqual(numbers('19-1，2 6　７').nos, Array.from({length:19},(_,i)=>i+1));
for(const s of ['1,98','1-9999999999','18-','0 3','a','6//1','-9','1.1'])a.equal(numbers(s).invalid,true);
const morning=x=>test('reviewTime',{date:'2026-12-21',...x}).time;
a.equal(morning({}),'06:40');
a.equal(morning({tasks:[{date:'2026-12-21',time:'06:40',minutes:15}]}),'06:55');
a.equal(morning({date:'2026-12-20'}),'09:00');
a.equal(morning({date:'2026-12-20',routine:{sunday:'09:35-10:35',separateSchool:true}}),'09:35');
a.equal(morning({routine:{specialDate:'2026-12-21',special:'休息'}}),'');
a.equal(morning({tasks:[{date:'2026-12-21',segments:[{date:'2026-12-21',start:390,end:470}]}]}),'');
console.log('Morning review PASS: 19 prompts, malformed ranges, busy slots and school exceptions.');

const title='英语练习单';
const fragments=[{...row('seg1',4.7,title),taskId:'same'},{...row('seg2',4.2,title),taskId:'same'}];
const target=(name,samples=fragments,extra={})=>suggest({today,records:samples,task:{name,...extra}});
const routine=target(title);
a.equal(routine.samples,1);
a.match(routine.reason,/合并 2 段/);
a.match(routine.reason,/上次 9 分/);
a.equal(ledger({today,records:fragments}).entries[0].minutes,9);
a.equal(target(title,[...fragments,{...row('a3',8,title,'2027-01-01'),taskId:'same'}]).samples,2);
a.equal(target(title,[row('q1',8,title),row('q2',9,title)]).samples,2);
a.equal(target('英语卷子',[row('m',4,'英语上传卷子')]).samples,0);
a.ok(target('英语上传卷子').minutes < target('英语整卷').minutes);
a.match(target('地理小本 P32-35').reason,/4页/);
a.match(target('数学第3至5题').reason,/3题/);
a.match(target('英语第 50 页').reason,/1页/);
a.match(target('物理第2、3、3、8题').reason,/3题/);
a.match(target('数学第 27 题').reason,/1题/);
a.match(target('英语阅读 Unit 4').reason,/阅读/);
a.equal(target('英语错词 19').minutes,11);
a.equal(target('数学 1 小时 30 分').minutes,90);
a.equal(target('物理 1.5 小时').minutes,90);
a.equal(target('物理 1小时30题').minutes,60);
a.equal(target('物理 半小时').minutes,30);
a.equal(target('物理 1h30min').minutes,90);
a.equal(target('英语单词 30 分钟').minutes,30);
const task={name:title,id:'t',date:today,kind:'practice',minutes:30,needsEstimate:true};
const preview=q=>ctx.window.SHWeekPreview({days:[{date:today,start:540,end:720}],tasks:[q],workloadRecords:fragments}).days[0].plan[0];
a.equal(preview(task).minutes,routine.minutes);
a.equal(preview(task).estimateHint,routine.reason);
for(const flag of ['locked','started','fixed','manualDuration']){
 const b=preview({...task,[flag]:true});
 a.equal(b.minutes,30);a.equal(b.estimateHint,undefined);
}
a.equal(preview({...task,needsEstimate:false,minutes:17}).minutes,17);
a.equal(preview({...task,name:mix}).minutes,30);
const windowed=[row('we',35,'数学小本','2026-12-27'),row('wd',12,'数学小本','2026-12-28')];
const weekend=target('数学小本',windowed,{date:'2027-01-03'}), weekday=target('数学小本',windowed,{date:'2027-01-04'});
a.ok(weekend.minutes>weekday.minutes);
a.equal(target('英语练习单',[{...row('cut',99,title),interrupted:true}]).samples,0);
console.log('Workload integration PASS: task-day consolidation, page and question ranges, time units, independent notes, flexible week estimates and manual locks');

const goal=(name,records=[])=>target(name,records,{longGoal:true});
a.equal(goal('物理 每天 15 分钟，连续 7 天').minutes,105);
a.equal(goal('英语 每次 20 分钟，共 8 次').minutes,160);
a.equal(goal('英语 每周 1 小时，连续 5 周').minutes,300);
a.equal(goal('物理每天 10 分钟，总计 2 小时').minutes,120);
a.equal(goal('每天背 20 个英语单词').minutes,0);
a.equal(goal('物理每天 10 分钟').minutes,0);
a.equal(goal('数学每周 2 次，每次 20 分钟，4 周').minutes,0);
a.equal(goal('英语长期提高').minutes,0);
a.equal(goal('地理小本 P32-35').minutes,30);
a.equal(goal('数学大题 35 道').minutes,352);
a.equal(goal('数学 5 套卷').minutes,502);
a.equal(goal('数学 32 小时').minutes,1920);
a.equal(goal('数学 99 小时').minutes,0);
a.equal(goal('物理大题 600 道').minutes,0);
a.equal(goal('英语单词30 + 数学大题4道').minutes,0);
const phase=[{...row('s',10,'数学大题 35 道'),type:'长期阶段'},row('s2',12,'数学大题 35 道 · 1/5 · 起步')];
a.equal(goal('数学大题 35 道',phase).samples,0);
a.equal(ledger({today,records:phase}).entries.reduce((sum,x)=>sum+x.minutes,0),22);
a.equal(goal('数学大题 35 道',[row('base',50,'数学大题 10 道')]).samples,1);
console.log('Long goal workload PASS: explicit totals, daily repeats, stage isolation and bounded quantities.');

const cadence=ctx.window.SHWorkload.cadence;
const repeatName='地理每天 15 分钟，连续 7 天';
a.equal(cadence({name:repeatName,minutes:105}).perDay,15);
a.equal(cadence({name:repeatName,minutes:120}).perDay,0);
a.equal(cadence({name:'地理每周 15 分钟，连续 7 周',minutes:105}).perDay,0);
a.equal(cadence({name:'数学每天 5 分钟',minutes:20}).perDay,0);
a.equal(cadence({name:'英语 30 分钟',minutes:30}).perDay,0);
