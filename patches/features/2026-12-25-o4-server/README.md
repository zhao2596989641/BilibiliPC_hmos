# 2026-12-25-o4-server

perf(o4 v2, r30 修正)：本地静态服务器（https 3031 的 render 静态 handler）。

- `ETag = "<size>-<build>"`：build 是启动时 `fs.statSync(${resourcesPath}/app.asar)` 的 `size-mtimeMs`（缓存在 `global.__bpcBuildTag`）。
  v1 的 `ETag=size` + `no-cache` 会在「新版 html 长度相同（只换资源 hash）」时误 304 → 钉死旧 index.html。
- HTML（非 assets）`Cache-Control: no-store`（对齐 TASKS 原文「html no-store 不动」）；v1 曾改 no-cache。
- `/assets/*`：basename 匹配 `/\.[0-9a-f]{8}\./` 才 `immutable`；无 hash 的（`lib/core.js`、`svga/*`、`live2d/**`、`lib/theme/*.css`）走 `no-cache`。
- `If-None-Match`：逗号列表 + `W/` 前缀兼容。
- `st.isFile()` 兼容（asar Stats 上若没有 isFile 则退回 isDirectory 判定）——避免 500/白屏。
- `stat` 的 ENOENT/ENOTDIR → 404，其余 → 500；`readFile` 失败 → 500。
- 每个进程只打一次 `[Bilibili] /index.html` 与首个 `[Bilibili] /assets/...`（perf-report 的 index-served / first-asset marker）；不再每请求打 log。
- 路径判断改为 `path.relative(renderDir, n)` 后判 `assets/`（避免 `/assets/../index.html` 误判 immutable）。
