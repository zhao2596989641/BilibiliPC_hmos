# STATUS · bilibili_PC 当前状态（唯一真相源）

> 最后更新：**2026-12-23 15:3x**（Phase 1：登录不刷新根因已定位为 `webContents.loadURL(同 URL)` 不重载；已打 fix(window-replace v1) 并构建 HAP，待主人验证）
> 修改规则：动过工程/版本/决策后立即更新本文件；过程细节放 `sessions/`。

## 一、当前阶段

**Phase 0 ✅ 完成**（2026-12-23）。**Phase 1（进行中）**：上游 v1.21.2-1 asar（未打补丁）已替换默认 app；主人真机验证：**启动、首页、播放正常**；发现 **登录完成后主窗口登录状态不刷新（需重启才显示）**。根因已定位（`[pcdiag]` 日志：事件送达、渲染层调用了 `window/replace`、主进程 handler 正常返回，但 `webContents.loadURL(同 URL 含 hash)` 不触发重载）；已打 `fix(window-replace v1)`（同 URL 改 `reload()`）+ 保留诊断 preload，构建新 HAP 待主人验证。

## 二、核心事实

| 项 | 值 |
|---|---|
| 项目目录 | `/storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC` |
| 包名 bundleName | `com.lyldeer.bilibiliPC`（不冲突；旧项目为 `com.bilibili.ohos_electron`） |
| 应用显示名 | `哔哩哔哩` |
| vendor | `lyldeer`（开发厂商名称，关于页面展示；可改） |
| 设备类型 | **仅 `2in1`**（electron/main、electron/ohosTest、web_engine、account_quick_login 的 module.json5 均已配置） |
| 版本 | `0.0.1` / versionCode `1000000` |
| SDK | compile 26.0.1 / target 26.0.0 / compatible 6.0.0(20)（沿用旧工程） |
| 目标内核 | CPF Electron **v40**：分支 `v40.1.0-openharmony` / 发布包 `v40.0.1`；Electron 40.1.0 / Chromium 144.0.7559.76 / Node 24.11.1 |
| 回退内核 | CPF Electron **v37**：分支 `v37.2.0-openharmony`（Chromium 138，官方标“维护中”） |
| 应用层 | `msojocs/bilibili-linux` **v1.21.2-1** 的原始 `app.asar`（79,069,690 B / 7,842 文件 / sha256 `33e69726…`，未打补丁；见 `vendor/asar/v1.21.2-1/manifest.json`） |
| 壳基线 | CPF v40 发布包内官方 `ohos_hap` **已导入**（electron / web_engine / account_quick_login），官方零补丁；so 在 `electron/libs/`（不入库，见 `vendor/cpf/v40/manifest.json`） |
| 发布包校验 | `v40.0.1.20261028.2-release.zip` 385,446,137 B；sha256 `5268fe3c994ec2ce48a999fd6b5029d9cb0e409b07c0395e2a6072e50cb3e1ac` |
| 构建（signed，Phase 1） | `devecocli build --product default --build-mode debug` 成功（55.7s）；`electron-default-signed.hap` **310,008,674 B**（sha256 待记）；HAP 内 `resources/resfile/resources/app.asar` sha256 = `33e69726…`；`hap-sign-tool verify-app` 通过 |
| 签名 | 已配置（主人 2026-12-22 在 DevEco 自动签名，写回 `build-profile.json5` 的 signingConfigs；材料在 `~/.ohos/config/default_bilibili_PC*.{p12,p7b,cer}`，不入库） |
| 签名构建 | `electron-default-signed.hap` 220,399,091 B（sha256 `6685aae3…`）；`hap-sign-tool verify-app` → `hap verify successed!`；profile: debug / bundle-name `com.lyldeer.bilibiliPC` |
| 设备验证 | Phase 0：✅ 默认 app 启动/加载网页正常。Phase 1（v1.21.2-1 asar）：✅ 启动/首页/播放正常；❌ **登录后状态不刷新**（需重启；详见 `docs/sessions/2026-12-23-phase1-login-refresh-issue.md`） |
| 当前构建（修复候选） | resfile `app.asar` = 上游 v1.21.2-1 + `fix(window-replace v1)`（main/app.js）+ 诊断 preload（bili-preload.js）；md5 `7274fe62…` / sha256 `2b7348ff…` / 79,072,745 B；上游原包备份 `/tmp/app.asar.upstream-v1.21.2-1`（sha256 `33e69726…`）；signed HAP 310,013,810 B |
| git | 本地 `main` 已推送远端 `gitcode`：`git@gitcode.com:zhao2596989641/BilibiliPC_hmos.git` |
| 旧仓库 | `../bilibili-electron-HarmonyOS`（根迁移提交 `c3b0b5a`，已推 gitcode；旧内容完整保留） |

## 三、已定方向（摘要，详见 DECISIONS / PLAN）

1. **方案 1**：Electron 应用 + CPF v40 + 以官方 v40 壳为基线的薄壳重建；不采用 ArkWeb（无法对接 CPF 内核、且等于另起炉灶）。
2. **不照搬旧壳 430 处 `fix/feat` 补丁**：按“业务必需 / 平台适配 / 历史绕过（丢弃）”分类后，只在新壳上重写必需功能。
3. **app.asar 尽量少 patch**：优先外移到 preload / 壳；必须 patch 的走补丁工具 + 断言验证。
4. **so 管控**：锁定版本 + manifest（来源/大小/sha256）；默认用 CPF 预编译 so，需要改内核时才从 CPF 源码构建；**so 不进 Git LFS**（旧仓配额已 1.6/2.0 GiB）。
5. **许可与上游**：LICENSE 与 linux 上游一致（MIT，Copyright (c) 2022 msojocs）；新项目基本重写，不涉及 5-Super-Rookie-5 项目内容，一切以 `msojocs/bilibili-linux` 为上游。
6. **签名**：由主人在 DevEco 中用自动签名完成（新包名需新签名，旧证书不通用）。
7. **平台限制显式处理**：OHOS `window.hide()/minimize()` 不通知 Chromium、`--disable-renderer-backgrounding` 不支持；后台/前台状态在壳与主进程里显式同步，不靠 preload guard 兜底。

## 四、待主人协助

- [x] **DevEco 自动签名**：已完成（2026-12-22 21:25）；
- [x] **真机安装启动**：已完成（2026-12-23 主人确认能正常加载网页）；
- [ ] Phase 1：安装**修复候选 HAP** 验证登录后状态立即刷新（先卸载清掉登录数据）：
  ```bash
  hdc uninstall com.lyldeer.bilibiliPC
  hdc install -r "/storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC/electron/build/default/outputs/default/electron-default-signed.hap"
  ```
  启动 → 登录 → 主窗应立刻显示已登录（无需重启）；也可顺便试登出是否立即刷新。若仍不刷新，导出 hilog，查 `[bpc] replaceWindowUrl` 与 `[pcdiag]` 行。

已确认（2026-12-21）：应用显示名 `哔哩哔哩`；vendor `lyldeer`；版本 `0.0.1` / versionCode `1000000`；应用分身保留（appClone / maxCount 5）；签名用 DevEco 自动签名；LICENSE 与 linux 上游一致（MIT，Copyright (c) 2022 msojocs），不涉及 5-Super-Rookie-5 项目内容。

## 五、Phase 0（✅ 完成）与 Phase 1（进行中）

Phase 0 全部通过：
- [x] 下载校验 CPF v40 发布包（sha256 `5268fe3c…`）；官方 `ohos_hap` 导入；
- [x] bundleName `com.lyldeer.bilibiliPC` / 显示名 `哔哩哔哩` / `deviceTypes ["2in1"]`；
- [x] DevEco 自动签名 + signed HAP 构建（220,399,091 B，`verify-app` 通过）；
- [x] 真机安装启动通过（默认 app 加载 `https://cn.bing.com`）。

Phase 1（进行中）：
- [x] 下载校验上游 `bilibili-asar-v1.21.2-1.tar.gz`（63,174,485 B，sha256 `337acdf7…`；GitHub 直连被截断，用 `ghfast.top` 镜像下全并校验一致）；
- [x] 上游 `app.asar`（+ `app.asar.unpacked` / `extensions` / `app-update.yml` / `transcribe.py`）放入 `web_engine/src/main/resources/resfile/resources/`；默认 app 归档到 `vendor/cpf/v40/default-app/`；
- [x] signed HAP 构建成功（310,008,674 B；HAP 内 asar sha256 一致；签名校验通过）；
- [x] `.node` 静态检查：7 个均为 N-API（`napi_register_module_v1` / `napi_*`）；平台/架构分别为 win-x64（keep_pc_alive、libnut-win32）、mac-universal（mission-control arm64+x64、libnut-darwin、permissions）、linux-x64 ELF（libnut-linux）；**无 OHOS/arm64 版本**，但仅在 `IS_WIN`/`IS_MAC` 或 mouse/keyboard 访问时才 require（启动阶段预计不加载）；
- [ ] 真机验证：启动/首页/播放已通过（2026-12-23）；登录后状态不刷新待修；暂停恢复/前后台/全屏/小窗待验；
- [ ] Go/No-Go 报告。
