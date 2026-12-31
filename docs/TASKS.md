# TASKS · 待办与验收

> 状态：`[ ]` 未开始 / `[~]` 进行中 / `[x]` 已完成 / `[?]` 待主人确认。
> 每条尽量带验收判据；完成后在 LOGBOOK 记一笔。
> **收尾说明（2026-12-26 21:34）**：主人决定「先改到这里」。当前构建 **r38**（见 STATUS）。本文件 r30–r38 段中旧的「待验收/待：」行多为历史过程记录：r34–r36 相关主人已反馈暂未见问题（未逐项复验）；r37/r38 待安装验收；其余可选项已暂缓（见文末「十一、后续（暂缓）」）。

## r84（1.21.2.3142 修复包：精选页触控修复）

- [x] **双击漏出下一视频声音（仅触控双击）**：根因 = 精选页每个 SelectedItem 都建 bpx player（预加载相邻项），r55 core.js 在 document 上监听 `bpc-ctl`；触控双击 preload 向 document 广播 `playPause`，相邻 player 也 play 后被 SelectedItem 的 Player_Play 处理器立即 pause → 漏 0.x 秒。修：preload 把 `bpc-ctl` 派发到本视频 `.bpx-player-container`（bubbles）；core.js 监听端 `ev.target` 为元素且不在本 player `nodes.container` 内则忽略（document 级派发仍兼容视频页）。补丁 `2026-12-31-r84-selected-touch-core` + `-preload`。
- [x] **精选页触控单击改为切「标题」**：`selectedSingleTap(video)` 改为 `click()` 当前 player 的 `.bpx-player-ctrl-clear`（pcSpecialMode 独有「标题」按钮，截图确认右下角「标题」），按钮状态/图标/Player_Summary_Change 同步；缺按钮时兜底切 `.bpx-player-summary-wrap` 显隐；`selectedTap` 定时器传 video。
- [x] **验证**：逻辑测试 15 项 PASS；`node --check` OK；`verify_asar` PASS（94 补丁）；构建 `BUILD SUCCESSFUL in 35 s 323 ms`；HAP 内 asar md5 `c1878c70…` 一致。
- [x] **构建产物**：版本仍 `1.21.2.3142` / `102103142`；signed `309,285,563 B`（sha256 `5cf4fe2c…`）/ unsigned `307,652,368 B`（`c8b41360…`）；已覆盖 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3142-{signed,unsigned}.hap`；未上传发行版。
- [x] **主人真机验证 r84（2026-12-31 16:35）**：主人反馈「看起来没啥问题」（精选页双击不再漏音、单击切标题按钮状态同步）。
- [x] **v1.21.2.3142 Release 完善（2026-12-31 16:4x）**：GitCode + GitHub 两侧名称改 `1.21.2.3142（r84）`，body 初版 278 字技术向，主人 17:5x 要求改大众化文案 → 已换 159 字 5 行（像商用 App 更新日志：优化更新体验/修复已是最新/设置项/精选页；GitCode+GitHub PATCH 200 复核），删除 299 B 占位附件（GitCode asset 516960 / GitHub asset 976468321，DELETE 204；现两侧均无 attach）；GitCode `release_status` 保持 `none`，`v1.21.2.3143` 仍 latest 供主人测试；`latest.json` 仍指向 3143（未改，保证测试更新流程）。
- [x] **GitCode 真实 HAP 已由主人上传（2026-12-31 18:3x）**：signed `哔哩哔哩-1.21.2.3142-signed.hap`（309,285,563 B，digest `sha256:5cf4fe2c…`，asset `518285`）、unsigned（307,652,368 B，`c8b41360…`，asset `518320`）；与本地构建一致；GitCode 3142 `release_status=latest`。
- [ ] **GitHub 3142 附件待主人上传**：上传 signed（GitHub 会去掉中文前缀为 `-1.21.2.3142-signed.hap`）与 unsigned；上传后复核 asset size/digest 与 `latest.json` 的 github 字段一致（signed 309,285,563 B / `5cf4fe2c…`；unsigned 307,652,368 B / `c8b41360…`），并验证 `github.downloadUrl` 匿名 Range 206。
- [x] **3143 测试已删除 + latest.json 已切 3142（2026-12-31 18:4x）**：GitCode 删 3143 attach 516981（204）+ tag（200）→ release 404、latest=3142；GitHub 删 release 505013189（204）+ tag ref（204）→ release 404、latest=3142；两端 `git ls-remote` 无 3143 tag；`latest.json` 改指向 3142（signed asset 信息 + 159 字大众化 body + github 预期字段）push main `cf9c57c`；验证 GitHub raw 200、raw.gitcode 200、GitCode API raw 200、CDN Range 206 `bytes 0-1023/309285563`、live check（模拟 3141）发现 1.21.2.3142 PASS。


## r83（1.21.2.3142：更新器下载保护 + 自动检查更新 + 状态栏沉浸 + 插件设置主题）

- [x] **更新器下载保护（方案 A + 校验）**：自动重试 2 次（1s/3s 退避）+ Range 从 `.part` 续传；4xx 不重试；429 不回退 latest、不重试；列表 per_page=10；下载完成强制校验最终大小（asset.size/Content-Length/Content-Range）与 SHA-256（GitCode `asset.digest=sha256:…`），**校验通过才 rename `.hap` 并 emit `update-downloaded`（才弹「下载成功/立即安装」）**；失败删除 `.part`；已存在文件大小+SHA-256 均一致才跳过；手动连点 3s/自动检查 5min 复用缓存；移除 `.bpc-update-current` 测试钩子。
- [x] **更新失败弹窗**：按阶段区分「重新检查/重新下载」+「前往 GitCode 下载」（下载失败打开对应 tag Release 页，检查失败/429 打开 Releases 列表页；`window/openInBrowser` 走系统浏览器）；文案区分限流/下载失败/校验失败/检查失败；替换上游「前往官网下载 app.bilibili.com」。
- [x] **自动检查更新开关**：设置 → 常规 → 启动选项第二个（开机自动启动下方）新增「自动检查更新」（默认开启）；读写 `bpc/harmony-window-mode/get|set` 的 `autoCheckUpdate`（dataStore 持久化）；关闭时仅跳过启动 + 24h 自动检查，手动「检查更新」不受影响。
- [x] **开机自动启动文字不置灰**：v-checkbox 加 `bpc-autostart-label` 类，CSS 仅保留复选框 disabled 置灰样式，label 文字用 `var(--text1)` 跟随主题。
- [x] **插件设置「鸿蒙设置」**：改成 AntD Card 卡片式板块（标题+正文，与漫游设置一致）；新增「状态栏沉浸」Switch（读写 `immersive`，dataStore 持久化）；窗口行为下拉保留。
- [x] **插件设置深浅色**：AntD ConfigProvider 不再写死 darkAlgorithm，改为读取 `html.bili_dark` + MutationObserver 实时切换（弹窗/通知/Card/Switch/Select/文字全部随软件主题反色）。
- [x] **状态栏沉浸壳层**：app.js 将 `immersive` 落盘 `.bpc-status-immersive`；WebAbility 启动读取 + 300ms 轮询；平板普通模式沉浸时隐藏状态栏并取消顶部避让、页面根 padding 归 0；自由多窗/电脑模式恢复显示状态栏；自由多窗→普通模式按设置判断；视频全屏逻辑同步兼容沉浸；`AppWindowAdapter.applyPadTopRect` / `WebBaseAbility.updateAvoidAreaStatus` / `WebAbility.padTopInset` 均按沉浸判断。
- [x] **状态栏图标/文字颜色**：`applyStatusBarStyle` 读取 `biliDecorMainDark`/`biliDecorPlayerDark`（应用内主题，非系统）设置 `statusBarContentColor`/`navigationBarContentColor` 白色/黑色，1s/500ms decor 轮询实时反色（按 MCP 文档：沉浸式下 statusBarContentColor 不会自动联动，需手动 setWindowSystemBarProperties）。
- [x] **持久化核查**：`harmony-window-mode` 原设置与新增 autoCheckUpdate/immersive 均走 StoreService `dataStore`（electron-store 文件 `store`，与隐私/推送设置同源）；沉浸另落盘 `.bpc-status-immersive`（cache+files）供启动首帧读取。
- [x] **本地验证**：更新器 v4 mock 测试 ALL PASS（成功下载+校验、已有文件跳过、断线 Range 续传、坏哈希 3 次重试后失败且清空 `.part`、429 不回退 latest、list 500 重试）；`verify_asar` PASS；`node --check` 通过；release 构建成功。
- [x] **3143 更新器测试占位 Release（2026-12-31 14:4x）**：GitCode `v1.21.2.3143`（latest，target `3ca4bea`，327 B 占位 `哔哩哔哩-1.21.2.3143-signed.hap`，asset `516981`，digest `1c0c9963…`，匿名 Range 206）+ GitHub `v1.21.2.3143`（id `505013189`，327 B 占位 `-1.21.2.3143-signed.hap`，asset `976475278`，digest 一致，网页 200/匿名 Range 206/完整下载 sha256 一致）已创建；用于安装真实 3142 后测试 r83 新更新器。GitCode 匿名 API 创建后短时出现 429（共享池 10W/h，认证接口 200），客户端 429 降级可借此验证。
- [x] **测试发行版已清理（2026-12-31 18:4x）**：GitCode/GitHub `v1.21.2.3143` 占位 Release+tag 均已删除（release 404）；3142 占位附件已清并换为真实 HAP（GitCode 主人已传 signed+unsigned；GitHub 待主人上传）；两端 latest 均为 3142。
- [x] **r83-fix（2026-12-31 15:2x，版本保持 1.21.2.3142）**：修「检查更新一直显示已是最新」——根因 GitCode `/releases?per_page=10` 默认从旧到新返回（第 1 页 3101…3141，3142/3143 在第 2 页），列表最高 3141 < 当前 3142 → 误判；改为 `/releases?per_page=10&direction=desc`（实测 3143、3142…）+ 列表最高 < 当前版本时 latest API 兜底确认；更新器 mock 7 场景 ALL PASS（新增旧列表兜底场景）。弹窗错误态容器去 `confirm`（`already_new_btn`），左灰「前往 GitCode 下载」+ 右粉「重新检查/重新下载」；「下载成功」两按钮容器去 `confirm`（`downLoaded_dialog_btn`）避免拥挤。asar 92 补丁 `3d51208e…`/79,394,923 B verify_asar PASS；signed 309,269,598 B（`11ff3843…`）/unsigned 307,643,757 B（`3897069e…`），已覆盖 Download 的 3142 本地包。
- [x] **r83-fix2（2026-12-31 16:4x，版本仍 1.21.2.3142）**：① 错误弹窗左灰按钮/文案「前往 GitCode 下载」→「前往仓库下载」（加 textAlign center，6 字在 140px 按钮内居中；点击仍打开 GitCode Releases 页）；② **GitHub 镜像更新检测/下载兜底**：GitCode API 失败（含 429）→ GitHub API `/repos/zhao2596989641/BilibiliPC_hmos/releases?per_page=10` 取最高合法带 signed HAP 版本（GitHub 去中文前缀；用 asset `digest` 校验）→ GitHub 直连下载失败按 `GH_MIRROR_PREFIXES`（ghproxy.net / gh-proxy.com）尝试，沿用重试/Range/大小+SHA-256 校验；GitHub API 403/429 不重试，全部失败保留 GitCode 限流错误弹窗；mock 3 场景（GC429→GH直连、GC429+GH403、GH直连404→镜像）PASS。asar 92 补丁 `c9265d73…`/79,397,251 B verify_asar PASS；signed 309,275,463 B（`595e8f3d…`）/unsigned 307,646,085 B（`bba2a693…`），覆盖 Download 的 3142 包。GitCode raw 静态通道 `raw.gitcode.com/.../raw/main/README.md` 实测 200 text/plain Cache-Control max-age=300（如加 `latest.json` 可走此通道，不占 API 桶；待主人决定）。
- [x] **r83-fix3（2026-12-31 17:1x，版本仍 1.21.2.3142）**：新增根目录 `latest.json` 并作为首选检查/下载通道：检查顺序 latest.json（raw.gitcode.com 主 → raw.githubusercontent.com 备，带 `t=` 破缓存）→ GitCode API → GitHub API；下载优先 manifest 的 GitCode CDN 直链 → GitHub CDN → ghproxy 镜像，重试/Range/大小+SHA-256 不变；常规路径零 API 调用。mock 4 场景（GitCode raw 命中零 API、GitCode raw 失败切 GitHub raw、两者失败回退 GitCode API、manifest 下载 404 切 GitHub 直链）ALL PASS；真实网络 LIVE PASS（raw.gitcode.com→manifest 3143 占位 327B→GitCode CDN→sha256 校验通过，零 API）。实测 raw.gitcode.com 对新推送 latest.json 有几分钟 403「暂不支持预览」传播窗口，GitHub raw 备份可即时兜底；jsDelivr/raw.atomgit.com/GitCode API raw 亦可访问。asar 92 补丁 `2959b914…`/79,401,253 B verify_asar PASS；signed 309,279,653 B（`1fa1b19b…`）/unsigned 307,650,087 B（`9f61681c…`），已覆盖 Download 的 3142 包。**发版 SOP：每次上传正式 HAP 后必须同步更新 latest.json（size/sha256/body/url）并 push main**。
- [~] **待主人安装 3142 真机验证**：① 更新弹窗/下载保护（注意 3142 已是最新，要测新更新器需更高版本占位 Release，如 3143，或另行验证）；② 设置「自动检查更新」开关与重启持久化；③ 插件设置「状态栏沉浸」开关、重启持久化、自由多窗↔普通模式切换、状态栏图标随主题实时反色；④ 插件设置卡片 UI 与深浅色跟随；⑤ 开机自动启动文字不置灰。
- [x] **GitHub 测试 Release（2026-12-31 14:4x）**：用主人临时 classic PAT（`public_repo`）创建 `v1.21.2.3142` Release（id `505011793`，name `1.21.2.3142（r83 测试版）`，target `de0dc20`，非 draft/非 prerelease），上传 299 B 占位附件 `-1.21.2.3142-signed.hap`（asset `976468321`，digest `sha256:61087e7e…`）；GitHub API 上传/改名会去掉非 ASCII 中文前缀（原 `哔哩哔哩-…` → `-…`）；网页 200、匿名 Range 302→206 `bytes 0-0/299`、完整下载 sha256 一致；临时 token 已删除，待主人吊销。
- [x] **正式发行（2026-12-31 18:4x，GitHub 附件待补）**：GitCode `v1.21.2.3142`（name `1.21.2.3142（r84）`、159 字大众化 body、latest）真实 signed+unsigned HAP 已由主人上传并核验 digest；GitHub 3142 name/body 已更新、附件待主人上传；`latest.json` 已指向 3142（github 字段预置，待附件上传后复核）。

## r82（1.21.2.3141：版本比较加固 + 正式 Release）

- [x] **版本比较逻辑加固（主人要求边界检查）**：从前往后逐段数字比较（`1.21.2.3141` 先比 1、再 21、再 2、最后 3141；缺段补 0）；严格解析（2~4 段纯数字，可带 v 前缀；非数字/超 4 段/预发布后缀/单段超 9 位返回无效并跳过，不做 parseInt 截断）；`fetchLatestRelease` 改为以 release 列表取「最高合法版本且带 HAP 附件」的 release（忽略 prerelease/无 HAP/非法 tag；列表失败才回退 latest 接口）；`latest ≤ current` 只 `update-not-available`，**不报错、不降级**（如误传 1.21.2.3040 被忽略并记日志 `version regression ignored`）；当前版本非法时明确报错不崩溃。
- [x] **本地验证**：单元测试 15 条 compareVersion 用例全过（第 1/2/3/4 段决定、缺段、v 前缀、非法/预发布/5 段/超长/空串）；mock 全流程 6 场景全过（低版本不降级不报错、最高版本选择、第 2 段/第 1 段升级、非法/预发布/无 HAP 跳过、列表失败回退 latest）；r81 流程回归 harness（不自动下载/不自动打开、手动下载+手动安装）PASS。
- [x] **构建/版本**：`1.21.2.3141` / `102103141`；asar 87 补丁 md5 `53270a9bdebb5a8817741e0494e6c330` / 79,374,600 B / sha256 `d0b9aa1263e444401dc43b7aa0941c99e309d6f66f79724ee4905f28d19d597c`（verify_asar PASS）；signed HAP 309,238,495 B（`3a8e73f1…`）/unsigned 307,616,389 B（`8899343d…`）；已复制 Download `哔哩哔哩-1.21.2.3141-{signed,unsigned}.hap`；commit `403520c`；tag `v1.21.2.3141` → `403520c`。
- [x] **正式 Release 已创建**：`v1.21.2.3141`（r82，`release_status: latest`，target `403520c`；`/releases/latest?type=latest` 复核 = `v1.21.2.3141`）；`v1.21.2.3140` 空 Release/tag 已撤回；2139/3138 测试版已撤回。
- [x] **附件已由主人网页上传并核验（2026-12-31 00:35）**：`哔哩哔哩-1.21.2.3141-signed.hap`（309,238,495 B，sha256 `3a8e73f19baf62c7690ed45996ddb68cd9c8e0ffff954681eccb092f8c5e0eb`，asset `514961`）与 `哔哩哔哩-1.21.2.3141-unsigned.hap`（307,616,389 B，sha256 `8899343d2d90f340303abe45956a747a2ebe10d39a9a5971d61c423e4095ab14`，asset `514962`）；本地上传脚本因网络断开已停止，改由主人网页上传。
- [x] **上传后复核（2026-12-31 00:35）**：匿名 `GET /releases/v1.21.2.3141` 与 `/releases/latest?type=latest` 均返回 `v1.21.2.3141`（status `latest`，name `1.21.2.3141（r82）`，target `403520c`）；附件 size 与本地一致（309,238,495 / 307,616,389）；匿名 Range 302→206 `Content-Range: bytes 0-0/<总大小>` 与本地一致；正式文档已更新。
- [ ] **下个版本（r83）移除 `.bpc-update-current` 测试钩子**：主人 2026-12-31 00:35 要求——本版已上传且不影响使用，测试钩子先保留，下个版本发布时顺便删除（当前版本只认 CURRENT_BUILD）。
- [ ] **r82 真机验证（可选）**：安装 1.21.2.3141 后验证检查更新/下载/立即安装流程；误传低版本场景可后续用测试 release 验证。

## r81（1.21.2.3140：恢复上游更新流程 + 公共下载目录 + 「在文件夹中显示」按钮）

- [x] **恢复上游安装流程（修上轮自动化一条龙）**：去掉 `scheduleAutoDownload` / `scheduleOpen`；`checkForUpdates` 发现更新只 `emit("update-available")`（前端弹更新日志）→ 用户点「立即更新」→ `update/downloadUpdate` → `UpdateService.downloadUpdate` → 注入 `downloadUpdate(token)` 下载 → 下载完只 `emit("update-downloaded")`（前端显示「立即安装」）→ 用户点「立即安装」→ `update/quitAndInstall` → 注入 `quitAndInstall()` 才 `shell.openPath` 打开并 `app.quit()`。
- [x] **下载目录改到公共目录**：之前 r79/r80 用 `storeService.getDownloadPath()`，默认 `<app.getPath('videos')>/bilibili`；HarmonyOS 的 videos 目录不可授权写入 → B 站回退 `<userData>/bilibili/BiliDownload`（应用沙箱）。r81 改为 `app.getPath('downloads')/com.lyldeer.bilibiliPC`（`/storage/Users/currentUser/Download/com.lyldeer.bilibiliPC`），下载前调用 `systemPreferences.requestDirectoryPermission(下载目录)` 申请 `READ_WRITE_DOWNLOAD_DIRECTORY`；失败才回退 `storeService.getDownloadPath()`/userData。写入前做写探针，失败自动回退并记日志 `[bpc-update] download directory: ...`。
- [x] **弹窗加「在文件夹中显示」**：`patches/fixes/2026-12-31-r81-show-in-folder`（renderer `index.458ec876.js` 3 处）：下载完成状态在「立即安装」左侧新增 `normal_vbtn` 灰色按钮「在文件夹中显示」（与取消安装一致，非粉色 `accent_vbtn`）；`update/downloadProgress` 的 `isDownloaded` 事件保存 `path` 到 `bpcDownloadedPath`；点击调用已有 IPC `system/showItemInPath`（主进程 `handleShowItemInPath` → `shell.showItemInFolder` → CPF `FileManagerAdapter.openItemInFolder` 打开文件夹并定位文件）。
- [x] **本地验证**：Node mock harness 验证 r81 注入逻辑——检查后 1.5s 无自动下载；手动 `downloadUpdate` 才请求目录权限并下载到 `<downloads>/com.lyldeer.bilibiliPC`；下载完不自动打开；手动 `quitAndInstall` 才 `shell.openPath` + `app.quit`（PASS）；renderer `node --check` OK；app.js `node --check` OK；`verify_asar` PASS（87 补丁）；构建 `BUILD SUCCESSFUL in 36 s 901 ms`。
- [x] **构建/版本**：`1.21.2.3140` / `102103140`；asar 87 补丁 md5 `b5f9c6c04576b0454c2382d093a46d43` / 79,372,847 B / sha256 `eca6eec29930dedded66ecd0b3e30fdc2de749b23db26a22abd1fbac689a96d1`；signed HAP 309,240,248 B（`64221c4c…`）/unsigned 307,614,636 B（`dc2aa4f6…`）；已复制 Download `哔哩哔哩-1.21.2.3140-{signed,unsigned}.hap`（本地构建，未上传大包）；commit `b8e96cc`；tag `v1.21.2.3140`/`v1.21.2.3141` → `b8e96cc`。
- [x] **测试 Release `v1.21.2.3141`（latest）**：仅上传 424 B 文本占位 `哔哩哔哩-1.21.2.3141-signed.hap`（asset `514905`，非真实 HAP）；release body 写明验证步骤；`v1.21.2.3139` 测试 Release 已撤回（删 341B 附件 + tag，曾恢复 3137 latest 后切到 3141）。
- [~] **待主人验证 r81（安装 1.21.2.3140）**：① 安装 `哔哩哔哩-1.21.2.3140-signed.hap`；② 设置 → 检查更新 → 只弹 3141 更新日志（不自动下载）；③ 点「立即更新」→ 首次弹出下载目录权限（允许）→ 进度下载 424B 占位文件到 `Download/com.lyldeer.bilibiliPC`；④ 下载完显示「在文件夹中显示」（灰）+「立即安装」（粉），点前者打开文件夹；⑤ 点「立即安装」才打开占位文件（提示无效，预期）并退出应用。
- [ ] **测完清理**：删除测试 Release `v1.21.2.3141` + tag，恢复 stable latest（`v1.21.2.3137` 或正式上传 3140 后切 3140）；正式版再上传真实 signed HAP。

## r80（1.21.2.3139 测试版：仅版本号 +1，用于验证 3138 → 3139 检查更新链路）

- [x] **只升版本号（代码不变）**：`AppScope/app.json5` → `1.21.2.3139` / `102103139`；更新器内置 `CURRENT_BUILD` 同步 `1.21.2.3139`（补丁 `2026-12-30-r79-update-gitcode` n1；asar 86 补丁 md5 `09cb20cfe88c9766ebb30a637a3a4f9b` / 79,370,290 B，verify_asar PASS）；构建 `BUILD SUCCESSFUL in 35 s 118 ms`；本地 HAP：signed 309,234,612 B（`b494c79d…`）/unsigned 307,612,079 B（`20b9f083…`）；**未上传大包**。
- [x] **GitCode 测试 Release `v1.21.2.3139`（latest，tag `e17dda30c581` → `e17dda3`）**：只上传 341 B 文本占位文件 `哔哩哔哩-1.21.2.3139-signed.hap`（asset `514838`，内容为文本，不是真实 HAP），release body 已注明；此前误建的 `v1.21.2.3138` 发行版已撤回（无附件，tag 已删除）。
- [~] **待主人用已安装的 1.21.2.3138 验证**：设置 → 检查更新 → 应发现 `1.21.2.3139`（弹窗显示测试说明）→ 自动下载 341 B 占位文件到 B 站客户端下载目录 → 下载完自动调用 `shell.openPath` 打开（会提示安装包无效，属预期；本次只验证发现/下载/自动打开链路，不验证真实安装）。
- [ ] **正式版**：后续真实验证实际安装时，再上传真实 signed HAP（或等下一正式版本；本地 3139 真实 HAP 已构建未上传）。

## r79（消息通知接入鸿蒙 + 检查更新改走 GitCode，已出包待主人真机验证）

- [x] **原生通知盘点**：`main/app.js NotificationService` 用 Electron `Notification`，仅三类系统通知——每周必看（热门内容推送）、关注UP主更新、主播开播提醒；设置页的回复/@/赞/私信是站内消息中心未读（renderer 轮询），原生 PC 端不发系统通知，本次不伪造。
- [x] **通知接入鸿蒙**：补全 CPF `NotificationAdapter` 缺失的 `CheckNotificationEnabled`/`RequestNotificationPermission` JS 绑定（`NotificationAdapterBind.ets`）；`NotificationAdapter.ets` 新增 `checkNotificationEnabled()`（`isNotificationEnabledSync`，未授权触发授权请求，固定返回 true）、`requestNotificationPermission()`（`requestEnableNotification`）、`resolveNotificationSlotType()`（三类 B 站推送 → `SERVICE_INFORMATION` 服务提醒；其余保持原逻辑）；显式写 `notificationSlotType`（避免默认 OTHER_TYPES 不弹窗）并加 publish 日志；`app.js` 补丁 `patches/fixes/2026-12-30-r79-notify` 去掉 AB 开关依赖、配置缺省视为开启。
- [x] **检查更新改走 GitCode**：`patches/fixes/2026-12-30-r79-update-gitcode`（4 ops）——app.js 开头注入 IIFE 覆盖 `electron-updater.autoUpdater` 的 `checkForUpdates`/`downloadUpdate`/`quitAndInstall`：查公开 `releases/latest?type=latest`（失败回退列表取最高版本）、选 `-signed.hap`、4 段版本号比较、`update-available` 后 800ms 自动下载到 `storeService.getDownloadPath()`（回退 downloads/Bilibili-PC）、复用原 progress/downloaded 事件与前端更新弹窗、下载完成自动 `shell.openPath` 打开 HAP、`quitAndInstall` 重开并退出；保留取消 token 与重置取消态。
- [x] **本地验证**：Node mock harness 全链路通过（真实 GitCode API 检查 no-update / 本地 mock server 的 update-available → 自动下载 → 302 → progress → update-downloaded → shell.openPath）；`node --check` OK；`verify_asar` PASS（86 补丁）；构建 `BUILD SUCCESSFUL in 51 s 388 ms`。
- [~] **待主人真机验证 r79**：① 安装 `哔哩哔哩-1.21.2.3138-signed.hap`；② 首次推送时出现通知授权弹窗，授权后三类推送以「服务提醒」渠道弹出（日志 `[Notification] ... notification pushed ... slot=2`）；③ 设置页「检查更新」应提示已是最新（当前 3138 > GitCode latest 3137）；测有更新流程可在 `v1.21.2.3138` 上传后写 `Download/.bpc-update-current`=`1.21.2.3137` 再检查（或等 r80）。
- [ ] **上传 GitCode 发行版 `v1.21.2.3138`（latest）**：待主人验证通过并明确放行后再上传 signed+unsigned。

## r78（热门/动态/收藏等卡片长按稍后再看，已验通过）

- [x] **热门/动态/收藏等页面卡片长按显示「稍后再看」**：根因 `cardAt` 只认首页 `.app_home--video-item`，CSS 也只对首页外层生效；热门（综合热门/每周必看/入站必刷/排行榜）、动态、收藏等页面的卡片是 `BiliVideoCard`（根 `.bili-video-card`）且外层类不同 → 长按无反应。修：补丁 `patches/fixes/2026-12-29-r78-card-longpress`（`main/assets/bili-preload.js`，3 处）：① CSS 加 `html.bpc-touch-input .bili-video-card.bpc-longpress-hover .bili-watch-later{display:flex!important}` + `.bili-video-card__mask{visibility:hidden!important;opacity:0!important}`；② `cardAt` 在首页分支后回退 `closest('.bili-video-card')` 且须 `querySelector('.bili-watch-later')`；③ 长按日志带 `cls`。**不新增**任何三点菜单逻辑（无 `.video_card--more` 的卡片不弹菜单；首页仍走 r68/r69 菜单分支）；1 个补丁，总 84 补丁。
- [x] **r78 构建（2026-12-29 23:4x）**：`1.21.2.3137` / `102103137` release（BUILD SUCCESSFUL in 1 min 9 s 88 ms）；asar 84 补丁 `f14ee0cf…` / 79,350,072 B（verify_asar PASS；preload 262,421 B / delta 227,067）；signed HAP 309,208,668 B（`afce96fa…`）/unsigned 307,588,873 B（`47b31a68…`）；已复制 Download；未上传发行版。
- [x] **主人平板验证 r78（2026-12-29 23:5x 反馈「OK啦，辛苦鲸鲸啦，没啥问题了」）**：主页热门 → 综合热门/每周必看/入站必刷/排行榜 卡片长按显示「稍后再看」按钮并能点；动态页视频卡片长按同样；我的 → 收藏视频卡片长按同样；无三点按钮的卡片长按不出现三点菜单；首页卡片长按行为不变；点卡片外/再长按其他卡片可收起
- [x] **GitCode 发行版 `v1.21.2.3137`（latest）已上传（2026-12-29 23:59–12-30 00:05）：tag `v1.21.2.3137` → `2e0ed8a`；release `1.21.2.3137（r78）`、`release_status: latest`（`/releases/latest?type=latest` 复核 = `v1.21.2.3137`）；附件 signed 309,208,668 B（asset `510577`）/ unsigned 307,588,873 B（asset `510581`），匿名 Range 302→206 校验一致**；主人 2026-12-29 23:5x 放行「上传发行版吧」；`v1.21.2.3136` 已撤回

## r77（冷启动隐藏 input 唤醒输入法，已验通过）

- [x] **冷启动隐藏 input 唤醒输入法**：根因 `render/assets/index.458ec876.js` 主界面入口 `mc()`（`app/mainProcessReady` 后执行、冷启动一次）创建离屏隐藏 `input`（`left:-1000px`）并 `focus()`、200ms 后 `blur()`；平板等带虚拟键盘设备冷启动时输入法弹出约 0.5s 后消失。修：补丁 `patches/fixes/2026-12-29-r77-startup-ime` 在 focus 前给该隐藏 input 加 `readOnly=!0` + `setAttribute("inputmode","none")`，保留原 focus/blur 时序；1 个补丁，总 83 补丁。
- [x] **r77 构建（2026-12-29 23:1x）**：`1.21.2.3136` / `102103136` release（BUILD SUCCESSFUL in 1 min 12 s 288 ms）；asar 83 补丁 `5c7be749…` / 79,348,735 B（verify_asar PASS；index.458ec876.js 534,114 B / delta +408）；signed HAP 309,210,004 B（`c38d962a…`）/unsigned 307,587,536 B（`3c71000d…`）；已复制 Download；未上传发行版。
- [x] **主人平板验证 r77（2026-12-29 23:2x 反馈「OK，没啥问题了；平板端算是基本适配完毕了」）**：冷启动不再唤醒/闪现输入法；输入法输入、键盘快捷键、鼠标/触控正常
- [x] **GitCode 发行版 `v1.21.2.3136` 已上传后按主人指示撤回（2026-12-29 23:4x）**：删除 signed/unsigned 附件（asset `510462`/`510474`）+ 删除 tag `v1.21.2.3136`（API DELETE tags 200）→ release 查询 404；`/releases/latest` 回退 `v1.21.2.3121`（PATCH 补回 `release_status: latest`）；本地 tag 已删。撤回原因：主人发现热门/动态/收藏卡片长按稍后再看缺失（→ r78），先撤回待修后再发

## r76（播放页顶栏扩展按钮配色/字体/间距，已验通过）

- [x] **顶栏扩展按钮（扩展功能/弹幕时间轴）图标/文字/间距修正**：根因 `extensions/bilibili/page.js` 注入的两个按钮 SVG path 硬编码 `fill="#ffffff"`（不跟播放页主题）；`.extension` 无左间距（箭头组左 10px、右 0）。修：新扩展补丁 `patches/extensions/2026-12-29-r76-player-header`（`extensions/bilibili/bilibili.css`）：图标 `fill:currentColor!important`（跟随 `html.bili_light/bili_dark` 的 `--text1`，即播放页自身主题）、`.text` 显式继承字体/颜色、图标右距 4px（对齐原生 `.mr_4`）、`.extension{margin-left:10px}`（与左侧间距对齐；原生按钮/箭头组不动）。
- [x] **r76 构建（2026-12-29 22:3x）**：`1.21.2.3135` / `102103135` release（BUILD SUCCESSFUL in 38 s 510 ms）；asar 82 补丁不变 `41c6ed02…` / 79,348,552 B（verify_asar PASS，extension_patches 2 条）；signed HAP 309,210,187 B（`0b1753aa…`）/unsigned 307,587,353 B（`e5a57424…`）；已复制 Download；**未上传发行版**；session `docs/sessions/2026-12-29-r76-player-header-buttons.md`
- [x] **主人平板验证 r76（2026-12-29 22:5x 反馈「可以了」核验通过）**：浅色播放页（含播放页单独浅色/系统深色）两图标变深色、深色变浅色；三按钮文字颜色/字体一致；箭头组左右间距均 10px；顶栏三按钮功能正常
- [ ] 待主人放行：上传 GitCode 发行版 `v1.21.2.3135`（latest；当前最新仍是 v1.21.2.3121）

## r75（触控右侧栏小把手跟随控制栏，已验通过）

- [x] **触控模式 `.btn-toggle-panel` 跟随播放器控制栏显隐**：根因 `player.38376ca7.js` 的 v-show 条件只认 `isMouseActive`（mousemove/1s）或按钮 hover；触控 tap 走 `bpc-ctl toggle` 改 `ctrlStore` → `.bpx-player-container[data-ctrl-hidden]`，不驱动把手。修：`patches/fixes/2026-12-29-r75-player-handle`（preload r69 注入 CSS 增加两条规则；`:not(.screen_mini):not(.play_local):not(.player-float)` 作用域；`html.bpc-touch-input` 下控制栏可见→把手 `display:flex!important;visibility:visible!important`，否则 `display:none!important`）。鼠标模式原逻辑不变。
- [x] **r75 构建（2026-12-29 22:06）**：`1.21.2.3134` / `102103134` release（BUILD SUCCESSFUL in 42 s 701 ms）；asar 82 补丁 `41c6ed02…` / 79,348,552 B（verify_asar PASS）；signed HAP 309,210,514 B（`f80dad45…`）/unsigned 307,587,027 B（`ae9639dd…`）；已复制 Download；**未上传发行版**；session `docs/sessions/2026-12-29-r75-touch-player-handle.md`
- [x] **随 r76 包验证通过（主人 2026-12-29 22:5x 反馈「可以了」）**：播放页（右侧有侧栏）触控点视频显隐控制栏时，`>` 小把手与控制栏一起出现/消失；全屏/暂停/切集同样；鼠标模式不变；小把手点击展开/收起侧栏正常
- [ ] 待主人放行：上传 GitCode 发行版 `v1.21.2.3134`（latest；当前最新仍是 v1.21.2.3121）

## r74（r73 审计项修复批，已出包待验）

- [x] **ArkTS 壳层**：B1 `unMaximize` 平板普通模式早退；B2 `setFullscreen` 已 FULL_SCREEN 跳过 maximize；B4 `fsReqStartAt` 提前到 onWindowStageCreate；B6 置前内容就绪门控 + `pendingRaiseIds`；A4 `bpcFocusedWindowId` 播种/清理 + `restore().then` 置前链；A5 定时器统一登记/清理；B5 `bpcPadFs` 改本窗口 LocalStorage + 切模式复位；B3 2in1 PadModeFile 首写；A10/D1 `AppBridgeFile`；D2 `PadRectUtil`；D3 nudge 复用；C1 删页面 `getStatusBarHeight`。
- [x] **asar/preload 8 补丁**：A1 `nav:` 主窗执行；A2 非 embedded PiP recover；A3 harmony-window-mode 状态机重写 + 冷启动残留 pad 过滤；A11 fs-req 按窗口分文件；A6/A7/A8/A9/B8/C2/C4/C9/D4-fromTouch 触控修复与清理。
- [x] **工具链/manifest**：T1 apply_patch ops/marker + `replay_all.py`（仅 pristine 重放）；T2 3 个 delta；T3 verify_asar 补 md5/扩展 page.js/文件 delta + fetch-asar 自动重放；T4 移出 pad-ui-pip v2/v3；T5 临时文件/原子写；C7/C8；D5 parse_asar/备份 helper。
- [x] **r74 构建（2026-12-29 20:58）**：`1.21.2.3133` / `102103133`（release，BUILD SUCCESSFUL in 59 s 613 ms）；asar 81 补丁 `4cf99f3b…` / 79,347,799 B（verify_asar PASS）；signed HAP 309,211,266 B（`fc11f589…`）/unsigned 307,586,274 B（`53f7fe11…`）；已复制 Download；**未上传发行版**；session `docs/sessions/2026-12-29-r74-audit-fixes.md`
- [ ] **待主人平板验证 r74**：见 session §3 清单（快捷栏/托盘 nav、多窗口 PiP 返回、跨窗口置前、平板普通/自由多窗全屏进出、鸿蒙设置快速切换与 2in1 冷启动、顶部避让/文件桥、触控精选/长按输入框/鼠标右键/直播 iframe 等）；日志关键字 `[harmony-wm]`、`[fs-bridge]`、`[raise]`、`[pad-top]`、`[bpc] pip recover event -> window`
- [ ] 待主人放行：上传 GitCode 发行版 `v1.21.2.3133`（latest；当前最新仍是 v1.21.2.3121）

## r72（全屏/窗口状态同步 + 跨窗口打开置前，已验通过）

- [x] **全屏后回桌面再返回，退出全屏不同步 / 系统三键还原后进全屏不同步（r72）**：15:04 日志证据——15:02:05–07 等三轮 `fs-exit retry 1/3..3/3`（Electron `win.setFullScreen(false)` 后 `isFullScreen()` 仍 true）；15:03:26/42 `ExecuteRecover: Recover fail, already MODE_RECOVER`（1300001）——Electron/CPF 全屏状态与原生窗口失步。修复：preload fullscreenchange 进出都 invoke `window/setFullScreen(cur)`；app.js `handleSetFullScreen` 写 `.bpc-fs-req`（`<t> <wid> <fs>`，`win.getWindowId()`）；WebAbility 100ms 轮询按 wid 匹配后原生校准：平板普通模式 `applyVideoFullscreenState`（bpcPadFs/系统栏/顶部矩形），自由多窗/电脑模式 `want=true`→`maximize(ENTER_IMMERSIVE)`、`want=false`→`recover()`（最多 3 次复核）；`unMaximize` 已 FLOATING 时跳过 recover（不再 1300001）。
- [x] **跨窗口打开内容不置前（r72）**：WebAbility 在 `windowStageEvent ACTIVE`/`windowEvent WINDOW_ACTIVE` 写 `AppStorage.bpcFocusedWindowId`；AppWindowAdapter 新增 `raiseWindowToFront(id)` → `window.shiftAppWindowFocus(focusedId, targetId)`（失败 200ms 重试一次），`showWindow` 非 hidden 分支与 `activateWindow` 调用；app.js 7 个补丁在 `createOrFocusPlayerWindow`（复用播放窗）、`createOrFocusLiveRoomWindow`、`focusMainWindow`、`openMainWindowPage`、`focusPlayerWindow`、`openUniversal`、`createOrFocusMainWindow` 的 show() 后补 focus()。
- [x] **r72 构建（2026-12-29 18:43）**：`1.21.2.3132` / `102103132`（release，BUILD SUCCESSFUL in 3 min 8 s；升版后重建）；asar 75 补丁 `a45c8dc9…` / 79,341,922 B（verify_asar PASS；app.js 994,657 B / preload 257,319 B；node --check PASS）；signed HAP 309,201,635 B（`8c0c421b…`）/unsigned 307,579,521 B（`3187ee94…`）；已复制 Download；**未上传 GitCode 发行版**；session `docs/sessions/2026-12-29-r72-fullscreen-sync-window-raise.md`
- [x] **主人平板验证 r72（2026-12-29 20:33 反馈「r72 没啥问题，核验通过」）**：① 全屏视频→回桌面（不退出全屏）→回播放页→退出全屏：页面与播放窗一起退出；日志 `fs-req wid=… fs=0`、`[fs-bridge] got wid=… fs=0`、`[fs-bridge] recover attempt=…`；② 全屏视频→系统三键还原→视频页点全屏：窗口与页面一起全屏；日志 `[fs-bridge] maximize attempt=… status=…`；③ 多窗口主窗点视频→播放窗置前、播放页点 UP 主头像→主窗置前、直播/外链窗同理；日志 `[raise] shift focus ok A -> B id=…`；④ r71/r70/r69 回归；关键日志均为 warn 级
- [ ] 待主人放行：r72 已验通过，上传 GitCode 发行版 `v1.21.2.3132`（latest；当前最新仍是 v1.21.2.3121）

## 一、待主人确认（Phase 0 前）

- [x] **应用显示名**：`哔哩哔哩`（已确认）
- [x] **vendor**：`lyldeer`（已确认；含义：开发厂商名称，≤255 字节、可缺省，用于“关于”页等展示）
- [x] **版本号**：2026-12-21 定 `0.0.1` / `1000000`（Phase 0 占位）→ 2026-12-26 r40 按旧项目规则定 `1.21.2.3101` / `102103101`（上游前三段 1.21.2 + 自编译段 3101；见 DECISIONS D-016）→ **2026-12-27 r42 升 `1.21.2.3102` / `102103102`**（维护期 bugfix 小版本 +1，含 r41 min-close fix）
- [x] **应用分身**：保留 `multiAppMode: appClone / maxCount 5`
- [x] **签名**：由主人在 DevEco 中使用自动签名（新包名需新签名材料）
- [x] **许可证**：上游 msojocs/bilibili-linux 为 MIT（Copyright (c) 2022 msojocs）；**2026-12-27 更正**：旧壳工程壳源自 5-Super-Rookie-5/bilibili-electron-HarmonyOS（MIT，Copyright (c) 2025 5superrookie5），仅旧壳工程壳框架源自该仓库（旧壳鸿蒙特性为本项目作者开发）→ README §六 鸣谢 + NOTICE + LICENSES/5superrookie5-…MIT（D-018、D-020）；仓库自有内容 2026-12-27 起为 MITNC-1.0（D-017）
- [x] **新 git 远端**：已添加 gitcode remote 并推送 `main`（`git@gitcode.com:zhao2596989641/BilibiliPC_hmos.git`）

## 二、已完成（2026-12-21）

- [x] 方向决策：方案 1（Electron + CPF v40 + 官方壳基线），写入 PLAN / DECISIONS
- [x] 旧仓库迁移：根内容 + `.git` 迁入 `codes/bilibili-electron-HarmonyOS`，路径/冲突处理完成，提交 `c3b0b5a` 并推送 gitcode
- [x] 新项目骨架：`codes/bilibili_PC`（AppScope、build-profile、hvigor、oh-package、electron/web_engine 占位、2in1）
- [x] 新项目文档体系：README、NOTICE、LICENSE、docs/*（STATUS/PLAN/ARCHITECTURE/DECISIONS/TASKS/UPSTREAM/PLAYBOOK/LOGBOOK/sessions）
- [x] 本地 `git init -b main` + 初始提交（待远端）
- [x] 主人确认字段：显示名 `哔哩哔哩`、vendor `lyldeer`、版本 `0.0.1`/`1000000`、保留分身、DevEco 自动签名、LICENSE 与 linux 上游一致

## 三、Phase 0 · 最小可启动

- [x] P0-1 下载 CPF v40 发布包 `v40.0.1.20261028.2-release.zip`（385,446,137B），sha256 `5268fe3c994ec2ce48a999fd6b5029d9cb0e409b07c0395e2a6072e50cb3e1ac`
- [x] P0-2 解压并检查 `ohos_hap`：electron / web_engine / account_quick_login + 资源 + 3 个 so；版本 `Electron/40.1.0`、`Chrome/144.0.7559.76`（已核对二进制字符串）
- [x] P0-3 官方 `ohos_hap` 已导入 `bilibili_PC`（electron / web_engine / account_quick_login；官方文件零改动，仅改本项目需要字段）
- [x] P0-4a bundleName → `com.lyldeer.bilibiliPC`、deviceTypes → `["2in1"]`（4 个 module.json5）；`EntryAbility_label` → 哔哩哔哩
- [x] P0-4b DevEco 自动签名（主人 2026-12-22 完成；签名材料在 `~/.ohos/config/`，不入库）
- [x] P0-5 默认 app 构建成功（signed HAP 220,399,091 B；`hap-sign-tool verify-app` 通过；HAP 内包名/版本/2in1/so/默认 app 已核对）；**真机安装启动待主人**
- [x] P0-6 记录 Phase 0（session + UPSTREAM/LOGBOOK）+ so manifest（`vendor/cpf/v40/manifest.json`：来源/sha256/大小）
- [x] P0-7 签名后 HAP 复核完成；真机安装启动 + 主窗口验证通过（2026-12-23 主人确认能正常加载网页）
- **验收**：官方壳 + 默认 app 在设备上能构建、安装、启动。

## 四、Phase 1 · 播放链路 Go/No-Go

- [x] P1-1 取上游最新 B 站 asar：最新 release 为 **v1.21.2-1**（2026-12-17）；`bilibili-asar-v1.21.2-1.tar.gz`（63,174,485 B，sha256 `337acdf7…`）已下载校验；asar 79,069,690 B / 7,842 文件 / sha256 `33e69726…` / version 1.21.2
- [x] P1-2 用上游 `app.asar`（v1.21.2-1，未打补丁）替换默认 app；signed HAP 构建成功（310,008,674 B；HAP 内 asar sha 一致）
- [x] P1-3a 真机验证：启动、首页、点视频/播放正常（2026-12-23 主人反馈）
- [x] P1-3b 登录后登录状态不刷新：根因=`webContents.loadURL(同 URL)` 不重载；已打 `fix(window-replace v1)`（同 URL 改 `reload()`）；主人 2026-12-23 验证通过
- [x] P1-4a 全屏、小窗：主人 2026-12-23 验证通过
- [ ] P1-4b 暂停几分钟→恢复；切后台/回前台：**待验收**（主人后续测）
- [x] P1-5 静态检查 7 个 `.node`：全部 N-API；win-x64 / mac-universal / linux-x64 ELF，无 OHOS-arm64；启动路径不加载（仅在 IS_WIN / IS_MAC / mouse/keyboard 访问时 require）；真机日志未见加载报错
- [x] P1-6 Go/No-Go 报告（Go）：[docs/reports/PHASE1-GoNoGo.md](reports/PHASE1-GoNoGo.md)；v40 无阻塞问题，不需要回退 v37
- **验收**：播放链路通过或明确阻塞点 + 回退方案。

## 五、Phase 2 · 壳功能重建（2026-12-23 开始）

- [x] P2-X 旧壳 477 处补丁分类迁移表 + v40 官方壳差距清单 → `docs/reports/PHASE2-shell-feature-inventory.md`
- [x] P2-0 `feat(is-ohos v1)`：index.js `app/getInitInfo` 注入 IS_OHOS/platform=ohos；主人 2026-12-23 回归通过（启动/登录/首页/播放/全屏/小窗无回归；三键/主题/托盘/阴影未见异常）
- [x] P2-1 AVSession/媒体播控（**精简重建**，2026-12-23 第四轮验收通过）：
  - [x] P2-1a ArkTS：新建 `web_engine/src/main/ets/adapter/MediaSessionAdapter.ets`（AVSession 会话/命令/元数据/封面 + 本地 HTTP 媒体桥 keep-alive/长轮询，40,438 B）；`AdapterModule` 绑定 + `WebAbility.onWindowStageCreate` 启动（start 幂等）
  - [x] P2-1b preload 桥：`patches/features/2026-12-23-media-bridge/`（28,106 B 精简桥段，append 模式；状态上报/命令长轮询/探针，不含旧壳 guard/warm-show/share/quickbar 等）；`patches/features/2026-12-23-sendkey/`（index.js 末尾 `window/sendKey` IPC）；`patches/apply_patch.py` 支持 append
  - [x] P2-1c 应用两补丁并构建：asar md5 `af78193b…` / sha256 `48e48056…` / 79,098,737 B；signed HAP 310,122,696 B（第一轮验收包；相对上游仅 3 文件变）
  - [x] P2-1e 第二轮修复（2026-12-23，验收结果：封面 ✅、最小化点卡片 ❌、关播放窗释放 ❌）：封面 → 壳层 `api:` 源（view/live 接口取图 → 下载解码 PixelMap）；卡片点击 → want 带 `bpcLaunchTarget=player`，`WebAbility.onNewWant` 调 `focusPlayerWindowOnLaunch()` 并跳过 second-instance；关闭播放窗 → `AppWindowAdapter.hideWindow/closeWindow` 通知 `onWindowHidden` 销毁 AVSession、`showWindow` 通知 `onWindowShown` 重新接纳；preload 状态带 `wid`（新 IPC `bpc/windowId`）；asar md5 `ac2e161f…` / sha256 `9101157f…` / 79,100,486 B；HAP 310,144,656 B（sha256 `d5a01018…`）
  - [x] P2-1f 第三轮修复（2026-12-23；验收：最小化点卡片**闪退**）：根因=三个窗口 id 不同源（Electron `win.id`=2 / CPF 窗口键 `browser4` / OHOS 系统窗口 id=671、672）；修复：`bpc/windowId` 返回 `{eid, wid}`、`resolveWindowKey` 映射、launch want 带 `bpcTargetWindow`、`activateWindow` 最小化先 `restore`、延迟兜底聚焦；asar md5 `7b0290b5…` / 79,102,085 B；HAP 310,160,668 B（sha256 `8cae3da2…`）。**但 v3 在预热播放窗 getWindowId()=-1 时回退 eid=2，导致本修复未生效并引发第四轮所述崩溃。**
  - [x] P2-1g 第四轮崩溃修复（2026-12-23，待验收）：第三轮日志 `cppcrash-...-20261223171412760.log` + `This PC-1798017279-hilog.txt` 显示：17:13:55.805 `getWindowId(4) => -1`（预热窗 Ability 未创建）→ 17:14:01 status `wid=2, eid=2` → `setLaunchAbility ok (playerWid=2, bpcTargetWindow=browser2)` → 17:14:12 点卡片 `onAcceptWant -> bpcTargetWindow browser2`（不存在）→ 系统新建 Ability → `get unique id: browser4`（队列残留）→ `Ability already created: browser4` → 重复窗口 `[676, bilibiliPC2]` → `HandleContentLoaded` abort。修复：① preload v4：wid 未解析保持 0（不用 eid 顶替）、启动/视频挂钩/visibilitychange/focus 时重查、解析后立即 `report(true)`；② `MediaSessionAdapter.isKnownWindowKey` 校验，仅 `wid>0 && 已知` 才写 launch 目标、`focusPlayerWindowOnLaunch` 未知返回 false；③ `WebAbilityStage.onAcceptWant` 仅当 `GlobalThisHelper.hasActiveBrowserId(browserN)` 才返回 bpcTargetWindow，否则回退；④ `StringStack.contains` / `GlobalThisHelper.hasActiveBrowserId`；⑤ `WebAbility` ACTIVE 加日志 `stage ACTIVE -> active browser id browserN`；⑥ `onAcceptWant` 的 `instanceKey` 分支在 want 同时带 `xcomponentId` 时不再 `cacheUniqueId` 入队（消除残留实例键）。asar md5 `4d6145567c23f59c764f1e7af1aa7301` / sha256 `d431faaebd843b1a6ba1fe180ed0ce5fc5af8c5cfa916cba79548157009e21ad` / 79,104,304 B；HAP **310,154,713 B（sha256 `4c09a94fb508ae107a417903f27b947acd7aa3c96c87b9ac2e312f0c76f257c0`）
  - [x] P2-1d 主人真机验收（第四轮，2026-12-23 18:0x）：**通过**——最小化点卡片正常唤起播放窗（不闪退）、关播放窗释放播控 OK；已过：标题/进度/控制/hover/回归/封面/非最小化点卡片
  - 说明：旧壳 `MediaSessionAdapter` 里混着的下载通知/碰一碰/快捷栏/托盘/开屏/主题/迷你控制等**未搬**，后续任务按需加路由与钩子；应用分身端口分段（23333 + appIndex*10）已带入但尚不分身验证
- [x] P2-2 接续/分享/碰一碰（2026-12-24 第十二轮，**已验收通过**）：v40 自带 `ShareAdapter`（系统分享面板）与 `ContinueAbility`（应用接续）保留；移植旧壳 `ContinuationShareAdapter.ets`（非主窗 knockShare/gesturesShare 注册 + 大卡分享）+ `utils/ShareMetaService.ets`（页面分类/元数据/封面缩略图/b23 短链）；`WebAbility`/`AdapterModule`/`Index` 接线；`MediaSessionAdapter` `onMediaStatus` 预热 + `POST /share/page` 路由；preload 移植 share-card pageTick（页面信息/全屏图片/窗口几何/心跳/gone）。待验收。
- [x] P2-3 剪贴板/截图/快捷栏/弹窗：剪贴板/截图主人确认不需要（2026-12-24）；弹窗用 v40 自带 DialogAdapter；快捷栏（QuickBarTasks / Dock 快捷方式）已实现，2026-12-25 快捷栏右键验收通过。
- [~] P2-4 窗口/三键/托盘/主题/深色开屏/preload 注入（v40 已有基础：全屏/小窗已验证；**主题/开屏第一轮已构建待验收**；随后补三键配色、托盘菜单、关窗行为、其它 preload 注入；**丢弃 win-show-early/warmshow/guard 等历史绕过**）
  - [x] P2-4a **主题跟随系统 + 深色开屏**（2026-12-24 第四轮验收通过）：
    - 第一轮（已部分通过）：壳层 `startWindow` 深色资源 + logo + `FOLLOW_SYSTEM`；`WebAbility` 首帧底色；preload 前置 `feat(theme-system v2)`。主人验收：启动页深色 ✅；跟随系统 ❌（matchMedia / nativeTheme 在 OHOS 都不可靠）；视频页启动页 logo ❌。
    - 第二轮（已验收：主题通过）：`SystemThemeFile.ets` 壳层把 `config.colorMode` 写 `.bpc-system-theme.json`（WebAbility/WebAbilityStage 启动 + 配置更新）；preload `theme-system v3` 优先读该文件（400ms 节流 / 1s 轮询；缺失回退 `bpc/systemTheme` → matchMedia）；变化时重上色 + `bpc/systemThemeChanged` → 主进程更新 `isSystemDarkTheme` + `emitAppThemeChange('SystemTheme')` 广播 `config/themeChange`；`bpc/log` 改 electron-log；`AppWindowAdapter` `StartOptions.hideStartWindow: true`；`NativeThemeAdapter.DARK_BACKGROUND_COLOR` → `#FF17181A`。
    - 第三轮（验收：系统跟随通过；播放页图标仍在）：视频页 logo 根因 = `start_window.json` 的 `startWindowType: REQUIRED_SHOW` 强制显示、无视 `hideStartWindow` → 改 **`OPTIONAL_SHOW`**；`LaunchHelper` 16000067 回退分支保留 `hideStartWindow`。
    - 第四轮（已构建待验收）：① 播放页 logo——按旧壳修法，`AppWindowAdapter.createWindow` 对非主窗传 **透明 64×64 `StartOptions.startWindowIcon`**（`image.createPixelMapSync`），保留 `hideStartWindow`/`OPTIONAL_SHOW` 双保险；② 白闪——`sendkey/new.txt` 开头新增 main-system-theme v4（index.js 读 `.bpc-system-theme.json` 设 `nativeTheme.themeSource`，`bpc/systemThemeChanged` 同步更新）；③ 开屏序列——`NodeHandleWindow` 加 ArkUI splash overlay（主窗 `showSplashOverlay` + `AppStorage.bpcSplashReady`，30s 兜底），media-bridge `watchSplashReady` 监听 `#bili-splash` 移除 → `/probe?event=splashReady` → `MediaSessionAdapter` 置 `bpcSplashReady=true`；④ 30s 冷启动——已分析 19.3s 静默（见 session §10.3），加 `preload start`/`preload end`/`startup systemTheme`/`splashReady` 打点。详见 `docs/sessions/2026-12-23-p2-4-theme-splash.md` §10
    - 第四轮验收（2026-12-24 12:48 主人）：**通过**（「看起来没什么大问题了」）。播放页透明启动图、开屏 overlay/白闪修复均通过；P2-4a 完结。
    - 第六轮（2026-12-24 19:0x，待验收）：开屏末尾网页大 logo——preload（theme-snippet）注入 CSS `#bili-splash{display:none!important}` + media-bridge `watchSplashReady` 延后 260ms 再 probe（等首页首帧提交）；全屏悬停——`AppWindowAdapter.setFullscreen` / `WebAbility` 全屏分支 `ENTER_IMMERSIVE_DISABLE_TITLE_AND_DOCK_HOVER` → `ENTER_IMMERSIVE`（MCP：ENTER_IMMERSIVE=悬停热区显示标题栏和 dock 栏）。
    - 第五轮日志排查：30s 冷启动未复现（新日志主窗 13.6s 显示、preload 96ms、无 19s 静默）；首次播放窗预热 24.4s 空档 → `sendkey/new.txt` 新增 `browser-window-created` → `webContents.setBackgroundThrottling(false)`（`[bpc-main] backgroundThrottling=false window=…`）。
  - [~] P2-4b 三键配色（已实现，待验收）：`theme-snippet` 暴露 `__bpcThemeState`；media-bridge 上报 `/probe?event=theme-decor&main=..&player=..`；`MediaSessionAdapter` 写 `AppStorage.biliDecorMainDark/biliDecorPlayerDark`；`WebAbility` 轮询并调 `setDecorButtonStyle`（主窗 1s / 非主窗 500ms），日志 `decor button -> dark/light (win=…)`。
  - [~] P2-4c 托盘菜单 + 退出（已实现，待验收）：新增 `patches/fixes/2026-12-24-tray-menu`（app.js 旧壳 12 项 + 退出）与 `patches/fixes/2026-12-24-tray-nav`（web `goToPage` 补 MinePage/MineWatchLaterPage/MineFavoritePage/MessagePage）；`StatusBarManager` 修 `moduleName='electron'`、separator 分组、菜单去重。
  - [~] P2-4d 关窗行为（已实现，待验收）：media-bridge 监听 `window/willClose`（仅 player.html）立即 pause；关播放窗隐藏不带走主窗（已由日志 12:41 确认 OK）；全屏关窗新增 `patches/fixes/2026-12-24-close-owner`（非主窗 `setFullScreen(false)` + 0ms 补发 `window/leaveFullScreen`/`fullScreenChange` + 1200ms close-watchdog）；`sendkey/new.txt` 新增 quit-by-close-main（主窗 `prependListener('close')` 读 `getIsQuitByCloseMain` 为真则 `app.quit()`）。日志 `close-fs` / `close-watchdog` / `hidepause` / `quit-by-close-main`。
  - [x] P2-4b2 系统三键接入（2026-12-24 第八/九轮，**已验收通过**）：`WebAbility` `applySystemButtons`（普通窗口 `(true,true,true)`；小窗 `(false,false,true)`）+ `setWindowDecorHeight`（主窗 75 / 播放窗 48 / 小窗 55）+ `DecorButtonStyle` 几何（间距 10、距右 主窗 32 / 播放窗 17 / 小窗 12）对齐原网页三键位置；`AppWindowAdapter.setUseNativeFrame` 不再隐藏三键；preload `injectWinBtnHideCss`（visibility:hidden 隐藏网页三键/分隔线/小窗关闭图标，保留占位不动间距）+ `reportMiniMode`（`.app_player.screen_mini` / `body.bili_mini` → `/probe?event=miniMode` → `AppStorage.biliMiniWid`）；`MediaSessionAdapter` 解析 `miniMode`（第九轮：加 `v` 控件显隐 → `biliMiniCtrl`）；preload 改 MutationObserver 观察 `.app_player`/`body` class（旧壳 mini-ctrl v2 同款），小窗关闭 × 跟随控件显隐（`001`/`000`）。
  - [x] **第十三轮（2026-12-24 22:3x，直播窗首次点击不出窗口修复）**：已验收通过（直播/碰一碰正常，不串味）。
  - [~] **第十七轮（2026-12-25 00:3x，启动托盘三项闪现修复）**：日志 00:22:10 菜单首次下发即 3 组 3/5/2（lastHasPlayer undefined 未默认隐藏），00:22:17 首个 /share/page 才变 2 组；updateMenuForPlayerState 在菜单未到时 return 不记状态。修：SetContextMenu 默认 lastHasPlayer=false 并按状态先设 enabled；updateMenuForPlayerState 菜单未到也记状态；仅 ArkTS，asar 不变（e4536a60 / 79,180,353 B）；HAP 310,533,717 B。另：快捷栏右键已验收通过；直播页加载慢归明日性能优化。
  - [~] **第十六轮（2026-12-24 23:1x，托盘三项消失 + 直播加载加固）**：根因——关播放窗走 hideAbility 页面实例仍在、visibilityState 不变，preload 继续心跳 /share/page → hasPlayerWindow 恒 true（日志 23:06:56.708 onWindowHidden 已置位但无 hasPlayer=false）。修复：preload 包装 ipcRenderer 捕获 `window/forceClose` 立即 reportGone + 可见时重置 goneSent；播控中心判定复用：`MediaSessionAdapter.isPlayerWindowHidden()`（hiddenPlayerWindowId>0）→ `ShareMetaService.hasPlayerWindow(ignorePlayerPage)` 忽略 player.html；`live-show v2`：先 show 后延迟 400ms loadURL + did-fail-load 重试×2 + `live-room load failed/done` 日志；asar `e4536a60` / 79,180,353 B（app.js 966,379 B / preload 130,628 B）；HAP 310,534,235 B。
  - [~] **第十五轮（2026-12-24 23:0x，快捷栏 + 托盘状态 + 静音）**：移植旧壳 `QuickBarTasks`（`shortcuts_config.json` 4 项 + `QuickBarTasks.ets` 清理旧分组/动作分发 + EntryAbility onCreate/onNewWant + Index 导出 + MediaSessionAdapter togglePlayFromQuickBar/navigateToPage + preload `nav:` 仅主窗）；移植旧壳 `feat(tray-state)`（StatusBarManager `updateMenuForPlayerState`/`isPlayerMenuLabel`/lastMenuRaw/lastHasPlayer + `/share/page` 每 5s 调 `hasPlayerWindow()`）；`fix(tray-mute v3)`（setAudioMuted + 页面 muted/volume 双设 + 250/800ms 重放 + 目标值日志）；asar `83e8be81` / 79,178,464 B（preload 129,270 B / app.js 965,848 B）；HAP 310,528,615 B。
  - [~] **第十四轮（2026-12-24 22:4x，托盘图标 + 托盘菜单）**：托盘图标移植旧壳 `feat(tray-hd)`（`tray_white.png`/`tray_black.png` 96×96 高清单色资源 + `StatusBarManager` 密度缩放加载/缓存 + mono 兜底）；`patches/fixes/2026-12-24-tray-menu` 去掉末尾「退出应用」；asar `ec5e93c5` / 79,177,490 B；HAP 310,514,013 B。P2-3 结论：剪贴板/截图旧壳是 Electron API 桥接（页面用 Chromium 原生，未见过、不需要）；弹窗 v40 已有 `DialogAdapter`；快捷栏已做进度条、仅缺 QuickBarTasks（Dock 快捷方式）。
  - [~] **第十三轮（2026-12-24 22:3x，直播窗首次点击不出窗口修复）**：日志取证——CPF v40 ArkTS 窗口延迟到 `show()` 才创建；上游 `createOrFocusLiveRoomWindow` 用 `show:false` 且不 show、等 `ready-to-show` → 无 ArkTS 窗口/表面时 `ready-to-show` 不触发 → 死锁（首点无窗，再点 `V.show()` 才出窗）。新增 `patches/fixes/2026-12-24-live-show`（建窗后立即 show/showInactive）与 `patches/fixes/2026-12-24-player-show`（播放窗冷创建立即 show）。HAP 310,496,259 B / asar `2e80f4f9`。旧壳 `live-center`（直播窗居中）与 `live-mini`（直播画中画→系统浮窗）未移植；旧壳分析直播页加载慢非壳层瓶颈。
  - [~] **第十一轮（2026-12-24 22:0x，广告屏蔽 v4 修复）**：播放页「相关推荐」上方广告块 `.ad-area` 漏网 → `attachDoc` 改等 DOMContentLoaded + 1s 重试（预加载 document_start 时 documentElement 可能未就绪）；播放页新增 `scanPlayer`（JS 隐藏 `.ad-area` + 相关推荐卡内 `.picture-ad-card`/`.bili-video-card__stats--adicon` + CSS 兜底）。HAP 310,310,988 B / asar `0a710bd7`。
  - [~] **第十轮（2026-12-24 21:2x，已实现待验收）**：① 广告屏蔽 v3（首页 `.app_home--video-item`、搜索页 `.video-list-item`（主窗 `iframe#appSearchFrame` 同源注入）、播放页 `.ad-area`；已按 v1.21.2-1 render 源码核对判据；`:has()` CSS + MutationObserver + 5s 自愈；`localStorage.__bili_adblock_off` 关闭）② 下载进度圆环通知（`patches/fixes/2026-12-24-download-notify` + `MediaSessionAdapter` `downloadTemplate`/回收器）③ QuickBarProgress（`QuickBarProgress.ets` + `/probe pageTick` 心跳 + `MediaSessionAdapter` init/update/keepAlive/onPlayerClosed）。**播放自愈按主人要求不做（未遇到播放卡住）。** 剩余：P2-2 接续/分享/碰一碰、P2-3 剪贴板/截图/弹窗。
  - [~] P2-4e 其它 preload 注入与窗口事件（第一批已实现，待验收）：
    - ① 站内未读 → 系统通知（2026-12-24 第七轮）：preload `checkUnread`（标题 `(n)` → `POST /notify`）+ `MediaSessionAdapter` `/notify` → `publishSystemNotification`（NotificationKit，点击拉起 EntryAbility）。日志 `unread notify n=…`、`notify received:`、`system notification published:`。
    - ② 待做：QuickBarProgress（旧壳 `@kit.DeskTopExtensionKit` quickBarManager；新壳 SDK 未见该 kit，先确认 `@hms:pcService` 是否导出）；③ 下载圆环通知（app.js `/download/progress` + downloadTemplate）。
  - [ ] P2-4e 其它 preload 注入与窗口事件（旧壳 `main/index.js` 注入 / `windowEvents` 等，按需）
- [~] P2-5 应用分身/下载通知/广告屏蔽：下载通知（第十一轮验收）、广告屏蔽 v4（第十一轮验收）已完成；应用分身保留（appClone / maxCount 5，媒体桥端口分段 23333+N*10 已带入），**未专项验收**；前后台策略见 ARCHITECTURE §五（P1-B 未专项复验）。
- **验收**：每项功能独立模块/补丁 + 开关 + 手测通过；官方壳核心文件尽量不改（必须改的走 `patches/` 可重放）。

## 六、Phase 3 · 应用层收敛与稳定性

- [x] P3-1 旧壳补丁盘点/分类 → `docs/reports/PHASE2-shell-feature-inventory.md`（477 处分类 + 差距清单）；旧 asar 7 个补丁文件的取舍已在 Phase 2 迁移中落实。
- [x] P3-0a **优化专题：冷启动慢**（已由 Phase 4 E0 解决并验收，冷启动 10.9~12.3s → 6.06~6.38s）（旧壳就有）——2026-12-23 日志时间线：16:19:58 进程启动 → 16:20:06.4 `WebAbilityStage onCreate`（≈8.3s）→ 16:20:08.5 `loadURL index.html` → 16:20:14.8 首页 preload 首报（≈6.2s）→ 16:20:20.8 首页 video 就绪；**主人观察安装新包后这次启动约 5s（仍不算快，但比 8.3s 快）→ 冷启动时长波动大，不能归因为"首次安装"**；优化专题里做分段打点与缓存/预热评估（先记录，不在功能期动）
- [~] P3-0b **优化专题：首个播放页黑屏十余秒**（已被后续优化覆盖：player-show 立即 show、E7 预热窗延后、live-show v2、E6 compile cache；r33–r36 日志未见复现，未专项复验，转维护期观察）——2026-12-23 日志：16:20:15.7 预热播放窗（Upstream "Player window created!"）加载 player.html（renderer 启动）→ 16:20:25.4 点首个视频 `createWindow(browser4)`、窗口 25.9s 可见但黑屏 → 16:20:38.4 播放窗 preload 才首次上报、16:20:40.4 视频元素出现；**不一定是安装后首次**（主人：新版安装后启动约 5s，较上次快；需记录首次点视频耗时与复现条件）——可能首启渲染/预热窗挂接或 V8 缓存冷；待打点确认；旧壳 `fix(player-nav v1)`（复用预热窗先导航）可参考
- [~] P3-2 工具链：现有 `patch_asar.py` / `apply_patch.py` / `verify_asar.py` / `read_asar.py` / `build-signed.py` / `perf-report.py` / `gather-logs.sh` 已够用（r30–r38 实测）；进一步精简/重写暂缓。
- [~] P3-3 回归清单实机跑通：核心链路已多轮真机验收（见 STATUS / sessions / LOGBOOK）；`ARCHITECTURE.md` §六清单未逐项勾选，维护期按需使用。
- [x] P3-4 可重复的构建/校验/日志收集流程：`scripts/build-signed.py`（带签名构建）+ `scripts/verify_asar.py`（asar 校验）+ `tools/gather-logs.sh` + `tools/perf-report.py` 已就位，r30–r38 实测可用。
- **验收**：补丁集小且断言全绿；回归清单通过。

## 七、Phase 4 · 内核掌控（按需，2026-12-26 收尾暂缓）

- [~] P4-1 记录 CPF 源码构建环境要求与步骤（Linux x86_64，200GB+，32GB+ RAM，command-line-tools 6.0.2.640）——未启动，暂缓
- [~] P4-2 仅在需要修改内核时启动构建；产出可复现构建记录——按需项，未启动
- [~] P4-3 建立内核版本升级机制（v40 → v46/48/49/51）——按需项，未启动

## 八、待验收（不阻塞后续开发）

- [~] P1-A 暂停几分钟后恢复播放（2026-12-26 收尾，未专项复验，暂缓）
- [~] P1-B 切后台 / 回前台（主窗/播放窗）（2026-12-26 收尾，未专项复验，暂缓）
- [x] P2-A（第一轮已过）系统播控中心：标题/进度显示、播放/暂停、上一集/下一集、±15s、拖条、hover 不串台（2026-12-23 主人）
- [x] P2-A2a（第二轮已过）封面显示；非最小化（焦点/非焦点）时点播控卡片唤起播放窗（2026-12-23 主人）
- [x] P2-A2b（第四轮已过，2026-12-23）播放窗**最小化**时点播控卡片唤起播放窗（不闪退）；关闭播放窗释放播控内容；重开恢复
- [~] P2-B 换视频/切集后元数据刷新（r34 已做进度/元数据同步，未专项复核）；直播页封面/标题表现记录（r33 已补）；番剧（无 bvid）封面未支持——收尾暂缓

## 九、阻塞 / 风险

- 2026-12-23：Phase 1 **Go**（暂停恢复/前后台待验收）；Phase 2：P2-0 IS_OHOS 回归通过；**P2-1 第四轮验收通过并完结**；**P2-4 主题/开屏**：第四轮已验收通过（2026-12-24 12:48）；**P2-4b 三键 / P2-4c 托盘 / P2-4d 关窗**第五轮已实现待验收；P2-4e 待做；性能两项（冷启动、首个播放页黑屏）入 P3 待办；**CPF 实例键队列隐患已收敛**：`onAcceptWant` 的 `instanceKey` 分支在 want 带 `xcomponentId` 时不再 `cacheUniqueId`，避免残留旧键；`AbilityIdController` 本体未改。暂无阻塞。

## 十、Phase 4 · 性能优化（2026-12-25）

- [x] 方案 v1（share/2026-12-25-perf-plan-v1-lead.md）+ bug 对话审查（...-review-bug.md）+ 回复/v2（...-reply-lead.md）
- [x] **E0 冷启动空档**：删 preload `bili/bridgePortInfo` sendSync（无 handler，阻塞 5.2~5.7s）；加 `[mb-t]` 打点；`tools/perf-report.py`；HAP 310,532,852 B（asar 7fda65b6）——待主人实测
- [~] M2 打点：live 窗 did-start-loading/dom-ready + `[perf]` nav/res/video 已做（r27/r28）；player 窗阶段打点（did-finish-load/dom-ready/ready-to-show/点击时刻）未做
- [x] O1 LogDecorator perf(p1)（METHOD_LOG_ENABLED=false + safeStringify）—— r29 已做；r30 复核后 perf-report 的 onAcceptWant marker 改走显式日志
- [x] O2 WebAbility decor timer：失败也记 sig（停重试）+ 轮询降频 —— r29 做；r30 补根因：主窗 `decorRightMargin` 32→22（SDK 6~22 上限，401 out of range 的根因）+ clamp
- [x] O3 preload 降频：miniMode 每秒重探（MutationObserver+5s 兜底）、theme 文件先 stat 再读、checkUnread 2s、injectWinBtnHideCss 1s、diagnoseNow 60s、ensureHook 未挂钩 5s —— r29 已做
- [x] O4 本地静态服务器缓存/异步化（P2，~1s）：r29 做 → r30 修正为 v2：ETag=size+构建号、HTML no-store、immutable 仅限带 hash 的 assets、无 hash no-cache、If-None-Match 兼容 W//列表、isFile 兼容、首请求日志（perf-report marker）
- [x] O5 启动期清理：bili-helper fork 跳过、watchAppLog（OHOS）—— r29 已做；backgroundThrottling 仍未实测、gamepad 见 D2
- [x] E1 直播页加载：r27（live-show v2/`[perf]` 打点/SharedMeta 预热延后）、r28/r29 完成；E2（splashReady 100ms）/E3（预热窗延后 1200ms）随 r29/r30 完成；E4 `bilibili-flags.conf` 黑盒实验暂缓；E5 无单独改动。
- [x] **E0 验证（2026-12-25 12:4x）**：冷启动 6.06/6.19/6.38s（原 10.9~12.3s），tailms 7~9ms，`share/2026-12-25-perf-e0-data-lead.md`
- [x] **tray-state v4（待验收）**：预载播放页（player.html 无 query）不再算「有播放窗」；onPageReport 诊断快照修复；HAP 310,539,744 B（asar 7fda65b6 不变）
- [x] **E1 直播加载**：D1（400→250ms + promise 重试 + 看门狗）、`[perf]` nav/res/video 打点与修正、ShareMeta 直播预热延后 2.5s、E6 compile cache 均已完成并随 r28 验收（主人 2026-12-25 19:2x）；D2 gamepad view 延后移到下一行
- [x] **全屏/退全屏修复 + Ctrl+W**（r28，已验收）：preload fullscreenchange→setFullScreen(false)、handleSetFullScreen 700/1500/2600 三级复验、ArkTS unMaximize 重试/setBounds recover；非主窗 Ctrl/Cmd+W 关闭
- [x] **build r28（全屏 + Ctrl+W + perf 修正 + E6）**：见 `docs/sessions/2026-12-25-perf.md` §8；HAP 310,554,384 B 待验收
- [x] D2 gamepad view 延后：r29 延后创建 + 6 处空安全；r30 补 `closed` 动态读 liveRoomGpView + `hideGpView` 判空（single 模式 `createLiveRoomViews` 仍 eager，未改）
- [x] **build r29（Phase 4 收尾）**：O1 LogDecorator、O2 decor timer、O3 preload 降频、E7 预热窗延后+splashReady 100ms、O4 静态服务器、D2 gamepad 延后+空安全、O5 bili-helper/watchAppLog；见 `docs/sessions/2026-12-25-perf.md` §9；HAP 310,564,078 B
- [x] **build r30（全篇审查高危修复，2026-12-25/26）**：S-H1 decor margin、P-H1/P-H2 E6、P-H3 O4 v2、P-H4 D2 closed/hide、E7 守卫+timer 清理、S-H2 bundleName、S-H3 checkPermissions、S-H4 ensureSession、S-H5 QuickBar 冷启动、S-M1 Display off、S-M12 stop 清 timer、T-H1..T-H4 工具；asar 5f70071d/79,196,277 B；HAP 310,564,454 B（sha256 9717531c…）；见 `docs/sessions/2026-12-26-perf-r30.md`、`share/2026-12-26-r30-impl-bug.md`
- [ ] 待：主人验收 r30 新包（主窗三键配色、冷启动两次看 E6、升级后缓存、直播窗/手柄、Dock 快捷方式冷启动）；E4 flags 黑盒实验（实机）；M2 player 窗单独打点（如有必要）；r31 中危（S-M3 三键双源等）
- [x] **build r31（主人 r30 反馈）**：播放窗浅色 letterbox 压黑（append player.css + player.html ?v=r31 绕过 immutable 缓存）；开屏网页大 logo 隐藏（index.html 内联 style）；asar `3c84b206…`/79,197,206 B；HAP 310,563,524 B（sha256 `bb88421a…`）；见 `docs/sessions/2026-12-26-r31.md`
- [ ] 待：r31 验收（播放窗浅色上下黑边、开屏无大 logo）；r30 验收数据（主窗三键配色/decor 401 是否归零、冷启动两次 E6、升级后缓存、直播窗 D2、Dock 快捷方式冷启动）；r31 中危（S-M3 等）
- [x] **build r32（中危项，2026-12-26）**：r31 日志验收通过（冷启 4.956/4.674s、decor margin=22、401/LogMethodCall 归零）；r32 修 S-M4/5/6/7/9(缓存)/10/13/14/15/16 + P-M4/5/6/8 + o5-applog-entry；asar `da632398…`/79,200,129 B；HAP 310,582,545 B（sha256 `6de8ceb5…`）；见 `docs/sessions/2026-12-26-r32.md`
- [x] r32 后续：r33 日志验收通过（冷启/No URI required=0/fs-exit retry skipped 生效）；S-M3 死字段、S-M8、--inspect 已随 r37 清理；startWindowMoving 自 r33 起未复现；single createLiveRoomViews/E4 flags/M2 player 打点暂缓
- [x] **build r33（播控中心 AVSession 回归修复，2026-12-26）**：根因=壳层 destroy 后 Chromium system_media_controls 抢建唯一 AVSession（6600101）；修复=CmdArgs 禁用 HardwareMediaKeyHandling,MediaSessionService + MediaSessionAdapter 隐藏 deactivate 复用 + 作者名（md.artist / view.owner.name / get_anchor_in_room.uname）+ 直播封面；r32 日志验收通过（冷启 7.010/4.308/4.005s、No URI required=0、fs-exit retry skipped 生效）；asar `08042bb3…`/79,200,643 B；HAP 310,587,794 B（sha256 `b6eb6924…`）；见 `docs/sessions/2026-12-26-r33.md`
- [x] r33 后续：r33 日志验收通过（Chromium 媒体会话 0 尝试、artist resolved 4 条、直播封面）；余项 S-M3/S-M8/--inspect/UPSTREAM/README 漂移已随 r37/r38 清理；startWindowMoving 未复现；single createLiveRoomViews 暂缓
- [x] **build r34（播控进度同步 + 关窗释放，2026-12-26）**：r33 日志验收通过（Chromium media session 0 尝试、artist resolved 4 条、live cover）；r34：恢复 onWindowHidden → destroySession（12-23 原补丁「关播放窗即释放播控」）；按华为规范重写 AVPlaybackState（只 state/position/speed 变化时更新、带 speed、BUFFERING speed 0、取消 5s 周期重发、seeked/seeking/playing/ratechange 立即投、漂移>2s 兜底）；preload 增 buffering/rate/ev 与 seeking/waiting/stalled/playing/ratechange/ended；asar `5c1759d5…`/79,202,360 B；HAP 310,584,295 B（sha256 `6dd89971…`）；见 `docs/sessions/2026-12-26-r34.md`
- [~] r34 验收：进度同步/关窗释放未逐项记录；主人 2026-12-26 21:1x 反馈 r34–r36 包「看起来没啥问题了」；后续 S-M3/S-M8/--inspect/UPSTREAM/README 已随 r37/r38 清理
- [x] **build r35（冷启动托盘三项误现 tray-state v5，2026-12-26）**：日志（This PC-1798288505）20:34:51 预载空白页 `player.html?isWindowNewOpen=true` 被算作有播放窗 → `hasPlayer=true, groups=3`；r31/r32/r33 同（非 r34 引入；B站加 query 使 v4「无 query=预载」失效）；r35：`hasPlayerWindow` 改 `isRealPlayerUrl`（bvid/aid/ep_id/season_id/cid/type=ugc|ogv）+ `refreshTrayPlayerState` 统一入口 + onWindowHidden/onWindowShown 当帧刷新托盘；asar 不变 `5c1759d5…`/79,202,360 B；HAP 310,584,295 B（sha256 `87ec6cec…`）；见 `docs/sessions/2026-12-26-r35.md`
- [~] r34/r35 验收：主人 2026-12-26 21:1x 反馈暂未见问题（未逐项复验）；相关后续项已随 r37/r38 清理；single createLiveRoomViews 暂缓
- [x] **build r36（主窗预览误建播控卡片 main-preview v1，2026-12-26）**：日志（This PC-1798289477，r34 进程）20:47:18 主窗搜索页 hover 预览 video `status received ... wid=479->1` 未判为 shell（ownerDocument URL 不含 index.html）→ 建 AVSession、launchAbility=browser1、时长 352s，卡片显示「搜索-哔哩哔哩/05:52」并点击激活主窗；r36：preload report() 顶层 index.html 早退 + payload 加 top + ArkTS isShellWin 三重（url/top/窗口键=1）+ 日志带 url/top；asar `6c4253d7…`/79,203,059 B；HAP 310,582,848 B（sha256 `7bc98ce5…`）；见 `docs/sessions/2026-12-26-r36.md`
- [x] r36 验收：主人 2026-12-26 21:1x 反馈「看起来好像是没啥问题了」（未逐项复验）；r37 在其上做遗留清理
- [x] **r37 候选（清理批）**：已由 build r37/r38 执行（见下）；原计划保留作记录：
  - 建议修：S-M9 `--inspect` 仅 dev/去掉；S-M8 删 EtsBridgeAdapter+EtsBridgeAdapterBind（已核 app.js/preload 0 引用，仅 JsBindingMethod 注册）；S-M3 剩余死字段（WebBaseAbility.maximizable/minimizable/closable/titleButtonVisible、WebAbility 计算）；S-M2 ContinueAbility 源侧 ENABLE_FILE_CONTINUATION gating + 权限检查缓存；低危：PrintAdapter fd 未 close、CertManagerAdapter readSync 无 try/finally、QuickLoginButtonComponent 5s timer 未清/重复 fontWeight/重复 ForEach(privacyText)、WebAbility.decorDark 死字段、Index/NodeHandleWindow build 路径 info 日志；S-M12 stop() 调用方 / focusPlayerWindowOnLaunch timer 记 id；KVStore kvManager.init 死码。
  - 文档/工具：UPSTREAM.md 仍写「仅 1 个补丁」、根 README 仍 Phase 1；P-M10 manifest README/desc/计数漂移；fetch-asar.sh 默认校验；perf-report.py 多启动分段；build-profile signingConfigs 提交入库（建议移出/模板化）；module.json5 权限清单收敛（FormAbility 不存在等）。
  - 观察/可选（暂不动）：startWindowMoving fail 1300001（r31 98/r32 58 条，r33+r34+r36 日志 0，不可复现）；RunningLock permission denied 9 条；FeatureManager get config failed 4724 条/17min（Ace 系统日志噪音）；Failed to obtain the main window 5 条（CPF 既有）；E4 flags 实验、M2 player 窗打点、single 模式 createLiveRoomViews eager、S-M11 decor 隐藏态轮询、P-M9 splash 100ms 观感。
- [x] **build r37（审查遗留清理批，2026-12-26）**：S-M9 去 `--inspect`；S-M8 删 EtsBridgeAdapter/EtsBridgeAdapterBind+JsBindingMethod 注册；S-M3 三键/decorDark 死字段；S-M2 ContinueAbility 源侧 gate+权限缓存；S-M12 `WebAbilityStage.onDestroy` 调 `MediaSessionAdapter.stop()`/`ContinuationShareAdapter.stop()`+focus timer 记 id；PrintAdapter/CertManagerAdapter fd 关闭；QuickLogin timer/重复 fontWeight；Index/NodeHandleWindow 去渲染期日志；fetch-asar 默认校验 manifest；perf-report 多启动分段；manifest patches 全量同步+补 2 README；UPSTREAM/README/STATUS 更新；asar 不变 `6c4253d7…`/79,203,059 B；HAP **310,557,761 B**（sha256 `e00b3d66…`）；见 `docs/sessions/2026-12-26-r37.md`
- [~] r37 验收：已被 r38 包覆盖，待主人安装 r38 时一并回归；signingConfigs 移出仓库、module.json5 权限声明修正、KVStore 清理已在 r38 完成
- [x] **build r38（签名配置外置 + 权限声明修正 + KVStore 死路径清理，2026-12-26）**：`build-profile.json5` 去 `signingConfigs`/`signingConfig`，本地 `build-profile.signing.json5`（gitignore）+ `scripts/build-signed.py` 临时合并/构建/恢复（PLAYBOOK §五）；`web_engine/src/main/module.json5`：FormAbility→7 真实 abilities、MICROPHONE/CAMERA/READ_PASTEBOARD/DISTRIBUTED_DATASYNC 补 usedScene(inuse)、删无效 definePermissions(LOCK_WINDOW_CURSOR)，保留全部能力权限并写 `docs/reports/r38-permissions.md`；删 WebAppAdapter 的 getKVStore/addData 与 `utils/KVStore.ets`；asar 不变 `6c4253d7…`/79,203,059 B；HAP **310,539,737 B**（sha256 `14b10b3b…`）；见 `docs/sessions/2026-12-26-r38.md`
- [~] 待：r38 安装验收（构建脚本/安装/启动/登录/播放/直播/托盘/播控/下载上传文件选择/打印/证书/权限弹窗/Dock 快捷方式）；后续可选与观察项见文末「十一、后续（暂缓）」

## 十一、后续（暂缓，2026-12-26 21:34 主人：先不管了）

- 权限白名单进一步收敛（DISTRIBUTED_DATASYNC 若确认不做文件续传、传感器/定位/蓝牙/截屏等按真机核对）——理由/现状见 `docs/reports/r38-permissions.md`。
- S-M11 decor 轮询隐藏态暂停/事件驱动；E4 `bilibili-flags.conf` 实验；M2 player 窗单独性能打点；single 模式 createLiveRoomViews eager；P-M9 splash 100ms 观感。
- 观察项：`startWindowMoving fail 1300001`（r33+ 不可复现）、`RunningLock` 权限拒绝、`FeatureManager get config failed`（Ace 系统日志噪音）、`Failed to obtain the main window`（CPF 既有）。
- 待主人安装 **r38** 验收；后续若要动权限/性能优化，先看本节与 `docs/sessions/2026-12-26-r38.md`。

## 十二、维护期（2026-12-26 r39 起）

- 项目已由开发期转入维护期（DECISIONS D-015）：**只做 bug 修复 / 安全 / 上游跟进**（CPF v40→46/48 按 `UPSTREAM.md` §四；bilibili-linux 新版走 `fetch-asar.sh` → `replay_order` 重放 → `verify_asar.py` → 真机回归）。
- 新功能 / 可选优化默认不做（§十一 backlog）；如要动先在 TASKS/DECISIONS 登记。
- 每次改动：`docs/sessions/` 一轮记录 + STATUS/TASKS/LOGBOOK 同步；构建 `python3 scripts/build-signed.py`；产物哈希记 STATUS 当前构建行。
- **r39 终审记录**：`docs/sessions/2026-12-26-r39.md`（修 `PLAYBACK_STATE_BUFFERING` 401 回退；文档核对；HAP 310,538,781 B / sha256 `8cc06341…`；asar 不变 `6c4253d7…`）。
- [x] **build r41（最小化窗口系统叉号关不掉 min-close v1，2026-12-27）**：日志 23:43:53 最小化→MINIMIZE(3)；前台关窗 `OhosWindow Hide`→`AppWindowAdapter::Hide`→`hideAbility success`，最小化后点任务栏 hover/多任务视图叉号只有 `Player window closed!`/`Main window closed!` 无 Hide/hideAbility（CPF `win.hide()` 最小化时 no-op）；修复：`MediaSessionAdapter.knownPlayerWindows` + `WebAbility.onPrepareToTerminate` 对最小化主窗(1)/已知播放窗延迟 200ms 调 `AppWindowAdapter.hideIfMinimized`→`hideWindow`→`hideAbility`；asar 不变 `6c4253d7…`/79,203,059 B；signed HAP **310,548,887 B**（sha256 `7b57c9e8…`）、unsigned 308,924,098 B（`4d145880…`）；版本沿用 1.21.2.3101 未发布；见 `docs/sessions/2026-12-27-r41-min-close.md`
- [ ] 待：r41 验收（最小化播放窗/主窗后任务栏 hover X、多任务视图 X 能隐藏窗口并从任务栏消失；托盘/Dock/卡片可重开；非最小化前台关窗回归；直播窗最小化关窗回归）；验收通过后如发布再定是否升 1.21.2.3102
- [x] **许可证改为 MIT + NO CLAUDE（MITNC-1.0，2026-12-27）**：根 `LICENSE` 由 MIT 改为 MITNC-1.0（SPDX `LicenseRef-MITNC-1.0`，Copyright (c) 2026 zhao2596989641）；上游 MIT 文本留存 `LICENSES/msojocs-bilibili-linux-MIT.txt`；README/NOTICE/STATUS/DECISIONS D-017 同步；无代码/HAP 改动；见 `docs/sessions/2026-12-27-license-mitnc.md`
- [x] **build r42（升版 1.21.2.3102 + 发布）**：`AppScope/app.json5` → versionName `1.21.2.3102` / versionCode `102103102`（上游 1.21.2 + 自编译段 3102）；内容=r41 最小化关窗修复 + 许可证 MITNC-1.0；asar 不变 `6c4253d7…`/79,203,059 B；signed HAP **310,548,886 B**（sha256 `10ce5494…`）、unsigned **308,924,098 B**（`bf36610d…`）；发布 `Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3102-{signed,unsigned}.hap` + GitCode tag/发行版 `v1.21.2.3102` 附件；`v1.21.2.3101` 发行版补 r40 旧包；见 `docs/sessions/2026-12-27-r42-version-release.md`
- [x] GitCode 发行版附件：`v1.21.2.3101`（r40 signed/unsigned 310,538,766 / 308,917,834 B）与 `v1.21.2.3102`（r42 signed/unsigned 310,548,886 / 308,924,098 B）各 2 个附件，匿名 Range 下载 302→206 长度一致（2026-12-27 00:34）
- [x] 待：r42 安装验收（未单独反馈；r43 为后续构建，按 3103 递增）
- [x] **build r43（单窗口模式系统三键位置对齐 single-decor v1，2026-12-27）**：日志 12:02:03 `Set window mode: single, from: mainWindow` / `Window mode switched: multi -> single`；单窗口视频/直播在主窗 browser1(219) 内以 BrowserView 显示（preload wid=219，player.html/live.bilibili.com）；主窗 decorHeight 恒 75，而视频页 `.app_player--header` 48px、首页 `.header_slot` 74px → 系统三键比页面标题栏低。修复：第 31 个 asar 补丁 `patches/fixes/2026-12-27-single-decor`（preload 监听 window/mainCoveredChange → probe singleSurface）+ `MediaSessionAdapter` /probe 解析 + `WebAbility` 主窗 surface 覆盖时 decorHeight 48/右边距 17（小窗 55/12，首页 75/22）；asar `aad30f63…`/79,204,060 B（31 补丁）；versionName `1.21.2.3103` / `102103103`；signed HAP **310,566,772 B**（sha256 `6a639b75…`）、unsigned **308,930,786 B**（`f5debf74…`）；见 `docs/sessions/2026-12-27-r43-single-decor.md`
- [x] GitCode 发行版 `v1.21.2.3103`（标题 `1.21.2.3103（r43）`）附件 signed 310,566,772 B / unsigned 308,930,786 B 已上传，匿名 Range 下载 302→206 长度一致（2026-12-27 12:25）
- [ ] 待：主人安装 r43（1.21.2.3103）验收单窗口模式视频/直播系统三键对齐；多窗口播放窗/直播窗 48/17 回归；单窗口小窗 55/12
- [x] **build r44（登录窗三键 + 网页三键源头隐藏 + 开机自启动只读，2026-12-27）**：登录窗只留系统关闭 ×（`isLoginWindow()` 标题「登录-哔哩哔哩」+ `windowTitle` 钩子）/网页 `.close-button` 隐藏（login.db7a533c.css）；网页自绘三键源头隐藏（index.8e510a75.css，三页共用，元素保留占位）；`AutoStartFile.ets`（autoStartupManager，Stage.onCreate+onForeground，落盘 .bpc-autostart.json）+ preload 拦截 config/getIsAppOpenAtLogin/setIsAppOpenAtLogin + Settings 页 v-checkbox disabled + focusChange/onActivated 重读；版本 1.21.2.3104/102103104；asar `f6192e9f…`/79,206,817 B（37 补丁）；signed 310,569,797 B（`af11251a…`）/unsigned 308,944,148 B（`31fdc3cd…`）；已复制 Download/Bilibili-PC
- [ ] 待：主人安装 r44 验收——登录窗仅关闭 ×、网页三键不闪、设置页开机自动启动置灰且随系统开关变化（无需重启）
- [x] GitCode 发行版 `v1.21.2.3104`（标题 `1.21.2.3104（r44）`）附件：signed 310,569,797 B（asset 498876）/ unsigned 308,944,148 B（asset 498880），匿名 Range 206 长度一致（2026-12-27 16:0x）；tag `v1.21.2.3104` 已 push
- 观察（2026-12-27，搁置）：系统「设置 → 应用和元服务 → 应用启动管理 → 添加应用」的候选列表里没有「哔哩哔哩」。**不是侧载被排除**（主人确认其它 hdc 侧载 app 如 DSH 桌面、另一个哔哩哔哩可出现在列表）→ 可能是壳层 ability 配置被系统过滤（`EntryAbility.launchType=specified` / 多个 `exported` ability / `appClone` 等），未定位。设置页「开机自动启动」复选框（只读）读不到就显示置灰未勾选。主人 2026-12-27 表示用不到 → 暂不排查。
- [x] **build r45（deviceTypes 加 tablet，2026-12-27）**：四个 module.json5 `deviceTypes: ["2in1","tablet"]`；版本 1.21.2.3105/102103105；asar 不变 `f6192e9f…`/79,206,817 B（37 补丁）；signed HAP 310,569,767 B（`739448f9…`）/unsigned 308,944,175 B（`5caf3557…`）；已复制 Download/Bilibili-PC
- [ ] 待：主人安装 r45（1.21.2.3105）验收（2in1 回归；平板端未测——本机是 2in1）
- [x] GitCode 发行版 `v1.21.2.3105`（标题 `1.21.2.3105（r45）`）附件：signed 310,569,767 B（asset 499352）/ unsigned 308,944,175 B（asset 499355），匿名 Range 206 长度一致；tag `v1.21.2.3105` 已 push
- [x] **build r46（release 构建模式，2026-12-27）**：版本 1.21.2.3106/102103106；`python3 scripts/build-signed.py --product default --build-mode release`（58.9s）；module.json `buildMode: release` / `debug: false`；signed HAP 309,020,384 B（`1f1173c0…`）/unsigned 307,400,931 B（`bbc19377…`）；已复制 Download/Bilibili-PC（含平板安装命令）
- [ ] 待：主人平板试装 r46 release 包（`hdc -t 59LYD25814200552 install -r …/哔哩哔哩-1.21.2.3106-signed.hap`）验收；通过后上传 GitCode 发行版 `v1.21.2.3106`（标题 `1.21.2.3106（r46）`）
- [x] **r47 修平板全屏视频抽搐（2026-12-27）**：`AppWindowAdapter.showWindow` 仅 `hiddenByElectron`（Electron hideWindow→hideAbility）时才 `showAbility()`，否则 skip；根因 hilog（`/tmp/pad-hilog.txt`）：FULL_SCREEN 下 showAbility→SceneBoard minimize→桌面图标重唤→恢复全屏→再 showAbility，24s 20 轮 2↔4；版本 1.21.2.3107/102103107 release 构建（1m7.3s）；signed 309,020,120 B（`7a8167c2…`）/unsigned 307,401,195 B（`d9a6e758…`）→ Download/Bilibili-PC
- [ ] 待：主人平板安装 r47（1.21.2.3107）验收全屏视频抽搐 + 2in1 回归（托盘/播控/全屏）；通过后上传发行版 v1.21.2.3107
- [ ] 搜索页固定时间抽搐（疑 adblock 5s verifyDoc 还原→再藏）：主人 gather-logs 导出失败（多目标无 -t）→ 待用 `hdc -t <target> shell hilog > /tmp/x.txt` 重抓日志（哪个设备抽抓哪个）
- [x] **r48 修搜索页广告卡 5s 抽搐（2026-12-27）**：adblock `verifyDoc`（search）把骨架态 `.bili-video-card__skeleton:not(.hide)` 视为仍是广告卡不还原（隐藏→IO 卸载内容→只剩骨架→5s 还原→闪现→再藏）；新 asar 补丁 `patches/fixes/2026-12-27-search-ad-skeleton`；asar 25a25448…/79,207,798 B/38 补丁；版本 1.21.2.3108/102103108 release 构建 48.7s；signed 309,027,332 B（`ab843128…`）/unsigned 307,402,176 B（`2120e58e…`）→ Download/Bilibili-PC
- [ ] 待：主人本机装 r48 验搜索页（空格子消失、不再 5s 抽）+ 平板装 r48 验 r47 全屏修复；通过后上传发行版 v1.21.2.3108
- [x] GitCode 发行版 `v1.21.2.3108`（`1.21.2.3108（r48）`）已上传：signed 309,027,332 B（asset 499753）/ unsigned 307,402,176 B（asset 499755），匿名 Range 206 一致；tag `v1.21.2.3108` 已 push（20:2x）
- [x] 发行版 latest 标记：`v1.21.2.3108` → `release_status: latest`（PATCH）；以后创建发行版带 `"release_status":"latest"`（D-025）

## 触屏适配（r49+，规划见 docs/TOUCH_ADAPTATION_PLAN.md）

- [x] P0 调研（2026-12-27，部分）：MCP 文档核对（onBackPressed 默认/onBackPress 页面、setWindowBrightness、AVVolumePanel、easyGoc/easy_go、inputDevice、交互归一）；代码核对（页面 onBackPress→OnBackToLastPage、无 onBackPressed 覆写 → r49 已加兜底；player DOM 类名；XComponent）；通路未定（文件桥兜底）
- [ ] P0 实测：平板触屏现状（OnTouchEvent / B站 web 自带 touch 处理）、back 真机表现（看 `[back]` 日志）
- [ ] P1 preload `touch-gestures` v1：tap 显隐 UI / 双击播放暂停 / 左半竖滑亮度 / 右半竖滑音量 + HUD + `__bili_touchgesture_off` 开关
- [ ] P2 壳层：`setWindowBrightness` 桥（退出恢复）；音量（应用音量或 AVVolumePanel）
- [ ] P3 easy_go：`module.json5` `easyGo` + `easy_go.json`（tablet `xcomponentAndWebOnly`，2in1 `disabled`）；inputDevice 热插拔（可选）
- [ ] P4 扩展：横滑 seek / 长按倍速 / 触屏 UI（hover-only 按钮、进度条拖动等）
- [x] **r49（触屏适配起步）**：P0 调研 + `WebAbility.onBackPressed()` 兜底（OnBackToLastPage+return true）；版本 1.21.2.3109/102103109；release 构建 3m20.9s；signed 309,035,161 B（`5d216049…`）/unsigned 307,402,540 B（`d1c60499…`）→ Download/Bilibili-PC；未上传
- [ ] 待：主人平板验「系统返回 = 返回上一级（非退出）」，hilog 看 `[back] WebAbility.onBackPressed`
- [x] **r50 系统返回=返回上一级**：OnBackToLastPage→Minimize 根因（Chromium ohos_toplevel_window.cc）；改 --bpc-back → app.js webContents 历史后退；asar dffc213e…/79,208,418 B/39 补丁；版本 1.21.2.3110/102103110 release 构建 54.7s；signed 309,034,153 B（`b7c9215e…`）/unsigned 307,403,548 B（`b48dbbdf…`）→ Download
- [ ] 待：主人平板验 r50 返回（设置/动态/首页 → 回上一页）；首页根返回行为（现=聚焦主窗）待定
- 说明：平板全屏抽搐 r47 已确认修好（主人 20:58）
- [x] **r51 系统返回文件桥**：r50 kSecondInstance 无效（execute_command_singleton 只 restore window）；改写 .bpc-back-req → app.js 80ms 轮询 → webContents navigationHistory.goBack；asar 2892047b…/79,209,397 B/40 补丁；1.21.2.3111/102103111 release 44.0s；signed 309,032,728 B（`3cdac738…`）/unsigned 307,404,971 B（`0c265e41…`）→ Download
- [x] r51 平板验失败（21:29 日志：16 次 router user onBackPress return true，无 [back] 能力层、无 Minimize；文件桥路径不匹配）→ r52 修复
- [x] 交接文档 → `docs/HANDOVER-2026-12-27.md`（r51 时点）
- [x] **r52 系统返回文件桥 v2**：r51 失败根因 = ArkTS 页面 `ctx.cacheDir/filesDir` 实际 `/data/storage/el2/base/haps/electron/{cache,files}`，app.js 轮询应用级 `/data/storage/el2/base/{cache,files}` → 看不到请求（同日志 SystemThemeFile 4 paths / bridge_port 双路径证明）；修：新增 `BackRequestFile.ets`（4 路径 + 日志）、页面与 WebAbility 改调；asar 第 41 补丁 `2026-12-27-back-file-bridge-v2`（单窗口 `shownSurface`→`closeBySurface` 回主页面；主窗 hash `goBack`；无历史 `minimize` 回桌面；`[back]` 日志）；asar `cf5db990…`/79,210,929 B；1.21.2.3112/102103112 release 构建 32.4s（二次构建；首包修正 hideMain 后重出）；signed HAP 309,030,082 B（`add8a763…`）/unsigned 307,407,619 B（`382c9687…`）；已复制 Download；**未上传发行版（待验）**
- [x] r52 平板验：能返回但「返回两次」+ 消息侧栏等页内浮层按返回直接退桌面（21:46 日志：每按一次 cache+files 两条 [back] request 各执行一次；消息侧栏不产生 browser history → no history -> minimize）→ r53 修复
- [x] **r53 系统返回：一次只触发一次 + 页内浮层优先关闭**：app.js 第 42 补丁 `2026-12-27-back-overlay-once`（单轮询 `/data/storage/el2/base/cache/.bpc-back-req` + 命中清 cache/files + 启动清残留；主窗无 surface 先 `executeJavaScript` 关闭消息侧栏（二级页 `.back` → 面板按钮）/base_alert/vui_dialog/search-panel/popover；无浮层才 goBack，仍无历史才 minimize；多窗口非主窗无历史 close）；asar `77fa74d5…`/79,215,665 B/42 补丁；1.21.2.3113/102103113 release 39.1s；signed HAP 309,041,728 B（`3a3b64d7…`）/unsigned 307,412,355 B（`ee8e458d…`）；已复制 Download；未上传发行版（待验）
- [x] r53 平板验通过（主人 22:11：「现在看起来没啥问题了」）；GitCode 发行版 v1.21.2.3113（标题 `1.21.2.3113（r53）`，latest）已上传 signed/unsigned（309,041,728 / 307,412,355 B，匿名 Range 302→206 验证；22:39 完成）
- [ ] 待：若还有别的页内浮层按返回直接桌面，按日志/页面名补选择器（r53 覆盖消息侧栏/消息二级页/base_alert/确认弹窗/搜索面板/侧栏更多/视频菜单）
- [x] **r54 触屏适配：视频页触屏手势 v1**（按 `docs/TOUCH_ADAPTATION_PLAN.md`）：core.js 补丁 `2026-12-27-touch-core-mode`（`localStorage.__bpc_touch_mode` → B 站 onlyTouchMode：tap 显隐 UI / 双击播放暂停 / 横滑进度 / 双指倍速）；preload 前置 `2026-12-27-player-touch-gestures`（tablet+player.html：视频区单指竖滑左半屏亮度 → `/touch?type=brightness` → `AppWindowAdapter.setWindowBrightness`；右半屏系统音量 → `/touch?type=volume` → `AVVolumePanel`（页面常驻，position -1,-1）+ 网页 HUD）；`SystemThemeFile` deviceType；`MediaSessionAdapter` `/touch` 路由 + singleSurface 关闭恢复亮度；asar `a2eecff8…`/79,230,545 B/44 补丁；1.21.2.3114/102103114 release 52.2s；signed HAP 309,064,321 B（`03c7f813…`）/unsigned 307,438,915 B（`aff87769…`）；已复制 Download；**未上传发行版（待验）**
- [x] r54 平板验（23:18 日志）反馈 6 项：竖滑后 tap/doubletap 失效（preload stop 了 pointerup → Hammer 卡死）；双击先闪 UI（B 站 singletap 立刻触发）；全屏返回直接关视频页（返回桥未看 fullscreenElement）；全屏 HUD 消失（HUD 挂 body 不在 fullscreenElement）；非全屏控制条未避让小横条；平板状态栏被隐藏；另鼠标点击也走触控（onlyTouchMode 按 deviceType 全局开）→ r55 修
- [x] **r55 触屏手势 v2 + 输入源严格分流**：移除 r54 `touch-core-mode`/`player-touch-gestures` 两补丁，新增 4 补丁——`touch-input-core`（Hammer 仅 TouchInput；桌面 click/dblclick 永远并存且忽略 firesTouchEvents；singletap/doubletap 置空；`document` 监听 `bpc-ctl`（toggle/playPause，由 preload 隔离世界经 CustomEvent 跨世界驱动）+ 写 `data-bpc-ctl=1`；屏蔽 `panup pandown` 的播放器内音量）、`touch-ctrl-hover`（onMouseMoveMedia 忽略触摸 mousemove + 真实鼠标复位 ctrl=Auto）、`back-exit-fullscreen`（返回先探测 fullscreenElement→exitFullscreen 并消费本次返回）、`player-touch-gestures-v2`（按 pointerType 分流不看 deviceType；单击延迟 320ms 判双击；竖滑不拦截事件；HUD 挂 fullscreenElement；触摸指针 down preventDefault + 捕获拦 firesTouchEvents 兼容鼠标；/touch/state bottom → --bpc-bottom-avoid 非全屏控制条上移；`localStorage.__bili_touchgesture_off='1'` 关闭）；ArkTS：平板 `setSpecificSystemBarEnabled('status', true)`、导航条避让 `TYPE_NAVIGATION_INDICATOR` → `AppStorage.bpcBottomAvoidPx`、`/touch?type=state` 回 `bottom`；asar `4ece7cdd…`/79,235,787 B/46 补丁（verify_asar PASS）；1.21.2.3115/102103115 release 42.6s；signed HAP 309,066,506 B（`24979ab4…`）/unsigned 307,444,921 B（`735e4b32…`）；已复制 Download；未上传发行版（待验）
- [x] r55 平板验（23:42 截图 + 23:36–23:38 日志）：鼠标/点击分流正常 ✓、触屏单击延迟判双击 ✓、全屏返回先退全屏 ✓、全屏 HUD ✓；剩 2 项 bug → r60（另：r56–r59 的平板避让壳层实验均未达预期，已全部回退）
- [x] **r60 回退到 r55 + 修两个 r55 bug（本轮不出包）**：① 回退：`git checkout d2bc329` 恢复 r55 代码/文档/补丁/manifest/版本（撤销 r56 非沉浸式布局与 AppWindowAdapter 全屏钩子、r57 expandSafeArea/窗口背景色、r58 沉浸布局+ArkUI padding、r59 pad-insets 与 bpcPadNormal/MediaSessionAdapter top/pad），asar 恢复 r55 终版 `4ece7cdd…`；② 竖滑联动进度条：新增 `patches/features/2026-12-28-touch-gestures-v3`（replace v2 片段：锁轴 >12px 主轴即锁、竖向锁定后捕获拦 touchmove、双指清空单指手势，保留 `--bpc-bottom-avoid` CSS）；③ 非全屏底部避让：`WebAbility` 平板块直接读 `TYPE_NAVIGATION_INDICATOR` bottom → `AppStorage.bpcBottomAvoidPx` + `avoidAreaChange`（r55 原读取在 onPadWindowStageCreate 不执行 → bottom 恒 0）；asar `05536c45…`/79,237,305 B/47 补丁（verify_asar PASS）；版本 `1.21.2.3120`/`102103120`；**未构建、未复制 Download、未上传**；HDR 下一轮再做
- [ ] 待（晚上/下一轮）：平板在时构建 r60（1.21.2.3120）并验证：① 竖滑音量/亮度时同时左右滑 → 进度条不动（单独横滑仍拖进度、双指倍速正常）；② 非全屏播放器控制条整体上移 59px/2.125≈27.8px、不压底部小横条；全屏不处理；③ r55 已验项回归；日志看 `[touch] navAvoid bottom=`、`[touch] state … bottom=`、`diag … v3=1`
  - 日志备注（22:46 平板日志，已装 102103114）：`[touch] init path=/player.html device=tablet off=false`、竖滑亮度（`setWindowBrightness ok`）/音量（`volume window=… level=…`、`volumeChange`）日志均出现、`brightness restore on surface close` 出现；`[touch] touch-mode attr=0` 是 preload 后 1.5s 的早查（player 的 core.js 约 4.5s 后才加载），不代表 B 站触屏模式未启用——下次把该自检延后/循环
- [ ] 待办（主人 22:11 指定）：触屏点击仍是鼠标逻辑——点击后光标停留在点击位置，可能触发 hover；后续加「触摸后隐藏光标/移开 hover」处理
- [ ] 待：r54 之后 P3/P4 项（easy_go `mouse2TouchEventMode`、触屏 UI hover-only 按钮/进度条 touch 拖动、长按倍速、下滑最小化等）按实测再排

## r65（顶部避让：r62 根容器 padding 其实从未生效（bpcFsActive 误真）+ 原生矩形配合，已出包待验）

- [x] **r64 平板实测（主人截图 19:53 + 日志 19:44–19:45）**：rect 生效 size（`OnBoundsChanged … new size: 2800x1758`、视口 1318×828），但 **pos(0,82) 不生效**——内容仍从 y=0 开始、底部空 82px。CPF-Chromium 源码核对（gitcode CPF-Chromium/chromium v144-openharmony `ui/ozone/platform/ohos/host/node_handle/`）：`NativeNodeWindow` 的原生节点是 `ARKUI_NODE_XCOMPONENT`（`createNode` 后只设 ID/BG/FOCUSABLE/DEFAULT_FOCUS/RENDER_FIT，无 WIDTH/HEIGHT/POSITION）→ 位置尺寸由 ArkUI 布局（父容器）；`NodeToplevelWindow::UpdateBoundsChanges` 只写 `bounds_in_pixels_` + `Applied()`（Chromium 缓冲尺寸），pos 不移动节点。**r62「ArkUI 根容器 padding 无效」结论错误**：r62 `bpcFsActive` 在 `new LocalStorage` 后按 `getWindowStatus()===FULL_SCREEN` 初始化为 true（本机主窗启动即 FULL_SCREEN=1）→ 页面 `getPadTop()` 恒 0（padding 从没生效）。
- [x] **r65 修改**：`NodeHandleWindow`/`Index` 加 `@StorageProp('bpcPadNormal'/'bpcSafeTopPx'/'bpcPadFs')` + 根 Stack `.padding({top: getPadTop()})`（padNormal=1 → px2vp(padFs===1?0:safeTopPx)；否则 getStatusBarHeight()）；视频全屏标志改全局 `AppStorage.bpcPadFs`（WebAbility 初始化 0、`padTopInset()` 读它；`AppWindowAdapter.applyPadTopRect` 写 full?1:0）；保留 r64 原生矩形（size 1758）
- [x] **r65 构建（2026-12-28 20:05）**：`1.21.2.3125` / `102103125`（release，BUILD SUCCESSFUL in 2 min 44 s 65 ms）；asar 不变 50 补丁 `52b25866…`/79,245,921 B；signed HAP 309,094,350 B（`57ec3901…`）/unsigned 307,466,231 B（`05e8d587…`）；已复制 Download；**未上传 GitCode 发行版**；见 `docs/sessions/2026-12-28-r65-pad-top-padding-fix.md`
- [x] **r65 平板验通过（主人 20:1x「好好好！终于好了」）**：平板普通模式顶部整体下移 82px、状态栏区域=主题底色、底部铺到屏幕底（不再空 82px）；r62 其他 4 项回归 OK。**顶部避让专项结束**，完结交接 → `docs/HANDOVER-2026-12-28-pad-top.md`
- [ ] 待（可选，不阻塞）：视频全屏进出实际验证（`bpcPadFs` 切换 → `[pad-top] appRect top=0 h=1840 fs=1` / `fs=0`）；日志里尚未见 `appRect`（r65 当天未进全屏）
- [x] **发行版未上传**（主人 20:2x 指示「先不上传 release」）；最新已上传仍是 `v1.21.2.3121`（latest，仅 signed）

## r64（顶部避让 r63 修正：不用 window status 判全屏 + 窗口矩形事件带 inset，已出包待验）

- [x] **r63 日志核对（19:29，/tmp/pad-hilog.txt）**：r63 三次 `[pad-top] applyRect top=0 h=1840 w=2800 fs=1`（主窗启动即 FULL_SCREEN=1 → 被当视频全屏处理成 top=0）→ **r63 从未下发 top=82**；`OnWindowInitSize(drawableTop=82,h=1758)` 被 widget 创建（19:29:54.936）后回放的 pending 全窗 rect/size 事件覆盖（Chromium 视口 1318×866）。另：反汇编核对 CPF 事件枚举 `ET_WINDOW_SIZE_CHANGE=3 / WINDOW_CHANGE=4 / WINDOW_RECT_CHANGE=5 / STATUS_CHANGE=6 / CAPTION_BUTTON_RECT_CHANGE=7`，`NodeToplevelWindow::OnWindowEvent` 日志 `unknown event type: 3` → 不处理 SIZE_CHANGE、处理 RECT_CHANGE
- [x] **r64 修改**：`WebAbility.padTopInset(windowClass)`（平板+普通模式且视频全屏标志 `AppStorage.bpcPadFs_<xcomponentId>`≠1 → TYPE_SYSTEM.topRect.height 82，否则 0）；`applyPadWindowRect(windowClass)` 去 status 参数；windowSizeChange/windowRectChange/windowEvent(WINDOW_SHOWN) 的 `OnWindowSizeChange`/`OnWindowRectChange` 统一 `top += inset, height -= inset`；`AppWindowAdapter.applyPadTopRect` 写 `AppStorage.bpcPadFs_<xcompId>=full?1:0`（setFullscreen→1 / unMaximize→0）；loadContent 前初始化 `bpcPadFs=0`；删 r62 `storage.bpcFsActive`；日志 `[pad-top] applyRect … inset=`
- [x] **r64 构建（2026-12-28 19:41）**：`1.21.2.3124` / `102103124`（release，BUILD SUCCESSFUL in 37 s 945 ms）；asar 不变 50 补丁 `52b25866…`/79,245,921 B；signed HAP 309,088,997 B（`6f0de04c…`）/unsigned 307,463,391 B（`527627c9…`）；已复制 Download（`哔哩哔哩-1.21.2.3124-{signed,unsigned}.hap`）；**未上传 GitCode 发行版**；见 `docs/sessions/2026-12-28-r64-pad-top-native-rect-fix.md`
- [ ] **待主人平板验证 r64**：顶部是否整体下移 82px（38.6vp）、状态栏区域主题底色无缝；视频全屏是否铺满（不留 82px 条）、退出恢复；日志应见 `[pad-top] applyRect top=82 h=1758 w=2800 inset=82`（不再有 top=0 fs=1）、原生 `OnWindowRectChange … pos:(0,82) size:(2800X1758)`、Chromium 视口 1318×827（而非 1318×866）
- [ ] 待：若 r64 原生矩形仍不移动内容 → 转页面 DOM 注入（r59 的 `#app padding` 代码在 git `9cbe270:patches/features/2026-12-28-pad-ui-insets/`；需先 preload 诊断日志摸清顶栏 DOM 的 position，对 `position:fixed; top:0` 的顶栏单独 `top: var(--bpc-safe-top)` + 所有 100vh 改 calc；top 数据经 `/touch?type=state` 下发）；多窗口模式（独立播放窗/直播窗/外链窗）顶部避让也需补（当前只覆盖单窗口模式 browser1 内的所有 surface）

## r63（顶部避让：原生窗口内容矩形，已出包待验）

- [x] **r62 平板实测（19:16–19:18 日志）**：① 滑动不再误弹右键菜单 ✓、② 菜单点别处能关 ✓、③ 进度条已抬高 ✓、⑤ 外链三键多余还原/最大化按钮已隐藏 ✓；**④ 顶部避让仍无变化**（`[pad-top] padNormal=1 top=82` 已写、页面 NodeHandleWindow、根 Stack padding 对 NodeContent 无效）
- [x] **r63 顶部避让（原生窗口内容矩形）**：WebAbility `onWindowStageCreate` 在 loadContent 前同步读 TYPE_SYSTEM 顶部 82px（平板+普通模式）→ `storage.statusBarHeight=82`（`WebNodeHandleWindow.setDefaultBounds` → `OnWindowInitSize` drawableRect top 82 / h 1758）+ `displayAdapter.setStatusBarHeight`；新增 `applyPadWindowRect` → `OnWindowRectChange({top:82,h:1758})`（windowStatusChange / avoidAreaChange / 800·2000ms 兜底）；`AppWindowAdapter.applyPadTopRect`：setFullscreen→top=0、unMaximize→top=82；页面移除 r62 根 Stack padding、保留根 Stack 背景；`WebNodeHandleWindow`/`WebWindow` 加 `[pad-top] setDefaultBounds` 日志
- [x] **r63 构建（2026-12-28 19:33）**：`1.21.2.3123` / `102103123`（release；首次 15s 失败=WebWindow `xcomponentId` 大小写笔误，修正后 SUCCESS）；asar 不变 50 补丁 `52b25866…`/79,245,921 B（verify_asar PASS）；signed HAP 309,089,199 B（`a07f2933…`）/unsigned 307,463,187 B（`0a54531d…`）；已复制 Download；**未上传 GitCode 发行版**；见 `docs/sessions/2026-12-28-r63-pad-top-native-rect.md`
- [ ] **待主人平板验证 r63**：顶部是否整体下移 38.6vp、状态栏区域主题底色无缝；视频全屏是否铺满（不留 82px 条）；退出全屏恢复；日志 `[pad-top] init top=82`、`setDefaultBounds statusBarHeight=82 drawableTop=82 drawableH=1758`、`applyRect top=82 h=1758`、全屏 `appRect top=0 h=1840`、原生 `OnWindowRectChange … pos (0,82) size (2800X1758)`
- [ ] 待：若 r63 原生矩形仍不移动 Chromium 内容 → 下一步只能页面 DOM 注入（顶栏 fixed 单独抵消）或非全屏窗口/隐藏状态栏方案；多窗口（独立播放窗/直播窗/外链窗）顶部避让也需补（当前只覆盖单窗口模式 browser1 内的所有 surface）

## r71（r70 平板反馈三项修复 + 插件设置默认鸿蒙设置，已出包待验）

- [x] **精选页 PiP 选错视频（r71）**：r70 日志 23:47:41 双击暂停、23:47:42 `selected mini -> pip` 进入的是上一个视频；`SelectedItem` 的 `app_selected--item-active` 是 mousemove/touch 1s hover 类（触控切视频后残留在上一项），真正激活项是 `.app_selected--player.app_selected--shown`（`activeId===info.cid`）→ `selected-pip v2` 首选 shown、兜底按视口可见面积最大 item、不再按 paused 抢选（Node 假 DOM 验证：旧 prev / 新 cur）。
- [x] **DPI 切换后播放/直播/外链窗视口不重算（r71）**：r70 日志 `browser17` 于 23:48:25.521 在 scale 2.125 建窗 2313x1408（viewport 1090x664），25.734 scale→1.8 只重算主窗，播放窗 Ability 27.555 才启动无 windowStatusChange、27.849 viewport 仍 1090x664 → 右/下空白；37.7 重显示（status 3→4）r68 nudge 后 38.085 才变 1285x783 → `WebAbility` 每实例 `display.on('change')` 250/900ms 抖动；非主窗 `loadContent` 后 700/1500ms + `WINDOW_SHOWN` 250/900ms `scheduleViewportNudge`（`applyPadWindowRect(-1,0)`→+170ms 还原）；播放/直播/外链窗同走 WebAbility。
- [x] **平板普通模式多窗口返回回桌面（r71）**：日志 23:48:05.351 主窗 Hide(id:252)，23:48:08.726 `[back] no history window=3 -> close non-main window` → `App deactivated!`；新补丁 `2026-12-29-back-pad-multi-main`：非主窗无历史分支读 `.bpc-pad-mode`（1=普通模式）→ `__w.close()` 后 150ms `windowHostService.showMain()`（回退 restore/show/focus）；0（自由多窗/电脑）保持原行为。
- [x] **插件设置默认“鸿蒙设置”（r71）**：扩展 `page.js` `aW()` Tabs `defaultActiveKey` 1→0（key0=鸿蒙设置，漫游设置仍可选）；同步 `patches/extensions/2026-12-29-harmony-settings/new.txt` 与 resources。
- [x] **r71 构建（2026-12-29 00:03）**：`1.21.2.3131` / `102103131`（release，BUILD SUCCESSFUL in 43 s）；asar 68 补丁 `6df26aeb…` / 79,340,179 B（verify_asar PASS；app.js 993,333 B / preload 256,900 B；app/preload/page `node --check` PASS）；扩展 page.js 8,569,349 B（HAP 内 defaultActiveKey 0 已核验）；signed HAP 309,201,377 B（`2b1c096f…`）/unsigned 307,571,586 B（`e10bd7a9…`）；已复制 Download；**未上传 GitCode 发行版**；session `docs/sessions/2026-12-29-r71-pad-feedback-fixes.md`
- [ ] **待主人平板验证 r71**：① 精选页暂停当前视频开小窗应出当前视频 PiP；② 普通模式（多窗口）→自由多窗→点同一视频，视频页铺满无右/下空白；直播页/外链页同样；日志 `[pad-top] viewport nudge scheduled win=browserN` / `applyRect … nudge=-1,0 win=browserN` 后 viewport 按 1.8 换算（如 1285x783）；③ 普通模式多窗口视频页无历史侧滑返回回主窗主页，日志 `[back] showMain after close non-main window=…`；④ 插件设置默认打开“鸿蒙设置”；⑤ r70/r69 回归
- [ ] 待：r71 验过后上传 GitCode 发行版 `v1.21.2.3131`（latest；当前最新仍是 v1.21.2.3121）

## r70（精选页小窗原生 PiP + 鸿蒙窗口行为设置 + 原生设置页同步，已出包待验）

- [x] **精选页小窗原生 PiP（2026-12-28 r70）**：新增 preload 前置 `2026-12-29-selected-pip`；平板普通模式 `.right-mini` 点击拦截 → 精选视频 `requestPictureInPicture`（已 PiP 再点 exit），非 pad 保持原小窗；主世界 pause guard 防 PiP 期间 `window/visibleChange false` 让 B 站精选页暂停视频。日志 `[pad-ui] selected mini -> pip` / `selpip pause suppressed (pip)`。
- [x] **鸿蒙窗口行为设置（r70）**：`PadModeFile.ets` 把 `isPadNormalModel/bpcPadNormal` 写 `.bpc-pad-mode`；app.js 120ms 轮询 → 按鸿蒙设置计算有效 windowMode 并 `switchMode`（普通默认 single、自由多窗/电脑默认 multi、follow=generalConfig.windowMode；`keepSoftware` 不覆写软件设置）；IPC `bpc/harmony-window-mode/get|set|local-set` + `changed` 广播。扩展 `extensions/bilibili/page.js` 插件设置新增第一项“鸿蒙设置”（两组下拉：单窗口/多窗口/跟随软件设置；外部补丁 `patches/extensions/2026-12-29-harmony-settings` + `apply_extension_patch.py`）。原生设置页 `Settings.b61bdda0.js` 显示当前生效模式、切换走 local-set 并监听 changed（补丁 `settings-window-mode-sync/set`）。
- [x] **防切模式意外弹窗（r70）**：`switchMode.collectRestoreInfo` 多窗口分支 live/universal 补 `!isWindowHide`；player 原本已有；无恢复项时 createOrFocusPlayerWindow 是 show:false 预热窗。
- [x] **r70 构建（2026-12-28 23:39）**：`1.21.2.3130` / `102103130`（release，BUILD SUCCESSFUL in 1 min 7 s）；asar 67 补丁 `463f36ea…` / 79,336,788 B（verify_asar PASS；app/preload/Settings node --check PASS）；扩展 page.js +5,958 B；signed HAP 309,190,320 B（`b91a4249…`）/unsigned 307,566,259 B（`36d7642e…`）；已复制 Download；**未上传 GitCode 发行版**；session `docs/sessions/2026-12-28-r70-selected-pip-harmony-window-mode.md`
- [ ] **待主人平板验证 r70**：① 精选页小窗出原生 PiP 且播放不暂停（`selected mini -> pip` / `pip enter ok` / `selpip pause suppressed`）；② 插件设置第一项“鸿蒙设置”两组下拉默认 单窗口/多窗口 并可改，改后立即生效；③ 切普通↔自由多窗后按对应平台设置生效（`[harmony-wm] pad mode=` / `switchMode … keepSoftware=1`）；④ 跟随软件设置在原生设置页改窗口模式立即跟随，原生设置页显示生效模式；⑤ 只开主页切换不弹播放/直播窗；⑥ r69/r68 回归
- [ ] 待：r70 验过后上传 GitCode 发行版 `v1.21.2.3130`（latest；当前最新仍是 v1.21.2.3121）

## r69（r68 平板反馈四项修复：自由多窗顶部空白 / PiP 返回无视频 / 卡片长按 hover 自动播放 / 播放页清晰度·倍速菜单，已出包待验）

- [x] **r69 修改（2026-12-28 22:5x–23:0x）**：① 自由多窗顶部空白：`Index.ets`/`NodeHandleWindow.ets` `getPadTop()` 非平板普通模式返回 0（原来回退 LocalStorage `statusBarHeight`=82）；② PiP 返回无视频：`handleIsWindowVisible(event,__bpcArg)` 收到 `__bpcPipRecover` 且可见时向该 surface 补发 `window/playerWindowRecover`；preload `leavepictureinpicture` 发 `ipc.sendSync('window/isVisible','__bpcPipRecover')`（0/150/450ms），恢复 B 站播放页 `store.isVisible`；③ 卡片长按 hover 自动播放：v5 `openCardHover/closeCardHover` 与 r68 `openMenu` 都去掉 wrap `mouseenter`，r69 CSS 显示 `.bili-watch-later`、隐藏 `.bili-video-card__mask`；④ 清晰度/倍速菜单：v5 `suppressTouchHover` 对播放器控制区放行 hover 兼容事件 + r69 前置脚本 click 兜底合成 mouseenter/点外合成 mouseleave。新增 5 个补丁（1 prepend + 4 replace）。
- [x] **r69 构建（2026-12-28 23:02）**：`1.21.2.3129` / `102103129`（release，BUILD SUCCESSFUL in 2 min 55 s）；asar 61 补丁 `f767c7fd…` / 79,318,466 B（verify_asar PASS；preload/app.js node --check PASS）；signed HAP 309,173,753 B（`c5f6a334…`）/unsigned 307,542,476 B（`5e4df39d…`）；已复制 Download；**未上传 GitCode 发行版**；session `docs/sessions/2026-12-28-r69-touch5-card-ctrl-pip-freemulti.md`
- [ ] **待主人平板验证 r69**：① 自由多窗顶部无 82 空白、切回普通顶部避让正常（`[pad-top] padNormal sync=0/1`）；② PiP 返回有画面且双击能播放（`pip leave event -> marker` / `pip recover marker(...) vis=true` / `[bpc] pip recover event -> playerWindow`）；③ 卡片长按只出菜单/稍后再看，不自动播预览；④ 清晰度/倍速二级菜单弹出且选项生效（`ctrl hover pass` / `ctrl click -> synth mouseenter`）；⑤ r67/r68 回归
- [ ] 待：r69 验过后上传 GitCode 发行版 `v1.21.2.3129`（latest；当前最新仍是 v1.21.2.3121）

## r68（自由多窗/普通模式切换 + PiP 反暂停 + 卡片长按菜单 + 精选搜索框，已出包待验）

- [x] **r68 修改（2026-12-28 22:0x）**：① `WebAbility` 实时同步 `bpcPadNormal`（windowStatusChange FLOATING↔非、`window_pcmode_switch_status` 观察）+ 立即刷新三键/矩形 + 切换后 1px 矩形抖动（350/520/900/1070ms）让 Chromium 按 density 1.8↔2.125 重算 viewport；`applyPadWindowRect` 自由多窗复位整窗；② CPF `main/app.js` `handleIsWindowVisible` 对单窗口 surface 可见时同步 `window/visibleChange=true`（补丁 `2026-12-28-visible-change-sync`）修 PiP 返回 B 站 `Ue.value=false` 反暂停；③ preload 前置 `2026-12-28-touch-mobile-v5-r68`：卡片长按直接派发 `.more_dropdown` mouseenter 打开三点菜单 + 吞掉释放首击 + 点外收起；精选页搜索框 right=92px（小窗按钮左右各 30px），首页 28px，激活态居中
- [x] **r68 构建（2026-12-28 22:01）**：`1.21.2.3128` / `102103128`（release，BUILD SUCCESSFUL in 2 min 722 ms）；asar 56 补丁 `c9625c69…`/79,310,493 B（verify PASS；preload node --check PASS）；signed HAP 309,165,325 B（sha256 `d25441e62d201a7b08632dbf05eb8f2ae290bcbd8cd73582183d9e55880b8f09`）/unsigned 307,534,519 B（`1bac98090f9e04424bb26c2bcbaa0d40c9c0c5f2c925c09d078880af394e7957`）；已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3128-{signed,unsigned}.hap`；未上传发行版；见 `docs/sessions/2026-12-28-r68-freemulti-pip-cardmenu.md`
- [ ] **待主人平板验证 r68**：① 自由多窗 ↔ 普通模式无溢出/紧缩，且自由多窗下顶部避让/搜索框/三键/置顶/小窗形式还原，切回普通模式平板优化恢复（日志 `[pad-top] padNormal sync=0/1`、`applyRect … nudge=-1,0`、Chromium viewport 914×686 / 1318×828）；② PiP 退桌面返回有画面且继续播放（`pip leave … paused=true` 后 `pip resume final paused=false`）；③ 主页卡片长按直接弹三点菜单（`card longpress menu open`）、菜单项可点、外部收起；④ 精选页搜索框与小窗按钮左右等距（约 30px），首页 28px、激活态居中；⑤ r67 项回归
- [ ] 待：r68 验过后上传 GitCode 发行版 `v1.21.2.3128`（latest；当前最新仍是 v1.21.2.3121）
- [ ] 备注：如果系统在**不切换窗口模式**时单独改 DPI/显示大小，目前未监听 display change；主人遇到再补
- [ ] **新对话交接**：完整状态/环境/流程/根因/日志速查见 `docs/HANDOVER-2026-12-28-r68.md`（新对话先读它）

## r67（平板触控交互与 UI 修正，已出包待验）

- [x] **r67 修改（2026-12-28 21:3x）**：新增 preload 前置 `patches/features/2026-12-28-touch-mobile-v5`（+47,975 B；asar 54 补丁 `1dcf3595…`/79,303,022 B）；① PiP 返回空白恢复（`enter/leavepictureinpicture` 后台标记 + `repaintVideo` + `video.play` 重试 + 主世界临时 `pause` 屏蔽）；② 平板普通模式隐藏顶部分割线/置顶按钮、主页搜索框 `right:28px`；③ 触控 hover 兼容事件屏蔽 + 卡片 `:hover` 三点覆盖；④ 主页卡片长按 420ms 显示稍后再看/三点；⑤ 视频页长按 3x 倍速 + 触控右键菜单屏蔽；⑥ 精选页双击暂停 + 长按 3x（不拦竖滑）；⑦ 直播 `.blanc` iframe 竖滑亮度/系统音量 + 双击播放暂停（触控 dblclick 被吞不放大）。全部输入源按 `pointerType`/`firesTouchEvents` 判断
- [x] **r67 构建（2026-12-28 21:30）**：`1.21.2.3127` / `102103127`（release，BUILD SUCCESSFUL in 39 s 373 ms）；verify_asar PASS；preload `node --check` PASS；signed HAP 309,149,888 B（sha256 `4a3f6d5d590c404993d961837cf7c54f04348d16ad0f48a39b518842622e0cfc`）/unsigned 307,525,380 B（`13ecf4e04addd225e6266902c7df5a4ee0078ceecb01e2fbc125d4add58a8860`）；已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3127-{signed,unsigned}.hap`；**未上传 GitCode 发行版**；见 `docs/sessions/2026-12-28-r67-touch-mobile-ui-fixes.md`
- [ ] **待主人平板验证 r67**：① PiP 退桌面返回后播放页有画面且恢复播放（日志 `[touch5] pip enter …` / `pip leave bg=1 …` / `pip recover start …` / `pip resume final`）；② 平板普通模式无小竖线/无置顶（视频/直播）、主页搜索框靠右留 28px；③ 视频页长按 3x（`longpress 3x start player`）且无右键菜单（`ctxmenu blocked (touch)`）；④ 精选页双击暂停（`selected doubletap playPause`）+ 长按 3x，上下滑切视频正常；⑤ 直播页竖滑亮度/音量（`live vertical`）+ 双击暂停（`live doubletap`）且不放大（`live dblclick blocked (touch)`）；⑥ 主页卡片长按显示稍后再看/三点（`card longpress open`），滑过不误显示，真实鼠标 hover 不变
- [ ] 待：r67 验过后上传 GitCode 发行版 `v1.21.2.3127`（latest；当前最新仍是 v1.21.2.3121）

## r68 待办（主人 21:3x 追加）

- [ ] **DPI 变化时元素跑出软件边界 / 下方或右方黑边**：主人先记录，装 r67 新包后复现并抓日志再修。需日志：density/densityDPI 变化前后值、窗口 rect、Chromium 视口 `viewPortWidth/Height`、`OnWindowSizeChange`/`OnWindowRectChange`/`avoidAreaChange`、`devicePixelRatio`、ArkUI 根 padding 与 NodeHandle XComponent 尺寸、page scale/zoom。候选方向：dpr 缓存未更新、px/vp 混用、rect/viewport 未重算。排查从 `AppWindowAdapter`/`WebAbility` 的 density 变化回调 + 根 Stack padding 开始

## r66（平板 UI：全屏系统栏 + 隐藏三键/取消占位 + 播放页小窗改 Chromium 画中画，已出包待验）

- [x] **r66 构建（2026-12-28 20:4x）**：`1.21.2.3126` / `102103126`（release）；asar 53 补丁 `759c47dc…`/79,255,047 B（verify_asar PASS）；signed HAP 309,099,558 B（sha256 `109a1702…`）/unsigned 307,477,405 B（`d77e517e…`）；已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3126-{signed,unsigned}.hap`；**未上传 GitCode 发行版（主人 20:2x 指示先不上传）**
- [x] ① 全屏视频隐藏系统栏：`AppWindowAdapter.applyPadTopRect` → `setSpecificSystemBarEnabled('status'/'navigationIndicator', !full)`（仅 tablet+普通模式；本机 maximize(ENTER_IMMERSIVE) 不支持）；隐藏期间 `avoidAreaChange` top=0 不覆盖 `bpcSafeTopPx`；`padTopInset`/退出全屏使用记录值 82 恢复
- [x] ② 平板普通模式隐藏系统三键：`WebAbility.applySystemButtons` → `setWindowTitleButtonVisible(false,false,false)`、state `000`、跳过 decorHeight/右边距；`applyDecorButtonColor` 跳过；其它模式原样
- [x] ② 网页三键占位取消（所有页面）：新 preload `patches/features/2026-12-28-pad-ui-pip`（+v2/v3）：`/touch state` 增 `pad`；`html.bpc-pad-ui` 下 `.app_header--right-btns`/`.right-window-btns`/`.min/.max/.close/.ohos-window-btn`/`.app_video--dragbar-right .ico_close` `display:none!important`
- [x] ③ 播放页小窗 → Chromium 原生画中画：`pad=1` + `player.html` + 点`.app_player--header-icon`（含 `.icon-mini` / title 小窗）→ 捕获拦截（不触发 `window/miniPlayerWindow`）、`video.requestPictureInPicture()`；已 PiP 再点 exit；HTML 全屏先 exitFullscreen；清 `disablePictureInPicture`；PiP 不可用/无 video 不拦截；其它模式 pad=0 不拦截
- [ ] **待主人平板验证 r66**：① 全屏视频状态栏+底部导航条都消失、退出恢复（日志 `[pad-top] appRect top=0 … fs=1`、`sysbar status=0/nav=0` / `fs=0` + `1`）；② 平板普通模式所有页面右上角无系统三键、网页三键占位也没了（`winbtn: pad-normal hide all=000`、`[pad-ui] pad=1 path=…`）；③ 播放页小窗按钮出 Chromium 原生画中画小窗（`[pad-ui] mini button -> pip`、`pip enter ok`；失败 `pip enter fail …`）；④ 其它模式（2in1/自由多窗/电脑模式）三键、原小窗不变
- [ ] 待：r66 验过后上传 GitCode 发行版 `v1.21.2.3126`（latest；当前最新仍是 v1.21.2.3121）

## r62（平板适配重启：5 项反馈，已出包待验）

- [x] **r62 构建（2026-12-28 18:39）**：`1.21.2.3122` / `102103122`（release）；asar 50 补丁 `52b25866…` / 79,245,921 B（verify_asar PASS）；signed HAP 309,089,736 B（sha256 `7285f2e6…`）/unsigned 307,462,651 B（`85a82a1e…`）；已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3122-{signed,unsigned}.hap`；**未上传 GitCode 发行版**；见 `docs/sessions/2026-12-28-r62-pad-fixes.md`
- [x] ① 滑动误触长按/右键菜单：preload 手势 v4（`patches/features/2026-12-28-touch-gestures-v4`）——全局触摸位移跟踪 + window capture `contextmenu`：位移 >2px 或手势已锁定 → `preventDefault + stopImmediatePropagation`（日志 `[touch] ctxmenu blocked moved=… kind=…`）；静止长按仍放行 B 站右键菜单
- [x] ② 右键菜单点别处关不掉：v4——`onDown` 在 `menuOpen()`（`.bpx-player-contextmenu.bpx-player-active`）时不启动手势、不 preventDefault；`suppressCompatMouse` 对 click 放行；pointerup 后 80ms 仍开着则 `document.body` 合成 click 兜底（B 站 `windowClick` 捕获 hide + stopPropagation）
- [x] ③ 进度条没抬高：v4 `ensureStyle()` 注入重试（立即 + DOMContentLoaded/readystatechange + 300/1200/3000ms）——疑 r61 在 DOM 就绪前 `appendChild` 失败导致 `--bpc-bottom-avoid` 规则丢失；加 `[touch] style injected …`、`[touch] avoid bottom=… cls=… fs=… style=…`；diag 改 `v4=1 style=…`
- [x] ④ 平板普通模式顶部避让（尝试「元素壳整体 padding」）：`WebAbility` 平板通用块写 `bpcPadNormal`（`isPadNormalModel`）+ `bpcSafeTopPx`（`TYPE_SYSTEM` 82px，avoidAreaChange 更新）；`NodeHandleWindow`/`Index` 根容器 Stack `.padding(top: getPadTop())` + Stack `.backgroundColor(主题底色)`（背景铺满含 padding 的整窗），删 Row 的 statusBarHeight padding；每窗口 LocalStorage `bpcFsActive`（windowStatusChange==FULL_SCREEN）→ padding 归 0；2in1/自由多窗/电脑模式沿用 statusBarHeight（0）
- [x] ⑤ 外链窗口三键位置多出「还原/最大化」：OHOS 分支 `.ohos-window-btn`；新增 append 补丁 `patches/fixes/2026-12-28-web-winbtn-ohos` 往 `index.8e510a75.css` 追加 `.ohos-window-btn{visibility:hidden!important}`
- [ ] **待主人平板验证 r62**：① 竖滑/斜滑不再弹右键菜单，静止长按仍弹、再长按别处可关；② 菜单打开时点视频区别处能关且不误触播放暂停/显隐；③ 进度条上移 27.8 CSS px（日志 `style=1`、`avoid bottom=27.8 cls=1 fs=0`）；④ 平板普通模式主页/播放窗/直播窗/外链窗口顶部整体下移 38.6vp 且状态栏区域主题底色无缝，视频全屏时归 0；⑤ 外链窗口右上只剩系统三键；日志 `[pad-top] padNormal=1 top=82 win=…`、`[pad-top] windowStatus=… fsActive=0|1`、`[touch] ctxmenu blocked …`、`[touch] style injected …`、`[touch] avoid …`、`diag … v4=1 style=1`
- [ ] 待：r62 验过后上传 GitCode 发行版 `v1.21.2.3122`（latest；当前仓库最新发行版仍是 v1.21.2.3121）
- [ ] 待：r61 HDR 带 info 的日志确认（`[hdr] display … bridged=`、`[hdr] brightnessInfo …`；不用重测 HDR，启动一次即可）

## HDR（r61 第 1 轮已做诊断 + 显示 HDR 能力桥接，待平板验证）

- [x] 调研结论（r61，2026-12-28 复核 MCP + CPF-Chromium `v144-openharmony` 源码）：B 站网页侧 `Player capabilities` 已 `HEVC:true, HEVC_HDR10:true`（MSE 支持 HEVC Main10/HDR10），无需改网页探测（**禁止假报 `MediaSource.isTypeSupported`**——会花屏）；CPF `ui/ozone/platform/ohos/host/ohos_screen.cc` 以 `display.colorSpaces` 判定 HDR（`BT2020_PQ(10)→CreateHDR10`、`BT2020_HLG(9)→CreateHLG`，然后 `DisplayColorSpaces` 设 HDR 输出 `RGBA_1010102` + `sdrNits`/`currentHeadroom`）；平板日志一直 `ConvertOhosDisplayColorSpace [HDRVivid] unsupported colorspace: 0`（`Display.colorSpaces` 只有 UNKNOWN(0)）→ Chromium 判屏 SDR；`ohos_video_decoder.cc` 帧颜色空间取 `decoder_config_.color_space_info()`（MSE colr）、`hdr_metadata` 取 config；`ohos_util.cc::UpdateOhNativeWindow`（`OH_NativeWindow_SetColorSpace`）未见调用点；XComponent 由 ArkUI NDK 创建，`hdrBrightness` 不支持且默认 1.0，不调；`@ohos.display`/`hdrCapability`：HDRFormat `VIDEO_HLG=1/VIDEO_HDR10=2/VIDEO_HDR_VIVID=3`、ColorSpace `BT2020_HLG=9/BT2020_PQ=10`、BrightnessInfo 默认 `1.0/1.0/500.0`。
- [x] **r61 HDR 适配第 1 轮（已出包，待平板验）**：① `DisplayAdapter` 新增 `ChromiumDisplayBase`/`buildDisplayForChromium`：按 `Display.hdrFormats` 派生色域（VIDEO_HDR10→BT2020_PQ(10)、VIDEO_HLG/VIDEO_HDR_VIVID→BT2020_HLG(9)）并由 derived 在前补入传给 CPF 的 `colorSpaces`（原值已有/未声明 HDR 时原样返回 display.Display；日志 `[hdr] display … rawColorSpaces/hdrFormats/added/merged/bridged`）；`getPrimaryDisplay`/`getALLDisplays` 走它；② `getBrightnessInfo` 日志 `[hdr] brightnessInfo …`、空值补回调（修 CPF promise 死等）、失败默认 `1.0/1.0/500.0`；③ 新增 preload 前置 `patches/features/2026-12-28-hdr-capability-log`（`[hdr] mse …` 自检日志，不改行为）；asar `ebb0d6bf…`/79,239,511 B/48 补丁（verify_asar PASS）；版本 `1.21.2.3121`/`102103121` release 6m29s；signed HAP 309,076,012 B（`c658c9ec…`）/unsigned 307,451,801 B（`3c582e3c…`）；已复制 Download；未上传发行版
- [x] r61 平板实测（2026-12-28 10:16–10:20，日志 `/tmp/search-hilog.txt`）：**HDR 真彩开启后观感正常、确实是 HDR 效果**（无花屏/绿屏/过曝）✓；主人反馈「开启 HDR 后整个播放窗口都会变亮」→ 结论=**HDR 正常表现，不是 bug，不处理**：HDR 播放时 Chromium/CPF 走 HDR 输出（`DisplayColorSpaces` HDR10 BT.2020 PQ / RGBA_1010102），**整个窗口帧缓冲**都按 HDR 输出（SDR UI 白点按 `sdrNits` 映射进 HDR）+ 面板进 HDR 模式拉高峰值亮度 → 视频+B 站 UI 一起变亮（类似 Windows 开 HDR 后桌面变亮）；退出 HDR 画质/视频后应恢复。日志注意：本次导出为过滤后的（只有 W/E 级，缺 info 的 `[hdr]`/`DisplayAdapter` 日志）；`ConvertOhosDisplayColorSpace [HDRVivid] unsupported colorspace: 0` 全程出现 106 次但 HDR 实际生效 → 说明 `display.colorSpaces` 数组是「0(UNKNOWN) 后还有 BT2020_HLQ/PQ(9/10)」→ 0 只是告警、后续元素会 `return CreateHDR10/HLG`（CPF `ohos_screen.cc` 循环逻辑）→ 之前「colorSpaces 只有 0、屏幕判 SDR」推断有误，r61 的桥接可能 `bridged=0`（原生已有 HDR 色域）；待下次带 info 的 `[hdr] display … rawColorSpaces/hdrFormats/added/merged/bridged` 与 `[hdr] brightnessInfo … sdrNits/headroom` 日志确认（不用重测 HDR，启动一次即可）；另日志有 `OH_NativeImage_UpdateSurfaceImage is failed! ret:`（10 次 E）、`WaitForFrameAvailable() timed out`（10 次 E）、`QueueInputBuffer … return Decode` 6282 次 W（噪声）——下轮完整日志再评估是否与 HDR/性能相关
- [ ] 待（按平板验证结果）：HDR 若仍异常 → 查 CPF `UpdateOhNativeWindow` 调用路径/表面色彩空间/hdr_metadata 解析，必要时找 CPF 修；若正常 → 再考虑 HDR 亮度手势联动（`setWindowBrightness` 对 HDR/SDR 的影响）、杜比视界/DRM（暂不做）
- [x] **GitCode 发行版 v1.21.2.3121（latest）已上传（2026-12-28 10:36–10:40）**：tag `v1.21.2.3121`→`fc9253c`；release `1.21.2.3121（r61）`、`release_status: latest`（latest 复核 OK）；附件仅 **signed**（`哔哩哔哩-1.21.2.3121-signed.hap`，asset 502109，309,076,012 B）；unsigned 上传因上行网速掉到 ~0.1 MB/s 按主人指示停止，包已复制到 `~/Desktop/哔哩哔哩-1.21.2.3121-unsigned.hap`（307,451,801 B，sha256 `3c582e3c…`）由主人手动上传
- 说明：r61 为第 1 轮（诊断 + 桥接）；原 12-27 记录见 git 历史（r60 版 TASKS）。
- [x] **HDR Vivid「伪装骗字段」可行性调研（2026-12-28，不写代码，结论=不做）**：① B 站 API：`qn=129` 为 HDR Vivid、`fnval` bit `16384` 为「是否需要 HDR Vivid」，文档明确 **`16384` 仅 APP 接口可用**（且需 `qn=129` + 大会员认证）；web 播放器 SDK `getFnVal` 只拼 `16`（DASH）/`2000`（+HEVC）/`4048`（+AV1），**从不发 16384**；web 端 playurl 是 `/x/player/wbi/playurl`（`from_client: PC_APP/BROWSER`），要拿到 129 流需改走 APP 接口 + APP 鉴权（access_key/appkey 签名，web 的 SESSDATA 不够）→ 不是「改个字段」能骗到的；且 PC 播放器前端没有 129 画质门控/文案（core.js 的 `hdr_tag` 枚举/图标有 `vivid`，但 player.js 的 `hdr_tag` 文案 map 无 vivid，`UHD_HDR/UHD_DVision/UHD_8K` 门控里也没有 129）。② Electron/CPF Chromium **不支持真 HDR Vivid**：qn129 是 HEVC Main10（据第三方 Cilicili 文档 q125/q129 标 PQ；HDR Vivid 动态元数据在 SEI 里）→ CPF `OhosVideoDecoder`/AVCodec 能解 HEVC Main10；但 CPF 源码 + libelectron strings 里**没有** `OH_MD_KEY_VIDEO_IS_HDR_VIVID`、`OH_NativeWindow_SetMetadataValue`、`OH_NativeBuffer_GetMetadataValue`、`OH_HDR_*`，解码走 buffer 模式只带 `decoder_config_.color_space_info()`/`hdr_metadata()` 静态信息；显示端 `ConvertOhosDisplayColorSpace` 只认 `BT2020_HLG→CreateHLG` / `BT2020_PQ→CreateHDR10`，`ohos_util.cc::UpdateOhNativeWindow` 只设 format/color gamut/colorSpace（且无调用点）→ **Vivid 动态元数据无法进系统/合成器，没有逐帧映射**；结果最多按静态 HDR10(PQ)/HLG 播（≈HDR 真彩效果），不会点亮系统 HDR Vivid。③ 要真 Vivid 需原生 AVPlayer / AVCodec surface 模式 + `OH_MD_KEY_VIDEO_IS_HDR_VIVID` + NativeWindow metadata 的鸿蒙原生播放器（如鸿蒙原生 App），Electron/Chromium 架构做不到（除非 CPF 上游给 Chromium 加 Vivid 元数据支持）。→ **不做「伪装骗字段」**（收益≈0、需 APP 鉴权、还可能发白/过曝/破坏 HDR10 真彩）；HDR 目标维持 HDR 真彩（q125/HDR10）。参考：bilibili-API-collect PR#1400（fnval 16384/qn 129，仅 APP 接口）、B站《华为 HDR VIVID 移动端推荐食用/设置指南》（Vivid 在部分设备发白/过曝）。
- [x] **杜比视界（Dolby Vision，B 站画质 126）调研结论（r61 后，2026-12-28，不写代码）**：**鸿蒙/华为设备不支持杜比视界，本工程不做杜比视界**。依据：① MCP《AVCodec 支持的格式》视频解码列表无 Dolby Vision MIME（无 `OH_AVCODEC_MIMETYPE_VIDEO_DOLBY_VISION`；有 HEVC/H.265 10bit、AV1、VP9、VVC、DVVIDEO=摄像机 DV 带，不是 Dolby Vision）；`hdrCapability.HDRFormat` 仅 `NONE/VIDEO_HLG/VIDEO_HDR10/VIDEO_HDR_VIVID/IMAGE_*/VIDEO_AIHDR`，无杜比；Media Kit 只写 HDR Vivid 采集/播放；② 设备日志（r49/r50 平板会话）B 站 `Player capabilities` 里 `HEVC:true, HEVC_HDR10:true, HEVC_DolbyVision:false`——B 站 SDK `isHEVCDolbyVisionTypeSupported` 需 `checkVideoCapabilitySync({codec:'dvh1.05.06'})` 且走 EME/DRM 探测（`T(codec)` 走 `requestMediaKeySystemAccess` 校验 `dvh1.05.07`），本工程未接 Widevine/EME，且平台无 DV 解码器 → false，B 站画质菜单不会出现杜比视界；③ CPF-Chromium 虽在 `media/base/video_codecs.h` 有 `VideoCodec::kDolbyVision`、`ohos_media_codec_util.cc` 映射 MIME `video/dolby-vision`，但 HarmonyOS AVCodec 无此 MIME 解码器（`OH_VideoDecoder_CreateByMime` 会失败）；④ 外部佐证：MatePad Pro 12.2 (2025) 评测明确不支持 Dolby Vision/HDR10+（面板仅 HDR10）；华为/荣耀设备制裁后取消杜比认证、改用 HDR Vivid；第三方鸿蒙 B 站客户端 PiliPlus HDR 文档：「鸿蒙只有 HLG、HDR10、HDR Vivid 三种类型」，杜比视界片源只能在播放器内软件色调映射成 HDR Vivid 上报（基于 Chromium 的我们做不到）。→ 结论：**目标仅 B 站 HDR 真彩（125：HEVC Main10 + HDR10/PQ，无 DRM，网页探测 HEVC_HDR10=true 已通过）**；杜比视界 126 不纳入计划（如需播放只能靠 B 站服务端/播放器软件映射到 HDR10，非原生 DV）。
