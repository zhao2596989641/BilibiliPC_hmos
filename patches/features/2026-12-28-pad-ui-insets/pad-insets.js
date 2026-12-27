// ===== fix(pad-ui v1, 2026-12-28 / r59): 平板普通模式 → B 站页面 UI 上下避让 =====
// 背景：r55-r58 尝试用壳层非沉浸式/expandSafeArea/ArkUI padding 避让，平板上状态栏/底部导航条背景与页面不统一或避让不生效。
// r59 改回壳层「窗口全屏沉浸布局」（内容铺满、背景透传）+ 本脚本给 B 站页面注入 CSS：
//   • 仅「平板且普通模式」（ArkTS /touch?type=state 的 pad=1）生效；
//   • #app 加 padding-top = 状态栏高度、padding-bottom = 底部导航条高度（px → CSS px，÷ devicePixelRatio）；
//   • 页面背景（html/body/#app 的 --bg1）铺满到屏幕边缘 → 状态栏/底部导航条区域与页面同色、无白线；
//   • HTML 全屏（视频全屏 document.fullscreenElement）时移除 class → padding 归 0，全屏内容铺满；
//   • 主页面根布局 .app_layout--sidebar/--content（100vh）与 .b_full_page 同步改为 calc(100vh - top - bottom)。
(function () {
  try {
    var electron = require('electron');
    var ipc = electron && electron.ipcRenderer;
    function plog(msg) {
      try { if (ipc && typeof ipc.send === 'function') { ipc.send('bpc/log', '[pad-ui] ' + String(msg)); } } catch (eL) {}
    }
    var httpMod = null;
    try { httpMod = require('http'); } catch (eH0) {}
    if (!httpMod) { return; }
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
    try { agent = new httpMod.Agent({ keepAlive: true, maxSockets: 2, keepAliveMsecs: 30000 }); } catch (eAg) {}
    var padState = false;
    var boundFs = false;
    function currentPath() {
      try { return String((location && location.pathname) || ''); } catch (eP0) { return ''; }
    }
    function injectStyle() {
      try {
        if (document.getElementById('bpc-pad-style')) { return; }
        var stl = document.createElement('style');
        stl.id = 'bpc-pad-style';
        stl.textContent =
          'html.bpc-pad-safe{background:var(--bg1,#17181A)!important}' +
          'html.bpc-pad-safe #app{box-sizing:border-box!important;height:100vh!important;' +
          'padding-top:var(--bpc-safe-top,0px)!important;padding-bottom:var(--bpc-safe-bottom,0px)!important}' +
          'html.bpc-pad-safe .app_layout--sidebar,html.bpc-pad-safe .app_layout--content{' +
          'height:calc(100vh - var(--bpc-safe-top,0px) - var(--bpc-safe-bottom,0px))!important}' +
          'html.bpc-pad-safe .b_full_page{' +
          'height:calc(100vh - var(--bpc-safe-top,0px) - var(--bpc-safe-bottom,0px))!important}' +
          'html.bpc-pad-safe .p_cover_fixed{top:var(--bpc-safe-top,0px)!important;' +
          'height:calc(100vh - var(--bpc-safe-top,0px) - var(--bpc-safe-bottom,0px))!important}';
        (document.head || document.documentElement).appendChild(stl);
      } catch (eCss) {}
    }
    function syncClass() {
      try {
        var root = document.documentElement;
        if (!root) { return; }
        var fs = false;
        try { fs = !!(document.fullscreenElement || document.webkitFullscreenElement); } catch (eFs0) {}
        if (padState && !fs) { root.classList.add('bpc-pad-safe'); } else { root.classList.remove('bpc-pad-safe'); }
      } catch (eSync) {}
    }
    function applyState(st) {
      try {
        if (!st || st.ok !== true) { return; }
        var pad = (st.pad === 1 || st.pad === true);
        var dpr = window.devicePixelRatio || 1;
        var top = Math.max(0, Number(st.top) || 0) / dpr;
        var bottom = Math.max(0, Number(st.bottom) || 0) / dpr;
        var root = document.documentElement;
        if (root) {
          root.style.setProperty('--bpc-safe-top', top.toFixed(2) + 'px');
          root.style.setProperty('--bpc-safe-bottom', bottom.toFixed(2) + 'px');
        }
        padState = pad;
        if (pad) {
          injectStyle();
          if (!boundFs) {
            boundFs = true;
            try {
              document.addEventListener('fullscreenchange', syncClass);
              document.addEventListener('webkitfullscreenchange', syncClass);
            } catch (eEv) {}
          }
        }
        syncClass();
        plog('apply pad=' + (pad ? 1 : 0) + ' top=' + top.toFixed(1) + ' bottom=' + bottom.toFixed(1) +
          ' dpr=' + dpr + ' path=' + currentPath());
      } catch (eAp) {}
    }
    var inFlight = false;
    function refresh() {
      if (inFlight) { return; }
      inFlight = true;
      try {
        var req = httpMod.request({ host: '127.0.0.1', port: port, path: '/touch?type=state', method: 'GET', agent: agent || undefined }, function (res) {
          var body = '';
          try { res.setEncoding('utf8'); } catch (e1) {}
          res.on('data', function (d) { body += d; });
          res.on('end', function () {
            inFlight = false;
            var obj = null;
            try { obj = JSON.parse(body); } catch (e2) {}
            applyState(obj);
          });
        });
        req.on('error', function () { inFlight = false; });
        req.setTimeout(1200, function () { try { req.destroy(); } catch (e3) {} inFlight = false; });
        req.end();
      } catch (e4) { inFlight = false; }
    }
    refresh();
    try { setTimeout(refresh, 600); setTimeout(refresh, 2200); } catch (eT) {}
    try { document.addEventListener('visibilitychange', function () { if (document.visibilityState === 'visible') { refresh(); } }); } catch (eVis) {}
    try { window.addEventListener('focus', function () { refresh(); }); } catch (eFoc) {}
    try { window.addEventListener('resize', function () { setTimeout(refresh, 150); }); } catch (eRes) {}
  } catch (eAll) {}
})();
