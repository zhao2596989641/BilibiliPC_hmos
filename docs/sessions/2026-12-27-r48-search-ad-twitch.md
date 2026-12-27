# 2026-12-27 · r48 修搜索页广告卡 5 秒抽搐（verifyDoc 把骨架态广告项还原→再藏）

> 基线：r47 `74aab15`（1.21.2.3107 / 102103107，release 构建；signed 309,020,120 B；asar `f6192e9f…` / 79,206,817 B / 37 补丁）。

## 1. 现象与证据

- 主人 20:0x：「搜索页会固定时间抽搐一下，感觉像是屏蔽广告的问题，可能那个卡片会突然出现，然后紧接着被屏蔽掉」；截图（`原神ost` 搜索）：**第一行第三格是一个空骨架格**（灰圆角封面 + 灰条，即 `.bili-video-card__skeleton`）。
- 日志：`hdc -t 127.0.0.1:36975 shell hilog > /tmp/search-hilog.txt`（20:00–20:01，19,017 行）——只有 chromium/Ace 噪声，**没有 adblock 探针**（`probe()` 走本地 HTTP `/probe`，O4 server 不落 log）。根因靠代码 + 截图推。
- 代码（`app.asar` 内 `main/assets/bili-preload.js` 的 adblock v3）：
  - search 隐藏对象 = `.video-list-item`（display:none!important + `data-bili-ad-hidden=1`），外加 CSS `:has()` 规则；
  - **每 5 秒** `setInterval(() => { injectCss; verifyDoc }, 5000)`；`verifyDoc` 对已藏元素：`stillAd = h.querySelector(AD_SEL_SEARCH) || h.querySelector(PINK_SEL)`，false 就 `removeProperty('display')` 还原（本意是 Vue 复用成正常卡时自愈）；
  - 搜索页视频广告用 `BiliVideoCard`（search.8cefc34f.js）：内容按 `isCardVisible`（`td(u, isIntersecting => p.value=Y)`，IntersectionObserver）**条件渲染**——不可见时只渲染骨架屏 `<div class="bili-video-card__skeleton" :class="{hide:!skeleton&&isCardVisible}">`，广告标记（`.bili-video-card__stats__ad-icon` / `__info--author-rcmd` / `.danmaku-icon` / PINK 图标）随内容一起卸载。
  - 死循环：藏整项 → IO 不可见 → `isCardVisible=false` → 广告标记卸载、只剩骨架屏（无 hide 类）→ 5s 后 verifyDoc 找不到标记 → 还原 display → **骨架格闪一下**（= 截图那格）→ IO 可见 → 内容回来带标记 → CSS :has/扫描又藏 → … **固定 ~5 秒抽搐**。

## 2. 修法（r48）

- 新 asar 补丁 `patches/fixes/2026-12-27-search-ad-skeleton`（replace `main/assets/bili-preload.js`）：verifyDoc search 分支加：
  ```js
  if (!stillAd) {
    var skel = null;
    try { skel = h.querySelector('.bili-video-card__skeleton'); } catch (eSk0) {}
    if (skel && skel.classList && !skel.classList.contains('hide')) { stillAd = true; }
  }
  ```
  即「骨架态（无 hide 类的骨架屏）= 仍是广告卡，不还原」；正常已渲染卡骨架带 `hide`（visibility:hidden），仍走原逻辑。
- asar：md5 `25a25448965ed4ed645ffbbede12a547` / sha256 `7b02a1dc20074ea493f547da1ff801beae26831fa3d199042f57b3daffc5c567` / **79,207,798 B**（38 补丁）；preload 147,672 B；manifest（replay_order/patches/result/note）已更新；`scripts/verify_asar.py` **PASS**；备份 `/tmp/bpc-backups/app.asar.bak-f6192e9f`。
- 版本：`1.21.2.3108` / `102103108`（r48）。含 r47 平板全屏修复。
- 构建：`python3 scripts/build-signed.py --product default --build-mode release` → BUILD SUCCESSFUL in 48 s 658 ms。
  - **signed HAP 309,027,332 B / sha256 `ab843128c3cb91450a30b289be07f5b7e8a0b1681f4da63c97ef41bf03e32dbc`**
  - **unsigned HAP 307,402,176 B / sha256 `2120e58e650abed299715d3dd25c1a2604fbda27fa5e744fcebacafd4350e3d6`**
  - HAP 内 `module.json`：`1.21.2.3108` / `102103108` / `buildMode: release` / `debug: false` / deviceTypes `["2in1","tablet"]`；asar md5 `25a25448…` 一致。
  - 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3108-{signed,unsigned}.hap` + `构建说明.md` r48 段。

## 3. 待主人验收

- 本机装 r48：`hdc -t 127.0.0.1:36975 install -r …/哔哩哔哩-1.21.2.3108-signed.hap` → 搜索页看：空格子消失（结果是连续补位）且不再 5 秒抽；正常结果不丢。
- 平板装 r48 顺带验 r47 全屏修复。
- 若不满意想回退 adblock：`localStorage.__bili_adblock_off='1'` 后刷新（原开关保留）。
- 未上传发行版（等主人验收）。

## 4. 发行版（2026-12-27 20:2x 已上传）

- tag `v1.21.2.3108`（指向 `48e28c5`）；GitCode 发行版 `1.21.2.3108（r48）` 已建。
- 附件：`哔哩哔哩-1.21.2.3108-signed.hap`（asset **499753**，309,027,332 B）、`哔哩哔哩-1.21.2.3108-unsigned.hap`（asset **499755**，307,402,176 B）；digest 与本地 sha256 一致。
- 匿名 Range：signed `206 bytes 0-0/309027332`；unsigned `206 bytes 0-0/307402176`。

## 5. 2026-12-27 20:3x 补：发行版「最新版」标记

- 主人指出：推发行版要带「最新版」字段，否则 GitCode 页面不会自动呈现最新版。
- 查 API：创建/更新 Release 的 `release_status` 字段：`pre`（预发布）/ `latest`（最新版本）（[创建 Release](https://docs.gitcode.com/docs/apis/post-api-v-5-repos-owner-repo-releases/)、[更新 Release PATCH /releases/:tag](https://docs.gitcode.com/docs/apis/patch-api-v-5-repos-owner-repo-releases-tag/)）。
- 现状：`v1.21.2.3105` 之前是 `latest`，新建的 `v1.21.2.3108` 是 `none`。
- 处理：`PATCH /api/v5/repos/zhao2596989641/BilibiliPC_hmos/releases/v1.21.2.3108`（name/body 原样 + `release_status:"latest"`）→ 200；复检列表：**3108 = latest，3105 变 none**；`GET /releases/latest?type=latest` → `v1.21.2.3108`。
- **以后创建发行版要带 `"release_status":"latest"`**（D-025）。

