# 2026-12-25-o4-server

perf(o4): /assets/* immutable、ETag/304、去每请求日志、异步读（原 fs.existsSync+readFileSync 同步 + 每请求 log.info）。
