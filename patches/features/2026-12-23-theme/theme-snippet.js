// ===== feat(theme-system v3, 2026-12-23): B 站主题跟随系统 / 首帧深色 / 持久化（preload 前置） =====
// 背景（新壳 v40 / 上游 v1.21.2-1）：
//   1) index.js 的 app/getTheme 恒返回 "bili_light"，index.html 首帧永远先画成浅色；
//   2) 上游用 electron-store(加密) 保存 MainWindowTheme/PlayerWindowTheme，在 OHOS 上可能不落盘；
//   3) OHOS Electron 的 prefers-color-scheme（matchMedia）与 nativeTheme.shouldUseDarkColors
//      在本机实测不可靠（系统深色时仍可能给出 light）→「跟随系统」不生效。
// 因此系统深浅色的权威来源改为壳层：WebAbility/WebAbilityStage 把 config.colorMode 写到
// <app cacheDir>/.bpc-system-theme.json（见 SystemThemeFile.ets），本 preload 同步读取 + 每秒轮询；
// 壳层系统色变化后，本段重新上色并 IPC 通知主进程广播 config/themeChange 让 Vue store 重读。
// 本段在 preload 最前面执行（apply_patch prepend），在 contextBridge.exposeInMainWorld("biliBridgePc")
// 之前包装 callNativeSync/callNative：
//   - app/getTheme：返回解析后的 dark/light（主窗/播放窗首帧着色）；
//   - config/getTheme：SystemTheme 用壳层落盘值（缺失时主进程 nativeTheme → matchMedia 兜底）；
//     Main/PlayerWindowTheme 优先 localStorage/文件；
//   - config/setTheme：写入 localStorage + 明文 JSON 文件（跨重启/跨窗口），并在本窗立即上色；
//   - 监听 config/themeChange：其它窗口改主题或系统主题变化时重新上色。
(function () {
  try {
    var electron = require('electron');
    var cb = electron && electron.contextBridge;
    var ipc = electron && electron.ipcRenderer;
    // perf/diag: 记录 preload 起点，与 media-bridge 的 preload end 对账，定位慢启动卡在哪一段。
    try { if (ipc && typeof ipc.send === 'function') { ipc.send('bpc/log', '[theme] preload start'); } } catch (ePreloadStart) {}
    if (!cb || typeof cb.exposeInMainWorld !== 'function') { return; }
    var originalExpose = cb.exposeInMainWorld;

    var LS_PREFIX = 'bili.theme.';
    var THEME_VALUES = ['light', 'dark', 'system', 'followMain'];
    var THEME_FILE = '.bilibili-electron-theme.json';
    var SYSTEM_THEME_FILE = '.bpc-system-theme.json';
    var SYSTEM_THEME_FALLBACK_PATHS = [
      '/data/storage/el2/base/cache/' + SYSTEM_THEME_FILE,
      '/data/storage/el2/base/files/' + SYSTEM_THEME_FILE
    ];
    var bridge = { api: null, cns: null };
    var started = false;

    var fs = null;
    var os = null;
    var pathMod = null;
    var httpMod = null;
    try {
      fs = require('fs');
      os = require('os');
      pathMod = require('path');
    } catch (eNode) {}
    try {
      httpMod = require('http');
    } catch (eHttp) {}

    var lockPath = null;
    var fileCache = null;

    // ---- 诊断：bpc/log → 主进程 electron-log（hilog）；另走媒体桥 /probe（ArkTS LogUtil，最可靠） ----
    function bpcLog(msg) {
      try {
        if (ipc && typeof ipc.send === 'function') {
          ipc.send('bpc/log', '[theme] ' + String(msg));
        }
      } catch (eLog) {}
    }

    // fix(splash-webhide v1, 2026-12-24): 隐藏网页自带的 #bili-splash 大 logo 开屏页。
    // 背景：壳层 NodeHandleWindow 已用与 startWindow 同图的 ArkUI 覆盖层盖住整个窗口；
    // 网页 index.html 自带的 #bili-splash（400px SVG 粉色 logo）会在主窗挂载完成、移除瞬间
    // 被合成器当作上一帧展示一下 → 启动末尾闪一下「比覆盖层大」的粉色 logo。
    // 这里在 preload 最早阶段注入 CSS 把它 display:none（元素仍在，MutationObserver 的移除信号不受影响），
    // 任何过渡帧都只剩主题底色/骨架屏，不再出现网页大 logo。
    try {
      var _hideSplashStyleId = 'bpc-hide-web-splash';
      var _injectHideSplash = function () {
        try {
          if (document.getElementById(_hideSplashStyleId)) { return; }
          var st = document.createElement('style');
          st.id = _hideSplashStyleId;
          st.textContent = '#bili-splash{display:none!important}';
          var host = document.head || document.documentElement;
          if (host) { host.appendChild(st); }
        } catch (eHideSplash) {}
      };
      _injectHideSplash();
      try {
        if (document.readyState === 'loading') {
          document.addEventListener('DOMContentLoaded', _injectHideSplash);
        }
      } catch (eHideSplashListen) {}
    } catch (eHideSplash0) {}

    function probeDiag(text) {
      try {
        if (!httpMod) { return; }
        var shown = String(text).slice(0, 300);
        var req = httpMod.get('http://127.0.0.1:23333/probe?theme=' + encodeURIComponent(shown),
          function (res) { try { res.resume(); } catch (eRes) {} });
        if (req && typeof req.on === 'function') {
          req.on('error', function () {});
          if (typeof req.setTimeout === 'function') {
            req.setTimeout(800, function () { try { req.destroy(); } catch (eTo) {} });
          }
        }
      } catch (eProbe) {}
    }

    function isValidTheme(v) {
      if (typeof v !== 'string') { return false; }
      for (var i = 0; i < THEME_VALUES.length; i++) {
        if (v === THEME_VALUES[i]) { return true; }
      }
      return false;
    }

    function lsGet(key) {
      try {
        var v = window.localStorage.getItem(LS_PREFIX + key);
        return isValidTheme(v) ? v : null;
      } catch (e) {
        return null;
      }
    }

    function lsSet(key, value) {
      try {
        if (isValidTheme(value)) { window.localStorage.setItem(LS_PREFIX + key, value); }
      } catch (e) {}
    }

    function fileCandidates() {
      var list = [];
      try { if (os && pathMod) { list.push(pathMod.join(os.homedir(), THEME_FILE)); } } catch (e1) {}
      try { if (os && pathMod) { list.push(pathMod.join(os.tmpdir(), THEME_FILE)); } } catch (e2) {}
      return list;
    }

    function reorderWithLock(list) {
      if (!lockPath) { return list; }
      var out = [lockPath];
      for (var i = 0; i < list.length; i++) {
        if (list[i] !== lockPath) { out.push(list[i]); }
      }
      return out;
    }

    function loadFile() {
      if (fileCache !== null) { return fileCache; }
      fileCache = {};
      if (!fs) { return fileCache; }
      var cands = reorderWithLock(fileCandidates());
      for (var i = 0; i < cands.length; i++) {
        try {
          if (!fs.existsSync(cands[i])) { continue; }
          var obj = JSON.parse(fs.readFileSync(cands[i], 'utf8'));
          if (obj && typeof obj === 'object') {
            for (var k in obj) {
              if (Object.prototype.hasOwnProperty.call(obj, k)) { fileCache[k] = obj[k]; }
            }
            lockPath = cands[i];
            return fileCache;
          }
        } catch (eRead) {}
      }
      return fileCache;
    }

    function fileGet(key) {
      try {
        var all = loadFile();
        var v = all[key];
        return isValidTheme(v) ? v : null;
      } catch (e) {
        return null;
      }
    }

    function persist(key, value) {
      if (!isValidTheme(value) || !fs || !pathMod) { return false; }
      try {
        // 写盘前从磁盘重读，避免预热播放窗用启动时的旧快照覆盖主窗刚写入的值。
        fileCache = null;
        var all = loadFile();
        var snap = {};
        for (var k in all) {
          if (Object.prototype.hasOwnProperty.call(all, k)) { snap[k] = all[k]; }
        }
        snap[key] = value;
        var cands = reorderWithLock(fileCandidates());
        for (var i = 0; i < cands.length; i++) {
          try {
            fs.writeFileSync(cands[i], JSON.stringify(snap), 'utf8');
            lockPath = cands[i];
            fileCache = snap;
            bpcLog('persisted ' + key + '=' + value + ' -> ' + cands[i]);
            return true;
          } catch (eWrite) {}
        }
        bpcLog('persist failed ' + key + '=' + value);
      } catch (ePersist) {
        bpcLog('persist exception ' + key + ': ' + (ePersist && ePersist.message ? ePersist.message : String(ePersist)));
      }
      return false;
    }

    // ---- 系统深浅色：壳层落盘文件优先（权威） ----
    var sysFileCandidatesCache = null;
    var shellSysTheme = null;        // 'dark' | 'light' | null
    var shellThemePath = '';
    // perf(o3): 上次成功解析的系统主题文件 stat 签名（path|size|mtime）
    var shellFileSig = '';
    var shellLastReadAt = 0;
    var sysNotifyLast = null;

    function systemFileCandidates() {
      if (sysFileCandidatesCache) { return sysFileCandidatesCache; }
      var list = [];
      var add = function (p) { if (p && list.indexOf(p) < 0) { list.push(p); } };
      try { if (os && pathMod) { add(pathMod.join(os.homedir(), SYSTEM_THEME_FILE)); } } catch (e1) {}
      try { if (os && pathMod) { add(pathMod.join(os.tmpdir(), SYSTEM_THEME_FILE)); } } catch (e2) {}
      try {
        if (typeof process !== 'undefined' && process && process.env && process.env.HOME && pathMod) {
          add(pathMod.join(process.env.HOME, SYSTEM_THEME_FILE));
        }
      } catch (e3) {}
      for (var i = 0; i < SYSTEM_THEME_FALLBACK_PATHS.length; i++) { add(SYSTEM_THEME_FALLBACK_PATHS[i]); }
      sysFileCandidatesCache = list;
      return list;
    }

    function notifyMainSystemTheme(sys) {
      if (!sys) { return; }
      if (sysNotifyLast === sys) { return; }
      sysNotifyLast = sys;
      try {
        if (ipc && typeof ipc.send === 'function') {
          ipc.send('bpc/systemThemeChanged', { system: sys });
        }
      } catch (eNotify) {}
      probeDiag('syschange=' + sys + ' mq=' + (mqDark() ? 1 : 0));
    }

    // 读壳层系统主题文件；force=false 时 400ms 节流。值变化时（非首次）触发重新上色 + 通知主进程。
    function refreshShellSystemTheme(force) {
      var now = Date.now();
      if (!force && (now - shellLastReadAt) < 400) { return shellSysTheme; }
      shellLastReadAt = now;
      var found = null;
      if (fs) {
        var cands = systemFileCandidates();
        for (var i = 0; i < cands.length; i++) {
          try {
            if (!fs.existsSync(cands[i])) { continue; }
            // perf(o3, 2026-12-25): 先 stat 看 (size+mtime) 变没变，没变就跳过 readFileSync+JSON.parse。
            // 原来 1s 定时器 force=true → 每秒 existsSync+readFileSync+JSON.parse（两个候选文件）。
            var st = null;
            try { st = fs.statSync(cands[i]); } catch (eStatSys) { continue; }
            var fSig = cands[i] + '|' + st.size + '|' + Math.round(st.mtimeMs || 0);
            if (fSig === shellFileSig && shellThemePath === cands[i]) {
              found = shellSysTheme;
              break;
            }
            var obj = JSON.parse(fs.readFileSync(cands[i], 'utf8'));
            if (obj && (obj.system === 'dark' || obj.system === 'light')) {
              found = obj.system;
              shellThemePath = cands[i];
              shellFileSig = fSig;
              break;
            }
          } catch (eReadSys) {}
        }
      }
      if (found !== shellSysTheme) {
        var prev = shellSysTheme;
        shellSysTheme = found;
        if (found !== null && prev !== null && found !== prev) {
          // 系统色变化：异步重上色，避免在 callNativeSync 里递归
          try {
            setTimeout(function () {
              try { reapplyCurrentTheme(); } catch (eR) {}
              notifyMainSystemTheme(found);
            }, 0);
          } catch (eT) {}
        }
      }
      return shellSysTheme;
    }

    var mainSysCache = { value: null, at: 0 };

    function queryMainSystemTheme() {
      var now = Date.now();
      if (mainSysCache.value !== null && (now - mainSysCache.at) < 1000) { return mainSysCache.value; }
      mainSysCache.at = now;
      try {
        var r = (ipc && typeof ipc.sendSync === 'function') ? ipc.sendSync('bpc/systemTheme') : null;
        mainSysCache.value = (r === 'dark' || r === 'light') ? r : null;
      } catch (eMainSys) {
        mainSysCache.value = null;
      }
      return mainSysCache.value;
    }

    function mqDark() {
      try {
        if (window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches) { return true; }
      } catch (eMq) {}
      return false;
    }

    function sysTheme() {
      var shell = refreshShellSystemTheme(false);
      if (shell === 'dark' || shell === 'light') { return shell; }
      var viaMain = queryMainSystemTheme();
      if (viaMain === 'dark' || viaMain === 'light') { return viaMain; }
      // 最后兜底：matchMedia（在 OHOS 上可能不可靠）
      return mqDark() ? 'dark' : 'light';
    }

    // fix(theme-sendSync-cache v1, 2026-12-26): rawTheme 走 callNativeSync（同步 IPC），而 media-bridge 每秒
    // 调 window.__bpcThemeState() → 默认安装（无 LS / 无主题文件）时每窗每秒 1~2 次 sendSync。
    // 加 5s TTL 缓存；onSetTheme / config/themeChange / 系统色变化时失效。
    var rawThemeCache = {};
    function invalidateRawThemeCache() { rawThemeCache = {}; }
    function rawTheme(key) {
      var now = Date.now();
      var c = rawThemeCache[key];
      if (c && (now - c.at) < 5000) { return c.v; }
      var v;
      try {
        if (bridge.cns) {
          v = bridge.cns.call(bridge.api, 'config/getTheme', key);
        }
      } catch (e) {}
      rawThemeCache[key] = { v: v, at: now };
      return v;
    }

    function themeSetting(key, fallback) {
      var v = lsGet(key);
      if (v === null) { v = fileGet(key); }
      if (v === null) {
        v = rawTheme(key);
        if (!isValidTheme(v)) { v = fallback; }
      }
      return v;
    }

    function resolveTheme(key) {
      var sys = sysTheme();
      var mw = themeSetting('MainWindowTheme', 'light');
      // fix(theme-followmain v1, 2026-12-26): mainEff 未处理 followMain（非法值原样返回 → 首帧反色）；归并到系统色
      var mainEff = (!mw || mw === 'system' || mw === 'followMain') ? sys : mw;
      if (key === 'PlayerWindowTheme') {
        var pw = themeSetting('PlayerWindowTheme', 'dark');
        if (!pw || pw === 'followMain' || pw === 'system') { return mainEff; }
        return pw;
      }
      return mainEff;
    }

    // feat(decor-theme v1, 2026-12-24): 供媒体桥读取「主窗/播放窗实际生效主题」，
    // 上报 /probe?event=theme-decor 给 ArkTS 着系统三键颜色（旧壳同款机制）。
    try {
      window.__bpcThemeState = function () {
        return { main: resolveTheme('MainWindowTheme'), player: resolveTheme('PlayerWindowTheme') };
      };
    } catch (eExposeThemeState) {}

    function isPlayerWindow() {
      try {
        var p = String((window.location && window.location.pathname) || '');
        return p.indexOf('player.html') >= 0 || p.indexOf('universal.html') >= 0;
      } catch (e) {
        return false;
      }
    }

    function themeKeyOfWindow() {
      return isPlayerWindow() ? 'PlayerWindowTheme' : 'MainWindowTheme';
    }

    function applyThemeClass(theme) {
      try {
        var el = document.documentElement;
        if (!el || !el.classList) { return; }
        var dark = (theme === 'dark');
        el.classList.remove('bili_dark');
        el.classList.remove('bili_light');
        el.classList.add(dark ? 'bili_dark' : 'bili_light');
        bpcLog('applied ' + (dark ? 'dark' : 'light') + ' window=' + (isPlayerWindow() ? 'player' : 'main'));
      } catch (e) {}
    }

    function reapplyCurrentTheme() {
      try {
        applyThemeClass(resolveTheme(themeKeyOfWindow()));
      } catch (e) {}
    }

    function onSetTheme(key, value) {
      try {
        invalidateRawThemeCache();
        bpcLog('setTheme ' + key + '=' + value + ' window=' + (isPlayerWindow() ? 'player' : 'main') +
          ' sys=' + sysTheme() + ' resolved=' + resolveTheme(themeKeyOfWindow()));
        if (key === themeKeyOfWindow() || key === 'MainWindowTheme' || key === 'PlayerWindowTheme') {
          reapplyCurrentTheme();
        }
      } catch (e) {}
    }

    function logStartupOnce(tk, resolved) {
      if (started) { return; }
      started = true;
      var rawSys = '';
      try {
        if (bridge.cns) {
          var rs = bridge.cns.call(bridge.api, 'config/getTheme', 'SystemTheme');
          rawSys = String(rs);
        }
      } catch (eRawSys) {}
      var detail = 'startup win=' + (isPlayerWindow() ? 'player' : 'main') +
        ' appGet=' + tk + ':' + resolved +
        ' shell=' + String(shellSysTheme) + ' file=' + String(shellThemePath || 'none') +
        ' mq=' + (mqDark() ? 1 : 0) + ' rawSys=' + rawSys +
        ' lsMain=' + String(lsGet('MainWindowTheme')) + ' fileMain=' + String(fileGet('MainWindowTheme')) +
        ' lsPlayer=' + String(lsGet('PlayerWindowTheme')) + ' filePlayer=' + String(fileGet('PlayerWindowTheme'));
      bpcLog(detail);
      probeDiag(detail);
    }

    // 其它窗口改主题：主进程广播 config/themeChange → 本窗重上色
    try {
      if (ipc && typeof ipc.on === 'function') {
        ipc.on('config/themeChange', function () {
          try { invalidateRawThemeCache(); reapplyCurrentTheme(); } catch (e) {}
        });
      }
    } catch (eChange) {}

    // 系统主题文件轮询（1s）：壳层 onConfigurationUpdate 写文件 → 这里感知并广播
    try {
      setInterval(function () {
        try {
          var before = shellSysTheme;
          var cur = refreshShellSystemTheme(true);
          if (cur !== null && cur !== before) {
            reapplyCurrentTheme();
            notifyMainSystemTheme(cur);
          }
        } catch (ePoll) {}
      }, 1000);
    } catch (eInterval) {}

    // matchMedia 变化兜底（仅在壳层文件缺失时有意义）
    try {
      var mqObj = window.matchMedia ? window.matchMedia('(prefers-color-scheme: dark)') : null;
      if (mqObj && typeof mqObj.addEventListener === 'function') {
        mqObj.addEventListener('change', function () {
          try { reapplyCurrentTheme(); } catch (eMqCh) {}
        });
      }
    } catch (eMqListen) {}

    // 在 upstream 之后（upstream 的 hook 会先调用 originEIMW）再次包装，拦截主题相关通道。
    cb.exposeInMainWorld = function (name, api) {
      try {
        if (name === 'biliBridgePc' && api) {
          var originCNS = api.callNativeSync;
          var originCN = api.callNative;
          bridge.api = api;
          bridge.cns = originCNS;
          if (typeof originCNS === 'function') {
            api.callNativeSync = function () {
              try {
                var ch = arguments[0];
                if (ch === 'app/getTheme') {
                  var tk = arguments[1];
                  if (tk === undefined || tk === null || tk === '') { tk = 'MainWindowTheme'; }
                  if (tk === 'SystemTheme') { return sysTheme(); }
                  if (tk === 'MainWindowTheme' || tk === 'PlayerWindowTheme') {
                    var resolved = resolveTheme(tk);
                    logStartupOnce(tk, resolved);
                    return resolved;
                  }
                  return originCNS.apply(this, arguments);
                }
                if (ch === 'config/getTheme') {
                  var ck = arguments[1];
                  if (ck === 'SystemTheme') { return sysTheme(); }
                  if (ck === 'MainWindowTheme' || ck === 'PlayerWindowTheme') {
                    var v = lsGet(ck);
                    if (v === null) { v = fileGet(ck); }
                    if (v !== null) { return v; }
                  }
                  return originCNS.apply(this, arguments);
                }
              } catch (eWrapSync) {}
              return originCNS.apply(this, arguments);
            };
          }
          if (typeof originCN === 'function') {
            api.callNative = function () {
              try {
                if (arguments[0] === 'config/setTheme') {
                  var sk = arguments[1];
                  var sv = arguments[2];
                  try { lsSet(sk, sv); } catch (eLsSet) {}
                  try { persist(sk, sv); } catch (ePersistCall) {}
                  var ret = originCN.apply(this, arguments);
                  try {
                    if (ret && typeof ret.then === 'function') {
                      ret.then(function () { onSetTheme(sk, sv); }).catch(function () { onSetTheme(sk, sv); });
                    } else {
                      onSetTheme(sk, sv);
                    }
                  } catch (eAfterSet) {}
                  return ret;
                }
              } catch (eWrapAsync) {}
              return originCN.apply(this, arguments);
            };
          }
        }
      } catch (eWrap) {}
      return originalExpose.apply(this, arguments);
    };
  } catch (eThemeOuter) {}
})();
