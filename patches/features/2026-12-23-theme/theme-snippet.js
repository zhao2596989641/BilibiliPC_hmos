// ===== feat(theme-system v2, 2026-12-23): B 站主题跟随系统 / 首帧深色 / 持久化（preload 前置） =====
// 背景（新壳 v40 / 上游 v1.21.2-1）：
//   1) index.js 的 app/getTheme 恒返回 "bili_light"，index.html 首帧永远先画成浅色；
//   2) 上游用 electron-store(加密) 保存 MainWindowTheme/PlayerWindowTheme，在 OHOS 上可能不落盘；
//   3) 上游 appInfoStore 的「跟随系统」依赖主进程 configService.isSystemDarkTheme（来自
//      Electron nativeTheme.shouldUseDarkColors）；若 nativeTheme 未与 OHOS 系统色同步，
//      「跟随系统」会永远算出 light。
// 本段在 preload 最前面执行（apply_patch prepend），在 contextBridge.exposeInMainWorld("biliBridgePc")
// 之前包装 callNativeSync/callNative：
//   - app/getTheme：返回解析后的 dark/light（主窗/播放窗首帧着色）；
//   - config/getTheme：SystemTheme 用 matchMedia；Main/PlayerWindowTheme 优先 localStorage/文件；
//   - config/setTheme：写入 localStorage + 明文 JSON 文件（跨重启/跨窗口），并在本窗立即上色；
//   - 监听 config/themeChange：其它窗口改主题或系统主题变化时重新上色。
// 实现在语义上与原「移植层补丁」一致（fix(theme-system v1)/feat(theme-persist2) 经验），
// 但适配新壳 v40 与上游 v1.21.2-1；系统色最终由壳层 NativeThemeAdapter.SetThemeSource 同步。
(function () {
  try {
    var electron = require('electron');
    var cb = electron && electron.contextBridge;
    var ipc = electron && electron.ipcRenderer;
    if (!cb || typeof cb.exposeInMainWorld !== 'function') { return; }
    var originalExpose = cb.exposeInMainWorld;

    var LS_PREFIX = 'bili.theme.';
    var THEME_VALUES = ['light', 'dark', 'system', 'followMain'];
    var THEME_FILE = '.bilibili-electron-theme.json';
    var bridge = { api: null, cns: null };
    var started = false;

    var fs = null;
    var os = null;
    var pathMod = null;
    try {
      fs = require('fs');
      os = require('os');
      pathMod = require('path');
    } catch (eNode) {}

    var lockPath = null;
    var fileCache = null;

    function bpcLog(msg) {
      try {
        if (ipc && typeof ipc.send === 'function') {
          ipc.send('bpc/log', '[theme] ' + String(msg));
        }
      } catch (eLog) {}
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

    function sysTheme() {
      try {
        if (window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches) {
          return 'dark';
        }
      } catch (e) {}
      return 'light';
    }

    function rawTheme(key) {
      try {
        if (bridge.cns) {
          return bridge.cns.call(bridge.api, 'config/getTheme', key);
        }
      } catch (e) {}
      return undefined;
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
      var mainEff = (!mw || mw === 'system') ? sys : mw;
      if (key === 'PlayerWindowTheme') {
        var pw = themeSetting('PlayerWindowTheme', 'dark');
        if (!pw || pw === 'followMain' || pw === 'system') { return mainEff; }
        return pw;
      }
      return mainEff;
    }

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
        bpcLog('setTheme ' + key + '=' + value + ' window=' + (isPlayerWindow() ? 'player' : 'main') +
          ' sys=' + sysTheme() + ' resolved=' + resolveTheme(themeKeyOfWindow()));
        if (key === themeKeyOfWindow() || key === 'MainWindowTheme' || key === 'PlayerWindowTheme') {
          reapplyCurrentTheme();
        }
      } catch (e) {}
    }

    try {
      if (ipc && typeof ipc.on === 'function') {
        ipc.on('config/themeChange', function () {
          try { reapplyCurrentTheme(); } catch (e) {}
        });
      }
    } catch (eChange) {}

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
                    if (!started) {
                      started = true;
                      bpcLog('startup window=' + (isPlayerWindow() ? 'player' : 'main') + ' sys=' + sysTheme() +
                        ' lsMain=' + String(lsGet('MainWindowTheme')) + ' fileMain=' + String(fileGet('MainWindowTheme')) +
                        ' lsPlayer=' + String(lsGet('PlayerWindowTheme')) + ' filePlayer=' + String(fileGet('PlayerWindowTheme')) +
                        ' appGetTheme=' + tk + ':' + resolved);
                    }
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
