# PLAYBOOK · 环境、红线与踩坑速查（新项目精简版）

> 旧仓库完整版在 `../../bilibili-electron-HarmonyOS/docs/PLAYBOOK.md`（含大量历史教训，遇到具体问题再去查）。
> 本文件只放新项目启动就需要的约束；每踩一个新坑就补一条。

## 一、环境

```bash
export PATH=/storage/Users/currentUser/.harmonybrew/bin:$PATH
export HOME=/storage/Users/currentUser        # 不设会 SSH publickey denied
cd /storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC
unset NODE_OPTIONS                            # 沙箱 node shim 会污染 hvigor，构建前必须清
```

- git 用 `~/.harmonybrew/bin/git`；python3 若 pad 报错用 `/storage/Users/currentUser/.harmonybrew/bin/python3`；hdc 在 `~/.harmonybrew/bin/hdc`。
- 构建工具：`/storage/Users/currentUser/.deveco/bin/devecocli build --product default --build-mode debug`（Phase 0 适配新项目后使用）。

## 二、红线

- **旧仓库不删**：`../bilibili-electron-HarmonyOS` 保留；新项目不往旧仓里缝补丁。
- **不照搬旧壳 430 处 fix/feat 补丁**；功能按新架构重写（见 ARCHITECTURE §二）。
- **so / 大文件不进 Git LFS**：用 manifest（来源/sha256/大小）+ 下载脚本；旧仓 LFS 配额已 1.6/2.0 GiB。
- **asar 只通过工具改**：不用手算数据区偏移（= 16 + header_size）；沿用 `patch_asar.py` 思路；改完用断言校验。
- **构建源目录禁止 `.bak`**：会整目录进 HAP（曾多带几十 MB）。
- 改 asar 前备份、改完核对 HAP 内 asar 与构建源一致（`verify_hap.py` 思路）。
- 不动主人的旧仓历史/旧包；迁移类操作前先核对路径与冲突。

## 三、平台与测量陷阱（已知）

- renderer 的 `console.log` **不进 hilog**：诊断必须走壳侧通道/探针。
- OHOS 平台：`window.hide()/minimize()` 不通知 Chromium，`backgroundThrottling` 不生效；`--disable-renderer-backgrounding` 不支持，后台自动能效模式（CPF 文档）。
- 旧内核缺少 `OH_AudioRenderer_SetIndependentAudioSessionStrategy`（v34.8.6 / v40 有）；v40 文档明确这些差异。
- 旧仓教训：`DECODER_RETRY` 刷屏不是卡顿指标；`status received` 有 5 秒节流不能单独判卡；音频 `PumpSamples failed` 正常播放也会偶发——新项目的卡死判据要重新定义（`currentTime 不动 + buffered 覆盖 + paused 状态` 等，见 ARCHITECTURE §五）。
- toybox `grep` 对含 NUL 的二进制会静默不命中 → 用 python bytes 计数。

## 四、项目约定

- 文档：STATUS（唯一真相源）/ PLAN / ARCHITECTURE / DECISIONS / TASKS / UPSTREAM / LOGBOOK / sessions。
- 每次动手前后更新 STATUS/TASKS，并在 LOGBOOK + `sessions/` 记一笔。
- 不随意新增文档；新文件先看 `docs/README.md` 的职责表。
- **待确认项见 TASKS §一**；不确定的字段先问主人，不擅自改包名/设备类型/许可。
