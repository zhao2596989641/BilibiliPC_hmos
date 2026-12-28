# r67 平板触控交互与 UI 修正（2026-12-28 21:3x，待平板验证）

> 版本：`1.21.2.3127` / `102103127`（release 构建）
> 新补丁：`patches/features/2026-12-28-touch-mobile-v5`（preload 前置，所有页面，+47,975 B；asar 54 补丁）
> 外壳代码：本轮未改（仅 AppScope 版本 + asar preload）

## 1. 主人反馈（21:0x，r66 日志之后）

1. 视频页小窗（r66 改为 Chromium 原生 PiP）→ 退到桌面 → 点系统小窗「放大/返回」→ 播放页空白、视频不见；退出到主页再回来才恢复；软件在前台时 PiP 返回正常。
2. 右上角三键左边还有小竖线（分割线），平板标准模式隐藏。
3. 主页搜索框在右侧四分之一处，靠右放置但留一点空隙。
4. 视频页没有长按三倍速；长按会弹右键菜单 → 触控模式下长按菜单不呼出，由长按 3x 替代（按触控/键鼠判断，不按设备形态）。
5. 视频/直播页右上角还有置顶按钮，平板标准模式去掉。
6. 直播页没适配上下滑音量/亮度、双击暂停（现在双击是放大）；同样按触控/键鼠判断。
7. 精选页没有双击播放暂停、长按倍速；精选页上下滑切视频，不做竖滑音量亮度。
8. 主页视频卡片右下三点、右上「稍后再看」是 hover 才显示 → 改为触控长按显示。
9. 手指滑过/停在卡片上时被当成 hover → 触控时屏蔽 hover。

另：主人 21:3x 追加——**DPI 变化时元素跑到软件边界外/下方或右方黑边**，先记录，等安装新包后复现抓日志再修（见 §6）。

## 2. 关键证据（r66 日志 `/tmp/pad-hilog.txt`）

- PiP 20:49:52 进入成功（`[pad-ui] mini button -> pip`、`pip enter ok`；系统 `UpdatePiPWindowStateChanged state:1`）。
- 20:49:53.7 退桌面（主窗 hide；PiP 持续播放，MediaSession 20:49:50.96 `playing pos=18.01`）。
- 20:49:56.0 系统恢复主窗（`WINDOW_SHOWN`、`OhosWindow Show visible 1`、`App activated`）；20:49:56.27 MediaSession 变为 `state=paused pos=23.18`（播放到恢复瞬间后停住），随后 20:49:58 用户双击未能恢复；20:49:59 按返回关闭播放窗回主页 → 重新进入才正常。
- 结论：不是页面逻辑退出，是系统 PiP 恢复时 Chromium/页面把内联播放状态打断（video paused + 主窗当时曾隐藏）；仅靠 B 站播放器 `bpc-ctl` 双击（依赖其内部 `portStore.isPaused`/窗口可见状态）未必能恢复，需在 `leavepictureinpicture` 后主动重刷视频层并直接恢复 `video.play()`。

## 3. 实现（`touch-mobile-v5.js`，preload 最前）

### 3.1 平板普通模式 UI（只加 `html.bpc-pad-ui` 下，pad 标志由 r66 pad-ui 注入）

- 隐藏小竖线：`.app_header--right-divider`、`.app_player--header-right .right-divider`、`.app-live-header-right .right-divider`、`.right-divider`。
- 隐藏置顶：`.app_player--header-icon:has(.icon-pin)`（JS 另加 `.bpc-pad-hide` 兜底）、全屏拖条 `.app_video_ico.ico_pin`、直播页 `.app-live-header .header_icons .special-icon`。
- 主页搜索框：`html.bpc-pad-ui.bpc-pad-home .header_search--input{right:28px!important}`；`markPadUi()` 每 800ms 按是否存在 `.app_header--selected` 维护 `bpc-pad-home`（仅首页，精选页右侧的小窗按钮不受影响）。

### 3.2 输入源分流（只看事件）

- `pointerdown`：`pointerType==='touch'|'pen'` → `html.bpc-touch-input`；`pointerType==='mouse'` → 退出触控态；`fromTouch()` 优先 `sourceCapabilities.firesTouchEvents`/`pointerType`，回退 700ms 触摸时间窗。
- 触控 hover 屏蔽：window capture 拦 `mouseenter/mouseleave/mouseover/mouseout/mousemove`（合成事件带 `__bpcAllow` 放行）；CSS 在 `html.bpc-touch-input` 下覆盖主页卡片 `:hover` 三点显示与 hover-scale。
- 触控右键菜单：window capture 对非输入框的触控 `contextmenu` 一律 `preventDefault + stopImmediatePropagation`（真实鼠标右键不受影响）。

### 3.3 主页卡片长按（解决 8）

- pointerdown 触控 → 静止 420ms（位移 >10px 取消）→ 给 `.app_home--video-item` 加 `bpc-longpress-hover`；向 `.bili-video-card__image--wrap` 派发合成 `mouseenter`（`__bpcAllow`）使 Vue 的 `showStats=false` 显示「稍后再看」；CSS 用 `.bpc-longpress-hover .video_card--more{display:block!important}` 显示三点。
- 长按后保持显示；点卡片外 pointerdown 时移除类并派发合成 `mouseleave` 收起；长按后的释放 click 被吞（`clickSuppressUntil`，按钮类目标放行）。

### 3.4 视频页长按 3x（解决 4；点按/双击/竖滑沿用 r62 touch-gestures-v4）

- `player.html` 视频区（非控件）触控静止 420ms → `pickPlayerVideo()`，记录原 `playbackRate`，设 3，显示顶部「3x 快进中」；松手/移动 >28/取消恢复。
- 触控右键菜单已在 window capture 被全局吞掉，B 站右键菜单不再出现；r62 v4 的菜单逻辑仅服务真实鼠标右键。

### 3.5 精选页触控（解决 7）

- 目标：`.app_container--selected .bpx-player-container` 内非控件区（排除 `.app_selected--pause`/评论区/控制条等）。
- 触控单击延迟 320ms → `bpc-ctl` detail=`toggle`（显隐控制条）；320ms 内第二击 → `bpc-ctl` detail=`playPause`（与 r55 core.js 桥一致）；若页面未挂 `data-bpc-ctl`，直接 `video.paused ? play() : pause()` 兜底。
- 长按 420ms → 当前可见/播放的 video 3x（松手恢复）。
- 不 `preventDefault` pointerdown、不拦 touchmove，上下滑切视频照常；CSS 仅加 `touch-action:manipulation`（禁浏览器双击缩放，保留滑动）；触控 click/dblclick 在视频区被吞，避免 B 站桌面双击全屏。

### 3.6 直播页触控（解决 6）

- 入口：`live.bilibili.com` 主窗（`/desktop/<room>`），轮询 `.pc-live-main iframe`（回退 `/blanc/` iframe）并对同源 iframe 文档/window 挂捕获监听（每个 document 标记防重复；iframe load 后重挂）。
- 视频区：`#live-player, .live-player-mounter, #live-player-ctnr, .live-player-ctnr, .player-section, video`（排除 `.control-area`、`.web-player-controller-wrap` 等控件）。
- 单指竖滑（锁定 >12px 主轴）→ 左半亮度/右半系统音量（同一套 `/touch` 桥 + iframe 内 HUD）；竖向锁定后捕获阶段拦 iframe 的 touchmove；横向不处理。
- 双击（两次 <320ms）→ 直接切 `iframeDoc.querySelector('video')` 的 pause/play（并优先尝试 `window.livePlayer`，contextIsolation 下不可用则走 video）；单指点按放行给 B 站 `click` 显隐控制条；触控 `dblclick` 在 iframe 捕获吞掉 → 不再触发 B 站 `triggerWebFullscreen`/放大；`touch-action:none` 禁浏览器双击缩放。

### 3.7 PiP 恢复（解决 1）

- `enterpictureinpicture`（document 捕获）：记录 `pipState={video,resume:!paused,t0,lastPauseAt,backgroundSeen}`；视频 `pause` 事件仅记录 `lastPauseAt`；250ms 轮询 `window/isVisible`（preload 直接 `ipcRenderer.sendSync('window/isVisible')`，contextIsolation 下拿不到页面的 `biliBridgePc`）与 `document.visibilityState==='hidden'` → `backgroundSeen=true`。
- `leavepictureinpicture`：`bg=backgroundSeen`；`shouldResume = resume && (!paused || 距 lastPauseAt < 900ms)`（区分「系统恢复打断」和「用户自己在 PiP 里暂停」）；若 `bg` 或 `shouldResume && paused`，150ms 后：
  1. `repaintVideo`：`window.resize` + `.bpx-player-video-wrap` 与 video 的 display 抖动 + transform 触发一次重绘/重建图层；
  2. 若此时 `window/isVisible=false`（窗口可见状态尚未同步），用 `webFrame.executeJavaScript` 在**主世界**临时屏蔽 `HTMLMediaElement.prototype.pause` 1.5s（防 B 站 `Player_Play` 里 `Ti() || le.pause()` 反暂停）；
  3. `video.play()` 直接恢复（每 380ms 检查，最多 3 次；最后 300ms 再直连一次）。
- 日志：`pip enter resume=…`、`pip leave bg=… resume=… recentPause=… paused=… appVis=…`、`pip recover start …`、`pip resume video.play try=N`、`pip resume final …`、`[page: pause guard installed]`。
- **未实测**：本机 hdc 本轮不可用（无设备），需主人安装后按日志确认；若仍 blank/paused，按 `pip leave`/`pip resume final` 行定位是否需二版（例如强刷 element 或 route reload + 进度恢复）。

### 3.8 关闭开关

- `localStorage.__bpc_touch5_off='1'` 后重载（仅关本 preload 新逻辑）。

## 4. 构建与产物（均已校验）

- asar：**54 补丁**；md5 `1dcf359584032eb27aa60ad8814fdbf9` / sha256 `02655d150f3ba16b24c9d290eefe80eb3114eb486488eaae7bc42514f2d8e772` / 79,303,022 B；`verify_asar.py` PASS；preload `node --check` PASS（/tmp/bili-preload-r67.js，233,243 B，`touch-mobile-v5` 在最前）。
- HAP 内 `resources/resfile/resources/app.asar` md5 与本地一致；signed/unsigned 同 asar。
- 构建：`python3 scripts/build-signed.py --product default --build-mode release`（21:30，BUILD SUCCESSFUL in 39 s 373 ms）。
- signed HAP **309,149,888 B** sha256 `4a3f6d5d590c404993d961837cf7c54f04348d16ad0f48a39b518842622e0cfc`；unsigned **307,525,380 B** sha256 `13ecf4e04addd225e6266902c7df5a4ee0078ceecb01e2fbc125d4add58a8860`。
- 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3127-{signed,unsigned}.hap`；`构建说明.md` 顶部已加 r67 段；**未上传 GitCode 发行版**（主人 20:2x 指示先不上传 release）。

## 5. 验证清单（主人平板）

1. PiP 返回：播放 → 小窗 → 退桌面 → 点 PiP 返回 → 视频正常且有画面；看日志 `pip enter/leave/recover/resume final`。
2. 主页/播放/直播：三键左侧无竖线、视频/直播无置顶；主页搜索框靠右留 28px。
3. 视频页长按 3x + 无右键菜单；精选页双击暂停 + 长按 3x、上下滑正常；直播竖滑亮度/音量 + 双击暂停且不放大。
4. 主页卡片长按显示稍后再看/三点；滑过卡片不误显示；真实鼠标悬停不变。

## 6. 新记录：DPI 变化时元素越界/黑边（主人 21:3x 追加，待复现）

- 现象（主人原话摘要）：软件在可能涉及**设备 DPI 变化**时，会出现元素跑到软件边界外，或下方/右方黑边（元素边界跑到软件内部）。
- 处理：**本轮不修**；主人装新包后复现并抓日志（含 DPI/density 变化时间点），下一轮（r68）排查。
- 待记录信息：变化前后 `density`/`densityDPI`（`display.getDefaultDisplaySync()`/窗口 `OnWindowSizeChange`）、窗口 rect 与 `webContents` 视口 `viewPortWidth/Height`、是否触发 `windowSizeChange`/`windowRectChange`/`avoidAreaChange`、页面是否 `devicePixelRatio` 变化、`AppWindowAdapter` 的 `setBounds`/`OnWindowInitSize` 是否重算、NodeHandle XComponent 尺寸与 ArkUI 根 padding。
- 候选方向（待日志确认）：density 变化后 CPF/Chromium 的 `drawableRect`/viewport 未重算（或乘了旧 dpr）；ArkUI 根容器 padding 用 px2vp 缓存旧 vp；窗口 rect 单位混用 px/vp；webview zoom factor/page scale 未更新。

## 7. 风险/说明

- 所有触控项只按 `pointerType`/`firesTouchEvents` 分流，真实鼠标/键盘完全不受影响（鼠标移动会移除 `bpc-touch-input` 并恢复 hover）。
- 直播页 iframe 若与主窗不同源（理论上同 `live.bilibili.com`，且 `document.domain=bilibili.com`）会 attach 失败；日志无 `live iframe attached` 时可查。
- 精选页 `bpc-ctl` 桥依赖 core.js（已补丁，`data-bpc-ctl=1`）；未挂时走 video 直接切换兜底。
- 触控 `contextmenu` 全局屏蔽（输入框除外）属于有意行为；如某个场景需要触控长按文本菜单，可再加白名单。
