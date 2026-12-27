# 2026-12-27 · r50 系统返回真正「返回上一级」（--bpc-back → webContents 历史后退）

> 基线：r49 `d48787f`（1.21.2.3109 / 102103109；signed 309,035,161 B；asar 25a25448… / 38 补丁）。
> 主人 20:58：导出平板日志（`/tmp/pad-hilog.txt` 11.5 MB）——「不行，还是会返回到桌面，不过全屏的问题解决了」。

## 1. 日志证据（平板 r49）

- 20:57:10.738 `Ace: OnBackPressed called` → .740 `AceRouter: router user onBackPress return true` → .740 `router consumed backpressed event` → .741 Chromium `SetWindowState from: 3, to: 2` → .741 `WindowSceneSessionImpl: Minimize: id: 1099` → `WMSPc OnMinimize …` → 回桌面。共 6 次（10.74 / 21.53 / 24.11 / 28.04 / 30.27 / 34.87），**全部 Minimize**；`[back] WebAbility.onBackPressed` 没出现（页面层 onBackPress 已消费，UIAbility 层没被调到）。
- 当时页面：`index.html#/page/home/recommends`、`#/page/dynamic`、`#/page/settings`（hash 路由，历史栈有；也有 player.html 播放窗）。所以不是「没历史」。

## 2. 根因（Chromium OHOS 源码）

- `ui/ozone/platform/ohos/host/ohos_toplevel_window.cc`：
  `void OhosToplevelWindow::OnBackToLastPage() { if (!delegate()->OnBackToLastPage()) { Minimize(); } }`
- `ui/views/widget/desktop_aura/desktop_window_tree_host_platform.cc`：
  `bool DesktopWindowTreeHostPlatform::OnBackToLastPage() { return GetWidget()->ExecuteCommand(IDC_BACK); }`
- Electron 不处理 `IDC_BACK` → 返回 false → **直接 Minimize()**。→ `nativeContext.OnBackToLastPage` 这条 CPF 模板路在 Electron 里必然回桌面。

## 3. 修法（r50）

- ArkTS：
  - `electron/src/main/ets/pages/Index.ets`、`NodeHandleWindow.ets` 的 `onBackPress()`：不再调 `nativeContext.OnBackToLastPage`；改
    `nativeContext.ExecuteCommand(CommandType.kSecondInstance, { user_data: JSON.stringify({ argv: ['electron', '--bpc-back'], workingDirectory: '' }) })`；return true。
  - `WebAbility.onBackPressed()`（兜底）同改。
- asar 新补丁 `patches/fixes/2026-12-27-back-to-last-page`（replace `main/app.js`）：`app.on('second-instance')` 处理器接 argv：
  若含 `--bpc-back` → 取 `BrowserWindow.getFocusedWindow()` 的 `webContents`：`navigationHistory.canGoBack()` 为真则 `navigationHistory.goBack()` 并 return（否则落到原逻辑=聚焦主窗，不再 Minimize）。
- asar：md5 `dffc213e730cd5b7be18a99be5daf806` / sha256 `160ae645…` / **79,208,418 B**（39 补丁）；app.js 971,311→971,931 B；manifest 更新；`verify_asar.py` PASS。
- 版本 `1.21.2.3110` / `102103110`（r50）。
- 构建：release → BUILD SUCCESSFUL 54.7 s。
  - **signed HAP 309,034,153 B / sha256 `b7c9215e4da29036441f0555a6f25acc0691b5abedbccdfa1b02707cf0a7603e`**
  - **unsigned HAP 307,403,548 B / sha256 `b48dbbdfd2665120694ca16484193d741012dd79a2756e33557ec0917059e16d`**
  - HAP 内 asar md5 dffc213e… 一致；asar/abc 都含 `--bpc-back`。
  - 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3110-{signed,unsigned}.hap` + 构建说明 r50 段。
- 验证关键字：hilog `[back] WebAbility.onBackPressed`（若走能力层）；Electron 侧看 `Second instance!`（我们返回前会 goBack 直接 return，不打了）。
- 待主人平板验：设置页/动态页/首页 按返回 → 应回上一页（hash 历史后退）；首页根按返回 → 现状=聚焦主窗（不动）；要不要改成最小化/回桌面等主人定。
