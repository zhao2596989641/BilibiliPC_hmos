# r76 · 播放页顶栏 Linux 扩展按钮配色 / 字体 / 间距修正

- 时间：2026-12-29 22:26–22:3x
- 基线：r75 `1.21.2.3134`
- 版本：**r76 = `1.21.2.3135` / versionCode `102103135`**（release，待主人平板验证）
- 触发：主人反馈浅色模式下顶栏「扩展功能 / 弹幕时间轴」图标仍是白色；文字观感与左侧原生「回到主界面」不一致；前进/后退箭头左右间距不等，要求左边与中间箭头不动、只调右边扩展按钮间距与左间距对齐。

## 1. 核实结论

- 按钮来源：外部扩展 `extensions/bilibili/page.js`（由 `content.js` 注入；随 asar 配套目录、独立于 asar，`bilibili.css` 同步由 content.js 加载）。播放页入口 `yG()` 在 `.app_player--header-left` 末尾 append 一个 `<div class="extension">`，React 渲染两个 `span.app_player--header-home` 按钮：`扩展功能`、`弹幕时间轴`。
- 图标：两个 SVG 的 `<path>` 都硬编码 `fill="#ffffff"`（弹幕时间轴另加 `className="fill-212121"`，但全项目无任何 `.fill-212121` CSS 定义，仍为白色）→ 浅色按钮上白图标几乎不可见；鼠标/深色下看不出。原生「回到主界面」图标走 `currentColor` 跟随播放页主题。
- 主题：`render/player.html` 启动时按 `biliBridgePc.callNativeSync("app/getTheme","PlayerWindowTheme")` 给 `html` 加 `bili_light` / `bili_dark`；`--text1`（`--Ga10`）在浅色为 `#18191C`、深色 `#E7E9EB`（`index.0990c15c.css` / `lib/theme`）。因此图标改为 `currentColor` 即跟随**播放页自己的实际主题**（不是系统/主页主题）。
- 文字：截图取样三按钮文字主色一致（#181818），且都是 `span.app_player--header-home` 继承同一 body 字体；观感差异主要来自白色图标 + 扩展图标右距 `5px` 而原生 `.mr_4` 为 `4px`，且 `.text` 未显式声明继承。本次统一显式继承、图标右距改 4px，视觉与原生按钮一致。
- 间距：`.app_player--header-left` 为 flex；原生按钮后第一个 `.app_changep--icon` 有 `margin-left:10px`（左间距 10px），而 `.extension` 无 margin-left（右间距 0）→ 箭头组左右不等。修：`.extension{display:inline-flex;align-items:center;margin-left:10px}`，与左间距 10px 对齐；原生按钮与箭头组不动。

## 2. 改动

- 新扩展补丁：`patches/extensions/2026-12-29-r76-player-header`，目标 `extensions/bilibili/bilibili.css`（在 `@media(max-width:1040px){.extension .text{display:none}}` 后追加）：
  ```css
  .extension{display:inline-flex;align-items:center;margin-left:10px}
  .extension .app_player--header-home>svg{margin-right:4px!important}
  .extension .app_player--header-home>svg path{fill:currentColor!important}
  .extension .app_player--header-home .text{color:inherit!important;font:inherit!important;line-height:inherit!important}
  ```
- manifest：`extension_patches` 追加该条目（dir/file/size/sha256：bilibili.css 4,706 B / `c8dda8d7afed4db77e448ae84bb7ffdb6c3317873679fda751d416439e19db8e`）；asar 仍 82 补丁（未改 asar）；note 追加 r76。
- `AppScope/app.json5`：`1.21.2.3135` / `102103135`。
- 无 ArkTS / asar 改动。

## 3. 构建与产物

- `python3 scripts/build-signed.py --product default --build-mode release` → **BUILD SUCCESSFUL in 38 s 510 ms**（2026-12-29 22:3x）。
- asar：82 补丁，md5 `41c6ed02e959e51032c0c5e7dd6cd67d` / 79,348,552 B（未变）；`verify_asar.py` PASS（extension_patches 2 条：page.js 8,569,349 B、bilibili.css 4,706 B 均校验通过）。
- 产物（已复制 Download）：
  - `哔哩哔哩-1.21.2.3135-signed.hap`：309,210,187 B / sha256 `0b1753aa8d8ae3e6613b192ace9cb0f77c5a432ca971c29eb5000c10495f7f1b`
  - `哔哩哔哩-1.21.2.3135-unsigned.hap`：307,587,353 B / sha256 `e5a574245be0c309c8aacb222f28debc68b550a63ff089f9895394a70f3ca9c2`
  - HAP 内 versionCode=102103135 / versionName=1.21.2.3135；HAP 内 asar md5 与 manifest 一致；HAP 内 bilibili.css 已带新规则。
- 未上传 GitCode 发行版。

## 4. 待主人验证

- 播放页浅色主题（含播放页自己单独设为浅色、而系统/主页面为深色）：顶栏「扩展功能」「弹幕时间轴」图标应为深色（与文字一致），不再白；深色主题下应为浅色；切换播放器主题设置后三按钮图标/文字应一起变化。
- 顶栏三个按钮文字颜色/字重视觉一致；图标与文字间距与原生「回到主界面」一致。
- 前进/后退箭头组左右间距相等（均为 10px）：左边与「回到主界面」间距不变，右边「扩展功能」按钮左移/右移后与左边对齐；扩展两按钮内部 5px 不变。
- 顶栏功能不受影响：点扩展功能弹插件设置、弹幕时间轴弹调整面板、回到主界面/前后箭头正常。
