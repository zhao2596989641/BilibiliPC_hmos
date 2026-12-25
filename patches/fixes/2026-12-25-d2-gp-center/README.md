# 2026-12-25-d2-gp-center

perf(d2): registerLiveRoomWindowEvents 里 4 处 centerBrowserView(X, Y)（Y=liveRoomGpView，延后创建后可能为 null）→ 动态读 configService.liveRoomGpView 并判空
