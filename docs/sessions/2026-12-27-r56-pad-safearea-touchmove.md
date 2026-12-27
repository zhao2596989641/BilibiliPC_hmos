# 2026-12-27 · r56 · 平板安全区避让（非沉浸式布局）+ 竖滑联动进度条屏蔽

> 版本：`1.21.2.3116` / `102103116`（r56，release 构建）
> 触发：主人 23:42 发平板截图 + 导出 r55 日志（`/tmp/pad-hilog.txt`，23:36–23:38 会话）：r55 的鼠标/点击分流、单击延迟判双击、全屏返回退全屏、全屏 HUD 均正常；剩 3 项：
> ① 状态栏出来了但软件上方内容顶到状态栏里（没避让）；② 非全屏下方视频 UI（进度条/清晰度那排）没避让小横条（r55 CSS 方案没生效）；③ 上下滑音量/亮度时如果同时左右滑，进度条也跟着动。

## 一、日志取证（23:36–23:38 会话，已装 102103115）

- `[touch] init v2 path=/player.html off=false`、`diag 2.5s ctl=0` → `diag 6s ctl=1`（core.js `bpc-ctl` 事件桥接好了）；`tap toggle ctl=1` ×5、`doubletap playPause` ×8（单击延迟/双击只暂停 ✓）；`[back] exit fullscreen surface=playerWindow` ×4 → 再按才 `closeShown`（全屏返回 ✓）。
- **`state … bottom=0.0` 恒为 0、`navAvoid` 0 条**：r55 把底部避让高度放在 `onPadWindowStageCreate()` 里读，但该函数条件是 `deviceType==='tablet' && isSystemModePc !== 'true'`；本机 `isSystemModePc = true`（设置查询日志 `val=t******`），onPadWindowStageCreate 根本不会执行 → `bpcBottomAvoidPx` 从未写入 → preload 的 `--bpc-bottom-avoid` 一直是 0 → 下方 UI 没动。
- 上方：r45 起平板 `setWindowLayoutFullScreen(true)`（沉浸式布局），窗口内容（Electron 主窗 + 单窗口 player surface）从 y=0 铺满，且 `statusBarHeight` 也没填（同样因为 onPadWindowStageCreate 没跑）→ 顶栏压在状态栏下面。
- 竖滑联动：r55 不再拦事件后，B 站 Hammer 的 `Pan`（`DIRECTION_ALL`, threshold 20）会按当前主导轴识别：竖滑过程中若横向分量一度大于纵向，`e.direction` 变横向 → 发 `panright/panleft` → 进度条跟着动。r55 preload 锁轴在 `>14px 且 dy>1.25dx` 才锁竖向，斜向阶段会被 Hammer 抢到。

## 二、r56 改法

### 1. 上方状态栏 + 下方小横条：改回「非沉浸式布局」整体避让（不再写 CSS 位移）
MCP 核对：
- 《沉浸式窗口 / 开发沉浸式效果》：「`setWindowLayoutFullScreen()` 实现界面元素延伸到状态栏和导航区域；然后通过 `getWindowAvoidArea()` / `on('avoidAreaChange')` 获取避让区域…（沉浸式要自己避让）」；
- 《多窗口控制条适配》：「沉浸式布局 = 布局不避让状态栏、导航栏以及智慧多窗顶部横条…非沉浸式布局 = 布局避让状态栏、导航栏…可设置 `isLayoutFullScreen` 值为 `false` 使窗口为非沉浸式布局」。
→ 平板正常态直接把窗口布局设为非沉浸式，由系统给整个窗口（ArkUI 根页 → Electron 窗口内容 → surface BrowserView）缩进安全区：**不动 UI 布局**、上方/下方同时避让，r55 的 `--bpc-bottom-avoid` CSS 上移撤销（避免与非沉浸式布局双重避让）。

改动：
- `web_engine/src/main/ets/ability/WebAbility.ets`：平板块 `isLayoutFullScreen = true → false`（日志改为 `Succeeded in setting the window layout to non-immersive (full-screen layout=false).`）；状态栏可见（r55 的 `setSpecificSystemBarEnabled('status', true)`）与透明系统栏属性保留。
- `web_engine/src/main/ets/adapter/AppWindowAdapter.ets`：
  - `setFullscreen(id)`（视频全屏 = Electron `win.setFullScreen(true)`）：平板普通态（`ctxAdapter.isPadNormalModel()`）先 `setWindowLayoutFullScreen(true)` → 全屏视频内容仍铺满整屏（配合 `maximize(ENTER_IMMERSIVE)`，系统栏由 WMS 沉浸式隐藏，与 r55 全屏表现一致）；
  - 新增 `restorePadNonImmersive(id)`：`setWindowLayoutFullScreen(false)` + `setSpecificSystemBarEnabled('status', true)` + `setSpecificSystemBarEnabled('navigationIndicator', true)`，日志 `[pad-layout] …`；
  - 退出全屏的各个入口都调用它：`unMaximize()`（recover 回调 + 350ms 重试成功回调）、`restore()`、`setBounds()` 的 FULL_SCREEN→recover 分支、`maximize()` 成功回调（非全屏还原）。
  - 仅 `isPadNormalModel()`（tablet 且非 PC 窗口模式）生效 → **2in1 电脑模式完全不动**。

### 2. 竖滑时同时左右滑不再带动进度条（preload 手势 v3）
- `patches/features/2026-12-27-player-touch-gestures-v3`（替换 v2 片段，`main/assets/bili-preload.js` old=v2 new=v3）：
  - 锁轴判定：任一轴先超过 **12px** 即按主轴锁定（`ady>12 && ady>=adx` → vertical；`adx>12 && adx>ady` → horizontal）；竖向锁定后**捕获阶段** `window.addEventListener('touchmove', …, {capture:true})` 里 `stopImmediatePropagation()` —— B 站 Hammer（`TouchInput` 在 `videoPerch` 上听 `touchstart/touchmove/touchend`）收不到竖滑后续移动 → 不会识别成横向 pan；`touchstart/touchend` 不拦，Hammer 收尾正常（singletap/doubletap 已在 core.js 置空，无副作用）；双指按下时清空当前单指手势（停止拦截，双指倍速不受影响）。
  - 横向锁定（`adx>ady`）仍完全放行给 Hammer 拖进度（「先滑进度条再上下滑没事」保持）。
  - 去掉 `html.bpc-avoid-bottom .bpx-player-control-wrap{bottom:…}` CSS 与 `bpc-avoid-bottom` class 切换（r56 由非沉浸式布局避让；`/touch?type=state` 的 `bottom` 仅保留诊断日志）。

### 3. 未改动的部分
- asar 里 core.js 的 r55 补丁（touch-input-core / touch-ctrl-hover / back-exit-fullscreen）、preload v2 的输入源分流/单击延迟/HUD/兼容鼠标拦截全部保留（v3 只改上述两点）。
- r55 的 `WebAbility.onPadWindowStageCreate` 里 navAvoid 读取代码保留（本机不执行；preload 已不消费）。

## 三、构建与产物

- 版本：`1.21.2.3116` / `102103116`。
- asar：md5 `98b439d9c0caa14b17cf196bcff6507e` / sha256 `a0ced92946be1fb67b66e1be9a23cb583ddea973fcd74729da02ce4a2ca857a2` / 79,236,931 B / **47 补丁**；`verify_asar.py` **PASS**。
- 构建：`python3 scripts/build-signed.py --product default --build-mode release`（2026-12-27 23:53，BUILD SUCCESSFUL in 44 s 266 ms）。
- signed HAP：309,078,627 B / sha256 `fa3057e9d092c759e794e2372def4f02980b52c8ebc22243ec53331a829c9cab`
- unsigned HAP：307,449,185 B / sha256 `0953366aa584441a585ba8a8f6d999d7e7168155cd52b4309be1b34c69a02fa2`
- 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3116-{signed,unsigned}.hap`；**未上传发行版（待主人平板验）**。

## 四、待主人平板验证

1. 非全屏：顶部状态栏区域不再压 B 站顶栏/视频内容（整窗从状态栏下方开始）；底部控制条（进度条/清晰度/音量/全屏按钮）整体在系统小横条上方（整个窗口避让导航条）；且**无需改 UI 布局**。
2. 全屏视频：仍正常铺满整屏（`[pad-layout] fullscreen enter: layoutFullScreen=true`）；退出全屏后恢复正常避让（日志 `[pad-layout] non-immersive restored` / `status bar visible` / `nav indicator visible`）。
3. 竖滑亮度/音量时同时左右滑动 → 进度条不动；单独横滑 → 仍能拖进度；双指倍速仍可用。
4. 鼠标/键盘桌面逻辑、单击延迟双击、全屏返回先退全屏、全屏 HUD 不回归。
5. 2in1 电脑模式完全不变。
6. 日志：`[pad-layout] …`、`diag 6s ctl=1`、`[touch] init v3 …`（如出现）、`tap toggle` / `doubletap playPause`、`[back] exit fullscreen`。

## 五、风险

- 非沉浸式布局对 Electron 窗口内容/表面尺寸的影响：窗口内容区会按系统安全区缩小（比 r55 少状态栏+导航条高度），B 站页面自适应；若全屏进入/退出时 `setFullScreen` 的事件顺序导致 `restorePadNonImmersive` 在 `setFullscreen` 之后才跑（如重复进入全屏），以 `[pad-layout]` 日志顺序为准再调。
- 若状态栏区域底色与页面不协调（透明系统栏显示窗口背景色），看真机再调 `setWindowSystemBarProperties`。
- 若竖滑时仍偶发进度条移动（极端斜向），下一步把 Hammer Pan 的 `threshold` 调大或去掉其横向响应，再让 preload 自实现进度拖拽。
