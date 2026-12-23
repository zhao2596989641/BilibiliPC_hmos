// feat(theme-system v3) 逻辑冒烟：壳层系统主题文件优先于 matchMedia；文件变化后重新上色并通知主进程。
const fs = require('fs');
const os = require('os');
const path = require('path');
const vm = require('vm');
const testHome = process.env.BPC_THEME_TEST_HOME || '/tmp/bpc-theme-shell-test-home';
fs.rmSync(testHome, { recursive: true, force: true });
fs.mkdirSync(testHome, { recursive: true });
process.env.HOME = testHome;

const snippet = fs.readFileSync('patches/features/2026-12-23-theme/theme-snippet.js', 'utf8');
const sysFile = path.join(testHome, '.bpc-system-theme.json');
fs.writeFileSync(sysFile, JSON.stringify({ system: 'dark', colorMode: 0 }));

const exposed = {};
const ipcHandlers = {};
const sends = [];
const logs = [];
let intervalFn = null;
const classes = { list: [], add(c) { this.list.push(c); }, remove(c) { this.list = this.list.filter(x => x !== c); } };
const store = {};
const electron = {
  contextBridge: { exposeInMainWorld: function (name, api) { exposed[name] = api; } },
  ipcRenderer: {
    on: function (ch, cb) { ipcHandlers[ch] = cb; },
    send: function (ch, msg) { sends.push([ch, msg]); },
    sendSync: function (ch) { return ch === 'bpc/systemTheme' ? 'light' : undefined; }
  }
};
const fakeWin = {
  location: { pathname: '/index.html' },
  localStorage: { getItem: k => (k in store ? store[k] : null), setItem: (k, v) => { store[k] = v; } },
  // 故意返回 light：验证壳层文件优先于 matchMedia
  matchMedia: function () { return { matches: false, addEventListener: function () {} }; }
};
const sandbox = {
  require: function (n) { return n === 'electron' ? electron : require(n); },
  window: fakeWin,
  document: { documentElement: { classList: classes } },
  location: fakeWin.location,
  console: { log: (...a) => logs.push(a.join(' ')), warn: () => {}, error: () => {} },
  setTimeout: (fn) => { fn(); return 0; },
  setInterval: (fn) => { intervalFn = fn; return 0; },
  clearInterval: () => {},
  Date: Date, Object: Object, String: String, JSON: JSON
};
vm.createContext(sandbox);
vm.runInContext(snippet, sandbox);

const originEIMW = electron.contextBridge.exposeInMainWorld;
electron.contextBridge.exposeInMainWorld = function () {
  if (arguments[0] === 'biliBridgePc') {
    const originCNS = arguments[1].callNativeSync;
    arguments[1].callNativeSync = function () {
      if (arguments[0] === 'system/isWin') return true;
      return originCNS.apply(this, arguments);
    };
  }
  originEIMW.apply(this, arguments);
};
const api = {
  callNativeSync: function (ch, key) {
    if (ch === 'config/getTheme') {
      if (key === 'MainWindowTheme') return 'system';
      if (key === 'PlayerWindowTheme') return 'followMain';
      if (key === 'SystemTheme') return 'light';
    }
    return undefined;
  },
  callNative: function () { return Promise.resolve('ok'); }
};
electron.contextBridge.exposeInMainWorld('biliBridgePc', api);

function assert(name, cond) {
  console.log((cond ? 'PASS ' : 'FAIL ') + name);
  if (!cond) process.exitCode = 1;
}
assert('shell dark + system -> app/getTheme = dark (matchMedia light ignored)', api.callNativeSync('app/getTheme') === 'dark');
assert('config/getTheme SystemTheme = dark', api.callNativeSync('config/getTheme', 'SystemTheme') === 'dark');
const startDiag = sends.filter(s => s[0] === 'bpc/log').map(s => String(s[1])).join('\n');
assert('startup diag mentions shell=dark', startDiag.indexOf('shell=dark') >= 0);
assert('startup diag reports mq=0 (matchMedia unreliable case)', startDiag.indexOf('mq=0') >= 0);

// 浅色主窗主题（写 localStorage），再切系统浅色 → 应变为 light 并通知主进程
store['bili.theme.MainWindowTheme'] = 'light';
api.callNativeSync('app/getTheme');
assert('main theme light respected', api.callNativeSync('app/getTheme') === 'light');
store['bili.theme.MainWindowTheme'] = 'system';
fs.writeFileSync(sysFile, JSON.stringify({ system: 'light', colorMode: 1 }));
api.callNativeSync('config/getTheme', 'SystemTheme');
if (intervalFn) intervalFn();
assert('system switch to light -> SystemTheme = light', api.callNativeSync('config/getTheme', 'SystemTheme') === 'light');
assert('sent bpc/systemThemeChanged light', sends.some(s => s[0] === 'bpc/systemThemeChanged' && s[1] && s[1].system === 'light'));
assert('html class switched to bili_light', classes.list.indexOf('bili_light') >= 0);
console.log('done');
