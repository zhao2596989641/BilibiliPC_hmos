# r78 · 热门/动态/收藏等卡片长按「稍后再看」

- 时间：2026-12-29 23:4x–23:5x
- 基线：r77 `1.21.2.3136`（r77 已验通过；`v1.21.2.3136` 发行版先上传后按主人指示撤回 → latest 回退 `v1.21.2.3121`）
- 版本：**r78 = `1.21.2.3137` / versionCode `102103137`**（release，主人 2026-12-29 23:5x 已验通过）
- 触发：主人反馈主页视频卡片长按已适配，但热门（含综合热门/每周必看/入站必刷/排行榜）、动态页视频、我的→收藏页视频卡片长按没有适配「稍后再看」；并提醒「有些视频卡片没有右下角的三个点按钮，长按不需要显示那个菜单，注意区别」。

## 1. 核实（asar `render/assets/*`）

- 现有长按判定：`main/assets/bili-preload.js` 的 `cardAt(t)` 只返回 `t.closest('.app_home--video-item')`（首页卡片外层）；r69 CSS 只在 `html.bpc-touch-input .app_home--video-item.bpc-longpress-hover` 下强制 `.bili-watch-later{display:flex!important}` 与隐藏 `.bili-video-card__mask`。
- 页面卡片实际结构（均为同款 `BiliVideoCard`，根 class `.bili-video-card`）：
  - 综合热门 `All.a127b0eb.js`：全局 `BiliVideoCard`，外层 `.home_hots_all--video`；
  - 每周必看 `Series.49b252b9.js` / 入站必刷 `Precious.e10aef7b.js` / 排行榜 `Ranking.9a223a22.js`：`B as Y`/`B as S`/`B as I`（MoreFeedback `B` = `BiliVideoCard` = `d8=Pt(QA,[["render",F5]])`）；
  - 动态 `Dynamic.99a7ea97.js`：`B as De`，外层 `.home_hots_all--video`；
  - 收藏 `FavoriteVideos.ccad900e.js`：`B as re`，外层 `.favorite_video_card`。
  - 以上外层都不是 `.app_home--video-item` → 旧 `cardAt` 不匹配，CSS 也不命中。
- 「稍后再看」按钮：`BiliVideoCard` 的 cover 内渲染 `WatchLater` 组件（`MoreFeedback` 内 `name:"WatchLater"`，根 `.bili-watch-later`，条件 `!disableWatchLater && !isAd && aid && !isCheese`；`v-show="!showStats"` 默认内联 `display:none`）→ DOM 中已有该元素，CSS `display:flex!important` 可覆盖显示（首页已验证此机制）。
- 三点菜单：仅首页卡片 `BiliVideoCard` 的 `more` slot 里有 `Kl`（`.video_card--more` + MoreDropdown `isHover` 模式）→ r68/r69 长按派发 `.more_dropdown` mouseenter 打开；热门各栏目/排行榜/动态卡片的 `BiliVideoCard` 没有 `more` slot（无 `.video_card--more`/`.more_dropdown`）；收藏卡片有自定义 `favorite_video_card--more`（`MoreDropdown` 默认 `isHover=false`、`showMenu=false`，仅点击打开）。→ 新页面只显示「稍后再看」，不显示/不打开三点菜单；首页分支保持原样。

## 2. 修法（补丁 `patches/fixes/2026-12-29-r78-card-longpress`，`inner: main/assets/bili-preload.js`，3 处）

1. r69 CSS（`bpc-touch5-r69-style`）在首页两条规则后追加通用规则：
   - `html.bpc-touch-input .bili-video-card.bpc-longpress-hover .bili-watch-later{display:flex!important}`
   - `html.bpc-touch-input .bili-video-card.bpc-longpress-hover .bili-video-card__mask{visibility:hidden!important;opacity:0!important}`
2. `cardAt(t)`：保留首页 `t.closest('.app_home--video-item')` 优先；否则 `var vc = t.closest('.bili-video-card'); if (vc && vc.querySelector('.bili-watch-later')) { return vc; }`；否则 null。
   - 仅匹配确实含 `.bili-watch-later` 的卡片（广告/无 aid/课堂卡片不触发，也不会对无按钮卡片硬塞空状态）。
   - `cardAt` 仍排除 `.video_card--more, .bili-watch-later, button, [role="button"], input, textarea, select, .more_dropdown` 上的按下（按钮、菜单、稍后再看按钮自身不走长按）。
3. `openCardHover` 的日志由 `card longpress open` 改为 `card longpress open cls=<card.className 前 96 字符>`，便于真机 hilog 确认命中的是首页外层还是 `.bili-video-card`。

## 3. 产物 / 构建

- asar：**84 补丁** md5 `f14ee0cfc535ac58da94df0fc7bf876d` / sha256 `83c160a64b1680504cd7a803fe1d7d767f1653266dfff2f9c5d33076a0841a7e` / 79,350,072 B；`verify_asar.py` PASS；preload 262,421 B（delta 227,067）；preload `node --check` PASS。
- 版本 `1.21.2.3137` / `102103137`；构建 `python3 scripts/build-signed.py --product default --build-mode release`，BUILD SUCCESSFUL in 1 min 9 s 88 ms。
- signed HAP 309,208,668 B，sha256 `afce96faec27187591bfc076b62daeb3ec708534c484f12685b9f9ddfa223481`；unsigned HAP 307,588,873 B，sha256 `47b31a6834813d3ad5f88dfdd1c8159d2b72b374a8d65d40c898450d39fbdee3`；已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3137-{signed,unsigned}.hap`。
- HAP 内 `module.json` 版本 102103137/1.21.2.3137；HAP 内 asar md5 `f14ee0cf…`；HAP 内 preload 含 r78 标记/通用 CSS/`var vc = t.closest('.bili-video-card')`。

## 4. 主人验证

- 2026-12-29 23:5x 主人反馈「OK啦，辛苦鲸鲸啦，没啥问题了，上传发行版吧」→ r78 核验通过，放行上传。
- 验证覆盖：热门（综合热门/每周必看/入站必刷/排行榜）、动态、收藏卡片长按显示「稍后再看」并能点；无三点按钮卡片不弹菜单；首页行为不变。

## 5. 发行版上传

- 主人 2026-12-29 23:5x 反馈「OK啦，辛苦鲸鲸啦，没啥问题了，上传发行版吧」→ r78 核验通过，放行上传。
- tag `v1.21.2.3137` → `2e0ed8a`（已 push gitcode）；release `1.21.2.3137（r78）`（`release_status: latest`，`prerelease: false`，body 为 r62–r78 平板适配合集说明）；`GET /releases/latest?type=latest` 复核 = `v1.21.2.3137`。
- 上传：GET `upload_url`（access_token）→ OBS 预签名 PUT（带返回 headers，curl `-T`）：signed 309,208,668 B 239s 一次成功（HTTP 200，asset `510577`）；unsigned 307,588,873 B 40s 一次成功（HTTP 200，asset `510581`）。
- 匿名 Range 校验：`releases/download/v1.21.2.3137/<name>` → 302 → 206，`Content-Range: bytes 0-0/309208668` / `bytes 0-0/307588873`，与本地大小一致。
- 同版本前身 `v1.21.2.3136`（r77）此前已按主人指示撤回（见 `docs/sessions/2026-12-29-r77-startup-ime.md` §7）；本次发行版为 r78 修复后的最终版。
