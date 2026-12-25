# 2026-12-25-e7-prewarm

perf(e7, 2026-12-25): 主窗 ready 后原立即创建预热播放窗（player.html + 10MB core.js 同步读）与首页加载抢主线程/带宽 → 延后 1200ms（日志：Main window ready → splashReady 0.62~0.80s）
