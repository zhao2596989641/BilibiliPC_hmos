# 2026-12-28 · r66 · 平板 UI：全屏隐藏系统栏 + 隐藏系统三键/取消网页占位 + 播放页小窗改 Chromium 原生画中画

> 版本：`1.21.2.3126` / `102103126`（r66，release 构建）
> 触发：主人 20:19（r65 顶部避让已验通过）：① 全屏视频时系统状态栏不消失；② 平板标准（普通）模式 UI：右上角三键取消避让、所有页面取消避让、固定在前端按钮隐藏；③ 播放窗的小窗目前不是鸿蒙 API 小窗 → 接入（主人补充：可用直播页那套 Electron Chromium 原生小窗逻辑；只平板普通模式这样做，其它模式保持原小窗，要做类型/状态判断）。
> 主人澄清（ask_user_question）：三键选择「**隐藏系统三键 + 去掉网页占位**」；全屏选择「**顶部状态栏 + 底部导航条都隐藏**」。

## 一、r66 改动

### 1. 全屏视频：隐藏/恢复系统栏（顶部状态栏 + 底部导航条）
- `web_engine/src/main/ets/adapter/AppWindowAdapter.ets` `applyPadTopRect(windowClass, id, full)`（仅 tablet + isPadNormalModel + 视频全屏钩子调用）：
  - `windowClass.setSpecificSystemBarEnabled('status', !full)`、`setSpecificSystemBarEnabled('navigationIndicator', !full)`；
  - 日志 `[pad-top] sysbar status=0|1 win=…` / `sysbar nav=0|1 win=…`（失败 `sysbar … failed`）。
  - 退出全屏时 topPx 优先用 `AppStorage.bpcSafeTopPx`（隐藏状态栏期间 avoidArea 的 top 会变 0，不能直接读），再回退 `TYPE_SYSTEM.topRect.height`。
- `WebAbility.avoidAreaChange(TYPE_SYSTEM)`：`tp===0` 时**不覆盖** `bpcSafeTopPx`/storage/displayAdapter（日志 `[pad-top] change top=0 ignored (keep last)`）；`padTopInset()` 在 avoidArea top=0 时回退到 `bpcSafeTopPx`。
- 背景：本机 `maximize(ENTER_IMMERSIVE)` 报 `WMSLayoutPc: The device is not supported`，系统不会自动隐藏系统栏；所以必须显式切。

### 2. 平板普通模式：隐藏系统三键 + 取消网页三键占位（所有页面）
- `WebAbility.applySystemButtons`：`deviceType==='tablet' && isPadNormalModel()===true` 时直接 `win.setWindowTitleButtonVisible(false,false,false)`（stateKey `000`，日志 `winbtn: pad-normal hide all=000 (win=browser1)`），并**跳过** decorHeight/右边距等三键几何避让；`applyDecorButtonColor` 同样在平板普通模式直接 return（不做三键配色/右边距）。2in1 / 自由多窗 / 电脑模式走原逻辑（三键仍显示）。
- 新增 preload 前置补丁 `patches/features/2026-12-28-pad-ui-pip`（`pad-ui-pip.js`；+ v2/v3 两个小修）：
  - 所有页面 `/touch?type=state` 取 `pad`（新增字段，来自 `AppStorage.bpcPadNormal`）→ `html.bpc-pad-ui`；
  - 注入 `html.bpc-pad-ui` CSS：`.app_header--right-btns`、`.right-window-btns`、`.min-window-btn`、`.max-window-btn`、`.close-window-btn`、`.ohos-window-btn`、`.app_video--dragbar-right .ico_close` 全部 **`display:none!important`**（不再保留 visibility 占位 → “取消避让”，网页顶栏右侧不再为三键留空）。
- `MediaSessionAdapter.handleTouchQuery` 的 `state` 返回增加 `"pad":0|1`（读 `AppStorage.bpcPadNormal`）。
- 说明：主窗/播放窗/直播/外链窗口/网页自绘三键此前 r44/r62 是 `visibility:hidden` 保留占位；r66 在平板普通模式改为 display:none，其它模式保持原 CSS。

### 3. 播放窗「小窗」→ Chromium 原生画中画（仅平板普通模式）
- 同一 preload 片段（`pad-ui-pip.js`）在 `player.html`、`pad=1` 时：
  - window capture `click` 拦截播放页头部「小窗模式」按钮（`.app_player--header-icon` 内含 `.icon-mini` 或 title 含「小窗」；`.right-mini` 同为候选）；
  - 判断：`document.pictureInPictureEnabled` 为真 + 找得到可见 `<video>`（优先播放中的）→ `preventDefault + stopImmediatePropagation`（阻止 B 站原本的 `window/miniPlayerWindow` → Electron 缩小窗口小窗），改用 `video.requestPictureInPicture()`；
  - 已在画中画（`document.pictureInPictureElement`）时再点 → `document.exitPictureInPicture()`（toggle）；
  - 若正在 HTML 全屏 → 先 `document.exitFullscreen()`，等 promise 完成再请求 PiP（v2）；
  - 请求前清掉 `disablePictureInPicture` 属性/置 false（v3）；
  - 失败/不支持（`pictureInPictureEnabled=false`、无 video）→ 不拦截，保持 B 站原小窗逻辑（其它模式 pad=0 完全不拦截）；
  - 日志：`[pad-ui] pad=1 path=/player.html`、`[pad-ui] mini button -> pip (pad-normal)`、`[pad-ui] pip enter ok` / `pip enter fail <name> <message>` / `pip disabled` / `pip no video` / `pip exit ok`。
  - 即“直播页小窗逻辑”= Chromium 原生 PiP 小窗；type/state 判断 = pad 平板普通模式 + player.html + PiP 可用 + 视频存在/播放状态 + 已 PiP 状态。
- 其它模式（pad=0：2in1 / 自由多窗 / 电脑模式）不拦截 → 保持 B 站原 Electron 小窗（enterPlayerMini / miniPlayerWindow）。

## 二、asar / 版本 / 构建

- 应用层：上游 v1.21.2-1 + **53 补丁**（新增 2026-12-28-pad-ui-pip / -v2 / -v3）；asar md5 `759c47dc35ae3ed17d8104f7b7fde89e` / 79,255,047 B；`verify_asar.py` PASS；preload `node --check` PASS；HAP 内 asar md5 一致。
- 版本：`1.21.2.3126` / `102103126`（AppScope/app.json5）。
- 构建：`python3 scripts/build-signed.py --product default --build-mode release`（2026-12-28 20:4x，三次构建中的最后一次；`BUILD SUCCESSFUL`）。
- signed HAP：309,099,558 B / sha256 `109a1702cfb4c3ef4873bbea775e54b8dd1b7da9e0817bc566c5a2404f0ff22f`
- unsigned HAP：307,477,405 B / sha256 `d77e517ec52f2ce4e98b284b4f31eca37887c14b7af1173c462fe95ce528aad6`
- 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3126-{signed,unsigned}.hap`；**未上传 GitCode 发行版（待平板验证；主人 20:2x 指示先不上传 release）**。

## 三、待主人平板验证（r66）

1. **全屏视频**：进入全屏 → 顶部状态栏 + 底部导航条都消失，视频铺满；退出全屏 → 恢复状态栏/导航条 + 顶部 82px 避让恢复。日志：`[pad-top] appRect top=0 … fs=1`、`[pad-top] sysbar status=0`、`sysbar nav=0`；退出 `appRect top=82 … fs=0`、`sysbar status=1`、`sysbar nav=1`、`change top=0 ignored`。
2. **三键**：平板普通模式主页/播放/直播/外链窗口右上角**不再显示**系统三键（最小化/最大化/关闭）；网页自绘三键及占位也消失（顶栏右侧不再留空）。日志 `winbtn: pad-normal hide all=000`、`[pad-ui] pad=1 path=…`。
3. **小窗**：播放页点「小窗模式」按钮 → 出现 Chromium 原生画中画小窗（与直播页小窗一致），主窗口不缩小；再点可退出画中画（或系统关闭按钮关掉）；日志 `[pad-ui] mini button -> pip (pad-normal)`、`pip enter ok`（失败会打 `pip enter fail …`）。
4. **其它模式回归**：电脑模式/自由多窗/2in1：系统三键照旧显示、网页三键占位照旧隐藏（visibility）、播放页小窗仍是原 Electron 小窗（pad=0 不拦截）。
5. r62/r65 已验项回归（顶部避让、右键菜单、进度条、HDR）。

## 四、风险 / 待确认

- Chromium 原生 PiP 在 CPF OHOS 上是否可用未实测：若 `document.pictureInPictureEnabled=false` 或 `requestPictureInPicture` 拒绝，回退原小窗（日志 `pip disabled` / `pip enter fail …`），届时需换方案（原生 PiPWindow 需要 ArkUI XComponentController，CPF NodeHandle 链路拿不到；或保持原小窗）。
- 直播页小窗逻辑主人说是 Chromium 原生小窗；本实现只拦截 `player.html` 播放页小窗按钮；若直播页/主窗还有其它小窗入口且主人也要求改 PiP，再补。
- 系统三键隐藏后，平板普通模式关窗/最小化只能靠系统手势/任务管理器（与主人之前「平板普通模式不需要三键」决定一致）。登录窗/小窗也走同一 applySystemButtons 分支（全部隐藏）。
- 全屏隐藏系统栏依赖 `AppWindowAdapter.setFullscreen`/`unMaximize` 钩子（r62/r65 日志已证 B 站全屏进出会调用）；若某入口只做 DOM fullscreen 不走 Electron setFullScreen，则不会隐藏系统栏，下轮看日志补。
- PiP 从 HTML 全屏触发时先 exitFullscreen（会触发 B 站自己的全屏退出逻辑）；若主窗口状态未同步（bpcPadFs 残留 1），看 `[pad-top] appRect` / `sysbar` 日志。
