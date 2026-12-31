# 2026-12-31 · r84 精选页触控修复（双击漏音 + 单击切标题）

> 构建：**1.21.2.3142 / 102103142**（本地修复包，同版本覆盖，未上传发行版；未真机验证）
> asar：**94 补丁** `c1878c70f262c9160184f4110624439d` / 79,403,534 B / sha256 `a1e27622591dabe38a1cdfdfa468df41a56ebe98e048b5ea910d9598654ef41b`
> HAP：signed **309,285,563 B**（sha256 `5cf4fe2c…`）/ unsigned **307,652,368 B**（`c8b41360…`）；`BUILD SUCCESSFUL in 35 s 323 ms`

## 1. 主人反馈

- 精选页双击暂停/开始，会漏出 **0.x 秒下一个视频的声音**，随后消失；**只在触控双击时出现**，点按钮、鼠标键盘都正常。
- 精选页触控单击改为精选页独有的隐藏/显示「标题」（截图确认就是右下角「标题」按钮），切换后**按钮状态也要同步切换**。

## 2. 根因

- 精选页每个 `SelectedItem` 都会 `createPlayer`（`pcSpecialMode: true`，滑动窗口内预加载相邻视频），每个 player 都因 r55 core.js 补丁在 **`document`** 上注册 `bpc-ctl` 监听。
- 触控双击时 preload `selectedPlayPause` → `document.dispatchEvent(new CustomEvent('bpc-ctl',{detail:'playPause'}))` → 所有 player 同时收到并各自 `portStore.play()/pause()`；非激活的相邻视频 `play()` 后触发 `Player_Play`，被 `SelectedItem` 的 `Va` 处理器立即 `pause()`（`w.value` 为 false），于是漏出 0.x 秒声音。页面按钮 / 鼠标键盘只操作当前 player，所以正常。
- 单击原为 `bpc-ctl('toggle')`（切整条控制栏）。「标题」按钮是 core.js 里仅 `pcSpecialMode` 才安装的 `Se` 类：底部右侧 `.bpx-player-ctrl-clear`，点击时切 `summaryWrap.style.display`、图标动画、tooltip，并 emit `Player_Summary_Change`（SelectedItem 的 `Zt`/`R` 据此记录标题隐藏态，切走时自动复位）。所以直接点它就能保证按钮状态同步。

## 3. 改动

- `patches/fixes/2026-12-31-r84-selected-touch-core`（`render/assets/lib/core.js`）：`bpc-ctl` 监听开头加
  `if(ev&&ev.target&&ev.target.nodeType===1&&this.nodes&&this.nodes.container&&!this.nodes.container.contains(ev.target))return;`
  —— 元素级派发只命中包含该元素的 player；document 级派发（target 为 document，nodeType 9）保持兼容视频页。
- `patches/fixes/2026-12-31-r84-selected-touch-preload`（`main/assets/bili-preload.js`）：
  - 新增 `selectedTitleButton(video)`：优先本视频 `.bpx-player-container .bpx-player-ctrl-clear`；兜底 `.app_container--selected .app_selected--player.app_selected--shown ...` 与 `.app_selected--item-active ...`。
  - `selectedSingleTap(video)`：改为 `btn.click()`（按钮状态/图标/`Player_Summary_Change` 同步切换）；按钮尚未挂载时兜底切 `.bpx-player-summary-wrap` 的 `display`；`selectedTap` 的定时器改为传 `video`。
  - `selectedPlayPause(video)`：有桥（`data-bpc-ctl=1`）且找到本视频 `.bpx-player-container` 时，改为 `container.dispatchEvent(new CustomEvent('bpc-ctl',{detail:'playPause',bubbles:true}))`（不再 `document` 广播）；无桥/无容器时走 `video.play()/pause()` 兜底。
- manifest：`patches`/`replay_order` 追加 2 项（共 94），`result` 与 `bili-preload.js`/`core.js` 的 size/delta 同步。

## 4. 验证

- 逻辑测试 15 项全部 PASS（`/tmp/test_r84_selected_touch.js`）：单击点当前容器 `.bpx-player-ctrl-clear` 且不广播；双击只在容器派发 `playPause`（bubbles=true）且不触发直接 play/pause；双击取消防单击；无桥时 video 直接 play/pause；缺按钮时 summary-wrap 显隐兜底；core 过滤语义（元素级只命中目标 player、document 级仍全响应）。
- `node --check`（preload / core.js）通过；`python3 scripts/verify_asar.py` **PASS**（94 补丁）；构建成功，HAP 内 asar md5 与工作区一致，preload/core 标记都在。
- **未真机验证**：待主人用同版本 3142 覆盖安装后测试。

## 5. 注意

- 精选页单击**不再切换控制栏**（按主人要求改为切「标题」）；长按 3x、上下滑切视频、双击暂停/播放保持不变。
- 若单击时按钮还没挂载会走 summary-wrap 兜底（按钮状态此时可能暂不同步，等按钮出现后再点即恢复同步）；正常进入精选页后按钮已存在。
- 版本仍保持 `1.21.2.3142`（方便同版本覆盖安装；3143 仍是更新器测试占位 Release）。

## 6. v1.21.2.3142 Release 完善（2026-12-31 16:4x）

- 主人真机测试 r84 后反馈「看起来没啥问题」；要求完善 3142 Release（HAP 附件主人自己上传），3143 测试 Release 保留。
- GitCode `v1.21.2.3142`（token API）：`PATCH /releases/v1.21.2.3142` `{name:"1.21.2.3142（r84）", body:<初版 278 字 5 行，后改为 159 字大众化文案>, release_status:"none"}` → 200，`release_status` 仍 `none`（`v1.21.2.3143` 仍 latest）；`DELETE /releases/v1.21.2.3142/attach_files/516960?access_token=…`（299 B 占位）→ 204；复测 assets 只剩 4 条 source、无 attach。
- GitHub `v1.21.2.3142`（id 505011793）：`PATCH /releases/505011793` `{name, body}` → 200；`DELETE /releases/assets/976468321`（299 B 占位 `-1.21.2.3142-signed.hap`）→ 204；复测 assets 为空，网页标题 `Release 1.21.2.3142（r84）`，body 显示正确。
- Release body 初版（278 字、5 行，技术向；**已被主人要求替换，见下方修订**）：
  ```
  1.21.2.3142（r84）更新内容
  · 检查更新/下载优先读取静态 latest.json（不占 API 额度），GitCode 失败自动回退 GitHub 镜像；下载支持断点续传、重试与大小/SHA-256 校验
  · 修复 GitCode Release 列表顺序导致一直显示「已是最新」；限流/下载失败弹窗可重新检查或前往仓库下载
  · 设置新增「自动检查更新」开关；插件设置新增「状态栏沉浸」，卡片 UI 与深浅色实时跟随主题，状态栏图标随主题反色
  · 精选页触控：修复双击暂停/播放漏出下一视频声音；单击改为切换右下角「标题」按钮并同步按钮状态
  ```
- 保持未动：`v1.21.2.3143`（GitCode latest，327 B 占位；GitHub id 505013189，`-1.21.2.3143-signed.hap`）、仓库根 `latest.json` 仍指向 3143（保证主人继续测试 3143 更新流程；3143 删除后再改为 3142 并 push）。
- 临时 token 文件已删除；主人之前发过的 classic/fine-grained GitHub token 仍建议吊销。

### 6.1 更新日志文案改为大众化（2026-12-31 17:5x，主人要求）

- 主人反馈：更新日志不需要写这么详细，按大众能理解的方式、像市面上商用 App 的更新日志写就行。
- 处理：GitCode + GitHub `v1.21.2.3142` Release body 均 `PATCH` 为 **159 字 5 行**大众化文案（均 200 复核）；`name` 保持 `1.21.2.3142（r84）`；GitCode `release_status` 仍 `none`（3143 仍 latest）；占位附件此前已删、无 attach。
- 现行文案（与两端 Release 一致；后续 latest.json 指向 3142 时 `body` 也用它）：
  ```
1.21.2.3142（r84）更新内容
· 优化更新体验：检查更新更稳定，下载支持断点续传与自动校验
· 修复部分情况下一直提示「已是最新版本」的问题
· 设置新增「自动检查更新」开关与「状态栏沉浸」选项，界面和状态栏图标自动适配深浅色
· 精选页：修复双击暂停/播放时短暂出现其他视频声音的问题，单击可切换标题显示
  ```
- 规则同步到 `docs/PLAYBOOK.md` §七：按商用 App 更新日志写，只写用户可感知的变化，不写 latest.json / API / SHA-256 / Release 列表等技术名词，3~5 条要点、100~250 字。
- 临时 token 文件已删除。

## 7. 正式发布收尾（2026-12-31 18:3x–18:5x）

- 主人 18:36 通知：GitCode 附件已上传（GitHub 稍后传），要求删除 3143 测试 Release 并更新 latest.json。
- **GitCode `v1.21.2.3142`**：主人上传真实 signed `哔哩哔哩-1.21.2.3142-signed.hap`（309,285,563 B，asset `518285`，digest `sha256:5cf4fe2c…`）与 unsigned `哔哩哔哩-1.21.2.3142-unsigned.hap`（307,652,368 B，asset `518320`，`c8b41360…`），与本地构建完全一致；`release_status=latest`（`/releases/latest?type=latest` = v1.21.2.3142）。
- **删除 3143 测试（GitCode）**：`DELETE /releases/v1.21.2.3143/attach_files/516981?access_token=…` → 204；`DELETE /tags/v1.21.2.3143?access_token=…` → 200（GitCode 无 release DELETE；删 tag 即消 release）；复测 `GET /releases/v1.21.2.3143` → 404、latest=3142、`/releases?direction=desc` 首项 3142、`git ls-remote --tags gitcode refs/tags/v1.21.2.3143` 为空。
- **删除 3143 测试（GitHub）**：`DELETE /releases/505013189` → 204；`DELETE /git/refs/tags/v1.21.2.3143` → 204；复测 `GET /releases/tags/v1.21.2.3143` → 404、`/releases/latest` = v1.21.2.3142、`git ls-remote --tags github` 无 3143。
- **latest.json 更新**：指向 3142：`version 1.21.2.3142`、`tag v1.21.2.3142`、`releaseName 1.21.2.3142（r84）`、`releaseDate 2026-12-31T18:40:00+08:00`、`body`=159 字大众化文案、`assetName 哔哩哔哩-1.21.2.3142-signed.hap`、`size 309285563`、`sha256 5cf4fe2c…`、`downloadUrl`=GitCode 附件 API 的编码直链、`releaseUrl`=GitCode tag 页；`github` 字段预置 `tag v1.21.2.3142`、`assetName -1.21.2.3142-signed.hap`、同 size/sha256、GitHub 预期直链与 tag 页（待主人上传 GitHub 附件后可用）。提交 `cf9c57c` push GitCode+GitHub main。
- **验证**：GitHub raw latest.json 200（0.60s，version 3142）；raw.gitcode.com 刚推送短暂 403「暂不支持预览」，约数分钟后 200；GitCode API raw 200（no-cache）；GitCode CDN signed HAP `Range 0-1023` → 206、`Content-Range: bytes 0-1023/309285563`、首字节 `PK`（HAP/ZIP）；真实更新器 live check（提取 built app.js 更新器，把 CURRENT_BUILD 临时改为 1.21.2.3141）从 raw.gitcode.com latest.json 发现 1.21.2.3142（source=manifest、159 字 news、不自动下载）→ `LIVE CHECK PASS`。
- **待办**：主人上传 GitHub 3142 附件（signed 会成 `-1.21.2.3142-signed.hap`；unsigned 可选）后复核 GitHub asset size/digest 与 `latest.json.github` 字段一致（manifest 的 github 直链此时才生效）。
- 临时 token 已清理（/tmp/.gc_token_r85、/tmp/.gh_token_r85 已删除）。
