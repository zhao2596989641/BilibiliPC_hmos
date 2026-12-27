# 2026-12-27 · 文档核对 + 鸣谢/许可声明更正（5-Super-Rookie-5 壳与 msojocs 上游）

> 基线：r43 `c5d241f`（版本 1.21.2.3103 / 102103103；asar `aad30f63…` / 79,204,060 B；signed HAP 310,566,772 B）。
> 主人 15:16：「检查一下 readme 之类的 docs 有啥差错没；这个项目是不是借用了部分 super 那个项目的壳子的代码，还有上游 linux 的代码，这些要在 readme 里写上鸣谢」。
> 本批仅改文档 / 许可声明，**无代码、无 asar、无 HAP 改动**（版本仍 1.21.2.3103）。

## 1. 是否借用了 5-Super-Rookie-5（super）壳代码？——是（经旧壳）

- 旧仓 `../bilibili-electron-HarmonyOS/docs/UPSTREAM.md` 上游链：`msojocs/bilibili-linux → 5-Super-Rookie-5/bilibili-electron-HarmonyOS（只取工程壳，停更 27dd60f）→ 旧仓`。旧仓 `LICENSE` 含 `Copyright (c) 2025 5superrookie5`、`Copyright (c) 2022 msojocs`。
- 新项目壳层功能多处「移植旧壳」（旧仓 docs/sessions/2026-12-24-p2-4bcd-tray.md 等）：`ContinuationShareAdapter.ets`（新旧同 30,665 B）、`ShareMetaService.ets`、`QuickBarTasks.ets`、`StatusBarManager.ets` 托盘菜单/tray 图标（`tray_white/black.png`）、preload 注入片段（media-bridge / theme）、`shortcuts_config.json`。这些源出旧壳 → 间接源自 5-Super-Rookie-5 工程壳。
- 现状：新仓 `NOTICE.md` 写「不涉及 5-Super-Rookie-5 项目的内容」、DECISIONS D-009/D-011、STATUS §三/§四、TASKS §一 同述 → **与事实不符，且旧仓 MIT 要求的版权声明在新仓未保留**（r40 前 LICENSE 有、r38 前；后来 LICENSE 变 MITNC 只写 2026 zhao2596989641）。

## 2. 修正内容

| 文件 | 改动 |
|---|---|
| `README.md` | 新增 **§六 鸣谢 / Acknowledgements**：致谢 msojocs/bilibili-linux（MIT，app.asar 上游）、**5-Super-Rookie-5/bilibili-electron-HarmonyOS**（MIT，Copyright (c) 2025 5superrookie5，旧壳工程壳来源，列明移植项）、CPF-Electron/Chromium、Electron/Chromium/Node、OpenHarmony/HarmonyOS SDK、官方客户端参照；附 LICENSE/NOTICE/LICENSES 链接。同时修正过时数值：版本 1.21.2.3101→**1.21.2.3103**/102103103；应用层 30→**31 补丁**、6c4253d7→**aad30f63…**/79,204,060 B；目录结构 AppScope 0.0.1→1.21.2.3103；sessions r30–r38→r30–r43；补 r43 session 入口链接。 |
| `NOTICE.md` | 删「不涉及 5-Super-Rookie-5 项目的内容」；改为承认旧壳来源并链 README 鸣谢；上游表格新增 `5-Super-Rookie-5/bilibili-electron-HarmonyOS` 行（MIT + 移植项 + 许可文件）；§四 加 5superrookie5 MIT 文本引用。 |
| `LICENSES/5superrookie5-bilibili-electron-HarmonyOS-MIT.txt` | 新增（MIT 全文，Copyright (c) 2025 5superrookie5）。 |
| `docs/STATUS.md` | §三 item5 / §四「已确认」两处「不涉及 5-Super-Rookie-5」更正为 → 已承认并附 MIT；「收尾状态」行改成时间线（r38 当时 → r39 维护期 → r40/41/42/43），不再把 r38 写成「当前构建」。 |
| `docs/README.md` | 删掉前后三份互相矛盾的「当前状态」段（r40/r39/r38 残留），合并为一条 r43 现状；补 reports/NOTICE/LICENSES 行；示例 session 改 r43。 |
| `docs/ARCHITECTURE.md` | 实施进度 r38→r43；30 补丁/6c4253d7/79,203,059 B → **31 补丁/aad30f63…/79,204,060 B**；补旧壳来源说明。 |
| `docs/UPSTREAM.md` | 「最后核对」改 r43（31 补丁 / aad30f63… / 79,204,060 B）；「新项目采用」行同步；新增「早期壳来源（参考/致谢）」行。 |
| `docs/DECISIONS.md` | 新增 **D-018**：致谢/许可声明更正（承认旧壳与上游；更正 D-009/D-011 中「不涉及 5-Super-Rookie-5」表述）。 |
| `docs/TASKS.md` | §一 许可证行更正（承认旧壳来源 + MIT + D-018）。 |
| `docs/LOGBOOK.md` | 本批一行。 |

## 3. 说明

- `docs/sessions/2026-12-21-project-init.md`、`DECISIONS.md` D-009/D-011、`LOGBOOK` 早期行里的「不涉及 5-Super-Rookie-5」为**历史记录**，不改写；以 D-018 + STATUS 更正 + README 鸣谢为准。
- 未改 `LICENSE`（仍 MITNC-1.0 自有内容；上游/第三方各自原许可 + LICENSES 文本）。

## 附注（2026-12-27 17:3x 更正，DECISIONS D-020）

上文「移植旧壳」的功能清单（`ContinuationShareAdapter`/`ShareMetaService`/`QuickBarTasks`/托盘/图标/preload 片段）是**本项目作者（zhao2596989641）在旧壳时期自己开发的**，不是 5-Super-Rookie-5 原作者的内容；super 只提供了早期工程壳框架。README §六 鸣谢段已按主人原文改为「新项目中部分鸿蒙特性壳层代码/资源参考自旧壳」（去掉具体特性清单）；NOTICE/STATUS/TASKS/UPSTREAM/ARCHITECTURE 同步更正。上文的「移植项」仅用于说明代码来源链路，不代表原作者著作。

