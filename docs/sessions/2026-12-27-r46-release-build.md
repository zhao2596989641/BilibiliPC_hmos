# 2026-12-27 · r46 改用 release 构建模式出包（1.21.2.3106，待主人试装后再上传）

> 基线：r45 `dd2d5c2`（1.21.2.3105 / 102103105，debug 构建；signed 310,569,767 B；发行版 `v1.21.2.3105`）。
> 主人 19:2x：「上传的是 debug 还是 release？」→ 核查：r40–r45 全是 `--build-mode debug`（module.json `buildMode: debug` / `debug: true`）；主人：「日用应该 release 更好」→ 指示「那就出 release，你先出，然后给我安装命令，我先安装试试，如果没问题再上传」。

## 1. 做法

- 版本：`AppScope/app.json5` → **`1.21.2.3106` / `102103106`**（小版本 +1；新版本号避免与 debug 的 3105 同号）。
- 构建：`python3 scripts/build-signed.py --product default --build-mode release`（build-signed.py 支持透传参数，签名用本地 `build-profile.signing.json5` 的 DevEco 自动签名）。
  - 日志：`BUILD SUCCESSFUL in 58 s 852 ms`；模板已恢复。
- HAP `module.json` 核对：`buildMode: release` / `debug: false` / `versionName 1.21.2.3106` / `versionCode 102103106` / `deviceTypes: ["2in1","tablet"]`；asar md5 仍 `f6192e9f…`。
- 产物（尺寸比 debug 略小，符合预期）：
  - **signed HAP 309,020,384 B / sha256 `1f1173c033ef6228eb425c8d14a9a69ae1fbc7a6a32149af89f038ca5fd0df6f`**
  - **unsigned HAP 307,400,931 B / sha256 `bbc193771b6357d3fcf1d6154bcedb76b48469be516c03d59b7ae7976dcaebe0`**
- 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3106-{signed,unsigned}.hap`；`构建说明.md` 加 r46 段（含平板安装命令）。
- 版本/文档 commit；**发行版暂未上传**（等主人平板试装通过）。

## 2. 平板安装（主人 hdc targets：`127.0.0.1:36975`=本机、`59LYD25814200552`=平板）

```bash
hdc -t 59LYD25814200552 install -r "/storage/Users/currentUser/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3106-signed.hap"
```

- 多设备必须 `-t <connect-key>` 指定平板（否则 hdc 报 multiple targets / 不确定目标）。
- 若报签名校验失败（如 9568289/9568263 类）：说明平板的 UDID（59LYD25814200552）不在当前调试签名 profile 的 device-ids 里 → 需在 DevEco 设备管理里把平板加为该账号的调试设备、重新自动签名（生成新 p7b）后再出包。
- 本机（2in1）也可 `hdc -t 127.0.0.1:36975 install -r <同一文件>` 或直接 `hdc install -r`。

## 3. 待办

- [ ] 主人平板试装 r46 release 包，验收核心链路（启动/登录/播放/直播/三键/托盘/播控）。
- [ ] 通过后：tag `v1.21.2.3106` + GitCode 发行版 `1.21.2.3106（r46）` 上传 signed/unsigned；并更新 STATUS/README/TASKS/LOGBOOK。
