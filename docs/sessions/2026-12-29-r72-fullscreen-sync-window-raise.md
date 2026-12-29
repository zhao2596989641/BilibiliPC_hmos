# r72 · 全屏/窗口状态同步（后台返回/三键还原）+ 跨窗口打开内容自动置前

- 时间：2026-12-29 18:0x–18:4x
- 基线：r71 HEAD `161e9f5`；asar 68 补丁 `6df26aeb…`/79,340,179 B；versionName 1.21.2.3131
- 日志：`logs/export-20261229-150406/`（15:01–15:04，流式抓取 17,039 行；hilog 仅 W/E 级，Electron/WebEngine info 未入包）
- 产物：r72 = `1.21.2.3132` / `102103132`；asar **75 补丁** `a45c8dc954908f776288e92ef946ed16` / sha256 `8eb23e879812b9ab256d7db43ef8caef09c9884008182b23a195a56430eeee0e` / 79,341,922 B（verify_asar PASS）；signed HAP 309,201,635 B（`8c0c421b…`）/unsigned 307,579,521 B（`3187ee94…`）；已复制 Download；**未上传 GitCode 发行版（待平板验证）**

## 1. 全屏后回桌面再返回，退出全屏不同步 / 系统三键还原后全屏不同步

### 现象（主人 2026-12-29 15:04 反馈）
1. 全屏视频页直接回桌面（不退出全屏）→ 回到播放页仍全屏（正常）→ 此时退出全屏：只有播放页内部元素变回非全屏，外层播放窗仍全屏；再全屏→退出一次就正常。
2. 该状态下用系统三键“还原”把窗口变非全屏 → 在视频页点全屏：页面元素变全屏但窗口不全屏；退出全屏再全屏一遍就正常。

### 日志与根因
- 15:02–15:04 日志有两个 app 窗口（persistentId 156/158，自由多窗口场景；主窗 + 播放窗），系统三键可见。
- 15:02:05–15:02:07、15:03:38–40、15:03:53–54 三次出现 `(WindowController) fs-exit retry 1/3..3/3 at 700/1500/2600ms`（Electron 主进程 `handleSetFullScreen(false)` 的三级复验），说明 `win.setFullScreen(false)` 后 `win.isFullScreen()` 仍为 true、窗口未退出全屏。
- 15:03:26.800 / 15:03:42.661 ArkTS 侧 `WMSLayoutPc: ExecuteRecover: Recover fail, already MODE_RECOVER` + `Failed to recover the window {"code":1300001}`：调用 `window.recover()` 时原生窗口已是 RECOVER（非全屏）状态——即 Electron/CPF 记录的 fullscreen 状态已与原生窗口状态失步（页面/窗口来回切时第一步被吞，第二次才生效，与主人“再全屏→退出就好 / 退出再全屏就好”的观感一致）。
- 根因定位：全屏切换依赖 `window/setFullScreen` → Electron `win.setFullScreen` → CPF → ArkTS `setFullscreen/unMaximize` 这一条链，窗口被置后台/系统三键还原后 Electron/CPF 的全屏缓存状态与原生窗口不一致，`setFullScreen(true/false)` 可能被吞或调用到已是 RECOVER 的窗口。

### 修复：`.bpc-fs-req` 原生全屏文件桥（绕开 Electron 状态缓存脱节）
- **preload**（media-bridge 片段）：`fullscreenchange` 进入/退出都 invoke `window/setFullScreen(cur)`（原先只在退出时 invoke false；现在进入也通知 main）。
- **app.js** `handleSetFullScreen`（`patches/fixes/2026-12-25-fs-exit` 更新）：除原有 `win.setFullScreen(aI)` + 退出三级复验外，取 `win.getWindowId()`（OHOS 系统窗口 id）写应用级 cache `/data/storage/el2/base/cache/.bpc-fs-req`，内容 `<t> <wid> <fs>`（先写临时文件再 rename，时间戳单调递增）。日志 `fs-req wid=… fs=… t=…`（warn 级，流式日志可见）。
- **ArkTS WebAbility**：每窗口启动后 100ms 轮询 `.bpc-fs-req`（`fsReqStartAt` 过滤上次会话残留、`fsReqLastT` 去重），仅处理 `wid === 本窗口 windowSystemId` 的请求，调用 `applyFsReqNative(win, want, attempt)`：
  - 平板普通模式：`AppWindowAdapter.applyVideoFullscreenState(win, xcomponentId, want)` → 与 `setFullscreen/unMaximize` 同源的 `bpcPadFs` + 系统栏显隐 + 顶部矩形（`applyPadTopRect` 公开方法）；窗口本身保持 FULL_SCREEN，不做 recover。
  - 自由多窗/电脑模式：`want=true` 且当前 status≠FULL_SCREEN → `win.maximize(ENTER_IMMERSIVE)`；`want=false` 且 status=FULL_SCREEN → `win.recover()`；各最多尝试 3 次（每次 350–400ms 后复核）；每次新请求自增 `fsReqGen`，旧的重试链在代次变化后自动放弃，快速连续切换不会互相覆盖。
- `AppWindowAdapter.unMaximize`：已是 `FLOATING` 时直接跳过 `recover()`，不再触发 1300001（already MODE_RECOVER）错误（`fs-exit-skip-recover` 日志）。
- 效果：即使 Electron/CPF 的 `setFullScreen` 缓存状态失步，页面进入/退出全屏时目标窗口的 ArkTS 原生状态仍会被显式校准为全屏/非全屏，两条反馈路径都一次生效。

## 2. 跨窗口打开内容后目标窗口不置前

### 现象（主人 2026-12-29 追加）
- 多窗口下主窗在前、播放窗在后：在主窗点击某个视频 → 播放窗确实播放了新视频，但播放窗不置前，用户看不到反馈。
- 视频页点击 UP 主头像 → 主窗打开 UP 主首页，但主窗不置前。

### 根因
- OHOS 上 Electron `BrowserWindow.show()` / `focus()` 对“已可见但在后台”的窗口不会自动置前；B 站主进程多处只调用 `show()` 未调用 `focus()`（如 `createOrFocusPlayerWindow` 复用已有窗口、`openMainWindowPage`、`focusMainWindow`、`focusPlayerWindow`、`createOrFocusLiveRoomWindow`、`openUniversal` 等）。
- ArkTS `AppWindowAdapter.showWindow()` 在 r47 修复中为避免平板全屏抽搐，对非 Electron 隐藏的窗口直接 `return`（不调 showAbility），`activateWindow()` 也只处理最小化/隐藏恢复，没有“把后台窗口拉到最前”的动作。

### 修复：同应用内焦点转移 + 关键路径补 focus()
- **ArkTS 焦点跟踪**：`WebAbility` 在 `windowStageEvent ACTIVE` 和 `windowEvent` 的 `WINDOW_ACTIVE` 时把本窗口系统 id 写入 `AppStorage.bpcFocusedWindowId`。
- **ArkTS 置前**（`AppWindowAdapter`）：新增 `raiseWindowToFront(id)` —— 目标窗口状态不是 MINIMIZE 且 `bpcFocusedWindowId ≠ 目标 id` 时调 `window.shiftAppWindowFocus(focusedId, targetId)`（同应用内焦点转移，API 11+），成功后更新 `bpcFocusedWindowId`；失败则 200ms 后用最新焦点 id 重试一次。`showWindow()` 在非 hiddenByElectron 分支调用它；`activateWindow()` 在恢复/显示后 120ms 再补一次。日志 `[raise] shift focus ok A -> B id=…` / `[raise] shift focus failed …`（warn 级）。
- **app.js 补 focus()**（7 个新补丁，均为 `show()` 后补 `focus()`）：
  - `2026-12-29-raise-player`：`createOrFocusPlayerWindow` 复用已有播放窗（有 `openPlayerParams`）时；
  - `2026-12-29-raise-live`：`createOrFocusLiveRoomWindow` 复用已有直播窗时；
  - `2026-12-29-raise-focus-main`：`focusMainWindow` 显示主窗时；
  - `2026-12-29-raise-main-page`：`openMainWindowPage`（播放页点 UP 主头像等打开主窗页面）显示主窗时；
  - `2026-12-29-raise-focus-player`：`focusPlayerWindow` 显示播放窗时；
  - `2026-12-29-raise-universal`：`openUniversal` 前台打开已有外链窗时；
  - `2026-12-29-raise-main-create`：`createOrFocusMainWindow` 复用已有主窗时。
- 预期：主窗点视频 → `T.show()+T.focus()` → ArkTS `shiftAppWindowFocus(主窗wid, 播放窗wid)` 置前；播放页点 UP 主头像 → `mainWindow.show()+focus()` → 主窗置前；直播窗/外链窗同理。单窗口嵌入模式下 `bpcFocusedWindowId === 目标 id` 时直接跳过，不影响嵌入 surface 切换。

## 3. 修改文件 / 补丁 / 版本
- 壳层：`web_engine/src/main/ets/ability/WebAbility.ets`（焦点跟踪 + `.bpc-fs-req` 轮询/原生全屏校准）；`web_engine/src/main/ets/adapter/AppWindowAdapter.ets`（`raiseWindowToFront` + showWindow/activateWindow 置前、`applyVideoFullscreenState`、`unMaximize` 跳过已 FLOATING 的 recover）
- asar 修改：`patches/fixes/2026-12-25-fs-exit`（new.txt 更新写 fs-req）；`patches/features/2026-12-23-media-bridge/media-bridge-snippet.js`（fullscreenchange 进出都 invoke；asar 内直接替换该小块）；7 个 `patches/fixes/2026-12-29-raise-*` 新补丁（app.js）
- manifest：补丁 68→75；fs-exit desc 更新；replay_order 追加 7 个 raise 补丁；result size/md5/sha256；files_changed（app.js 994,657 B / preload 257,319 B）note 追加 r72
- `AppScope/app.json5`：1.21.2.3132 / 102103132
- 文档：本 session、STATUS/TASKS/LOGBOOK/DECISIONS/README/HANDOVER-2026-12-27、Download 构建说明

## 4. 待主人平板验证
1. 全屏视频 → 直接回桌面（不退出全屏）→ 回到播放页 → 退出全屏：播放页和播放窗**同时**退出全屏；再进全屏→退出也正常。日志：`fs-req wid=… fs=0 t=…`、`[fs-bridge] got wid=… fs=0 …`、`[fs-bridge] recover attempt=0 win=…`；若 Electron 复验仍触发，不应再出现卡住全屏。
2. 全屏视频 → 系统三键还原窗口 → 视频页点全屏：窗口和页面一起进全屏；退出再进也正常。日志：`[fs-bridge] maximize attempt=0 status=… win=…`；不再出现 `Recover fail, already MODE_RECOVER` 刷屏（unMaximize 已跳过）。
3. 多窗口：主窗在前、播放窗在后 → 主窗点视频 → 播放窗应自动跳到最前并播放；播放页点 UP 主头像 → 主窗应跳到最前并显示 UP 主页；直播窗/外链窗同理。日志：`[raise] shift focus ok <sourceWid> -> <targetWid> id=…`（失败有 `[raise] shift focus failed …` 和 200ms 重试）。
4. 回归：单窗口模式（嵌入 surface）全屏/退出、PiP、返回键、模式切换、r71 三项。
