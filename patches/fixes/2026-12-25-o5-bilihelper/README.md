# 2026-12-25-o5-bilihelper

perf(o5, 2026-12-25): OHOS 上 fork bili-helper.js 会 spawn /data/storage/el1/bundle/libs/arm64/electron ENOENT（日志实证）→ OHOS 跳过 fork；其它平台加 error 监听防未捕获异常
