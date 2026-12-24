# feat(sendkey v1) — `window/sendKey` + `bpc/windowId` IPC（播控上一集/下一集 + 窗口标识，2026-12-23）

## 背景

P2-1 的 preload 媒体桥（`patches/features/2026-12-23-media-bridge/`）执行系统播控中心的 `next` / `prev`
命令时，需要让 B 站播放器"上一集/下一集"。页面里合成的 `KeyboardEvent` 不被播放器接受，而主进程
`webContents.sendInputEvent` 注入的按键与物理按压等价（旧壳实测结论；旧仓 `index.js` 里就是同一个
`window/sendKey` handler）。

当前新工程的 `index.js`（上游 v1.21.2-1 + P2-0 `is-ohos`）里**没有**任何 `window/sendKey` handler
（`grep -c sendKey` 在 `index.js` / `main/app.js` / `bili-preload.js` 均为 0），因此需要补上。

## 改动（`index.js`，追加 1 个 IPC handler）

在 `index.js` 末尾追加（`new.txt`，602 B；前置注释 + 一行 handler）：

```js
require("electron").ipcMain.handle('window/sendKey',(r,e)=>{try{const wc=r.sender;const k=(e&&e.key)||'[';try{wc.focus()}catch(_e0){}wc.sendInputEvent({type:'keyDown',keyCode:k});wc.sendInputEvent({type:'char',keyCode:k});wc.sendInputEvent({type:'keyUp',keyCode:k});}catch(_e1){}return 'ok'})
```

- `r.sender` 是调用方 webContents；`{key: ']'}` = 下一集，`{key: '['}` = 上一集；缺省回退 `'['`。
- 只对 `r.sender` 发送按键（不跨窗口注入），`focus()` 失败/注入失败都 try/catch，统一返回 `'ok'`。
- 与旧仓 `index.js` 里的同名 handler 逻辑一致（旧实现用 `electron.ipcMain`，本补丁按任务给定写法用
  `require("electron")`，自包含）。

## 产出（本目录）

| 文件 | 大小 | 作用 |
|---|---|---|
| `new.txt` | 8,250 B（2026-12-24 第八轮：新增 backgroundThrottling + quit-by-close-main） | 追加到 `index.js` 末尾的文本：`window/sendKey` + `bpc/windowId`（返回 `{eid, wid}`）+ `bpc/log`（渲染层诊断日志 → `electron-log`，hilog 可见）+ `bpc/systemTheme`（sendSync 返回 `nativeTheme.shouldUseDarkColors ? 'dark':'light'`，preload 兜底）+ `bpc/systemThemeChanged`（send：更新 `nativeTheme.themeSource` / `global.biliApp.configService.isSystemDarkTheme` 并 `eventsService.emitAppThemeChange('SystemTheme')` 广播 `config/themeChange`）+ **main-system-theme v4**：index.js 末尾（`main/app.js` 已 require、`bootstrapBiliApp` 前）读 `.bpc-system-theme.json` 把 `nativeTheme.themeSource` 设为 dark/light（治开屏白闪）+ **backgroundThrottling**：`app.on('browser-window-created')` → `webContents.setBackgroundThrottling(false)`（治预创建播放窗页面 24s 才初始化）+ **quit-by-close-main**：轮询 `global.mainWindow` 并 `prependListener('close')`，读 `storeService.getIsQuitByCloseMain()` 为真则 `app.quit()` |
| `patch.json` | 218 B | `{"mode":"append","inner":"index.js","new":"new.txt",...}` |
| `README.md` | 本文件 | 说明与验证记录 |

（`apply_patch.py` 的 append 模式由 `patches/features/2026-12-23-media-bridge/` 同一任务扩展；本补丁无 `old.txt`。）

## 应用

```bash
python3 patches/apply_patch.py patches/features/2026-12-23-sendkey
```

- 幂等：`new` 已出现在 `index.js` 内则输出 `already applied` 并 exit 0。
- 备份生成在 asar 同目录：**必须立即移出 resfile**（否则会被打进 HAP）。
- 本任务未修改仓库 `app.asar`；验证在 `/tmp` 副本上进行。

## 验证记录（2026-12-23，`/tmp` 副本，仓库 asar 未动；随后主对话已应用并构建，见 `docs/sessions/2026-12-23-p2-1-avsession.md` §五）

> 第七轮（2026-12-23 22:4x，主人第三轮反馈后）：`new.txt` 开头新增 `main-system-theme v4`——主进程在 `bootstrapBiliApp` 之前读壳层 `.bpc-system-theme.json`，把 `nativeTheme.themeSource` 设为 `dark/light`，让上游 `ConfigService.isSystemDarkTheme` 初始值正确（治主窗背景白色白闪）；`bpc/systemThemeChanged` 同时更新 `themeSource`。`new.txt` 2,995 → 5,656 B。详见 `docs/sessions/2026-12-23-p2-4-theme-splash.md` §10.2。
>
> 第六轮（2026-12-23 20:5x，主人 P2-4 第一轮反馈后）：`bpc/log` 改用 `electron-log` 输出（普通 console.log 在 OHOS hilog 里看不到）；新增 `bpc/systemTheme`（sync，nativeTheme 兜底）与 `bpc/systemThemeChanged`（主进程更新 `isSystemDarkTheme` 并广播 `config/themeChange`，让 Vue `appInfoStore` 重读 `SystemTheme`）。`new.txt` 1,889 → 2,995 B。详见 `docs/sessions/2026-12-23-p2-4-theme-splash.md` §8。
>
> 第四轮（2026-12-23 18:0x）：`new.txt` 末尾追加 `bpc/log` IPC（`ipcMain.on('bpc/log', ...)` → `console.log('[bpc-renderer] ' + msg)`），供 preload 主题桥把 `app/getTheme` 解析、setTheme 持久化/上色等诊断写入 hilog（关键字 `[bpc-renderer] [theme]`）。`bpc/windowId`（v3）未变。
>
> 第三轮（v3，2026-12-23 17:1x）：**`bpc/windowId` 从"只返回 Electron `win.id`"改为返回 `{eid, wid}`**。第二轮把 `win.id`（弱引用表 id，播放窗=2）当作 ArkTS 窗口键（`browserN`，播放窗=4）使用，导致 `activateWindow(2)/restore(2)` 找不到窗口、`onWindowHidden(4)` 对不上；`wid` 改取 OHOS `BrowserWindow.getWindowId()`（系统窗口 id，播放窗=611），由 `MediaSessionAdapter.resolveWindowKey()` 用 `AbilityManager.getWindowIdByOriginWindow` 映射回 `browser4`。相关代码注释与 `new.txt` 大小已更新；第三轮 asar md5 `7b0290b5c146ab3d23af83460bca3118` / HAP 310,160,668 B，详见 session §十。

- `node --check`：`new.txt` 复制为 `.js` 后通过（Node 对 `.txt` 扩展名不识别）。
- `/tmp` 拼接：`index.js` 3,134,394 + 602 = 3,134,996 B → `node --check` OK。
- asar 副本（`/tmp/app.final.asar`，先应用 media-bridge 再应用本补丁）：
  - 第一次 `applied index.js`，第二次 `already applied (index.js)`；
  - 最终 79,098,737 B / md5 `7d309a3d4f4a8559a5091e39ab2d9bb2` /
    sha256 `2cd76194caf27e941d61906dbe8f61887b5004a2c417b1823b7743521981b540`；
  - 全量核对仅 `index.js` 与 `main/assets/bili-preload.js` 变化，其余 7,840 个文件逐字节一致；
    `index.js == 原文 + new.txt` 且只出现 1 次；`integrity` 通过、offset 连续；抽出后 `node --check` OK。
- 功能冒烟（`/tmp/smoke-bridge.js`）：媒体桥 `next` 调用 `ipcRenderer.invoke('window/sendKey', {key:']'})` 命中、
  `prev` 在 invoke 拒绝时回退点击按钮（mock 环境）。真机 `sendInputEvent` 注入需主人验收。

## 风险 / 注意事项

- 若未来上游/其他补丁已注册 `window/sendKey`，`ipcMain.handle` 会抛
  `Attempted to register a second handler for 'window/sendKey'`（发生在主进程加载 `index.js` 时）。
  当前 asar 无同名 handler；升级上游后需先确认再应用（必要时改 `removeHandler`/去重）。
- `webContents.sendInputEvent` 依赖 CPF Electron 对 OHOS 的支持；旧壳曾用同一 API 验证过 `[` / `]` 切集，
  但当前 CPF v40 仍需真机确认（尤其小窗/后台/失焦状态下的播控切集）。
- 本补丁只注册通道，不做调用方鉴权；任何渲染进程都能调它向**自身** webContents 发按键，影响面限于自身窗口。
- `index.js` 是 3.1 MB 的混淆 bundle，末尾是 `//# sourceMappingURL=...` 行注释；`new.txt` 以换行开头，
  不会把代码拼到注释行上（已用拼接 + `node --check` 验证）。

> 第八轮（2026-12-24 12:5x）：新增 `browser-window-created` 钩子，对所有窗口关闭后台节流并打 `[bpc-main] backgroundThrottling=false window=<id>`；针对首次播放窗预热 24.4s 空档（隐藏 renderer 被节流）。详见 `docs/sessions/2026-12-24-p2-4bcd-tray.md` §1.2。

> 第八轮补（2026-12-24 13:0x）：新增 quit-by-close-main（主窗关闭即退出设置），日志 `quit-by-close-main: quitting app`。
