# r69 · 平板四项反馈修复（自由多窗顶部空白 / PiP 返回无视频 / 卡片长按 hover 自动播放 / 播放页清晰度·倍速菜单）

- 时间：2026-12-28 22:4x–23:0x
- 输入：主人 22:27 导出的 r68 平板日志 `/tmp/pad-hilog.txt` + 四条文字反馈
- 基线：r68 HEAD `1a2c3d5`（代码 `0cc3cf3`）；asar 56 补丁 `c9625c69…` / 79,310,493 B；versionName 1.21.2.3128
- 产物：r69 = `1.21.2.3129` / `102103129`；asar 61 补丁 `f767c7fd…` / 79,318,466 B；signed HAP 309,173,753 B（`c5f6a334…`）/ unsigned 307,542,476 B（`5e4df39d…`）；已复制 Download；**未上传 GitCode 发行版（待平板验证）**

## 1. 日志与根因

### 1.1 自由多窗顶部空出系统状态栏位置（未还原）

- 日志 22:26:35.759 `ContextAdapter update window_pcmode_switch_status new status:true` → 35.760 `[pad-top] padNormal sync=0 prev=1 refresh=1` → 35.997 窗口 `pos:(578,345) size:1644x1233`、`applyRect top=345 h=1233 w=1644 inset=0`（原生内容矩形已是整窗）；Chromium viewport 914×686（1644×1233@1.8 正确重算）。
- 但 `Index.ets` / `NodeHandleWindow.ets` 的 `getPadTop()`：`padNormal===1` 分支返回 `safeTopPx`；否则 `return this.getStatusBarHeight()` = `px2vp(LocalStorage.statusBarHeight)`。`statusBarHeight` 是启动时（普通模式）写进 LocalStorage 的 82，模式切换后从不更新 → 自由多窗下根 Stack 仍 padding-top 82px，顶部留出主题底色空白条。
- **修复**：`getPadTop()` 非平板普通模式直接 `return 0`（padNormal=0 → 自由多窗/2in1/电脑模式都不再加顶部 padding）；切回普通模式 padNormal=1 → `px2vp(padFs===1?0:safeTopPx)` 照旧恢复 82。

### 1.2 小窗（PiP）返回全屏播放窗仍无视频/反暂停

- 日志 22:26:21.157 `mini button -> pip (pad-normal)` → 21.254 `pip enter resume=false paused=true … appVis=true`（进 PiP 前主人已双击暂停）；PiP 期间系统把主窗 hide（22:26:22.342 `requestSceneSessionBackground` / `Window hide id:191` / status=3）→ 主进程 `syncSurfacesVisible` 发 `window/visibleChange {data:false,keepState:true}` → B 站播放页 `Sa(true)`：`ja=Pe.value(true); Pe.value=true; Ue.value=false`（store.isVisible=false）。22:26:24.503 主窗 `Window show` / status=1 / Focus mainWindow；24.849 `pip leave bg=1 resume=0 recentPause=0 paused=true … appVis=true`，25.004 `pip recover start …`，之后 26.299–28.476 主人连续 10 次双击播放：状态多次 `paused`（27.883 短暂 playing 后又 paused），currentTime 6.42→7.76 在推进，说明 play 被立即反暂停。
- 根因：返回后主窗 `show` 没有触发主进程 `syncSurfacesVisible` 的 false→true 转换，因此既没有 `window/playerWindowRecover`；r68 的 `handleIsWindowVisible` 只在 B 站同步查 `window/isVisible` 时补发 `window/visibleChange {data:true}`，只能让 `Ti()` 的 `ds("window/isVisible")` 变 true，**不会恢复 B 站播放页 store 的 `isVisible`**。B 站 `Player_Play` 处理器：`Ue.value && Re ? Pe.value=le.isPaused() : le.pause()` → `Ue=false` → 每次播放都被 `le.pause()`。r68 日志里 `pip leave resume=0` 也说明预加载的 `resumeVideoAfterPip` 不会介入（进 PiP 前本来暂停）。
- **修复**（两条）：
  1. `main/app.js` 新补丁 `patches/fixes/2026-12-29-pip-recover-event`：`handleIsWindowVisible(event, __bpcArg)` 增加第 2 参数；当 `__bpcArg === "__bpcPipRecover"` 且 surface 可见时，向该 surface 额外 `sendToSurface("window/playerWindowRecover", true)`（日志 `[bpc] pip recover event -> playerWindow`）。
  2. 新 preload 前置 `2026-12-29-touch-mobile-v5-r69` 在 `player.html` 的 `leavepictureinpicture`（capture）里 `ipc.sendSync('window/isVisible', '__bpcPipRecover')`，并在 0/150/450ms 各补一次（防止主窗 show 状态晚到）；日志 `[touch5] pip recover marker(leave/t150/t450) vis=true`。
  - `window/playerWindowRecover` 是 B 站播放页原生恢复事件：`Bi.resumeHeartbeat(); Ue.value=true; Pe.value=ja; Pe.value && (ce.value=false)`（r68 日志里 `Ue=false` 时缺的就是这个事件）。`playerWindowRecover` 后双击 play：`Ue=true` 且 `Ti()` true → 正常播放；若进 PiP 前是播放态，preload 的 `resumeVideoAfterPip` 仍会 `video.play()`。

### 1.3 卡片长按已正常，但仍触发 hover 自动播放视频

- 根因：r67 v5 的 `openCardHover()`（420ms）与 r68 `openMenu()`（420ms）都对 `.bili-video-card__image--wrap` 派发了带 `__bpcAllow=true` 的合成 `mouseenter`；B 站 `bili-video-card` 的 `v-inline-player` 指令就在这个 wrap 上注册 `mouseenter` → 600ms 后 `connect/play` 启动 hover 预览自动播放（MoreFeedback.1b4ab5b8.js：`this.el.addEventListener("mouseenter", ...); p.initPlayer(...); zb(p,i,this.el)`）。该事件同时承担 `showStats=false`（显示稍后再看）。
- **修复**：
  1. v5 的 `openCardHover/closeCardHover` 改为只增删 `bpc-longpress-hover` class，不再派发 wrap mouseenter/mouseleave；
  2. r68 的 `openMenu` 去掉对 wrap 的 `mouseenter`，只保留 `.more_dropdown` 的 `mouseenter`（三点菜单）；
  3. r69 前置脚本注入 CSS：`html.bpc-touch-input .app_home--video-item.bpc-longpress-hover .bili-watch-later{display:flex!important}`（WatchLater 是 v-show，DOM 一直在，样式强制显示）；`.bpc-longpress-hover .bili-video-card__mask{visibility:hidden!important;opacity:0!important}`（等效桌面 hover 隐藏统计遮罩）。
- 结果：长按只出菜单 + 稍后再看 + 隐藏遮罩，不派发 wrap mouseenter → 不触发 inline-player 自动播放；真实鼠标 hover 逻辑不变。

### 1.4 视频页底部进度条上方（分辨率/倍速等）点了不出二级菜单

- 根因：r67 v5 `suppressTouchHover` 在 window capture 把所有触控兼容的 `mouseenter/mouseleave/mouseover/mouseout/mousemove` 一律 `stopImmediatePropagation()`。B 站 `core.js` 的清晰度/倍速/字幕/设置/音量控制是 hover 菜单：`this.templateNodes.container.addEventListener("mouseenter", this.onMouseEnterHandler)`，`mouseleave` 关闭（`onMouseEnterHandler` 300ms → 加 `bpx-state-show`；`onlyTouchMode` 下 0ms）；菜单项点击由 `menu.addEventListener("click", this.onClickHandler)` 处理。触控点按本会派生兼容 mouseenter，但被 v5 吞掉 → 菜单不弹。
- **修复**：
  1. 新补丁 `2026-12-29-touch5-r69-ctrl-hover` 改 v5 `suppressTouchHover`：新增 `isPlayerCtrlHoverTarget(e.target)`（`.bpx-player-control-wrap/-top/-bottom/-entity/-mask`、`.bpx-player-ctrl-btn`、quality/playbackrate/subtitle/setting/volume/eplist/viewpoint 及菜单、`.bpx-player-progress-area/-wrap`）→ 命中则放行不吞；进入控制按钮时打 `[touch5] ctrl hover pass`。
  2. 新前置 `touch-mobile-v5-r69` 兜底：触控 `click` 落在 `.bpx-player-ctrl-quality`/`.bpx-player-ctrl-playbackrate`（非 li）且 800ms 内有触控时，补发带 `__bpcAllow` 的合成 `mouseenter`（日志 `ctrl click -> synth mouseenter`）；触控 `pointerdown` 落在控制区外时给已展开（`.bpx-state-show`）的控制项补发合成 `mouseleave` 收起（v4 对视频区 pointerdown `preventDefault` 可能不产生原生 mouseleave）。
- 其他页面/卡片 hover 屏蔽不受影响（选择器只匹配播放器控制区）。

## 2. 修改文件与补丁

- 壳层：`electron/src/main/ets/pages/Index.ets`、`NodeHandleWindow.ets`（getPadTop 非普通模式 return 0）
- preload 补丁：
  - 新增前置 `patches/features/2026-12-29-touch-mobile-v5-r69/`（CSS + 控制区 click/mouseleave 兜底 + PiP recover 标记）
  - `patches/fixes/2026-12-29-touch5-r69-ctrl-hover/`（v5 suppressTouchHover 放行控制区）
  - `patches/fixes/2026-12-29-touch5-r69-card-hover/`（v5 openCardHover/closeCardHover 去 wrap mouseenter）
  - `patches/fixes/2026-12-29-touch5-r69-cardmenu/`（r68 openMenu 去 wrap mouseenter）
- 主进程 app.js 补丁：`patches/fixes/2026-12-29-pip-recover-event/`（handleIsWindowVisible 第 2 参 + playerWindowRecover）
- manifest `vendor/asar/v1.21.2-1/manifest.json`：补丁数 56→61；result size/md5/sha256；`files_changed_vs_upstream` 的 main/app.js、main/assets/bili-preload.js 大小/delta/note
- `AppScope/app.json5`：versionCode 102103129 / versionName 1.21.2.3129 + 注释
- 文档：STATUS/TASKS/LOGBOOK/DECISIONS/HANDOVER-2026-12-27 + 本 session + Download 构建说明

## 3. 构建与校验

- `python3 patches/apply_patch.py <5 个 r69 补丁>` 全部 applied；`node --check /tmp/bili-preload-r69.js`、`node --check /tmp/app-r69.js` PASS
- `python3 scripts/verify_asar.py` → RESULT: PASS（size 79,318,466 / sha256 `8f110911…` / md5 `f767c7fd…` / files 7842）
- `python3 scripts/build-signed.py --product default --build-mode release` → BUILD SUCCESSFUL in 2 min 55 s（日志 /tmp/build-r69.log）
- HAP 内 `resources/resfile/resources/app.asar` md5 = `f767c7fd7e396849dcfb2487c67037b1`（与 manifest 一致）
- signed HAP：309,173,753 B / sha256 `c5f6a334ab97292f472599c304a76ce13c87f2fb79e3baaa913072338f8ce848`
- unsigned HAP：307,542,476 B / sha256 `5e4df39dfd489cfd53f0838bb36f72fe7fecc9c7dc31a4d88d135fd2a5d2748e`
- 已复制 `/storage/Users/currentUser/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3129-{signed,unsigned}.hap`；构建说明已更新
- 设备：`hdc list targets` 当前无设备，**未安装/未真机验证**

## 4. 待主人平板验证

1. 普通模式切自由多窗：顶部不再留 82px（内容贴窗口顶）；切回普通模式顶部避让 82 恢复。日志 `[pad-top] padNormal sync=0`、`applyRect top=345 h=1233 ... inset=0`。
2. 播放页 → 小窗（PiP）→ 返回/放大：有画面；即使进 PiP 前暂停，双击可播放（不再立即暂停）。日志 `[touch5] pip leave event -> marker` → `pip recover marker(...) vis=true` → main `[bpc] pip recover event -> playerWindow` → `MediaSession status received: state=playing`（不再一直 paused）。
3. 主页长按卡片：三点菜单弹出 + 稍后再看显示 + 统计遮罩隐藏；不自动播放 hover 预览；点别处收起。
4. 视频页控制条：点清晰度/倍速弹出二级菜单、点选项生效；点控制区外收起；日志 `[touch5] ctrl hover pass` 或 `ctrl click -> synth mouseenter`。
5. 回归：r67/r68 的顶部 82、长按 3x、直播竖滑/双击、精选双击/长按、卡片长按菜单、精选搜索框、自由多窗元素不溢出/紧缩。
