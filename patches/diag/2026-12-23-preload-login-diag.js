// ---- [bili_PC diag 2026-12-23] 登录后状态不刷新排查：preload 侧事件/调用取证 ----
;(function () {
  try {
    var __e = require('electron');
    var __ipc = __e.ipcRenderer;
    var __diag = function (level, msg) {
      try {
        var p = __ipc.invoke('app/logRenderMsg', { type: level || 'info', msg: '[pcdiag] ' + msg });
        if (p && typeof p.catch === 'function') p.catch(function () {});
      } catch (e) {}
    };
    var __safe = function (v) {
      try {
        var s = typeof v === 'string' ? v : JSON.stringify(v);
        return (s || '').slice(0, 400);
      } catch (e) { return String(v); }
    };
    var __origExpose = __e.contextBridge.exposeInMainWorld;
    __e.contextBridge.exposeInMainWorld = function (name, api) {
      try {
        if (name === 'biliBridgePc' && api) {
          if (typeof api.addListener === 'function') {
            var __origAL = api.addListener;
            api.addListener = function (ch, fn) {
              if (ch === 'auth/userInfoChange' || ch === 'auth/userLoginChange' || ch === 'auth/userLogin') __diag('info', 'renderer addListener ' + ch);
              var wrapped = function () {
                var args = Array.prototype.slice.call(arguments);
                if (ch === 'auth/userInfoChange' || ch === 'auth/userLoginChange' || ch === 'auth/userLogin') __diag('info', 'event ' + ch + ' args=' + __safe(args));
                try { return fn.apply(this, args); } catch (err) { __diag('error', 'listener ' + ch + ' threw: ' + ((err && err.stack) || err)); throw err; }
              };
              return __origAL.call(this, ch, wrapped);
            };
          }
          if (typeof api.callNative === 'function') {
            var __origCN = api.callNative;
            api.callNative = function (ch) {
              var args = Array.prototype.slice.call(arguments, 1);
              if (ch === 'window/replace' || ch === 'auth/requestLogin' || ch === 'auth/getUserInfo') __diag('info', 'callNative ' + ch + ' ' + __safe(args));
              var ret = __origCN.apply(this, arguments);
              if (ret && typeof ret.then === 'function' && (ch === 'window/replace' || ch === 'auth/getUserInfo')) {
                ret.then(function (v) { __diag('info', ch + ' resolved ' + __safe(v)); }, function (e) { __diag('error', ch + ' rejected ' + ((e && e.stack) || e)); });
              }
              return ret;
            };
          }
        }
      } catch (e) { __diag('error', 'expose hook error ' + ((e && e.stack) || e)); }
      return __origExpose.apply(this, arguments);
    };
    __diag('info', 'diag preload installed url=' + (typeof location !== 'undefined' ? location.href : '?'));
  } catch (e) {}
})();
