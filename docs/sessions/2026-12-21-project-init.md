# 2026-12-21 会话记录：方向定稿 + 旧仓迁移 + 新项目初始化

> 线：主对话（项目初始化）｜结果：完成文档/工程骨架，未写业务代码。

## 一、主人原话（要点）

- 方向：在最新上游基础上**基本重构整个软件**；旧软件 bug 多、修补是缝缝补补，希望打造能根治问题、**能掌控 so 库**的软件。
- 方案 1：Electron 作前端（应用层），后端升级 CPF 最新；壳子借鉴现有但最好重新搭建，以排除诱发 bug 因素。
- 方案 2：ArkWeb 做前端，壳重写，内核用 CPF 最新。
- 宗旨：尽可能复刻哔哩哔哩其它端（如 Windows）的表现，不另起炉灶；可加鸿蒙特有小功能（如碰一碰）。
- 本轮指令：在 `codes/` 新建鸿蒙项目 `bilibili_PC`；包名 `com.lyldeer.bilibiliPC`（若与旧包名不冲突）；设备先只支持 `2in1`；其他字段不确定就问；docs/日志在新项目重写；**这轮先不写代码**，主要完善方向、项目与文档；旧仓库内容不删；把当前旧仓库 git 内容（含 README、LICENSE 等）迁到 `codes/bilibili-electron-HarmonyOS/`，注意路径与冲突；稍后给新 git 仓库。

## 二、结论与依据

1. **方案 1 胜出**：方便（复用上游 app.asar + CPF 官方壳）、可控（app.asar/壳/so 均可控）、稳定（官方壳 + 最小补丁 + 根治平台问题）、复刻 Windows（同源 Electron）。
2. **方案 2 不成立**：鸿蒙 FAQ 明确不支持第三方 WebView 内核；ArkWeb 是系统组件，无法用 CPF 的 `libelectron.so`；B 站 Electron 主进程依赖很重（旧 asar `main/app.js` 里 212 个 IpcInvoke、29 处 BrowserWindow、190 处 webContents、32 处 Tray、23 处 protocol、43 处 session），改 ArkWeb = 用 ArkTS 重写整个客户端。
3. **CPF 最新 = v40（无 41/42）**；官方主 README 只列 Electron34/37 维护中，2027 路线图 46/48/49/51 无 40 → v40 作起点，v37 作回退。
4. **旧包名** `com.bilibili.ohos_electron`，新包名 `com.lyldeer.bilibiliPC` 不冲突，符合命名规则（字母/数字/下划线/点，7~128 字节）。

## 三、旧仓库迁移（已执行）

- 工作区根 `bilibili_hmos` 原为旧仓库根（`.git` 774MB，1343 个跟踪文件）。因不想换工作区，将其整体迁入 `codes/bilibili-electron-HarmonyOS/`：
  - 根级 docs/tools/share/logs/resources/README.md/NOTICE.md/LICENSE/.gitignore/.gitattributes → 项目目录；
  - `.git` → 项目目录（历史/分支/远端/LFS 保留）；
  - 项目内原 `codes/bilibili-electron-HarmonyOS/<x>` 变仓库根 `<x>`；
  - 冲突处理：壳 README/LICENSE → `docs/reference/upstream-shell/`；`.gitattributes` 合并（LFS 规则改为新相对路径、去 BOM）；`.gitignore` 改写并补 `/.deveco/`、`/.idea/`。
  - 路径修：README / NOTICE / docs/README / docs/PLAYBOOK / docs/UPSTREAM / tools 的 4 个脚本 + tools/README.md；历史 session 文档保留原样，解释见 `docs/MIGRATION-2026-12-21-repo-move.md`。
  - 校验：跟踪文件集合与迁移前 1:1 对应（除归档重命名/合并，`tools/__pycache__/...pyc` 保持跟踪）；LFS 指针大小 133/134 字节；`verify_patches.py` 70/70；提交 `c3b0b5a` 已推 gitcode main。
  - 旧仓库绝对路径 `…/bilibili_hmos/codes/bilibili-electron-HarmonyOS` 不变；旧根相对/绝对路径映射见迁移说明。

## 四、新项目初始化（已执行）

- 目录 `codes/bilibili_PC`；`AppScope/app.json5`：bundleName `com.lyldeer.bilibiliPC`、vendor `lyldeer`、versionCode 1000000 / versionName 0.0.1、appClone maxCount 5。
- `build-profile.json5`：SDK 沿用旧工程 compile 26.0.1 / target 26.0.0 / compatible 6.0.0(20)；无 signingConfigs（新包名需新建签名）。
- `electron/`、`web_engine/` 占位模块：module.json5 `deviceTypes: ["2in1"]`；暂无源码，不可构建（Phase 0 导入 CPF v40 官方壳替换）。
- 文档：README/NOTICE/LICENSE + docs/{STATUS,PLAN,ARCHITECTURE,DECISIONS,TASKS,UPSTREAM,PLAYBOOK,LOGBOOK,README} + sessions/本文件；logs/README.md。
- 新项目本地 git init `main` + 初始提交（远端待主人创建）。

## 五、字段确认（2026-12-21 主人回复）

- 应用显示名：**哔哩哔哩**
- vendor：**lyldeer**（向主人解释：vendor 是“应用开发厂商名称”字段，≤255 字节、可缺省，用于“关于”页等展示开发厂商信息）
- 版本：**versionName 0.0.1 / versionCode 1000000**（versionCode 保持 1000000）
- 应用分身：**保留**（appClone / maxCount 5）
- 签名：**主人在 DevEco 中用自动签名**（新包名需新签名材料）
- LICENSE：**与 linux 上游一致**（MIT，Copyright (c) 2022 msojocs）；基本重写，不涉及 5-Super-Rookie-5 项目内容，一切基于 linux 上游
- git 远端：稍等主人创建

## 六、下一步

Phase 0（CPF v40 发布包下载校验 → 官方 ohos_hap 导入 → bundleName/2in1/DevEco 自动签名 → 默认 app Hello World）。


## 七、远端同步（2026-12-21 23:5x）

- 主人提供新仓库地址 `git@gitcode.com:zhao2596989641/BilibiliPC_hmos.git`；本地 `main` 已 `git remote add gitcode` 并推送。
- 阶段 0 按主人指示顺延到明天（2026-12-22）。
