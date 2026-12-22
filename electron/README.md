# electron 模块（entry，官方 v40 壳基线）

- 类型：`entry`（HAP）
- 设备类型：**仅 `2in1`**
- 来源：CPF Electron v40 发布包官方 `ohos_hap/electron`（2026-10-28），当前未加自定义补丁。
- `libs/arm64-v8a/` 下 3 个 so 来自 CPF v40 发布包，**不入库**（见 `../vendor/cpf/v40/manifest.json`）。
- 后续改动原则：官方文件尽量零改动；我们的功能放独立模块/适配层，必须在官方文件上改的走可重放补丁。
