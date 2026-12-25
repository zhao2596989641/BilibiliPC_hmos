# 2026-12-25-d2-gp-create

perf(d2, 2026-12-25): 直播窗 gamepad view 延后创建——原来建窗同时就 createGamepadView(liveRoom)+addBrowserView，多起一个 renderer 拉 tracker.html 与直播页加载重叠；改为 did-finish-load 后再建（见 live-show new.txt）
