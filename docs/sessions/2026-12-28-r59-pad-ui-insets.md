# 2026-12-28 · r59 · 平板普通模式改 UI 注入避让（#app padding）

> 版本：`1.21.2.3119` / `102103119`（r59，release 构建）
> 触发：主人 00:2x：「还是不行，要不还是改 UI 吧，你改回之前的那种，然后在上方做一个状态栏高度的 padding 或者 margin，然后做避让，判定条件就设置为如果是平板并且在普通模式下吧」。

## 一、决策与范围

- **壳层改回 r55 的做法**：窗口全屏沉浸布局（`setWindowLayoutFullScreen(true)`，内容/背景铺满整窗，状态栏与底部导航条透明透传页面背景）——撤销 r58 的 ArkUI Row padding（`bpcSafeTopPx/bpcSafeBottomPx/bpcFsActive` 不再驱动页面）。
- **避让改到 B 站页面 UI 层**（preload 注入 CSS）：仅 **平板且普通模式**（`deviceType==='tablet'` 且 `isPadNormalModel()`，非 PC/自由多窗模式）生效；**HTML 全屏（视频全屏）时自动移除**，全屏内容铺满。
- 依据：user 决定「改 UI」+ 前面验证壳层方案（非沉浸式/expandSafeArea/ArkUI padding）在平板上都不可行。

## 二、实现

1. `web_engine/src/main/ets/ability/WebAbility.ets` 平板块：
   - 保留 r58 的 `setWindowLayoutFullScreen(true)` + 状态栏可见 + 透明系统栏 + 避让高度读取（`bpcSafeTopPx` / `bpcSafeBottomPx`，本机日志实测 82px / 59px；`avoidAreaChange` 更新、`bpcFsActive` 时忽略）；
   - 新增：`AppStorage.bpcPadNormal = this.contextAdapter?.isPadNormalModel() === true ? 1 : 0`（日志 `[pad-ui] padNormal=…`）。
2. `web_engine/src/main/ets/adapter/MediaSessionAdapter.ets`：`/touch?type=state` 回复增加 `"top":<px>`、`"pad":0|1`，`"bottom"` 改读 `bpcSafeBottomPx`（回退 `bpcBottomAvoidPx`）。
3. `electron/src/main/ets/pages/NodeHandleWindow.ets`、`Index.ets`：撤销 r58 的 `@StorageProp('bpcSafeTopPx'/'bpcSafeBottomPx'/'bpcFsActive')` 与 `getPadTop/getPadBottom`，Row padding 回到 `top: getStatusBarHeight()`（本机 0，等同 r55）；其余（背景色等）不动。
4. **新增 preload 前置补丁** `patches/features/2026-12-28-pad-ui-insets`（`pad-insets.js` 约 6KB，prepend 到 `main/assets/bili-preload.js`）：
   - 所有页面运行；`/touch?type=state` 取 `pad/top/bottom`（px ÷ devicePixelRatio = CSS px）→ `html.bpc-pad-safe`；
   - 注入样式（只在 pad=1 时）：
     ```
     html.bpc-pad-safe{background:var(--bg1,#17181A)!important}
     html.bpc-pad-safe #app{box-sizing:border-box!important;height:100vh!important;
       padding-top:var(--bpc-safe-top,0px)!important;padding-bottom:var(--bpc-safe-bottom,0px)!important}
     html.bpc-pad-safe .app_layout--sidebar, html.bpc-pad-safe .app_layout--content{
       height:calc(100vh - var(--bpc-safe-top) - var(--bpc-safe-bottom))!important}
     html.bpc-pad-safe .b_full_page{height:calc(...)!important}
     html.bpc-pad-safe .p_cover_fixed{top:var(--bpc-safe-top)!important;height:calc(...)!important}
     ```
     → 上方留出状态栏高度（内容下移）、下方留出底部导航条高度（内容上移），页面 html/body/#app 背景（`--bg1`，深色 #17181A / 浅色 #FFFFFF）铺满到屏幕边缘 → 状态栏/底部导航条区域与页面同色、无白线、下方背景延伸（扩展显示）；B 站原始 UI 布局不动（只整体上下 padding）。
   - `fullscreenchange` / `webkitfullscreenchange` → 有 `document.fullscreenElement` 就移除 `bpc-pad-safe`（padding 归 0，视频全屏铺满）；退出恢复。
   - 日志 `[pad-ui] apply pad=1 top=38.6 bottom=27.8 dpr=2.125 path=/…`。
   - 刷新时机：load、+600ms、+2200ms、visibilitychange、focus、resize（150ms 防抖）。
5. 版本 `1.21.2.3119` / `102103119`；asar `a3f2a7d7…` / 79,243,191 B / **48 补丁**（新增 pad-insets）。

## 三、构建与产物

- asar：md5 `a3f2a7d7961a11b584335758f4f760a1` / sha256 `17b0ef0ab19e31ffd8167291b0fc59f0fbda0663509838da05b80477d980f8db` / 79,243,191 B；`verify_asar` PASS；preload `node --check` 通过。
- 构建：`python3 scripts/build-signed.py --product default --build-mode release`（2026-12-28 00:26，BUILD SUCCESSFUL in 43 s 558 ms）。
- signed HAP：309,078,017 B / sha256 `61c94fac8016213f39c7865507830ed5d943c62d35736974e3ee5495af30501e`
- unsigned HAP：307,457,985 B / sha256 `7b34bd92547e589dc2b0433bd80c9ad8c06f15e9e3917d8ef79584af682cd10b`
- 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3119-{signed,unsigned}.hap`；**未上传发行版**。

## 四、待主人平板验证

1. 平板普通模式（非全屏视频）：B 站页面顶部下移一个状态栏高度（内容不被状态栏压住）、底部上移一个导航条高度（控制条/进度条不压小横条）；状态栏区域/底部导航条区域背景 = 页面背景色（深色 #17181A / 浅色 #FFFFFF），无白分隔线、无缝。
2. 视频全屏（HTML 全屏）：padding 自动移除 → 内容铺满；退出全屏恢复。
3. 2in1 / PC 模式：pad=0，无任何注入样式；鼠标/触屏行为不变。
4. 日志：`[pad-ui] padNormal=1`、`[pad-ui] apply pad=1 top=38.6 bottom=27.8 dpr=2.125 path=/player.html`（或 /index.html）；`[pad-safe] insets top=82 bottom=59`。

## 五、风险 / 后续

- 若 B 站某页面（搜索/动态/空间等 SPA 子页）有额外的 `100vh` 根容器没覆盖到，可能出现底部多出 top+bottom 高度；按实测补选择器（.b_full_page/.p_cover_fixed 已加）。
- `.app_video--dragbar` 等 `position:fixed;top:0` 的悬浮层不受 #app padding 影响（普通页面多隐藏；若显示则在状态栏区域）。
- 若全屏时 B 站走「网页全屏」（非 HTML 全屏，data-screen=web）而非 requestFullscreen，则 padding 仍保留（内容在安全区内，不影响使用）；真全屏走 requestFullscreen 已处理。
