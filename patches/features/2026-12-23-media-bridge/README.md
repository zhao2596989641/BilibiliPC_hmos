# feat(media-bridge v4) — preload 媒体桥（AVSession 播控，2026-12-23）

## 背景

P2-1（AVSession 媒体播控）里，壳层新写的 `web_engine/src/main/ets/adapter/MediaSessionAdapter.ets` 在
`127.0.0.1:23333`（分身 N 为 `23333 + N*10`）起本地 HTTP server，负责 `AVSession` 的元数据/状态与系统播控命令。
渲染层还需要一个 preload 侧"媒体桥"把页面 `video` 状态报给 ArkTS、并执行播控中心发来的命令。

旧仓的 `media-bridge-snippet.js`（125 KB）混有大量旧壳功能（播放自愈、隐藏/平板暂停、分享、快捷栏、托盘、
开屏、装饰、小窗、未读、通知、下载等）。本补丁只保留 **P2-1 播控最小闭环**：状态上报、命令长轮询、诊断探针。

## 产出（本目录）

| 文件 | 大小 | 作用 |
|---|---|---|
| `media-bridge-snippet.js` | 73,826 B（v7，2026-12-24 加 decor-theme/hide-pause/splash 延迟/unread-notify/syswinbtn v2/adblock v4/share-card pageTick） | 追加到 `main/assets/bili-preload.js` 末尾的 IIFE（`__biliMediaBridgeV2` 幂等标记，沿用 v2 名字免重复注入）；v4 状态体带 `wid`（本窗口 **OHOS 系统窗口 id**，经 `bpc/windowId` 的 `wid=BrowserWindow.getWindowId()` 取得；**未解析时保持 0，不用 eid 顶替**）与 `eid`（Electron `win.id`，仅诊断）；启动/视频挂钩/visibilitychange/focus 时重查窗口 id；用于播控卡片唤起播放窗与关窗释放 |
| `patch.json` | 229 B | `{"mode":"append","inner":"main/assets/bili-preload.js","new":"media-bridge-snippet.js",...}` |
| `README.md` | 本文件 | 说明与验证记录 |

配套（同一任务）：

- `patches/features/2026-12-23-sendkey/`：`index.js` 末尾追加 `window/sendKey` IPC（播控上一集/下一集注入真实按键）；
- `patches/apply_patch.py`：新增 `"mode":"append"` 支持（`old.txt` 可不存在；`new` 按 UTF-8 字节追加到 inner 末尾；
  幂等检查为 `new in text`；原有 replace 模式、校验、备份与原子替换逻辑不变）。

## 应用

```bash
python3 patches/apply_patch.py patches/features/2026-12-23-media-bridge
python3 patches/apply_patch.py patches/features/2026-12-23-sendkey
```

- 两个补丁相互独立、顺序不限；**`next/prev` 想走真实按键需要 `sendkey` 补丁**（否则回退点击播放器按钮）。
- 备份会生成在 asar 同目录（`<asar>.bak-<md5前8>`）：**必须立即移出 resfile**，否则会被打进 HAP。
- 子任务期间**没有改仓库 `app.asar`**（应用测试都在 `/tmp` 副本上做）；随后主对话已按本节顺序应用本补丁与 sendkey 并构建 HAP。**第四轮（v4）构建**：从基线 `app.asar.bak-ebedae32` 重放 media-bridge v4（preload 35,354→68,061 B）+ sendkey v3（index.js 3,134,384→3,135,962 B），asar 79,104,304 B / md5 `4d6145567c23f59c764f1e7af1aa7301` / sha256 `d431faaebd843b1a6ba1fe180ed0ce5fc5af8c5cfa916cba79548157009e21ad`；signed HAP 310,154,713 B（sha256 `4c09a94f…`）。历史：第三轮 asar 79,102,085 B / md5 `7b0290b5…` / HAP 310,160,668 B（最小化点卡片闪退，原因是 v3 在 `getWindowId()` 返回 -1 时用 eid 兜底）；第一轮 asar 79,098,737 B / md5 `af78193b…` / HAP 310,122,696 B；第二轮 asar 79,100,486 B / md5 `ac2e161f…` / HAP 310,144,656 B。补丁内日期标记统一为 2026-12-23（首次临时版为 12-24，备份 `/tmp/bpc-backups/` 可查）。详见 `docs/sessions/2026-12-23-p2-1-avsession.md` §五、§九、§十、§十一。

## 协议（与 `MediaSessionAdapter.ets` 对齐）

| 方向 | 请求 | 说明 |
|---|---|---|
| preload → ArkTS | `POST /media/status` | JSON body：`iid,wid,eid,title,artist,cover,duration(秒),position(秒),state:"playing"\|"paused",hasPrev,hasNext,url`；`wid`=OHOS 系统窗口 id（`BrowserWindow.getWindowId()`，v3 起；ArkTS 映射成 `browserN`），`eid`=Electron `win.id`（仅诊断）；响应 `{"ok":true}`（preload 只 `resume`） |
| ArkTS → preload | `GET /media/commands?iid=<iid>&ack=<lastExecId>&wait=25` | 响应 `{target,cmds:[{id,cmd}],lp:1}`；长轮询无命令时服务端挂起，命令到达或超时返回 |
| preload → ArkTS | `GET /probe?event=<event>&id=..&top=..&href=..&title=..&frames=..[&extra]` | 仅诊断日志；失败静默 |

命令处理：

- 只处理 `id > lastExecId` 的条目，处理前推进 `lastExecId`（原地去重）。
- `target` 非空且不等于本窗口 `IID`：**只推进 `lastExecId`、不执行**（避免 ack 停滞导致服务端忙轮询）。
- 支持：`play` / `pause` / `seek:<秒>` / `forward15` / `backward15` / `next` / `prev`。
- 旧服务端（响应无 `lp`）：连续 3 次秒回空响应后降级为 `wait=0`、1s 轮询；连接错误 1.5~2s 重试。

### 端口发现顺序

1. `process.env.BILI_BRIDGE_PORT`
2. ~~`ipcRenderer.sendSync('bili/bridgePortInfo')`~~ —— **2026-12-25 perf-e0 已删除**：主进程从未注册该 handler，
   该同步 IPC 在冷启动实测阻塞渲染进程 5.3~5.7s（三份日志 preload end→bridgeport probe 均如此，且结果永远走文件）；现在直接进入第 3 步。
3. 固定文件（两行：第 1 行端口、第 2 行 appIndex）：
   `/data/storage/el2/base/files/bridge_port.txt`、`/data/storage/el2/base/haps/electron/files/bridge_port.txt`
4. `app.getPath('userData')/bridge_port.txt`、`app.getPath('temp')/bridge_port.txt`
5. `/proc/self/{cmdline,cgroup,maps}` 反推分身序号（`appclone_N` 或 `/base/<dir>/<N>/`）
6. 默认 `23333`

HTTP 用共享 keep-alive Agent（`keepAliveMsecs:30000, maxSockets:4, maxFreeSockets:2`）。

### 状态上报

- 触发：`video` 的 `play` / `pause` / `seeked` / `durationchange` 事件 → 立即强制上报；
  1s 主循环 `ensureHook()` + `report(false)`；每 15 个 tick 做一次未挂钩 DOM 诊断。
- 节流：播放中 5s、暂停 30s；`navigator.mediaSession.metadata.artwork` 变化（`coverNew`）可提前触发。
- 字段：
  - `title`：`navigator.mediaSession.metadata.title`，否则页面标题（去掉 ` - 哔哩哔哩…` 后缀；
    空/泛化标题时回退 `.bpx-player-top-title, .bpx-player-title, .video-title, h1[title]`）。
  - `artist`：固定 `哔哩哔哩`。
  - `cover`：mediaSession artwork → `video.poster` → `.bpx-player-video-poster img` →
    `.bpx-player-video-poster` 背景图（`style.backgroundImage` / `getComputedStyle`）。
  - `hasPrev` / `hasNext`：`.bpx-player-ctrl-prev` / `.bpx-player-ctrl-next` 是否存在。
  - `url`：video 所属文档 URL，截 300 字。
  - `duration` / `position`：秒（非有限值归 0）；`state`：`playing` / `paused`。
- DOM 探测（封面回退、前后集按钮）固定 10s 节流；mediaSession metadata 每轮上报时廉价读取。

### 查找 video 与挂钩

- 轻量路径：`document.querySelectorAll('video')`。
- **仅当轻量落空**（`deep && out.length === 0`）才深扫：open shadowRoot（深度 ≤6）+ 同源 iframe（深度 ≤3）；
  跨域 iframe 访问 `document` 抛错被 try/catch 跳过。
- 选择：在播（`!paused && !ended`）优先，其次 `videoWidth*videoHeight` 面积最大。
- 已挂钩：1s `isConnected` 存活检查；每 10s 走一次 `findVideo(true)` 安全网（主文档有 video 时仍是轻量，
  仅轻量落空才深扫——与旧壳 perf-v10 语义一致）。
- 未挂钩：轻量每 1s；轻量落空后每 2s 深扫一次。
- 挂钩后重置封面/按钮缓存并强制上报一次；未挂钩时 `diag` 探针 30s 一次。

### 命令执行

- `next` / `prev`：优先 `ipcRenderer.invoke('window/sendKey', {key: ']' | '['})`（主进程 `webContents.sendInputEvent`
  注入真实按键，等价物理按压）；`invoke` 拒绝/不可用时回退点击 video 所属文档里的
  `.bpx-player-ctrl-next` / `.bpx-player-ctrl-prev`。
- `seek:<秒>`：`parseFloat`；若 `duration > 0` 且 `t > duration*10` 视为毫秒 → `t/1000`；再夹到 `[0, duration]`。
- `forward15` / `backward15`：改 `currentTime`，夹到 `[0, duration]`。
- `play` / `pause`：调用 `video.play()`（Promise 拒绝静默）/ `video.pause()`。
- 每条命令执行后 `report(true)`；探针 `exec` 记录 `via=keyinj|btnfallback|btnonly|nohook|unknown|err`。

### 探针事件

`bridgeport`（启动，`src/port/aidx`）、`hello`（每秒重试，最多 20 次）、`hooked`、`found`（10s 节流）、
`diag`（未挂钩 30s 节流）、`exec`、`httperr`（`/media/status` POST 失败）。

## 与旧壳片段的差异 / 未搬功能

- **未搬**：播放自愈、隐藏暂停、平板暂停、分享/页面上报、快捷栏、托盘、开屏就绪、装饰主题、小窗三键、未读、
  通知、下载、应用分身端口诊断/路径诊断、`/proc` 性能采样、媒体能力探测、空白诊断等旧功能。
- 新增 `window/globalThis.__biliMediaBridgeV1` 幂等标记（旧片段没有）。
- 挂钩新 video 时清空封面缓存，并每轮重读 mediaSession artwork；旧片段 `lastCover` 可能在换集后残留旧封面。
- DOM 探测严格 10s 节流；旧片段 `probeDue = force || ...` 会在事件强制上报时绕过 10s 节流。
- `findVideo` 深扫条件按旧壳 perf-v10（仅轻量落空时深扫），按 lead 评审意见修正。
- 依赖：`require('http')` / `require('fs')` / `require('electron')`，要求 preload 运行于 `sandbox:false`（当前壳如此）；
  不依赖 `Buffer`，`Content-Length` 用 `TextEncoder` 计算 UTF-8 字节数。

## 验证记录（2026-12-23，全部在 `/tmp` 副本上，仓库 asar 未动）

环境：`node v26.15.0`、`python3 3.15.2`、`unset NODE_OPTIONS`。

1. `node --check patches/features/2026-12-23-media-bridge/media-bridge-snippet.js` → OK
2. `node --check` 对 sendkey `new.txt`：Node 不认 `.txt` 扩展名（`ERR_UNKNOWN_FILE_EXTENSION`），
   复制为 `/tmp/sendkey-new.js` 后 `node --check` → OK
3. `/tmp` 拼接校验（从仓库 asar 只读抽出，追加片段）：
   - `main/assets/bili-preload.js`：35,354 + 28,106 = **63,460 B** → `node --check` OK
   - `index.js`：3,134,394 + 602 = **3,134,996 B** → `node --check` OK
4. asar 副本（`/tmp/app.final.asar` = 当前仓库 asar 79,070,029 B + 本补丁 + sendkey 补丁）：
   - 依次运行 `apply_patch.py ... media-bridge`、`... sendkey`，各跑两次：
     第一次 `applied ...`，第二次 `already applied (...)`（幂等，exit 0）
   - 结果：**79,098,737 B** / md5 `7d309a3d4f4a8559a5091e39ab2d9bb2` /
     sha256 `2cd76194caf27e941d61906dbe8f61887b5004a2c417b1823b7743521981b540`
   - 全量核对：7,842 个文件，仅 `/index.js`（3,134,394→3,134,996）与
     `/main/assets/bili-preload.js`（35,354→63,460）变化；其余文件逐字节一致；
     全部 `integrity` 校验通过；offset 连续；两个目标文件 `== 原文 + 追加段` 且各只出现 1 次；
     抽出后 `node --check` 均通过。
   - 备份：`/tmp/app.final.asar.bak-ebedae32`（补丁前）、`/tmp/app.final.asar.bak-ab2d576d`（仅 media-bridge 后）。
   - 仓库 asar md5 前后均为 `ebedae32f110bca6b3938f1722adb49e`（未改）。
5. replace 模式回归（合成小 asar + 合成补丁）：第一次 `applied`、第二次 `already applied`，
   其他文件不变；非法 `mode` 返回 `ERROR: unsupported mode=...`、exit 1。
6. 功能冒烟（`/tmp/smoke-bridge.js`，mock DOM/video + 本地假 HTTP 桥，`BILI_BRIDGE_PORT` 指定端口）：
   29 项断言全过 —— 状态字段（iid/title/artist/cover/duration/position/state/hasPrev/hasNext/url）、
   play/pause 事件强制上报、`pause`/`seek:150`/`seek:150000`（毫秒兼容）/`forward15`/`backward15`、
   `next` 走 `window/sendKey {key:']'}`、`prev` invoke 拒绝时回退点击按钮、`target` 不匹配只推进 ack 不执行、
   随后匹配命令可执行、probe（bridgeport/hello/hooked/found/exec）、二次加载不重复挂钩。
7. 端口发现冒烟（`/tmp/smoke-port.js`）：cpu 文件候选 `/data/storage/el2/base/files/bridge_port.txt`（aidx=0）
   与 `/data/storage/el2/base/haps/electron/files/bridge_port.txt`（aidx=3）均命中 `src=file`；
   模拟 `bili/bridgePortInfo` 返回 `{port,idx:2}` 时命中 `src=ipc`；9 项断言全过。

## 风险 / 注意事项

- **`bili/bridgePortInfo` 同步 IPC 已删除（perf-e0, 2026-12-25）**：新壳 `index.js`/`main/index.js`/`main/app.js`
  从未注册该 handler（旧壳 `index.js` 有）。三份冷启动日志实测：`[media-bridge] preload end` → 首个 `bridgeport`
  probe 之间空 **5.66s / 5.23s / 5.57s**，期间浏览器**一个静态资源都没请求**（`/index.html` 10.386 已服务 → 首个
  `/assets/*` 16.523）；同时 `probe bridgeport` 的 `src` 恒为 `file`（端口来自 `/data/storage/el2/base/files/bridge_port.txt`）。
  该 `sendSync` 无 handler 时阻塞渲染进程主线程（HTML 解析/子资源请求全停），是一段纯摆设的同步 IPC，已删除。
  尾部另加 `[mb-t]` 打点（`ipcRenderer.send('bpc/log')`）：`http` / `portinfo` / `agent` / `bridgeport ...&tailms=`，
  用于验证删除后 preload 尾段耗时（正常应 &lt; 50ms）。若以后真需要 IPC 发现端口，请在主进程注册 handler 后再启用
  （并在同步 IPC 前确保 handler 已注册，否则仍会阻塞）。
- **`next/prev` 的按键注入依赖 sendkey 补丁**；不应用时 `invoke` 会拒绝并回退按钮点击，而合集模式下可能没有
  `prev` 按钮 → 上一集可能无效。两补丁应一起应用。
- **append 幂等是"整段 new 精确出现"**：以后升级片段内容时，`new` 不再匹配旧文本，会再追加一份；而旧片段已设置
  `__biliMediaBridgeV1`，新片段会被 marker 挡住不执行。升级前必须从 asar 移除旧段（重建 asar）再追加。
- **深扫语义**：按旧壳 perf-v10，主文档有 video 时 10s 安全网不会深扫 shadowRoot/iframe；仅轻量落空才深扫。
- **DOM 探测 10s 节流**：换集后 `hasPrev/hasNext` 与封面回退最多滞后 10s（mediaSession metadata 不受影响）。
- **`httperr` 只覆盖 `/media/status`**；长轮询错误静默重试（1.5~2s），不刷探针。
- 片段追加在混淆后的 preload 末尾（原文件以 `P(),Q();` 结束、无尾换行；片段以换行开头并包在 IIFE 内）；
  上游 preload 若大幅变化，需重跑第 3 步拼接 `node --check` 与真机验证。
- 端口发现若固定文件读不到（沙箱/时序），会落到默认 23333；ArkTS 端口 +1 重试（如 23334）时可能连错。
- 待真机验收：播控中心标题/封面/进度、暂停/播放/拖条/快进快退、上一集/下一集、切集后状态刷新、长时间播放稳定性。

> 第七轮（2026-12-23 22:4x）：新增 `watchSplashReady()`（仅 index.html，DOMContentLoaded 后 MutationObserver 监听 `#bili-splash` 移除 → `probe('splashReady')`）与 `[media-bridge] preload end` 计时日志（`bpc/log`，与 theme 的 `preload start` 对账）；供主窗 ArkUI logo 覆盖层隐藏与 30s 冷启动定位。详见 `docs/sessions/2026-12-23-p2-4-theme-splash.md` §10。

> 第八轮（2026-12-24 12:5x）：新增 `notifyDecorTheme()`（读 `window.__bpcThemeState()` → `/probe?event=theme-decor&main=..&player=..`，供三键配色）与 `window/willClose` 监听（仅 `player.html`，立即 `video.pause()` → `probe('hidepause','reason=willClose')`，关窗即暂停）；`preload end` 计时保留。

> 第九轮（2026-12-24 19:0x）：`watchSplashReady` 在 `#bili-splash` 被移除后延后 260ms 再 `probe('splashReady')`，等网页首页首帧提交给合成器后再让壳层撤 ArkUI 覆盖层，避免露出上一帧网页大 logo。

> 第十轮（2026-12-24 19:1x）：新增 `checkUnread()`（1s 主循环读 `document.title`，匹配 `/^\((\d+)\)\s*/`；未读数 n 比上次大且 >0 → `POST /notify` 转发系统通知；启动时也调一次）；日志 `unread notify n=…`。

> 第十一轮（2026-12-24 20:0x）：新增 `injectWinBtnHideCss()`（注入 `<style id="bpc-hide-web-winbtn">`，用 `visibility:hidden` 隐藏网页自绘三键/分隔线/小窗 `.ico_close`/universal 三键，**保留占位不改间距**；启动 + DOMContentLoaded + 500ms 轮询补回）与 `reportMiniMode()`（`.app_player.screen_mini` 或 `body.bili_mini` → `/probe?event=miniMode&mini=0|1&wid=<HWID>`；启动 + HWID 解析后强制重发 + 500ms 轮询）；配合壳层系统三键（普通窗口三键、小窗仅关闭 ×）。

> 第十二轮（2026-12-24 20:4x）：`reportMiniMode` 升级为读控件显隐——`readCtrlState()` 读 `.app_player.screen_mini`/`body.bili_mini` 与 `.app_player--deactive`，`/probe?event=miniMode&mini=0|1&v=0|1&wid=<HWID>`；MutationObserver 观察 `.app_player`/`body` 的 class（节点重建重挂 + 1s 对账），小窗关闭 × 跟随播放控件显隐（旧壳 `feat(mini-ctrl v2)` 同款）。

> 第十三轮（2026-12-24 21:2x）：新增 `startAdblock()` v3——按页面 profile 屏蔽广告：首页隐藏 `.app_home--video-item`（含 `.picture-ad-card`）、搜索页（主窗同源 iframe `#appSearchFrame`）隐藏 `.video-list-item`（判据 `.picture-ad-card.search-ad` / `.bili-video-card__stats__ad-icon` / `.bili-video-card__info--author-rcmd` / `.danmaku-icon` / PaletteCreativeAd 粉色 svg）、播放页隐藏 `.ad-area`；`:has()` CSS + MutationObserver + 5s 自愈；`localStorage.__bili_adblock_off` 关闭。另新增播放页每 5s `probe('pageTick','wid=…')` 供 QuickBarProgress 判活。

> 第十四轮（2026-12-24 22:0x）：广告屏蔽 v4 —— `attachDoc` 不再要求 `documentElement` 立即存在（预加载在 document_start 可能未就绪），改 `DOMContentLoaded` 后 boot + 1s 重试兜底；播放页新增 `scanPlayer()` 隐藏 `.ad-area`（PictureAdCard/flyVideo 广告块，位于合集与相关推荐之间）并兜底 `.app_video--rec-card`/`.app_ogv--rec-card` 内的 `.picture-ad-card` / `.bili-video-card__stats--adicon`；CSS 同步补充播放页规则；home/search 5s 自愈补 `injectCss`。

> 第十五轮（2026-12-24 22:1x）：移植旧壳 share-card 页面信息块（`classifyUrl` 页面分类、全屏图片识别、`winGeom`、`postPage` → `POST /share/page`、`pageTick` 变化即报 + 5s 心跳、`pagehide/beforeunload` 发 `kind=gone`、`visibilitychange` 重报）；1s 主循环改调 `pageTick()`（替代 probe pageTick；QuickBarProgress 心跳由 ArkTS `/share/page` 路由续期）。
