# LOGBOOK · bilibili_PC 活动流水账

> 写法：一行一件事，只记事件 + 指针；推理放 sessions/。新的接在表格尾部（顺序追加）。

| 时间 | 线 | 类型 | 做了什么 | 指针 | 版本/提交 |
|---|---|---|---|---|---|
| 12-21 23:1x | 主对话 | diag | 确定重建方向：**方案 1**（Electron 应用 + CPF v40 + 官方 v40 壳为基线）；排除 ArkWeb + CPF 组合（系统不支持第三方内核、且等于另起炉灶） | `docs/PLAN.md`、`docs/DECISIONS.md` D-001 | 文档 |
| 12-21 23:3x | 主对话 | docs | 旧仓库根迁入 `codes/bilibili-electron-HarmonyOS/`：`.git` + docs/tools/share/logs/resources/README/NOTICE/LICENSE 整体迁移；壳 README/LICENSE 归档 `docs/reference/upstream-shell/`；`.gitattributes` 合并去 BOM；`.gitignore`/工具/活跃文档路径适配；新增迁移说明 | `../bilibili-electron-HarmonyOS/docs/MIGRATION-2026-12-21-repo-move.md`；提交 `c3b0b5a`，已推 gitcode main | `c3b0b5a` |
| 12-21 23:4x | 主对话 | feat | 新建 `codes/bilibili_PC`：AppScope/app.json5（`com.lyldeer.bilibiliPC`、vendor lyldeer、1.0.0/1000000、appClone）、electron/web_engine 占位模块（deviceTypes `["2in1"]`）、根构建配置、LICENSE/NOTICE/README、全新 docs 体系、logs 说明 | `codes/bilibili_PC/`、`docs/sessions/2026-12-21-project-init.md` | 初始化 |
| 12-21 23:5x | 主对话 | docs | 按主人回复更新字段与许可：显示名 `哔哩哔哩`、vendor `lyldeer`、版本 `0.0.1`/`1000000`、保留分身、DevEco 自动签名；LICENSE 改为与 linux 上游一致（仅 msojocs MIT），NOTICE 移除 5-Super-Rookie-5 相关内容；同步更新 STATUS/TASKS/DECISIONS/README/session | `docs/STATUS.md`、`docs/TASKS.md`、`docs/DECISIONS.md`、`NOTICE.md`、`LICENSE` | `8d29438` |
| 12-21 23:5x | 主对话 | chore | 新项目添加 gitcode 远端并推送 main：`git@gitcode.com:zhao2596989641/BilibiliPC_hmos.git`；更新 STATUS/TASKS/DECISIONS 记录远端状态 | `docs/STATUS.md`、`docs/TASKS.md`、`docs/DECISIONS.md` | 待提交 |
| 12-22 21:0x | 主对话 | sm | 下载 CPF v40 发布包 `v40.0.1.20261028.2-release.zip`（385,446,137B，sha256 `5268fe3c…`），解压 `libelectron_144.tar.gz` 得到 `ohos_hap`（208MB） | `/tmp/v40rel`（临时）；`vendor/cpf/v40/manifest.json` | 临时包 |
| 12-22 21:0x | 主对话 | feat | 导入官方 `ohos_hap`（electron / web_engine / account_quick_login）到 `bilibili_PC`；改 bundleName/显示名/2in1/SDK 字段；so 放 `electron/libs/arm64-v8a/` 并忽略入库；写 manifest；默认 app 保持官方原样 | `electron/`、`web_engine/`、`account_quick_login/`、`vendor/cpf/v40/manifest.json` | 待提交 |
| 12-22 21:09 | 主对话 | feat | `devecocli build --product default --build-mode debug` **成功**（1m23s）；产出 `electron-default-unsigned.hap`（218,784,484B）；HAP 内核对 bundleName/0.0.1/1000000/lyldeer/2in1/3 个 so/默认 app 全对 | `docs/sessions/2026-12-22-phase0-import-build.md` | 待提交 |
| 12-22 21:1x | 主对话 | blocked | 签名未完成：`devecocli signature generate` → `Failed to automatically generate signatures. Run devecocli auth login to sign in.`；设备 `hdc list targets` 空（DSH 沙箱不可用，需系统终端/DevEco） | `docs/STATUS.md` §四 | 待主人协助 |
| 12-22 21:25 | 主人 | sign | 在 DevEco 中完成自动签名：`build-profile.json5` 写入 signingConfigs，材料 `~/.ohos/config/default_bilibili_PC*`（bundle-name=com.lyldeer.bilibiliPC，debug） | `build-profile.json5` | — |
| 12-22 21:31 | 主对话 | feat | 带签名重新构建：`BUILD SUCCESSFUL in 16s`，产物 `electron-default-signed.hap` 220,399,091B（sha256 `6685aae3…`）；`hap-sign-tool verify-app` → `hap verify successed!`；profile bundle-name 匹配；已给主人 `hdc install -r` 命令 | `docs/sessions/2026-12-22-phase0-import-build.md` | 待提交 |
