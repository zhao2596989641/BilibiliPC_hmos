> **实施进度（22:0x 更新）**：r68 修正（待验）：卡片长按直接弹三点菜单（不再只显示三点）；精选页搜索框 92px 与小窗按钮左右等距；自由多窗↔普通模式切换实时同步 `bpcPadNormal` 并 1px 抖动刷新 Chromium viewport（density 2.125↔1.8 溢出/紧缩）；CPF 补发 `window/visibleChange` 修 PiP 返回反暂停。详见 `docs/sessions/2026-12-28-r68-freemulti-pip-cardmenu.md`。

> **实施进度（21:3x 更新）**：r67 触控与 UI 修正（待验）：preload `touch-mobile-v5`（PiP 返回恢复、隐藏分割线/置顶/搜索框右移、触控 hover 屏蔽、卡片长按显示稍后再看/三点、视频页长按 3x、精选页双击暂停+长按 3x、直播 iframe 竖滑亮度/音量+双击暂停）。输入源按 `pointerType`/`firesTouchEvents` 严格分流。详见 `docs/sessions/2026-12-28-r67-touch-mobile-ui-fixes.md`。另记录 DPI 变化越界/黑边待复现（TASKS r68 待办）。

> **实施进度（20:5x 更新）**：r66 平板 UI（待验）：① 全屏视频隐藏状态栏+底部导航条；② 平板普通模式隐藏系统三键 + 网页三键占位 display:none（所有页面）；③ 播放页小窗按钮改 Chromium 原生画中画（仅平板普通模式）。详见 `docs/sessions/2026-12-28-r66-pad-ui-pip-sysbars.md`。

> **实施进度（20:2x 更新）**：r65 平板验通过 ✓ 顶部避让专项结束（根容器 padding 重新启用 + 原生矩形只负责 size 1758；全屏标志 `AppStorage.bpcPadFs`）。发行版未上传（主人指示）。详见完结交接 `docs/HANDOVER-2026-12-28-pad-top.md` 与 `docs/sessions/2026-12-28-r65-pad-top-padding-fix.md`。

> **实施进度（20:0x 更新）**：r64 实测半成功（rect 只生效 size、pos 不生效）→ CPF-Chromium 源码确认 NodeHandle 原生节点是 `ARKUI_NODE_XCOMPONENT`（位置尺寸归 ArkUI 布局）、`UpdateBoundsChanges` 只改 Chromium bounds；且发现 r62 `bpcFsActive` 按 FULL_SCREEN 初始化为 true → 根容器 padding 从没生效（r62「ArkUI padding 无效」结论错误）。r65：页面根 Stack padding-top 重新启用（bpcPadNormal/bpcSafeTopPx/bpcPadFs 全局标志）+ 保留 r64 原生矩形。详见 `docs/sessions/2026-12-28-r65-pad-top-padding-fix.md`。

> **实施进度（19:4x 更新）**：r63 平板实测仍无效；r63 日志实证 r63 没测到 top=82（主窗启动即 FULL_SCREEN=1 → applyRect 三次 top=0；OnWindowInitSize(82/1758) 被 widget 创建后回放的 pending 全窗 rect/size 覆盖）→ r64 修正：`padTopInset()`（状态栏高度 + 视频全屏独立标志 AppStorage.bpcPadFs_<xcomponentId>）、applyPadWindowRect 去 status 参数、windowSizeChange/windowRectChange/WINDOW_SHOWN 回调带 inset、AppWindowAdapter 写标志。详见 `docs/sessions/2026-12-28-r64-pad-top-native-rect-fix.md`。

> **实施进度（19:5x 更新）**：r62 平板验——右键菜单/菜单关闭/进度条/外链三键已通过；顶部避让仍无效（ArkUI 根 Stack padding 对 NodeContent 无效）→ r63 改原生窗口内容矩形（`storage.statusBarHeight=82` → `OnWindowInitSize` drawableRect 下移 + `OnWindowRectChange`；`AppWindowAdapter` 全屏→top 0、退出→top 82）。详见 `docs/sessions/2026-12-28-r63-pad-top-native-rect.md`。

> **实施进度（18:4x 更新）**：r62（`1.21.2.3122`，已出包待验）：修 r61 平板反馈 5 项——preload 手势 v4（滑动不再误触长按右键菜单；菜单打开时点别处可关）、底部避让 CSS 注入重试（进度条抬高）、平板普通模式顶部避让（NodeHandleWindow/Index 根 Stack 整体 padding-top + 背景铺满，全屏归 0）、外链窗口 `.ohos-window-btn` 隐藏。详见 `docs/sessions/2026-12-28-r62-pad-fixes.md`。

> **实施进度（09:3x 更新）**：r60（1.21.2.3120，未出包）按主人指示**回退到 r55**（r56–r59 的平板避让壳层实验全部撤销），并在 r55 上修两个 bug：① 竖滑音量/亮度时同时左右滑不再带动进度条（preload 手势 v3：锁轴 >12px 主轴即锁、竖向锁定后捕获拦 touchmove、双指清空手势）；② 非全屏播放器底部控制条避让小横条（WebAbility 平板块直接读 TYPE_NAVIGATION_INDICATOR 底 59px → AppStorage.bpcBottomAvoidPx → /touch state bottom → r55 的 --bpc-bottom-avoid CSS）。r55 已验：输入源严格分流、单击延迟 320ms 判双击、全屏返回退全屏、全屏 HUD、状态栏显示。待做：HDR（下一轮）、触屏 UI hover-only 控件/进度条 touch 拖动、长按倍速、点击后光标 hover 等；详见 `docs/sessions/2026-12-28-r60-revert-r55-fixes.md`。

# 触屏适配规划（r49+）· 视频页触摸手势 + 触屏 UI

> 2026-12-27 起稿。基线：r48（1.21.2.3108，deviceTypes = 2in1 + tablet；release 构建）。
> 主人的要求：触屏时视频页要「手指点一下出现播放窗 UI、再点一下关闭；双击播放/暂停；两侧上下滑调音量/亮度」；和现在的键鼠完全不一样。让用 MCP 找鸿蒙「既有触屏又用键鼠的软件」专门的 API，然后写规划。

## 0. 现状（已验证/已知）

- **触摸事件已经到 Chromium**：平板 hilog 里有 `[multiinput] NodeHandle OnTouchEvent event: EventType::kTouchPressed / kTouchReleased`（`ui/ozone/platform/ohos/host/ohos_event_source_node_handle.cc`）→ 网页层能收到 pointer/touch 事件。前端对页面点击/滑动的映射「已比较完善」。
- 渲染面：`WebWindow.ets` / `WebWindowNode.ets` / `WebSubWindow.ets` 用 **`XComponent(SURFACE)`**（壳层已有 ArkUI `PanGesture/PinchGesture/TapGesture` → `MultiInputAdapter.OnPanEvent/OnPinchEvent` → native 的既有手势通路，别乱动）。
- 缺的：**触屏专属的视频播放器手势**（tap 显隐 UI / 双击播放暂停 / 两侧竖滑亮度音量）与触屏 UI（hover-only 控件触达、进度条 touch 拖动）。
- 键鼠（2in1 / 平板外接）保持现状，不能被触摸逻辑影响。

## 1. 鸿蒙官方能力（MCP 调研）

| 能力 | API / 配置 | 要点 | 我们用不用 |
|---|---|---|---|
| **鼠标左键/轴事件→触摸事件**（「只做了触控、又要支持键鼠」的正解） | `easy_go.json` 第二层 `multiModalInputOptions.mouse2TouchEventMode`（**API 26.0.0+**）；`module.json5` 的 `easyGo` 字段指向该 profile；第一层按设备 `common / phone / 2in1 / tablet`；取值 `all` / `xcomponentAndWebOnly` / `disabled` | 把鼠标左键点击/滑动、滚轮转成触摸事件给应用，「像手机上点击滑动」；可只对 tablet 开、2in1 关 | ✅ 用：`tablet` → `xcomponentAndWebOnly`（本应用整窗是 XComponent，鼠标也当触摸）；`2in1` → `disabled`（保持桌面键鼠） |
| 鼠标右键→长按 | `easy_go.json` 第二层 `contextMenuOptions.rightMouse2LongPress` + `needTransferComponent`（**API 26.0.1+**） | 右键变长按 | 备选（触屏手势里若做长按倍速可配合；暂不用） |
| 输入设备热插拔 | `@kit.InputKit` `inputDevice.getDeviceList()` / `getKeyboardType()` / `on('change')` | 判断有没有物理键盘/鼠标接入 | 可选（P3）：接/拔键盘切「触屏/键鼠」提示或模式 |
| **窗口亮度** | `window.Window.setWindowBrightness(value)`：0~1，`-1` 恢复系统亮度；`setWindowKeepScreenOn` | 窗口级亮度（不改系统亮度） | ✅ 左侧上下滑 → 调它 |
| 音量 | 三方**不能**直接改系统音量：用 `AVVolumePanel`（ArkUI 音量面板组件）或 `audioVolumeManager.setAppVolumePercentage(0-100)`（**应用音量**，API 19+，需 `APP_INDIVIDUAL` 音量模式）；`on('streamVolumeChange')` 监听 | 系统音量只能经音量面板 UI 改；应用音量只影响本 app | ✅ 右侧上下滑 → 优先 **应用音量**（不进系统托盘那种）；备选 AVVolumePanel |
| 交互归一 / 手势 | ArkUI `TapGesture`/`PanGesture`/`PinchGesture`/`onTouch`；`GestureEvent.sourceType / sourceTool` 区分手指/鼠标；`onGestureRecognizerJudgeBegin` 手势冲突 | 同一组件可同时响应触屏/鼠标/键盘 | 手势在网页层做（preload）；壳层 ArkUI 手势保留现状 |
| 系统手势 / 沉浸式 | `setWindowSystemBarEnable` / `setSpecificSystemBarEnabled` 隐藏状态栏导航条；系统**边缘返回手势应用禁不掉**（只能避让；游戏类「底部上滑两次才生效」是系统行为） | 全屏视频时别让手势区贴着屏幕边缘 | ✅ 手势区左右各内缩 ~5–8% 边距 |

参考链接：
- 鼠标/easy_go：[支持鼠标输入事件](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-interaction-development-guide-mouse)（`mouse2TouchEventMode` 表、`contextMenuOptions`）
- 输入设备：[输入设备开发指导](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/inputdevice-guidelines)
- 亮度：[窗口亮度控制](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/brightness-control)（`setWindowBrightness`）
- 音量：[播放音量管理](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/volume-management)（系统/应用/音频流音量、AVVolumePanel）
- 多设备交互 / 交互归一：[多设备交互（最佳实践）](https://developer.huawei.com/consumer/cn/doc/best-practices/bpta-multi-interaction)
- 手势判定（视频页示例：点击/双击/长按/上下滑调亮度/左右滑调进度）：[手势冲突与判定](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-gesture-events-gesture-judge)
- `module.json5` `easyGo` 字段：[module配置文件](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/module-configuration-file)

## 2. 设计（三层）

### 2.1 网页层：preload 新 snippet「touch-gestures」（主实现）

- 作用域：`player.html`（播放窗 / 主窗内嵌播放页）；只对 `pointerType === 'touch' | 'pen'` 生效，**鼠标/键盘路径零改动**。
- 命中过滤：pointerdown 目标 `closest()` 命中控件区（控制条 `.bpx-player-control-*`、按钮、进度条、弹幕栏、音量按钮、设置面板等）就放行；
- 手势状态机：
  - `down`：记 (x0,y0,t0)、pointerId；
  - `move`：位移 > 阈值(≈10px) 判方向 —— **竖** → 亮度(左半 x<W/2) / 音量(右半)；**横** → 进度快进/快退（P4 可选）；
  - `up`：位移小且 dt<250ms → **tap**：切换播放器 UI 显隐；300ms 内同区第二次 tap → **双击**：播放/暂停（居中图标反馈）。
  - `cancel`/多指：放弃。
- 与 B站桌面网页冲突：桌面播放器有 mousemove 显控制条、click 等逻辑 —— 触屏路径要在 **capture 阶段** `preventDefault/stopImmediatePropagation`，并只对 touch 生效；视频区 `touch-action: none`（别加全页）。是否已有 touch 处理 → **P0 实测**。
- HUD（web DOM overlay）：亮度/音量条（左/右竖条或中间圆环）、双击 ▶/⏸ 图标、seek 秒数、倍速；~800ms 淡出。开关：`localStorage.__bili_touchgesture_off='1'`（调试）。

### 2.2 壳层（ArkTS）能力

- 亮度：`AppWindowAdapter` 新 `setBrightness(id, value)` → `getWindow(id).setWindowBrightness(value)`；0~1；退出播放器窗口/退出全屏恢复 `-1`（或记原值）。
- 音量：**优先 应用音量** `audioVolumeManager.setAppVolumePercentage(0-100)`（只影响哔哩哔哩，符合视频 App 内滑动直觉；需确认 `APP_INDIVIDUAL` 模式设置）；备选 `AVVolumePanel`（系统音量面板，ArkUI overlay，观感系统级但要叠在网页上）。
- **通路（P0 要先摸清）**：web(preload) → Electron main → ??? → ArkTS。
  - 已知：`window/setFullScreen` 走 main → `win.setFullScreen` → CPF native → JS binding（`AppWindow.SetFullscreen`）→ ArkTS；native→ArkTS 是固定绑定表（`web_engine/src/main/ets/jsbindings/*`），**加新项要动 native（做不了）**；
  - 候选：① 看 `JsBindingUtils.bindFunction` 能否被 native 按字符串动态调（能的话只加 ArkTS 侧）；② `CommandType`/`nativeContext` 有无可复用指令；③ 文件桥（r44 的 `AutoStartFile` 已用：ArkTS 落盘、preload 拦截 IPC 读文件）——**最差兜底**（延迟/轮询，丑但通）；④ 其他正路。→ 调研结论写进 session。

### 2.3 easy_go 配置

- `electron/src/main/module.json5` 加 `"easyGo": "$profile:easy_go"`（仅 entry 模块；API 23+ 支持该标签）。
- `electron/src/main/resources/base/profile/easy_go.json`：
```json
{
  "common": {},
  "tablet": { "multiModalInputOptions": { "mouse2TouchEventMode": "xcomponentAndWebOnly" } },
  "2in1":    { "multiModalInputOptions": { "mouse2TouchEventMode": "disabled" } }
}
```
- 效果：平板（触屏或鼠标）都是触摸语义（tap/doubletap/拖滑）；PC 键鼠不变。
- 风险：平板上用鼠标会失去 hover / 右键是鼠标事件（转触摸只针对左键/轴）→ 实测再定是否保留。

## 3. 分期与验收

### P0 调研 + 实测（先做）
- 平板装 r48：实测现在点视频/拖进度/滑动是什么行为（B站桌面 web 也许自带 touch 处理）；抓 hilog 看 `OnTouchEvent` 与 Chromium 反应。
- 查 player 页 DOM：`<video>` 容器、控制条 class、全屏/剧场/小窗结构（从 `player.*.css/js` 提取）。
- 查通路：preload→main→ArkTS 亮度/音量怎么接（见 2.2）。
- 验证：`easyGo` 字段 + easy_go.json 能否过 hvigor 构建（先本地试编）。
- 确认 `setAppVolumePercentage` 可用性 / 是否需要切 `APP_INDIVIDUAL`。

### P1 preload 手势 v1（touch-gestures）
- tap 显隐播放窗 UI；双击播放/暂停；左半竖滑亮度、右半竖滑音量；HUD；`__bili_touchgesture_off` 开关。
- 验收（平板）：4 项手势都灵；滚动页面/点弹幕/点按钮不误触；PC 键鼠零影响。

### P2 壳层能力
- `setWindowBrightness` 桥 + 恢复；音量（应用音量 or AVVolumePanel）。
- 验收：滑动有实际亮度/音量变化；退出播放窗恢复亮度；系统音量键仍正常。

### P3 easy_go + 输入设备（可选）
- easy_go.json + module.json5 easyGo 生效；`inputDevice` 热插拔检测（接键盘→可提示快捷键/切模式）。
- 验收：tablet 触屏 + 鼠标；2in1 回归（hover/滚轮/快捷键/触控板不变）。

### P4 扩展（后续）
- 横滑 seek、长按倍速、下滑最小化、双击边缘快进 10s；触屏 UI（hover-only 按钮、进度条 touch 拖动、列表 hover 操作触屏可见）。

## 4. 风险 / 待确认

- B站桌面 web 对触摸可能已有自己的处理 → 与我们的 tap/doubletap 抢事件（P0 先看）。
- 系统边缘返回手势会抢左右侧滑动 → 手势区避开屏幕边缘（左右内缩、上下也留边）。
- 亮度是窗口级且多窗口（主窗 + 播放窗）：要按视频所在窗口设置并在退出时恢复。
- 系统音量三方改不了 → 应用音量 vs 系统音量取舍（主人定）。
- `easy_go` 是静态按设备类型配置，不能随"是否接鼠标"动态切。
- 长按选择/文本菜单、双击缩放（dblclick zoom）等触摸态默认行为要压掉。
- **通路未定**（preload→main→ArkTS）——是最关键的不确定项。

## 5. 交付物

- asar 新补丁 `touch-gestures`（preload snippet）+ HUD 样式；壳层 `AppWindowAdapter.setBrightness` + 音量桥；`easy_go.json` + `module.json5` `easyGo`；docs/session。

## 6. 主人 2026-12-27 20:44 的 5 条决定/补充

1. **音量走系统音量**（AVVolumePanel；不是应用音量）。
2. 手势区左右内缩（避开系统边缘返回手势）——OK。
3. **系统返回事件（关键）**：Electron 前端里如果不专门适配，系统返回后极大概率是整个软件退出，而不是返回上一级。
4. **UI/三键**（后面几轮做）：平板（非自由多窗、非电脑模式）不需要三键 → 三键避让要单独适配；部分平板有「自由多窗 / 电脑模式」，行为接近 PC，切电脑模式时三键仍要显示。平板形态/状态（普通 / 自由多窗 / 电脑模式）鸿蒙应有专门 API → 后续轮次判定处理（UI 总归比壳体/后端简单，先做基础功能）。
5. **托盘/生命周期**（放待办，等主人通知再做）：有些平板只有普通形态/自由多窗、没有托盘 → 注意生命周期，别清了后台还赖着不走；电脑模式有托盘，按 PC 方式适配。可能鸿蒙本身有处理 → 先不做，只记 TODO。

## 7. P0 调研结论（2026-12-27）

### 7.1 系统返回（已加兜底，待真机验）

- 代码事实：
  - 页面层 `electron/src/main/ets/pages/Index.ets` / `NodeHandleWindow.ets` 都是 `@Entry`，都有
    `onBackPress(): boolean { this.nativeContext.OnBackToLastPage(this.xComponentId); return true; }`
    （CPF 模板自带）。`OnBackToLastPage` 定义在 `web_engine/.../interface/CommonInterface.ts`（ArkTS→native）；
    Chromium OHOS 有对应 `PlatformWindowDelegate::OnBackToLastPage()`（`ui/platform_window/platform_window_delegate.*`）。
  - `UIAbility.onBackPressed()`（API10+；2in1 13+ / tablet 12+）：targetSdkVersion≥12 时**默认返回 true → UIAbility 移到后台**
    （用户体感＝退出）；targetSdkVersion<12 默认 false → 销毁。官方「应用退出」文档有说明。
  - 目前 WebAbility / WebBaseAbility **没有** 覆写 `onBackPressed`（=靠默认）。
- 本轮加：`WebAbility.onBackPressed()` 覆写（r49）：打 `[back] WebAbility.onBackPressed xcomponentId=…`，调
  `nativeContext.OnBackToLastPage(this.xcomponentId)`，`return true`（不销毁/不移后台）——作为页面层 onBackPress 没被回调时的兜底。
- 待真机确认（平板，返回手势/返回键）：看 hilog 里有没有 `[back] WebAbility.onBackPressed` 或页面层 `onBackPress`（模板会打 log）；
  `OnBackToLastPage` 是否真的触发网页历史后退（Chromium 侧 OnBackToLastPage 返回值语义）；历史栈为根时行为（当前：消费掉、什么都不发生？要不要改成最小化/回首页，待定）。
- ⚠ 若页面层与能力层都会被回调 → 不能双重后退（本兜底只在页面层没消费时才会被系统调到，理论不重复）。

### 7.2 亮度 / 音量（MCP 文档）

- 亮度：`window.setWindowBrightness(value)`（0~1，-1 跟随系统）——窗口级；退出播放窗/退全屏要恢复 `-1`。
- 音量（**系统音量**）：官方明确「应用无法直接调节系统音量」，只能通过 **`AVVolumePanel`**（ArkUI 组件，`@kit.AudioKit`；
  `volumeLevel` 为 @Prop，「通过音量面板设置的音量值」，可设位置 `volumeParameter.position`）。→ 壳层要在 ArkUI 页面挂 AVVolumePanel 覆盖层，
  由滑动手势驱动 `volumeLevel`（min/max 用 AudioVolumeGroupManager 取）；显示/隐藏由状态控制。
- **通路（P0 未完全定）**：web(preload) → Electron main → ArkTS。已确认没有现成的 JS→ArkTS 直连；
  native→ArkTS 绑定表是固定的。可行兜底：**文件桥**（r44 AutoStartFile 已验证 preload 能读 `/data/storage/el2/base/cache/…`）：
  preload/main 写命令文件（如 `.bpc-touch-cmd.json`：seq/type/value/wid），ArkTS 侧定时器（~50ms）读 → 执行。
  待 P1 实施时定周期/性能；或找更好的现存通道（→ 后续）。

### 7.3 其它代码事实

- 渲染面 `XComponent(SURFACE)`（WebWindow.ets / WebWindowNode.ets / WebSubWindow.ets）；壳层已有 ArkUI `PanGesture/PinchGesture/TapGesture`
  → `MultiInputAdapter.OnPanEvent/OnPinchEvent` → native（已有手势通路，别抢）。
- `webContents.canGoBack/goBack/clearHistory` 等 Electron API CPF 文档标「支持」（网页历史后退可用）。
- player 页 DOM（`render/assets/player.38376ca7.js/.css`）：`.bpx-player-container`、`.bpx-player-video-wrap`、`.bpx-player-control-wrap`、
  `.bpx-player-control-bottom*`、`.bpx-player-progress-area`、`.bpx-player-ctrl-btn`、`.bpx-player-video` 等；
  控制条显隐有 `mouseenter/mouseleave`（`.bpx-player-control-wrap`）+ 状态 ref（Vue），触摸要另行接管（P1 详设）。
- easy_go 配置（MCP）：`module.json5` 加 `easyGo` 字段（只允许 entry 模块，API 23+ 支持该标签）→ 指向 profile json；
  两层：设备类型 → `multiModalInputOptions.mouse2TouchEventMode`（all/xcomponentAndWebOnly/disabled）+ `contextMenuOptions`（右键转长按，26.0.1+）。
  计划：tablet `xcomponentAndWebOnly`、2in1 `disabled`（P3 再做，避免和 P1 手势一起上难定位）。
