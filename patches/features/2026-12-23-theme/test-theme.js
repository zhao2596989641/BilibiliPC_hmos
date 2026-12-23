const fs = require('fs');
const os = require('os');
const vm = require('vm');
const testHome = process.env.BPC_THEME_TEST_HOME || '/tmp/bpc-theme-test-home';
fs.mkdirSync(testHome, { recursive: true });
process.env.HOME = testHome;
const snippet = fs.readFileSync('patches/features/2026-12-23-theme/theme-snippet.js', 'utf8');
// 每次从干净状态开始：测试专用 HOME 下删除上一轮持久化文件，绝不碰真实 HOME。
try { fs.unlinkSync(testHome + '/.bilibili-electron-theme.json'); } catch (eClean) {}
const exposed = {};
const ipcHandlers = {};
const logs = [];
const electron = {
  contextBridge: { exposeInMainWorld: function (name, api) { exposed[name] = api; } },
  ipcRenderer: {
    on: function (ch, cb) { ipcHandlers[ch] = cb; },
    send: function (ch, msg) { logs.push(ch + ': ' + msg); }
  }
};
const classes = { list: [], add: function (c) { this.list.push(c); }, remove: function (c) { this.list = this.list.filter(x => x !== c); } };
const store = {};
const fakeWin = {
  location: { pathname: '/index.html' },
  localStorage: { getItem: k => (k in store ? store[k] : null), setItem: (k, v) => { store[k] = v; } },
  matchMedia: function (q) { return { matches: q.indexOf('dark') >= 0 }; }
};
const sandbox = {
  require: function (n) { return n === 'electron' ? electron : require(n); },
  window: fakeWin,
  document: { documentElement: { classList: classes } },
  location: fakeWin.location,
  console: console,
  setTimeout: setTimeout,
  Date: Date,
  Object: Object,
  String: String,
  JSON: JSON
};
vm.createContext(sandbox);
vm.runInContext(snippet, sandbox);

// 模拟 upstream preload 的 hook（在主题片段之后执行）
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

// 模拟主进程 store：MainWindowTheme=system，SystemTheme 故意返回 light（模拟 nativeTheme 未同步）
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
console.log('system/isWin =', api.callNativeSync('system/isWin'));
console.log('SystemTheme (override matchMedia dark) =', api.callNativeSync('config/getTheme', 'SystemTheme'));
console.log('app/getTheme (main, system->dark) =', api.callNativeSync('app/getTheme'));
console.log('app/getTheme (main key) =', api.callNativeSync('app/getTheme', 'MainWindowTheme'));
console.log('app/getTheme (player followMain->dark) =', api.callNativeSync('app/getTheme', 'PlayerWindowTheme'));
console.log('config/getTheme MainWindowTheme (fallback origin) =', api.callNativeSync('config/getTheme', 'MainWindowTheme'));
// 切浅色：应持久化并在主窗立即上色
api.callNative('config/setTheme', 'MainWindowTheme', 'light');
setTimeout(function () {
  console.log('after setTheme light -> classes =', classes.list.join(','));
  console.log('app/getTheme now =', api.callNativeSync('app/getTheme'));
  console.log('theme file exists =', fs.existsSync(testHome + '/.bilibili-electron-theme.json'), fs.existsSync(testHome + '/.bilibili-electron-theme.json') ? fs.readFileSync(testHome + '/.bilibili-electron-theme.json','utf8') : '');
  console.log('logs:'); logs.forEach(l => console.log('  ' + l));
}, 50);
