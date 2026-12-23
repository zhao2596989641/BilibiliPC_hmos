# feat(is-ohos v1) — 渲染层平台识别注入（2026-12-23）

## 背景

- 上游 `main/app.js` 的主进程 `IS_OHOS = !!process.platform.match(/(harmony|ohos)/i)` → CPF 下为 **true**；
- 但渲染层拿到的 `app/getInitInfo` 来自 `index.js` 的兜底 handler，硬编码 `IS_LINUX:!0`、无 `IS_OHOS`、`platform:"linux"`；
- ⇒ 主进程按 OHOS、渲染层按 Linux，上游的 OHOS 适配分支（三键/托盘/阴影/CSS 等）在渲染层不生效。旧仓 `feat(is-ohos v1)` 就是补这一行。

## 改动（`index.js`，1 处）

`app/getInitInfo` 兜底返回对象：

- 旧：`IS_LINUX:!0,...,appId:"",platform:"linux"`
- 新：`IS_LINUX:!1,...,IS_OHOS:!0,appId:"",platform:"ohos"`

（与旧仓 `feat(is-ohos v1)` 一致；`old.txt` / `new.txt` / `patch.json`。）

## 应用

```bash
python3 patches/apply_patch.py patches/features/2026-12-23-is-ohos-inject
```

当前构建（在 `fix(window-replace v1)` 之上叠加）：
- asar：79,070,029 B / md5 `ebedae32f110bca6b3938f1722adb49e` / sha256 `9800f1f333900b0e819c2e10f587959486939e4448310c74ed6d4e3af41619dd`
- 补丁清单：`fix(window-replace v1)`（main/app.js）+ `feat(is-ohos v1)`（index.js）
- 上游原包备份：`/tmp/app.asar.upstream-v1.21.2-1`（sha256 `33e69726…`）

## 待验证（主人）

- 启动/登录/首页/播放/全屏/小窗是否仍正常（无回归）；
- 观察界面是否有变化（三键位置/配色、托盘、窗口阴影/主题等，上游 OHOS 分支生效后的表现）。
- 若出现异常，导出 hilog 并说明现象；可随时用 `git`/备份回退（撤销本补丁只需去掉 index.js 这处替换）。
