# 2026-12-27 · r51 系统返回改「文件桥」：.bpc-back-req → app.js 轮询 → webContents 历史后退

> 基线：r50 `623b238`（1.21.2.3110 / 102103110；signed 309,034,153 B；asar dffc213e… / 79,208,418 B / 39 补丁）。
> 主人 21:20：导出平板日志（`/tmp/pad-hilog.txt` 12.6 MB，r50 上测）——「系统返回没用了：没反应，不返回上一级也不返回桌面」。

## 1. 日志证据（r50）

- 每次返回：`Ace: OnBackPressed called` → `AceRouter: router user onBackPress return true` → `router consumed backpressed event` → **不再 Minimize**（r49 的 OnBackToLastPage 已去掉 ✅）；
- 我们 r50 的 `ExecuteCommand(kSecondInstance, argv --bpc-back)` 确实执行了：
  `BrowserAdapter::ExecuteCommand param: type = 8` → Chromium `ProcessSingleton::NotifyCurrentProcess: no single instance lock holder, second-instance dropped` → `execute_command_singleton.cc:50] kSecondInstance: restored existing window after OHOS relaunch` → **app.js 的 second-instance 事件没触发**（无 "Second instance!" 日志、无 `--bpc-back`）。→ 所以「没反应」。
- 根因：CPF 的 `execute_command_singleton` 对 kSecondInstance 只做「restore existing window」（OHOS relaunch 场景），**不会把 argv 传给 Electron 的 second-instance**。r50 的 `--bpc-back`/app.js argv 分支走不到。

## 2. 修法（r51：文件桥）

- **ArkTS**：`electron/src/main/ets/pages/Index.ets`、`NodeHandleWindow.ets` 的 `onBackPress()` 与 `WebAbility.onBackPressed()`：写标记文件
  `/data/storage/el2/base/cache/.bpc-back-req`（同时写 files/ 一份）；`return true`。
- **asar 新补丁 `patches/fixes/2026-12-27-back-file-bridge`**（replace `main/app.js`）：在 second-instance 注册处前插入 IIFE：
  `setInterval(80ms)` 用 `process.getBuiltinModule("fs")` 检查两个路径；存在 `.bpc-back-req` → `unlinkSync` → `F["BrowserWindow"].getFocusedWindow()` 的 `webContents`：
  `navigationHistory.canGoBack()` → `goBack()`（否则退回旧版 `webContents.canGoBack/goBack`）。
- asar：md5 `2892047b818f856a2f79eed59a57d0e8` / sha256 `d07129c3…` / **79,209,397 B**（40 补丁）；app.js 972,910 B；manifest 更新；`verify_asar.py` PASS；备份 `/tmp/bpc-backups/app.asar.bak-dffc213e`。
- 版本 `1.21.2.3111` / `102103111`（r51）；构建 release：BUILD SUCCESSFUL 44.0 s。
  - **signed HAP 309,032,728 B / sha256 `3cdac7388407252b0aa55644faeb03c294012ea2786613261f099f9177d0ce5a`**
  - **unsigned HAP 307,404,971 B / sha256 `0c265e4140878e1fd20740c366f3d0823cba9f1d0d335e3d06cebb5921d44abd`**
  - HAP 内 asar md5 2892047b… 一致；asar/abc 含 `.bpc-back-req`。
  - 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3111-{signed,unsigned}.hap` + 构建说明 r51 段。
- 待主人平板验：返回 → 上一页；若仍无反应：查 hilog 是否有 `[back] WebAbility.onBackPressed`（能力层）或页面层 onBackPress，以及沙箱里可否创建该文件（preload/autostart 已证明 cache 路径可读写）；app.js 轮询用 `process.getBuiltinModule` 是否可用（Electron 40 / Node 22+ 应可）。
