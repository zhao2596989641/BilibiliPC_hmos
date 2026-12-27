// ===== feat(touch-gestures v1, 2026-12-27 / r54): 平板视频播放页触屏手势 =====
// 思路（P0 核对 lib/core.js）：B 站播放器自带「触屏模式」——ConfigStore 在 iPad/Tesla 判定时把
// pointingDevice 设为 Touch → onlyTouchMode：videoPerch 不挂桌面 click/dblclick，而是挂 Hammer：
//   singletap 切换播放器 UI（configStore.ctrl Show/Hide）、doubletap 播放/暂停、横向 pan 拖进度、双指 pan 倍速。
// 本补丁：① 平板播放页在 preload 最早阶段给 <html> 设 data-bpc-touch=1（core.js 小补丁据此启用触屏模式）；
//         ② 只接管「视频区单指垂直滑动」：左半屏 = 窗口亮度（ArkTS setWindowBrightness），
//            右半屏 = 系统媒体音量（ArkTS AVVolumePanel，隐藏系统面板，网页 HUD 反馈）；
//         ③ 仅 tablet 生效（读 .bpc-system-theme.json 的 deviceType），仅 pointerType=touch/pen 生效，鼠标忽略；
//         ④ 关闭开关：localStorage.__bili_touchgesture_off='1' 后重载。
function __bpcTouchGetPort(fsCode) {
  var port = 23333;
  try {
    if (!fsCode) { return port; }
    var cands = ['/data/storage/el2/base/files/bridge_port.txt', '/data/storage/el2/base/haps/electron/files/bridge_port.txt'];
    for (var i = 0; i < cands.length; i++) {
      try {
        if (fsCode.existsSync(cands[i])) {
          var txt = String(fsCode.readFileSync(cands[i], 'utf8') || '');
          var first = txt.split('\n')[0];
          var n = parseInt(first, 10);
          if (n > 0) { return n; }
        }
      } catch (e1) {}
    }
  } catch (e0) {}
  return port;
}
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
    var fsCode = null;
    try { fsCode = require('fs'); } catch (eFs0) {}
    var devType = '';
    if (fsCode) {
      var themeCands = ['/data/storage/el2/base/cache/.bpc-system-theme.json', '/data/storage/el2/base/files/.bpc-system-theme.json'];
      for (var ti = 0; ti < themeCands.length; ti++) {
        try {
          if (fsCode.existsSync(themeCands[ti])) {
            var tObj = JSON.parse(fsCode.readFileSync(themeCands[ti], 'utf8'));
            if (tObj && tObj.deviceType) { devType = String(tObj.deviceType); break; }
          }
        } catch (eT) {}
      }
    }
    var off = false;
    try { off = !!(window.localStorage && window.localStorage.getItem('__bili_touchgesture_off') === '1'); } catch (eOff) {}
    tlog('init path=' + locPath + ' device=' + (devType || '?') + ' off=' + off);
    // localStorage 跨 world 共享（preload 与页面同源），core.js 补丁据此把 pointingDevice 设为 Touch；
    // 非平板/关闭开关时清掉，避免上次残留把 2in1 也切到触屏模式。
    try {
      if (devType === 'tablet' && !off) {
        window.localStorage.setItem('__bpc_touch_mode', '1');
      } else {
        window.localStorage.removeItem('__bpc_touch_mode');
      }
    } catch (eMode) {}
    if (devType !== 'tablet' || off) { return; }

    // ① 仅诊断：core.js 补丁启用触屏模式后会回写 data-bpc-touch-on=1（1.5s 后日志核对）。
    function markTouchHtml() {
      try { if (document.documentElement) { document.documentElement.setAttribute('data-bpc-touch', '1'); } } catch (eM) {}
    }
    markTouchHtml();
    try { document.addEventListener('DOMContentLoaded', markTouchHtml); } catch (eDom0) {}
    try {
      var styleEl = document.createElement('style');
      styleEl.id = 'bpc-touch-style';
      styleEl.textContent = '.bpx-player-video-area,.bpx-player-video-wrap,.bpx-player-video-perch{touch-action:none!important}';
      (document.head || document.documentElement).appendChild(styleEl);
    } catch (eCss) {}

    // ② 本地媒体桥（ArkTS MediaSessionAdapter 的 127.0.0.1:<port> TCP HTTP server）
    var httpMod = null;
    try { httpMod = require('http'); } catch (eHttp0) {}
    var port = __bpcTouchGetPort(fsCode);
    var agent = null;
    if (httpMod) {
      try { agent = new httpMod.Agent({ keepAlive: true, maxSockets: 2, keepAliveMsecs: 30000 }); } catch (eAgent) {}
    }
    function touchGet(query, cb) {
      if (!httpMod) { if (cb) { cb(null); } return; }
      var done = false;
      function finish(obj) { if (done) { return; } done = true; if (cb) { cb(obj); } }
      try {
        var req = httpMod.request({
          host: '127.0.0.1', port: port, path: '/touch?' + query, method: 'GET', agent: agent || undefined
        }, function (res) {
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

    // ③ 窗口 id（与媒体桥一致：bpc/windowId → 系统窗口 id；BrowserView 场景拿不到时为 0，ArkTS 侧回退活跃播放窗/活跃窗口）
    var WID = 0;
    var cur = { volume: 0.5, brightness: 0.5 };
    var stateInFlight = false;
    function refreshState() {
      if (stateInFlight) { return; }
      stateInFlight = true;
      touchGet('type=state&wid=' + WID, function (obj) {
        stateInFlight = false;
        try {
          if (obj && obj.ok) {
            if (typeof obj.volume === 'number' && isFinite(obj.volume)) { cur.volume = Math.min(1, Math.max(0, obj.volume)); }
            if (typeof obj.brightness === 'number' && isFinite(obj.brightness)) { cur.brightness = Math.min(1, Math.max(0, obj.brightness)); }
            tlog('state volume=' + cur.volume.toFixed(3) + ' brightness=' + cur.brightness.toFixed(3) + ' key=' + obj.windowKey);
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

    // ④ 网页 HUD（亮度/音量竖条；左半/右半分列）
    var hudEl = null, hudBar = null, hudLabel = null, hudPct = null, hudHideTimer = null;
    function ensureHud() {
      if (hudEl) { return true; }
      try {
        var host = document.body || document.documentElement;
        if (!host) { return false; }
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
        host.appendChild(hudEl);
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

    // ⑥ 手势状态机：只接管视频区单指垂直滑动；tap/doubletap/横向/双指全部放行给 B 站 Hammer。
    var g = null;
    var loggedDown = false;
    function inControl(t) {
      try {
        if (!t || !t.closest) { return true; }
        if (t.closest('.bpx-player-control-wrap, .bpx-player-control-top, .bpx-player-control-bottom, .bpx-player-top-wrap, .bpx-player-sending-bar, .bpx-player-sending-area, .bpx-player-ending-wrap, .bpx-player-dialog-wrap, .bpx-player-context-area, .bpx-player-state-wrap, .bpx-player-toast-wrap')) {
          return true;
        }
      } catch (e8) {}
      return false;
    }
    function onDown(e) {
      try {
        if (e.pointerType !== 'touch' && e.pointerType !== 'pen') { return; }
        if (g) { g.cancel = true; return; }
        var t = e.target || null;
        if (!t || !t.closest || !t.closest('.bpx-player-video-area')) { return; }
        if (inControl(t)) { return; }
        var w = window.innerWidth || 1;
        g = {
          id: e.pointerId, x: e.clientX, y: e.clientY, sx: e.clientX, sy: e.clientY,
          startY: e.clientY, kind: '', base: 0.5, left: e.clientX < (w / 2), cancel: false, t0: Date.now()
        };
        if (!loggedDown) { loggedDown = true; tlog('pointerdown video-area x=' + Math.round(e.clientX) + ' y=' + Math.round(e.clientY)); }
      } catch (e9) {}
    }
    function onMove(e) {
      try {
        if (!g || e.pointerId !== g.id || g.cancel) { return; }
        if (!g.kind) {
          var dx = e.clientX - g.sx;
          var dy = e.clientY - g.sy;
          var adx = Math.abs(dx);
          var ady = Math.abs(dy);
          if (ady > 14 && ady > adx * 1.25) {
            g.kind = 'vertical';
            g.startY = g.y;
            g.base = g.left ? cur.brightness : cur.volume;
            tlog('vertical ' + (g.left ? 'brightness' : 'volume') + ' base=' + g.base.toFixed(3));
          } else if (adx > 14 && adx > ady * 1.25) {
            g.kind = 'horizontal'; // 交给 B 站自带横向进度手势
            return;
          } else {
            return;
          }
        }
        if (g.kind === 'vertical') {
          if (e.cancelable) { e.preventDefault(); }
          e.stopImmediatePropagation();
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
        if (g.kind === 'vertical') {
          if (e.cancelable) { e.preventDefault(); }
          e.stopImmediatePropagation();
          flushFinal();
          hideHudLater();
          tlog('vertical end ' + (g.left ? 'brightness=' + cur.brightness.toFixed(3) : 'volume=' + cur.volume.toFixed(3)));
        }
        g = null;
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
    window.addEventListener('pointerdown', onDown, true);
    window.addEventListener('pointermove', onMove, { capture: true, passive: false });
    window.addEventListener('pointerup', onUp, { capture: true, passive: false });
    window.addEventListener('pointercancel', onCancel, true);
    try {
      window.addEventListener('pagehide', function () {
        try { touchGet('type=brightnessRestore&wid=' + WID, null); } catch (e13) {}
      });
    } catch (e14) {}

    // ⑦ 便于日志验收：1.5s 后检查 core.js 补丁是否真的把触屏模式打开了（data-bpc-touch-on）。
    try {
      setTimeout(function () {
        try {
          var on = document.documentElement && document.documentElement.getAttribute('data-bpc-touch-on');
          tlog('touch-mode attr=' + (on || '0'));
        } catch (e15) {}
      }, 1500);
    } catch (e16) {}
  } catch (e0) {}
})();
