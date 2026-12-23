# feat(theme-system v2) — 主题跟随系统 / 首帧深色 / 持久化（preload 前置，2026-12-23）

## 背景（P2-4 优先项：跟随系统主题 + 深色开屏）

新壳 v40 + 上游 `bilibili-linux` v1.21.2-1 下，主题链路有三处问题：

1. **首帧恒浅色**：`index.js` 里 `app/getTheme` 硬编码返回 `"bili_light"`；`render/index.html` 的
   内联脚本 `"dark" === callNativeSync("app/getTheme")` 永远为假 → 主窗首帧没有 `bili_dark`。
   `player.html` 用 `"light" === winTheme ? bili_light : bili_dark`，同样被硬编码带偏。
2. **「跟随系统」可能断链**：上游 `appInfoStore` 的 `SystemTheme` 来自主进程
   `configService.isSystemDarkTheme`（Electron `nativeTheme.shouldUseDarkColors`）；若壳层未在启动时把
   OHOS 系统 colorMode 同步给 nativeTheme，`system` 会永远解析成 light。
3. **持久化**：上游用 electron-store（加密）保存 `MainWindowTheme` / `PlayerWindowTheme`；旧壳在
   鸿蒙上实测不落盘（重启回默认 light/dark）。本地持久化仍是保险。

## 做法（`theme-snippet.js`，11,356 B，prepend 到 preload 最前）

用 `apply_patch.py` 新增的 `"mode": "prepend"`，在 `main/assets/bili-preload.js` **最前面** 注入一个
IIFE，包装 `electron.contextBridge.exposeInMainWorld`（在 upstream 的 `biliBridgePc` hook 之后生效，
最终调用链：本片段 → upstream isWin hook → 原生 `ipcRenderer.sendSync`）：

- **`app/getTheme`**（`index.html` / `player.html` 首帧内联脚本调用）：
  - 无 key / `MainWindowTheme` → 解析主窗主题（`dark` / `light`）；
  - `PlayerWindowTheme` → 解析播放窗主题（`followMain` → 主窗实际主题）；
  - 解析优先级：`localStorage['bili.theme.*']` > 明文文件 `.bilibili-electron-theme.json`（`os.homedir()` / `os.tmpdir()`）> 主进程 `config/getTheme`；`system` 用 `matchMedia('(prefers-color-scheme: dark)')` 判定。
- **`config/getTheme`**：
  - `SystemTheme` → `matchMedia`（绕开可能未同步的 `nativeTheme`）；
  - `MainWindowTheme` / `PlayerWindowTheme` → 本地优先，否则透传主进程 store。
- **`config/setTheme`**（invoke）：先写 localStorage + 明文 JSON 文件（写盘前重读，避免预热播放窗旧快照覆盖），
  主进程调用完成/失败都在本窗口重新上色（主窗改主窗、播放窗改播放窗）。
- **`ipcRenderer.on('config/themeChange')`**：其它窗口改主题或系统主题变化时重新解析并切换
  `html.bili_dark/bili_light`（与 Vue 自身 `watch(appTheme)` 的 `OT()` 并行，幂等）。
- **诊断日志**：通过新 IPC `bpc/log`（`patches/features/2026-12-23-sendkey/` 的 `new.txt`）把
  `[theme] startup/setTheme/applied/persisted` 输出到主进程 hilog（关键字 `[bpc-renderer] [theme]`）。

## 配套壳层修复（同轮，不在本补丁内）

- `web_engine/src/main/ets/ability/WebAbility.ets`：`onCreate` / `onWindowStageCreate` 把系统
  `colorMode` 同步给 `NativeThemeAdapter.setSystemNativeTheme`（Electron nativeTheme），并写入
  `AppStorage.systemColorMode`；`onConfigurationUpdate` 同步更新。`startupBackgroundColor()` 由
  `useDarkMode` + 系统 colorMode 决定；`para` 新增 `initialBackgroundColor`；`setWindowBackgroundColor`
  在拿到主窗后立即设置。
- `electron/src/main/ets/pages/NodeHandleWindow.ets`：读取 `initialBackgroundColor` 作为首帧底色。
- `electron/src/main/resources/dark/element/color.json`：`start_window_background = #17181A`（系统深色）；
  `electron/src/main/resources/base/profile/start_window.json`（B 站 logo、`FOLLOW_SYSTEM`、底色引用该资源）；
  `electron/src/main/module.json5` 三个能力加 `"startWindow": "$profile:start_window"`。

## 应用与验证

```bash
python3 patches/apply_patch.py patches/features/2026-12-23-media-bridge
python3 patches/apply_patch.py patches/features/2026-12-23-sendkey
python3 patches/apply_patch.py patches/features/2026-12-23-theme
```

- 顺序：media-bridge 与 sendkey 是 append，theme 是 prepend，互不影响；最终 preload = theme + upstream + media-bridge。
- Node 逻辑冒烟：`patches/features/2026-12-23-theme/test-theme.js`（mock contextBridge/ipc/matchMedia/localStorage；从仓库根运行 `node patches/features/2026-12-23-theme/test-theme.js`（测试把 HOME 重定向到 `/tmp/bpc-theme-test-home`，不碰真实配置））验证
  - 系统深色 + `MainWindowTheme=system` 且主进程 `SystemTheme` 故意返回 light 时，`app/getTheme` 解析为 `dark`；
  - `PlayerWindowTheme=followMain` 跟随主窗；`config/setTheme light` 写 localStorage + 文件并在当前窗切 `bili_light`。
- 备份：每次 apply_patch 生成 `<asar>.bak-*` 在 resfile 同目录，**必须立即移到 /tmp/bpc-backups/**。
