# 2026-12-27 · r52 系统返回文件桥 v2（路径修正 + 单窗口 surface 返回 + 无历史回桌面）

> 基线：r51 `6a0675a`（1.21.2.3111 / 102103111；asar `2892047b…` / 79,209,397 B / 40 补丁；signed HAP 309,032,728 B）。
> 主人 21:29 导出平板日志 `/tmp/pad-hilog.txt`（12-16 23:03 → 12-27 21:29，设备 `59LYD25814200552`；安装版本 `1.21.2.3111` / `102103111`）：**系统返回仍无反应，不回到上一级也不退回桌面**。

## 1. 日志证据（r51 仍无反应）

- 每次返回：`12-27 21:28:28.355` 等 16 次 `AceRouter: router user onBackPress return true` → `router consumed backpressed event`；**没有** `Minimize`（页面层消费了系统返回），也**没有** `[back] WebAbility.onBackPressed`（能力层兜底未被调用，与 r50 相同）→ 需要页面层写的标记文件生效。
- 页面层 `NodeHandleWindow`（平板主窗 `pages/NodeHandleWindow`，xcomponentId `browser1`、系统窗口 id `1120`）的 `onBackPress()` 写 `.bpc-back-req`；但 r51 用 `ctx.cacheDir / ctx.filesDir`（UIAbilityContext）→ 实际写入 `/data/storage/el2/base/haps/electron/{cache,files}/.bpc-back-req`。
- 而 app.js 轮询的是应用级 `/data/storage/el2/base/{cache,files}/.bpc-back-req` → **两边路径不一致，文件桥永远看不到请求**。
- 对照同日志里已验证的多路径落盘：`SystemThemeFile --> system theme written: dark (4 paths)`，preload 实际读到 `/data/storage/el2/base/cache/.bpc-system-theme.json`；`MediaSession --> bridge port persisted` 同时打了 `haps/electron/files` 与 `/data/storage/el2/base/files` 两行；`ShareMeta init, filesDir=/data/storage/el2/base/haps/electron/files` → 证明 ability 级目录是 `haps/electron/*`，application 级才是 `/data/storage/el2/base/*`。
- 另：r51 app.js 返回只对 `BrowserWindow.getFocusedWindow().webContents` 做 `navigationHistory.goBack()`。单窗口模式（本日志 `Window mode: single`）下视频/直播是主窗内 BrowserView（`singleSurface covered=1 surface=playerWindow wid=1120`），主窗 webContents 是 `index.html` 而不是视频页；应优先关闭当前 surface 回上一级，而不是后退主窗历史。主窗 hash 路由历史为空时（首页根）应回桌面（minimize），否则「没反应」。
- 附带验证：r43 single-decor 在平板已工作（`winbtn: decorHeight 74 -> 48 (win=browser1, mini=false, single=playerWindow)` → 回首页 `48 -> 75`）。

## 2. 修复（r52）

1. **新增 `web_engine/src/main/ets/utils/BackRequestFile.ets`**：写 `.bpc-back-req` 到 **ability 级 + application 级 4 个路径**（`ctx.cacheDir/filesDir` + `ctx.getApplicationContext().cacheDir/filesDir`，去重），并与 AutoStartFile/SystemThemeFile 一样打日志 `BackRequest --> write .bpc-back-req: ok=4/4 paths=[…]`。`Index.ets`、`NodeHandleWindow.ets`、`WebAbility.onBackPressed()` 全部改调它。
2. **新增 asar 第 41 补丁 `patches/fixes/2026-12-27-back-file-bridge-v2`**（replace `main/app.js`，替换 r51 的轮询 IIFE）：
   - 轮询路径保持 `/data/storage/el2/base/cache/.bpc-back-req` + `/data/storage/el2/base/files/.bpc-back-req`；捕获 appEvents 服务（`configService` / `windowHostService` / `log`）；
   - 命中标记：`[back] request path=… shown=…` 日志；
   - **单窗口模式且 `shownSurface` 非空**（player/live/universal）：直接 `windowHostService.closeBySurface(shownSurface, {hideMain:false})` 返回主页面（不隐藏主窗；`hideMain:true` 是点主窗 X 时的退出路径）（不拿主窗 index.html 历史，也不对预载的 player 视图做历史后退）；失败再走 `configService.closeShownSurface$.next()`；
   - 否则取聚焦窗口（`BrowserWindow.getFocusedWindow()` → 回退 `configService.mainWindow` → 回退 `getAllWindows()[0]`）的 webContents，`navigationHistory.canGoBack` → `goBack()`（兼容旧 `webContents.canGoBack/goBack`），日志 `[back] goBack ok window=…`；
   - **无历史**（首页根）：`win.minimize()` 回桌面，日志 `[back] no history window=… -> minimize`；不再「什么都不发生」。
3. 版本 `1.21.2.3112` / `102103112`（D-016 规则 3111→3112）。

## 3. 产物与验证

- asar：**md5 `cf5db990bebfd372e75a57cead29fd39` / sha256 `838af12fa3cb590e10f9ecb423cea8a49b008aefe8b93817f1b4156234952e92` / 79,210,929 B**（41 补丁）；`verify_asar.py` PASS；app.js 974,442 B（含 `__bpcSelf`/`closeBySurface`/`minimize`/`[back] `）；备份 `/tmp/bpc-backups/app.asar.bak-2892047b`。
- 首次构建 36.385s 后发现 `closeBySurface` 默认 `hideMain:true` 会把主窗也隐藏 → 改为 `closeBySurface(shown, {hideMain:false})`，从 r51 备份重建 asar（`patches/fixes/2026-12-27-back-file-bridge-v2/new.txt` 同步修正）并二次构建（2026-12-27 21:42，BUILD SUCCESSFUL in 32 s 436 ms）；模板恢复。
  - **signed HAP 309,030,082 B / sha256 `add8a763701b78c6992ef34c882a27b44c1c0723fe787a0e16ab1d0f6daddf11`**
  - **unsigned HAP 307,407,619 B / sha256 `382c968708def6db68111e9bfeb51c713c91275a2da2c67562cbc095b109b926`**
- HAP 核对：`module.json` versionName `1.21.2.3112` / versionCode `102103112`；`ets/modules.abc` 含 `BackRequestFile`/`.bpc-back-req`；HAP 内 asar md5 `cf5db990…` 一致。
- 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3112-{signed,unsigned}.hap` + 构建说明 r52 段；**未上传 GitCode 发行版（按交接约定：主人平板验过再上传）**。
- 日志验收关键字：
  - 返回按下：`BackRequest --> write .bpc-back-req: ok=4/4 paths=[/data/storage/el2/base/haps/electron/cache/.bpc-back-req, …, /data/storage/el2/base/cache/.bpc-back-req, /data/storage/el2/base/files/.bpc-back-req]`
  - app.js 收到：`[back] request path=/data/storage/el2/base/cache/.bpc-back-req shown=…`
  - 视频/直播：`[back] closeShown surface=playerWindow`（或 `closeShownSurface$.next`），随后 `singleSurface covered=0` / `winbtn: decorHeight 48 -> 75`
  - 设置/动态/搜索：`[back] goBack ok window=1`，hash 回上一页
  - 首页根：`[back] no history window=1 -> minimize` → 回桌面
- 待主人平板验；若仍有问题请导出 hilog（重点看 `BackRequest`、`[back]`）。
