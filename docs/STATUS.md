# STATUS · bilibili_PC 当前状态（唯一真相源）

> 最后更新：**2026-12-22 21:32**（Phase 0：官方壳导入 + 签名构建成功）
> 修改规则：动过工程/版本/决策后立即更新本文件；过程细节放 `sessions/`。

## 一、当前阶段

**Phase 0（进行中）**：已下载校验 CPF v40 发布包，官方 `ohos_hap` 壳已导入 `bilibili_PC`；主人在 DevEco 完成自动签名后，已构建默认 app 的 **signed HAP**（220,399,091 B，`hap-sign-tool verify-app` 通过，profile bundle-name=`com.lyldeer.bilibiliPC`）。**待真机安装启动验证**；当前无自研业务代码。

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
| 应用层 | `msojocs/bilibili-linux` 的 `app.asar`（旧仓当前基线 v1.21.1-1；新项目 Phase 1 取届时最新） |
| 壳基线 | CPF v40 发布包内官方 `ohos_hap` **已导入**（electron / web_engine / account_quick_login），官方零补丁；so 在 `electron/libs/`（不入库，见 `vendor/cpf/v40/manifest.json`） |
| 发布包校验 | `v40.0.1.20261028.2-release.zip` 385,446,137 B；sha256 `5268fe3c994ec2ce48a999fd6b5029d9cb0e409b07c0395e2a6072e50cb3e1ac` |
| 构建（unsigned） | `devecocli build --product default --build-mode debug` 成功（1m23s）；产物 `electron/build/default/outputs/default/electron-default-unsigned.hap`（218,784,484 B） |
| 签名 | 已配置（主人 2026-12-22 在 DevEco 自动签名，写回 `build-profile.json5` 的 signingConfigs；材料在 `~/.ohos/config/default_bilibili_PC*.{p12,p7b,cer}`，不入库） |
| 签名构建 | `electron-default-signed.hap` 220,399,091 B（sha256 `6685aae3…`）；`hap-sign-tool verify-app` → `hap verify successed!`；profile: debug / bundle-name `com.lyldeer.bilibiliPC` |
| 设备验证 | 未开始：已给主人 `hdc install -r` 命令，待主人自行安装并反馈启动结果（hdc 需系统终端/DevEco，DSH 沙箱不可用） |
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

- [x] **DevEco 自动签名**：已完成（2026-12-22 21:25，`build-profile.json5` 已写入 signingConfigs，签名材料在 `~/.ohos/config/`）；
- [ ] **真机安装启动**：主人自行安装：
  ```bash
  hdc install -r "/storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC/electron/build/default/outputs/default/electron-default-signed.hap"
  ```
  启动（可选）：`hdc shell aa start -a EntryAbility -b com.lyldeer.bilibiliPC`；安装/启动后反馈结果。

已确认（2026-12-21）：应用显示名 `哔哩哔哩`；vendor `lyldeer`；版本 `0.0.1` / versionCode `1000000`；应用分身保留（appClone / maxCount 5）；签名用 DevEco 自动签名；LICENSE 与 linux 上游一致（MIT，Copyright (c) 2022 msojocs），不涉及 5-Super-Rookie-5 项目内容。

## 五、Phase 0 进度

- [x] 下载并校验 CPF v40 发布包（385,446,137 B；sha256 `5268fe3c…`）；
- [x] 官方 `ohos_hap` 导入（electron / web_engine / account_quick_login；官方文件零改动，仅改 bundleName/label/2in1/SDK 字段）；
- [x] bundleName → `com.lyldeer.bilibiliPC`、deviceTypes → `["2in1"]`；
- [x] 未签名 HAP 构建成功（默认 app，`electron-default-unsigned.hap`，209 MB）；HAP 内已核对 bundleName/versionName/versionCode/vendor/deviceTypes/3 个 so/默认 app；
- [x] DevEco 自动签名（主人完成，2026-12-22 21:25）；
- [x] 签名 HAP 构建成功（220,399,091 B）+ `hap-sign-tool verify-app` 通过 + HAP 内 bundleName/版本/2in1/so/默认 app 复核；
- [ ] 真机安装 + 启动 + 主窗口验证（主人自行安装，已给命令）；
- [ ] Phase 0 报告收尾（待真机结果）。
