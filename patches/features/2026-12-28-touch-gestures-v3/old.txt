// ===== feat(touch-input v2, 2026-12-27 / r55): 平板/触屏视频页手势（按输入源严格分流）=====
// 设计（r55，替换 r54 的「按设备类型启用 B 站触屏模式」）：
//   · 不再看 deviceType！触屏/键鼠靠事件真实来源分流：
//       - 触摸（pointerType=touch/pen）→ 本脚本手势：单指轻点=显隐播放器 UI（延迟 320ms 判双击）、
//         双击=播放/暂停、视频区单指竖滑=左半亮度 / 右半系统音量；横向滑动/双指仍交给 B 站 Hammer。
//       - 鼠标/键盘 → 走 B 站桌面逻辑（click=播放暂停、dblclick=全屏、hover 显隐控制条）；本脚本忽略 pointerType=mouse，
//         并在 pointerdown 上 preventDefault + 捕获阶段拦截触摸兼容鼠标事件（firesTouchEvents），防止触摸点按被
//         桌面 click 处理器当成鼠标点击。
//   · core.js 补丁（2026-12-27-touch-input-core）已让 Hammer 只用 TouchInput（鼠标不触发手势）、桌面 click/dblclick
//     永远挂载（仅忽略 firesTouchEvents 事件）、屏蔽 Hammer 的 singletap/doubletap 与竖滑音量，并监听 document 上的
//     "bpc-ctl" 事件（detail="toggle"|"playPause"）驱动显隐/播放暂停（隔离世界不能直接读 window 全局，故用 DOM 事件桥）。
//   · HUD：挂到 document.fullscreenElement（全屏时也能看见），竖条左右分区；底部小横条避让用 /touch/state 的 bottom(px)。
//   · 关闭开关：localStorage.__bili_touchgesture_off='1' 后重载。
(function () {
  try {
    var electron = require('electron');
    var ipc = electron && electron.ipcRenderer;
    function tlog(msg) {
      try { if (ipc && typeof ipc.send === 'function') { ipc.send('bpc/log', '[touch] ' + String(msg)); } } catch (eL) {}
    }
    var locPath = '';
    try { locPath = String((location && location.pathname) || ''); } catch (eP0) {}
    if (locPath.indexOf('player.html') < 0) { return; }
    var off = false;
    try { off = !!(window.localStorage && window.localStorage.getItem('__bili_touchgesture_off') === '1'); } catch (eOff) {}
    tlog('init v2 path=' + locPath + ' off=' + off);
    if (off) { return; }

    // ① 样式：视频区禁用系统滚动/缩放；非全屏时控制条整体上移避让底部小横条（像素由 ArkTS 通过 /touch/state 下发）。
    try {
      var styleEl = document.createElement('style');
      styleEl.id = 'bpc-touch-style';
      styleEl.textContent =
        '.bpx-player-video-area,.bpx-player-video-wrap,.bpx-player-video-perch{touch-action:none!important}' +
        'html.bpc-avoid-bottom .bpx-player-control-wrap{bottom:var(--bpc-bottom-avoid,0px)!important}';
      (document.head || document.documentElement).appendChild(styleEl);
    } catch (eCss) {}

    // ② 本地媒体桥（ArkTS MediaSessionAdapter 的 127.0.0.1:<port> TCP HTTP server）
    var httpMod = null;
    try { httpMod = require('http'); } catch (eHttp0) {}
    var fsMod0 = null;
    try { fsMod0 = require('fs'); } catch (eFs0) {}
    function getPort() {
      try {
        var cands = ['/data/storage/el2/base/files/bridge_port.txt', '/data/storage/el2/base/haps/electron/files/bridge_port.txt'];
        for (var i = 0; i < cands.length; i++) {
          try {
            if (fsMod0 && fsMod0.existsSync(cands[i])) {
              var txt = String(fsMod0.readFileSync(cands[i], 'utf8') || '');
              var n = parseInt(txt.split('\n')[0], 10);
              if (n > 0) { return n; }
            }
          } catch (e1) {}
        }
      } catch (e0) {}
      return 23333;
    }
    var port = getPort();
    var agent = null;
    if (httpMod) {
      try { agent = new httpMod.Agent({ keepAlive: true, maxSockets: 2, keepAliveMsecs: 30000 }); } catch (eAgent) {}
    }
    function touchGet(query, cb) {
      if (!httpMod) { if (cb) { cb(null); } return; }
      var done = false;
      function finish(obj) { if (done) { return; } done = true; if (cb) { cb(obj); } }
      try {
        var req = httpMod.request({ host: '127.0.0.1', port: port, path: '/touch?' + query, method: 'GET', agent: agent || undefined }, function (res) {
          var body = '';
          try { res.setEncoding('utf8'); } catch (e1) {}
          res.on('data', function (d) { body += d; });
          res.on('end', function () {
            var obj = null;
            try { obj = JSON.parse(body); } catch (e2) {}
            finish(obj);
          });
        });
        req.on('error', function () { finish(null); });
        req.setTimeout(1200, function () { try { req.destroy(); } catch (e3) {} finish(null); });
        req.end();
      } catch (e4) { finish(null); }
    }

    // ③ 状态：系统音量/窗口亮度/底部避让高度
    var WID = 0;
    var cur = { volume: 0.5, brightness: 0.5 };
    var bottomCss = 0;
    var stateInFlight = false;
    function applyAvoid() {
      try {
        var root = document.documentElement;
        if (!root) { return; }
        var fsEl = document.fullscreenElement || document.webkitFullscreenElement;
        root.style.setProperty('--bpc-bottom-avoid', (bottomCss > 0 ? bottomCss : 0) + 'px');
        if (bottomCss > 0 && !fsEl) { root.classList.add('bpc-avoid-bottom'); } else { root.classList.remove('bpc-avoid-bottom'); }
      } catch (eAv) {}
    }
    function refreshState() {
      if (stateInFlight) { return; }
      stateInFlight = true;
      touchGet('type=state&wid=' + WID, function (obj) {
        stateInFlight = false;
        try {
          if (obj && obj.ok) {
            if (typeof obj.volume === 'number' && isFinite(obj.volume)) { cur.volume = Math.min(1, Math.max(0, obj.volume)); }
            if (typeof obj.brightness === 'number' && isFinite(obj.brightness)) { cur.brightness = Math.min(1, Math.max(0, obj.brightness)); }
            if (typeof obj.bottom === 'number' && isFinite(obj.bottom) && obj.bottom >= 0) {
              bottomCss = obj.bottom / (window.devicePixelRatio || 1);
              applyAvoid();
            }
            tlog('state volume=' + cur.volume.toFixed(3) + ' brightness=' + cur.brightness.toFixed(3) + ' key=' + obj.windowKey + ' bottom=' + bottomCss.toFixed(1));
          }
        } catch (e5) {}
      });
    }
    try {
      if (ipc && typeof ipc.invoke === 'function') {
        ipc.invoke('bpc/windowId').then(function (v) {
          try {
            if (v && typeof v === 'object' && v.wid) { WID = parseInt(v.wid, 10) || 0; }
            else if (v) { WID = parseInt(v, 10) || 0; }
          } catch (e6) {}
          if (WID > 0) { tlog('windowId=' + WID); refreshState(); }
        }).catch(function () {});
      }
    } catch (eInv) {}
    refreshState();
    try { document.addEventListener('visibilitychange', function () { if (document.visibilityState === 'visible') { refreshState(); } }); } catch (eVis) {}
    try { window.addEventListener('focus', function () { refreshState(); }); } catch (eFoc) {}
    // 全屏切换：重新计算底部避让 + 把 HUD 挪进/挪出全屏元素
    try {
      document.addEventListener('fullscreenchange', function () {
        applyAvoid();
        if (hudEl) {
          try { hudHost().appendChild(hudEl); } catch (eHf) {}
        }
      });
      document.addEventListener('webkitfullscreenchange', function () { applyAvoid(); if (hudEl) { try { hudHost().appendChild(hudEl); } catch (eHf2) {} } });
    } catch (eFsc) {}

    // ④ 网页 HUD（亮度/音量竖条；全屏时挂到 fullscreenElement 里）
    var hudEl = null, hudBar = null, hudLabel = null, hudPct = null, hudHideTimer = null;
    function hudHost() {
      try {
        var fsEl = document.fullscreenElement || document.webkitFullscreenElement;
        if (fsEl) { return fsEl; }
      } catch (e0) {}
      return document.body || document.documentElement;
    }
    function ensureHud() {
      try {
        var host = hudHost();
        if (!host) { return false; }
        if (!hudEl) {
          hudEl = document.createElement('div');
          hudEl.id = 'bpc-touch-hud';
          hudEl.style.cssText = 'position:fixed;top:50%;transform:translateY(-50%);width:58px;padding:14px 0;border-radius:29px;background:rgba(0,0,0,.62);color:#fff;font:13px/1.2 system-ui,sans-serif;text-align:center;z-index:2147483647;pointer-events:none;opacity:0;transition:opacity .18s ease;';
          hudLabel = document.createElement('div');
          hudLabel.style.cssText = 'font-size:12px;margin-bottom:8px;';
          var barWrap = document.createElement('div');
          barWrap.style.cssText = 'width:8px;height:150px;margin:0 auto;border-radius:4px;background:rgba(255,255,255,.28);overflow:hidden;position:relative;';
          hudBar = document.createElement('div');
          hudBar.style.cssText = 'position:absolute;left:0;right:0;bottom:0;height:50%;background:#fff;border-radius:4px;transition:height .06s linear;';
          barWrap.appendChild(hudBar);
          hudPct = document.createElement('div');
          hudPct.style.cssText = 'font-size:12px;margin-top:8px;';
          hudEl.appendChild(hudLabel);
          hudEl.appendChild(barWrap);
          hudEl.appendChild(hudPct);
        }
        if (hudEl.parentNode !== host) { host.appendChild(hudEl); }
        return true;
      } catch (eHud) { return false; }
    }
    function showHud(kind, val) {
      if (!ensureHud()) { return; }
      var isBri = kind === 'brightness';
      hudEl.style.left = isBri ? '48px' : '';
      hudEl.style.right = isBri ? '' : '48px';
      hudLabel.textContent = isBri ? '亮度' : '音量';
      hudBar.style.height = Math.round(val * 100) + '%';
      hudPct.textContent = Math.round(val * 100) + '%';
      hudEl.style.opacity = '1';
      if (hudHideTimer !== null) { clearTimeout(hudHideTimer); hudHideTimer = null; }
    }
    function hideHudLater() {
      if (!hudEl) { return; }
      if (hudHideTimer !== null) { clearTimeout(hudHideTimer); }
      hudHideTimer = setTimeout(function () { if (hudEl) { hudEl.style.opacity = '0'; } hudHideTimer = null; }, 900);
    }

    // ⑤ 命令发送（约 25Hz 节流；手势结束补发最终值）
    var sendTimer = null, pendingKind = '', pendingVal = 0, lastSentAt = 0;
    function flushCmd() {
      sendTimer = null;
      if (!pendingKind) { return; }
      var kind = pendingKind;
      var val = pendingVal;
      pendingKind = '';
      lastSentAt = Date.now();
      touchGet('type=' + kind + '&value=' + val.toFixed(3) + '&wid=' + WID, function (obj) {
        try { if (obj && obj.ok === false) { tlog('cmd ' + kind + ' failed'); } } catch (e7) {}
      });
    }
    function sendCmd(kind, val) {
      pendingKind = kind;
      pendingVal = val;
      if (sendTimer !== null) { return; }
      var wait = Math.max(0, 40 - (Date.now() - lastSentAt));
      sendTimer = setTimeout(flushCmd, wait);
    }
    function flushFinal() {
      if (sendTimer !== null) { clearTimeout(sendTimer); sendTimer = null; }
      if (pendingKind) { flushCmd(); }
    }

    // ⑥ 播放器控制桥（DOM 事件，跨隔离世界）：core.js 监听 "bpc-ctl"，detail = "toggle" | "playPause"
    var lastCtlAt = 0;
    function bpcCtl(op) {
      try {
        document.dispatchEvent(new CustomEvent('bpc-ctl', { detail: op }));
        lastCtlAt = Date.now();
        return true;
      } catch (eCtl) { return false; }
    }

    // ⑦ 手势判定辅助
    function inControl(t) {
      try {
        if (!t || !t.closest) { return true; }
        if (t.closest('button, a, input, textarea, select, [role="button"], .bpx-player-control-wrap, .bpx-player-control-top, .bpx-player-control-bottom, .bpx-player-control-entity, .bpx-player-control-mask, .bpx-player-top-wrap, .bpx-player-sending-bar, .bpx-player-sending-area, .bpx-player-ending-wrap, .bpx-player-dialog-wrap, .bpx-player-context-area, .bpx-player-state-wrap, .bpx-player-toast-wrap, .bpx-player-video-inputbar, .bpx-player-ctrl-btn, .bpx-player-dm-root, .bpx-player-progress-area, .bpx-player-progress-wrap, .bpx-player-music-wrap, .bpx-player-loading-panel')) {
          return true;
        }
      } catch (e8) {}
      return false;
    }
    function inVideo(t) {
      try { return !!(t && t.closest && t.closest('.bpx-player-container, .bpx-player-video-area, .bpx-player-video-wrap, .bpx-player-video-perch')); } catch (e9) { return false; }
    }

    // 触摸点按产生的兼容鼠标事件（firesTouchEvents）在视频区上拦截，避免被 B 站桌面 click/dblclick/hover 当成鼠标操作。
    var lastTouchUpAt = 0;
    function suppressCompatMouse(e) {
      try {
        var fromTouch = false;
        try { fromTouch = !!(e.sourceCapabilities && e.sourceCapabilities.firesTouchEvents); } catch (eSc) {}
        if (!fromTouch) { fromTouch = (Date.now() - lastTouchUpAt) < 600 && e.isTrusted; }
        if (!fromTouch) { return; }
        var t = e.target;
        if (!t || !t.closest) { return; }
        if (inControl(t)) { return; }
        if (!inVideo(t)) { return; }
        if (e.cancelable) { e.preventDefault(); }
        e.stopImmediatePropagation();
      } catch (eSm) {}
    }
    try {
      var __compatEvts = ['mousemove', 'mousedown', 'mouseup', 'click', 'dblclick'];
      for (var ci = 0; ci < __compatEvts.length; ci++) {
        window.addEventListener(__compatEvts[ci], suppressCompatMouse, { capture: true, passive: false });
      }
    } catch (eCompat0) {}

    // ⑧ 手势状态机
    var g = null;
    var loggedDown = false;
    // tap / double tap：单击等 320ms；320ms 内第二次点击 = 双击（只播放/暂停，不切 UI）
    var tapTimer = null, lastTapAt = 0;
    function fireSingleTap() {
      tapTimer = null;
      lastTapAt = 0;
      var ok = bpcCtl('toggle');
      tlog('tap toggle ctl=' + (ok ? 1 : 0));
    }
    function handleTap() {
      var now = Date.now();
      if (now - lastTapAt < 320) {
        if (tapTimer !== null) { clearTimeout(tapTimer); tapTimer = null; }
        lastTapAt = 0;
        bpcCtl('playPause');
        tlog('doubletap playPause');
        return;
      }
      lastTapAt = now;
      if (tapTimer !== null) { clearTimeout(tapTimer); }
      tapTimer = setTimeout(fireSingleTap, 320);
    }
    function onDown(e) {
      try {
        if (e.pointerType !== 'touch' && e.pointerType !== 'pen') { return; }
        if (g) { g.cancel = true; return; }
        var t = e.target || null;
        if (!inVideo(t) || inControl(t)) { return; }
        g = {
          id: e.pointerId, x: e.clientX, y: e.clientY, sx: e.clientX, sy: e.clientY,
          startY: e.clientY, kind: '', base: 0.5, left: e.clientX < ((window.innerWidth || 1) / 2),
          cancel: false, t0: Date.now(), moved: 0
        };
        // 取消默认 → 抑制触摸派生的兼容鼠标事件（B 站桌面 click/dblclick/hover 不会误触发）
        if (e.cancelable) { e.preventDefault(); }
        if (!loggedDown) { loggedDown = true; tlog('pointerdown video-area x=' + Math.round(e.clientX) + ' y=' + Math.round(e.clientY)); }
      } catch (e9) {}
    }
    function onMove(e) {
      try {
        if (!g || e.pointerId !== g.id || g.cancel) { return; }
        var dx = e.clientX - g.sx;
        var dy = e.clientY - g.sy;
        var adx = Math.abs(dx);
        var ady = Math.abs(dy);
        if (adx > g.moved) { g.moved = adx; }
        if (ady > g.moved) { g.moved = ady; }
        if (!g.kind) {
          if (ady > 14 && ady > adx * 1.25) {
            g.kind = 'vertical';
            g.startY = g.y;
            g.base = g.left ? cur.brightness : cur.volume;
            tlog('vertical ' + (g.left ? 'brightness' : 'volume') + ' base=' + g.base.toFixed(3));
          } else if (adx > 14 && adx > ady * 1.25) {
            g.kind = 'horizontal'; // 放行给 B 站 Hammer 横向拖进度
            return;
          } else {
            return;
          }
        }
        if (g.kind === 'vertical') {
          var span = Math.max((window.innerHeight || 800) * 0.55, 200);
          var v = g.base + (g.startY - e.clientY) / span;
          v = Math.min(1, Math.max(0, v));
          if (g.left) {
            cur.brightness = v;
            showHud('brightness', v);
            sendCmd('brightness', v);
          } else {
            cur.volume = v;
            showHud('volume', v);
            sendCmd('volume', v);
          }
        }
      } catch (e10) {}
    }
    function onUp(e) {
      try {
        if (!g || e.pointerId !== g.id) { return; }
        var gg = g;
        g = null;
        if (gg.kind === 'vertical') {
          flushFinal();
          hideHudLater();
          tlog('vertical end ' + (gg.left ? 'brightness=' + cur.brightness.toFixed(3) : 'volume=' + cur.volume.toFixed(3)));
          return;
        }
        if (gg.kind === '') {
          var dt = Date.now() - gg.t0;
          if (!gg.cancel && gg.moved <= 12 && dt < 300) {
            handleTap();
          }
        }
      } catch (e11) {}
    }
    function onCancel(e) {
      try {
        if (g && e.pointerId === g.id) {
          if (g.kind === 'vertical') { flushFinal(); hideHudLater(); }
          g = null;
        }
      } catch (e12) {}
    }
    window.addEventListener('pointerdown', onDown, { capture: true, passive: false });
    window.addEventListener('pointermove', onMove, { capture: true, passive: true });
    window.addEventListener('pointerup', onUp, { capture: true, passive: true });
    window.addEventListener('pointercancel', onCancel, true);
    try {
      window.addEventListener('touchstart', function () { lastTouchUpAt = Date.now(); }, { capture: true, passive: true });
      window.addEventListener('touchend', function () { lastTouchUpAt = Date.now(); }, { capture: true, passive: true });
      window.addEventListener('touchcancel', function () { lastTouchUpAt = Date.now(); }, { capture: true, passive: true });
    } catch (eTs) {}
    try {
      window.addEventListener('pagehide', function () {
        try { touchGet('type=brightnessRestore&wid=' + WID, null); } catch (e13) {}
      });
    } catch (e14) {}

    // ⑨ 诊断：core.js 补丁绑定 bpc-ctl 后会写 data-bpc-ctl=1；2.5s/6s 各查一次（player core.js 可能慢加载）。
    function logCtlDiag(tag) {
      try {
        var ctl = document.documentElement && document.documentElement.getAttribute('data-bpc-ctl');
        tlog('diag ' + tag + ' ctl=' + (ctl || '0') + ' bottom=' + bottomCss.toFixed(1) + ' dpr=' + (window.devicePixelRatio || 1));
      } catch (e15) {}
    }
    try { setTimeout(function () { logCtlDiag('2.5s'); }, 2500); setTimeout(function () { logCtlDiag('6s'); }, 6000); } catch (e16) {}
  } catch (e0) {}
})();
