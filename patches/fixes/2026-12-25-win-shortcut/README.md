# feat(ctrl-w, 2026-12-25): 非主窗（播放窗/直播窗等）注入 Ctrl+W/Cmd+W 关闭（before-input-event → win.close() → 既有 willClose/forceClose 流程）；OHOS 去掉了菜单加速键所以默认没这个快捷键

- 目标文件：`main/app.js`
- 补丁文件：`old.txt` → `new.txt`
- 说明：由 apply_patch.py 按 patch.json 顺序重放到 asar；详细验收见 docs/sessions 对应轮次。
