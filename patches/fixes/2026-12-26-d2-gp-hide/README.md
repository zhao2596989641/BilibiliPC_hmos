# d2-gp-hide —— hideGpView 分支补判空

- `d2-gp-show` 只给 `showGpView` 的 `centerBrowserView(aL, aN, …)` / `(aM, aO, …)` 加了判空；
  `case "hideGpView"` 的旧分支仍直接 `centerBrowserView(aW, aY, …)` / `(aX, aZ, …)`。
- `centerBrowserView(F,G,H)` 第一行就是 `G["setBounds"](…)` → G=null 必 TypeError。
- 新：同样 `if (aY)` / `if (aZ)` 判空（与 showGpView 写法一致）。
