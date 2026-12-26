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
- 构建工具：`/storage/Users/currentUser/.deveco/bin/devecocli build --product default --build-mode debug`（Phase 0 适配新项目后使用）；r38 起带签名构建走 `python3 scripts/build-signed.py`（见 §五）。

## 二、红线

- **旧仓库不删**：`../bilibili-electron-HarmonyOS` 保留；新项目不往旧仓里缝补丁。
- **不照搬旧壳 430 处 fix/feat 补丁**；功能按新架构重写（见 ARCHITECTURE §二）。
- **so / 大文件不进 Git LFS**：用 manifest（来源/sha256/大小）+ 下载脚本；旧仓 LFS 配额已 1.6/2.0 GiB。
- **asar 只通过工具改**：不要手算数据区偏移——正确公式是 `8 + header_buf_len`（= `16 + json_len` 再按 4 字节对齐补齐；旧写法「= 16 + header_size」少算对齐，r30 已改正）；沿用 `patch_asar.py` 思路；改完用断言校验。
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


## 五、构建与签名（r38 起：签名配置外置）

**仓库里的 `build-profile.json5` 不再包含 `signingConfigs`**（r38 清理：口令/密钥路径/本机绝对路径不入库）。本机签名材料放在被 `.gitignore` 忽略的 `build-profile.signing.json5`（格式 `{"signingConfigs":[...]}`，从 DevEco 自动签名后的 `build-profile.json5` 拷贝）。

```bash
cd /storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC
# 带签名构建（推荐；自动合并本地签名 → 调 devecocli → 恢复模板）：
python3 scripts/build-signed.py
# 可透传参数：python3 scripts/build-signed.py --product default --build-mode debug
# 产物：electron/build/default/outputs/default/electron-default-signed.hap
```
- 脚本会临时把 `build-profile.signing.json5` 的 `signingConfigs` 合并进 `build-profile.json5`，构建结束/失败/中断都在 `finally` 里恢复模板；若异常残留可 `git checkout -- build-profile.json5`。
- 未配置本地签名文件时，直接 `devecocli build` 仍可出**未签名** HAP（~209MB）；新机器先按 DevEco 自动签名生成材料，再把 `signingConfigs` 拷到 `build-profile.signing.json5`。
- **DevEco 自动签名**：DevEco 会往 `build-profile.json5` 写入 `signingConfigs` 与 product 的 `signingConfig`——**不要提交这处改动**；把 `signingConfigs` 内容同步到本地 `build-profile.signing.json5` 后 `git checkout -- build-profile.json5` 恢复模板。
- 首次构建会自动生成 `oh_modules/`（不入库）与各模块 lock 文件（入库）。
- **签名材料**：`~/.ohos/config/default_bilibili_PC*.{p12,p7b,cer}`（不入库）；`storePassword/keyPassword` 只在本地 `build-profile.signing.json5`。
- **签名校验**：`hap-sign-tool verify-app -inFile <signed.hap> -outCertChain /tmp/c.cer -outProfile /tmp/p.p7b` → `hap verify successed!`；profile 内 `bundle-name` 应为 `com.lyldeer.bilibiliPC`、`type` 为 `debug`。
- **hdc / 安装**：DSH 沙箱内 hdc 不可用（`hdc list targets` 为空）；真机安装/启动请在系统终端或 DevEco Run 里执行。
- 发布包校验：`v40.0.1.20261028.2-release.zip` 385,446,137 B，sha256 `5268fe3c994ec2ce48a999fd6b5029d9cb0e409b07c0395e2a6072e50cb3e1ac`；解压得到的 `ohos_hap` 中 `electron/libs/arm64-v8a/` 的 3 个 so 不入库，哈希见 `vendor/cpf/v40/manifest.json`。
