# 2026-12-23 会话记录：Phase 1 · 上游 v1.21.2-1 app.asar 替换默认 app

> 线：主对话（Phase 1）｜状态：signed HAP 已构建，**待主人安装验证播放链路**。

## 一、上游选择与下载

- 核对 `msojocs/bilibili-linux` 最新 release：**v1.21.2-1**（2026-12-17 发布），旧仓基线是 v1.21.1-1。
- 资产：`bilibili-asar-v1.21.2-1.tar.gz`，GitHub API size **63,174,485 B**，digest sha256 **`337acdf75746b35f5c292ea5e64faf9b0e14aa1a3d007a70162625491bc68de2`**。
- 首次 GitHub 直连下载被截断（17,036,227 B），`curl -C -` 续传也很慢；改用镜像 `https://ghfast.top/https://github.com/...` 秒下完整包，sha256 与 GitHub digest 一致。
- 解包内容（`app/`）：`app.asar`、`app/`（7842 文件解包副本，~100MB，仅 DEBUG=2 用）、`app.asar.unpacked/`（25 文件，1,970,889 B）、`extensions/bilibili/`（4 文件，8,603,391 B）、`app-update.yml`、`transcribe.py`；另有 `bin/bilibili`（Linux 启动脚本，不用）。
- asar 实测：**79,069,690 B / 7,842 文件 / 无 unpacked 节点 / package.json version 1.21.2**；sha256 **`33e69726ef2b09bab6464ffd6183b2eb1b7544f383eb63f6b1bab43c04d1177a`**，md5 `d044af22a1b557de8e3bece70bf0343f`。
- ⚠️ 上游 tar 内 `app-asar.sha256` 写的是 `560ca77c…`，与实际 asar sha256 不一致（上游校验文件未随包更新）；本项目的 manifest 以实际计算值为准。

## 二、放置（未打补丁）

- 默认 app（CPF v40 官方 3 个文件：main.js / package.json / electron_white.png）归档到 `vendor/cpf/v40/default-app/app/`，从 resfile 移出。
- `web_engine/src/main/resources/resfile/resources/` 放入：`app.asar`、`app.asar.unpacked/`、`extensions/`、`app-update.yml`、`transcribe.py`。
  - 不放 `app/`（100MB 解包副本），运行用 `app.asar`；也放得下但不必要。
- 为什么需要 `extensions/`：上游 `index.js` 的 `registerExtension()` 会 `loadExtension(path.join(path.dirname(app.getAppPath()), "extensions") + "/bilibili")`，即 `resources/extensions/bilibili`。
- 这些上游运行资源全部被 `.gitignore` 忽略（`/web_engine/src/main/resources/resfile/resources/`），不入库、不用 LFS；来源/哈希记在 `vendor/asar/v1.21.2-1/manifest.json`。
- 新增工具：`scripts/fetch-asar.sh`（下载并放置）、`scripts/verify_asar.py`（校验 manifest 与 asar 结构，当前 PASS）、`tools/gather-logs.sh`（旧仓日志脚本适配 bundle `com.lyldeer.bilibiliPC`）。

## 三、构建与校验

- `devecocli build --product default --build-mode debug` → `BUILD SUCCESSFUL in 55 s 710 ms`。
- `electron/build/default/outputs/default/electron-default-signed.hap`：**310,008,674 B**。
- HAP 内核对：`resources/resfile/resources/app.asar` sha256 = `33e69726…`（与上游一致）；无默认 app `resources/app/main.js`；`extensions/bilibili/*` 存在；3 个 so 存在；`module.json` bundleName `com.lyldeer.bilibiliPC` / 0.0.1 / 1000000 / `2in1`。
- `hap-sign-tool verify-app` → `hap verify successed!`。

## 四、静态观察（重要，供真机对照）

1. **上游 v1.21.2-1 没有我们旧仓的 `IS_OHOS` 补丁**：`index.js` 里 `app/getInitInfo` 兜底仍返回 `IS_LINUX:!0`、无 `IS_OHOS`、`platform:"linux"`；而主进程 `main/app.js` 里 `IS_OHOS = !!process.platform.match(/(harmony|ohos)/i)`（旧文档实测 libelectron 让 `process.platform` 返回 `harmony`/`ohos`）→ 主进程按 OHOS、渲染层按 Linux，可能存在不一致。先按未补丁验证，看现象再决定是否加回 `IS_OHOS:!0` + `platform:"ohos"` 最小补丁。
2. **7 个 `.node` 原生模块**：全部为 N-API（含 `napi_register_module_v1` / `napi_*` 符号），非 v8 绑定；但平台/架构分别是：
   - `keep_pc_alive.node`：Windows PE x64（`IS_WIN` 才 require）
   - `mission-control`：macOS arm64/x64（`IS_MAC` 才 require）
   - `libnut-linux`：Linux ELF x86_64；`libnut-win32`：Windows PE x64；`libnut-darwin`/`node-mac-permissions`：macOS universal
   - 无 OHOS/arm64 版本。`@nut-tree/nut-js` 只在 `mouse`/`keyboard` 访问时 require；预计启动阶段不加载（真机日志确认）。
3. `extensions/` 与 `transcribe.py` 被主进程引用；`app-update.yml` 是更新配置（注入层可能覆盖）。

## 五、待主人验证（安装命令）

```bash
hdc install -r "/storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC/electron/build/default/outputs/default/electron-default-signed.hap"
```

验证项：① 能否启动（主窗口/登录窗出现）；② 登录（扫码/网页登录）；③ 首页内容加载；④ 点视频进入播放窗、能播放；⑤ 暂停几分钟后恢复；⑥ 切后台回前台；⑦ 全屏；⑧ 小窗。
若失败/异常：先在系统终端 `sh tools/gather-logs.sh --start` → 复现 → `sh tools/gather-logs.sh --stop`，把生成的 tar.gz 给我。
