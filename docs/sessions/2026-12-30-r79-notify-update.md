# r79 · 消息通知接入鸿蒙 + 检查更新改走 GitCode

- 时间：2026-12-30 23:0x–23:4x
- 基线：r78 `1.21.2.3137` / `102103137`（已验通过；GitCode 发行版 `v1.21.2.3137` latest）
- 版本：**r79 = `1.21.2.3138` / versionCode `102103138`**（release，**已出包待主人真机验证**；未上传发行版）
- 触发：主人（2026-12-30 23:0x）反馈 GitCode 项目简介已在网页端改好；接下来做「消息通知」和「检查更新」：
  - 消息通知：找原生有哪些通知，接入鸿蒙通知；按实际通知类型设置渠道（不写会归为 OTHER_TYPES，不会弹窗）。
  - 检查更新：复用前端窗口/链路，渠道改为 GitCode 检查最新安装包；有则自动下载到该软件的下载文件夹，下载完自动打开；按版本号还是日期判断自定。

## 1. 原生通知链路（main/app.js）

- 原生桌面端**系统通知只有三类**（`NotificationService`，`showNotification(G)` 里 `B["Notification"]["isSupported"]()` → `new B["Notification"]({title, body, icon: "", silent: true})` → `.show()`；全 main/app.js 仅此一处构造 Electron Notification）：
  1. **热门内容推送 / 每周必看**（`PUSH_RECOMMEND`）：`enquireRecommend()` → title `每周必看第N…`，body = subject + `·bilibili通知小助手`；
  2. **关注UP主更新推送**（`PUSH_DYNAMIC`）：`enquireDynamic()`/`pushDynamic()` → title `你关注的UP主'X'更新啦`；
  3. **主播开播提醒**（`PUSH_LIVE`）：`enquireLive()`/`pushLive()` → title `你关注的UP主"X"开播啦`。
- 设置页「消息设置」里的回复我的 / @我的 / 收到的赞 / 私信等是 **B 站消息中心的站内未读**（renderer 调 `x/msgfeed/reply|at|like`、`session_svr/v1/session_svr/*`、`link_setting`），原生 PC 端**不作为系统通知发送**；本次不伪造，保持原生语义。
- 门控：`NotificationService` 需 `isEnableNotification`（`abTestInfo.enable_system_notification`）、`allowAllNotify`（`appConfig.notification.on`）、`allowRecommendNotify/allowLiveNotify/allowDynamicNotify`、登录、隐私协议、`mainWindowReady` 等。

## 2. CPF 通知桥与缺失绑定

- 链路：Electron 主进程 `Notification` → `libelectron.so` → `libadapter.so NotificationAdapter`（native）→ JS 绑定 → ArkTS `web_engine/src/main/ets/adapter/NotificationAdapter.ets` → `@ohos.notificationManager.publish`。
- 官方模板 `NotificationAdapterBind.ets` 只绑定了 `SendNotification` / `CloseNotification` / `GetAllNotification`；`libadapter.so` 还会调用 **`NotificationAdapter.CheckNotificationEnabled`** 与 **`NotificationAdapter.RequestNotificationPermission`**（二进制字符串表可证），漏绑 → `Notification.isSupported()` 拿不到 true（`CheckNotificationEnabled` native 返回 bool）→ B 站 `NotificationService.showNotification` 直接跳过，一条系统通知都不发。
- 鸿蒙通知渠道（MCP `alliance/document/cn/harmonyos-guides/notification-slot`）：
  - `SOCIAL_COMMUNICATION` / `SERVICE_INFORMATION`：通知中心 + 横幅 + 锁屏 + 铃声/振动 + 状态栏图标 + 自动亮屏；
  - `CONTENT_INFORMATION` / `UNKNOWN_TYPE` / **`OTHER_TYPES`（`notificationSlotType` 缺省值）**：只有通知中心，**无横幅/锁屏/铃声/状态栏图标** → 不弹窗。
  - 三类 B 站推送都是用户在「推送设置」里主动订阅的提醒 → 统一走 **`SERVICE_INFORMATION` 服务提醒**（对应 Push 分类 SUBSCRIPTION 订阅）；后续若接入私信/回复/@/赞等互动消息应走 `SOCIAL_COMMUNICATION`。

## 3. r79 实现（通知）

1. `web_engine/src/main/ets/adapter/NotificationAdapter.ets`：
   - 新增 `checkNotificationEnabled()`：`notificationManager.isNotificationEnabledSync()` 查询；未授权时触发 `requestNotificationPermission()`；**固定返回 true**（「是否支持/可以发」由 `sendNotification` 内授权流程决定；否则首次未授权时 `isSupported()=false` 会先短路，永远走不到 `requestEnableNotification`）。
   - 新增 `requestNotificationPermission()`：未授权时 `requestEnableNotification(activeContext)`。
   - 新增 `resolveNotificationSlotType(request)`：title/message 含「每周必看」「更新啦」「开播啦」→ `SERVICE_INFORMATION`；其余保持原逻辑（静音 API<23 → `CONTENT_INFORMATION`，静音 API≥23 / 非静音 → `SOCIAL_COMMUNICATION`）。
   - `createNotificationRequest` **显式写 `notificationSlotType`**（绝不会落到默认 OTHER_TYPES）；静音时 `soundEnabled=2`，非静音 `0`；`publish` 成功/失败均写日志：`notification pushed id=… slot=… title=…`。
2. `web_engine/src/main/ets/jsbindings/NotificationAdapterBind.ets`：补绑 `NotificationAdapter.CheckNotificationEnabled`（同步返回 boolean）与 `NotificationAdapter.RequestNotificationPermission`（void）。
3. 补丁 `patches/fixes/2026-12-30-r79-notify`（`main/app.js` 3 处）：
   - `isEnableNotification = true`（鸿蒙端不依赖 B 站 AB 开关 `enable_system_notification`）；
   - `allowAllNotify = I !== false`（配置缺省视为开启，显式 false 才关）；
   - `allowRecommendNotify / allowLiveNotify / allowDynamicNotify = X?.on !== false`（配置缺省视为开启）。

## 4. 原生检查更新链路（main/app.js + renderer）

- `UpdateService`（app.js）使用 `electron-updater.autoUpdater`（`app-update.yml`：`provider: generic`、`url: https://api.bilibili.com/x/elec-frontend/update/`）；监听 `checking-for-update` / `update-available` / `update-not-available` / `download-progress` / `update-downloaded` / `error`；转成 `eventsService.emitUpdateInfo` → `update/updateInfo`、`emitUpdateDownload` → `update/downloadProgress` 发主窗。
- renderer `UpdateDialog`（`render/assets/index.458ec876.js` + `index.0990c15c.css`）监听 `update/updateInfo`、`update/downloadProgress`；字段：`isAvailable`、`news`、`isSameVersion`、`iserror`、`isForceUpdate`、`isShowModal`、`percent`、`isDownloaded`；按钮 IPC：`update/downloadUpdate`、`update/quitAndInstall`、`update/cancelUpdate`；设置页「检查更新」→ `update/checkForUpdate`。**本次全部复用，不改 renderer**。
- `UpdateService` 原逻辑：`checkForUpdate`（自动/手动）→ `autoUpdater.checkForUpdates()`；`update-available` → `compareWithAppVersion(V.version, APP_VERSION)`（semver 只认 3 段；B 站 `APP_VERSION = "1.21.2"`）→ 发 `update/updateInfo`；`shouldStartBackgroundDownload` 仅强更时后台下载；用户点「立即更新」→ `update/downloadUpdate` → `updateService.downloadUpdate()` → `autoUpdater.downloadUpdate(token)`；`update/quitAndInstall` → `autoUpdater.quitAndInstall()`。

## 5. r79 实现（检查更新改走 GitCode）

补丁 `patches/fixes/2026-12-30-r79-update-gitcode`（`main/app.js` 4 处）：

1. **文件开头注入 IIFE**（在任何模块前执行），覆盖 `require("electron-updater").autoUpdater` 的 `checkForUpdates` / `downloadUpdate` / `quitAndInstall`（不替换对象，原 `.on` 监听全保留）：
   - 查询 `GET https://api.gitcode.com/api/v5/repos/zhao2596989641/BilibiliPC_hmos/releases/latest?type=latest`（公开、无需 token）；失败回退 `GET .../releases?per_page=30` 取版本最高且有 HAP 的 release（跳过 prerelease）。
   - 选附件：优先 `*-signed.hap`，回退非 unsigned 的 `.hap`；记录 `browser_download_url` / size。
   - **版本判断：4 段数字版本号比较**（当前构建常量 `CURRENT_BUILD = "1.21.2.3138"`，每次发版与 `AppScope/app.json5` 的 versionName 同步；GitCode tag 去 `v` 后如 `1.21.2.3138`）；`latest <= current` 视为无更新 → `emit("update-not-available", …)`。
   - 有更新 → 构造与原 electron-updater 同形的 `updateInfo`（`version`、`releaseDate`、`releaseName`、`releaseNotes`、`news`（release body 去 Markdown 标记、截 1200 字）、`path`、`files`…）→ `emit("update-available", info)`；随后 800ms 自动开始下载（若用户先点「立即更新」则 `UpdateService.downloadUpdate` 调我们的 `downloadUpdate(token)`，`state.downloading` 去重）。
   - 下载：`downloadFile` 用 Node `https/http`，支持 302 重定向（≤8）、超时 30s、取消（`CancellationToken.onCancel` + 全局 `__bpcGitUpdateCancel`）；写 `<dest>.part` 完成后 rename；已存在且大小相等则跳过；`download-progress` 事件含 `total/delta/transferred/percent/bytesPerSecond`（首个带 `isShowModal: true`，约 250–300ms 节流）。
   - 完成后 `emit("update-downloaded", {…info, isDownloaded:true, path, percent:100})`，500ms 后调用 `require("electron").shell.openPath(hapPath)` 自动打开（CPF `FileAdapter::OpenPath` → `FileManagerAdapter.openVerifiedItem`：`ohos.want.action.viewData` + `FLAG_AUTH_READ/WRITE_URI_PERMISSION`，交由系统默认处理程序/安装器弹窗，**普通应用不能静默安装 HAP**）。
   - `quitAndInstall()`：对已下载 HAP 再次 `shell.openPath`，1.5s 后 `app.quit()`。
   - 下载目录：优先 `storeService.getDownloadPath()`（B 站「下载目录」设置；默认 `<videos>/bilibili` 或 `<userData>/bilibili/BiliDownload`），回退 `app.getPath("downloads")/Bilibili-PC`；文件名为 GitCode 附件名（如 `哔哩哔哩-1.21.2.3138-signed.hap`）；下载日志前缀 `[bpc-update]`。
   - 测试钩子：`Download/.bpc-update-current` 或 `/data/storage/el2/base/cache/.bpc-update-current` 写合法 4 段版本号可临时覆盖「当前版本」（仅测试用，测完删除）。
2. **UpdateService 构造器暴露 StoreService**：`global["__bpcUpdateStore"] = W`（下载目录用）。
3. **`cancelDownLoadUpdate`**：保留 `isCanceledByUser = true`，并调用 `global["__bpcGitUpdateCancel"]()` 真正中止下载。
4. **`checkForUpdate`**：每次检查重置 `isCanceledByUser = false`（修取消后下一轮进度被忽略的问题）。
- 为何不直接用原 `updateInfo.version` 参与 B 站 `compareWithAppVersion`：它用 `semver.valid`（只认 3 段），4 段返回 null；UpdateService 的 `update-available` 处理中 `W = null` → `isSameVersion=false`，不阻止弹窗，仅 `shouldStartBackgroundDownload` 不触发（自动下载由注入代码自己发起）。`news` 显示在弹窗正文；`forceUpdate` 未设置 → 非强制更新（保留关闭按钮）。
- `app-update.yml`（忽略文件，不入库）未改；GitCode 渠道完全由覆盖后的 `autoUpdater` 实现。

## 6. 验证

- **本地 Node harness**（mock electron/electron-updater）：
  - 真实 GitCode API：`latest=v1.21.2.3137`，`current=1.21.2.3138` → `update-not-available`；加 `.bpc-update-current=1.21.2.3136` → `update-available`（news 正常）→ 自动下载启动、302 跟随、进度事件正常（真实大文件 309 MB 测到 86% 手动结束，仅时间不够，非失败）。
  - 本地 mock server（tag `v9.9.9.9999`，1 MB `.hap` + 302）：`checking-for-update` → `update-available` → 自动下载 → `download-progress` → `update-downloaded`（isDownloaded=true，path 正确）→ `shell.openPath` 自动调用 → 文件落盘大小一致；`news` Markdown 标记已去除。
- **静态**：`node --check /tmp/app-r79.js` OK（修过 r79 notify 补丁缺分号）；`python3 scripts/verify_asar.py` → `RESULT: PASS`（replay_order 86 patches OK）。
- **构建**：`python3 scripts/build-signed.py --product default --build-mode release` → `BUILD SUCCESSFUL in 51 s 388 ms`；HAP 内 `module.json` = `102103138 / 1.21.2.3138`；HAP 内 asar md5 `78b71a6f42fe07d213b1cfcba4988954` 与工作区一致；`modules.abc` 含 `NotificationAdapter.CheckNotificationEnabled`、`NotificationAdapter.RequestNotificationPermission`、`SERVICE_INFORMATION`；app.js 含 `bpc-update`/`CURRENT_BUILD = '1.21.2.3138'`/`__bpcUpdateStore`/`__bpcGitUpdateCancel`/`isEnableNotification"] = true`。
- **产物**：asar **86 补丁** md5 `78b71a6f42fe07d213b1cfcba4988954` / sha256 `82dcb7905c84756917e2dd2e422d3456c12a37ba265daad66522579a9a4c25a8` / 79,370,280 B；signed HAP **309,234,623 B** sha256 `1099ca3cbfb47f1990dedf3d032a7e7afa7680e238f6fe490222fae254bb7aaa`；unsigned HAP **307,612,069 B** sha256 `b3b5d9a34921e4bf0cd8fca6a4a48fdba4809381738d71291b6c375d5211ebd8`；已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3138-{signed,unsigned}.hap`。
- **待真机验证**：
  1. 通知：安装 r79 后首次触发推送时应有鸿蒙通知授权弹窗（`requestEnableNotification`），授权后三类推送以服务提醒渠道弹出；日志 `[Notification] ... notification pushed id=... slot=2 ...`（SERVICE_INFORMATION=2）；若未触发可等待 B 站自然推送（每周必看仅周五 18:00 后、开播/动态需关注 UP 主有更新）。
  2. 检查更新：r79 当前 `1.21.2.3138` > GitCode 当前 latest `v1.21.2.3137` → 设置页「检查更新」应弹「已是最新版本」；要测有更新/下载/自动打开，可在 `v1.21.2.3138` 上传发行版后把 `.bpc-update-current` 写成 `1.21.2.3137` 再检查（或直接等 r80 发布）。
- **未上传发行版**：r79 待主人真机验证通过后明确放行再 `v1.21.2.3138` latest 上传（signed+unsigned）。

## 7. 文件清单

- ArkTS：`web_engine/src/main/ets/adapter/NotificationAdapter.ets`、`web_engine/src/main/ets/jsbindings/NotificationAdapterBind.ets`
- asar 补丁：`patches/fixes/2026-12-30-r79-notify`（3 ops）、`patches/fixes/2026-12-30-r79-update-gitcode`（4 ops）
- 版本/清单：`AppScope/app.json5`（1.21.2.3138 / 102103138）、`vendor/asar/v1.21.2-1/manifest.json`（86 补丁）
- 文档：`docs/STATUS.md`、`docs/TASKS.md`、`docs/LOGBOOK.md`、`docs/HANDOVER-2026-12-29.md`、`docs/README.md`、`README.md`、`~/Download/com.lyldeer.dshdesktop/Bilibili-PC/构建说明.md`

## 8. r80 测试版 1.21.2.3139（2026-12-30 23:5x–12-31 00:0x）

- 主人先放行上传 r79 并给了临时 PAT；上传 `v1.21.2.3138` 发行版刚发起时（无附件）主人改口：**已安装的是 3138，上传 3138 达不到测试目的，改为只升版本号到 3139（测试版，不改代码）**；随后又改为**不必上传两个大安装包，只上传小 txt 测试文件**。
- 处理：
  - 终止 3138/3139 大包上传；删除误建的 `v1.21.2.3138` 发行版（无附件）并删除远端/本地 tag；临时恢复 `v1.21.2.3137` 为 latest，随后创建 3139 latest。
  - r80 仅版本号 +1：`AppScope/app.json5` → `1.21.2.3139` / `102103139`；补丁 `2026-12-30-r79-update-gitcode` 的 `CURRENT_BUILD` 同步 `1.21.2.3139`；其余代码不变。commit `e17dda3`；tag `v1.21.2.3139` → `e17dda30c581`。
  - 构建：`BUILD SUCCESSFUL in 35 s 118 ms`；asar md5 `09cb20cfe88c9766ebb30a637a3a4f9b` / 79,370,290 B / sha256 `84d75c17b7e72ad08363c61b5ae39f93bdc47038cab2fabd23e5569d18ea8839`；本地 signed 309,234,612 B（`b494c79d…`）/unsigned 307,612,079 B（`20b9f083…`），已复制 Download 为 `哔哩哔哩-1.21.2.3139-{signed,unsigned}.hap`，**未上传大包**。
  - 测试 Release `v1.21.2.3139`（latest）只上传 341 B 文本占位文件 `哔哩哔哩-1.21.2.3139-signed.hap`（asset `514838`，内容为文本，不是真实 HAP）；release body 已注明测试性质与「打开会提示安装包无效，属预期」。
- 比对逻辑说明：主进程 `checkForUpdates` 查 `/releases/latest?type=latest` → `tag_name` 去 `v` → 与内置 `CURRENT_BUILD` 做 4 段数字比较；`latest > current` 才算有更新；然后从 `release.assets` 里优先选文件名以 `-signed.hap` 结尾的附件（回退非 unsigned 的 `.hap`）。**纯 `.txt` 文件名不会被选中**，因此测试文件必须命名成 `*-signed.hap`（内容可以是文本），已安装的 3138 才会识别、下载并自动打开。
- 仓库清理：按主人要求，`docs/LOGBOOK.md` 与 `docs/HANDOVER-*.md` 停止入库、`.gitignore` 忽略、本地保留；commit `630efe1`；`docs/README.md` 已注明仅本地。

## 9. r81 修复（2026-12-31 00:1x–00:5x）

- 主人反馈两点：① 问下载文件放到了软件沙箱还是哪儿；② 原话「我不是说保留原本的安装逻辑流程嘛，上游应该是检查更新之后，先弹窗更新日志，然后让用户选择是否更新，然后下载完毕之后有个立即安装按钮，用户点了才打开安装，咱这个直接自动化一条龙做完了，这不对哦」；随后追加：下载完成状态在「立即安装」左边加「在文件夹中显示」按钮（背景跟取消安装一致，不要粉色；点了直接打开 HAP 所在文件夹）。
- 下载位置排查：r79/r80 用 `storeService.getDownloadPath()`（B 站下载目录），默认 `<app.getPath("videos")>/bilibili`；HarmonyOS 的 Videos 属不可授权读写目录 → `accessSync` 失败 → B 站 `setToDefaultDownloadPath` 回退 `<userData>/bilibili/BiliDownload`（即应用沙箱内，`/data/storage/el2/base/files/bilibili/BiliDownload`）。所以之前下载的 341B 占位文件在**软件沙箱**里，不在公共 Download。
- r81 修复：
  1. 去掉自动下载/自动打开：`scheduleAutoDownload` / `scheduleOpen` 删除；`checkForUpdates` 仅 `emit("update-available")`；用户点「立即更新」→ `update/downloadUpdate` → `UpdateService.downloadUpdate` → 注入 `downloadUpdate(token)` 才下载；完成后仅 `emit("update-downloaded")`（不打开）；用户点「立即安装」→ `update/quitAndInstall` → 注入 `quitAndInstall()` 才 `shell.openPath` + 1.5s 后 `app.quit()`。
  2. 下载到公共 `Download/com.lyldeer.bilibiliPC`：`getPublicDownloadDir() = app.getPath("downloads") + "/com.lyldeer.bilibiliPC"`；下载前 `electron.systemPreferences.requestDirectoryPermission(下载目录)` 申请 `READ_WRITE_DOWNLOAD_DIRECTORY`（失败/无 API 时尝试直接写探针）；`ensureWritableDir` 探针失败才回退 `storeService.getDownloadPath()`/userData。日志 `[bpc-update] download directory: ... (public Download|fallback)`。
  3. 弹窗加「在文件夹中显示」：新增补丁 `patches/fixes/2026-12-31-r81-show-in-folder`（`render/assets/index.458ec876.js` 3 处）：UpdateDialog setup 加 `bpcDownloadedPath`/`bpcOpenFolder`；下载进度事件 `isDownloaded` 时保存 `data.path`；downloaded 状态 div `.downLoaded_dialog_btn` 内、`accent_vbtn`「立即安装」左侧加 `normal_vbtn` 按钮 `在文件夹中显示`；点击 `Me("system/showItemInPath",[path])`（已有主进程 IPC `handleShowItemInPath` → `shell.showItemInFolder` → CPF `FileManagerAdapter.openItemInFolder` 打开文件夹并定位 HAP）。
- 本地 harness（v2，mock）：检查后 1.5s `fileHits=0`（不自动下载）；手动 downloadUpdate → `requestDirectoryPermission` 被调用 → 下载到 `<downloads>/com.lyldeer.bilibiliPC` → `update-downloaded` 后 `openCalls=0`（不自动打开）；手动 quitAndInstall → `shell.openPath` + `app.quit`；PASS。
- 构建：r81 `1.21.2.3140` / `102103140`（commit `b8e96cc`）；构建 `BUILD SUCCESSFUL in 36 s 901 ms`；asar 87 补丁 md5 `b5f9c6c04576b0454c2382d093a46d43` / 79,372,847 B / sha256 `eca6eec29930dedded66ecd0b3e30fdc2de749b23db26a22abd1fbac689a96d1`；signed HAP 309,240,248 B（`64221c4c…`）/unsigned 307,614,636 B（`dc2aa4f6…`）；已复制 Download（本地真实 HAP 未上传）；HAP 内确认无 `scheduleAutoDownload`/`scheduleOpen`、含 `requestDirectoryPermission`、`com.lyldeer.bilibiliPC`、`CURRENT_BUILD=1.21.2.3140`、`在文件夹中显示`/`bpcOpenFolder`/`system/showItemInPath`。
- 发布状态：`v1.21.2.3139` 测试 Release 已撤回（删 341B 附件 asset 514838 + tag；恢复 3137 latest）；新建测试 Release `v1.21.2.3141`（latest，tag `v1.21.2.3141` → `b8e96cc`）仅上传 424 B 文本占位 `哔哩哔哩-1.21.2.3141-signed.hap`（asset `514905`），用于已安装 3140 验证修复流程；tag `v1.21.2.3140` 也指向 `b8e96cc`（无 release，本地包）。
- 待主人用 1.21.2.3140 真机验证；测完删 3141 测试 Release 并恢复 stable latest。

## 10. r82 版本比较加固 + 正式 Release 1.21.2.3141（2026-12-31 00:1x–00:3x）

- 主人要求（上传 3140 大包中途叫停）：版本比较应**从前往后逐段检查**（1.21.2.3141 先比 1、相同比 21、相同比 2、相同比 3141）；并检查边界——例如误传低版本（如 1.21.2.3040）时会不会报错/错乱。
- v3 更新器逻辑：
  - `parseVersion`：允许 2~4 段纯数字（可选 v 前缀/空白），每段 1~9 位，缺段补 0；非数字/超 4 段/预发布后缀/超长段返回 null（不做 parseInt 截断）。
  - `compareVersion`：从第 1 段到第 4 段逐段比较，前段不等即决定；任一无效返回 null。
  - `fetchLatestRelease`：改为先请求 `/releases?per_page=100`，`pickHighestFromList` 取「最高合法版本且带 HAP 附件」的 release（跳过 prerelease/非法 tag/无 HAP）；列表失败才回退 `/releases/latest?type=latest`；避免 latest 被误标成低版本时错过更高版本。
  - `checkForUpdates`：current 非法→error；compare null→error；`latest < current` → 仅 `update-not-available` 并记 `version regression ignored: latest X < current Y (no downgrade)`（不报错、不降级）；`latest == current` → no update；只有 latest > current 才 `update-available`。
  - 测试钩子 `.bpc-update-current` 仍生效（校验合法版本）。
- 测试：
  - 单元测试 15 条 compareVersion：第 1/2/3/4 段决定、3040 vs 3140、相等、缺段补 0、v 前缀、非数字/预发布/5 段/1 段/空串/超 9 位均 PASS。
  - mock 全流程 6 场景 PASS：低版本列表(3040/3139)对 current 3140 → none 无报错不降级；列表取最高 3140；1.22.0.0 第 2 段升级；2.0.0.0 第 1 段升级；预发布/无 HAP/非法 tag 跳过取 1.21.3.0；列表 500 回退 latest 3040 → none。
  - r81 流程 harness（不自动下载/不自动打开、手动下载→update-downloaded、手动 quitAndInstall→openPath+quit、public Download/com.lyldeer.bilibiliPC + requestDirectoryPermission）PASS。
- 版本/构建：r82 = `1.21.2.3141` / `102103141`；commit `403520c`；tag `v1.21.2.3141` → `403520c`；构建 `BUILD SUCCESSFUL in 36 s 94 ms`；asar 87 补丁 md5 `53270a9bdebb5a8817741e0494e6c330` / 79,374,600 B / sha256 `d0b9aa1263e444401dc43b7aa0941c99e309d6f66f79724ee4905f28d19d597c`；signed HAP 309,238,495 B（sha256 `3a8e73f19b9af62c7690ed45996ddb68cd9c8e0ffff954681eccb092f8c5e0eb`）/unsigned 307,616,389 B（sha256 `8899343d2d90f340303abe45956a747a2ebe10d39a9a5971d61c423e4095ab14`）；已复制 Download。
- 发布：正式 Release `v1.21.2.3141`（name `1.21.2.3141（r82）`，latest，target `403520c`）已创建并核对 `/releases/latest?type=latest` = `v1.21.2.3141`；`v1.21.2.3140` 空 Release/tag 已撤回（曾临时恢复 3137 latest 再切 3141）；`v1.21.2.3141` 原 424B 占位测试 Release 已删。自动上传 signed HAP 时 GitCode 连接中断（PUT 57MB 后 rc=56），主人改口「帮我创建好发行版，我直接在网页上传附件」，已停止上传，release 当前无附件，待主人网页手动上传 `哔哩哔哩-1.21.2.3141-{signed,unsigned}.hap`；上传后复核。

## 11. 附件上传核验 + 测试钩子暂留（2026-12-31 00:35）

- 主人把 `哔哩哔哩-1.21.2.3141-signed.hap` 与 `哔哩哔哩-1.21.2.3141-unsigned.hap` 上传到 Release `v1.21.2.3141`；匿名核对：
  - 匿名 `GET /releases/v1.21.2.3141` / `/releases/latest?type=latest` HTTP 200，tag `v1.21.2.3141`、name `1.21.2.3141（r82）`、status `latest`、target `403520c`；
  - 附件 signed 309,238,495 B（asset `514961`）/unsigned 307,616,389 B（asset `514962`），与本地大小一致；匿名 Range 302→206，`Content-Range: bytes 0-0/309238495`、`bytes 0-0/307616389`；
  - latest 接口返回附件列表包含上述两个 attach。
- 主人叫停「移除 `.bpc-update-current` 测试钩子」的改动（原本已准备 v4 重建）：**本版已上传、不影响使用，测试钩子先保留，下个版本 r83 发布时顺便删除**；当前 asar 仍是 `53270a9b…`（钩子保留）、工作区干净、aborted 命令未改动任何文件（仅 build-profile.json5 临时态已恢复）。

## 12. 精简 release body（2026-12-31 00:4x）

- 主人反馈：更新弹窗直接用 release body，`v1.21.2.3141` 原 body 过长（截图 800+ 字）观感差，要求缩短。
- 处理：`PATCH /releases/v1.21.2.3141` 改短 body（217 字 / 5 行）：
  ```
  1.21.2.3141（r82）更新内容
  · 消息通知接入鸿蒙：每周必看 / 关注UP主更新 / 主播开播提醒走「服务提醒」渠道，修复系统通知不触发
  · 检查更新改走 GitCode：保持原版流程（检查更新 → 更新日志 → 立即更新 → 下载 → 立即安装）
  · 下载目录改为公共 Download/com.lyldeer.bilibiliPC，新增「在文件夹中显示」
  · 版本比较加固：从前往后逐段比较，非法版本跳过，低版本不降级
  ```
- 匿名复核：latest 仍为 `v1.21.2.3141`（status latest），body 217 字，附件 signed 309,238,495 B（asset 514961）/unsigned 307,616,389 B（asset 514962）未变；`PATCH` 响应 200。
- SOP：`docs/PLAYBOOK.md` §七 增加「发行版 body / 更新日志规则」——release body 精简到 200~300 字、4~5 行要点式，详细写 sessions；`POST /releases` 必须带 release_status latest。
