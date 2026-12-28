# r70 · 精选页原生 PiP + 鸿蒙窗口行为设置（插件设置“鸿蒙设置”）+ 原生设置页同步

- 时间：2026-12-28 23:2x–23:4x
- 基线：r69 HEAD `548fd7e`；asar 61 补丁 `f767c7fd…`/79,318,466 B；versionName 1.21.2.3129
- 产物：r70 = `1.21.2.3130` / `102103130`；asar 67 补丁 `463f36ea…`/79,336,788 B；扩展 page.js 外部补丁（+5,958 B）；signed HAP 309,190,320 B（`b91a4249…`）/ unsigned 307,566,259 B（`36d7642e…`）；已复制 Download；**未上传 GitCode 发行版（待平板验证）**

## 1. 精选页小窗改 Chromium 原生 PiP

- r69 日志（23:12:11）证实：精选页点 `.right-mini` 走 B 站 `miniSelectedPlayer` → `window/miniMainWindow`，日志 `(WindowController) Mini main window!`（把整窗缩成迷你窗，不是原生 PiP）；同时日志还有 `setBounds in FULL_SCREEN: smaller rect -> recover first` 与 `Failed to recover the window code 801`。
- 修复：新增 preload 前置 `patches/features/2026-12-29-selected-pip`：
  - 主窗 `index.html`、平板普通模式（`html.bpc-pad-ui`）下捕获 click（`__bpcSelectedPip` window capture，最先注册）命中 `.right-mini` → `preventDefault + stopImmediatePropagation`；
  - 取当前精选视频（优先 `.app_container--selected .app_selected--item-active video`，否则可见且在播的 `video`）；已 `document.pictureInPictureElement` 再点 → `exitPictureInPicture()`；否则清 `disablePictureInPicture` 后 `requestPictureInPicture()`（若在全屏先 exitFullscreen）；
  - 非 pad 模式/无视频/不支持 PiP → 不拦截，保持 B 站原小窗。
  - **PiP 期间防暂停**：主窗被系统 hide 时主进程会向主窗发 `window/visibleChange {data:false}`，B 站精选页 `se(()=>n.isWinVisiable)` 会 `ee.value.pause()`。主世界注入 `HTMLMediaElement.prototype.pause` guard：`enterpictureinpicture` 后 8s 内且 `document.pictureInPictureElement===this` 时忽略页面 JS pause（系统 PiP 暂停按钮走原生媒体控制，不受影响）；`leavepictureinpicture` 清零。日志 `[pad-ui] selected mini -> pip` / `selected mini -> pip enter ok` / `selpip pause suppressed (pip)`。

## 2. 鸿蒙设置（扩展插件设置新增第一项）

- 首页右下角设置按钮来自 `extensions/bilibili/page.js`（上游 bilibili-linux 插件/哔哩漫游）的 `gW()` → 按钮 `vW` + “插件设置” Modal `Ya` + Tabs `gp`（`aW()`：漫游设置/B站弹幕/弹弹Play/弹幕设定/播放设定/其它设定）。
- 修改 `extensions/bilibili/page.js`（非 asar，`resources/` 被 .gitignore 忽略 → 用外部文本补丁管理）：
  - 新增 `patches/extensions/2026-12-29-harmony-settings/{old,new}.txt + patch.json` + 通用脚本 `patches/apply_extension_patch.py`；
  - 在 Tabs 最前面插入 `{key:"0",label:"鸿蒙设置",children:<bpcHarmonySettingsPanel/>}`（默认 still 漫游设置 key=1）；
  - 组件 `bpcHarmonySettingsPanel`：两个 Select（`Zi`）——平板普通模式（默认 `single`）/ 自由多窗·电脑模式（默认 `multi`），选项 `single` 单窗口模式 / `multi` 多窗口模式 / `follow` 跟随软件设置；读取 `bpc/harmony-window-mode/get`，修改调用 `bpc/harmony-window-mode/set {pad|free: value}`；监听 `window.biliBridgePc.addListener('bpc/harmony-window-mode-changed')` + 1.5s 轮询兜底；显示当前平台与当前生效模式。

## 3. 窗口行为引擎（壳层 + main/app.js + 原生设置页）

- **平台模式判断复用**：ArkTS `WebAbility` 使用与 pad-top/三键避让/搜索框/pad-ui 同一个 `isPadNormalModel()` → `bpcPadNormal`；新增 `utils/PadModeFile.ets` 写 `.bpc-pad-mode`（ability+application cache/files 4 路径；1=平板普通模式，0=自由多窗/电脑模式）。写入点：`onWindowStageCreate` 平板块（先 `updateWindowPcmodeSwitchStatus` 保证首写正确）→ `syncPadNormalState` → 设置观察器初始 update 后各一次。
- **app.js 引擎**（`patches/fixes/2026-12-29-harmony-window-mode`，注入 `initAppEvents` 现有 back 文件桥 IIFE 末尾）：120ms 轮询 `.bpc-pad-mode`；dataStore 键 `BPC_HARMONY_WM_PAD` / `BPC_HARMONY_WM_FREE`（`single|multi|follow`，默认 pad=single、free=multi）；有效模式 `follow ? generalConfig.windowMode : 覆盖值`；平台变化/设置修改/原生设置修改时调用 `windowHostService.switchMode`（通过 `keepSoftware` 开关控制是否写 `generalConfig.windowMode`）。
  - 新增 IPC（raw `ipcMain.handle`，主窗广播 `bpc/harmony-window-mode-changed`，payload `{data: snapshot}`）：
    - `bpc/harmony-window-mode/get` → `{pad,padNormal,settings:{pad,free},effective,runtimeMode,softwareMode}`；
    - `bpc/harmony-window-mode/set` → 写 pad/free 键并立即 `__wmApply`（切换 runtime，keepSoftware=true 不覆写软件设置）；
    - `bpc/harmony-window-mode/local-set` → 原生设置页用：当前平台 `follow` 时 `switchMode(mode, keepSoftware=false)`（改软件设置）；显式覆盖时把当前平台覆盖键写成 mode 并 `switchMode(mode, keepSoftware=true)`。
  - `windowHostService.switchMode(V,{from,keepSoftware=false})` 新补丁 `2026-12-29-switch-mode-keep-software`：`keepSoftware=true` 时跳过两处 `setGeneralConfig({windowMode})`，保留软件设置语义（`follow` 不被某平台覆盖/平台切换污染）。
  - 轮询兜底：若外部直接改 `configService.windowMode`（旧入口）且当前平台显式覆盖冲突，把覆盖键同步为 cur；避免不一致。
  - 离线 Node 模拟验证：默认/设置覆盖/平台切换/ follow / local-set 多步逻辑通过（keepSoftware 行为符合预期）。
- **B 站原生设置页同步**（asar 内 `render/assets/Settings.b61bdda0.js`）：
  - `2026-12-29-settings-window-mode-sync`：`WindowModeSettings` 新增 `__bpcEff`，`D` computed 优先取生效模式；`callNative("bpc/harmony-window-mode/get")` 初始化 + `useIpcListener("bpc/harmony-window-mode-changed")` 实时更新（鸿蒙设置/平台切换后原生设置页下拉同步）；
  - `2026-12-29-settings-window-mode-set`：`P` 的 `await setWindowMode(s.mode)` 改成 `await callNative("bpc/harmony-window-mode/local-set",{mode:s.mode})`，按上面的 follow/覆盖语义切换。
- **防意外弹窗**（`2026-12-29-restore-info-visible-guard`）：`switchMode.collectRestoreInfo` 多窗口分支 `P(liveRoomWindow)`/`P(universalWindow)` 补 `&& !utilsService.isWindowHide(...)`（原来只判断对象存在，隐藏的直播/内置浏览器窗口会在切模式时被 reopened/show；playerWindow 原本已有 `!isWindowHide`）；`reopenSurfaces` 多窗口无恢复项时的 `createOrFocusPlayerWindow()` 是 `show:false` 预热窗，不会显示。

## 4. 修改文件/补丁

- 壳层：`web_engine/src/main/ets/utils/PadModeFile.ets`（新增）、`web_engine/src/main/ets/ability/WebAbility.ets`
- asar 新补丁（6）：`2026-12-29-selected-pip`（preload prepend）、`2026-12-29-harmony-window-mode`、`2026-12-29-switch-mode-keep-software`、`2026-12-29-restore-info-visible-guard`、`2026-12-29-settings-window-mode-sync`、`2026-12-29-settings-window-mode-set`
- 扩展外部补丁（1）：`patches/extensions/2026-12-29-harmony-settings` + `patches/apply_extension_patch.py`
- manifest：补丁 61→67；`extension_patches`；result size/md5/sha256；files_changed（app.js/preload/Settings）；runtime_companions.extensions 大小
- `AppScope/app.json5`：1.21.2.3130 / 102103130
- 文档：本 session、STATUS/TASKS/LOGBOOK/DECISIONS/README/HANDOVER-2026-12-27、Download 构建说明

## 5. 待主人平板验证

1. 精选页 → 右上角小窗 → 原生 PiP 小窗（不缩整窗），小窗视频继续播放；放大/返回后精选页正常。日志 `[pad-ui] selected mini -> pip` / `selected mini -> pip enter ok` / `selpip pause suppressed (pip)`；不应有 `Mini main window!`。
2. 首页右下角设置 → 插件设置第一项“鸿蒙设置” → 两组下拉默认 普通=单窗口、自由多窗/电脑=多窗口；切换选项立即生效（已开播放/直播按新模式迁移）。
3. 平台切换：普通模式设为多窗口 → 切自由多窗（或反向）→ 无需重启立即按平台设置生效；日志 `[harmony-wm] pad mode=…`、`switchMode … keepSoftware=1`。
4. 跟随软件设置：设为跟随 → 原生设置页改“窗口模式” → 立即跟随；原生设置页显示当前生效模式并与鸿蒙设置联动。
5. 只开主页时切换单/多窗口 → 不弹出播放窗/直播窗。
6. 回归 r69 四项 + r65–r68 其它项。
