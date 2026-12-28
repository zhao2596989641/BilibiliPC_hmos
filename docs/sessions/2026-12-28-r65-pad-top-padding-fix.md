# 2026-12-28 · r65 · 顶部避让：r62 根容器 padding 其实从未生效（bpcFsActive 误真）→ padding + 原生内容矩形配合

> 版本：`1.21.2.3125` / `102103125`（r65，release 构建）
> 触发：主人装 r64 后发截图 + 反馈「半成功：下方有空余、上方没有——不是还原成非全屏，是做了顶部限缩但整个软件上移了」；日志 `/tmp/pad-hilog.txt`（19:44–19:45，进程 61952）证实 r64 的 rect 生效了 size（2800×1758，视口 1318×828）但 **pos (0,82) 没生效**（内容仍在 0..1758，底部空 82px）。

## 一、根因（两层）

### 1. r64 的 `OnWindowRectChange` 只改 Chromium 缓冲尺寸，不移动 XComponent 节点
按 CPF Chromium 源码（gitcode `CPF-Chromium/chromium` 分支 `v144-openharmony`，`ui/ozone/platform/ohos/host/node_handle/`）核对：
- `native_node_window.cc`：NodeHandle 的原生节点是 `node_api->createNode(ARKUI_NODE_XCOMPONENT)`，通过 `OH_ArkUI_NodeContent_AddNode(node_content_, node_handle_)` 挂进 NodeContent；`SetNodeAttributes` 只设了 `NODE_ID`/`NODE_BACKGROUND_COLOR`/`NODE_FOCUSABLE`/`NODE_DEFAULT_FOCUS`/`NODE_RENDER_FIT(TOP_LEFT)`——**没有 NODE_WIDTH/NODE_HEIGHT/NODE_POSITION** → 节点尺寸/位置由 ArkUI 布局（父容器）决定。
- `node_toplevel_window.cc`：`OnWindowRectChangeEvent → UpdateBoundsChanges(top,left,width,height)`：`bounds_in_pixels_ = gfx::Rect{left, top, width, height}` 然后 `Applied(prev, cur)`；`OhosWindow::Applied` 只是 `delegate()->OnBoundsChanged(bounds)`（改 Chromium 窗口 bounds=缓冲尺寸）。**pos 只是 Chromium 窗口 bounds 的 origin，不影响 XComponent 在 ArkUI 里的摆位** → 所以只看到 size 生效（r64 的 2800×1758），内容仍从 0 开始、底部空 82。

### 2. r62「ArkUI 根容器 padding 无效」结论是错的 —— padding 一直是 0
- r62 `NodeHandleWindow.ets` 的 `getPadTop()`：`if (this.padNormal === 1) return px2vp(this.fsActive ? 0 : this.safeTopPx)`，`fsActive` 是 `@LocalStorageProp('bpcFsActive')`；
- r62 `WebAbility` 在 `new LocalStorage(para)` 后：`storage.setOrCreate('bpcFsActive', windowStage.getMainWindowSync().getWindowStatus() === WindowStatusType.FULL_SCREEN)`；
- 本机（非自由窗口）主窗口启动即 `FULL_SCREEN(1)`（r63 日志 `fs=1` 已证）→ `bpcFsActive=true` → `getPadTop()=px2vp(0)=0` → **r62 的根 Stack padding 从没非零过**（和 r63 applyRect top=0 是同一个 FULL_SCREEN 误判坑）。
- 所以「NodeContent 链路不吃 ArkUI padding」不成立；XComponent 节点在 ArkUI 树里（ContentSlot 挂到 Row 下），父容器 padding 应能把它挪下去（r65 验证）。

## 二、r65 改动

1. `electron/src/main/ets/pages/NodeHandleWindow.ets` / `Index.ets`：
   - 新增 `@StorageProp('bpcPadNormal') padNormal`、`@StorageProp('bpcSafeTopPx') safeTopPx`、`@StorageProp('bpcPadFs') padFs`；
   - 根 `Stack` 追加 `.padding({ top: this.getPadTop() })`；
   - `getPadTop()`：`padNormal===1` → `px2vp(padFs===1 ? 0 : safeTopPx)`；其余形态 → 原 `getStatusBarHeight()`（本机 0）。
   - 这样 Row(100%×100%) 从 y=82 开始、高 1758；Row 里的 XComponent 节点（NodeContent）被 ArkUI 布局到 y=82；Chromium 缓冲 2800×1758（r64 原生矩形保持）在 XComponent 左上角绘制 → 内容 82..1840，底部仍到屏幕底。
2. `web_engine/src/main/ets/ability/WebAbility.ets`：
   - 视频全屏标志改全局 key `AppStorage.bpcPadFs`（原 `bpcPadFs_<xcomponentId>`；页面 `@StorageProp` 需静态 key，当前平板普通模式=单窗口 browser1）；`loadContent` 前 `AppStorage.setOrCreate('bpcPadFs', 0)`；`padTopInset()` 读 `bpcPadFs`。
3. `web_engine/src/main/ets/adapter/AppWindowAdapter.ets`：
   - `applyPadTopRect` 写 `AppStorage.setOrCreate('bpcPadFs', full ? 1 : 0)`（setFullscreen→1 全屏铺满 / unMaximize→0 恢复）。
4. 保留 r64 的 `padTopInset`/`applyPadWindowRect`/三个窗口回调 inset/`OnWindowInitSize`（原生矩形只负责 size）。
5. 版本 `1.21.2.3125` / `102103125`。

## 三、构建与产物

- 构建：`python3 scripts/build-signed.py --product default --build-mode release`（2026-12-28 20:05，BUILD SUCCESSFUL in 2 min 44 s 65 ms）。
- signed HAP：309,094,350 B / sha256 `57ec39016d20cd367f3647a803e7c3f2a3416d2224d8e6866c39b347e8c0b0ad`
- unsigned HAP：307,466,231 B / sha256 `05e8d5877720a4eb82f4be05356dd46c136437ed6b49880e7eb9e532bf3cf3a7`
- 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3125-{signed,unsigned}.hap` + `构建说明.md` 顶部；**未上传 GitCode 发行版（待平板验证）**。

## 四、待主人平板验证（r65）

1. 平板普通模式：主页/播放窗/直播窗/外链窗口顶部整体下移 82px、状态栏区域=主题底色（深色 #17181A / 浅色 #FFFFFF）；**底部仍铺到屏幕底**（不再空 82px）。
2. 视频全屏：`bpcPadFs=1` → padding 0 + rect top=0/h=1840 → 铺满整屏；退出恢复。
3. r62 已验 4 项回归。
4. 日志：`[pad-top] applyRect top=82 h=1758 … inset=82`、视口 `1318×828`；进入全屏 `[pad-top] appRect top=0 h=1840 w=2800 fs=1`、退出 `fs=0`。若屏幕无变化 → 看页面 padding 是否生效（`getPadTop()` 值），再考虑 DOM 注入。

## 五、若 r65 仍不动

- 说明 XComponent 节点不随父容器 padding 移动（ArkUI 布局另有锚点）→ 只剩页面 DOM 注入（r59 路线，先 preload 诊断摸 DOM；`#app` padding + fixed 顶栏 top 偏移 + 100vh calc）或强制走 XComponent 链路（pages/Index）。
