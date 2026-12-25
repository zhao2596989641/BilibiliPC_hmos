# fix(player-show v1, 2026-12-24；修复应用 2026-12-25)

播放窗冷创建分支（无预热窗可复用）`if (R) { a4.once("ready-to-show", () => a4.show()) }` →
`if (R) { a4.show() }`：CPF v40 的 ArkTS 窗口延迟到 `show()` 才创建，无窗口/表面时 `ready-to-show` 不触发会死锁。

**2026-12-25 发现**：本补丁的 `new.txt` 是 `old.txt` 的子串（`a4[AD(2552, "&oZV")]()` ⊂ `a4["once"](...)`），
而 `apply_patch.py` 幂等检查是「`new` 在不在文本里」→ 从基线重放时永远判成「already applied」，**此补丁其实从未真正打入**
（复核 bak-95ca9223 … bak-7fda65b6 均为未打状态）。修法：`new.txt` 末尾加一段唯一注释，避免子串误判。
