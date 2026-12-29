# feat(theme-system v3) — 主题跟随系统 / 首帧深色 / 持久化（preload 前置，2026-12-23）

## 背景（P2-4 优先项：跟随系统主题 + 深色开屏）

新壳 v40 + 上游 `bilibili-linux` v1.21.2-1 下，主题链路有几处问题：

1. **首帧恒浅色**：`index.js` 里 `app/getTheme` 硬编码返回 `"bili_light"`；`render/index.html` 的
   内联脚本 `"dark" === callNativeSync("app/getTheme")` 永远为假 → 主窗首帧没有 `bili_dark`。
   `player.html` 用 `"light" === winTheme ? bili_light : bili_dark`，同样被硬编码带偏。
2. **「跟随系统」断链（2026-12-23 主人第一轮反馈）**：OHOS Electron 的 `prefers-color-scheme`
   （matchMedia）与 Electron `nativeTheme.shouldUseDarkColors` 在本机都不可靠（系统深色时仍给出 light；
   上游 `appInfoStore` 的 `SystemTheme` 来自后者）。系统真实色是壳层 `UIAbilityContext.config.colorMode`。
3. **持久化**：上游用 electron-store（加密）保存 `MainWindowTheme` / `PlayerWindowTheme`；旧壳在
   鸿蒙上实测不落盘（重启回默认 light/dark）。本地持久化仍是保险。

## 做法（`theme-snippet.js`，19,561 B，prepend 到 preload 最前）

用 `apply_patch.py` 的 `"mode": "prepend"`，在 `main/assets/bili-preload.js` **最前面** 注入一个
IIFE，包装 `electron.contextBridge.exposeInMainWorld`（在 upstream 的 `biliBridgePc` hook 之后生效，
最终调用链：本片段 → upstream isWin hook → 原生 `ipcRenderer.sendSync`）：

- **系统深浅色权威来源 = 壳层落盘文件**：`WebAbility` / `WebAbilityStage` 把 `config.colorMode`
  写到 `<app cacheDir>/filesDir/.bpc-system-theme.json`（`SystemThemeFile.ets`，四个候选路径）。
  preload 用 Node `fs` 同步读取（homedir / tmpdir / `$HOME` / `/data/storage/el2/base/{cache,files}`），
  **400ms 节流**；缺失时依次回退：主进程 `bpc/systemTheme`（nativeTheme）→ `matchMedia` → light。
- **`app/getTheme`**（`index.html` / `player.html` 首帧内联脚本调用）：
  - 无 key / `MainWindowTheme` → 解析主窗主题（`dark` / `light`）；
  - `PlayerWindowTheme` → 解析播放窗主题（`followMain` → 主窗实际主题）；
  - 解析优先级：`localStorage['bili.theme.*']` > 明文文件 `.bilibili-electron-theme.json` > 主进程
    `config/getTheme`；`system` 用上述壳层系统色。
- **`config/getTheme`**：
  - `SystemTheme` → 壳层系统色（不用 matchMedia）；
  - `MainWindowTheme` / `PlayerWindowTheme` → 本地优先，否则透传主进程 store。
- **`config/setTheme`**（invoke）：先写 localStorage + 明文 JSON 文件（写盘前重读，避免预热播放窗旧快照覆盖），
  主进程调用完成/失败都在本窗口重新上色（主窗改主窗、播放窗改播放窗）。
- **`ipcRenderer.on('config/themeChange')`**：其它窗口改主题或系统主题变化时重新解析并切换
  `html.bili_dark/bili_light`（与 Vue 自身 `watch(appTheme)` 的 `OT()` 并行，幂等）。
- **系统色运行时变化**：preload 每 1s 轮询壳层主题文件；值变化 → 重新上色 → `ipc.send('bpc/systemThemeChanged', {system})`
  → 主进程更新 `global.biliApp.configService.isSystemDarkTheme` 并 `eventsService.emitAppThemeChange('SystemTheme')`
  → 广播 `config/themeChange`，Vue `appInfoStore` 清缓存重读 `SystemTheme`，整页跟随。另有 matchMedia change 兜底。
- **诊断**：`bpc/log`（主进程 electron-log → hilog，`[bpc-renderer] [theme] ...`）；最前面先发 `[theme] preload start` 用于慢启动计时对账（配合 media-bridge 的 `[media-bridge] preload end`）；暴露 `window.__bpcThemeState()`（主窗/播放窗生效主题）供 media-bridge 上报 `theme-decor` 给三键配色；注入 `<style id="bpc-hide-web-splash">#bili-splash{display:none!important}</style>` 隐藏网页开屏大 logo +
  `GET http://127.0.0.1:23333/probe?theme=...`（ArkTS `MediaSession --> probe: theme=...`，最可靠）。
  startup 诊断包含 `win/appGet/shell/file/mq/rawSys/lsMain/fileMain/lsPlayer/filePlayer`。

## 配套壳层修复（同轮，不在本补丁内）

- `web_engine/src/main/ets/utils/SystemThemeFile.ets`（新）：按 `Context` 把 `colorMode` 映射为
  dark/light 写 `cacheDir`/`filesDir`/app 级 cacheDir/filesDir 的 `.bpc-system-theme.json`；未知值不覆盖。
- `web_engine/src/main/ets/ability/WebAbility.ets`：`syncStartupSystemTheme`（onCreate / onWindowStageCreate）
  与 `onConfigurationUpdate` 调 `SystemThemeFile.writeByMode`；同步 `AppStorage.systemColorMode`、
  `NativeThemeAdapter.setSystemNativeTheme`；`startupBackgroundColor()`、`initialBackgroundColor`、
  `setWindowBackgroundColor`（首帧底色）。
- `web_engine/src/main/ets/application/WebAbilityStage.ets`：`onCreate`（`runTaskAsync` 之前）与
  `onConfigurationUpdate` 落盘系统主题（Electron 启动前就绪，preload 首帧可读）。
- `web_engine/src/main/ets/adapter/NativeThemeAdapter.ets`：`DARK_BACKGROUND_COLOR` → `#FF17181A`。
- `web_engine/src/main/ets/adapter/AppWindowAdapter.ets`：`StartOptions.hideStartWindow: true`
  （2026-12-23 主人第二轮反馈：视频页启动有系统启动页 logo → 动态窗口隐藏启动页；主窗冷启动的
  startWindow 来自启动器，不受影响）。
- `electron/src/main/ets/pages/NodeHandleWindow.ets`：读取 `initialBackgroundColor` 作为首帧底色。
- `electron/src/main/resources/dark/element/color.json`：`start_window_background = #17181A`（系统深色）；
  `electron/src/main/resources/base/profile/start_window.json`（B 站 logo、`FOLLOW_SYSTEM`）；
  `electron/src/main/module.json5` 三个能力加 `"startWindow": "$profile:start_window"`。

## 主进程 IPC（`patches/features/2026-12-23-sendkey/new.txt` 追加段）

- `bpc/log`：渲染层诊断 → `electron-log`（hilog 可见）。
- `bpc/systemTheme`（sendSync）：`nativeTheme.shouldUseDarkColors ? 'dark' : 'light'`（兜底）。
- `bpc/systemThemeChanged`（send）：更新 `configService.isSystemDarkTheme` +
  `eventsService.emitAppThemeChange('SystemTheme')`。

## 应用与验证

```bash
python3 patches/apply_patch.py patches/features/2026-12-23-media-bridge
python3 patches/apply_patch.py patches/features/2026-12-23-sendkey
python3 patches/apply_patch.py patches/features/2026-12-23-theme
```

- 顺序：media-bridge 与 sendkey 是 append，theme 是 prepend，互不影响；最终 preload = theme + upstream + media-bridge。
- Node 逻辑冒烟（从仓库根运行）：
  - `node patches/features/2026-12-23-theme/test-theme.js`：matchMedia 兜底路径、`setTheme` 持久化；
  - `node patches/features/2026-12-23-theme/test-theme-shell.js`：壳层文件优先于 matchMedia（system=dark 时
    `app/getTheme`/`config/getTheme` 返回 dark）；文件切 light 后重新上色并发送 `bpc/systemThemeChanged`。
  两个测试都把 HOME 重定向到 `/tmp` 下独立目录，不碰真实配置。
- 备份：`apply_patch.py` 默认把 `<asar>.bak-*` 写到 `/tmp/bpc-backups/`（`BPC_BACKUP_DIR` 可改），不再落在 resfile；临时文件默认项目根 `.bpc-tmp/`（与 asar 同文件系统，`BPC_TMP_DIR` 可改）。

> 第九轮（2026-12-24 19:0x）：新增 `hide-web-splash` CSS 注入——preload 最早期把上游 `render/index.html` 的 `#bili-splash`（400px SVG 粉色大 logo）display:none，元素仍在 DOM（MutationObserver 移除信号不受影响）；解决启动末尾闪网页大 logo。
