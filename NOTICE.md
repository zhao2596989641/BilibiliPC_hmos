# NOTICE · 第三方组件与参考来源

本仓库（`bilibili_PC`）是**非官方**的哔哩哔哩鸿蒙 PC 客户端重建工程，与哔哩哔哩官方无关。
核心思路来自以下 MIT / 开源项目；**当前阶段尚未导入上游代码或二进制**，后续导入时按本文件保留全部版权与许可声明。

## 一、计划依赖 / 参考的上游

| 项目 | 许可 | 在本仓库中的角色（计划） |
|---|---|---|
| [CPF-Electron/Electron](https://gitcode.com/CPF-Electron/Electron) | MIT（Electron 上游许可） | 鸿蒙化 Electron 运行时（`libelectron.so`、`libadapter.so`、`libffmpeg.so`）与官方 `ohos_hap` 壳基线（v40 为目标，v37 为回退候选） |
| [CPF-Chromium/chromium](https://gitcode.com/CPF-Chromium/chromium) | BSD-3-Clause 等 Chromium 许可 | Chromium 144 OpenHarmony 源码（仅在需要自编译内核时使用） |
| [msojocs/bilibili-linux](https://github.com/msojocs/bilibili-linux) | MIT | 哔哩哔哩 PC Electron 应用上游（`app.asar`、注入层工具）；新项目以届时最新 release 为准 |
| [Electron](https://github.com/electron/electron) / [Chromium](https://www.chromium.org/) / [Node.js](https://nodejs.org/) | MIT / BSD-3-Clause 等 | 运行时内核组件（含于 CPF Electron 中） |
| [5-Super-Rookie-5/bilibili-electron-HarmonyOS](https://github.com/5-Super-Rookie-5/bilibili-electron-HarmonyOS) | MIT（Copyright (c) 2025 5superrookie5） | 旧鸿蒙壳的原始版本；新项目仅作历史参考，不直接继承其 430 处修补 |
| 旧仓库 `Bilibili_hmos_PC`（`../bilibili-electron-HarmonyOS`） | MIT（msojocs / 5superrookie5 / zhao2596989641） | 旧实现与经验/工具参考；保留不删 |
| OpenHarmony / HarmonyOS SDK / ArkTS / DevEco | Apache-2.0 等 | 系统 API、构建工具链 |

## 二、参考文档（不直接含代码）

- CPF《Electron鸿蒙化指导文档》《API 文档》（1308 个 API）、《CPF-Electron 社区版路线图（2027）》。
- HarmonyOS 官方文档（ArkWeb、窗口、后台/能效、Share Kit、应用接续等），通过鸿蒙开发者文档知识库检索。

## 三、版权声明

- 哔哩哔哩客户端版权归上海宽娱数码科技有限公司所有。
- 本项目不包含任何官方授权；若相关方认为不妥，请联系维护者处理。
- 使用本项目产生的一切问题（账号、数据、设备等）由使用者自行承担，维护者不负责。

## 四、仓库自有内容

本仓库新增的文档、脚本、壳功能代码与补丁，按 [LICENSE](LICENSE)（MIT）授权（待主人确认）。
