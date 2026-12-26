# DECISIONS · 决策记录（ADR）

> 只追加；改变旧决策时新增一条并标注替代关系。

| 编号 | 日期 | 决策 | 状态 | 理由 |
|---|---|---|---|---|
| D-001 | 2026-12-21 | 选**方案 1**：Electron 应用 + CPF 最新（v40）+ 以官方壳为基线重建；不选 ArkWeb + CPF 内核 | 已定 | ArkWeb 是系统 Web 组件、鸿蒙不支持第三方 WebView 内核，无法配 CPF 内核；且 B 站 Electron 主进程重度依赖 Electron API，改 ArkWeb = 另起炉灶，违背复刻 Windows 表现的宗旨 |
| D-002 | 2026-12-21 | 新项目目录 `codes/bilibili_PC`；包名 `com.lyldeer.bilibiliPC`；设备类型**仅 `2in1`** | 已定 | 旧包名 `com.bilibili.ohos_electron` 不冲突；`com.lyldeer.bilibiliPC` 符合 bundleName 命名规则（字母/数字/下划线/点，≥7 字节，≤128 字节）；只支持 2in1 |
| D-003 | 2026-12-21 | 旧仓库根迁入 `codes/bilibili-electron-HarmonyOS/`，旧内容保留不删 | 已完成（c3b0b5a） | 工作区不换；旧仓库独立，新项目将有独立 git；旧项目/资料保留作参考与回退 |
| D-004 | 2026-12-21 | 新项目文档与日志体系重新写；旧文档不搬正文 | 已定 | 旧文档有历史路径/基线包袱；新项目从零维护真相源 |
| D-005 | 2026-12-21 | 壳**不沿用旧壳 430 处补丁**；以 CPF v40 官方 `ohos_hap` 为基线做薄壳，功能模块化 | 已定 | 旧补丁含大量诱发 bug 的历史绕过；官方壳 140 文件 / 0 自定义补丁 / 67 项 NativeContext 已实现 |
| D-006 | 2026-12-21 | app.asar 跟上游 `msojocs/bilibili-linux`，**尽量少 patch**；能外移到 preload/壳的不改混淆 main | 已定 | 减少升级与排障成本；复刻 Windows 表现 |
| D-007 | 2026-12-21 | 内核目标 v40，v37 作回退候选；壳与内核解耦、补丁可重放 | 已定 | v40 是当前最新；官方主 README 只列 34/37 维护中，2027 路线图 46/48/49/51 无 40 ⇒ v40 作过渡起点，便于后续跟 46/48 |
| D-008 | 2026-12-21 | so 库用版本锁定 + manifest（来源/大小/sha256）+ 下载脚本；**不进 Git LFS**；需改内核才从 CPF 源码构建 | 已定 | 旧仓 LFS 配额已 1.6/2.0 GiB；预编译 so 满足绝大多数需求；源码构建成本高（Chromium 144 + Electron 40） |
| D-009 | 2026-12-21 | LICENSE 与 linux 上游一致（MIT，Copyright (c) 2022 msojocs）；NOTICE 只列本项目实际依赖的上游；不涉及 5-Super-Rookie-5 项目内容 | 已被 D-017 替代（上游/第三方仍 MIT；仓库自有内容改 MITNC-1.0） | 新项目基本重写，一切基于 msojocs/bilibili-linux 上游（主人 2026-12-21 确认） |
| D-010 | 2026-12-21 | 新项目本地 `git init -b main`，远端 `gitcode` = `git@gitcode.com:zhao2596989641/BilibiliPC_hmos.git`，已推送 | 已完成 | 主人 2026-12-21 提供远端地址并完成首次推送 |
| D-011 | 2026-12-21 | 主人确认新项目字段：显示名 `哔哩哔哩`、vendor `lyldeer`、版本 `0.0.1`/`1000000`、保留应用分身、DevEco 自动签名、LICENSE 与 linux 上游一致（不涉及 5-Super-Rookie-5） | 已定 | 主人 2026-12-21 回复；vendor 为开发厂商名称字段（≤255 字节，可缺省，关于页展示） |
| D-012 | 2026-12-22 | Phase 0 原样导入 CPF v40 官方 ohos_hap（electron / web_engine / account_quick_login）；全部模块 deviceTypes 仅 `2in1`；`electron/libs/` 三个 so 不入库（由 `vendor/cpf/v40/manifest.json` 记录来源与哈希）；`BuildProfile.ets`、lock 文件处理：BuildProfile 忽略、lock 入库 | 已执行 | 最小改动验证官方壳；官方零补丁保持可升级；与 D-008 一致 |
| D-013 | 2026-12-23 | Phase 1 先用**上游原始 app.asar（未打任何补丁）**做最小运行；上游 asar 及配套资源（~90MB）不入库，放 `resfile/resources/` 由 `.gitignore` 忽略，manifest 记 sha256/来源；默认 app 归档到 `vendor/cpf/v40/default-app/` | 已执行（后续已叠 30 补丁，见 D-014/STATUS；原包仍留 manifest 对照） | 先验证 v40 官方壳 + 上游 asar 的基础链路；补丁按需再加（IS_OHOS 等）；避免仓库/ LFS 大文件 |
| D-014 | 2026-12-26 | 收尾批次（r37/r38）：① signingConfigs 移出仓库（`build-profile.json5` 模板不含签名，本地 `build-profile.signing.json5` 被 gitignore + `python3 scripts/build-signed.py` 临时合并/构建/恢复）；② `module.json5` 权限只修声明元数据（FormAbility→真实 abilities、补 usedScene、删无效 definePermissions），不删能力权限；③ 删死 KVStore 写入与 `KVStore.ets`；④ 后续可选优化暂缓（主人 21:34「先改到这里」） | 已执行 | 避免加密口令/本机绝对路径入库且可复现构建；权限删除需 CPF 原生层与真机逐项核对；KVStore 只有写入无读取且 init 0 调用；收尾后 r38 为当前构建 |
| D-015 | 2026-12-26 | **项目由开发期转入维护期**（r39 终审后）：之后只做 bug 修复、安全与上游跟进（CPF/bilibili-linux 升级按 UPSTREAM SOP）；新功能/可选优化默认不做（backlog 见 TASKS §十一），改动须留 session/LOGBOOK；r39 = 终审修复（MediaSessionAdapter BUFFERING 401 回退 + 文档核对，HAP 310,538,781 B / sha256 `8cc06341…`，asar 不变 `6c4253d7…`） | 已生效 | 主人 2026-12-26 21:4x「修完基本可以宣布从开发期转为维护期」；Phase 0–4 与 r30–r38 收尾完成，功能面稳定、真机多轮验收未见回归；维护期控制改动面以保稳定 |
| D-016 | 2026-12-26 | **版本号按旧项目规则定名**：`versionName = 1.21.2.3101` / `versionCode = 102103101`（上游前三段跟 bilibili-linux v1.21.2-1 = 1.21.2；自编译段 3101 = 第 3 个大版本（新工程重建，旧项目止于 1.21.1.2104 第 2 个大版本）·中版本 1·小版本 01；versionCode = 1\|021\|0\|3101）。r40 重出 signed/unsigned 双包并发布到 `Download/com.lyldeer.dshdesktop/Bilibili-PC/` | 已生效 | 主人 2026-12-26 22:0x 指示「版本号参考之前项目命名规则」并让发布 signed/unsigned 包；规则原文见旧项目 `docs/reference/平板交互适配-2026-10-18.md` §四；**2026-12-27 r42 按同规则小版本 +1 → `1.21.2.3102` / `102103102`**（维护期 bugfix 发版，含 r41 min-close fix） |
| D-017 | 2026-12-27 | 仓库自有内容（文档、脚本、壳功能代码与补丁）的根 `LICENSE` 由 MIT 改为 **MIT + NO CLAUDE License（MITNC-1.0，SPDX `LicenseRef-MITNC-1.0`，Copyright (c) 2026 zhao2596989641）**：对非 Excluded Party 给予 MIT 式权利，排除 Anthropic, PBC 及其关联方/代表/相关自动化系统，并保留文本与数据挖掘权利；`LICENSES/msojocs-bilibili-linux-MIT.txt` 留存上游 MIT 文本，NOTICE/README/STATUS 同步说明第三方仍按各自原许可 | 已生效 | 主人 2026-12-27 指示「项目如果是 MIT 的话改成 MIT + no claude 那个开源协议」；MITNC-1.0 为 source-available（非 OSI 开源），只覆盖本仓库自有内容，不改变上游 bilibili-linux / CPF / Electron / Chromium 的许可 |
