# 2026-12-28 · r63 · 顶部避让改走原生窗口内容矩形（statusBarHeight → OnWindowInitSize/OnWindowRectChange）

> 版本：`1.21.2.3123` / `102103123`（r63，release 构建）
> 触发：主人 19:20 反馈「上方还是没有避让，其他的问题好了」，并导出 r62 平板日志 `/tmp/pad-hilog.txt`（19:16–19:18）。

## 一、r62 日志分析（为什么顶部没动）

- 应用 12027，19:16:54 启动；页面仍是 **NodeHandleWindow**：`SetUIContentInner: pages/NodeHandleWindow`、`WebNodeHandleWindow aboutToAppear browser1`；只有 browser1 一个窗口（单窗口模式，视频/播放 surface 在 browser1 内）。
- 顶部数据有到：`WebAbility --> [pad-top] padNormal=1 top=82 win=browser1`、`[pad-top] change top=82 win=browser1` → AppStorage 的 `bpcPadNormal=1`、`bpcSafeTopPx=82` 已写入，且时间（54.596）早于 NodeHandleWindow 创建（54.659）。页面 r62 的根 Stack padding 仍无视觉变化 → **NodeContent(ContentSlot) 链路下 Chromium 直接画到窗口表面，ArkUI 根容器 padding 不会移动 Electron 渲染内容**（这也解释了 r58 Row padding 为何无效）。
- `windowStatus=` 一条都没有：B 站全屏时 `WindowController One Time fullscreen!` → `AppWindowAdapter.setFullscreen` → `MaximizeWithOptions: id 1314 presentation 2` → `WMSLayoutPc: The device is not supported`（窗口状态未变）→ 无 windowStatusChange。`unMaximize` 在退出全屏时被调用（`fs-exit-enter: id=1 status=1`）。
- 根因：CPF 原本在 **onPadWindowStageCreate** 里把 `statusBarHeight` 写进 LocalStorage → `WebNodeHandleWindow.setDefaultBounds()` 用 `drawableRect.top + statusBarHeight`、`height - statusBarHeight` 调 `OnWindowInitSize`（原生窗口内容避让）；本机 `isSystemModePc=true` 跳过该函数 → `statusBarHeight` 恒 0 → Native 端 Chromium 窗口 2800×1840 全屏，内容压在状态栏下。

## 二、r63 改动

### 1. `web_engine/src/main/ets/ability/WebAbility.ets`
- `onWindowStageCreate` 在 `loadContent` 之前**同步**读取 `windowStage.getMainWindowSync().getWindowAvoidArea(TYPE_SYSTEM).topRect.height`（仅 `deviceType==='tablet' && isPadNormalModel()===true`）→ `padTopInitPx`（本机 82）；写 `AppStorage.bpcPadNormal=1`、`bpcSafeTopPx=padTopInitPx`、`displayAdapter.setStatusBarHeight(padTopInitPx)`、`storage.setOrCreate('statusBarHeight', padTopInitPx)`（>0 时）→ `WebNodeHandleWindow.setDefaultBounds()` 立即拿到 82，`OnWindowInitSize(windowRect, drawableRect{top:82,height:1758})`。日志 `[pad-top] init top=82 win=browser1`。
- 新增 `applyPadWindowRect(windowClass, status)`：平板 + 普通模式时，用与 `onPadWindowStageCreate` 相同的公式算 windowBound（`top = windowRect.top + statusBarHeight`，`height = drawable + top - statusBarHeight`；`status===FULL_SCREEN` 则 top=0），调 `nativeContext.OnWindowRectChange(xcomponentId, bound, 0)`；日志 `[pad-top] applyRect top=82 h=1758 w=2800 fs=0 win=browser1`。调用点：`windowStatusChange`、平板块 `avoidAreaChange(TYPE_SYSTEM)`、`loadContent` 后延迟 800ms / 2000ms 各一次（幂等兜底）。
- `avoidAreaChange(TYPE_SYSTEM)`：额外同步 `storage.statusBarHeight`、`displayAdapter.setStatusBarHeight`、`sdk>=20` 的 `OnAvoidAreaChangeCallback(tp)`，再 `applyPadWindowRect`。
- r62 的 `bpcFsActive`/`bpcSafeTopPx` 写入保留（诊断/以后用）。

### 2. `web_engine/src/main/ets/adapter/AppWindowAdapter.ets`
- 新增 `applyPadTopRect(windowClass, id, full)`：平板 + 普通模式时，用 `abilityManager.getProxy(id).getWindowId()` 拿 browserN，算 `top = full ? 0 : TYPE_SYSTEM.top`，`height = fullHeight - top`，调 `nativeContext.OnWindowRectChange`；日志 `[pad-top] appRect top=0|82 h=… fs=1|0 win=browser1`。
- `setFullscreen(id)`（B 站视频全屏）：先 `applyPadTopRect(..., true)` → Chromium 内容铺满整窗（不再留 82px 条）。
- `unMaximize(id)`（退出全屏/还原）：先 `applyPadTopRect(..., false)` → 内容恢复下移 82px。

### 3. 页面（`NodeHandleWindow.ets` / `Index.ets`）
- 移除 r62 的根 Stack `.padding({top: getPadTop()})` 与 `bpcPadNormal/bpcSafeTopPx/bpcFsActive` props、`getPadTop()`（实测对 NodeContent 无效，避免误导/将来双重偏移）。
- **保留** 根 Stack `.backgroundColor(主题底色)`（WebNodeHandleWindow 的原生内容下移后，顶部 82px 由根 Stack 背景铺成主题底色，无需额外状态栏上色）。

### 4. 诊断日志
- `WebNodeHandleWindow.setDefaultBounds` / `WebWindow.setDefaultBounds` 新增 `[pad-top] setDefaultBounds statusBarHeight=… drawableTop=… drawableH=… win=…`。
- 原生 Adapter 仍会打 `OnWindowRectChange: ET_WINDOW_RECT_CHANGE(... pos, size)`（从 hilog 可见我们发的 0,82 / 2800×1758）。

## 三、asar / 版本 / 构建

- asar 不变（r62 的 50 补丁）：md5 `52b2586697c84c8fca652e943c9ffcd1` / 79,245,921 B；`verify_asar.py` PASS；HAP 内 asar md5 一致。
- 版本：`1.21.2.3123` / `102103123`（AppScope/app.json5）。
- 构建：`python3 scripts/build-signed.py --product default --build-mode release`（2026-12-28 19:33，首次 15s 失败=WebWindow 里 `xcomponentId` 大小写笔误 → 改 `xComponentId` 后重编 SUCCESS；`BUILD SUCCESSFUL`）。
- signed HAP：309,089,199 B / sha256 `a07f29333d16e2ab005c8c07537412d936d872ee3fdb9904ba371a013878db3f`
- unsigned HAP：307,463,187 B / sha256 `0a54531d37d5f9b6426c386f3145e74f6de690ef1fd55bfc2924171c8d14920d`
- 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3123-{signed,unsigned}.hap`；未上传 GitCode 发行版（待验）。

## 四、待主人平板验证（r63）

1. 平板普通模式：主页/播放窗/直播窗/外链窗口顶部整体下移 38.6vp（82px），B 站顶栏/标题不再被状态栏压住；状态栏区域=主题底色（深色 #17181A/浅色 #FFFFFF），无白线。
2. 视频全屏：顶部不留 82px 条（`AppWindowAdapter.setFullscreen` → top=0）；返回退出全屏后恢复下移。
3. r62 已验项回归（右键菜单、进度条、外链三键）。
4. 日志：`[pad-top] init top=82 win=browser1`、`[pad-top] setDefaultBounds statusBarHeight=82 drawableTop=82 drawableH=1758 win=browser1`、`[pad-top] applyRect top=82 h=1758 w=2800 fs=0 win=browser1`、全屏时 `[pad-top] appRect top=0 h=1840 w=2800 fs=1`、退出 `appRect top=82 … fs=0`；原生 `OnWindowRectChange … pos:(0, 82) size:(2800X1758)`。

## 五、风险 / 后续

- 如果 `OnWindowInitSize`/`OnWindowRectChange` 也不能移动 Chromium 内容（可能性存在：NodeHandle 直接绑定窗口表面），则说明 CPF NodeContent 链路完全不支持内容 inset；下一步只剩「页面 DOM 注入（给 position:fixed 的顶栏单独抵消）+ 状态栏背景」或在界面里主动隐藏状态栏/用非全屏窗口。看 r63 日志与截图再定。
- 多窗口形态（非单窗口）下，播放窗/直播窗/外链窗是独立 ability：`WebNodeHandleWindow.setDefaultBounds` 仅对 `browser1` 调 `OnWindowInitSize`，这些窗口仍可能压在状态栏下；单窗口模式（当前主人日志里的模式）所有 surface 都在 browser1 内，随主窗一起下移。若主人验证多窗口也要，再对非主窗补 `OnWindowInitSize`/`applyPadTopRect`。
- 全屏/还原依赖 `AppWindowAdapter.setFullscreen` 与 `unMaximize` 被调用（日志已证实 B 站全屏进/出会走这两个入口；本机 maximize(ENTER_IMMERSIVE) 显示 not supported，但钩子仍执行）。
- 如果全屏时 `setFullscreen` 在其他入口被调用（如窗口最大化）会误设 top=0；本机该平台不支持 immersive maximize，目前看只有 B 站全屏会走。
