# 2026-12-27 · r54 触屏适配：视频播放页触屏手势（tap 显隐 UI / 双击播放暂停 / 左右竖滑亮度·音量）

> 基线：r53 `9a80920`（1.21.2.3113 / 102103113）。主人 22:11 确认 r53 系统返回「看起来没啥问题了」，并指定按 `docs/TOUCH_ADAPTATION_PLAN.md` 开始「最难搞的视频播放器」适配；同时记一条待办：**触屏点击仍是鼠标逻辑，点击后光标停在点击位置，可能触发 hover**（本轮不处理，已写入 TASKS/待办）。
> 主人确认：**平板用单窗口模式**测；多窗口后面再测。P0 结论按单窗口 BrowserView 场景处理（playview 的 preload 拿不到系统窗口 id 时回退活跃播放窗/活跃窗口）。
> 音量口径按主人 20:44 决定：**系统音量**（AVVolumePanel，不是应用音量）；手势区左右内缩（本实现用左右半屏 + 只接管视频区竖滑，贴边的系统返回手势仍由系统消费）。

## 1. P0 调研结论（写码前）

### 1.1 B 站播放器自带「触屏模式」（核心发现）

`render/assets/lib/core.js`（播放器核心）的 `ConfigStore` 构造函数：
```
(a.X.iPad.alike||a.X.tesla.alike)&&this.pointingDevice.set(d.ao.Touch)
```
- `pointingDevice` 设成 `Touch` → `onlyTouchMode === true`；
- `onlyTouchMode` 时播放器 **不挂桌面 click/dblclick**，改为 `addHammerListeners(videoPerch)`：
  - `singletap` → 播放器 UI 显隐（`configStore.setState({ctrl: Show/Hide})`）；
  - `doubletap` → 播放/暂停（`portStore.play/pause`）；
  - 单指 pan → 横向=拖进度（`PLAYER_TOUCH_GESTURE` → 进度条组件 `onTouchHandler`），纵向=播放器音量（`settingStore.setVolume`，**播放器内音量，不是系统音量**）；
  - 双指横向 pan → 倍速（`2ppan`）；
  - `onlyTouchMode` 还去掉 `videoArea` 的 mousemove/mouseleave hover 逻辑、若干 hover 面板延迟改 0。
- 所以「点一下出现播放窗 UI、再点一下关闭；双击播放/暂停」= 打开 B 站自带的触屏模式即可，**不要自己重写 tap 逻辑**（避免和 B 站 Hammer 抢事件）。
- 触屏模式判定只认 UA（iPad/Tesla），HarmonyOS tablet UA 不命中 → 我们加一个「页面共享标记」：preload 在 tablet 上写 `localStorage.__bpc_touch_mode='1'`（localStorage 跨 world 同源共享，preload 与页面脚本都能读），core.js 补丁把该标记 OR 进判定，启用后写 `data-bpc-touch-on=1` 供日志验收。

### 1.2 播放页 DOM（lib/core.js 核对）

- 视频区：`.bpx-player-video-area`（内含 `.bpx-player-video-wrap`、`.bpx-player-video-perch`）；
- 控制条：`.bpx-player-control-wrap` / `-control-top` / `-control-bottom` / `-top-wrap` / `-sending-bar` / `-sending-area` / `-ending-wrap` / `-dialog-wrap` / `-context-area` / `-state-wrap` / `-toast-wrap`；
- 手势命中过滤：`pointerdown` 目标 `closest('.bpx-player-video-area')` 且不在上述控件区，才进入我们的竖滑状态机；其余（tap/双击/横滑/双指/点按钮）全部放行给 B 站 Hammer。`touch-action:none` 只加在视频区三类元素上（不整页）。

### 1.3 壳层通路（沿用现有本地 TCP 媒体桥，不新增 native 绑定）

- 现有 `MediaSessionAdapter` 在 127.0.0.1:23333 跑 TCP HTTP server（preload 已通过它上报 /media/status、/probe 等）。新增 `GET /touch?type=brightness|volume|state|brightnessRestore&value=0..1&wid=<系统窗口id>`。
- 窗口定位：preload 用 `bpc/windowId`（主进程 `BrowserWindow.getWindowId()`）拿系统窗口 id；ArkTS 端 `resolveWindowKey`（已有，wid→CPF browserN/1）解析；拿不到时回退 `activePlayerWindowId`、再回退 `ContextAdapter.getActiveProxy().getWindowId()` 的数字。
- **亮度**：`AppWindowAdapter.setWindowBrightness(id, value)` → `window.Window.setWindowBrightness(0..1)`（窗口级，不改系统；-1 跟随系统）。存 `touchBrightness: Map<windowKey, value>`；`brightnessRestore` / 单窗口 `singleSurface covered=0` 时恢复 -1；窗口销毁自然失效。
- **系统音量**：三方不能直接调系统音量 → 按 MCP 文档用 **`AVVolumePanel`**（@kit.AudioKit，API 12+）。在 `Index.ets`、`NodeHandleWindow.ets` 各挂一个常驻 `AVVolumePanel({volumeLevel: this.touchVolLevel, volumeParameter:{position:{x:-1,y:-1}}})`（1x1、hitTest None、`position` 屏幕外隐藏系统音量条，视觉反馈由网页 HUD 提供）；`volumeLevel` 绑 `@StorageProp('bpcTouchVolLevel')`（AppStorage）；`MediaSessionAdapter` 收到 `/touch?type=volume` 时 `AppStorage.setOrCreate('bpcTouchVolLevel', Math.round(min+value*(max-min)))`（`AudioVolumeManager.getVolumeByStream/getMinVolumeByStream/getMaxVolumeByStream(STREAM_USAGE_MUSIC)`）。
  - 防误触：`AppStorage.bpcTouchVolReady` 为 true 前页面不渲染 AVVolumePanel（避免默认值被系统当音量设置）；init 时先读当前音量写入初值。
  - 兼容性：本机 SDK 的 `AudioVolumeManager.on` 只有 `volumeChange`/`appVolumeChange`（没有 `streamVolumeChange` 三参重载）；`StreamVolumeEvent` 无 `volumeType` 字段 → 用 `on('volumeChange', cb)` 仅打日志。
- **设备判定**：`SystemThemeFile` 写入的 `.bpc-system-theme.json` 增加 `deviceType`（`deviceInfo.deviceType`），preload 读它判断是否 `tablet`（2in1 不置标记、不启手势，键鼠零影响）。

## 2. r54 实现

### 2.1 preload 新 snippet：`patches/features/2026-12-27-player-touch-gestures/touch-snippet.js`（prepend 到 `main/assets/bili-preload.js`）

- 只在 `player.html` 执行；`deviceType==='tablet'` 且未 `localStorage.__bili_touchgesture_off='1'` → `localStorage.__bpc_touch_mode='1'`；否则 removeItem；然后 return（2in1 / 关闭开关时完全不介入）。
- 样式：`.bpx-player-video-area,.bpx-player-video-wrap,.bpx-player-video-perch{touch-action:none!important}`。
- 状态机（window capture 阶段，仅 `pointerType === 'touch' | 'pen'`）：
  - `pointerdown`：在视频区且不在控件区才记起点（左半屏 x < W/2 = 亮度，右半屏 = 音量）；多指 / 第二指 → 放弃本次。
  - `pointermove`：位移 >14px 且纵向占优（dy > dx*1.25）→ 锁定 vertical，`preventDefault + stopImmediatePropagation`（不再触发 B 站 Hammer 的纵向 pan → 不会去动播放器内音量）；横向占优 → 标记 horizontal 后放行（B 站自带横滑拖进度）。
  - 垂直：`value = base + (startY - y) / max(innerHeight*0.55, 200)`， clamp 0..1；更新 `cur.brightness/cur.volume`；显示 HUD；~25Hz 节流 `GET /touch?type=brightness|volume&value=…&wid=…`。
  - `pointerup`：vertical 时补发最终值、HUD 900ms 淡出；其余（tap/双击）不拦截，B 站 Hammer 处理。
  - 状态初始化：`GET /touch?type=state` 拿当前音量/亮度；`pagehide` 发 `brightnessRestore`。
- HUD：`#bpc-touch-hud` fixed 竖条（左侧 x=48 亮度 / 右侧 x=48 音量），z-index 最大，pointer-events:none；文字「亮度/音量 + 百分比」。
- 日志：`[touch] init path=… device=tablet off=false`、`[touch] windowId=…`、`[touch] state update volume=… brightness=… key=…`、`[touch] pointerdown video-area …`、`[touch] vertical brightness base=…`、`[touch] vertical end …`、`[touch] touch-mode attr=1`（1.5s 后核对 core.js 补丁是否生效）。

### 2.2 core.js 补丁：`patches/fixes/2026-12-27-touch-core-mode`（replace，1 处）

```
old: (a.X.iPad.alike||a.X.tesla.alike)&&this.pointingDevice.set(d.ao.Touch)
new: (a.X.iPad.alike||a.X.tesla.alike||(function(){try{return !!(typeof window!=="undefined"&&window.localStorage&&window.localStorage.getItem("__bpc_touch_mode")==="1")}catch(e){return false}})())&&(this.pointingDevice.set(d.ao.Touch),typeof document!=="undefined"&&document.documentElement&&document.documentElement.setAttribute("data-bpc-touch-on","1"))
```
→ tablet 上 B 站播放器进入 onlyTouchMode：单指 tap 显隐播放器 UI、双击播放/暂停、横滑进度、双指倍速；鼠标/2in1 不受影响。

### 2.3 ArkTS 壳层

- `web_engine/src/main/ets/utils/SystemThemeFile.ets`：主题文件加 `deviceType` 字段 + 日志。
- `web_engine/src/main/ets/adapter/AppWindowAdapter.ets`：新增 `setWindowBrightness(id, value): boolean`（`window.Window.setWindowBrightness`，clamp -1..1，日志 `[touch] setWindowBrightness ok/failed`）。
- `web_engine/src/main/ets/adapter/MediaSessionAdapter.ets`：新增触屏桥字段 + `initTouchBridge()`（AudioVolumeManager + 初值 + `volumeChange` 监听 + ready 标记）、`resolveTouchWindowKey`、`handleTouchQuery`（state/brightness/volume/brightnessRestore）、`/touch` 路由、`singleSurface covered=0` 恢复亮度、`stop()` 退订。
- `electron/src/main/ets/pages/Index.ets`、`NodeHandleWindow.ets`：根布局改 Stack / 保留 Stack，挂常驻 `AVVolumePanel`（仅 `touchVolReady` 时渲染，1x1，position -1,-1，hitTest None），`@StorageProp('bpcTouchVolLevel')/@StorageProp('bpcTouchVolReady')`。

### 2.4 未做 / 后续（P3/P4）

- easy_go（`mouse2TouchEventMode`）未加（P3；本轮靠 preload localStorage 标记 + core.js 判定，不依赖 easy_go）。
- 横滑快进/快退沿用 B 站自带（仅当 B 站触屏模式开启时生效）；长按倍速、下滑最小化、双击边缘快进 10s 等 P4 未做。
- 触屏 UI（hover-only 按钮可见性、进度条 touch 拖动）沿用 B 站触屏模式 + 现有 `onlyTouchMode` 行为，后续按平板实测再补。
- **待办（主人 22:11 指定）**：触屏点击仍按鼠标逻辑，点击后光标停留在点击位置可能触发 hover（点击后移开/发合成 mousemove 隐藏光标逻辑后续再做）。

## 3. 构建与产物

- 版本：**1.21.2.3114 / versionCode 102103114**。
- asar：**md5 `a2eecff8bd859e7a4e287148c438a199` / sha256 `4725b65ef2c473ead5f2c576ec5fb79d4a5753b8b9ab68ca35faf6f03cd485e8` / 79,230,545 B / 44 补丁**（新增 `2026-12-27-touch-core-mode`、`2026-12-27-player-touch-gestures` 两补丁；`verify_asar.py` PASS）。
  - preload 162,271 B（snippet 前置）、core.js 10,240,804 B（+281 B，单处替换）。
- 构建：`python3 scripts/build-signed.py --product default --build-mode release`，**BUILD SUCCESSFUL in 52 s 167 ms**（2026-12-27 22:29；前两次编译失败：SDK `StreamVolumeEvent.volumeType` 不存在、`on('streamVolumeChange', …)` 三参重载不存在 → 改为 `on('volumeChange', cb)`）。
  - **signed HAP 309,064,321 B / sha256 `03c7f8138eb4a8af61fbd3d128ac4c5ae535570b46cc6693002a780993a6811c`**
  - **unsigned HAP 307,438,915 B / sha256 `aff877699fb43aee1d6781cac4c631b60c0a93ee6003d8b04409ddb5f1ea6afa`**
- HAP 核对：`module.json` versionName `1.21.2.3114` / versionCode `102103114`；HAP 内 asar md5 `a2eecff8…`；`ets/modules.abc` 含 `AVVolumePanel`/`bpcTouchVolLevel`/`setWindowBrightness`/`BackRequestFile`；preload 含 `__bpc_touch_mode`/`bpc-touch-hud`；core.js 含 `__bpc_touch_mode`/`data-bpc-touch-on`。
- 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3114-{signed,unsigned}.hap` + 构建说明 r54 段；**未上传 GitCode 发行版（待主人平板验）**。

## 4. 平板验收（单窗口模式）

1. 打开视频进入播放页（或点击缩略图在窗口内播放）：
   - 单指点视频区 → 播放器控制条显隐切换；再点 → 隐藏；**轻点不进入竖滑**（位移 <14px、B 站 Hammer singletap 生效）。
   - 双击视频区 → 播放 / 暂停（不进入全屏）。
2. 右半屏上下滑：HUD 右侧「音量 xx%」出现并变化，系统媒体音量实际变化（可在系统控制中心核对）；松手 0.9s 后 HUD 淡出；**不再触发 B 站播放器内音量提示**。
3. 左半屏上下滑：HUD 左侧「亮度 xx%」出现；窗口亮度实际变化（屏幕观感变亮/变暗）；松手淡出。
4. 关闭视频/退出播放页：亮度恢复跟随系统（`MediaSessionAdapter --> [touch] brightness restore` 日志）；音量保持（系统音量，符合直觉）。
5. 横滑视频区：B 站自带进度拖动（触屏模式下生效）；双指横滑：倍速。
6. 日志关键行（hilog `Electron`/`[WebEngine]`）：
   - `[bpc-renderer] [touch] init path=/player.html device=tablet off=false`
   - `[bpc-renderer] [touch] windowId=…` / `state update volume=… brightness=… key=…`
   - `[bpc-renderer] [touch] touch-mode attr=1`
   - `[touch] brightness window=1 value=0.612 (wid=…)` / `[touch] volume window=1 value=0.800 level=12 (…)` / `[touch] brightness restore …`
7. 2in1 回归（待有设备）：不置 `__bpc_touch_mode`，鼠标行为与 r53 一致。
8. 排查：若某手势无反应，先看 `[touch]` 日志有没有 `pointerdown video-area` → 有则触屏事件到达网页；再看 `vertical brightness/volume base=` → 有则状态机生效；再看 `/touch` 侧 `[touch] brightness/volume …` 日志 → 有则 ArkTS 执行。`localStorage.__bili_touchgesture_off='1'` 后刷新可整段关闭。
