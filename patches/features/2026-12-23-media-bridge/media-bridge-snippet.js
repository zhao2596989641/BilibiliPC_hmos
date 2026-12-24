
// ===== feat(media-bridge v4, 2026-12-23): AVSession 媒体桥（P2-1 精简版 + 系统窗口 id） =====
// 追加到上游 main/assets/bili-preload.js 末尾（patches/apply_patch.py 的 append 模式）。
// 只做三件事，协议对端为 ArkTS MediaSessionAdapter（127.0.0.1:23333，按 appIndex*10 分段）：
//   1) 状态上报：video 事件（play/pause/seeked/durationchange）强制上报 + 1s 主循环按
//      播放中 5s / 暂停 30s 节流 → POST /media/status。
//   2) 播控命令：GET /media/commands?iid=..&ack=..&wait=25 长轮询 → play / pause /
//      seek:<秒> / forward15 / backward15 / next / prev；next/prev 优先经主进程
//      window/sendKey 注入真实按键（失败回退点击播放器按钮）。
//   3) 诊断探针：GET /probe?event=..（bridgeport / hello / hooked / found / diag / exec / httperr）。
// v2: 状态里带 wid ——ArkTS 用它做「播控卡片点击唤起播放窗」与「关窗释放播控内容」；
//     封面改为壳层按 bvid/直播号调接口取图（网页侧实测从不上报封面，见旧项目 2026-10-18 记录）。
// v3: wid 改报 OHOS 系统窗口 id（BrowserWindow.getWindowId() → ArkTS window.getWindowProperties().id，
//     如 611），另带 eid=Electron weak_map_id 供诊断。v2 报的 Electron win.id（如 2）与 ArkTS
//     AppWindowAdapter 的窗口键 browserN（如 browser4）不同源，导致卡片唤起失败/关窗不释放；
//     ArkTS 侧用 AbilityManager 把系统窗口 id 映射成 browserN。
// v4: 预热播放窗的 preload 早于其 Ability 创建，getWindowId() 首次返回 -1；v3 此时用 eid 兜底当
//     wid（=2），ArkTS 映射失败后仍拿它当窗口键发 bpcTargetWindow=browser2 → 系统新建 Ability
//     并弹出残留实例键 browser4 → 重复窗口 id → 崩溃。v4 改为 wid 未解析时保持 0、绝不用 eid
//     顶替，并在视频挂钩/可见/聚焦时重查（详见下方 window id 段）。
// 运行环境：preload（sandbox:false），require('http')/require('fs')/require('electron') 可用；
// 不依赖 Node 的字节缓冲对象（字节数用 TextEncoder）。
// 不包含旧壳的播放自愈、隐藏暂停、平板暂停、分享、快捷栏、托盘、开屏、装饰、小窗、未读、通知、下载等旧功能。
// 幂等：window/globalThis.__biliMediaBridgeV2 标记，重复加载直接退出。
(function () {
  try {
    var bridgeLog = function (msg) { try { console.log('[media-bridge] ' + msg); } catch (e) {} };
    var G = (typeof globalThis !== 'undefined') ? globalThis
      : (typeof window !== 'undefined' ? window : null);
    if (G && G.__biliMediaBridgeV2) { return; }
    if (G) { G.__biliMediaBridgeV2 = true; }
    // perf/diag: preload 尾段（upstream preload 已执行完）→ 与 theme 的 preload start 对账
    try {
      var _eTiming = require('electron');
      if (_eTiming && _eTiming.ipcRenderer && typeof _eTiming.ipcRenderer.send === 'function') {
        _eTiming.ipcRenderer.send('bpc/log', '[media-bridge] preload end');
      }
    } catch (eTiming) {}
    if (typeof require !== 'function') {
      bridgeLog('require unavailable (sandbox?)');
      return;
    }
    var http;
    try { http = require('http'); } catch (eHttp) { bridgeLog('require(http) failed: ' + eHttp); return; }
    var TOP = 1;
    try { TOP = (window.top === window.self) ? 1 : 0; } catch (eTop) { TOP = 0; }

    // ===== 端口发现（主应用 23333，分身 N = 23333 + N*10） =====
    // 顺序：env → 主进程 IPC → 固定端口文件 → electron userData/temp → /proc 反推 → 默认 23333。
    var PORT_INFO = (function () {
      var DEFAULT_PORT = 23333;
      var STEP = 10;
      var info = { port: DEFAULT_PORT, src: 'default', idx: -1 };
      var fsMod = null;
      try { fsMod = require('fs'); } catch (eFs) {}
      var num = function (v) {
        var n = parseInt(String(v === undefined || v === null ? '' : v).trim(), 10);
        return (n > 0 && n < 65536) ? n : 0;
      };
      // 1) 显式环境变量（调试 / 特殊部署）
      try {
        if (process && process.env) {
          var pEnv = num(process.env.BILI_BRIDGE_PORT);
          if (pEnv) { info.port = pEnv; info.src = 'env'; return info; }
        }
      } catch (e1) {}
      // 2) 同步 IPC 问主进程（无 handler 返回 undefined 或抛错都走下一级）
      try {
        var eIpc = require('electron');
        if (eIpc && eIpc.ipcRenderer && typeof eIpc.ipcRenderer.sendSync === 'function') {
          var ipcInfo = eIpc.ipcRenderer.sendSync('bili/bridgePortInfo');
          if (ipcInfo && num(ipcInfo.port)) {
            info.port = num(ipcInfo.port);
            info.idx = (typeof ipcInfo.idx === 'number') ? ipcInfo.idx : -1;
            info.src = 'ipc';
            return info;
          }
        }
      } catch (e2) {}
      if (fsMod) {
        // 3) 固定端口文件：ArkTS 监听成功后双写 filesDir 与 haps/electron/files。
        //    内容两行：第 1 行端口、第 2 行 appIndex。
        var cands = [];
        try { cands.push('/data/storage/el2/base/files/bridge_port.txt'); } catch (eF1) {}
        try { cands.push('/data/storage/el2/base/haps/electron/files/bridge_port.txt'); } catch (eF2) {}
        // 4) Electron 侧 userData/temp（旧版本兜底；拿不到 app.getPath 就跳过）
        try {
          var eApp = require('electron');
          if (eApp && eApp.app && typeof eApp.app.getPath === 'function') {
            var ud = eApp.app.getPath('userData');
            if (ud) { cands.push(String(ud).replace(/\/+$/, '') + '/bridge_port.txt'); }
            try {
              var tp = eApp.app.getPath('temp');
              if (tp) { cands.push(String(tp).replace(/\/+$/, '') + '/bridge_port.txt'); }
            } catch (eTmp) {}
          }
        } catch (e3) {}
        for (var ci = 0; ci < cands.length; ci++) {
          if (!cands[ci]) { continue; }
          try {
            var txt = String(fsMod.readFileSync(cands[ci], 'utf8') || '');
            var parts = txt.split('\n');
            var pFile = num(parts[0]);
            var idxRaw = parseInt(String(parts[1] === undefined ? '' : parts[1]).trim(), 10);
            if (pFile) {
              info.port = pFile;
              info.idx = (isFinite(idxRaw) && idxRaw >= 0) ? idxRaw : -1;
              info.src = 'file';
              return info;
            }
          } catch (e4) {}
        }
        // 5) /proc 反推分身序号（无端口文件时的兜底）
        var procFiles = ['/proc/self/cmdline', '/proc/self/cgroup', '/proc/self/maps'];
        for (var pi = 0; pi < procFiles.length; pi++) {
          try {
            var raw = String(fsMod.readFileSync(procFiles[pi], 'utf8') || '');
            var mm = /appclone[_-]?(\d+)/i.exec(raw);
            if (!mm) { mm = /\/base\/[^\/]+\/(\d+)\//.exec(raw); }
            if (mm) {
              var idxProc = parseInt(mm[1], 10);
              if (idxProc > 0) {
                info.port = DEFAULT_PORT + idxProc * STEP;
                info.idx = idxProc;
                info.src = 'proc';
                return info;
              }
            }
          } catch (e5) {}
        }
      }
      // 6) 默认 23333
      return info;
    })();
    var PORT = PORT_INFO.port;
    // keep-alive 连接池：状态 / 探针 / 长轮询共用，避免每请求建连。
    var agent;
    try {
      agent = new http.Agent({ keepAlive: true, keepAliveMsecs: 30000, maxSockets: 4, maxFreeSockets: 2 });
    } catch (eAgent) { agent = undefined; }
    // 实例标识：每窗口一个，上报给 ArkTS 用于命令目标化（target 只发给最后上报状态的窗口）。
    var IID = (function () {
      try {
        return Math.random().toString(36).slice(2, 8) + '.' + Date.now().toString(36).slice(-4);
      } catch (eIid) { return 'anon'; }
    })();
    // feat(avsession-v4): 本窗口的 OHOS 系统窗口 id（BrowserWindow.getWindowId() → ArkTS
    // window.getWindowProperties().id，如 672）；EID 是 Electron weak_map_id（如 2），仅诊断。
    // v2 误用 Electron win.id 当 ArkTS 窗口键（browserN）；v3 在 getWindowId() 尚未可用时
    // 用 eid 兜底当 wid——预热播放窗的 preload 早于它的 Ability 创建（实测 17:13:55.805
    // AppWindow.GetWindowId(4) 返回 -1，Ability 到 17:13:59.579 才 onCreate），于是 wid 恒为 2，
    // ArkTS 拿它当 browser2 去发起启动 → 系统找不到 browser2 实例、新建 Ability 且弹出残留
    // 实例键 browser4 → 重复窗口 id → 崩溃。v4：
    //   - wid 未解析时保持 0（绝不用 eid 顶替）；eid 单独上报，仅供诊断；
    //   - 查询时机：启动时一次 + 视频挂钩后每秒重试 + visibilitychange/focus 时重试；
    //   - 解析成功且值变化时立即 report(true) 补报。
    var WID = 0;
    var EID = 0;
    var HWID = 0;
    var widQuerying = false;
    var widLastQueryAt = 0;

    function applyWindowId(v) {
      var nid = 0;
      var eid = 0;
      if (v && typeof v === 'object') {
        nid = parseInt(String(v.wid === undefined || v.wid === null ? '' : v.wid), 10);
        eid = parseInt(String(v.eid === undefined || v.eid === null ? '' : v.eid), 10);
      } else {
        eid = parseInt(String(v === undefined || v === null ? '' : v), 10);
      }
      if (!(nid > 0)) { nid = 0; }
      if (!(eid > 0)) { eid = 0; }
      if (eid > 0) { EID = eid; }
      if (nid > 0) {
        HWID = nid;
        if (WID !== nid) {
          WID = nid;
          bridgeLog('window id ' + WID + ' (ohos=' + nid + ', electron=' + EID + ')');
          try { report(true); } catch (eRep0) {}
        }
        // feat(syswinbtn v1): HWID 解析后强制重发小窗状态（此前可能以 wid=0 发出被壳层忽略）
        try { reportMiniMode(true); } catch (eMmId) {}
      }
    }

    // 查询本窗口的系统窗口 id（IPC → 主进程 BrowserWindow.getWindowId()）。
    // 450ms 内不重复发起；HWID 已解析后不再查询。
    function queryWindowId(force) {
      if (HWID > 0 || widQuerying) { return; }
      var now = Date.now();
      if (!force && (now - widLastQueryAt) < 450) { return; }
      widLastQueryAt = now;
      widQuerying = true;
      try {
        var eWid = require('electron');
        if (!(eWid && eWid.ipcRenderer && typeof eWid.ipcRenderer.invoke === 'function')) {
          widQuerying = false;
          return;
        }
        eWid.ipcRenderer.invoke('bpc/windowId').then(function (v) {
          widQuerying = false;
          applyWindowId(v);
        }).catch(function () {
          widQuerying = false;
        });
      } catch (eWid) {
        widQuerying = false;
      }
    }

    // 启动时查一次：主窗此时 Ability 已注册，通常立即成功；预热播放窗 Ability 尚未创建，
    // 返回 -1 属正常，等视频挂钩 / 页面可见 / 聚焦时再查。
    queryWindowId(true);
    try {
      document.addEventListener('visibilitychange', function () {
        try {
          if (document.visibilityState === 'visible') { queryWindowId(false); }
        } catch (eV) {}
      });
      window.addEventListener('focus', function () { queryWindowId(false); });
    } catch (eEvt) {}

    function envQuery() {
      var href = '', title = '', frames = 0;
      try { href = (location.href || '').slice(0, 180); } catch (e) {}
      try { title = (document.title || '').slice(0, 90); } catch (e) {}
      try { frames = window.frames.length; } catch (e) {}
      return 'id=' + encodeURIComponent(IID) + '&top=' + TOP +
        '&href=' + encodeURIComponent(href) + '&title=' + encodeURIComponent(title) + '&frames=' + frames;
    }

    // 诊断探针：只发日志，不参与业务；失败静默（桥未起时不打扰页面）。
    function probe(event, extra) {
      try {
        var q = 'event=' + encodeURIComponent(event) + '&' + envQuery() + (extra ? '&' + extra : '');
        // URL 里混入空格/非可打印字符会让 Node http 抛 ERR_UNESCAPED_CHARACTERS，统一替换。
        q = q.replace(/[^\x21-\x7e]/g, '_');
        var req = http.get({ host: '127.0.0.1', port: PORT, path: '/probe?' + q, agent: agent }, function (res) {
          try { res.resume(); } catch (eRes) {}
        });
        req.on('error', function () {});
        req.setTimeout(1500, function () { try { req.destroy(); } catch (eT) {} });
      } catch (e) {}
    }

    // feat(splash-overlay, 2026-12-23): 主窗网页 #bili-splash 被移除（首页就绪）时通知壳层隐藏
    // ArkUI logo 覆盖层。只在 index.html 主窗启用；player.html 等窗口没有这个元素。
    function watchSplashReady() {
      try {
        var p = String((location && location.pathname) || '');
        if (p.indexOf('index.html') < 0) { return; }
        var signaled = false;
        var signal = function () {
          if (signaled) { return; }
          signaled = true;
          // fix(splash-webhide v1, 2026-12-24): 延后 260ms 再通知壳层撤掉 ArkUI 覆盖层，
          // 等网页把「首页首帧」真正提交给合成器，避免覆盖层先撤、露出上一帧网页 splash 大 logo。
          setTimeout(function () {
            try {
              probe('splashReady');
              bridgeLog('splashReady signaled');
            } catch (eSig) {}
          }, 260);
        };
        var attach = function () {
          try {
            if (!document.getElementById('bili-splash')) { signal(); return; }
            var mo = new MutationObserver(function () {
              try {
                if (!document.getElementById('bili-splash')) { signal(); mo.disconnect(); }
              } catch (eMoCb) {}
            });
            mo.observe(document.documentElement, { childList: true, subtree: true });
          } catch (eAttach) {}
        };
        if (document.readyState === 'loading') {
          document.addEventListener('DOMContentLoaded', attach);
        } else {
          attach();
        }
      } catch (eWatch) {}
    }

    // feat(unread-notify v1, 2026-12-24): 站内未读消息 → 系统通知（旧壳同款）。
    // B 站页面有未读时 document.title 以 "(n) " 开头；标题变化且 n 比上次大 → POST /notify
    // → MediaSessionAdapter.publishSystemNotification（点击通知拉起主窗）。
    var lastUnread = -1;
    var lastUnreadTitle = '';
    function checkUnread() {
      var t = '';
      try { t = document.title || ''; } catch (e) {}
      if (t === lastUnreadTitle) { return; }
      lastUnreadTitle = t;
      var m = /^\((\d+)\)\s*/.exec(t);
      var n = m ? parseInt(m[1], 10) : 0;
      if (n > 0 && n > lastUnread) {
        var body = JSON.stringify({
          title: '哔哩哔哩',
          text: '有 ' + n + ' 条新消息，点击查看',
          url: 'https://message.bilibili.com/'
        });
        try {
          var req = http.request({
            host: '127.0.0.1', port: PORT, path: '/notify', method: 'POST', agent: agent,
            headers: { 'Content-Type': 'application/json', 'Content-Length': byteLen(body) }
          }, function (res) { try { res.resume(); } catch (eR) {} });
          req.on('error', function () { probe('httperr', 'w=notify'); });
          req.end(body);
          bridgeLog('unread notify n=' + n);
        } catch (eU) {}
      }
      lastUnread = n;
    }

    // feat(hide-pause v1, 2026-12-24): 关播放窗即暂停（旧壳 hide-pause v2 精简版）。
    // 播放页 mount/show 时会调 window/catchClose → 主进程把该窗加入 catchCloseWinIds；
    // 用户关窗时主进程 preventDefault 并 send('window/willClose')；页面自身随后会调
    // window/forceClose 隐藏窗口。这里在 willClose 到达时立即 pause，避免页面处理/隐藏
    // 期间继续出声（旧壳实测会漏 0.2~1s 声音）。最小化不发 willClose，因此不会暂停。
    try {
      var _eHP = require('electron');
      if (_eHP && _eHP.ipcRenderer && typeof _eHP.ipcRenderer.on === 'function') {
        _eHP.ipcRenderer.on('window/willClose', function () {
          try {
            if (String((location && location.href) || '').indexOf('player.html') < 0) { return; }
            var vids = document.querySelectorAll('video');
            for (var vi = 0; vi < vids.length; vi++) {
              try {
                if (vids[vi] && !vids[vi].paused) {
                  vids[vi].pause();
                  probe('hidepause', 'reason=willClose');
                }
              } catch (eP) {}
            }
          } catch (eHP2) {}
        });
      }
    } catch (eHP0) {}

    // feat(syswinbtn v1, 2026-12-24): 隐藏网页自绘的三键（保留占位、不改间距；系统三键由壳层开启）。
    // 只做 visibility:hidden，不动任何 margin/width/占位元素。
    //   · 主窗 index.html      → .app_header--right-btns（三键容器）
    //   · 播放窗 player.html   → .right-window-btns（三键容器）
    //   · 播放窗小窗拖条       → .app_video--dragbar-right .ico_close（系统只留关闭 ×，网页关闭图标隐藏）
    //   · universal.html       → .min-window-btn/.max-window-btn/.close-window-btn
    // 分隔线（.app_header--right-divider / .right-divider）保持可见——系统三键占位与网页三键占位等宽，
    // 分隔线在系统三键左侧，不需要隐藏（保持原样）。
    function injectWinBtnHideCss() {
      try {
        if (document.getElementById('bpc-hide-web-winbtn')) { return; }
        var css = '' +
          '.app_header--right-btns{visibility:hidden!important}' +
          '.right-window-btns{visibility:hidden!important}' +
          '.app_video--dragbar-right .ico_close{visibility:hidden!important}' +
          '.min-window-btn,.max-window-btn,.close-window-btn{visibility:hidden!important}';
        var st = document.createElement('style');
        st.id = 'bpc-hide-web-winbtn';
        st.textContent = css;
        var host = document.head || document.documentElement;
        if (host) { host.appendChild(st); }
      } catch (eWb) {}
    }

    // feat(syswinbtn v2, 2026-12-24): 小窗模式 + 控件显隐检测 → 壳层系统三键：
    //   · 小窗（.app_player.screen_mini 或主窗 body.bili_mini）：只留关闭 ×；
    //   · 小窗控件收起（.app_player--deactive，B 站自己按 2s 无操作切）→ 关闭 × 跟随隐藏；
    //     控件出现（--active）→ 关闭 × 跟随出现（旧壳 feat(mini-ctrl v2) 同款做法：
    //     直接观察 .app_player 的 class，与播放控件完全同步，不靠轮询猜）。
    // 变化时 GET /probe?event=miniMode&mini=0|1&v=0|1&wid=<本窗口系统窗口 id>；
    // HWID 未解析时先发 wid=0，解析后（applyWindowId）会强制重发一次。
    var lastCtrlSig = '';
    function readCtrlState() {
      var mini = 0;
      var vis = 1;
      try {
        var el = document.querySelector('.app_player');
        if (el && el.classList) {
          if (el.classList.contains('screen_mini')) { mini = 1; }
          if (el.classList.contains('app_player--deactive')) { vis = 0; }
        }
        if (document.body && document.body.classList && document.body.classList.contains('bili_mini')) { mini = 1; }
      } catch (eRc) {}
      return { mini: mini, vis: vis };
    }
    function reportMiniMode(force) {
      try {
        var st = readCtrlState();
        var sig = st.mini + ':' + st.vis;
        if (!force && sig === lastCtrlSig) { return; }
        lastCtrlSig = sig;
        probe('miniMode', 'mini=' + st.mini + '&v=' + st.vis + '&wid=' + HWID);
      } catch (eMm) {}
    }
    // 与播放控件同步：观察 .app_player 与 body 的 class 变化（节点重建时重挂 + 1s 对账兜底）。
    try {
      var _ctrlEl = null, _ctrlMo = null, _bodyMo = null;
      var _ctrlBind = function () {
        try {
          if (!_ctrlEl || !_ctrlEl.isConnected) { _ctrlEl = document.querySelector('.app_player'); }
          if (_ctrlEl && window.MutationObserver) {
            if (_ctrlMo) { try { _ctrlMo.disconnect(); } catch (eD0) {} }
            _ctrlMo = new MutationObserver(function () { try { reportMiniMode(false); } catch (eM0) {} });
            _ctrlMo.observe(_ctrlEl, { attributes: true, attributeFilter: ['class'] });
          }
          if (!_bodyMo && document.body && window.MutationObserver) {
            _bodyMo = new MutationObserver(function () { try { reportMiniMode(false); } catch (eM1) {} });
            _bodyMo.observe(document.body, { attributes: true, attributeFilter: ['class'] });
          }
          lastCtrlSig = '';
          reportMiniMode(false);
        } catch (eCb) {}
      };
      _ctrlBind();
      setTimeout(_ctrlBind, 1200);
      setTimeout(_ctrlBind, 3000);
      setInterval(function () {
        try {
          if (!_ctrlEl || !_ctrlEl.isConnected || !_bodyMo) { _ctrlBind(); } else { reportMiniMode(false); }
        } catch (ePoll) {}
      }, 1000);
      window.addEventListener('hashchange', function () { _ctrlMo = null; _ctrlEl = null; setTimeout(_ctrlBind, 400); });
    } catch (eMC) {}

    // feat(decor-theme v1, 2026-12-24): 系统三键颜色跟随应用内主题。
    // 主题桥暴露 window.__bpcThemeState() → 这里把「主窗/播放窗是否深色」上报给 ArkTS
    // （旧壳同款 /probe?event=theme-decor&main=..&player=..；WebAbility 轮询 AppStorage 后
    // 调 setDecorButtonStyle）。1s 主循环里调用，内容不变时按签名去重。
    var decorSig = '';
    function notifyDecorTheme() {
      try {
        var fn = window.__bpcThemeState;
        if (typeof fn !== 'function') { return; }
        var st = fn();
        var mainDark = (st && st.main === 'dark') ? 1 : 0;
        var playerDark = (st && st.player === 'dark') ? 1 : 0;
        var sig = mainDark + ':' + playerDark;
        if (sig === decorSig) { return; }
        decorSig = sig;
        probe('theme-decor', 'main=' + mainDark + '&player=' + playerDark);
      } catch (eDecor) {}
    }

    // UTF-8 字节数（Content-Length 用；不依赖 Node 的字节缓冲对象）。
    function byteLen(s) {
      s = String(s);
      try { if (typeof TextEncoder !== 'undefined') { return new TextEncoder().encode(s).length; } } catch (e) {}
      var n = 0;
      for (var i = 0; i < s.length; i++) {
        var c = s.charCodeAt(i);
        if (c < 0x80) { n += 1; }
        else if (c < 0x800) { n += 2; }
        else if (c >= 0xD800 && c <= 0xDBFF) { n += 4; i += 1; }
        else { n += 3; }
      }
      return n;
    }

    // hello：桥可达性探针，最多重试 20 次（每秒 1 次），成功后停止。
    var helloTries = 0;
    var helloOk = false;
    function tryHello() {
      if (helloOk || helloTries >= 20) { return; }
      helloTries += 1;
      try {
        var q = 'event=hello&' + envQuery() + '&try=' + helloTries;
        var req = http.get({ host: '127.0.0.1', port: PORT, path: '/probe?' + q, agent: agent }, function (res) {
          helloOk = true;
          bridgeLog('hello ok (try ' + helloTries + ')');
          try { res.resume(); } catch (eRes) {}
        });
        req.on('error', function () { bridgeLog('hello try ' + helloTries + ' failed'); });
        req.setTimeout(1500, function () { try { req.destroy(); } catch (e) {} });
      } catch (e) {}
    }

    // ===== video 查找 =====
    // 轻量路径 querySelectorAll('video')；深扫只走 open shadowRoot 与同源 iframe
    // （跨域 iframe 访问 document 会抛错，try/catch 跳过）。深度上限防止异常 DOM 递归。
    function collectFrom(root, out, depth) {
      if (!root || !root.querySelectorAll || depth > 6) { return; }
      var list = null;
      try { list = root.querySelectorAll('video'); } catch (e) { return; }
      for (var i = 0; i < list.length; i++) { out.push(list[i]); }
      var all = null;
      try { all = root.querySelectorAll('*'); } catch (e) { return; }
      for (var j = 0; j < all.length; j++) {
        var el = all[j];
        try { if (el.shadowRoot) { collectFrom(el.shadowRoot, out, depth + 1); } } catch (e2) {}
      }
    }
    function collectFrames(win, out, depth) {
      if (!win || depth > 3) { return; }
      var fs = null;
      try { fs = win.frames; } catch (e) { return; }
      if (!fs) { return; }
      for (var i = 0; i < fs.length; i++) {
        try {
          var fw = fs[i];
          var d = fw.document;
          if (d) { collectFrom(d, out, 0); collectFrames(fw, out, depth + 1); }
        } catch (e2) {}
      }
    }
    function collectLight(out) {
      try {
        var list = document.querySelectorAll('video');
        for (var i = 0; i < list.length; i++) { out.push(list[i]); }
      } catch (e) {}
    }
    // 选"在播优先、面积最大"（主窗预览/小窗同时存在时锁定真正在播的那个）。
    function pickBest(out) {
      var best = null;
      for (var i = 0; i < out.length; i++) {
        var v = out[i];
        var area = (v.videoWidth || 1) * (v.videoHeight || 1);
        var playing = !v.paused && !v.ended;
        if (!best) { best = v; continue; }
        var bArea = (best.videoWidth || 1) * (best.videoHeight || 1);
        var bPlaying = !best.paused && !best.ended;
        if (playing && !bPlaying) { best = v; }
        else if (playing === bPlaying && area > bArea) { best = v; }
      }
      return best;
    }
    // 轻量 querySelectorAll('video') 落空时才做 shadowRoot/iframe 深扫（旧壳 perf-v10 语义）；
    // 已挂钩后的 10s 安全网也走这里——主文档有 video 时只做轻量检查，不全量扫 DOM。
    function findVideo(deep) {
      var out = [];
      collectLight(out);
      if (deep && out.length === 0) {
        collectFrom(document, out, 0);
        collectFrames(window, out, 0);
      }
      return pickBest(out);
    }

    // ===== 状态上报 =====
    var hooked = null;
    var lastPostAt = 0;
    var lastProbeAt = 0;
    var lastCover = '';
    var lastHasPrev = false;
    var lastHasNext = false;
    var POS_INTERVAL_PLAYING = 5000;
    var POS_INTERVAL_PAUSED = 30000;
    var COVER_PROBE_INTERVAL = 10000;

    function pageTitle() {
      var doc = document;
      try { if (hooked && hooked.ownerDocument) { doc = hooked.ownerDocument; } } catch (e) {}
      var t = '';
      try { t = (doc.title || document.title || ''); } catch (e2) {}
      t = t.replace(/ - 哔哩哔哩[\s\S]*$/, '').trim();
      if (!t || t === '播放' || t === '哔哩哔哩' || t === '哔哩哔哩 (゜-゜)つロ 干杯~-bilibili') {
        try {
          var el = doc.querySelector('.bpx-player-top-title, .bpx-player-title, .video-title, h1[title]');
          if (el) {
            var tt = (el.getAttribute && el.getAttribute('title')) || el.textContent || '';
            tt = String(tt).trim();
            if (tt) { return tt.slice(0, 100); }
          }
        } catch (e3) {}
        t = '哔哩哔哩';
      }
      return String(t).slice(0, 100);
    }

    // 当前文档 URL（video 所属文档优先）——供 ArkTS 提取 bvid / 识别页面，截 300 字。
    function pageUrl() {
      var doc = document;
      try { if (hooked && hooked.ownerDocument) { doc = hooked.ownerDocument; } } catch (e) {}
      try {
        var u = doc.URL || (doc.location && doc.location.href) || '';
        return String(u).slice(0, 300);
      } catch (e2) { return ''; }
    }

    // force=true：事件驱动立即上报；force=false：按播放/暂停节流。
    // 封面/前后集按钮等 DOM 探测固定 10s 一次；mediaSession metadata 每轮廉价读取。
    function report(force) {
      var v = hooked;
      if (!v) { return; }
      // feat(avsession-v4): 已挂钩但没有窗口 id（预热窗 Ability 可能刚创建）→ 重查。
      if (HWID === 0) { try { queryWindowId(false); } catch (eQw) {} }
      var now = Date.now();
      var paused = false;
      try { paused = !!(v.paused || v.ended); } catch (eP) {}
      var cadence = paused ? POS_INTERVAL_PAUSED : POS_INTERVAL_PLAYING;

      var msTitle = '';
      var cover = '';
      try {
        var msObj = navigator.mediaSession;
        var md = msObj && msObj.metadata;
        if (md) {
          if (md.title) { msTitle = String(md.title).slice(0, 120); }
          var artArr = md.artwork;
          if (artArr && artArr.length) {
            for (var ai = 0; ai < artArr.length; ai++) {
              var aSrc = artArr[ai] && artArr[ai].src;
              if (aSrc) { cover = String(aSrc); break; }
            }
          }
        }
      } catch (eMs) {}
      var coverNew = !!(cover && cover !== lastCover);
      if (!force && !coverNew && (now - lastPostAt) < cadence) { return; }

      var probeDue = (now - lastProbeAt >= COVER_PROBE_INTERVAL);
      var hasPrevBtn = lastHasPrev;
      var hasNextBtn = lastHasNext;
      if (probeDue) {
        lastProbeAt = now;
        if (!cover) {
          try { cover = v.poster || (v.getAttribute && v.getAttribute('poster')) || ''; } catch (ePoster) {}
        }
        if (!cover) {
          try {
            var pDoc = v.ownerDocument || document;
            var pImg = pDoc.querySelector('.bpx-player-video-poster img');
            if (pImg && pImg.src) { cover = pImg.src; }
            if (!cover) {
              var pEl = pDoc.querySelector('.bpx-player-video-poster');
              if (pEl) {
                var bgImg = (pEl.style && pEl.style.backgroundImage) || '';
                if (!bgImg) { try { bgImg = getComputedStyle(pEl).backgroundImage || ''; } catch (e10) {} }
                var mB = /url\(["']?(.*?)["']?\)/.exec(bgImg);
                if (mB && mB[1]) { cover = mB[1]; }
              }
            }
          } catch (e11) {}
        }
        try {
          var bDoc = v.ownerDocument || document;
          hasPrevBtn = !!bDoc.querySelector('.bpx-player-ctrl-prev');
          hasNextBtn = !!bDoc.querySelector('.bpx-player-ctrl-next');
        } catch (e18) {}
      }
      if (!cover) { cover = lastCover; }

      var duration = 0;
      var position = 0;
      try { duration = isFinite(v.duration) ? v.duration : 0; } catch (eD) {}
      try { position = isFinite(v.currentTime) ? v.currentTime : 0; } catch (ePos) {}
      var body = JSON.stringify({
        iid: IID,
        wid: WID,
        eid: EID,
        title: msTitle || pageTitle(),
        artist: '哔哩哔哩',
        cover: cover || '',
        duration: duration,
        position: position,
        state: paused ? 'paused' : 'playing',
        hasPrev: hasPrevBtn,
        hasNext: hasNextBtn,
        url: pageUrl()
      });
      lastPostAt = now;
      lastCover = cover;
      lastHasPrev = hasPrevBtn;
      lastHasNext = hasNextBtn;
      try {
        var req = http.request({
          host: '127.0.0.1', port: PORT, path: '/media/status', method: 'POST', agent: agent,
          headers: { 'Content-Type': 'application/json', 'Content-Length': byteLen(body) }
        }, function (res) { try { res.resume(); } catch (eRes) {} });
        req.on('error', function () { probe('httperr', 'w=status'); });
        req.setTimeout(5000, function () { try { req.destroy(); } catch (eT) {} });
        req.end(body);
      } catch (e) {
        probe('httperr', 'w=status&throw=' + encodeURIComponent(String((e && e.message) || e || '')));
      }
    }

    function onState() { report(true); }

    function unhook(prev) {
      try {
        prev.removeEventListener('play', onState);
        prev.removeEventListener('pause', onState);
        prev.removeEventListener('seeked', onState);
        prev.removeEventListener('durationchange', onState);
      } catch (e) {}
    }

    function hook(v) {
      if (!v || v === hooked) { return; }
      if (hooked) { unhook(hooked); }
      hooked = v;
      // 换视频/换实例：清掉上一视频的封面与按钮缓存，首报立即重新探测。
      lastCover = '';
      lastHasPrev = false;
      lastHasNext = false;
      lastProbeAt = 0;
      try {
        v.addEventListener('play', onState);
        v.addEventListener('pause', onState);
        v.addEventListener('seeked', onState);
        v.addEventListener('durationchange', onState);
      } catch (e) {}
      probe('hooked', 'n=1');
      bridgeLog('hooked');
      onState();
    }

    // ===== 查找挂钩（1s 主循环调用） =====
    // 已挂钩：1s 存活检查；每 10s 走一次 findVideo(true) 安全网（主文档有 video 时仍是轻量，
    // 仅轻量落空才深扫 shadowRoot/iframe）。未挂钩：轻量 1s；轻量落空后每 2s 深扫一次。
    var lastFoundBeat = 0;
    var lastDeepAt = 0;
    var DEEP_WHILE_HOOKED = 10000;
    var DEEP_WHEN_EMPTY = 2000;
    function ensureHook() {
      var now = Date.now();
      if (hooked) {
        var alive = true;
        try { alive = hooked.isConnected; } catch (e) { alive = true; }
        if (alive) {
          if (now - lastDeepAt < DEEP_WHILE_HOOKED) { return; }
          lastDeepAt = now;
          var better = findVideo(true);
          if (better && better !== hooked) {
            var bP = !better.paused && !better.ended;
            var hP = !hooked.paused && !hooked.ended;
            var bA = (better.videoWidth || 1) * (better.videoHeight || 1);
            var hA = (hooked.videoWidth || 1) * (hooked.videoHeight || 1);
            if ((bP && !hP) || (bP === hP && bA > hA)) { hook(better); }
          }
          return;
        }
        unhook(hooked);
        hooked = null;
      }
      var fast = findVideo(false);
      if (fast) {
        if (now - lastFoundBeat > 10000) {
          lastFoundBeat = now;
          var out = [];
          try { collectFrom(document, out, 0); collectFrames(window, out, 0); } catch (e2) {}
          probe('found', 'n=' + out.length);
        }
        hook(fast);
        return;
      }
      if (now - lastDeepAt >= DEEP_WHEN_EMPTY) {
        lastDeepAt = now;
        var deepF = findVideo(true);
        if (deepF) {
          if (now - lastFoundBeat > 10000) { lastFoundBeat = now; probe('found', 'n=deep'); }
          hook(deepF);
        }
      }
    }

    // 未挂钩时的 DOM 快照诊断（30s 节流，避免刷探针）。
    var lastDiag = 0;
    function diagnoseNow() {
      if (hooked) { return; }
      var now = Date.now();
      if (now - lastDiag < 30000) { return; }
      lastDiag = now;
      try {
        var all = document.querySelectorAll('*');
        var total = all.length;
        var shadow = 0;
        for (var i = 0; i < total; i++) {
          try { if (all[i].shadowRoot) { shadow += 1; } } catch (e) {}
        }
        var canvas = 0, bpx = 0, vc = 0, frames = 0;
        try { canvas = document.querySelectorAll('canvas').length; } catch (e2) {}
        try { bpx = document.querySelectorAll('[class*="bpx"],[class*="player"]').length; } catch (e3) {}
        try { vc = document.querySelectorAll('video').length; } catch (e4) {}
        try { frames = window.frames.length; } catch (e5) {}
        probe('diag', 'total=' + total + '&shadow=' + shadow + '&canvas=' + canvas +
          '&bpx=' + bpx + '&video=' + vc + '&ff=' + frames);
      } catch (e) {}
    }

    // ===== 命令执行 =====
    var lastExecId = 0;
    function execCommand(item) {
      var cmd = (item && item.cmd) ? String(item.cmd) : '';
      var v = hooked;
      if (!v) {
        probe('exec', 'cmd=' + encodeURIComponent(cmd) + '&nohook=1');
        return;
      }
      try {
        if (cmd === 'play') {
          try {
            var pr = v.play();
            if (pr && typeof pr.catch === 'function') { pr.catch(function () {}); }
          } catch (ePlay) {}
          probe('exec', 'cmd=play');
        } else if (cmd === 'pause') {
          try { v.pause(); } catch (ePause) {}
          probe('exec', 'cmd=pause');
        } else if (cmd.indexOf('seek:') === 0) {
          var t = parseFloat(cmd.substring(5));
          if (isFinite(t)) {
            var dur = 0;
            try { dur = v.duration || 0; } catch (eDur) {}
            // 单位兼容：系统播控回调可能给毫秒（AVSession 惯例），currentTime 需要秒。
            if (dur > 0 && t > dur * 10) { t = t / 1000; }
            if (t < 0) { t = 0; }
            if (isFinite(dur) && dur > 0 && t > dur) { t = dur; }
            v.currentTime = t;
            probe('exec', 'cmd=seek&t=' + t);
          }
        } else if (cmd === 'forward15' || cmd === 'backward15') {
          try {
            var tNow = v.currentTime || 0;
            if (cmd === 'forward15') {
              var tMax = (isFinite(v.duration) && v.duration > 0) ? v.duration : (tNow + 15);
              v.currentTime = Math.min(tNow + 15, tMax);
            } else {
              v.currentTime = Math.max(tNow - 15, 0);
            }
          } catch (eSeek) {}
          probe('exec', 'cmd=' + cmd);
        } else if (cmd === 'next' || cmd === 'prev') {
          // 优先经主进程 sendInputEvent 注入真实按键（与物理按压等价，页面合成事件无效）；
          // invoke 失败（旧主进程无 handler）或不可用时回退点击播放器按钮。
          var kChar = (cmd === 'next') ? ']' : '[';
          var injSent = false;
          try {
            var elC = require('electron');
            if (elC && elC.ipcRenderer && typeof elC.ipcRenderer.invoke === 'function') {
              injSent = true;
              elC.ipcRenderer.invoke('window/sendKey', { key: kChar }).then(function () {
                probe('exec', 'cmd=' + cmd + '&via=keyinj');
              }).catch(function () {
                try {
                  var selF = (cmd === 'next') ? '.bpx-player-ctrl-next' : '.bpx-player-ctrl-prev';
                  var bDocF = (hooked && hooked.ownerDocument) || document;
                  var bF = bDocF.querySelector(selF);
                  if (bF) { bF.click(); }
                  probe('exec', 'cmd=' + cmd + '&via=btnfallback&found=' + (bF ? 1 : 0));
                } catch (e22) {}
              });
            }
          } catch (e20) {}
          if (!injSent) {
            var sel2 = (cmd === 'next') ? '.bpx-player-ctrl-next' : '.bpx-player-ctrl-prev';
            var bDoc2 = (hooked && hooked.ownerDocument) || document;
            var b2 = bDoc2.querySelector(sel2);
            if (b2) { b2.click(); }
            probe('exec', 'cmd=' + cmd + '&via=btnonly&found=' + (b2 ? 1 : 0));
          }
        } else {
          probe('exec', 'cmd=' + encodeURIComponent(cmd) + '&unknown=1');
        }
        report(true);
      } catch (e) {
        probe('exec', 'cmd=' + encodeURIComponent(cmd) + '&err=1');
      }
    }

    // ===== 命令长轮询 =====
    // 空闲时服务端挂起 25s（wait=25），有命令立即返回；按 id > lastExecId 去重。
    // 旧服务端（无 lp 标记）自动降级 1s 轮询；连接错误 1.5~2s 后重试。
    var pollInFlight = false;
    var pollDegraded = false;
    var fastEmptyStreak = 0;
    var LONGPOLL_WAIT = 25;
    function pollOnce() {
      if (pollInFlight) { return; }
      pollInFlight = true;
      var t0 = Date.now();
      // 单次请求只允许"落定"一次（end/error/timeout 三路竞争；destroy 可能不触发 error）。
      var settled = false;
      function settle(ms) {
        if (settled) { return; }
        settled = true;
        pollInFlight = false;
        scheduleNextPoll(ms);
      }
      try {
        var path = '/media/commands?iid=' + encodeURIComponent(IID) +
          '&ack=' + lastExecId + '&wait=' + (pollDegraded ? 0 : LONGPOLL_WAIT);
        var req = http.get({ host: '127.0.0.1', port: PORT, path: path, agent: agent }, function (res) {
          var data = '';
          res.on('data', function (c) { data += c; });
          res.on('end', function () {
            var took = Date.now() - t0;
            var executed = false;
            var hasLp = false;
            try {
              var obj = JSON.parse(data);
              if (obj && obj.lp) { hasLp = true; }
              var target = obj && obj.target;
              var arr = obj && obj.cmds;
              if (!target || target === IID) {
                if (Array.isArray(arr)) {
                  for (var i = 0; i < arr.length; i++) {
                    var item = arr[i];
                    if (item && typeof item.id === 'number' && item.id > lastExecId) {
                      lastExecId = item.id;
                      executed = true;
                      execCommand(item);
                    }
                  }
                }
              } else if (Array.isArray(arr)) {
                // 目标不是本窗口：只推进已见 id（否则 ack 停滞会让长轮询退化成忙轮询）。
                for (var j = 0; j < arr.length; j++) {
                  var it2 = arr[j];
                  if (it2 && typeof it2.id === 'number' && it2.id > lastExecId) { lastExecId = it2.id; }
                }
              }
            } catch (eParse) {}
            if (!pollDegraded && !hasLp) {
              // 旧服务端（无 lp 标记）：秒回空响应连续 3 次 → 降级 1s 轮询。
              if (!executed && took < 1200) {
                fastEmptyStreak += 1;
                if (fastEmptyStreak >= 3) { pollDegraded = true; bridgeLog('poll degraded to 1s (legacy server)'); }
              } else { fastEmptyStreak = 0; }
            }
            settle(executed ? 120 : (pollDegraded ? 1000 : 60));
          });
        });
        req.on('error', function () { settle(pollDegraded ? 2000 : 1500); });
        req.setTimeout((LONGPOLL_WAIT + 15) * 1000, function () {
          try { req.destroy(); } catch (e) {}
          settle(2000);
        });
      } catch (e) {
        settle(2000);
      }
    }
    function scheduleNextPoll(ms) {
      setTimeout(function () { try { pollOnce(); } catch (e) {} }, ms);
    }

    // ===== 启动 =====
    // 端口发现结果（和 ArkTS 的 listening / persisted 日志对账）。
    probe('bridgeport', 'src=' + PORT_INFO.src + '&port=' + PORT_INFO.port + '&aidx=' + PORT_INFO.idx);
    try { watchSplashReady(); } catch (eWatch0) {}
    try { injectWinBtnHideCss(); } catch (eWb0) {}
    try { reportMiniMode(true); } catch (eMm0) {}
    try { notifyDecorTheme(); } catch (eDecor0) {}
    try { checkUnread(); } catch (eUnread0) {}
    tryHello();
    var helloTimer = setInterval(function () {
      tryHello();
      if (helloOk || helloTries >= 20) { clearInterval(helloTimer); }
    }, 1000);
    try { ensureHook(); } catch (eHook0) {}
    try {
      if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', function () {
          try { injectWinBtnHideCss(); } catch (eWb1) {}
          try { _ctrlBind(); } catch (eCb1) {}
          try { reportMiniMode(true); } catch (eMm1) {}
        });
      }
    } catch (eDcl) {}
    setInterval(function () {
      try { injectWinBtnHideCss(); } catch (eWb2) {}
    }, 500);
    var tick = 0;
    setInterval(function () {
      tick += 1;
      try { ensureHook(); } catch (eT1) {}
      try { report(false); } catch (eT2) {}
      try { notifyDecorTheme(); } catch (eT4) {}
      try { checkUnread(); } catch (eT5) {}
      if (tick % 15 === 0) { try { diagnoseNow(); } catch (eT3) {} }
    }, 1000);
    scheduleNextPoll(80);
  } catch (e) {
    try { console.warn('[media-bridge] init failed', e); } catch (e2) {}
  }
})();
