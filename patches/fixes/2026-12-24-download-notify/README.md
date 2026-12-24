# fix(download-notify v2, 2026-12-24) — 下载进度圆环通知（asar 主进程侧）

`main/app.js` 的 `eventsService.emitDownloadProgressChange(r)`（上游 `download/progressChange` 事件发射处）追加一段：
- 500ms/任务节流（终态 completed/error/damaged/进度≥100 绕过节流）；
- `POST http://127.0.0.1:<port>/download/progress`，body `{itemId,title,progress,speed,status}`；
- 端口发现顺序：`env BILI_BRIDGE_PORT_FILE` → `/data/storage/el2/base/files/bridge_port.txt` → `/data/storage/el2/base/haps/electron/files/bridge_port.txt` → `23333`（应用分身按各自沙箱内文件取到 +10 端口）；
- keep-alive `http.Agent` 复用连接；请求失败只 `console.log('[dlnotify] …')` 不抛出；
- 原 `sendEventToWindow(..., "download/progressChange", ...)` 保留在末尾。

ArkTS 侧（`MediaSessionAdapter`）：`POST /download/progress` → `handleDownloadProgress` → `downloadTemplate` 圆环通知（id 31000+seq、updateOnly/isAlertOnce、整数百分比节流、终态幂等、`isSupportTemplate` 缓存、首次授权检查、wantAgent 拉 EntryAbility）；回收器 3s tick：6s 无进度回收未终态通知，表上限 32 淘汰最老已完成条目并撤通知。日志关键字：`downloadTemplate supported:`、`download notify id=`、`download notify recycled/trimmed`、`notification enabled:`。
