# 2026-12-25-node-compile-cache

perf(e6 v2, r30 修正)：Node V8 compile cache（`module.enableCompileCache`），prepend 到根 `index.js` 最顶。

r30 修正两处（bug 对话审查 P-H1/P-H2）：
1. **首行 `"use strict";`**：prepend 后原 `index.js` 顶层的 `"use strict"` 被挤出指令序言 → 整个 3.1MB 入口会退化成宽松模式。
   现在 prepend 内容第一行就是 `"use strict";`，重放后 `head -c 13 index.js` 为 `"use strict";`；原位置那句变成普通字符串表达式（无副作用）。
2. **status 枚举**：`FAILED=0 / ENABLED=1 / ALREADY_ENABLED=2 / DISABLED=3`（`module.constants.compileCacheStatus`）。
   v1 判 `r.status === 0` 只在失败时注册 flush → 成功时永不落盘。现在 1/2 才算启用，10s、30s 各 flush 一次 + `app.on('before-quit', flush)`。

注意：`index.js` 自身在这行执行前已被 V8 编译，本补丁只覆盖之后 require 的 `main/app.js` 与 node_modules。
