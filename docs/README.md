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
| [sessions/](sessions/) | 每轮详细记录（如 `2026-12-21-project-init.md`、`2026-12-26-r38.md`） |
| [reports/](reports/) | 专题报告（PHASE1-GoNoGo、PHASE2-shell-feature-inventory、r38-permissions 等） |

## 接手顺序

1. 读 [STATUS.md](STATUS.md) → 确认当前阶段、待确认项、下一步；
2. 读 [TASKS.md](TASKS.md) → 看哪些任务可做、依赖什么；
3. 涉及方案/边界的改动先看 [DECISIONS.md](DECISIONS.md) 与 [ARCHITECTURE.md](ARCHITECTURE.md)；
4. 动手前后更新 STATUS / TASKS / LOGBOOK，并在 `sessions/` 留一轮记录。

## 当前状态（2026-12-26，r40 · 维护期）

Phase 0–4 与 r30–r38 收尾完成，r39 终审后**由开发期转入维护期**（只做 bug 修复/安全/上游跟进；可选 backlog 见 TASKS §十一）。r40：版本号按旧项目规则定为 **`1.21.2.3101` / versionCode `102103101`**，并发布 signed（310,538,766 B / sha256 `f6c2b15f…`）与 unsigned（308,917,834 B / sha256 `bae179a5…`）双包到 `Download/com.lyldeer.dshdesktop/Bilibili-PC/`；asar `6c4253d7…` / 79,203,059 B（30 补丁，上游 v1.21.2-1）。当前真相以 STATUS.md 为准。

Phase 0/1 通过；Phase 2 壳功能重建、Phase 3 稳定化、Phase 4 主要性能优化（r29/r30）以及 r30–r38 的审查/播控/托盘/清理/签名与权限收口均已完成；r39 为维护期终审（全篇代码+文档复核：修 `MediaSessionAdapter` 的 `PLAYBACK_STATE_BUFFERING` 401 回退 + 文档核对）。**项目由开发期转入维护期**。当前构建 **r39**（HAP 310,538,781 B；asar `6c4253d7…` / 79,203,059 B，30 补丁）。之后只做 bug 修复 / 安全 / 上游跟进；可选 backlog 见 TASKS §十一；当前真相以 STATUS.md 为准。

Phase 0/1 通过；Phase 2 壳功能重建、Phase 3 稳定化、Phase 4 主要性能优化（r29/r30）以及 r30–r38 的全篇审查/播控/托盘/清理/签名与权限收口均已完成。当前构建 **r38**（HAP 310,539,737 B；asar `6c4253d7…` / 79,203,059 B，30 补丁）。主人 2026-12-26 21:34 决定「先改到这里」，后续可选优化暂缓，清单见 TASKS 文末；当前真相以 STATUS.md 为准。
