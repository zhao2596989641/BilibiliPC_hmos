# fix(fs-exit v2, 2026-12-26): handleSetFullScreen 留痕 + false 时 700/1500/2600 三级复验；v2 加 __bpcFsGen 代次（每次调用自增 + enter-full-screen 递增）——用户退出后 2.6s 内重新进全屏时旧复验不再把用户踢出；程序化 exit 仍重试 unmaximize/getNormalBounds+setBounds

- 目标文件：`main/app.js`
- 补丁文件：`old.txt` → `new.txt`
- 说明：由 apply_patch.py 按 patch.json 顺序重放到 asar；详细验收见 docs/sessions 对应轮次。
