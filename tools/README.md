# tools/ — bilibili_PC 工具脚本

> 旧仓库完整工具链在 `../../bilibili-electron-HarmonyOS/tools/`（含 asar 补丁/校验工具）；新项目按需精简重写。

| 脚本 | 用途 |
|---|---|
| `gather-logs.sh` | 一键导出真机诊断日志（hilog 流式 `--start`/`--stop` + 事后抓取；应用日志、渲染子进程日志、userData/logs、设备信息、asar md5）。需在系统终端运行（hdc 需用户域/USB 权限，DSH 沙箱不可用）。bundle 已改为 `com.lyldeer.bilibiliPC`；渲染进程过滤已兼容当前 `…iPC/chromium` 行（r37 修）。 |
| `perf-report.py` | 从 hilog 导出生成冷启动分段（appspawn→onAcceptWant→…→splashReady）、`[mb-t]` 尾段打点、噪音统计；多启动日志按 `ffrt_hcs_init` 自动分段（`--json` 输出）。 |
| `patch_asar.py` | 单文件替换 asar（备份默认写 `/tmp/bpc-backups`，`BPC_BACKUP_DIR` 可改；目标恢复/抽查/连续性/integrity 校验）。 |
| `read_asar.py` | asar 只读工具（ls / cat / stat）。 |
| `../scripts/fetch-asar.sh` | 下载上游 `bilibili-asar-vX.tar.gz` 并放到 resfile/resources/；省略参数时按 `vendor/asar/<ver>/manifest.json` 校验 tar + 解包 asar 的 sha256。 |
| `../scripts/verify_asar.py` | 只读校验 resfile 里的 `app.asar` 与 manifest 一致：**默认比 `local_build.result`（当前构建）**；`--baseline` 比上游 pristine（`m['asar']`）。数据区公式 `8 + header_buf_len`。 |
| `../scripts/build-signed.py` | 带本地签名构建：临时把（gitignore 的）`build-profile.signing.json5` 合并进 `build-profile.json5` → `devecocli build` → finally 恢复模板；产物 `electron-default-signed.hap`。 |
