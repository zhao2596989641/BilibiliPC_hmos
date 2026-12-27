# docs/ · bilibili_PC 文档中枢

> 本目录是 `bilibili_PC` 全新项目的文档体系（2026-12-21 新写，不继承旧仓库文档正文；旧文档仍在 `../../bilibili-electron-HarmonyOS/docs/` 可查）。

## 文件职责

| 文件 | 职责 |
|---|---|
| [STATUS.md](STATUS.md) | **当前状态唯一真相源**：阶段 / 基线 / 已定事项 / 待确认 / 阻塞 / 下一步 |
| [PLAN.md](PLAN.md) | 方向、选型依据、架构总览、分阶段路线与验收标准 |
| [ARCHITECTURE.md](ARCHITECTURE.md) | 分层架构、壳与 app.asar 策略、so 管控、平台限制对策、回归清单 |
| [DECISIONS.md](DECISIONS.md) | 已定决策（ADR 形式，只追加/标记废弃） |
| [TASKS.md](TASKS.md) | 待办清单（含待主人确认项、Phase 0~4） |
| [UPSTREAM.md](UPSTREAM.md) | 上游版本、链接、校验信息与更新 SOP |
| [PLAYBOOK.md](PLAYBOOK.md) | 环境、红线、踩坑速查（精简版；完整历史见旧仓） |
| [LOGBOOK.md](LOGBOOK.md) | 活动流水账（事件 + 指针） |
| [sessions/](sessions/) | 每轮详细记录（如 `2026-12-21-project-init.md`、`2026-12-27-r43-single-decor.md`） |
| [reports/](reports/) | 专题报告（PHASE1-GoNoGo、PHASE2-shell-feature-inventory、r38-permissions 等） |
| [../NOTICE.md](../NOTICE.md) / [../LICENSES/](../LICENSES/) | 第三方组件声明与上游许可原文（msojocs bilibili-linux、5-Super-Rookie-5 壳等） |

## 接手顺序

1. 读 [STATUS.md](STATUS.md) → 确认当前阶段、待确认项、下一步；
2. 读 [TASKS.md](TASKS.md) → 看哪些任务可做、依赖什么；
3. 涉及方案/边界的改动先看 [DECISIONS.md](DECISIONS.md) 与 [ARCHITECTURE.md](ARCHITECTURE.md)；
4. 动手前后更新 STATUS / TASKS / LOGBOOK，并在 `sessions/` 留一轮记录。

## 当前状态（2026-12-27，r48 · 维护期，已构建 1.21.2.3108 · release 构建）

Phase 0–4 与 r30–r47 已完成；r39 终审后**由开发期转入维护期**。当前构建 **r48**：versionName `1.21.2.3108` / versionCode `102103108`；设备类型 `2in1` + `tablet`；release 构建模式；含 r47 平板全屏修复 + r48 搜索页广告卡 5s 抽搐修复（adblock verifyDoc 骨架态不还原）；signed HAP 309,027,332 B（sha256 `ab843128…`）、unsigned HAP 307,402,176 B（sha256 `2120e58e…`），在 `Download/com.lyldeer.dshdesktop/Bilibili-PC/`；asar md5 `25a25448…` / 79,207,798 B / 38 补丁。**发行版 v1.21.2.3108 待主人验收通过后再上传。** 当前真相以 [STATUS.md](STATUS.md) 为准；逐轮记录见 [sessions/](sessions/)（最新 `2026-12-27-r48-search-ad-twitch.md`）。
