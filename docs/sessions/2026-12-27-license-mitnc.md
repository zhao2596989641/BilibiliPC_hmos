# 2026-12-27 · 仓库许可证改为 MIT + NO CLAUDE（MITNC-1.0）

> 主人 2026-12-27：「这个项目如果是MIT的话，改成MIT + no claude那个开源协议」。
> 无代码/HAP 改动；只改许可证与声明文档。

## 1. 结论

- 仓库根 `LICENSE` 由 MIT（Copyright (c) 2022 msojocs，与 bilibili-linux 上游一致）改为 **MIT + NO CLAUDE License（MITNC-1.0）**，SPDX：`LicenseRef-MITNC-1.0`，Copyright (c) 2026 zhao2596989641。
- 协议原文取自 the-shop/mitnc 的 `v1.0` 标签（`LICENSE`，5168 B），仅替换版权人一行。该协议：对非 Excluded Party 给予 MIT 式使用/复制/修改/合并/发布/分发/再许可/销售权利；Excluded Party（Anthropic, PBC 及其关联方、代表、相关自动化系统）不获任何许可，并明确保留文本与数据挖掘权利（含 EU 2019/790 Art. 4(3) opt-out）。属 source-available，非 OSI 认可开源许可。
- 上游/第三方许可不变：`msojocs/bilibili-linux`（MIT）文本留存 `LICENSES/msojocs-bilibili-linux-MIT.txt`；CPF/Electron/Chromium 等仍按各自 MIT/BSD/Apache 等许可，见 `NOTICE.md`。根 LICENSE 只覆盖本仓库自有内容（文档、脚本、壳功能代码与补丁）。
- 上游 the-shop/mitnc 当前主分支已出 MITNC-1.1（"MIT + No Capture"，按行为定义 Excluded Party）；本次按主人原话「no claude」采用 MITNC-1.0。若后续想换 1.1 只需替换 `LICENSE` 文本并更新声明。

## 2. 改动文件

`LICENSE`（重写）、`LICENSES/msojocs-bilibili-linux-MIT.txt`（新增，旧 MIT 原文）、`README.md` §五、`NOTICE.md` 开头年份与 §四、`docs/STATUS.md`（§三.5 许可与上游、§一 已确认项）、`docs/DECISIONS.md`（D-009 标记被替代 + 新增 D-017）、`docs/LOGBOOK.md`、`docs/TASKS.md` §十二、本文件。

## 3. 验证

`git status` 只含上述文档；未重新构建 HAP（r41 signed HAP 310,548,887 B / sha256 `7b57c9e8…` 不变）。提交后推送 gitcode。
