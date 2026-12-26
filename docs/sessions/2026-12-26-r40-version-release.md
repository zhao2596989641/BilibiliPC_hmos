# 2026-12-26 · r40 版本号定名 + signed/unsigned 发布

> 基线：r39 `d7f875c`（HAP 310,538,781 B；asar `6c4253d7…` / 79,203,059 B）。
> 主人 22:0x：查 git 未提交/敏感信息 + 发布 signed/unsigned 包（软件名+版本号+signed/unsigned 命名）+ 版本号参考旧项目命名规则。

## 1. 版本号（按旧项目规则，见 `../bilibili-electron-HarmonyOS/docs/reference/平板交互适配-2026-10-18.md` §四）

```
versionName = <上游 major>.<上游 minor>.<上游 patch>.<自编译段 4 位>
自编译段 = [第几个大版本][中版本][小版本 2 位]
versionCode = 1 | 补零 minor(3 位) | 0 | 自编译段 4 位
旧例：1.20.0.2101 → 102002101；1.21.1.2104 → 102102104
```

- 本工程：上游 bilibili-linux **v1.21.2-1** → 前三段 `1.21.2`；全新重建（旧项目止于 1.21.1.2104，第 2 个大版本）→ **第 3 个大版本、中版本 1、小版本 01** → 自编译段 `3101`。
- → **`versionName = 1.21.2.3101`**，`versionCode = 102103101`（1|021|0|3101）；`AppScope/app.json5`（全项目唯一源）。
- 已核对 HAP 内 `module.json`：bundleName `com.lyldeer.bilibiliPC` / versionName `1.21.2.3101` / versionCode `102103101` / debug true。
- 记录：DECISIONS **D-016**；TASKS §一 更新。

## 2. 构建与产物（`python3 scripts/build-signed.py`，BUILD SUCCESSFUL in 1 min 27 s 77 ms，模板已恢复）

| 包 | 大小 | sha256 |
|---|---|---|
| signed `electron-default-signed.hap` | **310,538,766 B** | `f6c2b15f9f435e9d919bfa3eade7f6341109b0687fcbff8c3999fb47bf1cdbb0` |
| unsigned `electron-default-unsigned.hap` | **308,917,834 B** | `bae179a5ee08b0d9b8345a9dc9c8627d51d22f2c309d3769c2f03b8de5175a7d` |

- asar 不变：`6c4253d7…` / 79,203,059 B（上游 v1.21.2-1 + 30 补丁）；HAP 内 asar md5 一致；无 `.bak`。

## 3. 发布

目录：`~/Download/com.lyldeer.dshdesktop/Bilibili-PC/`（DSH 用户可见下载目录）

- `哔哩哔哩-1.21.2.3101-signed.hap`（310,538,766 B / `f6c2b15f…`）
- `哔哩哔哩-1.21.2.3101-unsigned.hap`（308,917,834 B / `bae179a5…`）
- `构建说明.md`（版本/哈希/安装命令/说明）

安装：`hdc install -r "…/哔哩哔哩-1.21.2.3101-signed.hap"`（同签名覆盖安装）。unsigned 包为未签名产物（需自行签名/仅存档），signed 为 DevEco 自动签名 debug 包。

## 4. git 检查

- `git status` 干净；`gitcode/main` 与本地 `main` 同步（ahead/behind 0/0）。
- 敏感信息：**本次提交只含 `AppScope/app.json5` + docs（无口令/密钥/签名材料）**；`build-profile.signing.json5`、`electron/libs/`、`logs/`、`build/` 均在 `.gitignore` 内，`git status --ignored` 确认未跟踪。
- ⚠️ **历史遗留（未处理，待主人决定）**：r38 之前的历史提交里 `build-profile.json5` 仍含旧 `signingConfigs`（DevEco 加密串 storePassword/keyPassword + 签名材料绝对路径，见 `5f85e8d`～r37 各版本）；r38 已从 HEAD 移除，但 **git 历史里仍在**。如需彻底清除要改写历史 + force-push（影响远端协作者），本次未做。
