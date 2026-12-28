# 交接：平板「顶部状态栏避让」问题 —— 已解决（r65 验证通过，2026-12-28 20:2x 交接；发行版未上传）

> 给接手对话：这个专项**已经做完**（r62 的 4 项 + 顶部避让全部通过平板实测）。本文件是完结交接：最终方案、踩过的坑、还剩什么。
> 代码基线：`bilibili_PC` 仓库 main `4398841`（r65，`1.21.2.3125`）；完整过程见 `docs/sessions/2026-12-28-r{62,63,64,65}-*.md` 与 `docs/HANDOVER-2026-12-27.md`。
> 项目路径：`/storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC`（工作区根是 `.../bilibili_hmos`）。git 要用 `HOME=/storage/Users/currentUser PATH=/storage/Users/currentUser/.harmonybrew/bin:$PATH`，远端 `gitcode main`。
> 设备：平板 `59LYD25814200552`（MatePad，`tablet`，2800×1840，density 2.125，API 26）；安装/日志在主人 PC 终端 `hdc -t 59LYD25814200552 …`（DSH 沙箱里 hdc 无目标）。

## 一、最终效果（主人 20:1x 确认「好好好！终于好了」）

- 平板 **普通模式**（`isPadNormalModel()===true`）：主页 / 播放窗 / 直播窗 / 外链普通网页 **顶部整体下移 82px（38.6vp）**，B 站顶栏不再被状态栏压住；状态栏保持显示、透明，其区域显示根容器主题底色（深色 `#17181A` / 浅色 `#FFFFFF`）。
- 内容底边仍是 1840（铺到屏幕底），**底部不再空 82px**；底部小白条后面是内容/背景（与 r55 的扩展显示一致）；非全屏播放器控制条仍由 preload CSS `--bpc-bottom-avoid`（27.8 CSS px）抬高避让小横条（r55/r60/r62 已验）。
- 视频全屏：`AppWindowAdapter.setFullscreen` → `AppStorage.bpcPadFs=1` → 页面 padding 归 0 + 原生 rect `top=0,h=1840` → 铺满；退出 `unMaximize` → `bpcPadFs=0` 恢复。**（r65 当天日志里还没有实际进出全屏的 `appRect` 记录，建议顺手验一眼；异常看 `[pad-top] appRect`/`windowStatus=`。）**
- 2in1 / 自由多窗 / 电脑模式：`bpcPadNormal=0` / `isPadNormalModel()!==true` → 不避让（保持原样）。
- r62 已验 4 项（preload 手势 v4 防误触右键菜单/菜单点外关闭/进度条抬高/外链 `.ohos-window-btn` 隐藏）不回退。

## 二、最终方案（现在的代码怎么工作）

三块配合，缺一不可：

### 1) 数据源（`web_engine/src/main/ets/ability/WebAbility.ets`）
- `onWindowStageCreate` 在 `loadContent` **之前**（仅 `deviceType==='tablet' && isPadNormalModel()===true`）同步读 `getMainWindowSync().getWindowAvoidArea(TYPE_SYSTEM).topRect.height`（本机 82）：写 `AppStorage.bpcPadNormal=1`、`AppStorage.bpcSafeTopPx=padTopInitPx`、`displayAdapter.setStatusBarHeight()`、本窗口 `storage.statusBarHeight=82`（→ `WebNodeHandleWindow.setDefaultBounds()` 的 `OnWindowInitSize` drawableRect = `top 82 / h 1758`）。
- 平板块的 `avoidAreaChange(TYPE_SYSTEM)` 会更新 `bpcSafeTopPx`/`storage.statusBarHeight`/`displayAdapter` 并 `applyPadWindowRect(data)`。
- 视频全屏标志：`AppStorage.bpcPadFs`（**全局 key**，0/1；初始在 loadContent 前置 0）。

### 2) 位置：ArkUI 根容器 padding（`electron/src/main/ets/pages/NodeHandleWindow.ets` 与 `Index.ets`）
- 页面根 `Stack` 加 `.padding({ top: this.getPadTop() })`；
- 三个 `@StorageProp`：`bpcPadNormal` / `bpcSafeTopPx` / `bpcPadFs`；
- `getPadTop()`：`padNormal===1` → `this.getUIContext().px2vp(padFs===1 ? 0 : safeTopPx)`；其它形态 → 原 `getStatusBarHeight()`（本机 0）。
- 原理：NodeHandle 链路的 Electron 原生节点是 **ArkUI 的 XComponent**（`ARKUI_NODE_XCOMPONENT`，见下），由 ArkUI 布局——根 Stack padding 把 `Row`（100%×100%）挪到 y=82、高 1758，Row 里的 XComponent 跟着落到 y=82。

### 3) 尺寸：原生窗口内容矩形（`WebAbility` + `AppWindowAdapter.ets`）
- `WebAbility.padTopInset(windowClass)`：平板+普通模式且 `AppStorage.bpcPadFs !== 1` → `TYPE_SYSTEM.topRect.height`（82），否则 0。
- `applyPadWindowRect(windowClass)` 用 `OnWindowRectChange(xcomponentId, {left, top: windowRect.top+topInset, width, height: fullH-topInset}, 0)` → 本机 `{pos:(0,82), size:2800×1758}`（**其实只有 size 被 native 采用**，pos 不移动 XComponent——见坑 3；带上无害）。
- `windowSizeChange` / `windowRectChange` / `windowEvent WINDOW_SHOWN` 三个回调发给 native 的 `OnWindowSizeChange`/`OnWindowRectChange` 也一律 `top += inset, height -= inset`（启动时这些事件会 pending 到 widget 创建后回放，漏了会把 rect 覆盖成全窗）。
- `AppWindowAdapter.applyPadTopRect(windowClass, id, full)`：`setFullscreen`→写 `bpcPadFs=1` + `OnWindowRectChange top=0,h=1840`；`unMaximize`→`bpcPadFs=0` + `top=82,h=1758`。

### 4) 背景
- 窗口保持 `setWindowLayoutFullScreen(true)`（沉浸布局）+ 状态栏可见（`setSpecificSystemBarEnabled('status', true)`）+ 系统栏透明（`setWindowSystemBarProperties` `#0000FF00`）。
- 页面根 `Stack` 持 `backgroundColor(主题底色)`（`initialBackgroundColor`/`backgroundColor_`，Electron 主题推 `updateStyle`）→ 顶部 82px 带 = 主题色，状态栏图标叠加其上，无缝。

**结果自检（r65 日志关键行）**：`[pad-top] applyRect top=82 h=1758 w=2800 inset=82`；`OnWindowRectChange … pos:(0, 82) size:(2800X1758)`；`OnBoundsChanged … new size: 2800x1758`；视口 `viewPortWidth: 1318 viewPortHeight: 828`（=1758÷2.125，不再是 1318×866）。

## 三、踩过的坑（别再踩）

1. **本机 `isSystemModePc='true'`** → CPF 自带 `onPadWindowStageCreate()`（平板避让的正牌逻辑）被跳过；`WebNodeHandleWindow.setDefaultBounds` 的 `statusBarHeight` 本来恒 0。别指望它，自己读 `TYPE_SYSTEM`。
2. **非自由窗口下的主窗口启动即 `WindowStatusType.FULL_SCREEN(1)`**（MCP《window-mode-overview》；`windowStatusChange` 全程不触发，只有最小化时见过 `windowStatus=3`）。**不能用 `getWindowStatus()===FULL_SCREEN` 判「视频全屏」**——r62 的 `bpcFsActive` 和 r63 的 `applyPadWindowRect(status)` 都栽在这（r62 根容器 padding 恒 0 的元凶；r63 applyRect 三次全 `top=0`）。值：1=FULL_SCREEN、2=MAXIMIZE、3=MINIMIZE、4=FLOATING、5=SPLIT_SCREEN。
3. **NodeHandle 链路（本机 `IsSupportNodeHandleFeature()`=true → `pages/NodeHandleWindow`）**：Electron 的原生节点是 `node_api->createNode(ARKUI_NODE_XCOMPONENT)`（`native_node_window.cc`），经 `OH_ArkUI_NodeContent_AddNode(node_content_, node_handle_)` 挂进 NodeContent；`SetNodeAttributes` 只设了 `NODE_ID`/`NODE_BACKGROUND_COLOR`/`NODE_FOCUSABLE`/`NODE_DEFAULT_FOCUS`/`NODE_RENDER_FIT(TOP_LEFT)`/`NODE_FOCUS_STATUS`——**没有 WIDTH/HEIGHT/POSITION** → 位置/尺寸由 ArkUI 布局（父容器 padding）决定。`NodeToplevelWindow::OnWindowRectChangeEvent → UpdateBoundsChanges(top,left,width,height)` 只是 `bounds_in_pixels_ = gfx::Rect{left,top,width,height}` + `Applied()`（→ `OnBoundsChanged`，改 Chromium 缓冲尺寸）；**`pos` 不会移动 XComponent**（r64 实测：内容 2800×1758 但从 y=0 开始、底部空 82）。
4. **r62「ArkUI 根容器 padding 对 NodeContent 无效」是错误结论**：r62 代码 `storage.setOrCreate('bpcFsActive', getWindowStatus()===FULL_SCREEN)` 在 `new LocalStorage` 后初始化——本机启动即 FULL_SCREEN → `fsActive=true` → 页面 `getPadTop()` 恒 `px2vp(0)`，padding 从没生效过。r65 改用 `bpcPadNormal`/`bpcSafeTopPx`/`bpcPadFs`（`@StorageProp`，AppStorage）+ 保留 r64 原生矩形（只管 size）就成功了。
5. **不能重发全窗 rect**：`windowSizeChange`/`windowRectChange`/`WINDOW_SHOWN` 的回调如果发全窗 `{top:0,h:1840}`，会把 `OnWindowInitSize` 的 drawable 覆盖成全窗（r63 日志实证）。现在统一带 inset。
6. **widget 创建晚于 `RunBrowser`**：`NodeWindowManager::HandleOriginWindowEvent` 在 widget 未创建时把事件放 `pending_events`（r64 日志 19:44:56 一堆），widget 创建（`NodeToplevelWindow::OnCreateWindow`）后回放；所以启动阶段所有 rect 事件要一致带最终值。
7. 事件枚举（libadapter 反汇编核对）：`ET_WINDOW_SIZE_CHANGE=3`（**NodeToplevelWindow 不处理**，日志 `unknown event type: 3`）、`ET_WINDOW_CHANGE=4`、`ET_WINDOW_RECT_CHANGE=5`、`ET_WINDOW_STATUS_CHANGE=6`、`ET_WINDOW_CAPTION_BUTTON_RECT_CHANGE=7`、`ET_BACK_TO_LAST_PAGE=10`。
8. CPF Chromium 源码可查：gitcode `CPF-Chromium/chromium` 分支 `v144-openharmony`，`ui/ozone/platform/ohos/host/node_handle/`（`node_toplevel_window.cc`、`native_node_window.cc`、`node_toplevel_pad_window.cc`、`ohos_window.cc`、`node_toplevel_pc_window.cc` …）。取文件 API（本机 curl 可用）：`https://api.gitcode.com/api/v5/repos/CPF-Chromium/chromium/contents/<path>?ref=v144-openharmony`（返回 base64 JSON）。
9. `AppStorage.bpcPadFs` 是**全局** key（页面 `@StorageProp` 要静态 key）。平板普通模式=单窗口（`window_pcmode_switch_status=false` → `isPadNormalModel()` true → 只有 `browser1`，视频/直播/外链都是主窗内 surface）→ 可接受；多窗口（自由多窗/独立 ability）不做避让，若以后要做需把标志按窗口分 + 每个窗口各自 apply。
10. `isPadNormalModel()` = `deviceType==='tablet' && !windowPcmodeSwitchStatus`；`window_pcmode_switch_status` 由设置监听写入 `ContextAdapter`。
11. 其他已验别动：r53 系统返回文件桥、r55 手势输入源分流/全屏返回退全屏/HUD、r62 手势 v4/外链三键隐藏、r61 HDR 桥接。

## 四、涉及文件 & 相关提交

- 壳：`web_engine/src/main/ets/ability/WebAbility.ets`、`web_engine/src/main/ets/adapter/AppWindowAdapter.ets`、`web_engine/src/main/ets/components/WebNodeHandleWindow.ets`（`setDefaultBounds` 的 `OnWindowInitSize` + 日志）、`web_engine/src/main/ets/components/WebWindow.ets`（同）、`electron/src/main/ets/pages/NodeHandleWindow.ets`、`electron/src/main/ets/pages/Index.ets`。
- asar 不变（50 补丁 `52b25866…` / 79,245,921 B；`verify_asar.py` PASS）。
- 提交：`3892355` r62（手势 v4/外链三键/顶部 padding 尝试）→ `0209737` r63（原生矩形）→ `a9823dc` r64（不再用 window status 判全屏 + 回调带 inset）→ `4398841` r65（回 padding + 原生 size + 全局 bpcPadFs）。
- 文档：`docs/sessions/2026-12-28-r62-pad-fixes.md`、`...r63-pad-top-native-rect.md`、`...r64-pad-top-native-rect-fix.md`、`...r65-pad-top-padding-fix.md`；`docs/DECISIONS.md` D-039~D-042；`docs/TOUCH_ADAPTATION_PLAN.md` §6/§7。

## 五、剩余可选（非阻塞）

- 视频全屏进出实际验证（`bpcPadFs` 切换）——若全屏后顶部仍留 82px 或退出不恢复：看 `[pad-top] appRect` 日志（`fs=1/0`）与 `bpcPadFs` 是否被 `setFullscreen`/`unMaximize` 调用；`setFullscreen` 只在该入口改标志（B 站全屏走它，r62 日志已证）。
- 冗余清理（可做可不做）：`windowStatusChange` 里的诊断日志、loadContent 后 800/2000ms 两次 `applyPadWindowRect` 兜底、`displayAdapter.setStatusBarHeight`（只影响 Electron `screen` 可用区，不参与避让）。**`bpcPadNormal`/`bpcSafeTopPx` 页面在用不能删**；`bpcFsActive`（r62 的 LocalStorage 版）r64 已删。
- 多窗口（自由多窗/独立播放窗/直播窗/外链窗）顶部避让：按主人要求「只做平板普通模式」，未做。
- 状态栏/系统栏颜色若想细微调整：`setWindowSystemBarProperties` 透明 + 根容器主题色已够；无单独上色算法（符合主人「元素壳整体下移、背景照常铺满」原话）。

## 六、构建 / 安装 / 日志 / 版本

```bash
cd /storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC
export HOME=/storage/Users/currentUser
export PATH=/storage/Users/currentUser/.harmonybrew/bin:$PATH
unset NODE_OPTIONS
python3 scripts/build-signed.py --product default --build-mode release > /tmp/build.log 2>&1
# 产物：electron/build/default/outputs/default/electron-default-{signed,unsigned}.hap
# 复制到 ~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-<ver>-{signed,unsigned}.hap（+ 更新 构建说明.md 顶部）
hdc -t 59LYD25814200552 install -r "/storage/Users/currentUser/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-<ver>-signed.hap"
hdc -t 59LYD25814200552 shell hilog > /tmp/pad-hilog.txt
grep -aE "\[pad-top\]|OnWindowRectChange|OnWindowSizeChange|OnBoundsChanged|SynchronizeVisualProperties|windowStatus=" /tmp/pad-hilog.txt | tail -40
```

- 版本规则 D-016：`versionName = 1.21.2.<4位>`，`versionCode = 1|021|0|<后4位>`；r65 = `1.21.2.3125` / `102103125`。改 `AppScope/app.json5`。
- r65 产物：signed 309,094,350 B（sha256 `57ec39016d20cd367f3647a803e7c3f2a3416d2224d8e6866c39b347e8c0b0ad`）、unsigned 307,466,231 B（`05e8d5877720a4eb82f4be05356dd46c136437ed6b49880e7eb9e532bf3cf3a7`）。
- GitCode 发行版：**未上传**（主人 20:2x 明确指示「先不上传 release」）。最新已上传发行版仍是 `v1.21.2.3121`（latest，仅 signed）。要上传时：`git tag v1.21.2.3125` → push tag → `POST /releases`（`release_status: "latest"`，D-025）→ `upload_url` 上传 signed（脚本模板 `/tmp/bpc_upload.py`，注意改 `TAG=`；PAT 见 `HANDOVER-2026-12-27.md`）。
- 构建耗时：本次 r65 2 min 44 s（release，正常范围 40s–6min）。
- 主人偏好：短/中任务不建 Timeline 树；简体中文；称「主人/本鲸鱼娘」；**先平板验、验过再上传发行版**。
