// In-app, offline. No student data or remote calls.
(function(){
'use strict';
const courses=[
['物理','斜面受力','a = g (sin θ − μ cos θ)','质量 2 kg 的物块正在沿固定斜面向下滑。取 g = 10 m/s²，忽略空气阻力。图中箭头只表示真实作用力。',
['选物块为研究对象。重力竖直向下，支持力垂直斜面，滑动摩擦力沿斜面向上。','取沿斜面向下为正。垂直斜面方向没有加速度，N = mg cos θ。','沿斜面列式 mg sin θ − μN = ma。代入 N 并约去 m，得到上式。负值表示此刻在减速。'],
'坡度不变，物块质量加倍，加速度怎样变化？',['加倍','不变','减半'],1,'重力分量和摩擦力都按质量同比增加，合力除以质量的结果不变。'],
['物理','匀变速位移','x = v₀t + at² / 2','直线运动且加速度恒定。速度可以带负号，求的是位移。',
['速度随时间呈线性变化，末速度 v = v₀ + at。','速度图与时间轴之间的有向面积给出位移，平均速度是 (v₀ + v) / 2。','将末速度代入 x = (v₀ + v)t / 2，合并同类项。'],'从静止开始，加速度 2 m/s²，3 秒内位移是多少？',['3 m','6 m','9 m'],2,'代入 0 + 2 × 3² / 2，得到 9 m。'],
['物理','动能定理','W合 = ½mv² − ½mv₀²','先在恒定合力、直线运动下推导。一般情形可分成很短的小段求和。',
['合力做功 W合 = Fx，F 为沿正方向的有符号分量。','用 F = ma 和 v² − v₀² = 2ax 消去 a 和 x 的乘积。','各段动能变化相加，中间状态相消，只剩末态减初态。'],'2 kg 物体从 4 m/s 减至 2 m/s，合力做功是多少？',['−12 J','12 J','−4 J'],0,'½ × 2 × (4 − 16) = −12 J。'],
['物理','串联等效电阻','R = R₁ + R₂','两只欧姆电阻串联，导线电阻忽略。',
['同一支路电流均为 I。','总电压 U = U₁ + U₂ = IR₁ + IR₂。','比较 U = IR，得到等效电阻之和。'],'2 Ω 和 4 Ω 串联接 12 V 电源，电流多大？',['6 A','2 A','3 A'],1,'电流为 12 / (2 + 4) = 2 A。'],
['数学','二次函数顶点','y = a(x − h)² + k','配方法把一般式转换成可直接看出图像平移量的顶点式。下图固定 a = 1。',
['对 ax² + bx + c 提取二次项系数 a，其中 a ≠ 0。','括号内加上再减去 (b / 2a)²，得到 a(x + b / 2a)² + c − b² / 4a。','比较系数得到 h = −b / 2a，k = c − b² / 4a。顶点坐标为 (h, k)。'],'y = x² − 4x + 3 的顶点是？',['(−2, −1)','(2, 3)','(2, −1)'],2,'配方得到 (x − 2)² − 1。'],
['数学','等差数列求和','Sₙ = n(a₁ + aₙ) / 2','等差数列首尾配对，每对的和都一样。',
['按正序写一遍，再按倒序写一遍。','上下相加，第 k 对是 aₖ + aₙ₊₁₋ₖ = 2a₁ + (n − 1)d。','一共有 n 对，得到两倍的和，最后除以 2。'],'3，7，11，…，39 的和是多少？',['210','189','231'],0,'共 (39 − 3) / 4 + 1 = 10 项，首尾和 42。'],
['数学','余弦定理','c² = a² + b² − 2ab cos C','边 a、b 夹角为 C，对边是 c。',
['从夹角顶点引向两端的向量 u、v 的模为 a、b。','对边长度等于 |u − v|。平方展开为 u·u + v·v − 2u·v。','代入 u·v = ab cos C。直角时余弦为零，退化为勾股定理。'],'a = 3，b = 4，C = 60°，c² 等于？',['25','13','37'],1,'9 + 16 − 24 × ½ = 13。'],
['数学','导数与切线','f′(x) = 2x　当 f(x) = x²','导数给出曲线上一点的切线斜率。',
['取横坐标 x 与 x + h 的两点，h ≠ 0。','割线斜率为 [(x + h)² − x²] / h = 2x + h。','令 h 趋向于 0，斜率趋向 2x。'],'曲线 y = x² 在 (2, 4) 处的切线为？',['y = 2x','y = 4x + 4','y = 4x − 4'],2,'斜率 4，点斜式为 y − 4 = 4(x − 2)。'],
['化学','溶液稀释','c₁V₁ = c₂V₂','同一种溶质只加溶剂，溶质没有损失，也不发生反应。示例取 100 mL 原液。',
['物质的量浓度定义为 c = n / V，V 是溶液总体积。','稀释前后溶质的物质的量保持不变，n₁ = n₂。','因此 c₁V₁ = c₂V₂，两侧体积单位须统一。V₂ 是最终总体积。'],'0.5 mol/L 原液 100 mL，稀释至 250 mL，浓度为？',['0.2 mol/L','0.25 mol/L','1.25 mol/L'],0,'0.5 × 100 / 250 = 0.2 mol/L。'],
['化学','质量与粒子数','N = (m / M) Nₐ','先确认所数的微粒是分子、离子还是原子。',
['摩尔质量 M = m / n，所以 n = m / M。','每摩尔选定的微粒含 Nₐ 个，N = nNₐ。','代入 n，并统一 g 与 g/mol，得到微粒数。'],'取水的摩尔质量 18 g/mol，9 g 水含多少氢原子？',['0.5 Nₐ','1 Nₐ','2 Nₐ'],1,'0.5 mol 水分子，每个水分子含两个氢原子。'],
['化学','化学平衡','K = c(C)² / [c(A)c(B)]','以理想稀溶液中的 A + B ⇌ 2C 为例，温度保持不变。',
['反应商按化学计量数写幂次，生成物在分子、反应物在分母。','反应达到平衡时，正逆反应速率相等，浓度不再变化，此时 Q = K。','若某时刻 Q 小于 K，反应向正方向净进行，直至恢复平衡。'],'若 c(A) = c(B) = 1，c(C) = 2，均为平衡浓度，K 是多少？',['1','2','4'],2,'生成物的系数是 2，浓度要平方。'],
['英语','长句拆解','先找主干，再还原从句','The notes that I wrote after class helped me notice what I had missed.',
['先找谓语 helped，主语是 The notes。','that I wrote after class 修饰 notes，说明是什么笔记。','notice 的宾语是 what I had missed。全句意为课后写的笔记帮我发现了遗漏之处。'],'主句的谓语是什么？',['helped','wrote','missed'],0,'去掉修饰 notes 的从句，仍能读出 The notes helped me notice …。'],
['语文','阅读证据','细节 → 变化 → 含义','“刚进站时，他把车票折了又折。广播响起，他摊平车票，把折痕一寸寸按下去。”',
['圈出前后的动作，“折了又折”和“摊平、按下去”。','结合广播响起这一时间节点，观察动作方向发生的变化。','从反复折叠到主动整理，可以推断人物从犹豫走向准备行动。答案要能回到文本中找到依据。'],'哪一项能从原文直接确认？',['他决定永远离开','广播后他摊平车票','他正赶去上学'],1,'其余选项都添加了文中没有交代的信息。'],
['地理','等高线判读','坡度 = 相对高度 / 水平距离','同一比例尺、等高距相同的地形图里，看相同高差对应的水平距离。',
['先读高程标注，再数间隔，避免把线条数当作间隔数。','图上距离乘以比例尺分母，换成实际水平距离。','同一高差下，水平距离越短，坡越陡。图中甲乙均爬升 100 m。'],'甲走水平 200 m，乙走水平 400 m，哪条坡更陡？',['一样陡','乙','甲'],2,'甲坡度 0.5，乙坡度 0.25。'],
["物理","动量与冲量","F合 Δt = m(v₂ − v₁)","合力恒定、质量不变。先规定正方向，反弹后速度可能为负。",["由牛顿第二定律得 F合 = ma。","恒力作用下 a = (v₂ − v₁) / Δt。","乘以时间得到冲量。合力变化时可改用平均合力。"],"1 kg 球沿正方向以 3 m/s 运动，反弹速度为 −2 m/s，合冲量是多少？",["−5 N·s","−1 N·s","5 N·s"],0,"末动量减初动量为 −2 − 3 = −5 N·s。"],
["物理","平抛运动","y = gx² / (2v₀²)","水平抛出，忽略空气阻力。以抛出点为原点，向下为正。",["水平方向匀速，x = v₀t。","竖直方向初速度为零，y = gt²/2。","用 t = x/v₀ 代入竖直位移，消去时间。"],"同一高度水平抛出，初速度变为两倍，落地时间怎样变化？",["减半","不变","加倍"],1,"下落时间只取决于高度和 g。"],
["数学","等比数列求和","Sₙ = a₁(1 − qⁿ)/(1 − q)","公比 q ≠ 1。若 q = 1，直接用 n a₁。",["写出 Sₙ = a₁ + a₁q + … + a₁qⁿ⁻¹。","将等式两边乘 q，并用原式减去新式。","中间各项抵消，得到 (1 − q)Sₙ = a₁(1 − qⁿ)。"],"首项 2，公比 3，前四项和是多少？",["54","80","81"],1,"2 + 6 + 18 + 54 = 80。"],
["数学","条件概率","P(A|B) = P(A∩B) / P(B)","已知 B 发生且 P(B) > 0，先缩小样本空间。",["等可能情形下，新样本空间只有 B 中的结果。","有利结果是 A 与 B 同时发生的结果。","两种结果数分别除以原样本总数，得到概率之比。"],"掷公平六面骰，已知点数是偶数，大于 3 的概率是多少？",["1/2","1/3","2/3"],2,"偶数只有 2、4、6，其中 4 和 6 大于 3。"],
["化学","混合溶液浓度","c = (c₁V₁ + c₂V₂) / V混","同种溶质混合且不反应。体积均用 L，取混合后实测总体积。",["两份溶液分别含有 c₁V₁ 和 c₂V₂ 摩尔溶质。","混合后溶质总量等于二者之和。","除以混合后溶液体积，避免直接把浓度相加。"],"等体积的 1 mol/L 和 3 mol/L 溶液混合，假设体积可加，结果是多少？",["2 mol/L","3 mol/L","4 mol/L"],0,"总量为 4V mol，总体积为 2V L。"],
["化学","平衡转化率","α = (n₀ − n平) / n₀","同一反应物的起始量 n₀ 大于零。",["先确定求哪种反应物的转化率。","由起始量减平衡剩余量得到消耗量。","除以该反应物起始量，用百分数表示。"],"初始 0.8 mol，平衡剩余 0.2 mol，转化率是多少？",["25%","60%","75%"],2,"消耗 0.6 mol，占原来的 75%。"],
["物理","磁场中的圆周运动","r = mv / (qB)","带电粒子垂直射入匀强磁场，忽略重力。示例取比荷 q/m = 10⁸ C/kg，拖动速度 v 与磁感应强度 B 观察轨道半径。",["洛伦兹力始终与速度方向垂直，只改变速度方向，不做功。","洛伦兹力提供向心力：qvB = mv² / r。","化简得半径 r = mv / (qB)，周期 T = 2πm / (qB) 与速度大小无关。"],"同一粒子垂直进入同一匀强磁场，速率加倍时，轨道半径和周期如何变化？",["半径加倍，周期不变","半径和周期都加倍","半径不变，周期减半"],0,"r 与 v 成正比，T = 2πm / (qB) 不含 v。"],
["数学","导数与函数极值","f′(x₀) = 0 且左右异号","可导函数在极值点处导数为零，但导数为零不一定是极值点。",["先求定义域，再解 f′(x) = 0 找到驻点 x₀。","检验 x₀ 两侧 f′(x) 的符号：左正右负为极大值，左负右正为极小值。","若两侧同号（如 f(x) = x³ 在 x = 0 处），该点不是极值点。"],"函数 f(x) = x³ 在 x = 0 处的情况是？",["极大值点","极小值点","导数为零但不是极值点"],2,"f′(x) = 3x² ≥ 0，在 0 两侧均为正，函数单调递增。"],
["化学","原电池与电子流向","外电路 e⁻：负极 → 正极","以锌片、铜片插入稀硫酸为例，较活泼金属失去电子发生氧化反应。",["锌比铜活泼，作负极，失电子生成 Zn²⁺ 进入溶液。","电子经外电路导线由负极（锌）流向正极（铜），不经过电解质溶液。","溶液中的 H⁺ 移向正极得到电子生成 H₂，电流方向与电子流向相反。"],"锌铜稀硫酸原电池工作时，电子和阳离子的移动方向分别是？",["电子由铜到锌，H⁺ 向负极","电子由锌到铜，H⁺ 向正极","电子经溶液由锌到铜"],1,"电子只走外电路由负向正，电解质溶液中阳离子移向正极。"],
["英语","非谓语作状语","主动 doing · 被动 done · 目的 to do","先找主句主语，判断它与非谓语动词之间是主动还是被动关系。",["看主句主语：若主语发出该动作，用现在分词 doing。","若主语承受该动作，用过去分词 done；表目的时用不定式 to do。","注意逗号后主句主语必须与逻辑主语一致，避免悬垂分词。"],"___ from the top of the hill, the city looks much smaller. 应填？",["Seeing","Seen","To see"],1,"主句主语 the city 与 see 是被动关系，故用过去分词 Seen。"]]
function model(index,a,b){
 const rad=a*Math.PI/180;
 if(index===0)return {normal:20*Math.cos(rad),friction:20*b*Math.cos(rad),acceleration:10*(Math.sin(rad)-b*Math.cos(rad))};
 if(index===4)return {value:x=>(x-a)**2+b};
 if(index===8)return {c:a*100/b};
 if(index===20)return {radius:a/(100*b),periodNs:20*Math.PI/b};
}
window.SHLessons={courses,model};
if(typeof document==='undefined')return;
const retry=new Set();
let retryScope='';
function currentRetryScope(){
 if(window.__studyScope)return String(window.__studyScope);
 const u=window.__shInfo&&window.__shInfo.user?String(window.__shInfo.user).trim():'';
 return u?(':'+u):'';
}
function loadRetry(){
 const sc=currentRetryScope();
 retryScope=sc;
 retry.clear();
 try{
  const raw=localStorage.getItem('study.lesson.retry.v1'+sc);
  const arr=raw?JSON.parse(raw):[];
  if(Array.isArray(arr))for(const n of arr){if(Number.isInteger(n)&&n>=0&&n<courses.length)retry.add(n)}
 }catch(e){}
 if($('Retry')){$('Retry').hidden=!retry.size;$('Retry').textContent='再练错题 · '+retry.size}
}
function saveRetry(){
 try{localStorage.setItem('study.lesson.retry.v1'+retryScope,JSON.stringify([...retry]))}catch(e){}
}
const tabs=[...new Set(courses.map(x=>x[0]))];
const $=id=>document.getElementById('shLab'+id);
let selected=0,step=0;
function mount(){
 if($('Root'))return;
 const root=document.createElement(window.studyMobile?'main':'dialog');
 root.id='shLabRoot';root.className='study-pane';root.setAttribute('aria-label','学科微课');
 root.innerHTML=`<header><div><small>STUDY　/　LAB</small><strong>学科微课</strong></div><button id="shLabClose" aria-label="关闭微课">关闭</button></header>
 <div role="group" aria-label="选择学科" id="shLabTabs"></div><div class="shLab-work"><aside><input id="shLabFind" type="search" placeholder="搜索课题或公式" aria-label="搜索课题或公式"><button id="shLabRetry" hidden></button><div id="shLabList"></div></aside>
 <article id="shLabView"><div class="shLab-kicker" id="shLabNo"></div><h2 id="shLabName"></h2><p id="shLabIntro"></p>
 <section id="shLabVisual"><div id="shLabSvg"></div><div id="shLabSliders"></div><output id="shLabValues"></output></section>
 <h3 id="shLabFormula"></h3><ol id="shLabSteps"></ol><button id="shLabNext" class="study-go">展开第一步</button>
 <section id="shLabTest" hidden><small>CHECK　/　随堂自测</small><h4 id="shLabQ"></h4><div id="shLabChoices"></div><p id="shLabWhy" role="status"></p></section></article></div>`;
 if(!window.studyMobile){
   const shortcuts=document.createElement('div');shortcuts.id='shLabLinks';
   for(const [name,open] of [['互动课堂',()=>window.chrome.webview.postMessage({type:'openMicrocourse'})],['微课工坊',()=>window.__showPage('nextgen')]]){
     const b=document.createElement('button');b.textContent=name;b.onclick=()=>{root.close();open()};shortcuts.append(b);
   }
   root.querySelector('header').insertBefore(shortcuts,root.querySelector('#shLabClose'));
 }
 document.body.append(root);
 $('Retry').onclick=()=>{$('Find').value='';select(retry.values().next().value)};
 if(window.studyMobile)$('Close').hidden=true;else $('Close').onclick=()=>root.close();
 for(const t of tabs){
   const btn=document.createElement('button');btn.textContent=t;btn.onclick=()=>{$('Find').value='';select(courses.findIndex(c=>c[0]===t))};$('Tabs').append(btn)
 }
 $('Find').oninput=()=>list();
 $('Next').onclick=()=>{if(step<3){step++;explain()}else{const t=courses[selected][0];const next=courses.findIndex((c,j)=>j>selected&&c[0]===t);$('Find').value='';select(next<0?courses.findIndex(c=>c[0]===t):next)}};
}
function list(){
 const q=$('Find').value.trim().toLowerCase();
 $('List').replaceChildren();
 courses.forEach((c,j)=>{
    if(q?!c.slice(0,4).join(' ').toLowerCase().includes(q):c[0]!==courses[selected][0])return;
    const b=document.createElement('button');b.setAttribute('aria-current',String(j===selected));
    b.textContent=(q?c[0]+' · ':'')+c[1];b.onclick=()=>select(j);$('List').append(b)
 });
 if(!$('List').childElementCount)$('List').textContent='没有匹配课题，试试“斜面”。'
}
function select(i){
 if(!$('Find').value)$('List').scrollTop=0;
 selected=i;step=0;const c=courses[i];
 for(const b of $('Tabs').children)b.setAttribute('aria-pressed',String(b.textContent===c[0]));
 list();$('No').textContent=c[0]+'　/　'+String(i+1).padStart(2,'0')+'　·　约 3 分钟';
 $('Name').textContent=c[1];$('Intro').textContent=c[3];$('Formula').textContent=c[2];$('View').scrollTop=0;
 $('Q').textContent=c[5];$('Why').textContent='';$('Choices').replaceChildren();
 c[6].forEach((txt,j)=>{const b=document.createElement('button');b.textContent=txt;b.onclick=()=>{
   if(j===c[7])retry.delete(i);else retry.add(i);
   saveRetry();
   $('Retry').hidden=!retry.size;$('Retry').textContent='再练错题 · '+retry.size;
   $('Why').textContent=(j===c[7]?'答对了。':'再想想。')+c[8];for(const x of $('Choices').children)x.removeAttribute('data-state');
   b.dataset.state=j===c[7]?'right':'wrong'};$('Choices').append(b)});
 $('Sliders').replaceChildren();$('Svg').replaceChildren();$('Values').textContent='';
 const settings=({0:[['倾角 θ',0,50,1,30,'°'],['摩擦因数 μ',0,.6,.05,.2,'']],4:[['横移 h',-3,3,.5,1,''],['纵移 k',-3,3,.5,-1,'']],8:[['原液浓度',.1,2,.1,.5,' mol/L'],['最终体积',100,500,10,250,' mL']],20:[['速率 v',1,6,.5,3,'×10⁶ m/s'],['磁感应 B',.2,1,.1,.5,' T']]})[i];
 $('Visual').hidden=!settings&&i!==13;
 if(settings){
   const values=settings.map(x=>x[4]);
   settings.forEach(([name,min,max,stride,value,unit],j)=>{
     const label=document.createElement('label'),v=document.createElement('b'),input=document.createElement('input');
     input.type='range';Object.assign(input,{min,max,step:stride,value});input.setAttribute('aria-label',name);
     v.textContent=value+unit;label.append(name,v,input);$('Sliders').append(label);
     input.oninput=()=>{values[j]=input.valueAsNumber;v.textContent=input.value+unit;draw(i,...values)};
   });draw(i,...values);
 }else if(i===13)draw(i,0,0);
 explain();
}
function explain(){
 $('Steps').replaceChildren();
 for(const str of courses[selected][4].slice(0,step)){const li=document.createElement('li');li.textContent=str;$('Steps').append(li)}
 $('Test').hidden=step!==3;$('Next').textContent=['展开第一步','下一步　2 / 3','最后一步　3 / 3','下一课'][step];
 if(step)$('View').scrollTop=$('View').scrollHeight;
}
function draw(i,a,b){
 const m=model(i,a,b),cos=Math.cos(a*Math.PI/180),sin=Math.sin(a*Math.PI/180);
 let s='',note='';
 const line=(x,y,u,v,color='currentColor')=>`<path d="M${x} ${y} L${u} ${v}" stroke="${color}" stroke-width="1.8" fill="none"/>`;
 const label=(x,y,t,c='currentColor')=>`<text x="${x}" y="${y}" fill="${c}" font-size="13" text-anchor="middle">${t}</text>`;
 if(i===0){
   const arrow=(x,y,t,c)=>{
     if(Math.hypot(x,y)<1)return '';
     const d=Math.atan2(y,x),u=190+x,v=98+y;
     return line(190,98,u,v,c)+line(u,v,u-9*Math.cos(d+.4),v-9*Math.sin(d+.4),c)+line(u,v,u-9*Math.cos(d-.4),v-9*Math.sin(d-.4),c)+label(u+15*Math.cos(d),v+15*Math.sin(d)+4,t,c);
   };
   s=`<g transform="translate(190 98) rotate(${a})"><path d="M-240 17H240" stroke="currentColor" stroke-width="2"/><rect x="-22" y="-17" width="44" height="34" fill="var(--sk-low)" stroke="currentColor"/><path d="M-210 22H210" stroke="currentColor" stroke-dasharray="2 5"/></g>`;
   s+=arrow(0,68,'G','var(--sk-a)')+arrow(m.normal*3.4*sin,-m.normal*3.4*cos,'N','var(--sk-b)')+arrow(-m.friction*3.4*cos,-m.friction*3.4*sin,'f','var(--sk-c)')+'<circle cx="190" cy="98" r="3" fill="currentColor"/>';
   note='支持力 '+m.normal.toFixed(1)+' N　摩擦力 '+m.friction.toFixed(1)+' N　加速度 '+m.acceleration.toFixed(2)+' m/s²';
 }else if(i===4){
   s=line(10,118,370,118)+line(190,10,190,184);
   const points=Array.from({length:181},(_,j)=>{const x=(j-90)/15;return (190+x*30)+','+(118-m.value(x)*16)}).join(' ');
   s+='<polyline points="'+points+'" stroke="var(--sk-a)" stroke-width="2.5" fill="none"/><circle cx="'+(190+a*30)+'" cy="'+(118-b*16)+'" r="4" fill="var(--sk-b)"/>';
   s+=label(362,134,'x')+label(178,16,'y');note='顶点 ('+a+', '+b+')　对称轴 x = '+a;
 }else if(i===8){
   [100,b].forEach((v,j)=>{const x=j?242:48,y=158-v*.25;s+=`<path d="M${x} 22v136h90V22" fill="none" stroke="currentColor" stroke-width="2"/><rect x="${x+2}" y="${y}" width="86" height="${158-y}" fill="var(--sk-b)" opacity="${.15+.8*100/v}"/>`+label(x+45,180,v+' mL')});s+=label(190,100,'→');note='溶质量 '+(a*.1).toFixed(2)+' mol　稀释后 '+m.c.toFixed(3)+' mol/L';
 }else if(i===20){
   const px=Math.min(78,Math.max(18,m.radius*260));
   for(let gx=50;gx<=330;gx+=70)for(let gy=36;gy<=164;gy+=64)s+=label(gx,gy,'×','var(--sk-low)');
   s+=`<circle cx="190" cy="98" r="${px.toFixed(1)}" fill="none" stroke="var(--sk-a)" stroke-width="2.2"/><circle cx="${(190+px).toFixed(1)}" cy="98" r="4" fill="var(--sk-b)"/>`+line(190,98,190+px,98,'var(--sk-c)')+label(190+px/2,92,'r','var(--sk-c)');
   note='轨道半径 r = '+(m.radius*100).toFixed(2)+' cm　周期 T = '+m.periodNs.toFixed(1)+' ns（与 v 无关）';
 }else{s=line(33,149,33,35)+line(33,149,350,149)+line(33,35,192,149,'var(--sk-a)')+line(33,35,350,149,'var(--sk-b)')+label(93,114,'甲')+label(259,103,'乙')+label(192,172,'200 m')+label(337,172,'400 m');note='纵向高差均为 100 m · 横向按水平距离比较'}
 $('Svg').innerHTML='<svg viewBox="0 0 380 196" role="img" aria-label="'+courses[i][1]+'示意图">'+s+'</svg>';$('Values').textContent=note;
}
window.openLessons=function(){mount();loadRetry();if(!window.studyMobile&&!$('Root').open)$('Root').showModal();$('Find').value='';select(selected)};
window.addEventListener('study:account-change',()=>{if($('Root'))loadRetry()});
if(window.studyMobile==='lessons')window.openLessons();
})();
