# 交接：平板「顶部状态栏避让」问题（2026-12-28 20:0x，r65 后）

> 给接手对话：这里是「平板端顶部避让」专项的全部现状、证据和下一步建议。**先读本文件 + 最近日志**，代码基线是 `bilibili_PC` 仓库 main（r64 提交，`1.21.2.3124`）。
>
> **⚠️ 最新（r65，2026-12-28 20:05 出包，待主人平板验证）**：r64 实测「半成功」——rect 只生效 size（2800×1758、视口 1318×828），**pos(0,82) 不生效**（内容仍从顶部开始、底部空 82px）。从 CPF-Chromium 源码（gitcode `CPF-Chromium/chromium` v144-openharmony `ui/ozone/platform/ohos/host/node_handle/`）确认：NodeHandle 原生节点是 `ARKUI_NODE_XCOMPONENT`（无 WIDTH/HEIGHT/POSITION 属性 → 位置尺寸归 ArkUI 布局），`NodeToplevelWindow::UpdateBoundsChanges` 只改 Chromium `bounds_in_pixels_`（缓冲尺寸），pos 不移动 XComponent。**同时发现 r62「ArkUI 根容器 padding 无效」结论是错的**：r62 `bpcFsActive` 在 storage 创建时按 `getWindowStatus()===FULL_SCREEN` 初始化为 true（本机主窗启动即 FULL_SCREEN=1）→ `getPadTop()` 恒 0，padding 从没生效（与 r63 applyRect top=0 同坑）。r65 改动：① `NodeHandleWindow`/`Index` 加 `@StorageProp('bpcPadNormal'/'bpcSafeTopPx'/'bpcPadFs')`，根 Stack `.padding({top: getPadTop()})`（padNormal=1 → px2vp(padFs===1 ? 0 : safeTopPx)；否则 getStatusBarHeight()）；② 视频全屏标志改全局 `AppStorage.bpcPadFs`（WebAbility 初始化 0、`padTopInset()` 读它；`AppWindowAdapter.applyPadTopRect` 写 full?1:0）；③ 保留 r64 原生矩形（只负责 size 1758）。版本 `1.21.2.3125` / `102103125`，signed 309,094,350 B（`57ec3901…`）/unsigned 307,466,231 B（`05e8d587…`）。详见 `docs/sessions/2026-12-28-r65-pad-top-padding-fix.md`。
>
> **（r64，已被 r65 覆盖）**：r63 实测仍无效；逐行核对 r63 日志（19:29，进程 31825）发现 **r63 实际没测到 top=82**：
> - 主窗口启动即 `WindowStatusType.FULL_SCREEN(1)`（MCP《window-mode-overview》：非自由窗口主窗默认 FULL_SCREEN）+ `windowStatusChange` 不触发 → r63 `applyPadWindowRect(windowClass, status)` 把 FULL_SCREEN 当「视频全屏」→ 三次 `[pad-top] applyRect top=0 h=1840 w=2800 fs=1` 全是全窗；`OnWindowInitSize(drawableTop=82,h=1758)` 是唯一带 inset 的一次。
> - 但 `NodeHandle` 的 widget 要等 `RunBrowser` 后才创建（`NodeToplevelWindow::OnCreateWindow` 19:29:54.936），之前 `OnWindowSizeChange`/`OnWindowRectChange` 全进 `pending_events`；widget 创建后回放 pending 把全窗 rect/size 覆盖了 `OnWindowInitSize`（Chromium 视口 19:29:56.262 变成 1318×866 = 全窗 CSS px）。全窗事件来自 r63 代码里的 `windowSizeChange`/`windowRectChange`/`windowEvent WINDOW_SHOWN` 三个回调（直接发全窗 bound）。
> - 反汇编核对 CPF 事件枚举：`ET_WINDOW_SIZE_CHANGE=3 / ET_WINDOW_CHANGE=4 / ET_WINDOW_RECT_CHANGE=5 / ET_WINDOW_STATUS_CHANGE=6 / ET_WINDOW_CAPTION_BUTTON_RECT_CHANGE=7`；`NodeToplevelWindow::OnWindowEvent` 的 `unknown event type: 3` = SIZE_CHANGE 不处理，**RECT_CHANGE(5) 才是它处理的**（所以必须让 OnWindowRectChange 的 pos/size 带 inset）。
>
> **r64 改动**（详见 `docs/sessions/2026-12-28-r64-pad-top-native-rect-fix.md`）：
> 1. `WebAbility.padTopInset(windowClass)`：平板+普通模式且视频全屏独立标志 `AppStorage.bpcPadFs_<xcomponentId>`≠1 → `TYPE_SYSTEM.topRect.height`（82），否则 0；
> 2. `applyPadWindowRect(windowClass)` 去掉 status 参数，用 padTopInset（日志 `[pad-top] applyRect … inset=`）；
> 3. `windowSizeChange`/`windowRectChange`/`windowEvent WINDOW_SHOWN` 三个回调发给 native 的 bound 统一 `top += inset, height -= inset`；
> 4. `AppWindowAdapter.applyPadTopRect` 写 `AppStorage.bpcPadFs_<xcompId> = full ? 1 : 0`（`setFullscreen`→1 top=0 / `unMaximize`→0 top=82）；
> 5. loadContent 前初始化 `bpcPadFs=0`；删除 r62 无消费方的 `storage.bpcFsActive`。
>
> 版本 `1.21.2.3124` / `102103124`，signed HAP **309,088,997 B**（sha256 `6f0de04c…`）/unsigned **307,463,391 B**（`527627c9…`），已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3124-{signed,unsigned}.hap`；**未上传发行版（待平板验）**。
> **若 r64 仍不动**：说明 NodeHandle 链路连 `OnWindowRectChange` 也不移动内容 → 走 §六.3 页面 DOM 注入（r59 代码 `9cbe270:patches/features/2026-12-28-pad-ui-insets/`）；若 r64 动了但全屏/还原不对 → 看 `[pad-top] appRect` 与 `windowStatus=` 日志调整标志切换点。
> 项目路径：`/storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC`（注意此工作区根是 `.../bilibili_hmos`，不是 `.../bilibili_PC`；git 要用 `HOME=/storage/Users/currentUser /storage/Users/currentUser/.harmonybrew/bin/git`，远端 `gitcode main`）。
> 主人设备：`59LYD25814200552`（MatePad，`tablet`，2800×1840，densityPixels 2.125，API 26）；安装器/日志都在主人 PC 上用 `hdc -t 59LYD25814200552 ...`。

---

## 一、问题（主人原话）

平板普通模式下，**主页、播放窗、直播窗、外链普通网页的顶部元素被系统状态栏压住**，要做避让：
- 只在「平板 + 普通模式」做；2in1 / 自由多窗 / 电脑模式不避让；
- 主人想要的方式（原话大意）：「把元素壳整体加一个状态栏高度的 padding，让所有元素下移，同时不影响父组件的背景颜色填充，这样不需要单独做状态栏的颜色填充算法」；
- 视频全屏时内容应铺满（不避让）；
- 状态栏要**显示**（r55 恢复显示，不能靠隐藏状态栏蒙混）。

同轮其它 4 项（**已修好，主人 19:20 确认**，不要再动）：① 滑动手势误触长按右键菜单（preload 手势 v4）；② 右键菜单点别处关不掉（v4）；③ 播放窗进度条未抬高（v4 注入重试）；⑤ 外链窗口三键位置多出 `.ohos-window-btn`（CSS 隐藏）。见 `docs/sessions/2026-12-28-r62-pad-fixes.md`。

---

## 二、设备/模式事实（已由日志证实）

- 应用 `com.lyldeer.bilibiliPC`，设备 `deviceType=tablet`；`window_pcmode_switch_status=false` → `isPadNormalModel()===true`（日志 `tablet free multi-window model is disabled`）。
- 设置项 `isSystemModePc` 在本机为 `'true'`（r60 时从旧日志/代码行为确认；r55 的 `onPadWindowStageCreate` 因此**不执行**）。
- **页面链路**：`WebBaseAbility.getContentPath()` → `nativeContext.IsSupportNodeHandleFeature()` 为 true → `pages/NodeHandleWindow`（`WebNodeHandleWindow` + `ContentSlot(NodeContent)`）。日志：`WMSLife: SetUIContentInner: pages/NodeHandleWindow`、`WebNodeHandleWindow aboutToAppear browser1`。NodeContent 链路下 Chromium **直接画到窗口表面**；**ArkUI 根容器 padding 不会移动 Electron 内容**（r58 Row padding、r62 根 Stack padding 两次实测无效）。
- **单窗口模式**：主人当前测试时只有 `browser1` 一个 Ability/窗口；视频播放/直播/外链是主窗内 surface（日志 `[back] request shown=playerWindow`、`closeShown surface=playerWindow`）。因此只要主窗内容下移，所有 surface 一起下移。
- **窗口状态**：非自由窗口状态下主窗口启动默认就是 `WindowStatusType.FULL_SCREEN`（值 1，MCP《window-mode-overview》原文：“非自由窗口状态下，应用主窗口启动时默认进入FULL_SCREEN显示模式”）；`windowStatusChange` 全程不触发；B 站视频全屏走 `AppWindowAdapter.setFullscreen` → `windowClass.maximize(ENTER_IMMERSIVE)`，本机 `WMSLayoutPc: The device is not supported` → 窗口状态不变。**所以 `getWindowStatus()===FULL_SCREEN` 不能当作「视频全屏」信号**（这是 r63 失败的直接嫌疑，见下）。
- 避让数字：状态栏 `TYPE_SYSTEM.topRect.height = 82 px`，底部导航条 `TYPE_NAVIGATION_INDICATOR.bottomRect.height = 59 px`（CSS 27.8px @dpr 2.125）。
- 窗口布局：App 在平板 `setWindowLayoutFullScreen(true)`，状态栏可见且透明（`setSpecificSystemBarEnabled('status', true)`、systemBar `#0000FF00`）；窗口 `layoutFullScreen` 不是“沉浸式隐藏”状态栏。

---

## 三、CPF 原生机制（重要）

CPF 官方壳本来就有平板顶部避让：
1. `WebAbility.onPadWindowStageCreate(windowClass, storage)`（仅 `deviceType==='tablet' && isSystemModePc!=='true'` 时调用）：
   - 读 `TYPE_SYSTEM` 顶部 82 → `storage.setOrCreate('statusBarHeight', 82)`、`displayAdapter.setStatusBarHeight(82)`；
   - 注册 `avoidAreaChange`：TYPE_SYSTEM 变化时更新 `storage.statusBarHeight`、`displayAdapter`、`OnAvoidAreaChangeCallback`，并 `OnWindowRectChange(xcomponentId, {top: windowRect.top+82, height: drawableHeight-82}, 0)`；
   - 底部 nav 同理（59px）。
2. `WebNodeHandleWindow.setDefaultBounds()`（**仅 xComponentId===browser1 调用**）：用 `statusBarHeight` 构造 `drawableRect = { top: drawableRect.top + statusBarHeight, height: drawableRect.height - statusBarHeight }` → `nativeContext.OnWindowInitSize(windowRect, drawableRect, displayId)`。
3. 本机 `isSystemModePc=true` → 第 1 步被跳过 → `statusBarHeight` 一直是 0（r62 之前），`OnWindowInitSize` 的 drawableRect 是全窗（2800×1840）。**这就是“上方没避让”的历史根因**；r62 之前所有壳层/UI 方案都没改这个值。

相关源码（当前仓库）：
- `web_engine/src/main/ets/ability/WebAbility.ets`：`onWindowStageCreate`（tablet 块、`onPadWindowStageCreate`、`windowStatusChange`、`windowRectChange`、`windowSizeChange`、`setWindowLayoutFullScreen` 等）、r63 的 `applyPadWindowRect`、loadContent 前的 `padTopInitPx` 同步块。
- `web_engine/src/main/ets/adapter/AppWindowAdapter.ets`：`setFullscreen` / `unMaximize` / r63 的 `applyPadTopRect`。
- `web_engine/src/main/ets/components/WebNodeHandleWindow.ets` / `WebWindow.ets`：`setDefaultBounds`。
- `electron/src/main/ets/pages/NodeHandleWindow.ets` / `Index.ets`：根 Stack 背景（r62 加的 `.backgroundColor(主题底色)` 保留；r62 的根 Stack padding 在 r63 已移除）。
- `web_engine/src/main/ets/adapter/DisplayAdapter.ets`：`getAllDisplays` / `onAvailableAreaChangeCallback` 里 `if (isNormalWindowMode()) availArea.top += statusBarHeight; height -= statusBarHeight`（`getPrimaryDisplay` 没有减）。
- `web_engine/src/main/ets/ability/WebAbility.ets` 的 `data.on('windowRectChange', ...)` / `windowSizeChange` 目前**不带** statusBarHeight，会向 native 发全窗矩形（可能覆盖 inset，见下）。

---

## 四、尝试历史（全部在 git 里，docs/sessions 有详情）

| 轮次 | 方案 | 结果 |
|---|---|---|
| r55 | 状态栏恢复显示；底部避让数据 `/touch state bottom`；`onPadWindowStageCreate` 读 nav（但未执行） | 底部 bottom 恒 0；顶部无避让 |
| r56 | 平板改 `setWindowLayoutFullScreen(false)` 非沉浸式（靠系统自动避让） | 主人：没达到预期（内容/背景/状态栏效果不对） |
| r57 | `expandSafeArea([SYSTEM],[TOP,BOTTOM])` + `clip(false)` + `setWindowBackgroundColor` | 日志 `setWindowBackgroundColor` 1300002 失败；无可见变化 |
| r58 | 回 `layoutFullScreen(true)` + 读 `bpcSafeTopPx/bpcSafeBottomPx(82/59)` + `NodeHandleWindow/Index` 的 **Row padding** + AppWindowAdapter `bpcFsActive` | 主人：还是不行（未单独诊断；现知 NodeContent 不吃 ArkUI padding） |
| r59 | 壳回 r55 + preload 注入 **页面 `#app` padding-top/bottom**（`html.bpc-pad-safe`）+ 100vh calc + html/body 背景 | 主人：还是不行，r60 全回退（可能顶栏 fixed/定位不随 #app padding；注入可能也受 DOM 时序影响，未深挖） |
| r60 | 回退到 r55 + 修两 bug（手势 v3、底部 nav 数据源放 tablet 通用块） | 手势/底部 OK；顶部仍无 |
| r61 | HDR（无关） | — |
| r62 | 手势 v4（右键菜单/菜单关闭/进度条 CSS 注入重试）+ 顶栏尝试：**根 Stack padding**（`bpcPadNormal=1, bpcSafeTopPx=82` 已写入、时机早于页面创建）+ 外链 `.ohos-window-btn` | 主人：**其它 4 项 OK；顶部仍无** → 证明 ArkUI padding 不够；`windowStatusChange` 无事件 |
| r63 | 改原生：loadContent 前同步写 `storage.statusBarHeight=82`（`OnWindowInitSize` drawableRect top=82/h=1758）；`applyPadWindowRect` → `OnWindowRectChange({top:82,h:1758})`；800/2000ms 重发；`AppWindowAdapter.applyPadTopRect`（setFullscreen→top 0，unMaximize→top 82）；页面移除 padding | 主人 19:31：**还是没用**；r63 日志见下（**实际发出去的是 top=0 全屏矩形**） |

会话文档：`docs/sessions/2026-12-28-r63-pad-top-native-rect.md`、`...r62-pad-fixes.md`、`...r60-revert-r55-fixes.md`、`...r55-touch-input-v2.md`；r56–r59 文档在 git 历史（`git show 324ca72:docs/sessions/...` 等，r60 删了）。

---

## 五、r63 实测日志（`/tmp/pad-hilog.txt`，19:29:52 启动，已装 r63 `102103123`）

关键行（进程 31825）：
```
19:29:52.299 WebAbility  --> [pad-top] init top=82 win=browser1
19:29:52.323 WebAbility  --> [pad-top] padNormal=1 top=82 win=browser1
19:29:52.404 WebAbility  --> [pad-top] applyRect top=0 h=1840 w=2800 fs=1 win=browser1
19:29:52.404 Adapter      --> OnWindowRectChange: ET_WINDOW_RECT_CHANGE(reason: UNDEFINED(0), pos: (0, 0), size: (2800X1840))
19:29:52.404 Adapter      --> OnWindowSizeChange: ET_WINDOW_SIZE_CHANGE(pos: (0, 0), size: (2800X1840))
19:29:52.416 WebNodeHandleWindow --> [pad-top] setDefaultBounds statusBarHeight=82 drawableTop=82 drawableH=1758 win=browser1
19:29:53.100 WebAbility  --> [pad-top] applyRect top=0 h=1840 w=2800 fs=1 win=browser1
19:29:54.300 WebAbility  --> [pad-top] applyRect top=0 h=1840 w=2800 fs=1 win=browser1
```
- **没有任何 `windowStatus=` 日志**（`windowStatusChange` 不触发）；`applyRect ... fs=1` 是因为 `window.getWindowStatus() === WindowStatusType.FULL_SCREEN`（非自由窗口主窗启动即 FULL_SCREEN=1）→ 我们的 `applyPadWindowRect` 把 `top` 当视频全屏处理成 0，**三次重发全是全屏矩形**。`OnWindowInitSize` 虽然收到 `drawableTop=82`，但可能被紧随其后的 `OnWindowRectChange(pos 0,0 size 2800×1840)`（至少来自我们的 applyRect + `windowRectChange` 监听）覆盖。
- 所以 **r63 并没有真正测试到“原生窗口内容下移 82px”**；这是下一步首先该修的。

`web_engine/src/main/ets/ability/WebAbility.ets` 里相关代码（r63）：
- loadContent 前：`padTopInitPx` = 82（仅 tablet && isPadNormalModel）→ AppStorage.bpcSafeTopPx / displayAdapter.setStatusBarHeight / storage.statusBarHeight=82。
- `applyPadWindowRect(windowClass, status)`：`const full = status === window.WindowStatusType.FULL_SCREEN; if (!full) topPx = TYPE_SYSTEM.top`；`windowBound = {left: windowRect.left + drawable.left, top: windowRect.top + topPx, width: drawable.width, height: drawable.height + drawable.top - topPx}`；`nativeContext.OnWindowRectChange(xcomponentId, windowBound, 0)`。
- 调用点：`windowStatusChange`（不会触发）、tablet 块 `avoidAreaChange(TYPE_SYSTEM)`（启动时触发一次，fs=1 → 0）、800/2000ms 定时（fs=1 → 0）。
- `AppWindowAdapter.setFullscreen`/`unMaximize` 的 `applyPadTopRect` 在 r63 日志里 **一次都没出现**（没进视频全屏；或 proxy 返回空等）。

---

## 六、下一步建议（按优先级）

> **r64 已按下面第 1 点完成**（固定 inset=82、修 windowSizeChange/windowRectChange 回调、视频全屏用独立标志而不是 window status）。**下一步先等主人平板验证 r64 的日志/截图**：
> - 成功：主页/播放窗/直播窗/外链顶部下移 82px；视频全屏 top=0、退出恢复；视口 1318×827。→ 再做多窗口形态（非单窗口时 player/直播/外链是独立 ability，`WebNodeHandleWindow.setDefaultBounds` 只对 browser1 调 OnWindowInitSize、applyPadTopRect 要按窗口分别生效）与清理诊断日志。
> - 失败：走第 3 点页面 DOM 注入。

### 1) 先验证“原生矩形到底能不能移动 NodeContent 的内容”（最小实验，最重要）
- 在 r63 基础上，**暂时忽略 window 状态**，把 `applyPadWindowRect` 固定 `top=82, height=drawable+top-82`（仅 tablet && isPadNormalModel），在启动后 800/2000ms 发 `OnWindowRectChange(xcomponentId, {top:82,h:1758})`；同时**改掉 `WebAbility` 的 `data.on('windowRectChange')` 与 `windowSizeChange` 回调**（它们现在发全窗 2800×1840，可能立刻覆盖 inset）：给这两个回调也加 `+statusBarHeight / -statusBarHeight`（仅 tablet 普通模式），并打日志。
- 另可尝试 `OnWindowSizeChange` 配合（它只传 size/pos？查 native 语义）；看日志里 `Adapter: OnWindowRectChange ... pos (0,82) size (2800X1758)` 与屏幕截图。
- 如果内容移动了 → 只差“视频全屏时 top=0 / 退出 top=82”的状态切换（见 2）。如果完全不动 → 说明 NodeHandle 链路也不吃 `OnWindowRectChange`/`OnWindowInitSize`；转 3)。

### 2) 若 1) 成功：视频全屏状态切换用**独立标志**，不要用 window status
- 本机主窗口启动即 `FULL_SCREEN(1)`，`windowStatusChange` 不触发；B 站全屏会调用 `AppWindowAdapter.setFullscreen(id)`（r62 日志 19:17:33 `One Time fullscreen!` → `MaximizeWithOptions presentation 2` → `WMSLayoutPc: The device is not supported`），退出全屏会调用 `unMaximize(id)`（`fs-exit-enter: id=1 status=1`）。
- 在 `AppWindowAdapter.setFullscreen` → 设 `AppStorage.bpcFsActive=1` 并让 WebAbility 发 top=0；`unMaximize` → 设 0 并恢复 top=82（r63 已有 `applyPadTopRect` 钩子，但 `applyPadWindowRect(...,status)` 仍用 window status，要改为用该标志或直接按 full 参数）。
- `AppStorage` 是全局的：多窗口时一个窗口全屏会影响全窗口；目前单窗口模式只有 browser1，可先这样，多窗口时改成按 xcomponentId 的 Map/LocalStorage。

### 3) 若 1) 不行：换页面 DOM 注入（r59 的改法再试，但要做对）
- 先把真实 DOM 摸清：可以在 preload 注入诊断日志（`document.querySelector('.app_header')` 的 computed position / rect；`document.body.children` 列表），或者用 `--remote-debugging-port=9222` + `hdc fport tcp:9222 tcp:9222` + `chrome://inspect` 连页面看 DOM（命令参数在 `CommandLineAdapter.buildDefaultArgs` 里；不保证 9222 已在参数里，可先用 executeJavaScript/诊断日志）。
- r59 的 `#app { padding-top: 82px; box-sizing: border-box; height: 100vh }` 可能因为**顶栏是 position:fixed/sticky** 而没下去 → 要针对实际 DOM：给 `#app`/`body` padding 同时把 `position: fixed; top:0` 的顶栏（如 `.app_header` 等）用 `top: var(--bpc-safe-top)` 单独下移，所有 `100vh`/`100%` 容器同步 `calc`。`html.bpc-pad-safe` 背景用 `var(--bg1)`；preload 注入须等 DOM 就绪（r62 已验证 `ensureStyle()` 重试写法，可参考 `patches/features/2026-12-28-touch-gestures-v4` 的 v4 snippet）。
- r59 的 `#app padding` 代码在 git 历史 `9cbe270:patches/features/2026-12-28-pad-ui-insets/pad-insets.js`；可先看它当时是否真的注入成功（r59 日志没细看）与 `--bpc-safe-top` 从 `/touch?type=state` 的 `top` 字段下发（r59 的 MediaSessionAdapter 加了 `top/pad`，r60 回退时删了，要重加）。

### 4) 其它可选
- 强制走 XComponent 链路（`getContentPath()` 强制 `pages/Index`，里面 `Row.padding(top:getStatusBarHeight())` 是 CPF 官方索引页的避让写法；需要验证 NodeHandle 绑定是否还能工作/会不会空白，风险高）。
- 查 CPF/Chromium OHOS 源码确认 `OnWindowInitSize`/`OnWindowRectChange` 在 NodeHandle 链路里到底影响什么：`libelectron.so` 是闭源的；CPF Electron 仓 `ohos_hap` 只有 TS；CPF Chromium 仓 `ui/ozone/platform/ohos` 的源码需要完整 checkout（本机只有 sparse 的 `ohos/adapter/screen` 等）。可去 CPF/Electron 仓库找 `OhosWindow`/`window_event_receiver.cc`。
- 不能再走“隐藏状态栏”（主人要求显示状态栏）；也不要再试 ArkUI 根容器 padding（两次证伪：r58、r62）。

---

## 七、构建 / 安装 / 日志 / 版本

```bash
cd /storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC
export HOME=/storage/Users/currentUser
python3 scripts/build-signed.py --product default --build-mode release > /tmp/build-r64.log 2>&1
# 产物：electron/build/default/outputs/default/electron-default-{signed,unsigned}.hap
# 复制到 ~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-<ver>-{signed,unsigned}.hap（+ 更新构建说明.md）
hdc -t 59LYD25814200552 install -r "/storage/Users/currentUser/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-<ver>-signed.hap"
```

- 版本规则：当前 r63=`1.21.2.3123`/`102103123`；下一轮 **r64=`1.21.2.3124`/`102103124`**（`AppScope/app.json5` 顶部三条注释 + versionCode/versionName）。
- 构建耗时约 40s–6min（ArkTS 编译 > 5 分钟属正常；本次 r63 第一次 15s 失败是 `WebWindow.ets` 的 `xcomponentId` 笔误，已修）。
- asar：r62 起 50 补丁 / `52b2586697c84c8fca652e943c9ffcd1` / 79,245,921 B；补丁目录 `patches/`，`python3 patches/apply_patch.py <dir>`；按需重放（r62 的 v4 preload 与 web-winbtn-ohos 已在 asar 里，动手前先 `python3 scripts/verify_asar.py`）。**改 asar 后必须更新 `vendor/asar/v1.21.2-1/manifest.json` 的 `local_build`（patches/replay_order/result）并 `verify_asar` PASS**。
- 日志：`hdc -t 59LYD25814200552 shell hilog > /tmp/pad-hilog.txt`（**不要过滤成只有 W/E**；`[pad-top]`、`[touch]` 是 I 级；当前 `/tmp/pad-hilog.txt` 是 19:29 r63 日志）。关键过滤：
  `grep -a "\[pad-top\]\|OnWindowRectChange\|OnWindowSizeChange\|WebNodeHandleWindow\|NodeHandleWindow\|\[touch\]\|\[hdr\]" /tmp/pad-hilog.txt`
- 安装/验证环境：主人在 PC 终端操作；`hdc` 可用。**未上传 GitCode 发行版（r62/r63 都只在 Download；最新已上传发行版是 v1.21.2.3121，仅 signed）**——按主人习惯，等平板验证 OK 再上传；发行版需 `release_status=latest`（见 `docs/HANDOVER-2026-12-27.md` 的 GitCode API 段与 tag 规范）。
- 主人偏好：短/中任务不要建 Timeline 树；简体中文；称“主人/本鲸鱼娘”（其它对话若无人格可不管）。

## 八、其它已确认/已修状态（避免回退）
- r62 4 项（主人 19:20 已确认 OK）：preload 手势 v4（`patches/features/2026-12-28-touch-gestures-v4`）、外链 `.ohos-window-btn`（`patches/fixes/2026-12-28-web-winbtn-ohos`）；底部进度条抬高依赖 `ensureStyle()` 注入 + `/touch state bottom`。
- r61 HDR 真彩正常；杜比视界/ Vivid 不做；`DisplayAdapter` 的 HDR 桥接别动。
- 系统返回桥（r53）、返回先退全屏（r55）、鼠标/触屏分流（r55）都已验；勿动。
- 当前代码 HEAD `0209737`（r63）已 push `gitcode main`；工作树干净。
