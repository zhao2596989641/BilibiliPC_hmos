# 2026-12-28 · r57 · 平板「非沉浸式布局 + 状态栏/底部小横条背景沉浸」

> 版本：`1.21.2.3117` / `102103117`（r57，release 构建）
> 触发：主人 23:56 发平板截图（r56 非沉浸式布局后）：
> ① 上方状态栏和软件交界处有白分隔线、左侧（页面背景）颜色跟状态栏颜色「不沉浸」；
> ② 虽然非沉浸态 OK，但下方小横条要做**扩展显示区域**（MCP 里有）。

## 一、MCP 核对（关键条目）

- 《窗口沉浸式》最佳实践（bpta-multi-device-window-immersive）：
  - **方案一 组件设置背景沉浸**：组件与避让区边界重合时，用 `background()`（不是 `backgroundColor()`）把组件**背景**扩展到避让区，页面布局仍在安全区；
  - **方案三 安全区域扩展**：`expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP/BOTTOM])` ——「将组件的安全区域延伸至状态栏或导航条区域，同时保持子组件在安全区内布局，无需额外避让处理」；边界重合要求：组件需贴安全区边界、不能设固定宽高（百分比可）；
  - **方案四 窗口级 setWindowLayoutFullScreen()** 需自己全页面避让（r55 就是踩了这个）。
- 《开发应用沉浸式效果》「组件安全区方案」：
  - 未调用 `setWindowLayoutFullScreen()` 时默认就是组件安全区布局：「**窗口背景绘制范围是全屏**，但 UI 元素被限制在安全区内（自动排除状态栏和导航区域）布局」；
  - 状态栏/导航区域颜色与界面元素颜色不一致时：颜色相同可 `setWindowBackgroundColor()`；颜色不同用 `expandSafeArea` 扩展对应组件背景。
- 《深色模式适配》：「未启用沉浸式布局：浅色白底黑字、深色黑底白字；启用沉浸式：状态栏背景色与应用背景色保持一致」→ r56 非沉浸式下状态栏是系统默认黑/白，跟 B 站页面 `--bg1`（深色 `#17181A` / 浅色 `#FFFFFF`）不一致 → 就是主人看到的色差/分隔线。

## 二、r57 改法（保留 r56 非沉浸式布局，不动 Electron 内容安全区）

1. `electron/src/main/ets/pages/NodeHandleWindow.ets`：
   - Row（承载 `WebNodeHandleWindow`，`.backgroundColor(this.backgroundColor_)` 已＝Electron 主题底色）追加：
     `.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])`
     → **只扩展 Row 的背景绘制**到状态栏与底部导航条区域；子组件（Electron 内容 / surface）仍在安全区内布局（上方不压状态栏、下方控制条不压小横条——r56 的避让效果保留）。
   - 外层 `Stack()` 加 `.clip(false)`，允许 Row 的扩展绘制超出父组件安全区边界（MCP 要求父组件不可裁剪）。
2. `electron/src/main/ets/pages/Index.ets`（非 NodeHandle 兜底页）同样补 `@LocalStorageProp('initialBackgroundColor')`、Row `.backgroundColor(this.initialBackgroundColor)` + `expandSafeArea`，Stack `.clip(false)`。
3. `web_engine/src/main/ets/ability/WebAbility.ets` 平板块：追加 `data.setWindowBackgroundColor(this.startupBackgroundColor())`（同步 void 接口，try/catch + 日志 `[pad-bg] window background color=…`）——MCP 组件安全区方案：状态栏/导航区域透传窗口背景色；兜底保证避让区底色 = 主题色（深色 `#17181A` / 浅色 `#FFFFFF`，与 B 站 `--bg1` 一致）。
4. r56 的 `setWindowLayoutFullScreen(false)`（平板普通态）、`AppWindowAdapter.setFullscreen` 临时 `true` + 退出全屏 `restorePadNonImmersive` 全部保留（全屏视频仍铺满、退出恢复）。
5. 版本 `1.21.2.3117` / `102103117`；asar 不变（`98b439d9…` / 79,236,931 B / 47 补丁）。

## 三、构建与产物

- 构建：`python3 scripts/build-signed.py --product default --build-mode release`（2026-12-28 00:02，BUILD SUCCESSFUL in 40 s 740 ms；首轮 14s 编译失败：`setWindowBackgroundColor` 返回 void 非 Promise，已去掉 `.then`）。
- signed HAP：309,077,714 B / sha256 `ac4a96b0798d1d39bd22c7dc92f9dedba5f878fcb8a094113ad7e91f20452b29`
- unsigned HAP：307,450,097 B / sha256 `05126069d5338e907cf91bc77961e1aed625ea7aa1e5b818939944c8ee3c579f`
- 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3117-{signed,unsigned}.hap`（笔误：应为 .hap）；**未上传发行版**。

## 四、待主人平板验证

1. 非全屏主页面/视频页：状态栏区域背景与页面背景同色（深色 `#17181A` / 浅色 `#FFFFFF`）、无白分隔线；左侧导航与状态栏颜色一致；**页面内容仍不压状态栏**。
2. 底部小横条区域：背景色延伸到底（扩展显示区域，与大背景同色）；Electron 内容/控制条仍在安全区内（不压小横条）。
3. 全屏视频：仍铺满、退出后恢复；鼠标/2in1 回归。
4. 日志看 `[pad-bg] window background color=`。

## 五、风险

- 若白线不在背景色而在系统分隔线（非沉浸式 WMS 绘制），`expandSafeArea` 盖不住 → 需下一个方案：改回 `setWindowLayoutFullScreen(true)` 窗口级沉浸 + ArkUI 顶部/底部 padding（避让区高度从 `getWindowAvoidArea` 写入 LocalStorage）——MCP「窗口全屏布局方案」。
- `backgroundColor_` 是否随 Electron 主题切换实时更新：NodeHandleWindow 通过 `registerUpdateStyleFunction` 接收；若主题切换后避让区颜色不跟随，检查 Electron 是否为 mainWindow 调 `setBackgroundColor`（app.js 未见 mainWindow setBackgroundColor）→ 可改由 `initialBackgroundColor`（启动主题）或监听主题后由 WebAbility 重设窗口背景色。
