// ===== feat(pad-ui v1, 2026-12-28 / r66): 平板普通模式 UI（三键占位取消 + 播放页小窗改 Chromium 原生画中画）=====
// 1) 所有页面：/touch?type=state 取 pad（1=平板普通模式）→ html.bpc-pad-ui；注入 CSS：
//    - 网页自绘三键的容器/按钮 display:none（不再保留占位）：.app_header--right-btns / .right-window-btns /
//      .min-window-btn / .max-window-btn / .close-window-btn / .ohos-window-btn / 小窗拖条 .app_video--dragbar-right .ico_close；
//    - 系统三键由 Shell（WebAbility.applySystemButtons）在平板普通模式统一隐藏，这里不再为它们留空位（即“取消避让”）。
// 2) player.html：平板普通模式下点播放页头部「小窗模式」按钮 → 改为 Chromium 原生画中画
//    （video.requestPictureInPicture，和直播页小窗同一套逻辑）；其它模式 pad=0 不拦截，保持原有 Electron 小窗。
//    类型/状态判断：仅 tablet 普通模式（pad=1）+ player.html + document.pictureInPictureEnabled + 找到视频 + 非输入态；
//    已在画中画时再点 → exitPictureInPicture。
// 关闭：localStorage.__bpc_pad_ui_off='1' 后重载。
(function () {
  try {
    var electron = require('electron');
    var ipc = electron && electron.ipcRenderer;
    function tlog(msg) {
      try { if (ipc && typeof ipc.send === 'function') { ipc.send('bpc/log', '[pad-ui] ' + String(msg)); } } catch (eL) {}
    }
    var off = false;
    try { off = !!(window.localStorage && window.localStorage.getItem('__bpc_pad_ui_off') === '1'); } catch (eOff) {}
    if (off) { return; }
    var locPath = '';
    try { locPath = String((location && location.pathname) || ''); } catch (eP0) {}
    var isPlayer = locPath.indexOf('player.html') >= 0;

    var httpMod = null;
    try { httpMod = require('http'); } catch (eH0) {}
    var fsMod = null;
    try { fsMod = require('fs'); } catch (eF0) {}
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
    if (httpMod) {
      try { agent = new httpMod.Agent({ keepAlive: true, maxSockets: 2, keepAliveMsecs: 30000 }); } catch (eAg) {}
    }
    var padNormal = 0;

    var styleId = 'bpc-pad-ui-style';
    function ensureStyle() {
      try {
        if (document.getElementById(styleId)) { return true; }
        var host = document.head || document.documentElement;
        if (!host) { return false; }
        var st = document.createElement('style');
        st.id = styleId;
        st.textContent =
          'html.bpc-pad-ui .app_header--right-btns,' +
          'html.bpc-pad-ui .right-window-btns,' +
          'html.bpc-pad-ui .min-window-btn,html.bpc-pad-ui .max-window-btn,html.bpc-pad-ui .close-window-btn,' +
          'html.bpc-pad-ui .ohos-window-btn,' +
          'html.bpc-pad-ui .app_video--dragbar-right .ico_close{display:none!important}';
        host.appendChild(st);
        return true;
      } catch (eCss) { return false; }
    }
    function applyClass() {
      try {
        var root = document.documentElement;
        if (!root) { return; }
        if (padNormal === 1) { root.classList.add('bpc-pad-ui'); ensureStyle(); } else { root.classList.remove('bpc-pad-ui'); }
      } catch (eCl) {}
    }
    var stateInFlight = false;
    function getState() {
      if (!httpMod || stateInFlight) { return; }
      stateInFlight = true;
      try {
        var req = httpMod.request({ host: '127.0.0.1', port: port, path: '/touch?type=state', method: 'GET', agent: agent || undefined }, function (res) {
          var body = '';
          try { res.setEncoding('utf8'); } catch (e1) {}
          res.on('data', function (d) { body += d; });
          res.on('end', function () {
            stateInFlight = false;
            try {
              var obj = JSON.parse(body);
              if (obj && obj.ok) {
                var p = (obj.pad === 1 || obj.pad === true) ? 1 : 0;
                if (p !== padNormal) {
                  padNormal = p;
                  tlog('pad=' + padNormal + ' path=' + locPath);
                }
                applyClass();
              }
            } catch (e2) {}
          });
        });
        req.on('error', function () { stateInFlight = false; });
        req.setTimeout(1200, function () { try { req.destroy(); } catch (e3) {} stateInFlight = false; });
        req.end();
      } catch (e4) { stateInFlight = false; }
    }
    getState();
    try { setTimeout(getState, 500); setTimeout(getState, 1500); } catch (eT) {}
    try { setInterval(getState, 3000); } catch (eInt) {}
    try {
      document.addEventListener('DOMContentLoaded', function () { applyClass(); ensureStyle(); });
      window.addEventListener('focus', getState);
      document.addEventListener('visibilitychange', function () { if (document.visibilityState === 'visible') { getState(); } });
      window.addEventListener('resize', function () { setTimeout(getState, 200); });
    } catch (eEv) {}

    // ===== player.html：小窗按钮 → Chromium 原生画中画 =====
    function pickVideo() {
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
      } catch (ePv) { return null; }
    }
    function isMiniBtn(el) {
      try {
        if (!el || !el.closest) { return false; }
        var btn = el.closest('.app_player--header-icon, .right-mini');
        if (!btn) { return false; }
        if (btn.querySelector && btn.querySelector('.icon-mini')) { return true; }
        var title = btn.getAttribute ? String(btn.getAttribute('title') || '') : '';
        return title.indexOf('小窗') >= 0;
      } catch (eMb) { return false; }
    }
    function togglePip() {
      try {
        if (!document.pictureInPictureEnabled) { tlog('pip disabled'); return false; }
        if (document.pictureInPictureElement) {
          var pe = document.exitPictureInPicture();
          if (pe && pe.then) {
            pe.then(function () { tlog('pip exit ok'); }).catch(function (e) { tlog('pip exit fail ' + e); });
          }
          return true;
        }
        var v = pickVideo();
        if (!v || typeof v.requestPictureInPicture !== 'function') { tlog('pip no video'); return false; }
        // 部分站点给 video 设 disablePictureInPicture；去掉后再请求（失败日志会带 name/message 便于定位）。
        try { if (v.hasAttribute && v.hasAttribute('disablePictureInPicture')) { v.removeAttribute('disablePictureInPicture'); } } catch (eDp0) {}
        try { v.disablePictureInPicture = false; } catch (eDp1) {}
        var p = v.requestPictureInPicture();
        if (p && p.then) {
          p.then(function () { tlog('pip enter ok'); }).catch(function (e) { tlog('pip enter fail ' + (e && e.name) + ' ' + (e && e.message)); });
        }
        return true;
      } catch (ePip) {
        tlog('pip threw ' + ePip);
        return false;
      }
    }
    try {
      window.addEventListener('click', function (e) {
        try {
          if (padNormal !== 1 || !isPlayer) { return; }
          if (!e || !e.isTrusted) { return; }
          if (!isMiniBtn(e.target)) { return; }
          if (!document.pictureInPictureEnabled) { return; } // 不支持画中画 → 保持 B 站原小窗逻辑
          if (!document.pictureInPictureElement) {
            var v0 = pickVideo();
            if (!v0 || typeof v0.requestPictureInPicture !== 'function') { return; }
          }
          e.preventDefault();
          e.stopImmediatePropagation();
          tlog('mini button -> pip (pad-normal)');
          if (document.fullscreenElement || document.webkitFullscreenElement) {
            try {
              var ex = document.exitFullscreen ? document.exitFullscreen() : null;
              if (ex && ex.then) {
                ex.then(function () { togglePip(); }).catch(function () { togglePip(); });
              } else { togglePip(); }
            } catch (eFs) { togglePip(); }
          } else {
            togglePip();
          }
        } catch (eClick) {}
      }, true);
      tlog('pad-ui-pip ready path=' + locPath + ' off=' + off);
    } catch (eClk0) {}
  } catch (eAll) {}
})();
