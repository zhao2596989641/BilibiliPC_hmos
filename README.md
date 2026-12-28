# bilibili_PC · 哔哩哔哩鸿蒙 PC 版（全新重建，非官方）

> 以 **Electron（CPF Electron v40）** 为运行时、以 **CPF 官方 `ohos_hap` 壳为基线** 重新搭建的哔哩哔哩鸿蒙 PC（2in1）客户端。
> 目标是长期可维护、可掌控、可稳定升级；**尽可能复刻哔哩哔哩 Windows 端（Electron）的表现**，在此之上再加鸿蒙特色小功能（碰一碰、接续等）。

⚠️ **非官方项目**，与哔哩哔哩官方无关。客户端本体版权归上海宽娱数码科技有限公司所有；许可与第三方声明见 [LICENSE](LICENSE) 与 [NOTICE.md](NOTICE.md)。

> 📌 **当前阶段（2026-12-28，r64 · 平板顶部避让 r63 修正：不用 window status 判全屏 + 窗口矩形事件带状态栏 inset · 1.21.2.3124）**：**版本 1.21.2.3124 / versionCode 102103124**；r63 平板实测仍无效——核对 r63 日志（`/tmp/pad-hilog.txt` 19:29）发现 r63 实际没测到 top=82：主窗启动即 `WindowStatusType.FULL_SCREEN(1)`（非自由窗口默认状态），r63 `applyPadWindowRect` 把它当「视频全屏」→ 三次 `applyRect top=0 h=1840 fs=1` 全是全窗；唯一带 inset 的 `OnWindowInitSize(drawableTop=82,h=1758)` 又被 widget 创建后回放的 pending 全窗 rect/size 事件（windowSizeChange/windowRectChange/WINDOW_SHOWN 回调）覆盖成全窗（Chromium 视口 1318×866）。r64：① `WebAbility.padTopInset(windowClass)`（平板+普通模式且视频全屏独立标志 `AppStorage.bpcPadFs_<xcomponentId>`≠1 → TYPE_SYSTEM 高度 82px，否则 0）；`applyPadWindowRect(windowClass)` 去 status 参数；② windowSizeChange/windowRectChange/windowEvent(WINDOW_SHOWN) 的 `OnWindowSizeChange`/`OnWindowRectChange` 统一 `top += inset, height -= inset`（启动 pending 回放的也是 top=82/h=1758）；③ `AppWindowAdapter.applyPadTopRect` 写 `AppStorage.bpcPadFs_<xcompId>=full?1:0`（`setFullscreen`→1 top=0 铺满 / `unMaximize`→0 top=82 恢复）；④ loadContent 前初始化 `bpcPadFs=0`，删 r62 无消费方的 `storage.bpcFsActive`；日志 `[pad-top] applyRect … inset=`；asar 不变 `52b25866…`/79,245,921 B/50 补丁；signed HAP **309,088,997 B**（sha256 `6f0de04c…`）、unsigned **307,463,391 B**（`527627c9…`），在 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3124-{signed,unsigned}.hap`；**未上传发行版（待平板验证）**；详见 [docs/sessions/2026-12-28-r64-pad-top-native-rect-fix.md](docs/sessions/2026-12-28-r64-pad-top-native-rect-fix.md)。
> 旧项目保留在同级 [`../bilibili-electron-HarmonyOS`](../bilibili-electron-HarmonyOS)（已独立为旧仓库根），只作参考与回退，不再在新项目里继续缝补。

---

## 一、已定方向（一句话）

**Electron 应用（上游 app.asar 尽量不动）+ CPF Electron v40（Electron 40 / Chromium 144 / Node 24.11.1）+ 以 CPF 官方 v40 `ohos_hap` 为基线的薄壳重建**。
不选 ArkWeb：ArkWeb 是系统 Web 组件、鸿蒙不支持第三方 WebView 内核，无法配 CPF 内核；且 B 站 Electron 主进程依赖（212 个 IPC、窗口/托盘/协议/会话/本地服务等）用 ArkWeb 等于全部重写成 ArkTS 新客户端，违背“复刻 Windows 表现、不另起炉灶”。

---

## 二、项目基本信息

| 项 | 值 |
|---|---|
| 工程目录 | `codes/bilibili_PC` |
| 包名（bundleName） | `com.lyldeer.bilibiliPC`（旧项目为 `com.bilibili.ohos_electron`，不冲突） |
| 应用显示名 | `哔哩哔哩` |
| 设备类型 | **`2in1` + `tablet`**（2026-12-27 r45 由「仅 2in1」改为 2in1 + tablet；四个 module.json5 同步） |
| SDK（沿用旧工程） | compile 26.0.1 / target 26.0.0 / compatible 6.0.0(20) |
| 版本 | **`1.21.2.3111`** / versionCode `102103111`（… → r50 3110 → r51 3111；规则见 D-016） |
| 签名 | 主人已在 DevEco 自动签名；r38 起 signingConfigs 不入库（本地 `build-profile.signing.json5` + `python3 scripts/build-signed.py`，见 PLAYBOOK §五） |
| 目标内核 | CPF Electron **v40**（`v40.1.0-openharmony` / 发布包 `v40.0.1`） |
| 回退内核候选 | CPF Electron **v37**（`v37.2.0-openharmony`，官方 README 标注维护中） |
| 应用层 | `msojocs/bilibili-linux` **v1.21.2-1** `app.asar`（原包 79,069,690 B / sha256 `33e69726…`）+ **37 个**本地补丁（`f6192e9f…` / 79,206,817 B，截至 r51；见 manifest 与 STATUS 当前构建行） |
| 旧仓库 | `../bilibili-electron-HarmonyOS`（根迁移提交 `c3b0b5a`） |

> 真机安装/启动由主人执行（DSH 沙箱内 hdc 不可用）；命令见 [docs/STATUS.md](docs/STATUS.md) §四。

---

## 三、文档入口（新项目独立文档体系）

| 文档 | 内容 |
|---|---|
| [docs/STATUS.md](docs/STATUS.md) | 当前状态唯一真相源（阶段 / 基线 / 待确认 / 下一步） |
| [docs/PLAN.md](docs/PLAN.md) | 方向、选型依据、分阶段路线与验收 |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | 架构分层、壳策略、app.asar 策略、so 管控、回归清单 |
| [docs/DECISIONS.md](docs/DECISIONS.md) | 已定决策记录（ADR） |
| [docs/TASKS.md](docs/TASKS.md) | 待办清单（含待主人确认项） |
| [docs/UPSTREAM.md](docs/UPSTREAM.md) | 上游版本与链接（CPF / bilibili-linux） |
| [docs/PLAYBOOK.md](docs/PLAYBOOK.md) | 环境与踩坑速查（精简版，详细见旧仓） |
| [docs/LOGBOOK.md](docs/LOGBOOK.md) | 活动流水账 |
| [docs/sessions/](docs/sessions/) | 每轮详细过程（r30–r43 按轮记录；发布记录见 r40/r42/r43） |
| [docs/reports/r38-permissions.md](docs/reports/r38-permissions.md) | module.json5 26 项权限逐项保留理由与 r38 修正记录 |
| [docs/sessions/2026-12-27-r43-single-decor.md](docs/sessions/2026-12-27-r43-single-decor.md) | 最近一轮修复（r43 单窗口模式系统三键位置对齐）+ GitCode 发行版发布记录 |

---

## 四、目录结构（当前）

```
bilibili_PC/
├── AppScope/                 应用配置（bundleName com.lyldeer.bilibiliPC / 显示名 哔哩哔哩 / 版本 1.21.2.3103）
├── electron/                 entry 模块（CPF v40 官方 ohos_hap 基线；libs/ 下 3 个 so 不入库）
├── web_engine/               HAR 模块（CPF v40 官方基线；resfile/resources 放上游 B 站 app.asar 等，不入库）
├── account_quick_login/      HAR 模块（CPF v40 官方基线，华为账号快捷登录）
├── docs/                     文档中枢
├── vendor/cpf/v40/           CPF v40 来源与 so 哈希 manifest（另含默认 app 归档）
├── vendor/asar/v1.21.2-1/    上游 B 站 app.asar 来源/哈希 manifest
├── scripts/                  build-signed.py（带本地签名构建）/ fetch-asar.sh / verify_asar.py
├── tools/                    gather-logs.sh / perf-report.py / patch_asar.py / read_asar.py
├── logs/                     真机日志（不入库）
├── hvigor/ hvigorfile.ts     构建配置
├── build-profile.json5       工程配置（deviceTypes=2in1；不含 signingConfigs，本地签名放被忽略的 build-profile.signing.json5）
└── oh-package.json5          工程包信息
```

> 模块代码以 CPF v40 官方 `ohos_hap` 为基线，之后按轮次叠加了本地壳改动（r30–r38，见 `docs/sessions/` 与 `docs/STATUS.md`）；`app.asar` 叠加 31 个可重放补丁（`patches/`，截至 r43）。`electron/libs/` 的 so 被 `.gitignore` 忽略，来源/哈希见 `vendor/cpf/v40/manifest.json`。构建命令见 `docs/PLAYBOOK.md` §五（带签名用 `python3 scripts/build-signed.py`）。

---

## 五、许可证

仓库自有内容（文档、脚本、壳功能代码与补丁）按 [LICENSE](LICENSE) 的 **MIT + NO CLAUDE License（MITNC-1.0，SPDX `LicenseRef-MITNC-1.0`）** 授权：对所有人（Anthropic, PBC 及其关联方、代表与相关自动化系统除外）提供 MIT 式的使用、修改、分发、再许可与销售权利，并明确保留文本与数据挖掘权利。该协议是 source-available（非 OSI 认可开源许可）。第三方与上游（`msojocs/bilibili-linux`、CPF/Electron/Chromium 等）仍保留各自原始许可（MIT/BSD/Apache 等），详见 [NOTICE.md](NOTICE.md)；上游 `bilibili-linux` 的 MIT 文本留存于 [LICENSES/msojocs-bilibili-linux-MIT.txt](LICENSES/msojocs-bilibili-linux-MIT.txt)。

---

## 六、鸣谢 / Acknowledgements

本项目建立在以下开源工作之上，特此致谢：

- **[msojocs/bilibili-linux](https://github.com/msojocs/bilibili-linux)**（MIT，Copyright (c) 2022 msojocs）—— 哔哩哔哩 PC 客户端 Electron 上游。本项目直接使用其 `app.asar`（v1.21.2-1）与注入层工具，在其上做薄壳与少量可重放补丁（`patches/`）。感谢 msojocs 的长期维护。
- **[5-Super-Rookie-5/bilibili-electron-HarmonyOS](https://github.com/5-Super-Rookie-5/bilibili-electron-HarmonyOS)**（MIT，Copyright (c) 2025 5superrookie5，作者 sunshuyu）—— 早期的「哔哩哔哩 Electron 鸿蒙版」工程壳（停更于 `27dd60f`）。本项目的旧壳工程（`../bilibili-electron-HarmonyOS`）即源自它的工程壳；新项目中部分鸿蒙特性壳层代码/资源参考自旧壳。感谢原作者的早期拓荒。
- **[CPF-Electron/Electron](https://gitcode.com/CPF-Electron/Electron)**、**[CPF-Chromium/chromium](https://gitcode.com/CPF-Chromium/chromium)**（MIT / BSD-3-Clause 等）—— 鸿蒙化 Electron 运行时（`libelectron.so` 等）与官方 `ohos_hap` 壳基线。
- **[Electron](https://github.com/electron/electron)** / **[Chromium](https://www.chromium.org/)** / **[Node.js](https://nodejs.org/)**、**OpenHarmony / HarmonyOS SDK / ArkTS / DevEco Studio** —— 运行时内核与工具链。
- **哔哩哔哩（bilibili）官方 PC 客户端** —— 本项目是非官方移植，界面与交互以官方客户端为参照。

相关许可原文与第三方声明：[LICENSE](LICENSE)、[NOTICE.md](NOTICE.md)、[LICENSES/msojocs-bilibili-linux-MIT.txt](LICENSES/msojocs-bilibili-linux-MIT.txt)、[LICENSES/5superrookie5-bilibili-electron-HarmonyOS-MIT.txt](LICENSES/5superrookie5-bilibili-electron-HarmonyOS-MIT.txt)。
