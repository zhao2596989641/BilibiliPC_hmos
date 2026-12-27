# NOTICE · 第三方组件与参考来源

本仓库（`bilibili_PC`）是**非官方**的哔哩哔哩鸿蒙 PC 客户端重建工程，与哔哩哔哩官方无关。
本项目为**基本重写**：应用层基于 linux 上游 [`msojocs/bilibili-linux`](https://github.com/msojocs/bilibili-linux) 构建；壳层以 CPF v40 官方 `ohos_hap` 为基线，其中部分鸿蒙特性功能（碰一碰/分享/接续、托盘、快捷栏等）移植或参考自旧壳工程——旧壳的工程壳源自 [`5-Super-Rookie-5/bilibili-electron-HarmonyOS`](https://github.com/5-Super-Rookie-5/bilibili-electron-HarmonyOS)（MIT，Copyright (c) 2025 5superrookie5）。完整致谢见 [README.md](README.md) 的「六、鸣谢 / Acknowledgements」一节。
截至 r41（2026-12-27）已导入 CPF Electron v40 官方 `ohos_hap` 壳与上游 `msojocs/bilibili-linux` v1.21.2-1 的 `app.asar`（大文件不入库，由 `vendor/` 下 manifest 记录来源与哈希）；本文件所列版权与许可声明适用于已导入部分。

## 一、依赖 / 参考的上游

| 项目 | 许可 | 在本仓库中的角色（计划） |
|---|---|---|
| [msojocs/bilibili-linux](https://github.com/msojocs/bilibili-linux) | **MIT**（Copyright (c) 2022 msojocs） | 哔哩哔哩 PC Electron 应用上游（`app.asar`、注入层工具）；本项目唯一直接上游，新项目以届时最新 release 为准 |
| [5-Super-Rookie-5/bilibili-electron-HarmonyOS](https://github.com/5-Super-Rookie-5/bilibili-electron-HarmonyOS) | **MIT**（Copyright (c) 2025 5superrookie5） | 早期鸿蒙 Electron 工程壳（停更 `27dd60f`）。本项目的旧壳工程即源自它的工程壳；新壳中碰一碰/分享/接续（`ContinuationShareAdapter`、`ShareMetaService`）、快捷栏（`QuickBarTasks`）、托盘菜单/图标、preload 注入片段等移植或参考自旧壳。MIT 全文：[LICENSES/5superrookie5-bilibili-electron-HarmonyOS-MIT.txt](LICENSES/5superrookie5-bilibili-electron-HarmonyOS-MIT.txt) |
| [CPF-Electron/Electron](https://gitcode.com/CPF-Electron/Electron) | MIT（Electron 上游许可） | 鸿蒙化 Electron 运行时（`libelectron.so`、`libadapter.so`、`libffmpeg.so`）与官方 `ohos_hap` 壳基线（v40 为目标，v37 为回退候选） |
| [CPF-Chromium/chromium](https://gitcode.com/CPF-Chromium/chromium) | BSD-3-Clause 等 Chromium 许可 | Chromium 144 OpenHarmony 源码（仅在需要自编译内核时使用） |
| [Electron](https://github.com/electron/electron) / [Chromium](https://www.chromium.org/) / [Node.js](https://nodejs.org/) | MIT / BSD-3-Clause 等 | 运行时内核组件（含于 CPF Electron 中） |
| OpenHarmony / HarmonyOS SDK / ArkTS / DevEco | Apache-2.0 等 | 系统 API、构建工具链 |

## 二、参考文档（不直接含代码）

- CPF《Electron鸿蒙化指导文档》《API 文档》（1308 个 API）、《CPF-Electron 社区版路线图（2027）》。
- HarmonyOS 官方文档（ArkWeb、窗口、后台/能效、Share Kit、应用接续等），通过鸿蒙开发者文档知识库检索。

## 三、版权声明

- 哔哩哔哩客户端版权归上海宽娱数码科技有限公司所有。
- 本项目不包含任何官方授权；若相关方认为不妥，请联系维护者处理。
- 使用本项目产生的一切问题（账号、数据、设备等）由使用者自行承担，维护者不负责。

## 四、仓库自有内容

本仓库新增的文档、脚本、壳功能代码与补丁，按 [LICENSE](LICENSE) 的 **MIT + NO CLAUDE License（MITNC-1.0，SPDX `LicenseRef-MITNC-1.0`）** 授权：对非 Excluded Party（Anthropic, PBC 及其关联方/代表/相关自动化系统除外）给予 MIT 式自由使用、修改、分发、再许可与销售权利，并明确保留文本与数据挖掘权利；该协议为 source-available（非 OSI 认可开源许可）。

上游与第三方（`msojocs/bilibili-linux` app.asar、`5-Super-Rookie-5/bilibili-electron-HarmonyOS` 壳层代码、CPF 官方壳/运行时、Electron/Chromium/Node、HarmonyOS SDK 等）仍按各自原有许可（MIT / BSD-3-Clause / Apache-2.0 等）授权，不受本仓库根 LICENSE 变更影响；上游 MIT 文本留存于 [LICENSES/msojocs-bilibili-linux-MIT.txt](LICENSES/msojocs-bilibili-linux-MIT.txt) 与 [LICENSES/5superrookie5-bilibili-electron-HarmonyOS-MIT.txt](LICENSES/5superrookie5-bilibili-electron-HarmonyOS-MIT.txt)。
