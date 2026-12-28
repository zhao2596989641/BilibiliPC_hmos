// ===== fix(selected-pip v2, 2026-12-29 / r70-r71): 精选页小窗按钮接入 Chromium 原生画中画 =====
// 平板普通模式（html.bpc-pad-ui）下，主窗精选页（#/page/selected）右上角 .right-mini 小窗按钮原来走 B 站自己的
// window/miniMainWindow（把整个主窗缩成迷你窗，日志 Mini main window!）。这里与视频页 pad-ui-pip 保持一致：
// 点击时拦截，改为对当前精选视频 requestPictureInPicture()；已处于 PiP 再点则 exitPictureInPicture。
// 非平板普通模式不拦截（pad=0 保持原小窗逻辑）。
// PiP 期间主窗会被系统隐藏，主进程发 window/visibleChange {data:false} → B 站精选页会把视频 pause()；
// 因此安装主世界 pause guard：enterpictureinpicture 后 8s 内、且目标 video 正处于 PiP 时，忽略页面 JS 的 pause()
// （系统 PiP 暂停按钮走原生媒体控制，不受此 guard 影响），避免 PiP 小窗刚出现就被暂停。
// 关闭：localStorage.__bpc_selected_pip_off='1' 后重载。
(function () {
  try {
    var electron = require('electron');
    var ipc = electron && electron.ipcRenderer;
    var webFrameMod = electron && electron.webFrame;
    function tlog(msg) {
      try { if (ipc && typeof ipc.send === 'function') { ipc.send('bpc/log', '[pad-ui] ' + String(msg)); } } catch (e0) {}
    }
    var off = false;
    try { off = !!(window.localStorage && window.localStorage.getItem('__bpc_selected_pip_off') === '1'); } catch (e1) {}
    if (off) { return; }
    var locPath = '';
    try { locPath = String((location && location.pathname) || ''); } catch (e2) {}
    if (locPath.indexOf('player.html') >= 0) { return; }
    if (locPath.indexOf('index.html') < 0) { return; }

    function mainWorldExec(code) {
      try {
        if (webFrameMod && typeof webFrameMod.executeJavaScript === 'function') {
          var p = webFrameMod.executeJavaScript(code, true);
          if (p && typeof p.catch === 'function') { p.catch(function (e) { tlog('selpip mainWorld reject ' + e); }); }
          return true;
        }
      } catch (e3) {}
      return false;
    }
    // 主世界 pause guard（只在 PiP 窗口存在且 8s 保护窗内抑制页面 JS pause）
    mainWorldExec(
      "(function(){try{" +
      "if(window.__bpcSelPipPauseGuardInstalled){return;}" +
      "window.__bpcSelPipPauseGuardInstalled=true;" +
      "window.__bpcSelPipGuardUntil=0;" +
      "var proto=window.HTMLMediaElement&&window.HTMLMediaElement.prototype;" +
      "if(proto){var orig=proto.pause;window.__bpcSelPipOrigPause=orig;" +
      "proto.pause=function(){try{if(window.__bpcSelPipGuardUntil&&Date.now()<window.__bpcSelPipGuardUntil&&document.pictureInPictureElement===this){try{document.dispatchEvent(new CustomEvent('bpc-sel-pip-log',{detail:'pause suppressed (pip)'}));}catch(e0){}return;}}catch(e1){}return orig.apply(this,arguments);};}" +
      "document.addEventListener('enterpictureinpicture',function(ev){try{if(ev&&ev.target&&ev.target.tagName==='VIDEO'){window.__bpcSelPipGuardUntil=Date.now()+8000;}}catch(e2){}},true);" +
      "document.addEventListener('leavepictureinpicture',function(){try{window.__bpcSelPipGuardUntil=0;}catch(e3){}},true);" +
      "}catch(eAll){}})()"
    );
    try {
      document.addEventListener('bpc-sel-pip-log', function (e) {
        try { tlog('selpip ' + ((e && e.detail) || '')); } catch (e4) {}
      });
    } catch (eLogEv) {}

    function isPadUi() {
      try { return document.documentElement.classList.contains('bpc-pad-ui'); } catch (e5) { return false; }
    }
    function rectOfVideo(v) {
      try { return (v && v.getBoundingClientRect) ? v.getBoundingClientRect() : null; } catch (eR0) { return null; }
    }
    function videoUsable(v) {
      var r = rectOfVideo(v);
      return !!v && (!r || (r.width >= 40 && r.height >= 40));
    }
    function pickVideo() {
      try {
        var root = document.querySelector('.app_container--selected') || document;
        // fix(selected-pip v2, 2026-12-29 / r71): 优先取真正激活的 item —— SelectedItem 仅在 activeId === info.cid 时
        // 给播放器容器加 .app_selected--shown。原来的 .app_selected--item-active 是 mousemove/touch 触发的 1 秒
        // hover 类；触控从上一个视频滑到当前视频后，该类可能仍残留在上一项 → 选中上一个视频（r70 日志反馈）。
        var shown = root.querySelector('.app_selected--item .app_selected--player.app_selected--shown video') ||
          root.querySelector('.app_selected--item.app_selected--shown video');
        if (shown && videoUsable(shown)) { return shown; }
        // 兜底：视口内可见面积最大的 item（当前屏上的那个）；不按 paused 抢选 —— 暂停当前视频时相邻项可能仍在预加载/播放。
        var items = root.querySelectorAll('.app_selected--item');
        var vw = window.innerWidth || document.documentElement.clientWidth || 0;
        var vh = window.innerHeight || document.documentElement.clientHeight || 0;
        var best = null;
        var bestScore = -1;
        for (var i = 0; i < items.length; i++) {
          var it = items[i];
          var v = it.querySelector('video');
          if (!v) { continue; }
          var r = it.getBoundingClientRect ? it.getBoundingClientRect() : null;
          if (!r || r.width < 40 || r.height < 40) { continue; }
          if (r.bottom <= 0 || r.top >= vh || r.right <= 0 || r.left >= vw) { continue; }
          var ix = Math.max(0, Math.min(r.right, vw) - Math.max(r.left, 0));
          var iy = Math.max(0, Math.min(r.bottom, vh) - Math.max(r.top, 0));
          var score = ix * iy;
          if (score > bestScore) { bestScore = score; best = v; }
        }
        if (best) { return best; }
        // 再兜底：可见面积最大的 video。
        var nodes = root.querySelectorAll('video');
        var best2 = null;
        var bestArea = -1;
        for (var j = 0; j < nodes.length; j++) {
          var r2 = rectOfVideo(nodes[j]);
          if (!r2 || r2.width < 40 || r2.height < 40) { continue; }
          var a = r2.width * r2.height;
          if (a > bestArea) { bestArea = a; best2 = nodes[j]; }
        }
        if (best2) { return best2; }
        return root.querySelector('.app_selected--item-active video') || null;
      } catch (e6) { return null; }
    }
    function requestPip(v) {
      try {
        if (!v || typeof v.requestPictureInPicture !== 'function') { tlog('selpip no video'); return false; }
        try { if (v.hasAttribute && v.hasAttribute('disablePictureInPicture')) { v.removeAttribute('disablePictureInPicture'); } } catch (e7) {}
        try { v.disablePictureInPicture = false; } catch (e8) {}
        var p = v.requestPictureInPicture();
        if (p && p.then) {
          p.then(function () { tlog('selected mini -> pip enter ok'); }).catch(function (e) { tlog('selected mini -> pip enter fail ' + (e && e.name) + ' ' + (e && e.message)); });
        }
        return true;
      } catch (e9) { tlog('selected mini -> pip threw ' + e9); return false; }
    }
    window.addEventListener('click', function (e) {
      try {
        if (!e || !e.isTrusted) { return; }
        var t = e.target;
        if (!t || !t.closest) { return; }
        var btn = t.closest('.right-mini');
        if (!btn) { return; }
        if (!isPadUi()) { return; }
        var v = pickVideo();
        if (document.pictureInPictureElement) {
          e.preventDefault();
          e.stopImmediatePropagation();
          tlog('selected mini -> exit pip');
          try {
            var pe = document.exitPictureInPicture();
            if (pe && pe.then) { pe.then(function () { tlog('selected pip exit ok'); }).catch(function () {}); }
          } catch (e10) {}
          return;
        }
        if (!v || typeof v.requestPictureInPicture !== 'function') { return; }
        e.preventDefault();
        e.stopImmediatePropagation();
        tlog('selected mini -> pip');
        if (document.fullscreenElement || document.webkitFullscreenElement) {
          try {
            var ex = document.exitFullscreen ? document.exitFullscreen() : null;
            if (ex && ex.then) { ex.then(function () { requestPip(v); }).catch(function () { requestPip(v); }); }
            else { requestPip(v); }
          } catch (e11) { requestPip(v); }
        } else {
          requestPip(v);
        }
      } catch (eClick) {}
    }, true);
    tlog('selected-pip ready path=' + locPath);
  } catch (eAll) {}
})();
