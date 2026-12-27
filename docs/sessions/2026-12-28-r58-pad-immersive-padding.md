# 2026-12-28 · r58 · 平板窗口沉浸式布局 + 页面上下 padding 避让（修 r57 无变化）

> 版本：`1.21.2.3118` / `102103118`（r58，release 构建）
> 触发：主人 00:0x 反馈 r57「感觉没有任何变化，下面没有 expand，上面的白色分割线还在」，并提醒「之前项目出现过只做了父组件的 expand，没做子组件的 expand」。

## 一、r57 失败复盘（含 r57 平板日志 `/tmp/pad-hilog.txt`，00:06 会话，已装 102103117）

- 日志证据：
  - `[pad-bg] setWindowBackgroundColor threw: {"code":1300002}` → 在 onWindowStageCreate 时机窗口状态不允许设窗口背景色（另有既有 `startup window background failed: {"code":1300002}` 同样失败）。
  - `SetLayoutFullScreenByApiVersion: win 1242 status 0` → 非沉浸式布局生效；`NotifyAvoidAreaChange type 0 area top [0 0 2800 82]`（状态栏 82px）、`type 4 area bottom [910 1781 980 59]`（底部导航条 59px）；`AceSafeArea systemInsets top [0,82]`。
  - `expandSafeArea` 未产生可见效果（Row 的 backgroundColor 仍在安全区；r57 截图无变化）。
- 分析：r57 的 `Row.backgroundColor + expandSafeArea` 在**非沉浸式**窗口下没把背景绘制带进状态栏/导航条区域（可能受 `backgroundColor()` 背景限定在安全区 / 父 Stack 或页面根节点裁剪 / 原生 ContentSlot 子节点未扩展等影响；参考 MCP《背景设置》「`backgroundColor()` 背景限定在安全区；`background()` 背景可扩展到状态栏和导航条区域」+ expandSafeArea 参考「仅作用于当前组件，不向父子传递」）。主人提示的「父组件 expand 了、子组件没 expand」正对应：只扩父 Row 的绘制、native 子节点/页面根未参与 → 无效。
- 结论：不再用「非沉浸式 + expandSafeArea」；改回 **MCP《开发应用沉浸式效果》窗口全屏布局方案（apply full screen layout + avoid areas + padding）**——沉浸式窗口下状态栏/导航条**默认透明、透传应用界面背景色**（r55 已实证内容铺满），再在 ArkUI 页面上用避开高度做 padding 把 Electron 内容留在安全区。

## 二、r58 改法（窗口全屏沉浸布局 + Row padding 避让）

1. `web_engine/src/main/ets/ability/WebAbility.ets` 平板块：
   - `setWindowLayoutFullScreen(true)`（回到沉浸式；日志 `Succeeded in setting the window layout to full-screen mode (immersive + page padding avoid).`）；
   - 状态栏可见（r55 的 `status`=true）与透明系统栏属性（`#0000FF00`）保留；
   - 读 `getWindowAvoidArea(TYPE_SYSTEM).topRect.height`（82）与 `TYPE_NAVIGATION_INDICATOR.bottomRect.height`（59）→ `AppStorage.bpcSafeTopPx / bpcSafeBottomPx`；注册 `avoidAreaChange` 更新（`bpcFsActive=true` 期间忽略）；日志 `[pad-safe] insets top=… bottom=… fs=…` / `[pad-safe] avoid change …`；
   - 删除 r57 失败的 `setWindowBackgroundColor`（1300002）。
2. `electron/src/main/ets/pages/NodeHandleWindow.ets`、`Index.ets`：
   - 去掉 r57 的 `expandSafeArea` / `Stack.clip(false)`；
   - 新增 `@StorageProp('bpcSafeTopPx') safeTopPx`、`@StorageProp('bpcSafeBottomPx') safeBottomPx`、`@StorageProp('bpcFsActive') fsActive`；
   - Row `padding({ top: getPadTop(), bottom: getPadBottom() })`：`bpcFsActive ? 0 : 避让高度`（px2vp）；Row 仍 `backgroundColor`（主题底色 #17181A/#FFFFFF = B 站 --bg1）并铺满整窗 → **状态栏/底部导航条区域透传 Row 背景色**（无系统默认黑白条、无白分隔线、下方导航条区域有背景延伸）；Electron 内容（含单窗口 surface）在 padding 内 = 安全区（不压状态栏/小横条，保留 r56 效果）。
3. `web_engine/src/main/ets/adapter/AppWindowAdapter.ets`：
   - `setFullscreen`（pad 普通态）置 `AppStorage.bpcFsActive=true` → 页面 padding 归 0，视频全屏铺满；保留 `layoutFullScreen(true)`；
   - `restorePadNonImmersive`（全屏退出：unMaximize/restore/setBounds recover/maximize 调用点不变）改为置 `bpcFsActive=false`（恢复安全区 padding）+ 保持 `layoutFullScreen(true)` + status/navigationIndicator 可见；日志 `[pad-safe] fullscreen enter/exit`。
4. 版本 `1.21.2.3118` / `102103118`；asar 不变（`98b439d9…` / 79,236,931 B / 47 补丁）。

## 三、构建与产物

- 构建：`python3 scripts/build-signed.py --product default --build-mode release`（2026-12-28 00:14，BUILD SUCCESSFUL in 37 s 254 ms）。
- signed HAP：309,081,959 B / sha256 `ea6736de19b3211700328fe19b9a920f2def5e78288489fea253427f986a3e28`
- unsigned HAP：307,454,045 B / sha256 `15ae765d80ce3acfd4f467a48bf3a76f282f5a736cccc4ab6ccffbe6e5d7d604`
- 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3118-{signed,unsigned}.hap`；**未上传发行版**。

## 四、待主人平板验证

1. 非全屏主页面/视频页：状态栏区域 = 页面主题底色（深色 #17181A / 浅色 #FFFFFF），与左侧导航/页头无缝同色、无白线；页面内容（B 站顶栏/视频/控制条）仍在状态栏下方、底部小横条上方（安全区），不被系统栏压住。
2. 底部小横条区域：背景延伸到屏幕底（扩展显示区域，主题同色），系统导航条显示在其上。
3. 视频全屏：内容铺满整屏（padding 归 0）；退出全屏恢复安全区 padding；再返回/其它回归正常。
4. 2in1 电脑模式/鼠标回归；日志看 `[pad-safe] insets top=82 bottom=59`、`[pad-safe] fullscreen enter: fsActive=true`、`[pad-safe] fullscreen exit: fsActive=false…`。

## 五、风险

- 沉浸式布局下若 `avoidAreaChange` 在旋转/窗口模式变化时未回调，padding 用启动值（日志看 `avoid change`）；目前平板横屏固定。
- 视频全屏若 `bpcFsActive` 未及时复位（异常退出），页面会保持 padding=0；退出全屏各入口（unMaximize/restore/setBounds recover/maximize）都调 restore。
- 若状态栏图标与背景对比度不足（深色主题正常白字/浅色黑字），可后续按暗色/浅色色值调用 `setWindowSystemBarProperties`（statusBarContentColor）。
