# PLAYBOOK · 环境、红线与踩坑速查（新项目精简版）

> 旧仓库完整版在 `../../bilibili-electron-HarmonyOS/docs/PLAYBOOK.md`（含大量历史教训，遇到具体问题再去查）。
> 本文件只放新项目启动就需要的约束；每踩一个新坑就补一条。

## 一、环境

```bash
export PATH=/storage/Users/currentUser/.harmonybrew/bin:$PATH
export HOME=/storage/Users/currentUser        # 不设会 SSH publickey denied
cd /storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC
unset NODE_OPTIONS                            # 沙箱 node shim 会污染 hvigor，构建前必须清
```

- git 用 `~/.harmonybrew/bin/git`；python3 若 pad 报错用 `/storage/Users/currentUser/.harmonybrew/bin/python3`；hdc 在 `~/.harmonybrew/bin/hdc`。
- 构建工具：`/storage/Users/currentUser/.deveco/bin/devecocli build --product default --build-mode debug`（Phase 0 适配新项目后使用）；r38 起带签名构建走 `python3 scripts/build-signed.py`（见 §五）。

## 二、红线

- **旧仓库不删**：`../bilibili-electron-HarmonyOS` 保留；新项目不往旧仓里缝补丁。
- **不照搬旧壳 430 处 fix/feat 补丁**；功能按新架构重写（见 ARCHITECTURE §二）。
- **so / 大文件不进 Git LFS**：用 manifest（来源/sha256/大小）+ 下载脚本；旧仓 LFS 配额已 1.6/2.0 GiB。
- **asar 只通过工具改**：不要手算数据区偏移——正确公式是 `8 + header_buf_len`（= `16 + json_len` 再按 4 字节对齐补齐；旧写法「= 16 + header_size」少算对齐，r30 已改正）；沿用 `patch_asar.py` 思路；改完用断言校验。
- **构建源目录禁止 `.bak`**：会整目录进 HAP（曾多带几十 MB）。
- 改 asar 前备份、改完核对 HAP 内 asar 与构建源一致（`verify_hap.py` 思路）。
- 不动主人的旧仓历史/旧包；迁移类操作前先核对路径与冲突。

## 三、平台与测量陷阱（已知）

- renderer 的 `console.log` **不进 hilog**：诊断必须走壳侧通道/探针。
- OHOS 平台：`window.hide()/minimize()` 不通知 Chromium，`backgroundThrottling` 不生效；`--disable-renderer-backgrounding` 不支持，后台自动能效模式（CPF 文档）。
- 旧内核缺少 `OH_AudioRenderer_SetIndependentAudioSessionStrategy`（v34.8.6 / v40 有）；v40 文档明确这些差异。
- 旧仓教训：`DECODER_RETRY` 刷屏不是卡顿指标；`status received` 有 5 秒节流不能单独判卡；音频 `PumpSamples failed` 正常播放也会偶发——新项目的卡死判据要重新定义（`currentTime 不动 + buffered 覆盖 + paused 状态` 等，见 ARCHITECTURE §五）。
- toybox `grep` 对含 NUL 的二进制会静默不命中 → 用 python bytes 计数。

## 四、项目约定

- 文档：STATUS（唯一真相源）/ PLAN / ARCHITECTURE / DECISIONS / TASKS / UPSTREAM / LOGBOOK / sessions。
- 每次动手前后更新 STATUS/TASKS，并在 LOGBOOK + `sessions/` 记一笔。
- 不随意新增文档；新文件先看 `docs/README.md` 的职责表。
- **待确认项见 TASKS §一**；不确定的字段先问主人，不擅自改包名/设备类型/许可。


## 五、构建与签名（r38 起：签名配置外置）

**仓库里的 `build-profile.json5` 不再包含 `signingConfigs`**（r38 清理：口令/密钥路径/本机绝对路径不入库）。本机签名材料放在被 `.gitignore` 忽略的 `build-profile.signing.json5`（格式 `{"signingConfigs":[...]}`，从 DevEco 自动签名后的 `build-profile.json5` 拷贝）。

```bash
cd /storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC
# 带签名构建（推荐；自动合并本地签名 → 调 devecocli → 恢复模板）：
python3 scripts/build-signed.py
# 可透传参数：python3 scripts/build-signed.py --product default --build-mode debug
# 产物：electron/build/default/outputs/default/electron-default-signed.hap
```
- 脚本会临时把 `build-profile.signing.json5` 的 `signingConfigs` 合并进 `build-profile.json5`，构建结束/失败/中断都在 `finally` 里恢复模板；若异常残留可 `git checkout -- build-profile.json5`。
- 未配置本地签名文件时，直接 `devecocli build` 仍可出**未签名** HAP（~209MB）；新机器先按 DevEco 自动签名生成材料，再把 `signingConfigs` 拷到 `build-profile.signing.json5`。
- **DevEco 自动签名**：DevEco 会往 `build-profile.json5` 写入 `signingConfigs` 与 product 的 `signingConfig`——**不要提交这处改动**；把 `signingConfigs` 内容同步到本地 `build-profile.signing.json5` 后 `git checkout -- build-profile.json5` 恢复模板。
- 首次构建会自动生成 `oh_modules/`（不入库）与各模块 lock 文件（入库）。
- **签名材料**：`~/.ohos/config/default_bilibili_PC*.{p12,p7b,cer}`（不入库）；`storePassword/keyPassword` 只在本地 `build-profile.signing.json5`。
- **签名校验**：`hap-sign-tool verify-app -inFile <signed.hap> -outCertChain /tmp/c.cer -outProfile /tmp/p.p7b` → `hap verify successed!`；profile 内 `bundle-name` 应为 `com.lyldeer.bilibiliPC`、`type` 为 `debug`。
- **hdc / 安装**：DSH 沙箱内 hdc 不可用（`hdc list targets` 为空）；真机安装/启动请在系统终端或 DevEco Run 里执行。
- 发布包校验：`v40.0.1.20261028.2-release.zip` 385,446,137 B，sha256 `5268fe3c994ec2ce48a999fd6b5029d9cb0e409b07c0395e2a6072e50cb3e1ac`；解压得到的 `ohos_hap` 中 `electron/libs/arm64-v8a/` 的 3 个 so 不入库，哈希见 `vendor/cpf/v40/manifest.json`。

## 七、GitCode 发行版附件（r42 起）

- Git tag 页面（Tag 页）的“下载”只有 GitCode 自动生成的 source zip/tar；HAP 等二进制必须建 **发行版（Release）** 并上传为附件。
- 前端/文档 API：`GET https://api.gitcode.com/api/v5/repos/{owner}/{repo}/releases/{tag}/upload_url?access_token=...&file_name=...` → 返回 `{url, headers}` → 对 `url` 发 `PUT`，**必须原样带返回的 headers**（`x-obs-meta-project-id` / `x-obs-acl` / `x-obs-callback` / `Content-Type`），上传成功后 OBS 回调登记为 attach 附件；`POST …/attach_files` 是 404，不存在。
- 创建发行版：`POST /api/v5/repos/{owner}/{repo}/releases`（JSON：`tag_name`/`name`/`body`/`target_commitish`），认证用 PAT（`Authorization: Bearer <token>` 或 `PRIVATE-TOKEN`）。PAT 在 `https://gitcode.com/setting/token-classic` 生成（仅显示一次，勿入库/文档/日志）。匿名 `upload_url` 返回 401。
- 上传大文件（~300MB）可能被网络中断（`curl: (56) Recv failure: Connection aborted`），脚本应重试（重新申请 upload_url）；OBS 预签名 URL 的 headers 一次性有效。`~/.dsh` 的 DSH 凭据不包含 GitCode PAT。
- 产物命名（主人约定）：`哔哩哔哩-<versionName>-signed.hap` / `哔哩哔哩-<versionName>-unsigned.hap`，与 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/` 同名。
- **发行版标题规则（主人 2026-12-27 改）**：只写版本号+轮次，如 `1.21.2.3101（r40）` / `1.21.2.3102（r42）` / `1.21.2.3103（r43）`；不要带 `哔哩哔哩 鸿蒙 PC …` 前缀（GitCode `PATCH /releases/{tag}` 的 body 不能为空，改名时需带原 body）。
- **latest.json 规则（r83，2026-12-31 起）**：客户端更新检查/下载**优先走静态 `latest.json`**（不占 API 额度）：`raw.gitcode.com/<owner>/<repo>/raw/main/latest.json`（主）→ `raw.githubusercontent.com/<owner>/<repo>/main/latest.json`（备，带 `t=` 破缓存）→ 失败才回退 GitCode API → GitHub API → 「前往仓库下载」（GitCode Releases 页）。每次发布/上传正式 signed HAP 后，必须同步更新仓库根 `latest.json`：`version/tag/releaseName/releaseDate/body(200~300字段落)/assetName/size/sha256/downloadUrl(GitCode CDN 直链)/releaseUrl` 以及 `github{tag,assetName(ASCII, GitHub 去中文前缀如 -1.21.2.3143-signed.hap),size,sha256,downloadUrl,releaseUrl}`；commit+push main。GitCode raw 对刚推送的新文件可能有几分钟 403「暂不支持预览」传播窗口，GitHub raw 即时可用，稍等复测。下载仍用 Release CDN（不占 API），大小+SHA-256 校验后才允许安装。
- **发行版 body / 更新日志规则（2026-12-31 起，主人要求；同日修订）**：release body 会直接作为客户端「发现新版本」弹窗的更新日志（更新器 `buildNews` 去掉 Markdown 标记后截 1200 字；弹窗 `white-space: pre-line`、无滚动/无高度上限）→ **按大众能理解的方式写、像市面上商用 App 的更新日志**：首行 `1.21.2.xxxx（rNN）更新内容`，下面 3~5 条 `·` 要点，只写用户可感知的变化（体验优化/问题修复/新功能），**不写技术实现和内部名词**（latest.json、API/限流、SHA-256、Release 列表、补丁名等），总长约 100~250 字；详细技术说明放 `docs/sessions/`。参考 3142 现行文案：`优化更新体验：检查更新更稳定，下载支持断点续传与自动校验` / `修复部分情况下一直提示「已是最新版本」的问题` / `设置新增「自动检查更新」开关与「状态栏沉浸」选项，界面和状态栏图标自动适配深浅色` / `精选页：修复双击暂停/播放时短暂出现其他视频声音的问题，单击可切换标题显示`。`POST /releases` 必须带 `"release_status":"latest"`（D-025），`PATCH /releases/{tag}` 需带 name/body/release_status。
- 发行版页：`https://gitcode.com/{owner}/{repo}/releases/tag/{tag}`；附件下载直链 `https://gitcode.com/{owner}/{repo}/releases/download/{tag}/{name}`（URL 编码中文），匿名 GET 302 到 file-cdn，Range 206。
- `POST /releases` 在 tag 已存在时直接挂到该 tag；若 tag 不存在则用 `target_commitish` 代建。上传后附件在 API `assets` 中 `type` 为 `attach`（源码包为 `source`）。

- **单窗口模式（r43 起）**：视频/直播/universal 不是新窗口，而是主窗（browser1/系统 id 固定）内的 BrowserView，preload 上报 `wid`=主窗系统 id；系统三键 `setWindowDecorHeight` 必须跟随当前 surface：首页 75 / 视频·直播·universal 48 / 小窗 55，右边距 22 / 17 / 12。主窗 preload 监听 `window/mainCoveredChange`（app.js `emitMainCoveredChange`）→ `/probe?event=singleSurface`；`WebAbility.decorHeightSig` 单独追踪高度（按钮可见性 111 不变时也要改）。
