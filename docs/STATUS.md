# STATUS · bilibili_PC 当前状态（唯一真相源）

> 最后更新：**2026-12-23 16:1x**（Phase 2：P2-0 IS_OHOS 主人回归通过；**P2-1 AVSession 播控精简重建已构建，待主人真机验收**）
> 修改规则：动过工程/版本/决策后立即更新本文件；过程细节放 `sessions/`。

## 一、当前阶段

**Phase 0 ✅ 完成**。**Phase 1 ✅ Go**（2026-12-23）：上游 v1.21.2-1 asar + `fix(window-replace v1)`；真机验证 **启动、登录（立即刷新）、首页、点视频、播放、全屏、小窗** 通过；**暂停几分钟恢复 / 前后台切换仍待主人验收**（不阻塞）。7 个 `.node` 静态检查：全为 N-API、无 OHOS/arm64 版本但条件加载（启动未见异常）。报告：[PHASE1-GoNoGo.md](reports/PHASE1-GoNoGo.md)。**Phase 2（壳功能重建）进行中**：P2-X 旧壳 477 处补丁分类清单完成（`docs/reports/PHASE2-shell-feature-inventory.md`）；P2-0 `feat(is-ohos v1)` 主人回归通过；**P2-1 AVSession/媒体播控** 按“精简重建”落地（新 ArkTS `MediaSessionAdapter.ets` + preload 媒体桥 + `window/sendKey` IPC），已构建 signed HAP，**待主人真机验收播控中心**。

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
| 设备验证 | Phase 0：✅ 默认 app 启动/加载网页正常。Phase 1（v1.21.2-1 asar）：✅ 启动/登录（修复后立即刷新）/首页/播放/全屏/小窗。Phase 2：P2-0 `feat(is-ohos v1)` 主人回归通过（2026-12-23：启动/登录/首页/播放/全屏/小窗无回归，三键/主题/托盘/阴影未见异常）；P2-1 播控待验收 |
| 当前构建（P2-1） | resfile `app.asar` = 上游 v1.21.2-1 + `fix(window-replace v1)`（main/app.js）+ `feat(is-ohos v1)`（index.js）+ `feat(media-bridge v1)`（main/assets/bili-preload.js 末尾追加 28,106 B）+ `feat(sendkey v1)`（index.js 末尾 `window/sendKey`）；相对上游仅 **3 个文件**变化（index.js / main/app.js / main/assets/bili-preload.js）；md5 `af78193be7c2a664220ed8d7610739cd` / sha256 `48e480568dcd18de5d75357d52d4aa848448db84ce7ca3fc94f524368dac6015` / 79,098,737 B；signed HAP `electron-default-signed.hap` **310,122,721 B**（sha256 `e171edb4ba42714897bb211dffa85460c79f5eff374eb9fa2dac11e6c5f35241`，HAP 内 asar 已核对）；补丁备份在 `/tmp/bpc-backups/`（临时）；上游原包备份 `/tmp/app.asar.upstream-v1.21.2-1`；记录见 `vendor/asar/v1.21.2-1/manifest.json` 的 `local_build` |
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

## 四、待主人协助 / 待验收

- [x] **DevEco 自动签名**：已完成（2026-12-22 21:25）；
- [x] **真机安装启动**：已完成（2026-12-23）；
- [x] **登录后状态不刷新**：已修复（`fix(window-replace v1)`），主人 2026-12-23 验证通过；
- [ ] **待验收 P1**：暂停几分钟后恢复播放、切后台/回前台（不阻塞；可与 P2-1 一起测）。
- [ ] **待验收 P2-1（系统播控中心）**：播放视频后系统播控/媒体卡片显示标题、封面、进度；播放/暂停、上一集/下一集、±15s、拖条、点卡片拉起应用主窗；换视频/切集后标题封面刷新；主窗 hover 预览不串台。当前 HAP **310,122,721 B**（asar md5 `af78193b…`）。
- 安装命令（同签名覆盖安装即可）：
  ```bash
  hdc install -r "/storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC/electron/build/default/outputs/default/electron-default-signed.hap"
  ```
  验证后如异常，导出 hilog 到 `codes/bilibili_PC/logs/`，并告知现象与时间点。

已确认（2026-12-21）：应用显示名 `哔哩哔哩`；vendor `lyldeer`；版本 `0.0.1` / versionCode `1000000`；应用分身保留（appClone / maxCount 5）；签名用 DevEco 自动签名；LICENSE 与 linux 上游一致（MIT，Copyright (c) 2022 msojocs），不涉及 5-Super-Rookie-5 项目内容。

## 五、Phase 0（✅ 完成）与 Phase 1（✅ Go）

Phase 0 全部通过：
- [x] 下载校验 CPF v40 发布包（sha256 `5268fe3c…`）；官方 `ohos_hap` 导入；
- [x] bundleName `com.lyldeer.bilibiliPC` / 显示名 `哔哩哔哩` / `deviceTypes ["2in1"]`；
- [x] DevEco 自动签名 + signed HAP 构建（220,399,091 B，`verify-app` 通过）；
- [x] 真机安装启动通过（默认 app 加载 `https://cn.bing.com`）。

Phase 1（✅ Go，2026-12-23）：
- [x] 下载校验上游 `bilibili-asar-v1.21.2-1.tar.gz`（63,174,485 B，sha256 `337acdf7…`）；
- [x] 上游 `app.asar` + 配套资源放入 resfile；默认 app 归档到 `vendor/cpf/v40/default-app/`；
- [x] 真机：启动/首页/点视频/播放/全屏/小窗通过；登录后状态不刷新已修复（`fix(window-replace v1)`，同 URL 改 `reload()`）；
- [x] `.node` 静态检查（7 个 N-API，条件加载，无 OHOS/arm64 版本；启动日志无加载报错）；
- [x] Phase 1 Go/No-Go 报告：[docs/reports/PHASE1-GoNoGo.md](reports/PHASE1-GoNoGo.md)；
- [ ] 待验收：暂停几分钟恢复、切后台/回前台（主人后续测）。

Phase 2（开始）：
- [x] P2-X 旧壳 **477** 处补丁分类迁移表 + 官方 v40 壳差距清单：[docs/reports/PHASE2-shell-feature-inventory.md](reports/PHASE2-shell-feature-inventory.md)；
- [x] P2-0 `feat(is-ohos v1)`：已打并构建；主人 2026-12-23 回归通过（启动/登录/首页/播放/全屏/小窗无回归；三键/主题/托盘/阴影未见异常）；
- [~] P2-1 AVSession/媒体播控：**精简重建**已落地并构建（待真机验收）——新 `web_engine/src/main/ets/adapter/MediaSessionAdapter.ets`（AVSession 会话/命令/元数据/封面 + 本地 HTTP 媒体桥 keep-alive/长轮询，40,438 B）；`patches/features/2026-12-23-media-bridge/`（preload 末尾追加 28,106 B 精简桥段）；`patches/features/2026-12-23-sendkey/`（index.js 末尾 `window/sendKey` IPC，供上一集/下一集注入真实按键）；`patches/apply_patch.py` 新增 append 模式；详见 `docs/sessions/2026-12-23-p2-1-avsession.md`；
- [ ] P2-2 接续/分享（先验证 v40 自带 ShareAdapter/ContinueAbility，再补定制）；
- [ ] P2-3 剪贴板/截图/快捷栏/弹窗；
- [ ] P2-4 窗口/三键/托盘/主题/深色开屏/preload 注入；
- [ ] P2-5 应用分身/下载通知/广告屏蔽/播放自愈（与 Phase 3 收敛一起）。
