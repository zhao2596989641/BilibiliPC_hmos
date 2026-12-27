# 2026-12-27 · r55 · 触屏手势 v2：输入源严格分流 + 6 项反馈修复

> 版本：`1.21.2.3115` / `102103115`（r55，release 构建）
> 触发：主人 23:16 导出 r54 平板日志（`/tmp/pad-hilog.txt`，23:18 会话）并指出 6 个问题 + 要求「不要按设备类型一刀切，用鸿蒙输入源 API 严格区分键鼠/触控」。

## 一、r54 问题与日志证据

| # | 反馈 | r54 日志 / 代码证据 | 根因 | r55 修法 |
|---|---|---|---|---|
| 1 | 竖滑调亮度/音量后，点视频显隐 UI、双击播放暂停都失效 | 23:18 会话 `[touch] pointerdown video-area` 只在 23:18:16 出现过 1 次；竖滑 23:18:27 起后无 tap 生效 | r54 preload 竖滑时对 `pointermove`/`pointerup` 做了 `stopImmediatePropagation()` + `preventDefault()`，B 站 Hammer（PointerEventInput）收不到 `pointerup` → 内部指针永远不释放 → 之后 singletap/doubletap 全部失败 | **不再拦截事件**：竖滑只读 pointer 事件、不 stop/prevent 传播；Hammer 改用 `TouchInput`（只收 touch 事件），指针状态永不错乱；竖滑的「播放器内音量」`panup/pandown` 发射在 core.js 置空 |
| 2 | 双击时先「显 UI 再隐 UI」再暂停 | 日志 `touch-mode attr=0` 是 1.5s 早查（core.js 约 4.5s 才加载），实际 onlyTouchMode 已生效；B 站 Hammer `singletap` 在第一次抬起立刻触发 | r54 沿用 B 站 Hammer 的 singletap（立即）+ doubletap（第二次），单击无延迟 | core.js 把 Hammer 的 singletap/doubletap 监听置空；由 preload 自实现状态机：**单击等 320ms**，期间无第二次点击才发 `bpc-ctl: toggle`；320ms 内第二次点击 → 取消单击计时、发 `bpc-ctl: playPause`（只暂停/播放，不切 UI） |
| 3 | 全屏后系统返回直接退出视频页，应取消全屏 | 23:18:20.463 `One Time fullscreen!` → 23:18:22.201 `[back] request shown=playerWindow` → 22.204 `[back] closeShown surface=playerWindow` → 22.341 `setFullScreen(false) send`；23:18:38.931 全屏 → 23:18:51.314 返回直接 closeShown | r53 返回文件桥单窗口 surface 分支只 `closeBySurface`，不看页面 HTML 全屏状态 | app.js 新补丁 `2026-12-27-back-exit-fullscreen`：关闭/后退前向 surface `executeJavaScript` 探测 `document.fullscreenElement`，有则 `exitFullscreen()` 并消费本次返回（日志 `[back] exit fullscreen surface=…`）；非全屏才走原 `closeBySurface` / 非主窗 goBack|close |
| 4 | 全屏后竖滑亮度的 HUD 没了 | HUD 挂 `document.body`，B 站全屏走 HTML5 Fullscreen API（`fullscreenElement` = 播放器容器），body 上的 HUD 不在全屏元素子树内不渲染 | HUD 宿主不是全屏元素 | preload：`hudHost() = document.fullscreenElement || document.body`；`ensureHud()` 每次显示时检查父节点、不同则 `appendChild`；`fullscreenchange` 时重挂 |
| 5 | 非全屏视频 UI 下半部（进度条/清晰度）没避让底部小横条 | 页面无任何 `--bpc-bottom-avoid` / 底部避让；平板 layout full-screen 下底部导航条盖在控制条上 | 缺少导航条避让 | ArkTS `WebAbility.onPadWindowStageCreate` 读 `getWindowAvoidArea(TYPE_NAVIGATION_INDICATOR).bottomRect.height` → `AppStorage.bpcBottomAvoidPx`（含 `avoidAreaChange` 更新）；`MediaSessionAdapter /touch?type=state` 回 `bottom`；preload 换算 CSS px（÷ devicePixelRatio）→ `html.bpc-avoid-bottom .bpx-player-control-wrap { bottom: var(--bpc-bottom-avoid) !important }`；全屏时移除 class |
| 6 | 平板顶部状态栏被隐藏，要显示 | `WebAbility.ets` tablet 分支 `setSpecificSystemBarEnabled('status', false)` | r45 起平板隐藏状态栏 | 改 `true`（仅可见性；layout full-screen 保留，顶部避让仍由 `statusBarHeight` padding 处理）；2in1 分支未动 |
| 7 | 鼠标点击突然变触控逻辑；不能按设备类型一刀切，平板可接键鼠、电脑能触屏 | r54 preload 读 `SystemThemeFile.deviceType==='tablet'` → 写 `localStorage.__bpc_touch_mode` 让 B 站全局 `onlyTouchMode`；Hammer 默认 PointerEventInput 连鼠标一起收 | 用设备类型静态启用全局触屏模式 | **改用事件真实来源（pointerType）严格分流**：① 删除 r54 的 `touch-core-mode` / `player-touch-gestures` 补丁，不再写 `__bpc_touch_mode`、不看 deviceType；② core.js `addEvents` 永远同时挂 Hammer 与桌面 click/dblclick；Hammer `inputClass: TouchInput`（只收触摸）；桌面 `onClick/onDblClick` 忽略 `sourceCapabilities.firesTouchEvents`；Hammer singletap/doubletap 置空、由 preload 按 touch/pen 接管；③ preload 只在 `pointerType==='touch'|'pen'` 时手势，`pointerdown` 上 `preventDefault()` 抑制触摸兼容鼠标事件 + 捕获阶段 `suppressCompatMouse`（firesTouchEvents）兜底；鼠标/键盘 → 完整 B 站桌面逻辑；④ `CtrlStore.onMouseMoveMedia` 忽略触摸兼容 mousemove，真实鼠标移动时把 `ctrl` 从 Show/Hide 复位 Auto（触屏点过显隐后鼠标 hover 仍正常）。MCP 核对：鸿蒙 `SourceType/SourceTool`（INPUT 源：TouchScreen/Mouse/Keyboard/Pen）与 Web `PointerEvent.pointerType` 同源；Chromium 将 OHOS 输入源映射到 pointerType，故用事件级 pointerType 最精确（同设备多输入源同时可用） |

## 二、r55 补丁（asar：r53 终版 `77fa74d5…` 为底重建，移除 r54 两补丁）

| 补丁 | 文件 | 内容 |
|---|---|---|
| `patches/fixes/2026-12-27-touch-input-core` | `render/assets/lib/core.js`（addEvents…addHammerListeners 段 5,258→5,336 B） | ① `new Manager(videoPerch)` → `{inputClass: k().TouchInput}`；② `addEvents` 去掉 `onlyTouchMode?` 三元，永远 `addHammerListeners()` + 桌面 click/dblclick 并存；③ `removeEvents` 去 `onlyTouchMode||` 守卫（可正常卸载）；④ `onClick(ev)/onDblClick(ev)` 首行忽略 `firesTouchEvents`；⑤ `addHammerListeners` 内 `document.addEventListener("bpc-ctl", ev => …)`：`detail==="toggle"` → 原 singletap 逻辑（`configStore.setState({ctrl: g.AQ.Show/Hide})`），`detail==="playPause"` → 原 doubletap 逻辑（`portStore.play/pause`），并写 `documentElement[data-bpc-ctl]=1` 诊断；⑥ 原 `e.on("singletap"/"doubletap")` → 空函数；⑦ 原 `panup pandown` PLAYER_TOUCH_GESTURE（播放器内音量）→ 空函数（竖滑只走系统音量/亮度） |
| `patches/fixes/2026-12-27-touch-ctrl-hover` | `render/assets/lib/core.js`（CtrlStore.onMouseMoveMedia） | 忽略 `firesTouchEvents` mousemove；真实鼠标移动时 `configStore.ctrl !== d.Auto` → 复位 `Auto` |
| `patches/fixes/2026-12-27-back-exit-fullscreen` | `main/app.js`（r53 返回块 7,161→8,352 B） | `__bpcProbeFs(wc, cb)`：`executeJavaScript("…document.fullscreenElement…exitFullscreen()…")`；单窗口 `__shown` 先探测，`exit-fs` → 日志并 return（不关 surface）；否则 `closeBySurface`；多窗口非主窗同样先探测再 goBack/close |
| `patches/features/2026-12-27-player-touch-gestures-v2` | `main/assets/bili-preload.js`（前置 snippet 18,699 B） | 见下 |

preload v2 要点（替换 r54 14KB snippet）：
- 不再读 deviceType、不再写 `__bpc_touch_mode`；仅 `player.html`；`localStorage.__bili_touchgesture_off='1'` 关闭；
- 触摸 pointerdown（视频容器内、非控件区）`preventDefault()`，并加捕获阶段 `mousemove/mousedown/mouseup/click/dblclick` 兼容事件拦截（`firesTouchEvents` 或 600ms 内 touchup），目标在视频区且非控件才拦；
- 手势：竖向 >14px 锁定 vertical（左半亮度/右半音量，25Hz 节流 `/touch?type=…`，结束 flushFinal + HUD 900ms 隐藏）；横向锁定 horizontal 放行给 Hammer（B 站进度条拖拽）；pointerup 未移动 ≤12px 且 <300ms 判定 tap → `handleTap()`（320ms 延迟单击 / 双击 playPause）；
- 控件区判定 `inControl(t)`：`button,a,input,textarea,select,[role=button]` + `.bpx-player-control-wrap/control-top/control-bottom/control-entity/control-mask/top-wrap/sending-bar/sending-area/ending-wrap/dialog-wrap/context-area/state-wrap/toast-wrap/video-inputbar/ctrl-btn/dm-root/progress-area/progress-wrap/music-wrap/loading-panel` → 点击控件一律放行 B 站原生；
- HUD 挂 `fullscreenElement || body`（`fullscreenchange` 重挂）；`/touch/state` 取 `bottom`（px）→ CSS px（÷ dpr）→ `--bpc-bottom-avoid` + `html.bpc-avoid-bottom`（非全屏才加）；全屏切换 `applyAvoid()`；
- 诊断日志：`init v2 path=… off=…`、`diag 2.5s/6s ctl=0|1 bottom=… dpr=…`、`tap toggle ctl=…`、`doubletap playPause`。

ArkTS：
- `WebAbility.ets`：tablet 分支 `setSpecificSystemBarEnabled('status', true)`；`onPadWindowStageCreate` 读 `TYPE_NAVIGATION_INDICATOR` bottomRect → `AppStorage.bpcBottomAvoidPx`（含 `avoidAreaChange` 分支，日志 `[touch] navAvoid bottom=…`）。
- `MediaSessionAdapter.ets`：`/touch?type=state` 回复增 `"bottom":px`（`AppStorage.get<number>('bpcBottomAvoidPx')`）。
- r54 的 `AppWindowAdapter.setWindowBrightness`、`initTouchBridge`、`handleTouchQuery`、`AVVolumePanel`、`SystemThemeFile.deviceType` 保留（deviceType 字段不再被 preload 使用，留作诊断）。

## 三、构建与产物

- 版本：`1.21.2.3115` / `102103115`（`AppScope/app.json5`）。
- asar：md5 `4ece7cdd9fe590331138649a5f8f4567` / sha256 `b7b133bcfa2db05bb87d5e40359c19ac529c63303dde0292f36d36f8664ad023` / 79,235,787 B / **46 补丁**；`verify_asar.py` **PASS**；`node --check` app/preload/core 均通过。
- 构建：`python3 scripts/build-signed.py --product default --build-mode release`（2026-12-27 23:29，BUILD SUCCESSFUL in 42 s 616 ms）。
- signed HAP：309,066,506 B / sha256 `24979ab463bb3c1258679f4af329ffe1b6c740e64536b633517ae3b56bd8e7b1`
- unsigned HAP：307,444,921 B / sha256 `735e4b329e583566ba96fd72a313f5086016dcaf4b0b33a440c95e415c0a1824`
- 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3115-{signed,unsigned}.hap`；**未上传发行版（待主人平板验）**。

## 四、待主人平板（单窗口）验证清单

1. 触屏：点视频区 → 约 0.3s 后显隐控制条；快速双击 → 只播放/暂停（不闪 UI）；
2. 竖滑亮度/音量（HUD 正常）之后，再点视频 / 双击 → 仍正常；
3. 全屏（HTML 全屏）下竖滑 → HUD 在（亮度/音量条）；返回 → 只退出全屏、留在视频页；再返回 → 回上级/主页面；
4. 非全屏：底部控制条（进度条/清晰度）整体上移，不压系统小横条；全屏时恢复贴底；
5. 平板顶部状态栏恢复显示，内容不压状态栏（顶部仍有避让）；
6. 平板接鼠标/键盘：鼠标单击=播放/暂停、双击=全屏、hover 显隐控制条（桌面逻辑）；触屏仍走手势，互不干扰；
7. 2in1（电脑模式）：鼠标/键盘行为与 r53 完全一致；若电脑有触屏，触摸也能手势；
8. 日志：`[touch] init v2 …`、`diag 6s ctl=1 bottom=… dpr=…`、`tap toggle ctl=1`、`doubletap playPause`、`[back] exit fullscreen surface=playerWindow`、`[touch] navAvoid bottom=…`。

## 五、风险 / 已知待办

- `data-bpc-ctl=1` 是 core.js 绑定 `bpc-ctl` 文档事件后写入（addHammerListeners 执行时）；若 6s 仍 ctl=0，说明 B 站播放器还没初始化或 core.js 老版本缓存命中（`userData/player/core.js` 缓存机制），需查日志。
- `bpc-ctl` 事件 detail 用字符串（跨隔离世界安全）；preload 不能直接读 `window.__bpcCtl`。
- 平板状态栏恢复后：若状态栏区域底色不匹配（透明 + 窗口底色），看真机再调 `statusBarColor`/主题。
- 底部避让依赖 `TYPE_NAVIGATION_INDICATOR` 在 layout full-screen 下上报高度；若日志 `navAvoid bottom=0`，需改读 `TYPE_SYSTEM_GESTURE` 或固定 clamp 兜底。
- 触屏 hover 光标停留（主人 22:11 旧待办）本轮未做。
