# tools/ — bilibili_PC 工具脚本

> 旧仓库完整工具链在 `../../bilibili-electron-HarmonyOS/tools/`（含 asar 补丁/校验工具）；新项目按需精简重写。

| 脚本 | 用途 |
|---|---|
| `gather-logs.sh` | 一键导出真机诊断日志（hilog 流式 `--start`/`--stop` + 事后抓取；应用日志、渲染子进程日志、userData/logs、设备信息、asar md5）。需在系统终端运行（hdc 需用户域/USB 权限，DSH 沙箱不可用）。bundle 已改为 `com.lyldeer.bilibiliPC`。 |
| `../scripts/fetch-asar.sh` | 下载上游 `bilibili-asar-vX.tar.gz` 并放置到 `web_engine/src/main/resources/resfile/resources/`。 |
| `../scripts/verify_asar.py` | 只读校验 resfile 里的 `app.asar` 与 `vendor/asar/<ver>/manifest.json` 一致。 |
