/* ============================================================
   提高专区 · 模组共享逻辑（boost-core.js）v3
   被 6 个学科模组引用；单科可独立运行，也可被主站 iframe 组合加载。
   v3 新增：
     1) 教材单元选择（window.BOOST_BOOK：版本/册/单元 → 知识点+考点+例题）
     2) B站视频绑定（每单元推荐 UP 主 + 搜索直达）
     3) 资料绑定（localStorage 存 boost-materials-<科>，可粘贴导入/删除/绑定单元）
   保留 v2：测评分级、思维导图、题库轮换、零基础导学分级、判分、TTS。
   依赖约定（data 属性，无框架）：
     body[data-subject]           科目名
     window.BOOST_BOOK            教材数据
     window.BOOST_MIND            思维导图
     window.BOOST_BANK            题库
     #bBookSelects              教材选择器容器
     #bBookPanel                单元面板容器
     #bMaterials                资料绑定容器
   ============================================================ */
(function () {
  'use strict';
  var SUBJ = (document.body && document.body.getAttribute('data-subject')) || '未知科目';
  var KEY = 'boost-progress-' + SUBJ;
  var LVKEY = 'boost-level-' + SUBJ;
  var MKEY = 'boost-materials-' + SUBJ;
  var STATE = { seen: {}, solved: {}, level: '' };
  var LEVELS = { basic: '基础', boost: '提高', challenge: '挑战' };

  function load() {
    try {
      var raw = localStorage.getItem(KEY);
      if (raw) { var o = JSON.parse(raw); if (o && typeof o === 'object') { STATE.seen = o.seen || {}; STATE.solved = o.solved || {}; } }
      var lv = localStorage.getItem(LVKEY);
      if (lv && LEVELS[lv]) STATE.level = lv;
    } catch (e) {}
  }
  function save() {
    try { localStorage.setItem(KEY, JSON.stringify({ seen: STATE.seen, solved: STATE.solved })); } catch (e) {}
    paint();
  }
  function saveLevel(lv) {
    STATE.level = lv;
    try { localStorage.setItem(LVKEY, lv); } catch (e) {}
    paintLevel();
    renderBanks();
  }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); }

  /* ---------- 等级 ---------- */
  function paintLevel() {
    var el = document.getElementById('bLevel');
    if (el) {
      if (STATE.level) { el.textContent = '等级：' + LEVELS[STATE.level]; el.classList.add('on'); }
      else { el.textContent = '等级：未测'; el.classList.remove('on'); }
    }
    var test = document.getElementById('bTest');
    var lvsel = document.getElementById('bLevels');
    if (test) test.hidden = !!STATE.level;
    if (lvsel) lvsel.hidden = !STATE.level;
    document.querySelectorAll('.b-zero').forEach(function (z) {
      var head = z.querySelector('.b-zero-h');
      if (STATE.level === 'basic') { z.classList.add('open'); if (head) head.textContent = '零基础导学（展开）'; }
      else if (STATE.level === 'boost') { z.classList.remove('open'); if (head) head.textContent = '零基础导学（点开）'; }
      else if (STATE.level === 'challenge') { z.classList.add('show'); z.classList.remove('open'); if (head) head.textContent = '零基础导学'; }
    });
  }

  /* ---------- 进度 ---------- */
  function currentDrills() { return document.querySelectorAll('.b-bank .b-drill'); }
  function paint() {
    var drills = currentDrills();
    var total = drills.length;
    var right = 0;
    drills.forEach(function (d) { if (STATE.solved[d.dataset.id] === 'r') right++; });
    var pct = total ? Math.round(right / total * 100) : 0;
    var bar = document.getElementById('bProgressBar');
    if (bar) bar.style.width = pct + '%';
    var txt = document.getElementById('bProgressTxt');
    if (txt) {
      var lv = STATE.level ? (' · ' + LEVELS[STATE.level]) : '';
      txt.textContent = right + ' / ' + total + ' 提高题过关 · ' + pct + '%' + lv;
    }
    document.querySelectorAll('.b-mod[data-mod]').forEach(function (m) {
      var ok = true, any = false;
      m.querySelectorAll('.b-bank .b-drill').forEach(function (d) { any = true; if (STATE.solved[d.dataset.id] !== 'r') ok = false; });
      var chk = m.querySelector('.b-mod-h .chk');
      if (any && ok) {
        if (!chk) { var h = m.querySelector('.b-mod-h'); if (h) { chk = document.createElement('span'); chk.className = 'chk'; chk.textContent = '完成'; h.appendChild(chk); } }
      } else if (chk) chk.remove();
    });
  }

  /* ---------- TTS ---------- */
  var speaking = null;
  function say(btn, text) {
    if (!('speechSynthesis' in window)) { flash(btn, '浏览器不支持语音'); return; }
    try {
      if (speechSynthesis.speaking) { speechSynthesis.cancel(); }
      if (speaking === btn) { speaking = null; btn.classList.remove('speaking'); return; }
      var u = new SpeechSynthesisUtterance(text || '');
      u.lang = 'zh-CN'; u.rate = 0.9; u.pitch = 1;
      var vs = speechSynthesis.getVoices().filter(function (v) { return /zh|Chinese/i.test(v.lang); });
      if (vs.length) u.voice = vs[0];
      u.onstart = function () { speaking = btn; btn.classList.add('speaking'); };
      u.onend = function () { speaking = null; btn.classList.remove('speaking'); };
      u.onerror = function () { speaking = null; btn.classList.remove('speaking'); };
      speechSynthesis.speak(u);
    } catch (e) { flash(btn, '语音不可用'); }
  }
  function flash(btn, msg) {
    var old = btn.textContent; btn.textContent = msg;
    setTimeout(function () { btn.textContent = old; }, 1200);
  }

  /* ---------- 思维导图 ---------- */
  function renderMind() {
    var box = document.getElementById('bMind');
    var data = window.BOOST_MIND;
    if (!box || !data) return;
    var html = '<div class="mind-center">' + esc(data.center) + '</div><div class="mind-branches">';
    (data.branches || []).forEach(function (b) {
      html += '<div class="mind-branch" data-mod="' + esc(b.mod) + '">' +
        '<button class="mind-t" type="button">' + esc(b.t) + '</button><div class="mind-leaves">';
      (b.leaves || []).forEach(function (lf) {
        html += '<button class="mind-leaf" type="button" data-mod="' + esc(b.mod) + '">' + esc(lf) + '</button>';
      });
      html += '</div></div>';
    });
    html += '</div>';
    box.innerHTML = html;
  }
  function jumpToMod(mod) {
    var target = document.querySelector('.b-mod[data-mod="' + mod + '"]');
    if (!target) return;
    target.scrollIntoView({ behavior: 'smooth', block: 'start' });
    target.classList.add('flash');
    setTimeout(function () { target.classList.remove('flash'); }, 1600);
  }

  /* ---------- 题库 ---------- */
  var used = {};
  function hashStr(s) {
    var h = 0, i;
    for (i = 0; i < s.length; i++) { h = (h * 31 + s.charCodeAt(i)) & 0x7fffffff; }
    return h.toString(36);
  }
  function pickQuestions(mod, n) {
    var pool = (window.BOOST_BANK && window.BOOST_BANK[mod]) || [];
    if (!pool.length) return [];
    var key = mod + '|' + (STATE.level || 'basic');
    var lastUsed = used[key] || [];
    var order = STATE.level === 'challenge' ? ['challenge', 'boost', 'basic'] :
                STATE.level === 'boost' ? ['boost', 'challenge', 'basic'] : ['basic', 'boost', 'challenge'];
    var score = {};
    order.forEach(function (lv, i) { score[lv] = i; });
    var sorted = pool.slice().sort(function (a, b) {
      var sa = score[a.lv] == null ? 9 : score[a.lv];
      var sb = score[b.lv] == null ? 9 : score[b.lv];
      return sa - sb;
    });
    var fresh = sorted.filter(function (q) { return lastUsed.indexOf(q.q) < 0; });
    var candidates = fresh.length >= n ? fresh : sorted;
    var picked = candidates.slice(0, n);
    used[key] = picked.map(function (q) { return q.q; });
    return picked;
  }
  function drillHtml(q, i, prefix) {
    var id = 'bq-' + prefix + '-' + hashStr(q.q);
    var opts = q.opts || {};
    var lvName = q.lv === 'basic' ? '基础' : q.lv === 'boost' ? '提高' : '挑战';
    var html = '<div class="b-drill" data-id="' + esc(id) + '" data-answer="' + esc(q.ans) + '">' +
      '<div class="b-drill-h"><span class="tag">' + esc(prefix) + ' ' + (i === 0 ? '01' : '02') + '</span><span class="score">' + lvName + ' · 即时判分</span></div>' +
      '<div class="b-q">' + q.q + '</div><div class="opts">';
    Object.keys(opts).forEach(function (k) {
      html += '<button class="opt" data-k="' + k + '">' + esc(k) + '. ' + opts[k] + '</button>';
    });
    html += '</div><div class="fb" data-why="' + esc(q.why) + '"></div></div>';
    return html;
  }
  function renderBanks() {
    document.querySelectorAll('.b-bank').forEach(function (bank) {
      var mod = bank.getAttribute('data-mod');
      var qs = pickQuestions(mod, 2);
      bank.innerHTML = qs.map(function (q, i) { return drillHtml(q, i, '提高'); }).join('');
    });
    paint();
  }

  /* ---------- 教材选择器 ---------- */
  var BOOK = { sel: null };
  function renderBook() {
    var selBox = document.getElementById('bBookSelects');
    var panel = document.getElementById('bBookPanel');
    var data = window.BOOST_BOOK;
    if (!selBox || !data) return;
    var html = '<span class="bb-ver">' + esc(data.version || '') + '</span>' +
      '<label class="bb-l"><span>册</span><select id="bBookVol"></select></label>' +
      '<label class="bb-l"><span>单元</span><select id="bBookUnit"></select></label>' +
      '<button class="cta" id="bBookOpen">查看本单元</button>';
    selBox.innerHTML = html;
    var volSel = document.getElementById('bBookVol');
    var unitSel = document.getElementById('bBookUnit');
    (data.books || []).forEach(function (bk, i) {
      var o = document.createElement('option'); o.value = i; o.textContent = bk.f; volSel.appendChild(o);
    });
    function fillUnits() {
      var bi = parseInt(volSel.value, 10) || 0;
      unitSel.innerHTML = '';
      (data.books[bi].units || []).forEach(function (u, i) {
        var o = document.createElement('option'); o.value = i; o.textContent = u.u; unitSel.appendChild(o);
      });
      showUnit();
    }
    function showUnit() {
      var bi = parseInt(volSel.value, 10) || 0;
      var ui = parseInt(unitSel.value, 10) || 0;
      var u = data.books[bi].units[ui];
      if (!u || !panel) return;
      var html = '<div class="bb-head"><span class="no">' + esc(u.u.split(' ')[0] || 'UNIT') + '</span><span class="tt">' + esc(u.u) + '</span><span class="ds">' + esc(data.books[bi].f) + '</span></div>';
      html += '<div class="bb-cols">';
      html += '<div class="bb-col"><div class="bb-col-h">知识点</div><div class="bb-kps">';
      (u.kp || []).forEach(function (k) { html += '<span class="bb-kp">' + esc(k) + '</span>'; });
      html += '</div></div>';
      html += '<div class="bb-col"><div class="bb-col-h">题目考点</div><div class="bb-points">';
      (u.points || []).forEach(function (p, i) { html += '<div class="bb-point"><span class="n">' + (i + 1) + '</span>' + esc(p) + '</div>'; });
      html += '</div></div>';
      html += '</div>';
      html += '<div class="bb-sec-h">例题</div><div class="bb-exs">';
      (u.ex || []).forEach(function (q, i) {
        html += drillHtml(q, i, '例题');
      });
      html += '</div>';
      html += '<div class="bb-sec-h">B站视频推荐</div><div class="bb-videos">';
      (u.video || []).forEach(function (v) {
        var kw = encodeURIComponent(v.kw || u.u);
        var upKw = encodeURIComponent(v.up || '');
        html += '<a class="bb-video" target="_blank" rel="noopener" href="https://search.bilibili.com/all?keyword=' + kw + '">' +
          '<b>' + esc(v.up || 'B站搜索') + '</b><span>' + esc(v.kw || u.u) + '</span></a>';
        if (v.up) {
          html += '<a class="bb-video sub" target="_blank" rel="noopener" href="https://search.bilibili.com/upuser?keyword=' + upKw + '">UP主主页</a>';
        }
      });
      html += '</div>';
      panel.innerHTML = html;
      bindDrills(panel);
    }
    volSel.addEventListener('change', fillUnits);
    unitSel.addEventListener('change', showUnit);
    var openBtn = document.getElementById('bBookOpen');
    if (openBtn) openBtn.addEventListener('click', function () { showUnit(); });
    fillUnits();
  }

  /* ---------- 资料绑定 ---------- */
  function materials() {
    try { var a = JSON.parse(localStorage.getItem(MKEY) || '[]'); return Array.isArray(a) ? a : []; } catch (e) { return []; }
  }
  function saveMaterials(a) { try { localStorage.setItem(MKEY, JSON.stringify(a)); } catch (e) {} }
  function renderMaterials() {
    var box = document.getElementById('bMaterials');
    if (!box) return;
    var list = materials();
    var html = '<div class="bm-head"><span class="no">资料</span><b>已绑定资料 · ' + list.length + ' 条</b>' +
      '<button class="cta" id="bmAdd" style="margin-left:auto;">＋ 粘贴导入</button></div>';
    if (!list.length) {
      html += '<div class="bm-empty">还没有资料。点「粘贴导入」，把 AI 生成的讲解 / 老师的归纳贴进来，选好绑定单元即可。</div>';
    } else {
      list.forEach(function (m, i) {
        html += '<div class="bm-item" data-i="' + i + '">' +
          '<div class="bm-item-h"><b>' + esc(m.title || '未命名资料') + '</b>' +
          '<span>' + esc(m.bind || '未绑定单元') + ' · ' + esc(m.at || '') + '</span>' +
          '<button class="bm-del b-sol" data-del="' + i + '">删除</button></div>' +
          '<div class="bm-item-body">' + esc(m.content || '') + '</div></div>';
      });
    }
    html += '<div class="bm-form" id="bmForm" hidden>' +
      '<input id="bmTitle" placeholder="资料标题，如：导数切线 3 步法（AI 生成）">' +
      '<select id="bmBind"></select>' +
      '<textarea id="bmContent" rows="5" placeholder="把 AI 生成或在别处整理的讲解粘贴到这里"></textarea>' +
      '<div style="display:flex;gap:8px;margin-top:6px;"><button class="cta" id="bmSave">保存并绑定</button><button class="b-sol" id="bmCancel">取消</button></div>' +
      '</div>';
    box.innerHTML = html;
    /* 绑定单元下拉 */
    var bindSel = document.getElementById('bmBind');
    if (bindSel && window.BOOST_BOOK) {
      var opt0 = document.createElement('option'); opt0.value = ''; opt0.textContent = '不绑定（全科资料）'; bindSel.appendChild(opt0);
      (window.BOOST_BOOK.books || []).forEach(function (bk) {
        (bk.units || []).forEach(function (u) {
          var o = document.createElement('option'); o.value = u.u; o.textContent = bk.f + ' / ' + u.u; bindSel.appendChild(o);
        });
      });
    }
  }
  function bindMaterialUI() {
    document.addEventListener('click', function (e) {
      var t = e.target;
      var add = t.closest ? t.closest('#bmAdd') : null;
      if (add) { var f = document.getElementById('bmForm'); if (f) f.hidden = false; return; }
      var cancel = t.closest ? t.closest('#bmCancel') : null;
      if (cancel) { var f2 = document.getElementById('bmForm'); if (f2) f2.hidden = true; return; }
      var save = t.closest ? t.closest('#bmSave') : null;
      if (save) {
        var title = (document.getElementById('bmTitle') || {}).value || '';
        var bindVal = (document.getElementById('bmBind') || {}).value || '';
        var content = (document.getElementById('bmContent') || {}).value || '';
        if (!title.trim() || !content.trim()) { try { toast('标题和内容都要填'); } catch (e1) { alert('标题和内容都要填'); } return; }
        var list = materials();
        var d = new Date();
        list.unshift({
          title: title.trim(), bind: bindVal, content: content.trim(),
          at: (d.getMonth() + 1) + '.' + d.getDate() + ' ' + ('0' + d.getHours()).slice(-2) + ':' + ('0' + d.getMinutes()).slice(-2)
        });
        saveMaterials(list);
        renderMaterials();
        return;
      }
      var del = t.closest ? t.closest('[data-del]') : null;
      if (del) {
        var i = parseInt(del.getAttribute('data-del'), 10);
        var list2 = materials(); list2.splice(i, 1); saveMaterials(list2); renderMaterials();
      }
    });
  }

  /* ---------- 入门测评 ---------- */
  var TEST = { list: [], picked: 0 };
  function buildTest() {
    var all = [];
    var mods = Object.keys(window.BOOST_BANK || {});
    mods.forEach(function (m) {
      var pool = (window.BOOST_BANK[m] || []).filter(function (q) { return q.lv !== 'challenge'; });
      if (!pool.length) pool = window.BOOST_BANK[m] || [];
      var basic = pool.filter(function (q) { return q.lv === 'basic'; });
      var rest = pool.filter(function (q) { return q.lv !== 'basic'; });
      var two = [];
      basic.slice(0, 2).forEach(function (q) { two.push(q); });
      rest.forEach(function (q) { if (two.length < 2) two.push(q); });
      two.forEach(function (q) { all.push({ mod: m, q: q }); });
    });
    all.sort(function () { return Math.random() - 0.5; });
    return all.slice(0, 8);
  }
  function renderTestList(list) {
    var body = document.getElementById('bTestBody');
    if (!body) return;
    TEST.list = list; TEST.picked = 0;
    var html = '<div class="b-test-list">';
    list.forEach(function (it, i) {
      var q = it.q;
      html += '<div class="b-test-item" data-idx="' + i + '" data-ans="' + esc(q.ans) + '">' +
        '<div class="b-test-q">' + (i + 1) + '. ' + q.q + '</div><div class="b-test-opts">';
      Object.keys(q.opts || {}).forEach(function (k) {
        html += '<button class="opt" data-k="' + k + '">' + esc(k) + '. ' + q.opts[k] + '</button>';
      });
      html += '</div></div>';
    });
    html += '</div><div class="b-test-result" id="bTestResult" hidden></div>';
    body.innerHTML = html;
  }
  function bindTest() {
    var start = document.getElementById('bTestStart');
    if (start) start.addEventListener('click', function () {
      var list = buildTest();
      renderTestList(list);
      start.hidden = true;
      var skip = document.getElementById('bTestSkip'); if (skip) skip.hidden = true;
      if (!document.getElementById('bTestSubmit')) {
        var submit = document.createElement('button');
        submit.className = 'cta'; submit.id = 'bTestSubmit'; submit.textContent = '提交测评';
        var foot = document.querySelector('.b-test-foot');
        if (foot) foot.appendChild(submit);
        submit.addEventListener('click', gradeTest);
      }
      document.getElementById('bTestBody').addEventListener('click', function (e) {
        var opt = e.target.closest ? e.target.closest('.b-test-item .opt') : null;
        if (!opt) return;
        var item = opt.closest('.b-test-item');
        item.querySelectorAll('.opt').forEach(function (o) { o.classList.remove('pick'); });
        opt.classList.add('pick');
        item.dataset.pick = opt.dataset.k;
      });
    });
    var skip = document.getElementById('bTestSkip');
    if (skip) skip.addEventListener('click', function () {
      document.getElementById('bTest').hidden = true;
      document.getElementById('bLevels').hidden = false;
    });
    document.querySelectorAll('.b-level-btn').forEach(function (b) {
      b.addEventListener('click', function () { saveLevel(b.dataset.lv); });
    });
  }
  function gradeTest() {
    var items = document.querySelectorAll('.b-test-item');
    var right = 0;
    items.forEach(function (it) {
      if (it.dataset.pick === it.dataset.ans) right++;
      var correct = it.dataset.ans;
      it.querySelectorAll('.opt').forEach(function (o) {
        if (o.dataset.k === correct) o.classList.add('rt');
        if (o.classList.contains('pick') && o.dataset.k !== correct) o.classList.add('wg');
      });
    });
    var n = items.length || 8;
    var lv = right / n >= 0.85 ? 'challenge' : right / n >= 0.6 ? 'boost' : 'basic';
    var res = document.getElementById('bTestResult');
    if (res) {
      res.hidden = false;
      res.innerHTML = '答对 <b>' + right + ' / ' + n + '</b> · 定为 <b>' + LEVELS[lv] + '</b> 级' +
        (lv === 'basic' ? '：先看零基础导学，再从基础题开始' : lv === 'boost' ? '：直接进提高题，导学按需展开' : '：导学收起，直接冲挑战题') +
        ' <button class="b-sol" id="bAgain">重新测评</button>';
      var again = document.getElementById('bAgain');
      if (again) again.addEventListener('click', function () {
        document.getElementById('bTest').hidden = false;
        document.getElementById('bLevels').hidden = true;
        var s = document.getElementById('bTestStart'); if (s) s.hidden = false;
        var s2 = document.getElementById('bTestSkip'); if (s2) s2.hidden = false;
        var sub = document.getElementById('bTestSubmit'); if (sub) sub.remove();
        document.getElementById('bTestBody').innerHTML = '';
      });
    }
    saveLevel(lv);
  }

  /* ---------- 判分（全局委托，覆盖模组/教材例题） ---------- */
  function bindDrills(root) { /* 无需单独绑定：全局委托处理 */ }
  document.addEventListener('click', function (e) {
    var t = e.target;
    var sayBtn = t.closest ? t.closest('.b-say') : null;
    if (sayBtn) { e.preventDefault(); say(sayBtn, sayBtn.getAttribute('data-speak') || sayBtn.textContent); return; }

    var sol = t.closest ? t.closest('.b-sol') : null;
    if (sol && !sol.id) {
      e.preventDefault();
      var box = sol.closest('.b-ex, .b-drill, .bm-form') || sol.parentElement;
      var a = box ? box.querySelector('.b-a') : null;
      if (a) {
        var on = a.classList.toggle('on');
        sol.dataset.open = on ? '1' : '0';
        sol.textContent = on ? '收起解析' : '查看解析';
      }
      return;
    }

    var opt = t.closest ? t.closest('.b-drill .opt') : null;
    if (opt) {
      e.preventDefault();
      var drill = opt.closest('.b-drill');
      var id = drill.dataset.id;
      if (!id || STATE.solved[id]) return;
      var ans = drill.dataset.answer; var k = opt.dataset.k;
      var rt = String(k) === String(ans);
      drill.querySelectorAll('.opt').forEach(function (o) {
        o.classList.remove('rt', 'wg');
        if (String(o.dataset.k) === String(ans)) o.classList.add('rt');
        if (o === opt && !rt) o.classList.add('wg');
      });
      var fb = drill.querySelector('.fb');
      if (fb) {
        fb.classList.add('on');
        fb.innerHTML = (rt ? '✔ 答对了。' : '✘ 答错了。正确答案是 ' + esc(ans) + '。') +
          (fb.getAttribute('data-why') ? '\n' + esc(fb.getAttribute('data-why')) : '');
      }
      STATE.solved[id] = rt ? 'r' : 'w';
      save();
      return;
    }

    var mindNode = t.closest ? t.closest('[data-mod].mind-leaf, [data-mod].mind-t') : null;
    if (mindNode) { e.preventDefault(); jumpToMod(mindNode.getAttribute('data-mod')); return; }

    var zeroHead = t.closest ? t.closest('.b-zero-h') : null;
    if (zeroHead) { e.preventDefault(); zeroHead.parentElement.classList.toggle('open'); return; }

    var reroll = t.closest ? t.closest('#bReroll') : null;
    if (reroll) { e.preventDefault(); renderBanks(); return; }

    var rst = t.closest ? t.closest('[data-reset]') : null;
    if (rst) {
      e.preventDefault();
      STATE = { seen: {}, solved: {}, level: '' }; used = {};
      try { localStorage.removeItem(KEY); localStorage.removeItem(LVKEY); } catch (e1) {}
      document.querySelectorAll('.b-drill .opt').forEach(function (o) { o.classList.remove('rt', 'wg'); });
      document.querySelectorAll('.b-drill .fb').forEach(function (f) { f.classList.remove('on'); });
      document.querySelectorAll('.b-sol').forEach(function (s) { s.dataset.open = '0'; s.textContent = '查看解析'; });
      document.querySelectorAll('.b-a').forEach(function (a) { a.classList.remove('on'); });
      try { if (speechSynthesis.speaking) speechSynthesis.cancel(); } catch (e2) {}
      paintLevel(); renderBanks(); renderMaterials(); paint();
      return;
    }
  });

  /* ---------- 跨窗口指令 ---------- */
  window.addEventListener('message', function (e) {
    var d = e.data || {};
    if (d.type === 'boost-reset') {
      STATE = { seen: {}, solved: {}, level: '' }; used = {};
      try { localStorage.removeItem(KEY); localStorage.removeItem(LVKEY); } catch (e1) {}
      paintLevel(); renderBanks(); paint();
    }
    if (d.type === 'boost-add-material' && d.title && d.content) {
      var list = materials();
      var dt = new Date();
      list.unshift({
        title: d.title, bind: d.bind || '',
        content: d.content,
        at: (dt.getMonth() + 1) + '.' + dt.getDate() + ' ' + ('0' + dt.getHours()).slice(-2) + ':' + ('0' + dt.getMinutes()).slice(-2)
      });
      saveMaterials(list); renderMaterials();
    }
  });

  /* ---------- 初始化 ---------- */
  load();
  function boot() {
    paintLevel();
    renderMind();
    renderBanks();
    renderBook();
    renderMaterials();
    bindMaterialUI();
    bindTest();
    paint();
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot);
  else boot();
})();
