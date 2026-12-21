# LOGBOOK · bilibili_PC 活动流水账

> 写法：一行一件事，只记事件 + 指针；推理放 sessions/。新的接在表格尾部（顺序追加）。

| 时间 | 线 | 类型 | 做了什么 | 指针 | 版本/提交 |
|---|---|---|---|---|---|
| 12-21 23:1x | 主对话 | diag | 确定重建方向：**方案 1**（Electron 应用 + CPF v40 + 官方 v40 壳为基线）；排除 ArkWeb + CPF 组合（系统不支持第三方内核、且等于另起炉灶） | `docs/PLAN.md`、`docs/DECISIONS.md` D-001 | 文档 |
| 12-21 23:3x | 主对话 | docs | 旧仓库根迁入 `codes/bilibili-electron-HarmonyOS/`：`.git` + docs/tools/share/logs/resources/README/NOTICE/LICENSE 整体迁移；壳 README/LICENSE 归档 `docs/reference/upstream-shell/`；`.gitattributes` 合并去 BOM；`.gitignore`/工具/活跃文档路径适配；新增迁移说明 | `../bilibili-electron-HarmonyOS/docs/MIGRATION-2026-12-21-repo-move.md`；提交 `c3b0b5a`，已推 gitcode main | `c3b0b5a` |
| 12-21 23:4x | 主对话 | feat | 新建 `codes/bilibili_PC`：AppScope/app.json5（`com.lyldeer.bilibiliPC`、vendor lyldeer、1.0.0/1000000、appClone）、electron/web_engine 占位模块（deviceTypes `["2in1"]`）、根构建配置、LICENSE/NOTICE/README、全新 docs 体系、logs 说明 | `codes/bilibili_PC/`、`docs/sessions/2026-12-21-project-init.md` | 初始化 |
| 12-21 23:5x | 主对话 | docs | 按主人回复更新字段与许可：显示名 `哔哩哔哩`、vendor `lyldeer`、版本 `0.0.1`/`1000000`、保留分身、DevEco 自动签名；LICENSE 改为与 linux 上游一致（仅 msojocs MIT），NOTICE 移除 5-Super-Rookie-5 相关内容；同步更新 STATUS/TASKS/DECISIONS/README/session | `docs/STATUS.md`、`docs/TASKS.md`、`docs/DECISIONS.md`、`NOTICE.md`、`LICENSE` | `8d29438` |
| 12-21 23:5x | 主对话 | chore | 新项目添加 gitcode 远端并推送 main：`git@gitcode.com:zhao2596989641/BilibiliPC_hmos.git`；更新 STATUS/TASKS/DECISIONS 记录远端状态 | `docs/STATUS.md`、`docs/TASKS.md`、`docs/DECISIONS.md` | 待提交 |
