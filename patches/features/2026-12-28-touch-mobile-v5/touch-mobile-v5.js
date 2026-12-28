// ===== feat(touch-mobile v5, 2026-12-28 / r67): 平板触控交互与 UI 修正（preload 前置，所有页面）=====
// 主人 21:0x 反馈 9 项：
//   1) 退桌面后从系统 PiP 返回，播放页空白/视频不见：leavepictureinpicture + 后台标记 → 强刷视频层 + 恢复播放；
//   2) 平板普通模式隐藏右上角三键左侧的小竖线（首页/播放页/直播页/全屏拖条 .right-divider）；
//   3) 平板普通模式主页搜索框靠右（right:28px，保留一点空隙，不紧贴边）；
//   4) 视频页触控长按 3x 倍速（静止 420ms），触控右键菜单不再呼出（只按 pointerType / firesTouchEvents 判断输入源）；
//   5) 平板普通模式隐藏视频页/直播页右上角「置顶」按钮（播放页 header/全屏拖条/直播页 header）；
//   6) 直播页（live.bilibili.com/desktop/*，主窗 iframe 内 .blanc 播放器）：触控竖滑亮度/系统音量 + 双击播放暂停；
//      双击不再触发 B 站 web 全屏/放大（触控 dblclick 被吞）；单指点按仍放行给 B 站显隐控制条；
//   7) 精选页（主窗 #/page/selected 的 .app_container--selected 内 bpx 播放器）：双击播放暂停、长按 3x 倍速；
//      精选页上下滑切视频不动（不拦截 touchmove / 不 preventDefault pointerdown），不做竖滑音量亮度；
//   8) 主页视频卡片：触控长按 420ms 显示「稍后再看」+ 右下角三点点（原本依赖 hover；长按后保持显示，点别处收起）；
//   9) 触控期间屏蔽 hover 兼容鼠标事件（mouseenter/mouseleave/mouseover/mouseout/mousemove）以及主页卡片
//      :hover 的三点显示，避免手指滑过/停在卡片上时被当成 hover。真实鼠标/键鼠输入不受影响（pointerType=mouse 清除触控态）。
// 关闭：localStorage.__bpc_touch5_off='1' 后重载。
(function () {
  try {
    var electron = require('electron');
    var ipc = electron && electron.ipcRenderer;
    var webFrameMod = electron && electron.webFrame;
    function tlog(msg) {
      try { if (ipc && typeof ipc.send === 'function') { ipc.send('bpc/log', '[touch5] ' + String(msg)); } } catch (eL) {}
    }
    try {
      document.addEventListener('bpc-t5-log', function (e) {
        try { tlog('page: ' + ((e && e.detail) || '')); } catch (e0) {}
      });
    } catch (eLogEv) {}
    function mainWorldExec(code) {
      try {
        if (webFrameMod && typeof webFrameMod.executeJavaScript === 'function') {
          var p = webFrameMod.executeJavaScript(code, true);
          if (p && typeof p.catch === 'function') { p.catch(function (e) { tlog('mainWorldExec reject ' + e); }); }
          return true;
        }
      } catch (e0) {}
      return false;
    }
    var off = false;
    try { off = !!(window.localStorage && window.localStorage.getItem('__bpc_touch5_off') === '1'); } catch (eOff) {}
    if (off) { return; }
    var locPath = '';
    var hostname = '';
    try { locPath = String((location && location.pathname) || ''); hostname = String((location && location.hostname) || ''); } catch (eP0) {}
    var isPlayerPage = locPath.indexOf('player.html') >= 0;
    var isLiveHost = hostname.indexOf('live.bilibili.com') >= 0;

    // ---------- 1. 样式（平板普通模式 UI 修补 + 触控 hover 屏蔽 + 精选页/直播页触控规则） ----------
    var STYLE_ID = 'bpc-touch5-style';
    function ensureStyle() {
      try {
        if (document.getElementById(STYLE_ID)) { return true; }
        var host = document.head || document.documentElement;
        if (!host) { return false; }
        var st = document.createElement('style');
        st.id = STYLE_ID;
        st.textContent =
          // (2) 右上角三键左侧小竖线（首页 / 播放页 / 直播页 / universal）
          'html.bpc-pad-ui .app_header--right-divider,' +
          'html.bpc-pad-ui .app_player--header-right .right-divider,' +
          'html.bpc-pad-ui .app-live-header-right .right-divider,' +
          'html.bpc-pad-ui .right-divider{display:none!important}' +
          // (5) 置顶按钮（播放页 header / 全屏拖条 / 直播页 header）
          'html.bpc-pad-ui .app_video_ico.ico_pin,' +
          'html.bpc-pad-ui .app-live-header .header_icons .special-icon,' +
          'html.bpc-pad-ui .bpc-pad-hide{display:none!important}' +
          'html.bpc-pad-ui .app_player--header-icon:has(.icon-pin){display:none!important}' +
          // (3) 主页搜索框靠右，留 28px 空隙（仅首页，不碰精选页右侧小窗按钮）
          'html.bpc-pad-ui.bpc-pad-home .header_search--input{right:28px!important}' +
          // (9) 触控态屏蔽主页卡片 hover 的三点显示；长按态才显示
          'html.bpc-touch-input .app_home--video-item:hover .video_card--more{display:none!important}' +
          'html.bpc-touch-input .app_home--video-item.bpc-longpress-hover .video_card--more,' +
          'html.bpc-touch-input .app_home--video-item.bpc-longpress-hover .video_card--more.hide{display:block!important}' +
          'html.bpc-touch-input .bili-video-card__image_hover-scale:hover{transform:none!important}' +
          // (7) 精选页禁用浏览器双击缩放，但保留上下滑手势
          'html.bpc-touch-input .app_container--selected .bpx-player-container,' +
          'html.bpc-touch-input .app_container--selected .bpx-player-video-wrap,' +
          'html.bpc-touch-input .app_container--selected video{touch-action:manipulation!important}';
        host.appendChild(st);
        return true;
      } catch (eCss) { return false; }
    }
    ensureStyle();
    try {
      document.addEventListener('DOMContentLoaded', ensureStyle);
      window.addEventListener('load', ensureStyle);
      setTimeout(ensureStyle, 300);
      setTimeout(ensureStyle, 1200);
      setTimeout(ensureStyle, 3000);
    } catch (eCss0) {}

    // 平板普通模式：给 .app_player--header-icon 里的置顶按钮补 class（CSS :has 的兜底），并标记当前是否首页。
    function markPadUi() {
      try {
        var root = document.documentElement;
        if (!root) { return; }
        var pad = root.classList.contains('bpc-pad-ui');
        if (!pad) {
          root.classList.remove('bpc-pad-home');
          var old = document.querySelectorAll('.bpc-pad-hide');
          for (var oi = 0; oi < old.length; oi++) { old[oi].classList.remove('bpc-pad-hide'); }
          return;
        }
        var isSel = !!document.querySelector('.app_header--selected');
        if (isSel) { root.classList.remove('bpc-pad-home'); } else { root.classList.add('bpc-pad-home'); }
        var icons = document.querySelectorAll('.app_player--header-icon');
        for (var i = 0; i < icons.length; i++) {
          var ic = icons[i];
          if (ic.querySelector && ic.querySelector('.icon-pin')) { ic.classList.add('bpc-pad-hide'); }
        }
      } catch (eMk) {}
    }
    markPadUi();
    try { setInterval(markPadUi, 800); } catch (eMk0) {}
    try {
      document.addEventListener('DOMContentLoaded', markPadUi);
      window.addEventListener('load', markPadUi);
      window.addEventListener('focus', markPadUi);
      document.addEventListener('visibilitychange', markPadUi);
    } catch (eMk1) {}

    // ---------- 2. 输入源判定（触控 / 键鼠只看事件，不看设备形态） ----------
    var lastTouchAt = 0;
    var touchMode = false;
    function setTouchMode(v, why) {
      if (touchMode === v) { return; }
      touchMode = v;
      try {
        var root = document.documentElement;
        if (root) {
          if (v) { root.classList.add('bpc-touch-input'); } else { root.classList.remove('bpc-touch-input'); }
        }
      } catch (eTm) {}
      tlog('input mode=' + (v ? 'touch' : 'mouse') + ' why=' + (why || '-'));
    }
    function fromTouch(e) {
      try {
        if (e && e.pointerType === 'mouse') { return false; }
        if (e && e.sourceCapabilities && e.sourceCapabilities.firesTouchEvents) { return true; }
        if (e && e.pointerType === 'touch') { return true; }
      } catch (eFt) {}
      return (Date.now() - lastTouchAt) < 700;
    }
    function noteTouch(why) {
      lastTouchAt = Date.now();
      setTouchMode(true, why || 'touch');
    }
    function onGlobalPointerDown(e) {
      try {
        if (e.pointerType === 'touch' || e.pointerType === 'pen') {
          noteTouch('pointerdown');
        } else if (e.pointerType === 'mouse') {
          setTouchMode(false, 'mouse-pointerdown');
        }
      } catch (eGd) {}
    }
    function onGlobalPointerMove(e) {
      try {
        if (e.pointerType === 'mouse' && (Date.now() - lastTouchAt) > 600) {
          setTouchMode(false, 'mouse-pointermove');
        }
      } catch (eGm) {}
    }
    try {
      window.addEventListener('pointerdown', onGlobalPointerDown, true);
      window.addEventListener('pointermove', onGlobalPointerMove, true);
    } catch (eG0) {}

    // ---------- 3. 触控时屏蔽 hover 兼容鼠标事件（保留我们自己的合成事件 __bpcAllow） ----------
    function suppressTouchHover(e) {
      try {
        if (!e || e.__bpcAllow) { return; }
        if (!fromTouch(e)) { return; }
        e.stopImmediatePropagation();
      } catch (eH) {}
    }
    try {
      var hoverEvts = ['mouseover', 'mouseenter', 'mouseleave', 'mouseout', 'mousemove'];
      for (var hi = 0; hi < hoverEvts.length; hi++) {
        window.addEventListener(hoverEvts[hi], suppressTouchHover, { capture: true, passive: true });
      }
    } catch (eH0) {}

    // 触控长按不弹右键菜单（真实鼠标右键保留；输入框保留）
    function blockTouchContextMenu(e) {
      try {
        if (!e || e.__bpcAllow) { return; }
        if (!fromTouch(e)) { return; }
        var t = e.target;
        if (t && t.closest && t.closest('input, textarea, [contenteditable="true"]')) { return; }
        if (e.cancelable) { e.preventDefault(); }
        e.stopImmediatePropagation();
        tlog('ctxmenu blocked (touch)');
      } catch (eCtx) {}
    }
    try { window.addEventListener('contextmenu', blockTouchContextMenu, { capture: true, passive: false }); } catch (eCtx0) {}

    // ---------- 4. /touch 状态与命令（竖滑亮度/系统音量） ----------
    var httpMod = null;
    try { httpMod = require('http'); } catch (eHttp) {}
    var fsMod = null;
    try { fsMod = require('fs'); } catch (eFs) {}
    function getPort() {
      try {
        var cands = ['/data/storage/el2/base/files/bridge_port.txt', '/data/storage/el2/base/haps/electron/files/bridge_port.txt'];
        for (var i = 0; i < cands.length; i++) {
          try {
            if (fsMod && fsMod.existsSync(cands[i])) {
              var txt = String(fsMod.readFileSync(cands[i], 'utf8') || '');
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
    try { if (httpMod) { agent = new httpMod.Agent({ keepAlive: true, maxSockets: 2, keepAliveMsecs: 30000 }); } } catch (eAgent) {}
    var WID = 0;
    var curVol = 0.5;
    var curBri = 0.5;
    function touchGet(query, cb) {
      if (!httpMod) { if (cb) { cb(null); } return; }
      var done = false;
      function finish(obj) { if (done) { return; } done = true; if (cb) { cb(obj); } }
      try {
        var req = httpMod.request({ host: '127.0.0.1', port: port, path: '/touch?' + query, method: 'GET', agent: agent || undefined }, function (res) {
          var body = '';
          try { res.setEncoding('utf8'); } catch (e1) {}
          res.on('data', function (d) { body += d; });
          res.on('end', function () { var obj = null; try { obj = JSON.parse(body); } catch (e2) {} finish(obj); });
        });
        req.on('error', function () { finish(null); });
        req.setTimeout(1200, function () { try { req.destroy(); } catch (e3) {} finish(null); });
        req.end();
      } catch (e4) { finish(null); }
    }
    var stateInFlight = false;
    function refreshState() {
      if (stateInFlight) { return; }
      stateInFlight = true;
      touchGet('type=state&wid=' + WID, function (obj) {
        stateInFlight = false;
        try {
          if (obj && obj.ok) {
            if (typeof obj.volume === 'number' && isFinite(obj.volume)) { curVol = Math.min(1, Math.max(0, obj.volume)); }
            if (typeof obj.brightness === 'number' && isFinite(obj.brightness)) { curBri = Math.min(1, Math.max(0, obj.brightness)); }
            tlog('state vol=' + curVol.toFixed(3) + ' bri=' + curBri.toFixed(3) + ' key=' + obj.windowKey + ' wid=' + WID);
          }
        } catch (eS) {}
      });
    }
    try {
      if (ipc && typeof ipc.invoke === 'function') {
        ipc.invoke('bpc/windowId').then(function (v) {
          try {
            if (v && typeof v === 'object' && v.wid) { WID = parseInt(v.wid, 10) || 0; }
            else if (v) { WID = parseInt(v, 10) || 0; }
          } catch (eW) {}
          refreshState();
        }).catch(function () { refreshState(); });
      } else { refreshState(); }
    } catch (eInv) { refreshState(); }
    try {
      window.addEventListener('focus', refreshState);
      document.addEventListener('visibilitychange', function () { if (document.visibilityState === 'visible') { refreshState(); } });
    } catch (eStateEv) {}

    var sendTimer = null;
    var pendingKind = '';
    var pendingVal = 0;
    var lastSentAt = 0;
    function flushCmd() {
      sendTimer = null;
      if (!pendingKind) { return; }
      var kind = pendingKind;
      var val = pendingVal;
      pendingKind = '';
      lastSentAt = Date.now();
      touchGet('type=' + kind + '&value=' + val.toFixed(3) + '&wid=' + WID, function (obj) {
        try { if (obj && obj.ok === false) { tlog('cmd ' + kind + ' failed'); } } catch (e) {}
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

    // ---------- 5. HUD（亮度/音量条 + 3x 倍速提示；支持主文档与直播 iframe 文档） ----------
    function hudHostFor(doc) {
      try {
        var fs = doc.fullscreenElement || doc.webkitFullscreenElement;
        if (fs) { return fs; }
      } catch (e0) {}
      return doc.body || doc.documentElement;
    }
    function ensureValueHud(doc) {
      try {
        var host = hudHostFor(doc);
        if (!host) { return null; }
        var st = doc.__bpcT5Hud;
        if (!st) {
          var el = doc.createElement('div');
          el.id = 'bpc-touch5-hud';
          el.style.cssText = 'position:fixed;top:50%;transform:translateY(-50%);width:58px;padding:14px 0;border-radius:29px;background:rgba(0,0,0,.62);color:#fff;font:13px/1.2 system-ui,sans-serif;text-align:center;z-index:2147483647;pointer-events:none;opacity:0;transition:opacity .18s ease;';
          var label = doc.createElement('div');
          label.style.cssText = 'font-size:12px;margin-bottom:8px;';
          var barWrap = doc.createElement('div');
          barWrap.style.cssText = 'width:8px;height:150px;margin:0 auto;border-radius:4px;background:rgba(255,255,255,.28);overflow:hidden;position:relative;';
          var bar = doc.createElement('div');
          bar.style.cssText = 'position:absolute;left:0;right:0;bottom:0;height:50%;background:#fff;border-radius:4px;transition:height .06s linear;';
          barWrap.appendChild(bar);
          var pct = doc.createElement('div');
          pct.style.cssText = 'font-size:12px;margin-top:8px;';
          el.appendChild(label); el.appendChild(barWrap); el.appendChild(pct);
          st = { el: el, label: label, bar: bar, pct: pct, hideTimer: null };
          doc.__bpcT5Hud = st;
        }
        if (st.el.parentNode !== host) { host.appendChild(st.el); }
        return st;
      } catch (eHud) { return null; }
    }
    function showValueHud(doc, kind, val) {
      var st = ensureValueHud(doc);
      if (!st) { return; }
      var isBri = kind === 'brightness';
      st.el.style.left = isBri ? '48px' : '';
      st.el.style.right = isBri ? '' : '48px';
      st.label.textContent = isBri ? '亮度' : '音量';
      st.bar.style.height = Math.round(val * 100) + '%';
      st.pct.textContent = Math.round(val * 100) + '%';
      st.el.style.opacity = '1';
      if (st.hideTimer !== null) { clearTimeout(st.hideTimer); st.hideTimer = null; }
    }
    function hideValueHudLater(doc) {
      var st = doc && doc.__bpcT5Hud;
      if (!st) { return; }
      if (st.hideTimer !== null) { clearTimeout(st.hideTimer); }
      st.hideTimer = setTimeout(function () { try { st.el.style.opacity = '0'; } catch (e) {} st.hideTimer = null; }, 900);
    }
    function ensureSpeedHud(doc) {
      try {
        var host = hudHostFor(doc);
        if (!host) { return null; }
        var el = doc.getElementById('bpc-touch5-speed');
        if (!el) {
          el = doc.createElement('div');
          el.id = 'bpc-touch5-speed';
          el.style.cssText = 'position:fixed;left:50%;top:18%;transform:translateX(-50%);padding:8px 16px;border-radius:18px;background:rgba(0,0,0,.72);color:#fff;font:14px/1.3 system-ui,sans-serif;z-index:2147483647;pointer-events:none;white-space:nowrap;opacity:0;transition:opacity .12s ease;';
          el.textContent = '3x 快进中';
        }
        if (el.parentNode !== host) { host.appendChild(el); }
        return el;
      } catch (eSp) { return null; }
    }
    function showSpeedHud(doc, on) {
      var el = ensureSpeedHud(doc);
      if (el) { el.style.opacity = on ? '1' : '0'; }
    }

    // ---------- 6. 3x 倍速（长按） ----------
    var speedState = null;
    function startSpeed3x(video, doc, tag) {
      if (!video) { tlog('longpress 3x no video ' + tag); return false; }
      if (speedState) { stopSpeed3x('restart'); }
      var prev = 1;
      try { if (typeof video.playbackRate === 'number' && video.playbackRate > 0) { prev = video.playbackRate; } } catch (e0) {}
      speedState = { doc: doc, video: video, rate: prev, tag: tag };
      try { video.playbackRate = 3; } catch (e1) { tlog('longpress 3x set rate failed ' + e1); }
      showSpeedHud(doc, true);
      tlog('longpress 3x start ' + tag + ' prev=' + prev.toFixed(2) + ' paused=' + !!video.paused);
      return true;
    }
    function stopSpeed3x(reason) {
      if (!speedState) { return; }
      var st = speedState;
      speedState = null;
      try { if (st.video) { st.video.playbackRate = st.rate; } } catch (e0) {}
      showSpeedHud(st.doc, false);
      tlog('longpress 3x end ' + st.tag + ' rate=' + st.rate.toFixed(2) + (reason ? ' ' + reason : ''));
    }
    try { window.addEventListener('pagehide', function () { stopSpeed3x('pagehide'); }); } catch (ePh) {}

    // ---------- 7. 视频页（player.html）：长按 3x 倍速（点按/双击/竖滑仍由 touch v4 处理） ----------
    function inPlayerControl(t) {
      try {
        if (!t || !t.closest) { return true; }
        return !!t.closest('button, a, input, textarea, select, [role="button"], .bpx-player-control-wrap, .bpx-player-control-top, .bpx-player-control-bottom, .bpx-player-control-entity, .bpx-player-control-mask, .bpx-player-top-wrap, .bpx-player-sending-bar, .bpx-player-sending-area, .bpx-player-ending-wrap, .bpx-player-dialog-wrap, .bpx-player-context-area, .bpx-player-state-wrap, .bpx-player-toast-wrap, .bpx-player-video-inputbar, .bpx-player-ctrl-btn, .bpx-player-dm-root, .bpx-player-progress-area, .bpx-player-progress-wrap, .bpx-player-music-wrap, .bpx-player-loading-panel');
      } catch (e) { return true; }
    }
    function inPlayerVideo(t) {
      try { return !!(t && t.closest && t.closest('.bpx-player-container, .bpx-player-video-area, .bpx-player-video-wrap, .bpx-player-video-perch')); } catch (e) { return false; }
    }
    function pickPlayerVideo() {
      try {
        var nodes = document.querySelectorAll('.bpx-player-video-wrap video, .bpx-player-video-area video, video');
        var first = null;
        for (var i = 0; i < nodes.length; i++) {
          var v = nodes[i];
          if (!v) { continue; }
          var r = v.getBoundingClientRect ? v.getBoundingClientRect() : null;
          if (r && (r.width < 40 || r.height < 40)) { continue; }
          if (!first) { first = v; }
          if (!v.paused && v.readyState >= 2) { return v; }
        }
        return first;
      } catch (e) { return null; }
    }

    // ---------- 8. 精选页（主窗 #/page/selected）：双击播放暂停 + 长按 3x，不拦竖滑切视频 ----------
    function inSelectedVideo(t) {
      try { return !!(t && t.closest && t.closest('.app_container--selected .bpx-player-container')); } catch (e) { return false; }
    }
    function inSelectedControl(t) {
      try {
        if (!t || !t.closest) { return true; }
        return !!t.closest('button, a, input, textarea, select, [role="button"], .bpx-player-control-wrap, .bpx-player-control-top, .bpx-player-control-bottom, .bpx-player-control-entity, .bpx-player-control-mask, .bpx-player-progress-area, .bpx-player-progress-wrap, .bpx-player-sending-bar, .bpx-player-sending-area, .bpx-player-dialog-wrap, .bpx-player-context-area, .bpx-player-state-wrap, .bpx-player-toast-wrap, .bpx-player-video-inputbar, .bpx-player-ctrl-btn, .bpx-player-dm-root, .bpx-player-ending-wrap, .bpx-player-summary-wrap, .app_selected--pause, .app_selected--toggle, .app_selected--todetail, .app_selected--todetail-mini, .app_selected--like-mini, .app_selected--btns, .app_selected--cmtwrap, .app_selected--comment, .app_selected--item-showcmt');
      } catch (e) { return true; }
    }
    function pickSelectedVideo(target) {
      try {
        var item = target && target.closest ? target.closest('.app_selected--item') : null;
        if (item) {
          var v0 = item.querySelector('.bpx-player-container video, video');
          if (v0) { return v0; }
        }
        var best = null, bestScore = -1;
        var nodes = document.querySelectorAll('.app_container--selected .bpx-player-container video, .app_container--selected video');
        var iw = window.innerWidth || 1, ih = window.innerHeight || 1;
        for (var i = 0; i < nodes.length; i++) {
          var v = nodes[i];
          if (!v) { continue; }
          var r = v.getBoundingClientRect ? v.getBoundingClientRect() : null;
          if (!r || r.width < 40 || r.height < 40) { continue; }
          var ix = Math.max(0, Math.min(r.right, iw) - Math.max(r.left, 0));
          var iy = Math.max(0, Math.min(r.bottom, ih) - Math.max(r.top, 0));
          var score = ix * iy + (v.paused ? 0 : 1e7);
          if (score > bestScore) { bestScore = score; best = v; }
        }
        return best;
      } catch (e) { return null; }
    }
    var selTapTimer = null;
    var selLastTapAt = 0;
    function bpcCtl(op) {
      try { document.dispatchEvent(new CustomEvent('bpc-ctl', { detail: op })); return true; } catch (e) { return false; }
    }
    function selectedSingleTap() {
      selTapTimer = null;
      selLastTapAt = 0;
      bpcCtl('toggle');
      tlog('selected single tap toggle');
    }
    function selectedPlayPause(video) {
      var hasBridge = false;
      try { hasBridge = document.documentElement && document.documentElement.getAttribute('data-bpc-ctl') === '1'; } catch (e0) {}
      if (hasBridge) {
        bpcCtl('playPause');
        tlog('selected doubletap playPause (bpc-ctl)');
        return;
      }
      if (video) {
        try {
          if (video.paused) { var p = video.play(); if (p && p.catch) { p.catch(function () {}); } } else { video.pause(); }
          tlog('selected doubletap ' + (video.paused ? 'pause' : 'play') + ' (video fallback)');
        } catch (e1) { tlog('selected doubletap fallback failed ' + e1); }
      }
    }
    function selectedTap(video) {
      var now = Date.now();
      if (now - selLastTapAt < 320) {
        if (selTapTimer !== null) { clearTimeout(selTapTimer); selTapTimer = null; }
        selLastTapAt = 0;
        selectedPlayPause(video);
        return;
      }
      selLastTapAt = now;
      if (selTapTimer !== null) { clearTimeout(selTapTimer); }
      selTapTimer = setTimeout(selectedSingleTap, 320);
    }

    // ---------- 9. 主页视频卡片长按显示 hover 控件（稍后再看 / 三点） ----------
    function cardAt(t) {
      try {
        if (!t || !t.closest) { return null; }
        if (t.closest('.video_card--more, .bili-watch-later, button, [role="button"], input, textarea, select, .more_dropdown')) { return null; }
        return t.closest('.app_home--video-item');
      } catch (e) { return null; }
    }
    function fireCardHover(card, enter) {
      try {
        if (!card) { return; }
        var wrap = card.querySelector('.bili-video-card__image--wrap') || card.querySelector('.bili-video-card__image');
        if (!wrap) { return; }
        var ev = new MouseEvent(enter ? 'mouseenter' : 'mouseleave', { bubbles: false, cancelable: false, view: window });
        ev.__bpcAllow = true;
        wrap.dispatchEvent(ev);
      } catch (e) {}
    }
    function openCardHover(card) {
      try { card.classList.add('bpc-longpress-hover'); } catch (e) {}
      fireCardHover(card, true);
      tlog('card longpress open');
    }
    function closeCardHover(card) {
      if (!card) { return; }
      try { card.classList.remove('bpc-longpress-hover'); } catch (e) {}
      fireCardHover(card, false);
    }
    function closeAllCardHover(except) {
      try {
        var cards = document.querySelectorAll('.bpc-longpress-hover');
        for (var i = 0; i < cards.length; i++) {
          var c = cards[i];
          if (c === except) { continue; }
          closeCardHover(c);
        }
      } catch (e) {}
    }

    // ---------- 10. 主文档触摸状态机（视频页/精选页/主页卡片共用） ----------
    var press = null;
    var clickSuppressUntil = 0;
    function clickBlockedByLongpress(e) {
      if (!clickSuppressUntil || Date.now() > clickSuppressUntil) { return false; }
      var t = e.target;
      if (t && t.closest && t.closest('.video_card--more, .bili-watch-later, .more_dropdown')) { return false; }
      return true;
    }
    function onMainDown(e) {
      try {
        if (e.pointerType !== 'touch' && e.pointerType !== 'pen') { return; }
        noteTouch('main-down');
        if (press) {
          // 第二根手指：放弃当前单指状态
          if (press.timer !== null) { clearTimeout(press.timer); press.timer = null; }
          if (press.longActive) { stopSpeed3x('second pointer'); }
          press = null;
          return;
        }
        var t = e.target;
        // 点击卡片外部时，收起上一次长按展开的卡片 hover 控件
        if (!(t && t.closest && t.closest('.bpc-longpress-hover'))) { closeAllCardHover(null); if (clickSuppressUntil) { clickSuppressUntil = 0; } }
        var p = { id: e.pointerId, x: e.clientX, y: e.clientY, sx: e.clientX, sy: e.clientY, t0: Date.now(), moved: 0, mode: '', card: null, video: null, doc: document, timer: null, longActive: false };
        if (isPlayerPage) {
          var cardP = cardAt(t);
          if (cardP) {
            p.mode = 'card'; p.card = cardP;
          } else if (inPlayerVideo(t) && !inPlayerControl(t)) {
            p.mode = 'player3x';
          }
        } else {
          if (inSelectedVideo(t) && !inSelectedControl(t)) {
            p.mode = 'selected'; p.video = pickSelectedVideo(t);
          } else {
            var cardS = cardAt(t);
            if (cardS) { p.mode = 'card'; p.card = cardS; }
          }
        }
        if (!p.mode) { return; }
        // 长按 420ms（静止）触发
        p.timer = setTimeout(function () {
          p.timer = null;
          if (press !== p || p.moved > 10) { return; }
          if (p.mode === 'card') {
            p.longActive = true;
            openCardHover(p.card);
            clickSuppressUntil = Date.now() + 700;
          } else if (p.mode === 'player3x') {
            var pv = pickPlayerVideo();
            if (pv) { p.longActive = true; startSpeed3x(pv, document, 'player'); clickSuppressUntil = Date.now() + 700; }
          } else if (p.mode === 'selected') {
            var sv = p.video || pickSelectedVideo(e.target);
            if (sv) { p.video = sv; p.longActive = true; startSpeed3x(sv, document, 'selected'); clickSuppressUntil = Date.now() + 700; }
          }
        }, 420);
        press = p;
      } catch (eD) {}
    }
    function onMainMove(e) {
      try {
        if (!press || e.pointerId !== press.id) { return; }
        var dx = e.clientX - press.sx;
        var dy = e.clientY - press.sy;
        var adx = Math.abs(dx), ady = Math.abs(dy);
        var mv = adx > ady ? adx : ady;
        if (mv > press.moved) { press.moved = mv; }
        if (press.moved > 10) {
          if (press.timer !== null) { clearTimeout(press.timer); press.timer = null; }
        }
        if (press.mode === 'card' && press.longActive && press.moved > 28) {
          closeCardHover(press.card);
          press.longActive = false;
          press = null;
          return;
        }
        if (press.mode === 'player3x' && press.longActive && press.moved > 28) {
          stopSpeed3x('move');
          press.longActive = false;
        }
        if (press.mode === 'selected' && press.longActive && press.moved > 28) {
          stopSpeed3x('move');
          press.longActive = false;
        }
      } catch (eM) {}
    }
    function onMainUp(e) {
      try {
        if (!press || e.pointerId !== press.id) { return; }
        var p = press;
        press = null;
        if (p.timer !== null) { clearTimeout(p.timer); p.timer = null; }
        if (p.longActive) {
          if (p.mode === 'player3x' || p.mode === 'selected') { stopSpeed3x('release'); }
          clickSuppressUntil = Date.now() + 700;
          tlog('longpress end mode=' + p.mode + ' moved=' + p.moved.toFixed(1));
          return;
        }
        if (p.mode === 'selected' && p.moved <= 10) {
          var dt = Date.now() - p.t0;
          if (dt < 350) { selectedTap(p.video || pickSelectedVideo(e.target)); }
        }
      } catch (eU) {}
    }
    function onMainCancel(e) {
      try {
        if (!press || e.pointerId !== press.id) { return; }
        var p = press;
        press = null;
        if (p.timer !== null) { clearTimeout(p.timer); p.timer = null; }
        if (p.longActive && (p.mode === 'player3x' || p.mode === 'selected')) { stopSpeed3x('cancel'); }
        if (p.mode === 'card' && p.longActive) { closeCardHover(p.card); }
      } catch (eC) {}
    }
    // 点击拦截：精选页视频区触摸 click/dblclick 全部吞掉（由我们手势驱动）；长按释放后的首次 click 吞掉
    function onMainClick(e) {
      try {
        if (!e || e.__bpcAllow) { return; }
        if (!fromTouch(e)) { return; }
        var t = e.target;
        if (clickBlockedByLongpress(e)) {
          clickSuppressUntil = 0;
          if (e.cancelable) { e.preventDefault(); }
          e.stopImmediatePropagation();
          tlog('click suppressed after longpress');
          return;
        }
        if (!isPlayerPage && inSelectedVideo(t) && !inSelectedControl(t)) {
          if (e.cancelable) { e.preventDefault(); }
          e.stopImmediatePropagation();
        }
      } catch (eCl) {}
    }
    function onMainDblClick(e) {
      try {
        if (!e || e.__bpcAllow) { return; }
        if (!fromTouch(e)) { return; }
        var t = e.target;
        if (clickSuppressUntil || (!isPlayerPage && inSelectedVideo(t) && !inSelectedControl(t))) {
          if (e.cancelable) { e.preventDefault(); }
          e.stopImmediatePropagation();
          tlog('dblclick suppressed (touch)');
        }
      } catch (eDc) {}
    }
    try {
      window.addEventListener('pointerdown', onMainDown, { capture: true, passive: true });
      window.addEventListener('pointermove', onMainMove, { capture: true, passive: true });
      window.addEventListener('pointerup', onMainUp, { capture: true, passive: true });
      window.addEventListener('pointercancel', onMainCancel, true);
      window.addEventListener('click', onMainClick, { capture: true, passive: false });
      window.addEventListener('dblclick', onMainDblClick, { capture: true, passive: false });
    } catch (eMain) {}

    // ---------- 11. 直播页（live.bilibili.com/desktop/*）：iframe 内播放器竖滑亮度/音量 + 双击暂停 ----------
    function inLiveControl(t) {
      try {
        if (!t || !t.closest) { return true; }
        return !!t.closest('.control-area, .web-player-controller-wrap, .web-player-controller-bg, .live-web-player-controller .panel, .web-player-report-wrap, .web-player-ending-panel, .web-player-info-graph, .web-player-video-info-panel, .web-player-toast, .web-player-error-panel, button, a, input, textarea, select, [role="button"]');
      } catch (e) { return true; }
    }
    function inLiveVideo(t) {
      try {
        if (!t || !t.closest) { return false; }
        if (inLiveControl(t)) { return false; }
        return !!t.closest('#live-player, .live-player-mounter, #live-player-ctnr, .live-player-ctnr, .player-section, video');
      } catch (e) { return false; }
    }
    function livePlayerApi() {
      try {
        if (window.livePlayer && typeof window.livePlayer.getPlayerInfo === 'function') { return window.livePlayer; }
      } catch (e0) {}
      try {
        if (liveWin) {
          if (liveWin.livePlayer && typeof liveWin.livePlayer.getPlayerInfo === 'function') { return liveWin.livePlayer; }
          if (liveWin.EmbedPlayer && liveWin.EmbedPlayer.instance && typeof liveWin.EmbedPlayer.instance.getPlayerInfo === 'function') { return liveWin.EmbedPlayer.instance; }
        }
      } catch (e1) {}
      return null;
    }
    function liveTogglePlay(doc, win) {
      var lp = livePlayerApi();
      if (lp) {
        var info = null;
        try { info = lp.getPlayerInfo(); } catch (e0) {}
        var playing = !!(info && info.playingStatus);
        try {
          if (playing) { lp.pause(); } else { var p = lp.play(); if (p && p.catch) { p.catch(function () {}); } }
          tlog('live doubletap ' + (playing ? 'pause' : 'play'));
          return true;
        } catch (e1) { tlog('live doubletap api failed ' + e1); }
      }
      try {
        var v = doc ? doc.querySelector('video') : null;
        if (v) {
          if (v.paused) { var p2 = v.play(); if (p2 && p2.catch) { p2.catch(function () {}); } } else { v.pause(); }
          tlog('live doubletap video fallback');
          return true;
        }
      } catch (e2) {}
      tlog('live doubletap no player');
      return false;
    }
    var liveDoc = null;
    var liveWin = null;
    var liveG = null;
    var liveLastTapAt = 0;
    function liveShowHud(kind, val) { showValueHud(liveDoc, kind, val); }
    function liveHideHudLater() { hideValueHudLater(liveDoc); }
    function liveDown(e) {
      try {
        if (e.pointerType !== 'touch' && e.pointerType !== 'pen') { return; }
        noteTouch('live-down');
        if (liveG) {
          if (liveG.kind === 'vertical') { flushFinal(); liveHideHudLater(); }
          liveG = null;
          return;
        }
        if (!liveDoc || !inLiveVideo(e.target)) { return; }
        var w = liveWin || window;
        var iw = 0;
        try { iw = w.innerWidth || 1; } catch (e1) { iw = 1; }
        liveG = { id: e.pointerId, x: e.clientX, y: e.clientY, sx: e.clientX, sy: e.clientY, startY: e.clientY, kind: '', moved: 0, left: e.clientX < (iw / 2), base: 0.5, t0: Date.now() };
      } catch (eLd) {}
    }
    function liveMove(e) {
      try {
        if (!liveG || e.pointerId !== liveG.id) { return; }
        var dx = e.clientX - liveG.sx;
        var dy = e.clientY - liveG.sy;
        var adx = Math.abs(dx), ady = Math.abs(dy);
        var mv = adx > ady ? adx : ady;
        if (mv > liveG.moved) { liveG.moved = mv; }
        if (!liveG.kind) {
          if (ady > 12 && ady >= adx) {
            liveG.kind = 'vertical';
            liveG.startY = liveG.y;
            liveG.base = liveG.left ? curBri : curVol;
            tlog('live vertical ' + (liveG.left ? 'brightness' : 'volume') + ' base=' + liveG.base.toFixed(3));
          } else if (adx > 12 && adx > ady) {
            liveG.kind = 'horizontal';
            return;
          } else {
            return;
          }
        }
        if (liveG.kind === 'vertical') {
          var h = 600;
          try { h = liveWin.innerHeight || 600; } catch (e1) {}
          var span = Math.max(h * 0.55, 200);
          var v = liveG.base + (liveG.startY - e.clientY) / span;
          v = Math.min(1, Math.max(0, v));
          if (liveG.left) { curBri = v; liveShowHud('brightness', v); sendCmd('brightness', v); }
          else { curVol = v; liveShowHud('volume', v); sendCmd('volume', v); }
        }
      } catch (eLm) {}
    }
    function liveUp(e) {
      try {
        if (!liveG || e.pointerId !== liveG.id) { return; }
        var g = liveG;
        liveG = null;
        if (g.kind === 'vertical') {
          flushFinal();
          liveHideHudLater();
          tlog('live vertical end ' + (g.left ? 'bri=' + curBri.toFixed(3) : 'vol=' + curVol.toFixed(3)));
          return;
        }
        if (g.kind === '' && g.moved <= 12 && (Date.now() - g.t0) < 350) {
          var now = Date.now();
          if (now - liveLastTapAt < 320) {
            liveLastTapAt = 0;
            liveTogglePlay(liveDoc, liveWin);
          } else {
            liveLastTapAt = now;
          }
        }
      } catch (eLu) {}
    }
    function liveCancel(e) {
      try {
        if (liveG && e.pointerId === liveG.id) {
          if (liveG.kind === 'vertical') { flushFinal(); liveHideHudLater(); }
          liveG = null;
        }
      } catch (eLc) {}
    }
    function attachLiveDoc(doc, win) {
      if (!doc || !win || doc.__bpcT5LiveAttached) { return; }
      doc.__bpcT5LiveAttached = true;
      liveDoc = doc;
      liveWin = win;
      try {
        var st = doc.createElement('style');
        st.id = 'bpc-touch5-live-style';
        st.textContent = '#live-player,#live-player-ctnr,.live-player-ctnr,.live-player-mounter,.player-section,video{touch-action:none!important}';
        (doc.head || doc.documentElement).appendChild(st);
      } catch (eSt) {}
      try {
        win.addEventListener('pointerdown', liveDown, { capture: true, passive: true });
        win.addEventListener('pointermove', liveMove, { capture: true, passive: true });
        win.addEventListener('pointerup', liveUp, { capture: true, passive: true });
        win.addEventListener('pointercancel', liveCancel, true);
        win.addEventListener('touchmove', function (e) {
          try { if (liveG && liveG.kind === 'vertical') { e.stopImmediatePropagation(); } } catch (e0) {}
        }, { capture: true, passive: true });
        win.addEventListener('dblclick', function (e) {
          try {
            if (!fromTouch(e)) { return; }
            if (e.cancelable) { e.preventDefault(); }
            e.stopImmediatePropagation();
            tlog('live dblclick blocked (touch)');
          } catch (e0) {}
        }, { capture: true, passive: false });
        win.addEventListener('contextmenu', blockTouchContextMenu, { capture: true, passive: false });
        win.addEventListener('load', function () { liveG = null; setTimeout(attachLiveFrame, 150); });
      } catch (eEv) {}
      tlog('live iframe attached ' + String(doc.location && doc.location.pathname || '?'));
    }
    function attachLiveFrame() {
      try {
        var f = document.querySelector('.pc-live-main iframe') || document.querySelector('iframe[src*="/blanc/"]') || document.querySelector('iframe');
        if (!f) { return; }
        var doc = null, win = null;
        try { doc = f.contentDocument; win = f.contentWindow; } catch (e0) {}
        if (doc && win && doc.documentElement) { attachLiveDoc(doc, win); }
      } catch (e1) {}
    }
    if (isLiveHost) {
      attachLiveFrame();
      try { setInterval(attachLiveFrame, 700); } catch (eLf) {}
      try { window.addEventListener('focus', attachLiveFrame); } catch (eLf2) {}
    }

    // ---------- 12. PiP 恢复（视频页小窗）：退桌面后从系统 PiP 返回时播放页空白/视频不见 ----------
    function appVisibleNow() {
      try {
        if (ipc && typeof ipc.sendSync === 'function') {
          var nv = ipc.sendSync('window/isVisible');
          if (nv === true || nv === 1 || nv === '1' || nv === 'true') { return true; }
          if (nv === false || nv === 0 || nv === '0' || nv === 'false') { return false; }
        }
      } catch (eIpc) {}
      try {
        if (window.biliBridgePc && typeof window.biliBridgePc.callNativeSync === 'function') {
          var v = window.biliBridgePc.callNativeSync('window/isVisible');
          if (v === true || v === 1 || v === '1' || v === 'true') { return true; }
          if (v === false || v === 0 || v === '0' || v === 'false') { return false; }
        }
      } catch (e0) {}
      return null;
    }
    function videoSnap(v) {
      try {
        var r = v.getBoundingClientRect ? v.getBoundingClientRect() : null;
        var cs = null;
        try { cs = window.getComputedStyle(v); } catch (e0) {}
        return 'paused=' + !!v.paused + ' rs=' + v.readyState + ' w=' + v.videoWidth + ' h=' + v.videoHeight + ' t=' + (Number(v.currentTime) || 0).toFixed(2) + ' rect=' + (r ? Math.round(r.width) + 'x' + Math.round(r.height) : '?') + ' disp=' + (cs ? cs.display : '?') + ' vis=' + (cs ? cs.visibility : '?') + ' connected=' + (v.isConnected ? 1 : 0) + ' docVis=' + document.visibilityState + ' appVis=' + appVisibleNow();
      } catch (e1) { return '?'; }
    }
    function repaintVideo(v) {
      try { window.dispatchEvent(new Event('resize')); } catch (e0) {}
      try {
        var wrap = (v.closest && v.closest('.bpx-player-video-wrap, .bpx-player-video-area, .bpx-player-video-perch')) || v.parentElement;
        if (wrap) {
          var od = wrap.style.display;
          wrap.style.display = 'none';
          void wrap.offsetWidth;
          wrap.style.display = od || '';
        }
        var vd = v.style.display;
        v.style.display = 'none';
        void v.offsetWidth;
        v.style.display = vd || '';
      } catch (e1) {}
      try {
        v.style.transform = 'translateZ(0)';
        setTimeout(function () { try { v.style.transform = ''; } catch (e2) {} }, 160);
      } catch (e3) {}
    }
    function guardBiliPause(ms) {
      var code = "(function(){try{" +
        "var proto=window.HTMLMediaElement&&window.HTMLMediaElement.prototype;" +
        "if(!proto||proto.__bpcT5Guard){return;}" +
        "var orig=proto.pause;" +
        "proto.__bpcT5Guard=true;" +
        "var until=Date.now()+" + (ms || 1200) + ";" +
        "proto.pause=function(){if(Date.now()<until){try{document.dispatchEvent(new CustomEvent('bpc-t5-log',{detail:'pause guarded'}));}catch(e){}return;}return orig.apply(this,arguments);};" +
        "setTimeout(function(){try{proto.pause=orig;proto.__bpcT5Guard=false;}catch(e){}}, " + (ms || 1200) + ");" +
        "try{document.dispatchEvent(new CustomEvent('bpc-t5-log',{detail:'pause guard installed'}));}catch(e){}" +
        "}catch(e){}})()";
      if (mainWorldExec(code)) { return; }
      try {
        var bp = window.biliPlayer;
        if (!bp || typeof bp.pause !== 'function' || bp.__bpcT5Guard) { return; }
        var orig = bp.pause;
        bp.__bpcT5Guard = true;
        bp.__bpcT5OrigPause = orig;
        bp.pause = function () { tlog('pip pause suppressed (app invisible)'); };
        setTimeout(function () {
          try { if (bp.__bpcT5Guard) { bp.pause = orig; bp.__bpcT5Guard = false; } } catch (e0) {}
        }, ms || 1200);
      } catch (e1) {}
    }
    function resumeVideoAfterPip(v, n) {
      if (!v) { return; }
      if (!v.paused) { tlog('pip resume already playing try=' + n); return; }
      try {
        var p2 = v.play();
        if (p2 && p2.catch) { p2.catch(function (e) { tlog('pip video.play reject ' + e); }); }
        tlog('pip resume video.play try=' + n);
      } catch (e1) { tlog('pip video.play throw ' + e1); }
      if (n < 2) {
        setTimeout(function () {
          tlog('pip resume check try=' + n + ' ' + videoSnap(v));
          if (v.paused) { resumeVideoAfterPip(v, n + 1); }
        }, 380);
      } else {
        setTimeout(function () {
          tlog('pip resume final ' + videoSnap(v));
          if (v.paused) {
            try {
              var p3 = v.play();
              if (p3 && p3.catch) { p3.catch(function (e) { tlog('pip direct video.play reject ' + e); }); }
              tlog('pip resume direct video.play');
            } catch (e2) { tlog('pip direct video.play throw ' + e2); }
          }
        }, 300);
      }
    }
    var pipState = null;
    function onPipEnter(e) {
      try {
        if (!isPlayerPage) { return; }
        var v = (e && e.target && e.target.tagName === 'VIDEO') ? e.target : pickPlayerVideo();
        if (!v) { tlog('pip enter no video'); return; }
        pipState = { video: v, resume: !v.paused, backgroundSeen: false, lastPauseAt: 0, t0: Date.now(), timer: null };
        tlog('pip enter resume=' + pipState.resume + ' ' + videoSnap(v));
        try {
          v.addEventListener('pause', function () {
            if (pipState && pipState.video === v) { pipState.lastPauseAt = Date.now(); }
          });
        } catch (eP) {}
        try {
          pipState.timer = setInterval(function () {
            if (!pipState) { return; }
            if (appVisibleNow() === false) { pipState.backgroundSeen = true; }
            try { if (document.visibilityState === 'hidden') { pipState.backgroundSeen = true; } } catch (e0) {}
          }, 250);
        } catch (eT) {}
      } catch (e0) {}
    }
    function onPipLeave(e) {
      try {
        if (!isPlayerPage) { return; }
        var ps = pipState;
        pipState = null;
        if (ps && ps.timer !== null) { clearInterval(ps.timer); }
        var v = (e && e.target && e.target.tagName === 'VIDEO') ? e.target : (ps ? ps.video : pickPlayerVideo());
        if (!v) { tlog('pip leave no video'); return; }
        var bg = !!(ps && ps.backgroundSeen);
        var recentPause = !!(ps && ps.lastPauseAt && (Date.now() - ps.lastPauseAt) < 900);
        var shouldResume = !!(ps && ps.resume && (!v.paused || recentPause));
        tlog('pip leave bg=' + (bg ? 1 : 0) + ' resume=' + (shouldResume ? 1 : 0) + ' recentPause=' + (recentPause ? 1 : 0) + ' ' + videoSnap(v));
        if (bg || (shouldResume && v.paused)) {
          setTimeout(function () {
            try {
              tlog('pip recover start bg=' + (bg ? 1 : 0) + ' resume=' + (shouldResume ? 1 : 0) + ' ' + videoSnap(v));
              repaintVideo(v);
              if (shouldResume && v.paused && appVisibleNow() === false) { guardBiliPause(1500); }
              if (shouldResume) { setTimeout(function () { resumeVideoAfterPip(v, 0); }, 100); }
            } catch (eR) { tlog('pip recover failed ' + eR); }
          }, 150);
        }
      } catch (e0) {}
    }
    if (isPlayerPage) {
      try {
        document.addEventListener('enterpictureinpicture', onPipEnter, true);
        document.addEventListener('leavepictureinpicture', onPipLeave, true);
      } catch (ePip) {}
    }

    tlog('touch-mobile v5 ready path=' + locPath + ' host=' + hostname + ' off=' + off);
  } catch (eAll) {}
})();
