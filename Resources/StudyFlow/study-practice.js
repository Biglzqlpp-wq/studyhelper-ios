// 统一使用题目 ID 关联题库、地图、计时和复做。未配置标准答案的题不参与限时判分。
(function(root){
'use strict';
const layers=['洋流','气压带','季风','气候','降水','日照','地形','交通','人文'];
const keys=[/洋流|寒流|暖流|漂流|海流|上升流|渔场/,/气压带|风带|环流|信风|西风带|气压|高压脊|低压槽/,
 /季风|冬季风|夏季风|海陆热力/,/气候|气温|热带草原|荒漠|自然带|地域分异/,/降水|水循环|锋面|雨季|迎风坡|雨带|水汽|水文/,
 /晨昏|昼夜|昼长|正午太阳|太阳高度|地方时|直射|地球运动|黄赤交角|光照|日照|太阳辐射|北京时间|日出|日落/,
 /地形|地貌|地势|地表形态|等高线|海拔|褶皱|断层|山脉|岩石|内外力|沉积|侵蚀/,/交通|铁路|通道|航运|高铁|高速公路/,/人文|人口|产业|城市|城镇化|区位/];
const atlas=[{"id":"atlas-0-0","topic":0,"subject":"地理","type":"single","stem":"同一纬度附近，一股洋流比两侧海水更冷，应如何判断？","knowledge":["洋流"],"options":[{"k":"A","v":"寒流"},{"k":"B","v":"暖流"},{"k":"C","v":"只能看它向北还是向南"}],"answer":"A","analysis":"暖寒看水温与流经海区的相对关系。南北半球里，向北不一定都是流向高纬。"},{"id":"atlas-0-1","topic":0,"subject":"地理","type":"single","stem":"日本暖流沿日本东侧大致流向哪里？","knowledge":["洋流"],"options":[{"k":"A","v":"西南"},{"k":"B","v":"东北"},{"k":"C","v":"正西"}],"answer":"B","analysis":"先看箭头，再看纬度。它把低纬热量带向较高纬。"},{"id":"atlas-0-2","topic":0,"subject":"地理","type":"single","stem":"秘鲁沿岸上升流最直接带来什么？","knowledge":["洋流"],"options":[{"k":"A","v":"深层营养盐"},{"k":"B","v":"暖湿气流"},{"k":"C","v":"陆地泥沙"}],"answer":"A","analysis":"底层水上升带来营养盐，有利于浮游生物繁殖，渔业资源丰富。"},{"id":"atlas-1-0","topic":1,"subject":"地理","type":"single","stem":"北半球由 1 月到 7 月，理想气压带整体如何移动？","knowledge":["气压带"],"options":[{"k":"A","v":"向南"},{"k":"B","v":"向北"},{"k":"C","v":"固定不动"}],"answer":"B","analysis":"太阳直射点整体北移，近地面气压带、风带也随之大致北移。"},{"id":"atlas-1-1","topic":1,"subject":"地理","type":"single","stem":"副热带高压带控制下，天气为何往往干燥？","knowledge":["气压带"],"options":[{"k":"A","v":"盛行上升气流"},{"k":"B","v":"盛行下沉气流"},{"k":"C","v":"全年气温低"}],"answer":"B","analysis":"空气下沉增温，相对湿度降低，较难凝结成云。"},{"id":"atlas-1-2","topic":1,"subject":"地理","type":"single","stem":"北半球中纬度近地面盛行西风的常见风向是？","knowledge":["气压带"],"options":[{"k":"A","v":"东北风"},{"k":"B","v":"东南风"},{"k":"C","v":"西南风"}],"answer":"C","analysis":"由副热带高压带吹向副极地低压带的气流向右偏转。"},{"id":"atlas-2-0","topic":2,"subject":"地理","type":"single","stem":"南亚夏季，从阿拉伯海吹向印度半岛的风称为？","knowledge":["季风"],"options":[{"k":"A","v":"东南风"},{"k":"B","v":"东北风"},{"k":"C","v":"西南风"}],"answer":"C","analysis":"风向以风的来向命名。箭头指向东北，风来自西南。"},{"id":"atlas-2-1","topic":2,"subject":"地理","type":"single","stem":"冬季东亚大陆和邻近海洋相比，近地面气压一般如何？","knowledge":["季风"],"options":[{"k":"A","v":"较高"},{"k":"B","v":"较低"},{"k":"C","v":"完全相同"}],"answer":"A","analysis":"冬季大陆降温更快，近地面形成冷高压，气流从陆地吹向海洋。"},{"id":"atlas-2-2","topic":2,"subject":"地理","type":"single","stem":"同一座山在湿润夏季风影响下，哪侧更易发生地形雨？","knowledge":["季风"],"options":[{"k":"A","v":"背风坡"},{"k":"B","v":"迎风坡"},{"k":"C","v":"与坡向无关"}],"answer":"B","analysis":"迎风坡的水汽随地形被迫抬升，冷却凝结后容易产生降水。"},{"id":"atlas-3-0","topic":3,"subject":"地理","type":"single","stem":"罗马和珀斯都属于地中海气候，哪一点相同？","knowledge":["气候"],"options":[{"k":"A","v":"都在 7 月少雨"},{"k":"B","v":"都在当地夏季少雨"},{"k":"C","v":"都在当地夏季多雨"}],"answer":"B","analysis":"两地分处南北半球，同月的季节相反，但本地夏季均偏干。"},{"id":"atlas-3-1","topic":3,"subject":"地理","type":"single","stem":"重庆夏季暖湿、冬季较温和，属于哪类气候？","knowledge":["气候"],"options":[{"k":"A","v":"温带海洋性气候"},{"k":"B","v":"地中海气候"},{"k":"C","v":"亚热带季风气候"}],"answer":"C","analysis":"重庆位于我国南方季风区，降水集中在暖季。"},{"id":"atlas-3-2","topic":3,"subject":"地理","type":"single","stem":"地中海沿岸的冬雨主要与什么有关？","knowledge":["气候"],"options":[{"k":"A","v":"盛行西风"},{"k":"B","v":"东北信风"},{"k":"C","v":"副热带高压"}],"answer":"A","analysis":"冬半年气压带风带向低纬移动，西风为地中海沿岸带来水汽。"},{"id":"atlas-4-0","topic":4,"subject":"地理","type":"single","stem":"香港和珀斯的雨量高峰都在 6、7 月附近，能推断什么？","knowledge":["降水"],"options":[{"k":"A","v":"两地都在夏季多雨"},{"k":"B","v":"两地都在冬季多雨"},{"k":"C","v":"月份相近，当地季节不同"}],"answer":"C","analysis":"香港是北半球，珀斯是南半球。先判断半球，再判断雨热组合。"},{"id":"atlas-4-1","topic":4,"subject":"地理","type":"single","stem":"比较南北半球的雨热组合，第一步应做什么？","knowledge":["降水"],"options":[{"k":"A","v":"只看峰值是否在 7 月"},{"k":"B","v":"先确定各站当地的季节"},{"k":"C","v":"只比较年降水总量"}],"answer":"B","analysis":"两个半球季节相反，相同的公历月份对应不同的冷热季。"},{"id":"atlas-4-2","topic":4,"subject":"地理","type":"single","stem":"从一座气象站的多年平均月降水图，能直接判断什么？","knowledge":["降水"],"options":[{"k":"A","v":"明天是否有雨"},{"k":"B","v":"某日的最大雨强"},{"k":"C","v":"多年平均的年内分配"}],"answer":"C","analysis":"多年均值刻画气候特点，不能代替逐日天气或某场暴雨记录。"},{"id":"atlas-5-0","topic":5,"subject":"地理","type":"single","stem":"北半球夏至附近，由赤道往北走，昼长大致怎样变化？","knowledge":["日照"],"options":[{"k":"A","v":"逐渐变长，直至极昼"},{"k":"B","v":"逐渐变短，直至极夜"},{"k":"C","v":"全球都是 12 小时"}],"answer":"A","analysis":"太阳直射北半球，越往北昼弧占纬线的比例越大。进入极昼区后，昼长约 24 小时。"},{"id":"atlas-5-1","topic":5,"subject":"地理","type":"single","stem":"同一天同一纬度的两地，忽略地形和大气差异，白昼时长怎样？","knowledge":["日照"],"options":[{"k":"A","v":"东边更长"},{"k":"B","v":"基本相同"},{"k":"C","v":"西边更长"}],"answer":"B","analysis":"昼长由纬度和太阳赤纬决定。经度不同主要影响日出发生的时刻。"},{"id":"atlas-5-2","topic":5,"subject":"地理","type":"single","stem":"北京时间 12 时，重庆的地方平太阳时约为几点？","knowledge":["日照"],"options":[{"k":"A","v":"11 时 06 分"},{"k":"B","v":"12 时 54 分"},{"k":"C","v":"12 时整"}],"answer":"A","analysis":"重庆约 106.55°E，在东八区中央经线以西约 13.45°，每度差约 4 分钟。"},{"id":"atlas-6-0","topic":6,"subject":"地理","type":"single","stem":"沿青藏高原到四川盆地的剖面，总体地势如何？","knowledge":["地形"],"options":[{"k":"A","v":"东高西低"},{"k":"B","v":"西高东低"},{"k":"C","v":"从西到东一直平坦"}],"answer":"B","analysis":"先比较剖面两端的高度，再辨认中间横断山区的起伏。"},{"id":"atlas-6-1","topic":6,"subject":"地理","type":"single","stem":"把起伏从 12 倍调到 36 倍，哪些量保持不变？","knowledge":["地形"],"options":[{"k":"A","v":"实际高差和水平距离"},{"k":"B","v":"画面中的坡度"},{"k":"C","v":"山脊的视觉高度"}],"answer":"A","analysis":"垂直夸张只用于辅助看清起伏，取样和测距仍沿用同一份数据。"},{"id":"atlas-6-2","topic":6,"subject":"地理","type":"single","stem":"为什么格网剖面的最高点通常低于山峰实测海拔？","knowledge":["地形"],"options":[{"k":"A","v":"山峰正在快速降低"},{"k":"B","v":"高度读数使用英尺"},{"k":"C","v":"一个网格概括一片区域"}],"answer":"C","analysis":"地形数据有采样间隔和滤波，格网未必正好穿过尖锐的峰顶。"},{"id":"atlas-7-0","topic":7,"subject":"地理","type":"single","stem":"重庆向下游运送大批低时效矿石，两端有码头，优先考虑哪种方式？","knowledge":["交通"],"options":[{"k":"A","v":"航空"},{"k":"B","v":"内河水运"},{"k":"C","v":"高铁客运"}],"answer":"B","analysis":"大批量、低时效、两端临水，水运的低单位运费更有优势。"},{"id":"atlas-7-1","topic":7,"subject":"地理","type":"single","stem":"穿越川黔山地的铁路常用桥隧，主要是为了什么？","knowledge":["交通"],"options":[{"k":"A","v":"控制坡度、缩短绕行"},{"k":"B","v":"增加沿线弯道"},{"k":"C","v":"缩小列车载重"}],"answer":"A","analysis":"桥梁跨谷、隧道穿山，减少线路的高低起伏和迂回。"},{"id":"atlas-7-2","topic":7,"subject":"地理","type":"single","stem":"成渝高铁提速后，两地之间最直接的变化是什么？","knowledge":["交通"],"options":[{"k":"A","v":"直线距离缩短"},{"k":"B","v":"降雨量增加"},{"k":"C","v":"时间距离缩短"}],"answer":"C","analysis":"高铁提高通达性，改变的是出行时间而非地理位置。"},{"id":"atlas-8-0","topic":8,"subject":"地理","type":"single","stem":"重庆主城区组团分布，首先应在地形图上找什么？","knowledge":["人文"],"options":[{"k":"A","v":"年降水量"},{"k":"B","v":"海陆位置"},{"k":"C","v":"山岭与河谷"}],"answer":"C","analysis":"山岭和河流分隔建设用地，城市在谷地、台地和河岸分组团发展。"},{"id":"atlas-8-1","topic":8,"subject":"地理","type":"single","stem":"汽车零部件企业靠近整车厂，最直接的收益是什么？","knowledge":["人文"],"options":[{"k":"A","v":"消除市场竞争"},{"k":"B","v":"降低协作和运输成本"},{"k":"C","v":"增加矿产储量"}],"answer":"B","analysis":"产业集聚有助于缩短供应链距离并提高协作效率。"},{"id":"atlas-8-2","topic":8,"subject":"地理","type":"single","stem":"重庆市 2024 年常住人口城镇化率 72.14%，表示什么？","knowledge":["人文"],"options":[{"k":"A","v":"城镇常住人口占市域常住人口的比例"},{"k":"B","v":"城市用地面积占比"},{"k":"C","v":"当年人口增长率"}],"answer":"A","analysis":"统计对象是全市常住人口，不能据此判断中心城区的人口密度。"}];
const lessonDrills=[{"id":"lesson-tan-0","subject":"数学","knowledge":["切线方程与公切线问题"],"type":"single","stem":"曲线 y=x² 在横坐标 t 处的切线截距是？","answer":"A","options":["−t²","t²","2t"],"analysis":"代入 y−t²=2t(x−t)，展开得 y=2tx−t²。"},{"id":"lesson-tan-1","subject":"数学","knowledge":["切线方程与公切线问题"],"type":"single","stem":"过 (0,−4) 作 y=x² 的切线，两条切线斜率相差多少？","answer":"C","options":["2","4","8"],"analysis":"−t²=−4，所以 t=±2，两条斜率为 ±4。"},{"id":"lesson-param-0","subject":"数学","knowledge":["导数含参分类讨论"],"type":"single","stem":"f(x)=ln x−ax 在 (0,3] 上单调递增，a 的最大值为？","answer":"B","options":["0","1/3","3"],"analysis":"1/x 在右端点取最小值 1/3。"},{"id":"lesson-param-1","subject":"数学","knowledge":["导数含参分类讨论"],"type":"single","stem":"g′(x)=(x−2)²，x=2 是？","answer":"C","options":["极大值点","极小值点","非极值的驻点"],"analysis":"导数为零但不变号。"},{"id":"lesson-sum-0","subject":"数学","knowledge":["错位相减与裂项放缩"],"type":"single","stem":"等差项与 3ⁿ 相乘的数列求和，哪种操作能使中间的等差系数相减？","answer":"A","options":["原和式乘 3 后错位相减","原和式平方","将每项取对数"],"analysis":"乘公比后对齐幂次，端点单独保留。"},{"id":"lesson-sum-1","subject":"数学","knowledge":["错位相减与裂项放缩"],"type":"single","stem":"1/[k(k+3)] 拆成 c(1/k−1/(k+3))，c 等于？","answer":"B","options":["3","1/3","1"],"analysis":"通分后分子是 3c，令 3c=1。"},{"id":"lesson-vieta-0","subject":"数学","knowledge":["椭圆非对称韦达消参"],"type":"single","stem":"实根 u、v 满足 u=−2v，令 S=u+v。积 uv 是？","answer":"C","options":["−S²","2S²","−2S²"],"analysis":"v=−S，u=2S。"},{"id":"lesson-vieta-1","subject":"数学","knowledge":["椭圆非对称韦达消参"],"type":"single","stem":"直线 y=kx+1/2 与椭圆 x²/4+y²=1 的两个交点横坐标之积为？","answer":"A","options":["−3/(1+4k²)","3/(1+4k²)","−4k/(1+4k²)"],"analysis":"联立得 (1+4k²)x²+4kx−3=0，根的积是常数项与二次项系数之比。"},{"id":"lesson-offset-0","subject":"数学","knowledge":["隐零点与极值点偏移"],"type":"single","stem":"f(x)=x−ln x 在正数范围的极小值点横坐标是？","answer":"B","options":["1/e","1","e"],"analysis":"f′(x)=1−1/x 在 1 左侧为负右侧为正。"},{"id":"lesson-offset-1","subject":"数学","knowledge":["隐零点与极值点偏移"],"type":"single","stem":"若 0<a<b 且 a−ln a=b−ln b，则 b−a 等于？","answer":"A","options":["ln(b/a)","ln(ab)","ln(a/b)"],"analysis":"移项可得 b−a=ln b−ln a。"}];
const omitted=new Set(["cq-1937142782", "cq-5f821cc779", "cq-715e3bdec3", "cq-8a48bc7f0a", "cq-8b60fee7ef", "cq-bd83cbc401", "cq-c9de487c07", "cq-ca13980fb0", "cq-d150844b64", "cq-e8813389a1", "cq-f959b5d50c"]);
function topic(q){
 if(q.subject!=='地理')return null;
 if(/^atlas-[0-8]-[0-2]$/.test(q.id))return +q.id[6];
 const knowledge=Array.isArray(q.knowledge)?q.knowledge.join(' '):q.knowledge||'';
 for(const s of [knowledge,q.stem||'']){
  const i=[7,8,0,2,5,6,4,1,3].find(n=>keys[n].test(s));
  if(i!=null)return i;
 }
 return null;
}
const clean=(t,n)=>typeof t==='string'?t.trim().slice(0,n):'';
function normalize(q){
 if(!q||!q.id||omitted.has(q.id)||q.image)return;
 const subject=clean(q.subject,20),id=clean(q.id,110),stem=clean(q.stem,2000),answer=clean(q.answer,1800);
 if(!subject||!id||!stem||!answer||stem!==q.stem.trim()||answer!==q.answer.trim()||
  /如图|图示|图中|图甲|下图|读图完成|据图|右图|图所示|下表|读材料|根据上文|根据上述|回答下列|阅读下面|阅读全文|上图|表中|如下图|如图所示|^（[一二三四]）|^(根据|结合)材料|[<]img|!\[[^\]]*\]\(/.test(stem))return;
 const type=clean(q.type,12)||'single';
 const knowledge=clean(Array.isArray(q.knowledge)?q.knowledge.join(' · '):q.knowledge,100);
 const options=Array.isArray(q.options)?q.options.map((x,i)=>{
  const key=String.fromCharCode(65+i);
  const text=clean(typeof x==='string'?x:x?.v,600);
  const k=clean(x?.k,2).toUpperCase()||key;
  return {k,v:text.replace(new RegExp('^'+key+'[.．、:：)）]\\s*'),'')};
 }):[];
 if(type==='single'){
  if(options.length<2||options.length>6||options.some(x=>!x.v||!/^[A-F]$/.test(x.k))||
    !options.some(x=>x.k===answer)||new Set(options.map(x=>x.k)).size!==options.length||
    new Set(options.map(x=>x.v)).size!==options.length)return;
 }else if(!['fill','solve'].includes(type))return;
 return {id,subject,stem,type,options,answer,knowledge,analysis:clean(q.analysis,2000),topic:topic(q)};
}
// 已答对的题按连续独立完成次数分散复做。刚错的题优先，未见题与同知识点练习交替。
function matchesFocus(q,title){
 if(!title)return true;
 const cleanText=v=>String(v).replace(/\s+/g,'').replace(/^[0-9一二三四五六七八九十]+[.、]/,'').trim();
 const label=cleanText(title), terms=label.split(/[、，,；;·：:（）()／/]/).filter(v=>v.length>=2);
 if(!terms.length)return false;
 const tags=q.knowledge.split(/[·、，,；;：:]/).map(cleanText).filter(t=>t.length>=2);
 const stem=cleanText(q.stem);
 return terms.some(term=>tags.some(tag=>tag===term||tag.includes(term))||stem.includes(term));
}
function pick(input){
 const rows=input.rows||root.SHOfflineBank||[],want=input.topic;
 const byTopic=Number.isInteger(want)&&want>=0&&want<=8;
 const seen=new Set(),history=new Map(),now=input.at;
 const due=new Set(input.missed||[]);
 for(const x of input.attempts||[]){
  if(!x.id||!x.at||x.at>now)continue;
  let info=history.get(x.id);
  if(!info){info={at:x.at,mark:x.mark,slow:x.seconds>x.target,streak:0,broken:false};history.set(x.id,info)}
  if(x.mark!=='ok'||x.assisted)info.broken=true;
  if(!info.broken)info.streak++;
 }
 const values=[];
 const candidates=input.paper?rows:rows.concat(atlas,input.focus?lessonDrills:[]);
 for(const row of candidates){
  const q=normalize(row);
  if(!q||seen.has(q.id)||(!input.paper&&input.subject&&q.subject!==input.subject)||byTopic&&q.topic!==want)continue;
  if(input.single&&q.type!=='single'||!matchesFocus(q,input.focus))continue;
  seen.add(q.id);
  const prior=history.get(q.id);
  let value=q.type==='single'?48:29;
  if(prior){
   const age=(now-prior.at)/86400000;
   const gap=[1,1,3,7,14,28][Math.min(prior.streak,5)];
   value+=prior.mark!=='ok'?75:prior.slow||!prior.streak?24:age>=gap?Math.min(24,age/gap*3):-65;
  }
  if(due.has(q.id.slice(6))&&q.id.startsWith('atlas-'))value+=120;
  if(byTopic&&q.id.startsWith('atlas-'))value+=4;
  values.push({q,value});
 }
 const available=values.length,questions=[];
 const count=Math.min(available,Math.max(1,Math.min(20,Math.floor(+input.count||5))));
 while(questions.length<count){
  if(!input.paper)values.sort((a,b)=>b.value-a.value);
  const q=values.shift().q;
  questions.push(q);
  for(const x of values){
   if(q.knowledge&&x.q.knowledge===q.knowledge)x.value-=12;
   if(x.q.id.startsWith('atlas-')===q.id.startsWith('atlas-'))x.value-=5;
  }
 }
 return {questions,available};
}
root.SHStudyBank=Object.freeze({layers,topic,normalize,pick});
})(typeof globalThis!=='undefined'?globalThis:this);
