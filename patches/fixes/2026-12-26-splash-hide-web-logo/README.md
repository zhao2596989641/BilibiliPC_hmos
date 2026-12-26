# 2026-12-26-splash-hide-web-logo

fix(splash-webhide v2)：彻底隐藏网页开屏 `#bili-splash` 的大 logo（Electron 前端自带的粉色大 logo）。

- 现状：`theme-snippet.js` 在 preload 里注入 `<style id="bpc-hide-web-splash">#bili-splash{display:none!important}</style>`，
  但 preload 执行时（document-start）`document.head`/`document.documentElement` 可能都还不存在 → 只能等
  `DOMContentLoaded` 补注入；而 `DOMContentLoaded` 晚于 Vue 模块脚本（`handleMainWindowReady` 在 `onMounted`
  里 `n.remove()`），因此首帧仍可能已经画出网页大 logo（主人 2026-12-26 复现「开屏还是闪一下大 logo」）。
- 修法：直接在 `render/index.html` 的 `<title>` 后内联 `style#bpc-hide-web-splash`（HTML 解析到 head 即生效，
  任何首帧都不可能出现 `#bili-splash`）。元素仍在 DOM，`watchSplashReady` 的 MutationObserver 移除信号不变。
- 与 preload 注入并存：theme-snippet 的 `_injectHideSplash` 会按 id 去重，发现页面已有就跳过。
