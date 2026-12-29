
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
    // perf(e0, 2026-12-25): preload 尾段时间打点（bpc/log → hilog）。
    // 背景：冷启动日志里 [media-bridge] preload end → 首个 bridgeport probe 之间空了 5.3~5.7s，
    // 期间浏览器一个静态资源都没请求——必须把这段拆开看清耗在哪个语句上。
    var __mbT0 = Date.now();
    var mbLog = function (msg) {
      try {
        var _eL = require('electron');
        if (_eL && _eL.ipcRenderer && typeof _eL.ipcRenderer.send === 'function') {
          _eL.ipcRenderer.send('bpc/log', '[mb-t] ' + msg + ' +' + (Date.now() - __mbT0) + 'ms');
        }
      } catch (eL) {}
    };
    if (typeof require !== 'function') {
      bridgeLog('require unavailable (sandbox?)');
      return;
    }
    var http;
    try { http = require('http'); } catch (eHttp) { bridgeLog('require(http) failed: ' + eHttp); return; }
    mbLog('http');
    // perf(live-load, 2026-12-25): 首载阶段打点（bpc/log → hilog）。页面 load 后打一次：
    // navigation timing（dns/conn/ttfb/dcl/load）+ resource 汇总（数量/传输字节/最慢一条）。
    // 用途：分清 loadURL→preload 1.1s、preload→did-finish-load 1.9s、did-finish-load→playing 2.4s 里网络 vs JS 各占多少。
    var __perfLog = function (msg) {
      try {
        var _eP = require('electron');
        if (_eP && _eP.ipcRenderer && typeof _eP.ipcRenderer.send === 'function') {
          _eP.ipcRenderer.send('bpc/log', '[perf] ' + msg);
        }
      } catch (eP) {}
    };
    (function () {
      var fired = false;
      function reportLoad() {
        if (fired) { return; }
        fired = true;
        try {
          var host = '';
          try { host = String(location.host || ''); } catch (eH) {}
          var navs = performance.getEntriesByType ? performance.getEntriesByType('navigation') : [];
          var n = navs && navs[0];
          if (n) {
            __perfLog('nav host=' + host +
              ' dns=' + Math.round(n.domainLookupEnd - n.domainLookupStart) +
              ' conn=' + Math.round(n.connectEnd - n.connectStart) +
              ' req=' + Math.round(n.requestStart - n.connectEnd) +
              ' ttfb=' + Math.round(n.responseStart - n.requestStart) +
              ' resp=' + Math.round(n.responseEnd - n.responseStart) +
              ' dcl=' + Math.round(n.domContentLoadedEventEnd) +
              ' load=' + Math.round(n.loadEventEnd > 0 ? n.loadEventEnd : performance.now()) +
              ' at=' + Math.round(performance.now()));
          }
          var rs = performance.getEntriesByType ? performance.getEntriesByType('resource') : [];
          var total = 0; var max = 0; var slow = ''; var cnt = rs ? rs.length : 0;
          for (var i = 0; i < cnt; i++) {
            var r = rs[i];
            total += (r.transferSize || 0);
            if ((r.duration || 0) > max) { max = r.duration; slow = String(r.name || '').slice(-70); }
          }
          __perfLog('res host=' + host + ' n=' + cnt + ' kb=' + Math.round(total / 1024) + ' slow=' + Math.round(max) + 'ms ' + slow);
        } catch (eR) {}
      }
      try {
        if (document.readyState === 'complete') { setTimeout(reportLoad, 0); }
        else {
          // fix(perf v2, 2026-12-25): load 事件里同步读 loadEventEnd 恒为 0（规范：等 load 所有回调跑完才写入）→ 推到宏任务
          window.addEventListener('load', function () { setTimeout(reportLoad, 0); }, { once: true });
        }
      } catch (eA) {}
    })();
    // fix(fs-exit v2, 2026-12-25): B 站真全屏走 HTML5 Fullscreen API。退出全屏时 Chromium 只还原页面，
    // 窗口可能还停在 FULL_SCREEN（老壳 11-28/12-05 顽疾「双击退全屏窗口不缩」）。监听 fullscreenchange：
    // 全屏→非全屏时主动 invoke('window/setFullScreen', false)（主进程 handleSetFullScreen 做三级复验）；进入只打日志。
    try {
      var __fsWas = false;
      try { __fsWas = !!(document.fullscreenElement || document.webkitFullscreenElement); } catch (eF0) {}
      var __fsChange = function () {
        try {
          var cur = !!(document.fullscreenElement || document.webkitFullscreenElement);
          var prev = __fsWas;
          __fsWas = cur;
          if (cur === prev) { return; }
          __perfLog('fsx ' + (cur ? 'enter' : 'exit') + ' at=' + Math.round(performance.now()) + ' host=' + (location.host || ''));
          // fix(fs-sync v1, 2026-12-29 / r72): 进入/退出都通知主进程（原先只在退出时 invoke）。主进程 handleSetFullScreen
          // 除 Electron setFullScreen 外还会写 .bpc-fs-req，让目标窗口 ArkTS 按原生 window 状态直接 maximize/recover，
          // 修后台/系统三键还原后 Electron/CPF fullscreen 状态失步（退出不缩窗 / 再进不全屏）。
          try {
            var _eFs = require('electron');
            if (_eFs && _eFs.ipcRenderer && typeof _eFs.ipcRenderer.invoke === 'function') {
              _eFs.ipcRenderer.invoke('window/setFullScreen', cur)['catch'](function () {});
            }
          } catch (eFsInv) {}
        } catch (eFs1) {}
      };
      document.addEventListener('fullscreenchange', __fsChange);
      document.addEventListener('webkitfullscreenchange', __fsChange);
    } catch (eFs2) {}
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
      // fix(perf-e0 v1, 2026-12-25): 原先这里会做 `ipcRenderer.sendSync('bili/bridgePortInfo')` 问主进程端口。
      // 主进程（index.js/main/index.js/main/app.js）从未注册该 handler（旧壳 index.js 有，新壳移植时漏了），
      // 实测三份冷启动日志 preload end→bridgeport probe 空 5.3~5.7s、且结果永远是 src=file：
      // 这段同步 IPC 是纯摆设 + 纯阻塞（无响应的 sendSync 会卡住渲染进程主线程，HTML 解析与子资源请求全停）。
      // 直接删除；端口发现走 1) env → 3) 端口文件 → 4) userData/temp → 5) /proc → 6) 默认 23333。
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
    mbLog('portinfo src=' + PORT_INFO.src + ' port=' + PORT_INFO.port);
    var PORT = PORT_INFO.port;
    // keep-alive 连接池：状态 / 探针 / 长轮询共用，避免每请求建连。
    var agent;
    try {
      agent = new http.Agent({ keepAlive: true, keepAliveMsecs: 30000, maxSockets: 4, maxFreeSockets: 2 });
    } catch (eAgent) { agent = undefined; }
    mbLog('agent');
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
          // fix(splash-webhide v1, 2026-12-24): 延后再通知壳层撤掉 ArkUI 覆盖层，等网页把「首页首帧」
          // 真正提交给合成器，避免覆盖层先撤、露出上一帧网页 splash 大 logo。
          // perf(e7, 2026-12-25): 260 → 100ms（bug 建议，−0.16s；若实测有闪再回调）。
          setTimeout(function () {
            try {
              probe('splashReady');
              bridgeLog('splashReady signaled');
            } catch (eSig) {}
          }, 100);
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

    // fix(tray-state v2, 2026-12-24): 关播放窗/直播窗时页面调 window/forceClose（hideAbility），
    // pagehide/beforeunload 不触发、页面实例仍在（旧壳实测）。在调用处补发 kind='gone'，
    // 让 ArkTS 立刻把该窗口从 ShareMetaService 页面表移除（托盘三项与碰一碰候选同步更新）。
    try {
      var _eFC = require('electron');
      if (_eFC && _eFC.ipcRenderer) {
        var _wrapIpc = function (name) {
          var orig = _eFC.ipcRenderer[name];
          if (typeof orig !== 'function') { return; }
          _eFC.ipcRenderer[name] = function () {
            try {
              var ch = arguments.length > 0 ? String(arguments[0]) : '';
              if (ch === 'window/forceClose') {
                try { reportGone(); } catch (eFG) {}
              }
            } catch (eFW) {}
            return orig.apply(_eFC.ipcRenderer, arguments);
          };
        };
        _wrapIpc('invoke');
        _wrapIpc('send');
        _wrapIpc('sendSync');
      }
    } catch (eFC0) {}

    // feat(adblock v3, 2026-12-24): 广告屏蔽——首页推荐流 + 搜索页（iframe/独立页）+ 播放页。
    // 依据 v1.21.2-1 render 包源码核对（不靠线上网页版猜）：
    //   · 首页（index.458ec876.js）：PictureAdCard 根 `.picture-ad-card`，渲染在栅格项
    //     `.app_home--video-item` 内；隐藏栅格项后后面的卡片自动补位（旧壳实测）。首页只有这一种广告卡。
    //   · 搜索页（search.8cefc34f.js，主窗 `iframe#appSearchFrame` 内嵌 search.html，同源）：
    //     结果项 `.video-list-item` 内有两种广告卡：
    //       picture_ad → `.picture-ad-card.search-ad`；
    //       video_ad   → `.bili-video-card`，新样式带 `.bili-video-card__stats__ad-icon` 或
    //                    `.bili-video-card__info--author-rcmd`（广告文案），旧样式带广告统计图标
    //                    `.danmaku-icon`（该 class 全包仅 isAd 分支渲染），以及作者行的
    //                    PaletteCreativeAd 粉色图标（svg 内 fill="#F69"/"#FFBAD1"；正常卡是
    //                    WidgetUp 的 currentColor 图标，class 同名，所以按 svg fill 区分）。
    //     隐藏目标统一是 `.video-list-item`（flex 栅格项，隐藏后自动补位，不留空白）。
    //   · 播放页（player.38376ca7.js）：右侧栏广告块容器 `.ad-area`（PictureAdCard / flyVideo /
    //     占位都在这一个块里），整块隐藏后推荐列表自动上移。
    // 所有隐藏都用 display:none!important + data-bili-ad-hidden 标记（幂等）；不删节点（Vue 复用）；
    // 5s 自愈校验：被藏元素里已无广告标记（Vue 复用成正常卡）就还原。关闭开关：
    // localStorage.__bili_adblock_off = '1' 后刷新。
    function startAdblock() {
      try {
        var pth = String((location && location.pathname) || '');
        var pageKind = '';
        if (pth.indexOf('index.html') >= 0) { pageKind = 'home'; }
        else if (pth.indexOf('player.html') >= 0) { pageKind = 'player'; }
        else if (pth.indexOf('search.html') >= 0) { pageKind = 'search'; }
        if (pageKind === '') { return; }
        try { if (localStorage.getItem('__bili_adblock_off') === '1') { return; } } catch (eAB1) {}
        var AD_SEL_HOME = '.picture-ad-card';
        var AD_SEL_SEARCH = '.picture-ad-card, .bili-video-card__stats__ad-icon, .bili-video-card__info--author-rcmd, .danmaku-icon';
        var PINK_SEL = '.bili-video-card__info--author-ico svg [fill="#F69"], .bili-video-card__info--author-ico svg [fill="#FFBAD1"]';
        var ATTR = 'data-bili-ad-hidden';
        var hiddenN = 0, lastRep = 0;

        function report(kind) {
          var now = 0;
          try { now = Date.now(); } catch (eT) {}
          if (hiddenN <= 10 || now - lastRep > 15000) {
            lastRep = now;
            try { probe('adblock', 'hidden=' + hiddenN + '&page=' + kind); } catch (eP) {}
          }
        }
        function hideEl(el, kind) {
          if (!el || !el.style) { return; }
          try {
            if (el.getAttribute(ATTR) === '1') { return; }
            el.setAttribute(ATTR, '1');
            el.style.setProperty('display', 'none', 'important');
            hiddenN += 1;
          } catch (eH) { return; }
          report(kind);
        }
        function upTo(el, re, max) {
          var cur = el;
          for (var i = 0; i < max && cur; i++) {
            cur = cur.parentElement;
            if (!cur) { break; }
            var cn = '';
            try { cn = cur.getAttribute('class') || ''; } catch (eC) { continue; }
            if (cn && re.test(cn)) { return cur; }
          }
          return null;
        }
        // 从广告标记向上找「要隐藏的容器」；找不到就退化隐藏标记自身（宁可留缝，不可漏）。
        function pickHost(mark, kind) {
          var host = null;
          if (kind === 'home') {
            host = upTo(mark, /(^|\s)app_home--video-item(\s|$)/, 4);
            return host || mark;
          }
          if (kind === 'search') {
            host = upTo(mark, /(^|\s)video-list-item(\s|$)/, 8);
            if (host) { return host; }
            host = upTo(mark, /(^|\s)bili-video-card(\s|$)/, 6);
            return host || mark;
          }
          return mark;
        }
        function scanRoot(root, kind) {
          if (!root || !root.querySelectorAll) { return; }
          try {
            if (kind === 'home') {
              try {
                if (root.nodeType === 1 && root.matches && root.matches(AD_SEL_HOME)) {
                  hideEl(pickHost(root, kind), kind);
                }
              } catch (eSelf) {}
              var marks = null;
              try { marks = root.querySelectorAll(AD_SEL_HOME); } catch (eS0) { return; }
              for (var i = 0; i < marks.length; i++) { hideEl(pickHost(marks[i], kind), kind); }
            } else if (kind === 'search') {
              try {
                if (root.nodeType === 1 && root.matches && root.matches(AD_SEL_SEARCH)) {
                  hideEl(pickHost(root, kind), kind);
                }
              } catch (eSelf2) {}
              var marks2 = null;
              try { marks2 = root.querySelectorAll(AD_SEL_SEARCH); } catch (eS1) { return; }
              for (var j = 0; j < marks2.length; j++) { hideEl(pickHost(marks2[j], kind), kind); }
              var pinks = null;
              try { pinks = root.querySelectorAll(PINK_SEL); } catch (eS2) { pinks = null; }
              if (pinks) {
                for (var k = 0; k < pinks.length; k++) { hideEl(pickHost(pinks[k], kind), kind); }
              }
            }
          } catch (eScan) {}
        }
        function verifyDoc(doc, kind) {
          if (!doc || !doc.querySelectorAll) { return; }
          var list = null;
          try { list = doc.querySelectorAll('[' + ATTR + '="1"]'); } catch (eV0) { return; }
          for (var i = 0; i < list.length; i++) {
            var h = list[i], stillAd = false;
            try {
              if (kind === 'home') {
                stillAd = !!h.querySelector(AD_SEL_HOME);
              } else if (kind === 'search') {
                stillAd = !!h.querySelector(AD_SEL_SEARCH) || !!h.querySelector(PINK_SEL);
              }
            } catch (eV1) { continue; }
            if (stillAd) { continue; }
            try {
              h.style.removeProperty('display');
              h.removeAttribute(ATTR);
            } catch (eV2) {}
          }
        }
        function injectCss(doc, kind) {
          try {
            if (!doc) { return; }
            var host = doc.head || doc.documentElement;
            if (!host) { return; }
            var id = '__bili_adblock_css_' + kind;
            if (doc.getElementById(id)) { return; }
            var css = '';
            if (kind === 'home') {
              css = '.app_home--video-item:has(' + AD_SEL_HOME + '),' + AD_SEL_HOME + '{display:none!important}';
            } else if (kind === 'search') {
              css = '.video-list-item:has(.picture-ad-card),' +
                '.video-list-item:has(.bili-video-card__stats__ad-icon),' +
                '.video-list-item:has(.bili-video-card__info--author-rcmd),' +
                '.video-list-item:has(.danmaku-icon),' +
                '.video-list-item:has(' + PINK_SEL + '),' +
                '.picture-ad-card{display:none!important}';
            } else if (kind === 'player') {
              // 播放页：右侧栏广告块 .ad-area（PictureAdCard/flyVideo/占位都在这一个块里，位于
              // 合集与相关推荐之间）；另兜底相关推荐卡（.app_video--rec-card / .app_ogv--rec-card）
              // 里若混入广告卡（PictureAdCard 或 shared BiliVideoCard 的 stats--adicon 广告角标）。
              css = '.ad-area{display:none!important}' +
                '.app_video--rec-card:has(.picture-ad-card),' +
                '.app_ogv--rec-card:has(.picture-ad-card),' +
                '.app_video--rec-card:has(.bili-video-card__stats--adicon),' +
                '.app_ogv--rec-card:has(.bili-video-card__stats--adicon),' +
                '.picture-ad-card{display:none!important}';
            }
            var st = doc.createElement('style');
            st.id = id;
            st.textContent = css;
            host.appendChild(st);
          } catch (eCss) {}
        }
        // 播放页广告扫描：.ad-area 整块 + 相关推荐卡里若混入广告卡
        function scanPlayer(root) {
          if (!root || !root.querySelectorAll) { return; }
          try {
            if (root.nodeType === 1 && root.matches && root.matches('.ad-area')) {
              hideEl(root, 'player');
            }
          } catch (eP0) {}
          var areas = null;
          try { areas = root.querySelectorAll('.ad-area'); } catch (eP1) { areas = null; }
          if (areas) {
            for (var a = 0; a < areas.length; a++) { hideEl(areas[a], 'player'); }
          }
          var adMarks = null;
          try { adMarks = root.querySelectorAll('.picture-ad-card, .bili-video-card__stats--adicon'); } catch (eP2) { adMarks = null; }
          if (adMarks) {
            for (var b = 0; b < adMarks.length; b++) {
              var host = upTo(adMarks[b], /(^|\s)app_video--rec-card(\s|$)/, 10) ||
                upTo(adMarks[b], /(^|\s)app_ogv--rec-card(\s|$)/, 10);
              if (host) { hideEl(host, 'player'); }
            }
          }
        }
        // 给一个 document 挂上「广告扫描 + 观察 + 自愈」（kind: home / search / player）
        function attachDoc(doc, kind) {
          if (!doc) { return; }
          var flag = '__bpcAdblock_' + kind;
          try {
            if (doc[flag]) { return; }
            doc[flag] = true;
          } catch (eFl) { return; }
          try { probe('adblock', 'attached=' + kind); } catch (eAt) {}
          var boot = function () {
            try {
              injectCss(doc, kind);
              if (!doc.documentElement) { return; }
              if (kind === 'player') {
                scanPlayer(doc.documentElement);
                try {
                  var moP = new MutationObserver(function (muts) {
                    var pend = [], i = 0, j = 0;
                    for (i = 0; i < muts.length; i++) {
                      var added = muts[i].addedNodes;
                      for (j = 0; j < added.length; j++) {
                        var nd = added[j];
                        if (nd && nd.nodeType === 1) { pend.push(nd); }
                      }
                    }
                    if (pend.length === 0) { return; }
                    if (pend.length > 40) { scanPlayer(doc.documentElement); return; }
                    for (i = 0; i < pend.length; i++) { scanPlayer(pend[i]); }
                  });
                  moP.observe(doc.documentElement, { childList: true, subtree: true });
                } catch (eMOP) {}
                try { setInterval(function () { injectCss(doc, kind); }, 1000); } catch (eIVP) {}
                return;
              }
              scanRoot(doc.documentElement, kind);
              try {
                var mo = new MutationObserver(function (muts) {
                  var pend = [], i = 0, j = 0;
                  for (i = 0; i < muts.length; i++) {
                    var added = muts[i].addedNodes;
                    for (j = 0; j < added.length; j++) {
                      var nd = added[j];
                      if (nd && nd.nodeType === 1) { pend.push(nd); }
                    }
                  }
                  if (pend.length === 0) { return; }
                  if (pend.length > 40) { scanRoot(doc.documentElement, kind); return; }
                  for (i = 0; i < pend.length; i++) { scanRoot(pend[i], kind); }
                });
                mo.observe(doc.documentElement, { childList: true, subtree: true });
              } catch (eMO) {}
              try { setInterval(function () { injectCss(doc, kind); verifyDoc(doc, kind); }, 5000); } catch (eIV) {}
            } catch (eB) {}
          };
          try {
            // 预加载在 document_start 执行时 documentElement 可能尚未创建：等 DOMContentLoaded 再 boot
            if (doc.readyState === 'loading' || !doc.documentElement) {
              doc.addEventListener('DOMContentLoaded', boot, { once: true });
            } else {
              boot();
            }
          } catch (eBoot) {}
        }
        // 主窗 / 独立搜索页
        attachDoc(document, pageKind);
        var attachSearchFrame = function () {
          try {
            var fr = document.getElementById('appSearchFrame');
            if (!fr) { return; }
            var d = null;
            try { d = fr.contentDocument; } catch (eCd) { return; }
            if (!d || !d.documentElement) { return; }
            attachDoc(d, 'search');
            if (!fr.__bpcAdblockBound) {
              fr.__bpcAdblockBound = true;
              fr.addEventListener('load', function () {
                setTimeout(function () {
                  try {
                    var d2 = fr.contentDocument;
                    if (d2) { attachDoc(d2, 'search'); }
                  } catch (eLd) {}
                }, 50);
              });
            }
          } catch (eFr) {}
        };
        if (pageKind === 'home') {
          // 搜索页是主窗里的同源 iframe（index.html 的 Search 组件：iframe#appSearchFrame src=/search.html）
          attachSearchFrame();
        }
        // 1s 重试兜底：防首拍时 documentElement/head 未就绪导致整套漏挂（attachDoc 幂等）
        try {
          setInterval(function () {
            try { attachDoc(document, pageKind); } catch (eRe0) {}
            if (pageKind === 'home') {
              try { attachSearchFrame(); } catch (eRe1) {}
            }
          }, 1000);
        } catch (eAf) {}
      } catch (eAB) {}
    }

    // feat(syswinbtn v1, 2026-12-24): 隐藏网页自绘的三键（保留占位、不改间距；系统三键由壳层开启）。
    // 只做 visibility:hidden，不动任何 margin/width/占位元素。
    //   · 主窗 index.html      → .app_header--right-btns（三键容器）
    //   · 播放窗 player.html   → .right-window-btns（三键容器）
    //   · 播放窗小窗拖条       → .app_video--dragbar-right .ico_close（系统只留关闭 ×，网页关闭图标隐藏）
    //   · universal.html       → .min-window-btn/.max-window-btn/.close-window-btn
    // 分隔线（.app_header--right-divider / .right-divider）保持可见——系统三键占位与网页三键占位等宽，
    // 分隔线在系统三键左侧，不需要隐藏（保持原样）。
    // fix(preload-opt v1, 2026-12-26): 返回是否已注入成功（true）→ 调用方可在成功后停掉 1.5s 轮询。
    function injectWinBtnHideCss() {
      try {
        if (document.getElementById('bpc-hide-web-winbtn')) { return true; }
        var css = '' +
          '.app_header--right-btns{visibility:hidden!important}' +
          '.right-window-btns{visibility:hidden!important}' +
          '.app_video--dragbar-right .ico_close{visibility:hidden!important}' +
          '.min-window-btn,.max-window-btn,.close-window-btn{visibility:hidden!important}';
        var st = document.createElement('style');
        st.id = 'bpc-hide-web-winbtn';
        st.textContent = css;
        var host = document.head || document.documentElement;
        if (!host) { return false; }
        host.appendChild(st);
        return true;
      } catch (eWb) {
        return false;
      }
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
          // perf(o3, 2026-12-25): 原来每次 _ctrlBind 都把 lastCtrlSig 清空 —— 没有 .app_player 的窗口（主窗）
          // 1s 兜底每次都重新 bind → 强制重发 probe miniMode（实测 160 条/2.5min）。现在不清 sig：
          // 状态没变 reportMiniMode 直接 return；真的换元素/换状态才发。
          reportMiniMode(false);
        } catch (eCb) {}
      };
      _ctrlBind();
      setTimeout(_ctrlBind, 1200);
      setTimeout(_ctrlBind, 3000);
      var _ctrlTick = 0;
      setInterval(function () {
        try {
          _ctrlTick++;
          if (!_ctrlEl || !_ctrlEl.isConnected || !_bodyMo) {
            // 没有 .app_player 的窗口不必每秒 querySelector；每 5s 试一次重新查找
            if (_ctrlTick % 5 === 0) { _ctrlBind(); }
          } else {
            reportMiniMode(false);
          }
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
    // fix(progress-sync v1, 2026-12-26): ev = 触发事件名；state 新增 'buffering'（readyState<3 或 seeking）；
    // rate = v.playbackRate。壳层据此按华为规范只在状态/进度/倍速变化时更新 AVPlaybackState。
    function report(force, ev) {
      var v = hooked;
      if (!v) { return; }
      // fix(main-preview v1, 2026-12-26): 主窗 index.html（首页/搜索页等）里的 hover 预览 video 永远不进播控。
      // 原判断只在 ArkTS 侧用 payload.url（= video 的 ownerDocument URL）是否含 index.html；搜索页预览 video 的
      // ownerDocument URL 不含 index.html（子文档/不同 URL），导致漏判 → 主窗预览被当播放窗建了 AVSession，
      // 播控卡片显示"搜索-哔哩哔哩"且点击激活主窗。这里按本窗口顶层 URL 提前早退（双保险）。
      var _topForShell = topUrl();
      if (_topForShell.indexOf('player.html') < 0 && _topForShell.indexOf('index.html') >= 0) { return; }
      // feat(avsession-v4): 已挂钩但没有窗口 id（预热窗 Ability 可能刚创建）→ 重查。
      if (HWID === 0) { try { queryWindowId(false); } catch (eQw) {} }
      var now = Date.now();
      var paused = false;
      try { paused = !!(v.paused || v.ended); } catch (eP) {}
      var buffering = false;
      try { buffering = !paused && (!!v.seeking || v.readyState < 3); } catch (eBuf) {}
      var stateStr = paused ? 'paused' : (buffering ? 'buffering' : 'playing');
      var rate = 1;
      try {
        if (typeof v.playbackRate === 'number' && isFinite(v.playbackRate) && v.playbackRate > 0) { rate = v.playbackRate; }
      } catch (eRate) {}
      // 缓冲时不每 5s 空转上报（恢复由 playing 事件强制补报）
      var cadence = (paused || buffering) ? POS_INTERVAL_PAUSED : POS_INTERVAL_PLAYING;

      var msTitle = '';
      var msArtist = '';
      var cover = '';
      try {
        var msObj = navigator.mediaSession;
        var md = msObj && msObj.metadata;
        if (md) {
          if (md.title) { msTitle = String(md.title).slice(0, 120); }
          // fix(avsession-owner v1, 2026-12-26): 原来 artist 硬编码 '哔哩哔哩'（播控卡片作者栏显示
          // 应用名）。改为上报页面 mediaSession.metadata.artist（B 站给 UP 主名），拿不到就给空，
          // 壳层再用官方接口的 owner.name / 主播 uname 补上。
          if (md.artist) { msArtist = String(md.artist).slice(0, 80); }
          if (msArtist === '哔哩哔哩' || msArtist.toLowerCase() === 'bilibili') { msArtist = ''; }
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
        artist: msArtist,
        cover: cover || '',
        duration: duration,
        position: position,
        state: stateStr,
        rate: rate,
        ev: ev || '',
        hasPrev: hasPrevBtn,
        hasNext: hasNextBtn,
        url: pageUrl(),
        top: topUrl()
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

    var __perfPlayed = false;
    function onState(ev) {
      var evName = '';
      try {
        if (ev && typeof ev === 'object' && typeof ev.type === 'string') { evName = ev.type; }
        else if (typeof ev === 'string') { evName = ev; }
      } catch (eEv) {}
      report(true, evName);
      // perf(live-load v2): 首次 playing 补抓（hook 晚于 playing 时用）
      try {
        if (!__perfPlayed && hooked && !hooked.paused && hooked.readyState >= 2) {
          __perfPlayed = true;
          __perfLog('video playing(detected) at=' + Math.round(performance.now()) + ' host=' + (location.host || ''));
        }
      } catch (ePo) {}
    }

    function unhook(prev) {
      try {
        prev.removeEventListener('play', onState);
        prev.removeEventListener('pause', onState);
        prev.removeEventListener('seeked', onState);
        prev.removeEventListener('seeking', onState);
        prev.removeEventListener('waiting', onState);
        prev.removeEventListener('stalled', onState);
        prev.removeEventListener('playing', onState);
        prev.removeEventListener('ratechange', onState);
        prev.removeEventListener('ended', onState);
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
        // fix(progress-sync v1, 2026-12-26): 缓冲/seek/恢复/倍速事件 → 立即上报，供壳层上报 BUFFERING/PLAY 与倍速
        v.addEventListener('seeking', onState);
        v.addEventListener('waiting', onState);
        v.addEventListener('stalled', onState);
        v.addEventListener('playing', onState);
        v.addEventListener('ratechange', onState);
        v.addEventListener('ended', onState);
        v.addEventListener('durationchange', onState);
      } catch (e) {}
      probe('hooked', 'n=1');
      bridgeLog('hooked');
      // perf(live-load v2, 2026-12-25): 视频事件打点。hook 常在 playing 之后才挂上（video 先播、1s tick 后才 hook），
      // 所以先打当前状态，再由 onState() 补抓「首次 playing」；loadedmetadata/canplay 监听保留兜底。
      try {
        __perfLog('video hook readyState=' + v.readyState + ' paused=' + v.paused + ' at=' + Math.round(performance.now()) + ' host=' + (location.host || ''));
      } catch (ePh) {}
      __perfPlayed = false;
      try {
        var vlog = function (ev) { return function () { __perfLog('video ' + ev + ' at=' + Math.round(performance.now()) + ' host=' + (location.host || '')); }; };
        v.addEventListener('loadedmetadata', vlog('loadedmetadata'), { once: true });
        v.addEventListener('canplay', vlog('canplay'), { once: true });
        v.addEventListener('playing', vlog('playing'), { once: true });
      } catch (ePv) {}
      onState();
    }

    // ===== 查找挂钩（1s 主循环调用） =====
    // 已挂钩：1s 存活检查；每 10s 走一次 findVideo(true) 安全网（主文档有 video 时仍是轻量，
    // 仅轻量落空才深扫 shadowRoot/iframe）。未挂钩：轻量 1s；轻量落空后每 2s 深扫一次。
    var lastFoundBeat = 0;
    var lastDeepAt = 0;
    var DEEP_WHILE_HOOKED = 10000;
    // perf(o3, 2026-12-25): 未挂钩时的深扫（shadowRoot/iframe 全量）2s → 5s
    var DEEP_WHEN_EMPTY = 5000;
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

    // 未挂钩时的 DOM 快照诊断（60s 节流，避免刷探针；perf(o3) 30s→60s）。
    var lastDiag = 0;
    function diagnoseNow() {
      if (hooked) { return; }
      var now = Date.now();
      if (now - lastDiag < 60000) { return; }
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
      // feat(quickbar-task): 页面跳转不依赖 video，必须在 hooked 检查之前处理；
      // 只在主窗执行（命令是广播给所有窗口的，播放窗改 hash 会污染播放页）。
      if (cmd.indexOf('nav:') === 0) {
        try {
          var pthNav = String(location.pathname || '');
          if (pthNav.indexOf('index.html') >= 0) { location.hash = '#/' + cmd.substring(4); }
        } catch (eNav) {}
        probe('exec', 'cmd=' + encodeURIComponent(cmd) + '&nav=1');
        return;
      }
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
    probe('bridgeport', 'src=' + PORT_INFO.src + '&port=' + PORT_INFO.port + '&aidx=' + PORT_INFO.idx +
      '&tailms=' + (Date.now() - __mbT0));
    try { watchSplashReady(); } catch (eWatch0) {}
    // ===== feat(share-card): 页面信息轮询 (2026-10-18) =====
    // 为什么单独上报：空间页 / 直播页 / 全屏图片**没有 video 元素**，
    // report() 在 `if (!v) return` 处早退，ArkTS 永远收不到"用户在哪一页"。
    // 这里 1s 检查一次，只在 (kind|id|img|url) 变化时 POST /share/page，开销可忽略。
    var lastPageSig = '';

    // feat(share-window): ArkTS 侧在加载 URL 时追加的窗口 id（`__arkwid=<windowId>`）。
    // 为什么需要：碰一碰回调是**按 windowId 分发**的，但页面状态是按 iid 上报的，
    // 两者对不上号 → 同时开播放页 + 直播页时只能"猜最新的"，必然串（实测 2026-10-18）。
    // 读一次就缓存：页面内部路由跳转（hash 变化）保留 query，但导航到别的 URL 可能丢，缓存兜住。
    var ARK_WID = (function () {
      try {
        var m = /[?&]__arkwid=(\d+)/.exec(String(location.search || ''));
        if (m) { return m[1]; }
        m = /[?&]__arkwid=(\d+)/.exec(String(location.href || ''));
        if (m) { return m[1]; }
      } catch (eW) {}
      return '';
    })();
    try {
      if (ARK_WID) { window.__biliArkWid = ARK_WID; }
    } catch (eW2) {}

    function isBiliImg(src) {
      return /^https?:\/\/[^\/]*hdslb\.com\//.test(src) || /^https?:\/\/[^\/]*bilibili\.com\//.test(src);
    }

    // ===== 全屏图片识别 =====
    // B1 修复（2026-10-18 实测）：B 站评论图片查看器是 Gallery 组件，图片挂在
    // `.v_gallery--screen--pic` 的 **background-image** 上（不是 <img>），
    // 上一版只找 <img> 永远命中不了，于是碰一碰仍然分享当前视频。
    // 元素及其祖先链是否"此刻真的显示在屏幕上"。
    // 为什么必须查祖先：B 站查看器关闭时**不销毁 DOM**，只把外层容器隐藏/透明，
    // 于是 `.v_gallery--screen--pic` 依然存在、background-image 依然在 —— 只看元素自身会一直命中
    // （实测 2026-10-18：已退出全屏仍传图片）。display / visibility / opacity / 尺寸四项都查。
    function chainVisible(el) {
      var e = el;
      for (var d = 0; e && d < 12; d++, e = e.parentElement) {
        try {
          var st = getComputedStyle(e);
          if (!st) { continue; }
          if (st.display === 'none' || st.visibility === 'hidden') { return false; }
          if (parseFloat(st.opacity || '1') < 0.05) { return false; }
          if (st.pointerEvents === 'none' && d === 0) {
            // 查看器遮罩层通常带 pointer-events:none 的只是内部装饰，不据此判死；
            // 这里仅记录（真正的判据是尺寸与可见性）。
          }
          if (e.getBoundingClientRect) {
            var r0 = e.getBoundingClientRect();
            if (r0.width <= 1 || r0.height <= 1) { return false; }
          }
        } catch (eV) {
          return false;
        }
      }
      return true;
    }

    function galleryImageUrl() {
      try {
        var g = document.querySelector('.v_gallery');
        if (!g) { return ''; }
        var pic = g.querySelector('.v_gallery--screen--pic');
        if (!pic) { return ''; }
        // 【关键】必须确认查看器此刻真的盖在屏幕上：
        //   ① 自身与祖先链可见（display/visibility/opacity/尺寸）
        //   ② 图片层矩形覆盖屏幕中心（查看器必然盖住中心；关闭后矩形塌陷或移走）
        if (!chainVisible(pic)) { return ''; }
        var vw0 = window.innerWidth || 0;
        var vh0 = window.innerHeight || 0;
        if (vw0 <= 0 || vh0 <= 0) { return ''; }
        try {
          var rp = pic.getBoundingClientRect();
          var cx0 = vw0 / 2;
          var cy0 = vh0 / 2;
          if (!(rp.left <= cx0 && cx0 <= rp.right && rp.top <= cy0 && cy0 <= rp.bottom)) {
            return '';
          }
        } catch (eRect) { return ''; }
        var bg = '';
        try { bg = getComputedStyle(pic).backgroundImage || ''; } catch (eBg) {}
        var m = /url\(\s*["']?(.*?)["']?\s*\)/.exec(bg);
        if (m && m[1] && m[1].indexOf('data:') !== 0) { return m[1]; }
        var im = pic.querySelector('img');
        if (im) {
          var s1 = im.currentSrc || im.src || '';
          if (s1) { return s1; }
        }
      } catch (eG) {}
      return '';
    }

    // 兜底：屏幕中心命中（O(1)，不遍历 DOM）。放大图必然盖住屏幕中心，
    // 从命中的元素向上找 8 层，接受 <img> 或 background-image。
    function pickImgFromElement(start) {
      var e = start;
      for (var d = 0; e && d < 8; d++, e = e.parentElement) {
        try {
          // 排除播放器自身的封面海报/视频层（那也是大 <img>，但不是"用户点开的大图"）
          if (e.closest && e.closest('.bpx-player-container, .app_player--wrap, .bpx-player-video-wrap')) {
            return null;
          }
          if (e.tagName === 'IMG') {
            var s2 = e.currentSrc || e.src || '';
            if (s2 && isBiliImg(s2)) { return { el: e, src: s2 }; }
            continue;
          }
          var bg2 = '';
          try { bg2 = getComputedStyle(e).backgroundImage || ''; } catch (eBg2) {}
          var m2 = /url\(\s*["']?(.*?)["']?\s*\)/.exec(bg2);
          if (m2 && m2[1] && m2[1].indexOf('data:') !== 0 && isBiliImg(m2[1])) {
            return { el: e, src: m2[1] };
          }
        } catch (eP) {}
      }
      return null;
    }

    // fix(preload-opt v1, 2026-12-26): pageKindInfo 每秒调本函数 → 没有大图/画廊的页面也每秒做
    // elementsFromPoint + 多层 getComputedStyle（hit-test 最贵）。加 2s TTL（同 URL+hash 复用结果）。
    var fsImgCache = { at: 0, key: '', val: '' };
    function fullscreenImageUrl() {
      var key = '';
      try { key = topUrl() + '|' + String(location.hash || ''); } catch (eFsKey) {}
      var now = Date.now();
      if (key.length > 0 && fsImgCache.key === key && (now - fsImgCache.at) < 2000) { return fsImgCache.val; }
      var val = fullscreenImageUrlRaw();
      if (key.length > 0) { fsImgCache = { at: now, key: key, val: val }; }
      return val;
    }

    function fullscreenImageUrlRaw() {
      try {
        var g = galleryImageUrl();
        if (g) { return g; }
        var vw = window.innerWidth || 0;
        var vh = window.innerHeight || 0;
        if (vw <= 0 || vh <= 0) { return ''; }
        if (document.visibilityState && document.visibilityState !== 'visible') { return ''; }
        var cand = null;
        try {
          var els = document.elementsFromPoint ? document.elementsFromPoint(vw / 2, vh / 2) : [];
          for (var i = 0; i < els.length && !cand; i++) { cand = pickImgFromElement(els[i]); }
        } catch (eEfp) {}
        if (!cand) { return ''; }
        var r = cand.el.getBoundingClientRect();
        if (r.width <= 0 || r.height <= 0) { return ''; }
        // 面积 ≥40% 视口，或单边覆盖 ≥85%（竖图在宽屏上面积占比天然很小）
        var big = (r.width * r.height >= vw * vh * 0.40) ||
          (r.height >= vh * 0.85) || (r.width >= vw * 0.85);
        if (!big) { return ''; }
        var st = null;
        try { st = getComputedStyle(cand.el); } catch (eSt) {}
        if (st && (st.visibility === 'hidden' || st.display === 'none')) { return ''; }
        if (st && parseFloat(st.opacity || '1') < 0.5) { return ''; }
        return cand.src;
      } catch (eFs) {
        return '';
      }
    }

    // 顶层页面 URL：pageUrl() 取的是"被 hook 的 video 所在文档"，直播页/播放页
    // 有时视频在 iframe 里 → 拿到 iframe 地址；反之顶层又可能是 universal.html。
    // 所以下面**两个都算一遍**，取更具体的那个（见 kindRank）。
    function topUrl() {
      try {
        var u = String(location.href || '');
        if (u.length > 0) { return u.slice(0, 300); }
      } catch (eTU) {}
      return pageUrl();
    }

    function kindRank(k) {
      if (k === 'image') { return 6; }
      if (k === 'season' || k === 'live' || k === 'space' || k === 'read' ||
        k === 'search' || k === 'dynamic') { return 5; }
      if (k === 'video') { return 4; }
      return 0;
    }

    // 单个 URL 的类型判定（url 已含 query；hash 只在顶层有效）
    // fix(preload-opt v1, 2026-12-26): pageKindInfo 每秒对 main/sub 各调一次（~10 条正则）→ 按 url+hash 记忆化。
    var classifyCache = new Map();
    function classifyUrl(url, hash) {
      var k = url + '\n' + hash;
      var hit = classifyCache.get(k);
      if (hit !== undefined) { return hit; }
      var r = classifyUrlRaw(url, hash);
      if (classifyCache.size > 16) { classifyCache.clear(); }
      classifyCache.set(k, r);
      return r;
    }

    function classifyUrlRaw(url, hash) {
      var q = url + ' ' + hash;
      var kind = 'other';
      var id = '';

      // ① 播放页（player.html）——最优先，其余都是主窗 hash 路由
      if (url.indexOf('player.html') >= 0) {
        kind = 'video';
        var mb = /[?&]bvid=(BV[0-9A-Za-z]{10})/.exec(q);
        if (mb) {
          id = mb[1];
        } else {
          var mb2 = /BV[0-9A-Za-z]{10}/.exec(q);
          if (mb2) { id = mb2[0]; }
        }
      // ② UP主空间
      } else if (hash.indexOf('/page/space') >= 0) {
        kind = 'space';
        var ms = /[?&]mid=(\d+)/.exec(q);
        if (ms) { id = ms[1]; }
      // ③ 番剧 / 影视详情（season-details，或 bangumi 的 ss/ep 链接）
      } else if (hash.indexOf('/page/season-details') >= 0 || url.indexOf('bangumi.bilibili.com') >= 0 ||
        /bangumi\/play\/(?:ss|ep)\d+/.test(q)) {
        kind = 'season';
        var mss = /[?&]season_id=(\d+)/.exec(q);
        if (mss) { id = mss[1]; }
        if (id.length === 0) {
          var mse = /[?&]ep_id=(\d+)/.exec(q);
          if (mse) { id = 'ep' + mse[1]; }
        }
        if (id.length === 0) {
          var msp = /bangumi\/play\/(ss|ep)(\d+)/.exec(q);
          if (msp) { id = (msp[1] === 'ep' ? 'ep' : '') + msp[2]; }
        }
      // ④ 搜索页
      } else if (hash.indexOf('/search') >= 0 || url.indexOf('search.bilibili.com') >= 0) {
        kind = 'search';
        var mk = /[?&]keyword=([^&#\s]+)/.exec(q);
        if (mk) {
          try { id = decodeURIComponent(mk[1]); } catch (eK) { id = mk[1]; }
        }
      // ⑤ 专栏
      } else if (hash.indexOf('/page/read') >= 0 || url.indexOf('read.bilibili.com') >= 0 ||
        /\/read\/cv\d+/.test(q)) {
        kind = 'read';
        var mr = /(?:cvid=|cv=|\/read\/cv|\/cv)(\d+)/.exec(q);
        if (mr) { id = mr[1]; }
      // ⑥ 动态（聚合页无 id 也可分享；详情弹窗拿不到 id，按聚合页处理）
      } else if (hash.indexOf('/page/dynamic') >= 0) {
        kind = 'dynamic';
        var md = /[?&](?:dynamic_id|id)=(\d+)/.exec(q);
        if (md) { id = md[1]; }
      // ⑦ 直播：live.bilibili.com/{desktop|blanc}/<roomId> 与 /<roomId>、?room_id=
      } else if (hash.indexOf('/page/live') >= 0 || url.indexOf('live.bilibili.com') >= 0) {
        kind = 'live';
        var ml = /live\.bilibili\.com\/(?:[A-Za-z0-9_\-]+\/)*(\d+)/.exec(url);
        if (!ml) { ml = /[?&]room_id=(\d+)/.exec(q); }
        if (!ml) { ml = /live\.bilibili\.com\/(?:[A-Za-z0-9_\-]+\/)*(\d+)/.exec(hash); }
        if (ml) { id = ml[1]; }
      // ⑧ 主窗内的视频详情页
      } else if (hash.indexOf('/page/video') >= 0) {
        kind = 'video';
        var mv = /BV[0-9A-Za-z]{10}/.exec(q);
        if (mv) { id = mv[0]; }
      }
      return { kind: kind, id: id };
    }

    function pageKindInfo() {
      var url = topUrl();
      var alt = '';
      try { alt = pageUrl(); } catch (eAlt) {}
      var hash = '';
      try { hash = String(location.hash || ''); } catch (eH) {}
      var main = classifyUrl(url, hash);
      var sub = (alt.length > 0 && alt !== url) ? classifyUrl(alt, '') : { kind: 'other', id: '' };
      var pick = kindRank(main.kind) >= kindRank(sub.kind) ? main : sub;
      var img = fullscreenImageUrl();
      var kind = img ? 'image' : pick.kind;
      return { kind: kind, id: pick.id, img: img, url: url };
    }

    // B2 修复：页面状态必须能分辨"是哪个窗口"。每次 POST 都带 iid（本窗口唯一），
    // ArkTS 侧按 iid 分桶；再配合 5s 心跳判断窗口是否还活着。
    //
    // 「心跳」= 页面每隔几秒喊一声"我还在"。ArkTS 和网页是两个进程，ArkTS 拿不到
    // "这个网页窗口被关了"的回调（页面里的 iid 是网页自己生成的，ArkTS 对不上号），
    // 所以用"多久没喊话"来反推窗口是否已关。
    //
    // 但干等超时太笨：**关窗瞬间网页自己最清楚**，所以加了快速通道——
    //   点右上角 ×、Ctrl+W、terminateSelf、Alt+F4 …… 都会触发 pagehide/beforeunload，
    //   这里立刻发一条 kind='gone'，ArkTS 收到就把该窗口的页面状态删掉（0 延迟）。
    // 心跳只剩"兜底"作用：进程被强杀/崩溃时不会触发 pagehide，才靠超时兜。
    var lastPageSentAt = 0;

    function postPage(payload, cb) {
      try {
        var body = JSON.stringify(payload);
        var req = http.request({
          host: '127.0.0.1', port: PORT, path: '/share/page', method: 'POST', agent: agent,
          headers: { 'Content-Type': 'application/json', 'Content-Length': byteLen(body) }
        }, function (res) {
          res.resume();
          if (cb) { try { cb(); } catch (eCb) {} }
        });
        req.on('error', function () { if (cb) { try { cb(); } catch (eCb2) {} } });
        req.end(body);
        return true;
      } catch (e) {
        return false;
      }
    }

    function visibilityFlag() {
      try { return (document.visibilityState === 'hidden') ? 1 : 0; } catch (e) { return 0; }
    }

    // feat(share-rect): 窗口几何（**物理像素**），用来把"这一页"对上"被碰的那个窗口"。
    // 背景：碰一碰回调按 windowId 分发，但网页侧拿不到 ArkTS 窗口 id（URL 注入实测无效：
    //   窗口 URL 由 libelectron 内部决定，ArkTS 的 startUri 恒为空，__arkwid 注不进去）。
    //   而几何两边都有：renderer 的 screenX/screenY × dpr ↔ ArkTS 的 windowRect（同为物理像素）。
    // 无装饰窗口（本工程已隐藏系统标题栏）下两者左上角重合，所以可直接比对。
    function winGeom() {
      try {
        var dpr = window.devicePixelRatio || 1;
        var sx = (typeof window.screenX === 'number') ? window.screenX : (window.screenLeft || 0);
        var sy = (typeof window.screenY === 'number') ? window.screenY : (window.screenTop || 0);
        var ow = window.outerWidth || 0;
        var oh = window.outerHeight || 0;
        if (ow <= 0 || oh <= 0) { return null; }
        return {
          sx: Math.round(sx * dpr),
          sy: Math.round(sy * dpr),
          ow: Math.round(ow * dpr),
          oh: Math.round(oh * dpr)
        };
      } catch (e) {
        return null;
      }
    }

    function pageTick() {
      var info = pageKindInfo();
      var geom = winGeom();
      var sig = info.kind + '|' + info.id + '|' + info.img + '|' + info.url + '|' + visibilityFlag() +
        '|' + (geom ? (geom.sx + ',' + geom.sy + ',' + geom.ow + 'x' + geom.oh) : 'nog');
      var now = Date.now();
      var changed = sig !== lastPageSig;
      // 未变化也要每 5s 发一次心跳（窗口存活信号，ArkTS 侧据此兜底判定窗口是否已关）
      if (!changed && (now - lastPageSentAt < 5000)) { return; }
      lastPageSig = sig;
      lastPageSentAt = now;
      postPage({
        iid: IID,
        url: info.url,
        kind: info.kind,
        id: info.id,
        img: info.img,
        title: pageTitle(),
        vis: visibilityFlag(),
        awid: ARK_WID,
        sx: geom ? geom.sx : -1,
        sy: geom ? geom.sy : -1,
        ow: geom ? geom.ow : -1,
        oh: geom ? geom.oh : -1
      });
    }

    // 快速通道：页面要走了 → 立刻告诉 ArkTS"这个 iid 没了"，不用等超时
    var goneSent = false;
    function reportGone() {
      if (goneSent) { return; }
      goneSent = true;
      postPage({ iid: IID, url: topUrl(), kind: 'gone', id: '', img: '', title: '', awid: ARK_WID });
    }
    try { window.addEventListener('pagehide', reportGone); } catch (ePh) {}
    try { window.addEventListener('beforeunload', reportGone); } catch (eBu) {}
    // 最小化/切到后台：立即补报一次（带 vis=1），ArkTS 侧会让它**直接出局**
    // （碰一碰语义 = 碰哪个传哪个，碰不到的窗口不该参与候选）
    try {
      document.addEventListener('visibilitychange', function () {
        lastPageSig = '';
        pageTick();
      });
    } catch (eVis) {}
    // fix(preload-opt v1): 注入成功就停轮询（原 1.5s 永久 interval）；未成功（head 还没出来）才起 interval 兜底
    try {
      if (!injectWinBtnHideCss()) {
        var wbTimer = setInterval(function () {
          try {
            if (injectWinBtnHideCss()) { clearInterval(wbTimer); wbTimer = -1; }
          } catch (eWb2) {}
        }, 1500);
      }
    } catch (eWb0) {}
    try { startAdblock(); } catch (eAb0) {}
    // fix(preload-opt v1): 去掉重复的强制 probe（_ctrlBind() 里 reportMiniMode(false) 已发过；HWID 解析后
    // applyWindowId 还会强制重发一次）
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
        });
      }
    } catch (eDcl) {}
    var tick = 0;
    setInterval(function () {
      tick += 1;
      try { ensureHook(); } catch (eT1) {}
      try { report(false); } catch (eT2) {}
      try { notifyDecorTheme(); } catch (eT4) {}
      // perf(o3, 2026-12-25): checkUnread 1s → 2s（旧壳 tick%2 同款；标题变化本来就会 return，成本主要是 getter）
      if (tick % 2 === 0) { try { checkUnread(); } catch (eT5) {} }
      // feat(share-card): 页面信息轮询（1s 一次，变化即报 / 5s 心跳；同时兼作 QuickBarProgress 的
      // 播放窗存活信号——播放窗 pageTick 在 ArkTS /share/page 路由里续期，关窗心跳断即回收）。
      try { pageTick(); } catch (ePt0) {}
      // fix(tray-state v2): goneSent 是一次性标记，播放窗是 hidden 复用、页面不销毁——
      // 页面还活着就重新武装，保证下一次关窗仍能立刻发 kind='gone'。
      try { if (document.visibilityState !== 'hidden') { goneSent = false; } } catch (eRG) {}
      if (tick % 15 === 0) { try { diagnoseNow(); } catch (eT3) {} }
    }, 1000);
    scheduleNextPoll(80);
  } catch (e) {
    try { console.warn('[media-bridge] init failed', e); } catch (e2) {}
  }
})();
