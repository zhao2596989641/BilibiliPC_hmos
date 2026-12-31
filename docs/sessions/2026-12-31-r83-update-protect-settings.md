# 2026-12-31 · r83 更新器下载保护 + 自动检查更新 + 状态栏沉浸 + 插件设置主题

版本：`1.21.2.3142` / `102103142`（r83）；commit `de0dc20`；tag `v1.21.2.3142`。本轮未在真机验证（待主人安装 3142）。

## 1. 更新器 v4（`patches/fixes/2026-12-30-r79-update-gitcode/n1.txt`，注入 main/app.js）

- 主通道仍为 GitCode Release 列表（`per_page=10`，取最高合法版本且带 HAP；`latest` 不得降级）；`fetchLatestRelease` 列表失败才回退 `/releases/latest`，但 **429 不回退、不重试**；网络/5xx 允许重试 1 次（2s）；检查成功缓存 5 分钟供自动检查复用、手动连点 3s 内复用；在途检查复用同一 Promise。
- 下载保护：`downloadAttempt` 单次尝试（从 `.part` 用 `Range: bytes=<have>-` 续传；206 校验 Content-Range/总长；服务器 200 则从头；失败保留 `.part` 供重试）；外层最多 3 次尝试（1s/3s 退避；4xx 不重试；取消/`CancellationError` 立即停并清 `.part`）。
- 完整性校验：最终文件大小必须等于 `asset.size`；`digest=sha256:<hex>` 存在时流式计算 SHA-256 并比对；**两者通过后才 rename `.part` → `.hap` 并 `emit('update-downloaded')`**，因此「下载成功/立即安装」弹窗只在校验后出现；坏哈希会删 `.part` 并重下（仍计入 3 次尝试），最终失败清 `.part` 并报错；`asset` 无 digest 时退化为仅大小校验并记日志；已存在的 `.hap` 必须大小+SHA-256 均一致才跳过。
- 错误阶段：error 对象带 `bpcStage`（check/download）/`bpcReason`/`bpcRateLimited`/`bpcReleaseUrl`/`bpcReleasesUrl`/`bpcVersion`；主进程 `UpdateService` 的 error 处理器把上述字段透传到 `update/updateInfo`（`patches/fixes/2026-12-31-r83-update-protect`）。
- 移除 `.bpc-update-current` 测试钩子：`readCurrentVersion()` 固定返回 `CURRENT_BUILD`（`1.21.2.3142`，与 AppScope 同步）。
- mock 测试（`/tmp/test_updater_v4.js`，6 场景 + 校验/续传）全部 PASS：正常下载+SHA-256、已有文件跳过、断线 Range 续传、坏哈希 3 次后失败且删除 `.part`、429 不回退 latest、list 500 重试 1 次成功。

## 2. 更新弹窗（`patches/fixes/2026-12-31-r83-update-dialog`，renderer index.458ec876.js）

- 错误态不再显示「请到哔哩哔哩官网下载最新版本 / 前往官网下载（app.bilibili.com）」；改为按阶段显示「重新检查 / 重新下载」（粉色主按钮）+「前往 GitCode 下载」（灰色），文案区分限流/下载失败/校验失败/检查失败；`window/openInBrowser` 打开对应 tag Release 页（下载失败）或 Releases 列表页（检查失败/429）。
- 保留 r81 的「在文件夹中显示」按钮与「立即安装」流程。

## 3. 自动检查更新开关 + 开机自动启动文字

- `patches/fixes/2026-12-31-r83-harmony-settings`（main/app.js 注入引擎扩展）：dataStore 新增 `BPC_HARMONY_AUTO_CHECK_UPDATE`（默认 true）/ `BPC_HARMONY_STATUS_IMMERSIVE`（默认 false）；snapshot 增加 `autoCheckUpdate`/`immersive`；set 支持两字段；`immersive` 落盘 `.bpc-status-immersive`（`/data/storage/el2/base/cache` + `files`）；暴露 `global.__bpcAutoCheckUpdateEnabled` / `__bpcStatusImmersive`；启动/变化时同步写文件。
- `patches/fixes/2026-12-31-r83-update-protect`：`UpdateService.checkForUpdate(U)` 在 `U=true`（启动 / 24h 自动）且 `__bpcAutoCheckUpdateEnabled()===false` 时直接 return；手动检查（U=false）不受影响。
- `patches/fixes/2026-12-31-r83-settings-autocheck`：Settings 启动选项开机自动启动下方新增「自动检查更新」v-checkbox（读取/保存 `bpc/harmony-window-mode/get|set` 的 autoCheckUpdate，监听 changed 广播），开机自动启动 v-checkbox 加 `class:"bpc-autostart-label"`。
- `patches/fixes/2026-12-31-r83-autostart-label-css`：`style.dee15f74.css` 追加 `.vui_checkbox--disabled.bpc-autostart-label{color:var(--text1)!important}`（仅保留复选框置灰样式，label 文字跟随主题色）。

## 4. 插件设置（`page.js` 扩展补丁 2 条，manifest extension_patches 现 3 条 page.js 记录）

- `2026-12-31-r83-plugin-theme`：`rR` 读取 `document.documentElement.classList.contains("bili_dark")`，MutationObserver 监听 html class 变化；AntD `theme` 深色用 `DV.darkAlgorithm`、浅色用 `{}`（不再写死深色）。
- `2026-12-31-r83-harmony-panel`：鸿蒙设置改为 AntD Card（`el`）卡片板块：`鸿蒙窗口行为设置`（两个 `Zi` 下拉 + 说明）+ `状态栏`（`di` Switch「状态栏沉浸」+ 说明）；移除写死 `#888` 颜色；读取/保存新的 `immersive` 字段。

## 5. 状态栏沉浸与图标反色（ArkTS）

- 文档依据（MCP）：沉浸式布局下 `statusBarContentColor` 不会随系统深浅色自动联动，需要监听变化后手动调用 `setWindowSystemBarProperties`；`setSpecificSystemBarEnabled('status', …)` 仅非自由窗口主窗口全屏布局下生效；颜色用 `#FFFFFF`/`#000000`。
- `WebAbility.ets`：启动读取 `.bpc-status-immersive` → AppStorage `bpcStatusImmersive`；300ms 轮询文件变化并应用；`padTopInset()` 沉浸返回 0；`applyTabletStatusBarVisibility()` 按 `padNormal && (immersive || padFsFull)` 隐藏状态栏、自由模式恢复显示；`syncPadNormalState` 模式切换时重算状态栏与矩形；`applyStatusBarStyle()` 读取 `biliDecorMainDark`/`biliDecorPlayerDark`（未上报退回系统色）设置 `statusBarContentColor`/`navigationBarContentColor`（白/黑），在 decorTimer（主窗 1s / 其他 500ms）实时更新；启动 tablet 块按沉浸决定初始状态栏显隐；初始 storage.statusBarHeight 在沉浸时为 0。
- `AppWindowAdapter.applyPadTopRect()`：状态栏 `showStatus = !full && !immersive`，导航条仍 `!full`；`topPx` 仅在 `!full && !immersive` 时取状态栏高度；退出全屏时沉浸仍保持隐藏。
- `WebBaseAbility.updateAvoidAreaStatus()`：仅当 `bpcPadNormal===1 && bpcStatusImmersive===1` 时非全屏也隐藏状态栏；自由多窗/电脑模式不受影响。
- `electron/src/main/ets/pages/Index.ets` / `NodeHandleWindow.ets`：新增 `@StorageProp('bpcStatusImmersive')`，`getPadTop()` 在沉浸或视频全屏时返回 0。

## 6. 持久化核查

- `StoreService.dataStore = new CachedStore({name:"store",encryptionKey:STORE_ENCRYPT})`（electron-store，落盘用户数据目录），与隐私政策/推送等设置同一存储；`BPC_HARMONY_WM_PAD/FREE` 与新增 `BPC_HARMONY_AUTO_CHECK_UPDATE`/`BPC_HARMONY_STATUS_IMMERSIVE` 均通过 `getDataStoreKey` 读写。
- 插件面板保存后由主进程返回 snapshot 并广播 `bpc/harmony-window-mode-changed`；ArkTS 侧读取 app.js 落盘的 `.bpc-status-immersive` 文件（cache+files），重启首帧即可恢复沉浸状态。
- 说明：未在真机做「改设置→杀进程→重开」实测，代码路径已核对；待主人真机验证。

## 7. 版本/构建/发行

- `AppScope/app.json5`：`1.21.2.3142` / `102103142`；asar 92 补丁 md5 `4ba8156d199eefb065135c271bc78296`，sha256 `4615cfd91479a9c3bc34ad5295ee805de0828ff6e8446455e8a7e3d52b26444f`，79,393,546 B；verify_asar PASS。
- 构建 `BUILD SUCCESSFUL in 58 s 278 ms`；signed HAP 309,270,977 B sha256 `a0bd9398e332c87f7ab152370e6004a7aafe2edf0524614bfbcabde907eaef35`；unsigned 307,642,380 B sha256 `12a4ae279b127ec8e4dd776b4d945ac5a40c1c54f9a12287d54fbcc131d1303a`；已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3142-{signed,unsigned}.hap`。
- 代码 commit `de0dc20` 已推 GitCode main 与 GitHub main（GitHub 远端 `ssh://git@ssh.github.com:443/zhao2596989641/BilibiliPC_hmos.git`，22 端口被关只能用 443）；tag `v1.21.2.3142` 已推两侧。
- GitCode 测试 Release `v1.21.2.3142`（latest，name `1.21.2.3142（r83 测试版）`，target `de0dc20`）已创建，body 91 字；仅上传 299 B 文本占位 `哔哩哔哩-1.21.2.3142-signed.hap`（asset `516960`，digest `sha256:61087e7e5ab281e0d46a8d41c03119ca352de846c4f8bdee2e83e0f0839cc837`，匿名 Range 206 `bytes 0-0/299`）；占位副本另放 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/测试占位-1.21.2.3142/`，不覆盖真实 HAP。
- GitHub Release **未创建**：GitHub REST 创建 Release/上传附件必须有 PAT（SSH 只能推代码/tag），本机无 GitHub token；需主人给临时 PAT（classic `repo` 或 fine-grained Contents:Read + Releases:Read/Write）或网页创建 `v1.21.2.3142` Release 并上传占位文件。GitHub 匿名 API 60 次/小时/IP、本机出口已遇 403。
- 注意：3142 占位 Release 与已安装 3141 配合可测「发现更新/下载/校验/立即安装（占位包无效）」；但 r83 新下载保护代码在 3142 内，如需实测新更新器的重试/校验/429 弹窗，需要安装真实 3142 后再造一个更高版本（如 `v1.21.2.3143` 占位）Release，或另行安排。

## 8. 待主人事项

1. 安装真实 3142 真机验证；2. 给 GitHub PAT 或网页创建 GitHub Release（占位或正式）；3. 测试通过后替换 GitCode 3142 占位附件为真实 signed+unsigned HAP，更新 release 名称/body（200~300 字要点式），GitHub 同上；4. 如需测 3143 占位请说一声。

## 9. GitHub 测试 Release（2026-12-31 14:4x）

- 先用主人提供的 fine-grained token 尝试创建 Release，403 `Resource not accessible by personal access token`；响应头 `x-accepted-github-permissions: contents=write`，确认该 token 缺 Contents: Read and write（可能未选中仓库/未开该权限）。
- 主人改用 classic token（`X-OAuth-Scopes: public_repo`）后成功：
  - Release id `505011793`，tag `v1.21.2.3142`，name `1.21.2.3142（r83 测试版）`，target `de0dc208d1fb174e6344771573bf0cb8682c2e83`，draft=false/prerelease=false，页面 <https://github.com/zhao2596989641/BilibiliPC_hmos/releases/tag/v1.21.2.3142>。
  - 附件 `-1.21.2.3142-signed.hap`（asset id `976468321`，299 B，digest `sha256:61087e7e5ab281e0d46a8d41c03119ca352de846c4f8bdee2e83e0f0839cc837`）。注意：GitHub API 上传/改名会丢掉非 ASCII 中文前缀，`哔哩哔哩-1.21.2.3142-signed.hap` 实际保存为 `-1.21.2.3142-signed.hap`（前导 `-`）；后续 GitHub fallback 选择附件不能依赖 `哔哩哔哩-` 前缀，按 `-signed.hap` 后缀匹配即可。
  - 匿名核验：Release 网页 200 含标题/正文；附件直链 302→206 `Content-Range: bytes 0-0/299`；完整下载 299 B，sha256 与本地一致。
- 临时 token 仅存 `/tmp/.gh_token_r83`（chmod 600），用完已删除，未写入仓库/文档/日志；主人应在 GitHub 吊销该 token。GitLab/GitCode token 也已删除临时文件。

## 10. 3143 更新器测试占位 Release（2026-12-31 14:4x）

- 目的：真实 3142 已是最新时无法测试 r83 新更新器的下载保护；创建更高版本 3143 占位 Release，便于安装真实 3142 后点检查更新实测（下载 → 大小+SHA-256 校验 → 立即安装 → 打开 327 B 占位文件提示无效属预期）。
- GitCode：`POST /releases` → 200；`v1.21.2.3143`，name `1.21.2.3143（r83 更新器测试版）`，latest，target `3ca4beae920b237069c80d5faf505962e8d3dd5c`，body 115 字；上传 327 B 占位 `哔哩哔哩-1.21.2.3143-signed.hap`（asset `516981`，digest `sha256:1c0c996354a3606bdefec148c26161163aeb48d4359c5bf41a9ca6867f4ffad8`）；认证 GET latest/release 200 且 latest=3143；CDN Range 302→206 `bytes 0-0/327`。
- GitHub：用 classic token（`public_repo`）`POST /releases` → 201；Release id `505013189`，`v1.21.2.3143`，name 同上，target 同上，draft=false/prerelease=false；上传 327 B 占位 → asset id `976475278`，name `-1.21.2.3143-signed.hap`（GitHub API 再次去掉中文前缀），digest `sha256:1c0c9963…`；网页 200、匿名 Range 302→206 `bytes 0-0/327`、完整下载 327 B sha256 与本地一致。
- 期间观测：GitCode 匿名 API（list/latest）在创建后出现 429 `Threshold: 10W times per user per hour`，认证接口 200；说明共享匿名限流确实会发生，客户端 r83 的 429 降级（不回退 latest/不重试/弹窗重新检查+前往 GitCode 下载）可在此时验证；等限流恢复后再测成功下载。
- 占位副本：`~/Download/com.lyldeer.dshdesktop/Bilibili-PC/测试占位-1.21.2.3142/`（299 B）与 `测试占位-1.21.2.3143/`（327 B）；GitHub 上传需用 ASCII 文件名（或接受 GitHub 去中文前缀后的 `-1.21.2.3143-signed.hap`）。
- 清理：临时 GitCode PAT 与 GitHub classic token 文件已删除，未入库/文档/日志；主人应吊销本次对话中出现的 fine-grained 与 classic token。测试完成后需删除 3143 占位 Release/tag，并把 3142 的占位附件替换为真实 HAP。

## 11. r83-fix：更新检查误判「已是最新」+ 按钮布局（2026-12-31 15:2x，版本保持 1.21.2.3142）

- 主人反馈：安装 3142 后检查更新一直显示最新版本；GitCode 限流弹窗两个按钮挤在一起，要求左灰「前往 GitCode 下载」、右粉重试。
- 日志：导出目录 `logs/export-20261231-150942` 中 `asar-md5.txt` = `4ba8156d…`（r83 3142），`main.log` 为导出权限报错无主进程 console；hilog 中无 `[bpc-update]`（Electron console 未进 hilog）。
- 根因实测：GitCode `GET /releases?per_page=10` 默认**从旧到新**返回，`total_count=12`、第 1 页是 3101/3102/3103/3104/3105/3108/3113/3121/3137/3141，3142/3143 在 `page=2`；加 `&direction=desc` 才返回 3143/3142/3141/…（`sort=desc`/`order_by` 无效，`direction=desc` 有效）。r83 将 per_page 从 100 降到 10 后列表最高只到 3141 < 当前 3142，`compareVersion` 判为低版本（no downgrade）→ `update-not-available` → 弹「已是最新版本」。
- 修复（`patches/fixes/2026-12-30-r79-update-gitcode/n1.txt` + main/app.js）：`API_LIST = API_BASE + '/releases?per_page=10&direction=desc'`；新增防御：若列表最高合法版本 `best < current`（合法 current），再请求 `/releases/latest?type=latest` 兜底，latest 更高则采用，失败保留列表结果（不会降级）。mock 测试新增 case7（列表只给 3141、latest 给 3143、current=3142 → 应 available 3143）通过，7 场景 ALL PASS。
- 弹窗（`patches/fixes/2026-12-31-r83-update-dialog`）：根因 CSS `.root_container .already_new .confirm { justify-content:center }` 使 `already_new_btn confirm` 两按钮居中相邻。改：错误态容器去掉 `confirm` 用 `already_new_btn`（flex space-between width 304），按钮顺序改为左 `normal_vbtn`「前往 GitCode 下载」+ 右 `accent_vbtn`「重新检查/重新下载」；同时「下载成功」两按钮容器 `ux` 由 `downLoaded_dialog_btn confirm` 改为 `downLoaded_dialog_btn`（避免同样拥挤）。patch 增 op4（o4/n4），n3 更新。
- 构建：版本保持 `1.21.2.3142`/`102103142`（预发布迭代，方便直接覆盖安装）；asar 92 补丁 md5 `3d51208e6f89225b7c34c6843b4bed6f` / sha256 `fe8bca005f9ba50f2f291876f9c957dfa53755ced0afd7c8ec7bc6adc48d4e1e` / 79,394,923 B，verify_asar PASS；`BUILD SUCCESSFUL in 2 min 21 s 891 ms`；signed HAP 309,269,598 B sha256 `11ff3843a1c8a8947d82e3d42ccc02e5c2acb0cfe2d4c533f256d4af0cf45937`；unsigned 307,643,757 B sha256 `3897069e53fe06b13154d6557864482f5176e71d07f0bea8521d68ed8603a377`；已覆盖 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3142-{signed,unsigned}.hap`。
- 验证提醒：安装修复包（同版本覆盖，`hdc install -r`）后，当前版本 3142 < 3143 占位 Release，应能检查到 3143 并走新下载保护；若 GitCode 匿名 API 仍 429，会弹限流弹窗（此时正好核对左灰/右粉按钮与间距）。若同版本覆盖安装被系统拒绝，需升级版本号（待主人反馈）。

## 12. r83-fix2：GitHub 镜像更新检测 + 按钮「前往仓库下载」（2026-12-31 16:4x，版本仍 1.21.2.3142）

- 主人确认：最后兜底按钮跳 **GitCode Releases 页**（国内方便）；按钮文案改「前往仓库下载」并要求文字横向居中；问 latest.json 必要性与机理、GitCode 是否有类似通道。
- 更新器（`patches/fixes/2026-12-30-r79-update-gitcode/n1.txt` + main/app.js）：
  - 常量 `GH_API_BASE = https://api.github.com/repos/zhao2596989641/BilibiliPC_hmos`、`GH_API_LIST = .../releases?per_page=10`、`GH_MIRROR_PREFIXES = ['https://ghproxy.net/', 'https://gh-proxy.com/']`。
  - `fetchLatestGitHubRelease()`：GitHub 匿名 API 查 Release 列表 → `pickHighestFromList`（新增跳过 `draft === true`）→ 取最高合法版本且带 HAP（GitHub 实际附件名为 ASCII `-1.21.2.3143-signed.hap`，`pickAsset` 按 `-signed.hap` 后缀匹配）→ `source='github'`；GitHub asset `digest: sha256:…` 走原 `parseDigest` 校验。
  - `checkForUpdates()`：GitCode 检查失败（429/网络/5xx/4xx）→ 自动 `fetchLatestGitHubRelease()`；GitHub 成功则用 GitHub 的 release/body/版本走原弹窗；GitHub 也失败 → 抛原 GitCode 错误（保留 429 标记用于限流文案）；GitHub 403/429（60/h/IP）不重试。
  - 下载：若 `state.release.source==='github'`，`downloadUrls = [browser_download_url, ghproxy前缀+URL, gh-proxy前缀+URL]`；`runAttempts` 第 n 次尝试取 `urls[(n-1)%len]`；4xx 在还有备用 URL 时继续尝试下一候选；沿用 3 次上限、Range 续传、大小+SHA-256 校验、失败清 `.part`。
- 更新弹窗（`patches/fixes/2026-12-31-r83-update-dialog` n1/n2/n3）：全部「前往 GitCode 下载」→「前往仓库下载」（文案 + 按钮）；按钮 `style:{textAlign:"center"}`；6 字在 `.root_container .vui_button{width:140px}` 内可完整居中（原 11 字超出 110px 内容宽度导致视觉偏左）。点击仍走 `window/openInBrowser` 打开 GitCode Releases/对应 tag 页。
- 测试：更新器 mock 3 场景 NEW ALL PASS：A GitCode 429+GitHub API 200→直连下载校验成功；B GitCode 429+GitHub 403→保留 GitCode 限流错误；C GitHub 直连 404→镜像前缀下载成功。基础 7 场景（成功/跳过/续传/坏哈希/429/列表重试/旧列表兜底）此前已 PASS。
- 构建：asar 92 补丁 md5 `c9265d739c849b84dee2baaf34660d3e` / sha256 `6bf92b8c9d99b08b9bfb0809707436d97f6599e4f2ae7d4c71c193c3a9f1fcdc` / 79,397,251 B，verify_asar PASS；`BUILD SUCCESSFUL in 31 s 605 ms`；signed HAP 309,275,463 B sha256 `595e8f3d54444eda137de1337e6ce80a55a42c88e9952a256548179d9cb3a2b7`；unsigned 307,646,085 B sha256 `bba2a693ee19530fdccbd5e4d85faf98a9beedbd4fb72f3b8df56400e98c470e`；已覆盖 Download 的 3142 本地包。
- GitCode 静态通道实测：`https://raw.gitcode.com/zhao2596989641/BilibiliPC_hmos/raw/main/README.md` → 200 `text/plain;charset=UTF-8`，`Cache-Control: public, max-age=300, must-revalidate`（5 分钟缓存）；`gitcode.com/.../raw/main/...` 返回 404 页面不可用；raw.gitcode.com 是独立静态通道，不是 api.gitcode.com REST API，按机理不占 API 限流桶（需后续实测观察）。latest.json 方案待主人决定是否实施。

## 13. r83-fix3：静态 latest.json 首选通道（检查+下载不占 API 额度，2026-12-31 17:1x，版本仍 1.21.2.3142）

- 主人决定：加 `latest.json`，之后优先用这种不占用 API 额度的方式检查和下载。
- 仓库新增根文件 `latest.json`（当前指向 3143 占位：version `1.21.2.3143`，tag `v1.21.2.3143`，releaseName，releaseDate，body 115 字，assetName `哔哩哔哩-1.21.2.3143-signed.hap`，size 327，sha256 `1c0c9963…`，downloadUrl GitCode CDN URL，releaseUrl GitCode tag 页；`github` 字段：assetName `-1.21.2.3143-signed.hap`、downloadUrl GitHub URL、releaseUrl GitHub tag 页；size/sha256 相同）。
- 更新器（`patches/fixes/2026-12-30-r79-update-gitcode/n1.txt` + main/app.js）：
  - 新常量 `STATIC_MANIFEST_URLS = ['https://raw.gitcode.com/zhao2596989641/BilibiliPC_hmos/raw/main/latest.json', 'https://raw.githubusercontent.com/zhao2596989641/BilibiliPC_hmos/main/latest.json']`、`MANIFEST_TIMEOUT_MS=8000`；`requestJson` 增加 timeoutMs 参数（默认 30000）。
  - `normalizeManifest(obj)` 严格校验 version/size/sha256(64hex)/downloadUrl(http~https)/assetName(.hap)；构造 rel `source='manifest'`、`downloadUrls=[GitCode downloadUrl, github.downloadUrl, ghproxy+githubUrl, gh-proxy+githubUrl]`、asset digest=`sha256:<sha>`、body=release body。
  - `fetchStaticManifest()` 依次尝试两个 raw URL（追加 `?t=Date.now()` 破缓存，8s 超时，无重试）；失败才走原 fetchLatestRelease（GitCode API）→ fetchLatestGitHubRelease（GitHub API）→ 错误弹窗。
  - `beginDownload` 优先使用 `state.release.downloadUrls` 列表（第 n 次尝试取 urls[(n-1)%len]，4xx 在还有 URL 时继续）；校验逻辑不变（大小+SHA-256；验证通过才 rename+emit update-downloaded）。
  - 常规检查/下载路径完全不调用 GitCode API / GitHub API（零 API 额度）。
- 实测（本机网络）：
  - 推送后立即访问 `raw.gitcode.com/.../raw/main/latest.json` 返回 403 `暂不支持预览`（新文件传播窗口，约数分钟）；随后恢复 200 text/plain 0.41s，`Cache-Control: max-age=300`，ETag；`raw.atomgit.com` 同格式 200 0.38s；`cdn.jsdelivr.net/gh/...@main/latest.json` 200 1.28s（缓存 12h/7d，可能旧）；`api.gitcode.com/api/v5/repos/.../raw/latest.json?ref=main` 200 no-cache；`raw.githubusercontent.com` 200 0.45~0.8s，`max-age=300`。
  - 真实端到端（Node 提取 built updater 运行，非真机 App）：`manifest try raw.gitcode.com` → `manifest ok 1.21.2.3143 size=327` → 下载 GitCode CDN URL 327B → `download verified sha256=1c0c9963…` → emit update-downloaded；**零 API 请求**；LIVE PASS（含等待 ~6.7s，其中脚本等待 5s）。
- mock 测试（`/tmp/test_updater_v4_manifest.js`）4 场景 ALL PASS：manifest 命中（m1=1, api=0, ghApi=0）；manifest1 404→manifest2 200（api=0）；两 manifest 404→GitCode API 回退（api=1）；manifest downloadUrl 404→GitHub 直链下载成功（bad=1, ghFile=1, api=0）。此前 7 场景基础 + 3 场景 GitHub 兜底仍 PASS。
- 构建：asar 92 补丁 md5 `2959b91411696b9b340c5b6c2324e39a` / sha256 `e403e9081b6eddf7940fc7ad5ecb323963c801c6f985e0ba0d30d480578c14b1` / 79,401,253 B，verify_asar PASS；`BUILD SUCCESSFUL in 31 s 901 ms`；signed HAP 309,279,653 B sha256 `1fa1b19b352314d672caa803d3d56218ef9513166debe28e95059d114a62cd8b`；unsigned 307,650,087 B sha256 `9f61681c2c20a56c969b5d1bb3ebec14f0ed4c50b282c01c5dbc3d82be991e40`；已覆盖 Download 的 3142 本地包；commit `6ecfe9b` 已推 GitCode/GitHub main。
- **发版注意**：`latest.json` 当前指向 3143 占位（327 B）；上传真实 3143 signed HAP 后必须立刻更新 latest.json 的 `size/sha256/body`（及 github 字段）并 push main（GitCode raw 新提交可能有几分钟 403 传播窗口，GitHub raw 即时可用）；同时更新 PLAYBOOK SOP。若不更新 latest.json，客户端优先读它会看不到新版本。
