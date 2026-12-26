# 2026-12-27 · r42 升版 1.21.2.3102 + 发布 signed/unsigned 包

> 基线：r41 `0777717`（最小化窗口系统叉号关不掉 min-close v1）+ 许可证 `c47d30d`（MITNC-1.0）；asar `6c4253d7…` / 79,203,059 B。
> 主人 2026-12-27 00:2x 确认：按方案 A 升版本号，并上传 HAP 到 GitCode 发行版（v1.21.2.3101 补 r40 旧包 + 新版本 v1.21.2.3102 挂 r41 修复包）。

## 1. 版本号（旧项目规则，DECISIONS D-016）

```
versionName = <上游 major>.<上游 minor>.<上游 patch>.<自编译段 4 位>
自编译段 = [第几个大版本][中版本][小版本 2 位]
versionCode = 1 | 补零 minor(3 位) | 0 | 自编译段 4 位
```

- 上游 `bilibili-linux` v1.21.2-1 → 前三段 `1.21.2`；第 3 个大版本、中版本 1、小版本 **02** → `3102`。
- → **`versionName = 1.21.2.3102` / `versionCode = 102103102`**（`AppScope/app.json5`）。
- 内容：r41 最小化窗口系统叉号关不掉修复（`MediaSessionAdapter.knownPlayerWindows` + `WebAbility.onPrepareToTerminate` 延迟 `AppWindowAdapter.hideIfMinimized` → `hideWindow` → `hideAbility`）+ r40 版本号规则 + 许可证 MITNC-1.0。

## 2. 构建（`python3 scripts/build-signed.py`，BUILD SUCCESSFUL in 30 s 976 ms，模板已恢复）

| 包 | 大小 | sha256 |
|---|---|---|
| signed `electron-default-signed.hap` | **310,548,886 B** | `10ce5494e520ef59c41e211e041b82fb418403876436b27af53a4f844bf92f69` |
| unsigned `electron-default-unsigned.hap` | **308,924,098 B** | `bf36610da1e9da475e276ebff069271318f88655c796522d8b45327cf49adcb7` |

- HAP 内 `module.json` 核对：bundleName `com.lyldeer.bilibiliPC` / versionName `1.21.2.3102` / versionCode `102103102` / debug true；`ets/modules.abc` 含 `hideIfMinimized` / `knownPlayerWindows` 关键字。
- asar 不变：md5 `6c4253d77a3d52c50633ed3347285a9b` / 79,203,059 B（上游 v1.21.2-1 + 30 补丁）。
- 已复制到发布目录 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/`：`哔哩哔哩-1.21.2.3102-signed.hap`、`哔哩哔哩-1.21.2.3102-unsigned.hap`（r40 的 `…3101-*.hap` 保留同目录）。

## 3. GitCode 发行版与 HAP 附件（方案 A）

- 旧 tag `v1.21.2.3101`（r40 `b98a1c7`）：创建 GitCode 发行版并补传 r40 包 `哔哩哔哩-1.21.2.3101-signed.hap`（310,538,766 B / `f6c2b15f…`，asset id 497071）与 `哔哩哔哩-1.21.2.3101-unsigned.hap`（308,917,834 B / `bae179a5…`，asset id 497069）。
- 新 tag `v1.21.2.3102`（r41 修复 + r42 版本号提交 `5d1c48f`）：创建发行版并上传 `哔哩哔哩-1.21.2.3102-signed.hap`（310,548,886 B / `10ce5494…`，asset id 497073）与 `哔哩哔哩-1.21.2.3102-unsigned.hap`（308,924,098 B / `bf36610d…`，asset id 497072）。
- **匿名 Range 下载实测通过**（`curl -L -r 0-0`，302 → file-cdn 206，`Content-Range` 总长与文件字节一致）：
  | 发行版 | 附件 | 完整大小 |
  |---|---|---|
  | `v1.21.2.3101` | signed / unsigned | 310,538,766 / 308,917,834 B |
  | `v1.21.2.3102` | signed / unsigned | 310,548,886 / 308,924,098 B |
- 下载页：`https://gitcode.com/zhao2596989641/BilibiliPC_hmos/releases/tag/v1.21.2.3102`（发行版标签页 Kind「发行版」）；`v1.21.2.3101` 同理。
- 上传过程中有一次上传在 41MB 处被网络中断（`curl 56`），已用新 upload_url 重试成功；OBS 预签名 URL/headers 为一次性，重试必须重新申请。
- 上传通道：GitCode API `GET /repos/{owner}/{repo}/releases/{tag}/upload_url?file_name=…`（`access_token`）→ OBS 预签名 `PUT`（带返回 headers）→ 回调登记附件。**注意**：GitCode 附件上传不是 `POST …/attach_files`（该路由 404），也不是直接 `PUT` 不带 headers。
- 附件命名按主人此前要求：`哔哩哔哩-<versionName>-signed.hap` / `哔哩哔哩-<versionName>-unsigned.hap`，与 `Download/…/Bilibili-PC/` 一致。

## 4. 文档

`AppScope/app.json5` 版本；`README.md` 当前阶段；`docs/STATUS.md` 最后更新/当前构建行；`docs/TASKS.md` §十二；`docs/LOGBOOK.md`；`docs/DECISIONS.md` D-016 补充 r42 实施记录（或新增行）；`vendor/asar/v1.21.2-1/manifest.json` local_build.note；session 本文件。
