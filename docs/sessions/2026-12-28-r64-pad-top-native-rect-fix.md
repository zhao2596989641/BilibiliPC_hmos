# 2026-12-28 · r64 · 顶部避让 r63 修正：不再用 window status 判全屏 + 所有窗口矩形事件带状态栏 inset

> 版本：`1.21.2.3124` / `102103124`（r64，release 构建）
> 触发：r63 平板实测「还是没用」+ r63 日志 `/tmp/pad-hilog.txt`（19:29:52 启动，进程 31825）逐行核对。
> 基线：HEAD `0209737`（r63）+ 文档 `4760720`；本文件记录 r64 改动。

## 一、r63 日志实证（为什么 r63 实际没测到 top=82）

关键日志（进程 31825，19:29:52）：

```
19:29:52.299 WebAbility  --> [pad-top] init top=82 win=browser1                      ← loadContent 前同步读，OK
19:29:52.323 WebAbility  --> [pad-top] padNormal=1 top=82 win=browser1
19:29:52.404 WebAbility  --> [pad-top] applyRect top=0 h=1840 w=2800 fs=1 win=browser1  ← 全屏矩形！
19:29:52.404 WebAbility  --> [pad-top] change top=82 win=browser1
19:29:52.416 WebNodeHandleWindow --> [pad-top] setDefaultBounds statusBarHeight=82 drawableTop=82 drawableH=1758 win=browser1
19:29:53.100 WebAbility  --> [pad-top] applyRect top=0 h=1840 w=2800 fs=1 win=browser1
19:29:54.300 WebAbility  --> [pad-top] applyRect top=0 h=1840 w=2800 fs=1 win=browser1
```

- **没有一条 `windowStatus=` 日志**（`windowStatusChange` 不触发）；`applyRect … fs=1` 是因为 `data.getWindowStatus() === WindowStatusType.FULL_SCREEN(1)`——非自由窗口状态下的主窗启动默认即 FULL_SCREEN（MCP《window-mode-overview》）。r63 的 `applyPadWindowRect(windowClass, status)` 把 FULL_SCREEN 当「视频全屏」→ `topPx = 0`。**所以 r63 实际发出去的三次 rect 全是全窗 2800×1840**；`OnWindowInitSize` 的 `drawableTop=82/h=1758` 是唯一带 inset 的一次。
- 但那次 `OnWindowInitSize` 也被覆盖了：`NodeHandle` 链路 widget 创建要等 `RunBrowser`（`NodeToplevelWindow::OnCreateWindow` 在 19:29:54.936），在这之前 `window_event_receiver` 的 `OnWindowSizeChange` / `OnWindowRectChange` 都是 `Widget of window 1338 not created, add event into pending_events`（52.404 就有好几条）；widget 创建后回放 pending → Chromium 视口先 1181×731、19:29:56.262 变成 **1318×866（全窗 CSS px = 2800×1840 ÷ 2.125）**。即：窗口尺寸/矩形事件（全窗）把 `OnWindowInitSize` 的 drawable 覆盖成了全窗。
- r63 代码里这些「全窗事件」的来源正是我们的回调：`data.on('windowSizeChange'/'windowRectChange'/'windowEvent WINDOW_SHOWN')` 直接 `OnWindowSizeChange` / `OnWindowRectChange` 全窗 bound（`drawableRect.top`=0）；另外 `avoidAreaChange(TYPE_SYSTEM)` 和 800/2000ms 定时器调 `applyPadWindowRect` 同样因 `fs=1` 发 top=0。
- 附带发现（libadapter.so / libelectron.so 字符串+反汇编核对，CPF 事件枚举）：`ET_WINDOW_SIZE_CHANGE=3`、`ET_WINDOW_CHANGE=4`、`ET_WINDOW_RECT_CHANGE=5`、`ET_WINDOW_STATUS_CHANGE=6`、`ET_WINDOW_CAPTION_BUTTON_RECT_CHANGE=7`；`NodeToplevelWindow::OnWindowEvent` 日志 `unknown event type: 3`（19:29:56.260）→ **它不处理 SIZE_CHANGE**，`RECT_CHANGE(5)` 才是它处理的（视口 1318×866 即回放 rect 的结果）。所以 r64 要保证 **OnWindowRectChange 的 pos/size 带 inset**。

## 二、r64 改动

### 1. `web_engine/src/main/ets/ability/WebAbility.ets`

- 新增 `private padTopInset(windowClass: window.Window): number`：
  - 非 `deviceType==='tablet'` 或 `isPadNormalModel()!==true`（2in1 / 自由多窗 / 电脑模式）→ **0**（不避让，保持原行为）；
  - 视频全屏独立标志 `AppStorage.get<number>('bpcPadFs_' + this.xcomponentId) === 1` → **0**（全屏铺满）；
  - 其余 → `windowClass.getWindowAvoidArea(TYPE_SYSTEM).topRect.height`（本机 82px）。
- `applyPadWindowRect(windowClass)` **去掉 status 参数**（不再用 window status 判全屏）：`topPx = padTopInset()`；rect = `{left: windowRect.left+dLeft, top: windowRect.top+dTop+topPx-dTop, width: dWidth, height: dHeight+dTop-topPx}` → 本机 `{top:82,h:1758,w:2800}`；日志 `[pad-top] applyRect top=… h=… w=… inset=… win=…`（原 `fs=` 字段换成 `inset=`）。
  - 调用点：`windowStatusChange`（仍注册，仅作诊断，`[pad-top] windowStatus=<n> win=…`）、tablet 块 `avoidAreaChange(TYPE_SYSTEM)`、loadContent 后 800ms/2000ms。
- `windowSizeChange` / `windowRectChange` / `windowEvent`(WINDOW_SHOWN) 三个回调：发给 native 的 `WindowBound` 统一 `top += padInset`、`height -= padInset`（`padInset = this.padTopInset(data)`）——启动时 pending 回放的矩形事件现在也是 `{top:82,h:1758}`，不再把 `OnWindowInitSize` 覆盖成全窗。
- `loadContent` 前初始化 `AppStorage.setOrCreate('bpcPadFs_' + this.xcomponentId, 0)`；删除 r62 的 `storage.setOrCreate('bpcFsActive', …)`（页面已无消费方；且原来启动写成 true 有误导）。

### 2. `web_engine/src/main/ets/adapter/AppWindowAdapter.ets`

- `applyPadTopRect(windowClass, id, full)`：在发 rect 前写独立标志 `AppStorage.setOrCreate('bpcPadFs_' + xcompId, full ? 1 : 0)`（按窗口，多窗口互不影响）。
  - `setFullscreen(id)`（B 站视频全屏）→ `full=true` → 标志=1 + `OnWindowRectChange top=0`（铺满）；
  - `unMaximize(id)`（退出全屏/还原）→ `full=false` → 标志=0 + `OnWindowRectChange top=82`（恢复避让）。
  - 之后 WebAbility 的 windowSizeChange/windowRectChange 回调读同一标志 → 全屏期间保持 top=0、退出后保持 top=82。

### 3. 未改动

- 页面 `NodeHandleWindow`/`Index`：保持 r63（只有根 Stack 主题底色背景，无 padding）。
- `WebNodeHandleWindow`/`WebWindow.setDefaultBounds`（r63 的 `storage.statusBarHeight=82` → `OnWindowInitSize` drawableRect top=82/h=1758）不变。
- asar 不变：`52b2586697c84c8fca652e943c9ffcd1` / 79,245,921 B / 50 补丁。
- `onPadWindowStageCreate`（isSystemModePc=true 时不执行）保留原样；`DisplayAdapter`/HDR 桥接不动。

## 三、版本 / 构建 / 产物

- 版本：`1.21.2.3124` / `102103124`（`AppScope/app.json5`）。
- 构建：`python3 scripts/build-signed.py --product default --build-mode release`（2026-12-28 19:41，BUILD SUCCESSFUL in 37 s 945 ms）。
- signed HAP：309,088,997 B / sha256 `6f0de04c789e22f16a99eeb78a314044ca4287fc12f86718aa50f8cd263d1108`
- unsigned HAP：307,463,391 B / sha256 `527627c9ea2d494e4fedf18754ec2f1ae366c396c4be1d109f963054f183cec6`
- 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3124-{signed,unsigned}.hap` + 更新 `构建说明.md` 顶部；**未上传 GitCode 发行版（待平板验证）**。

## 四、待主人平板验证（r64）

1. 安装 `哔哩哔哩-1.21.2.3124-signed.hap`（`hdc -t 59LYD25814200552 install -r …`）。
2. 平板普通模式：主页/播放窗/直播窗/外链窗口顶部整体下移 82px（38.6vp），B 站顶栏不再被状态栏压住；状态栏区域=主题底色（深色 #17181A / 浅色 #FFFFFF）。
3. 视频全屏：顶部不留 82px 条；退出全屏恢复下移。
4. r62 已验 4 项回归（右键菜单、菜单关闭、进度条、外链三键）。
5. 日志（`hdc -t 59LYD25814200552 shell hilog > /tmp/pad-hilog.txt`）应看到：
   - `[pad-top] applyRect top=82 h=1758 w=2800 inset=82 win=browser1`（启动时不再有 `top=0 … fs=1`）；
   - `[pad-top] setDefaultBounds statusBarHeight=82 drawableTop=82 drawableH=1758 win=browser1`；
   - 原生 `OnWindowRectChange … pos:(0, 82) size:(2800X1758)`（从 `pending_events` 回放后）；`OnWindowSizeChange` 也是 pos(0,82) size(2800,1758)；
   - 进视频全屏：`[pad-top] appRect top=0 h=1840 w=2800 fs=1`；退出：`[pad-top] appRect top=82 h=1758 … fs=0`；
   - Chromium `SynchronizeVisualProperties` 视口应为 `viewPortWidth: 1318 viewPortHeight: 827`（= 2800×1758 ÷ 2.125），而不是 1318×866。

## 五、若 r64 仍不动（下一步预案）

- 说明 NodeHandle/NodeContent 链路连 `OnWindowRectChange` 也不移动内容 → 转**页面 DOM 注入**：
  - 先用 preload 诊断日志摸清 B 站真实 DOM（`document.querySelector('.app_header')` 等顶栏的 computed `position`/rect，`document.body.children` 列表）；
  - r59 的 `#app { padding-top: 82px; box-sizing: border-box; height: 100vh }` 代码在 git `9cbe270:patches/features/2026-12-28-pad-ui-insets/`（r60 已删），可能因顶栏 `position:fixed/sticky` 没有跟着下移；
  - 数据下发：把 `top` 放进 `/touch?type=state`（r59 的 MediaSessionAdapter 加过，r60 回退删了）或新开一个查询；
  - 除 `#app`/`body` padding 外，对 `position:fixed; top:0` 的顶栏单独 `top: var(--bpc-safe-top)`，所有 `100vh`/`100%` 容器同步 `calc`，`html.bpc-pad-safe` 背景 `var(--bg1)`。
- 其它：可查 CPF Chromium `NodeToplevelWindow::OnWindowEvent` 是否处理 RECT_CHANGE 的 pos（本次只从字符串/反汇编确认枚举值，未拿到源码）。
