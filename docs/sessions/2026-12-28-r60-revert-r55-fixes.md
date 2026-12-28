# 2026-12-28 · r60 · 回退到 r55 + 修两个 r55 bug（本轮不出包）

> 版本：`1.21.2.3120` / `102103120`（r60，**未构建**）
> 触发：主人 09:2x：「直接回退到 r55 版本，不要做任何额外的内容，只是回退；回退之后 r55 还有两个 bug（① 上下滑音量/亮度时如果同时左右滑，进度条也会滑动；② 非全屏状态下下方 UI 没做避让）把这些 bug 顺便修了；修完先不用出包，平板不在手边；这一轮先回退和修 bug，HDR 下一轮再做」。

## 一、回退（r56–r59 全部撤销）

- `git checkout d2bc329 -- .`（r55 提交）恢复全部 tracked 文件；删除 r56–r59 新增文件（sessions r56–r59、`patches/features/2026-12-27-player-touch-gestures-v3`、`patches/features/2026-12-28-pad-ui-insets`）；asar 恢复 r55 终版（从 r55 signed HAP 抽出的 `4ece7cdd9fe590331138649a5f8f4567` / 79,235,787 B / 46 补丁）。
- 即：撤销 r56 非沉浸式布局 / AppWindowAdapter restorePadNonImmersive / preload v3 去 CSS 避让；r57 expandSafeArea + setWindowBackgroundColor；r58 沉浸布局 + ArkUI Row padding + bpcSafeTopPx/bpcSafeBottomPx；r59 pad-insets / bpcPadNormal / MediaSessionAdapter top/pad / NodeHandleWindow·Index 的 r58 props。
- 保留 r55 全部内容：触屏手势 v2（按输入源严格分流、单击延迟 320ms 判双击、全屏返回先退全屏、全屏 HUD、竖滑亮度/系统音量）；r54 的 core.js touch-input 系列补丁、AppWindowAdapter.setWindowBrightness、AVVolumePanel、SystemThemeFile.deviceType；r55 的 `WebAbility` 平板 `setWindowLayoutFullScreen(true)` + 状态栏可见 + 透明系统栏。

## 二、在 r55 上修的两个 bug

### bug ①：上下滑音量/亮度时同时左右滑 → 进度条跟着动
- 根因（r55 回退后的状态）：preload 不拦事件后，B 站 Hammer 的 `Pan`（`DIRECTION_ALL`, threshold 20）按当前主导轴识别；竖滑途中横向分量一度大于纵向时 `e.direction` 变横向 → 发 `panright/panleft` → 进度条动。r55 锁轴在 `>14px && dy>1.25dx` 才锁竖向，斜向阶段被 Hammer 抢到。
- 修：新增补丁 `patches/features/2026-12-28-touch-gestures-v3`（replace 模式，old=v2 手势片段、new=v3）；在 r55 v2 片段上只做三处改动：
  1. 锁轴改为「任一轴先超过 **12px** 即按主轴锁定」：`ady>12 && ady>=adx` → vertical；`adx>12 && adx>ady` → horizontal；
  2. 竖向锁定后**捕获阶段** `window.addEventListener('touchmove', e => { if (g && g.kind==='vertical') e.stopImmediatePropagation(); }, {capture:true})` —— B 站 Hammer（`TouchInput` 在 `videoPerch` 上听 touchstart/touchmove/touchend）收不到竖滑后续移动 → 不触发横向 pan；`touchstart/touchend` 不拦，Hammer 收尾正常（singletap/doubletap 已在 core.js 置空，无副作用）；双指按下时清空单指手势（停止拦截，双指倍速不受影响）；
  3. 横向锁定仍完全放行给 Hammer 拖进度（「先滑进度条再上下滑没事」保持）。
- **保留 r55 的 `html.bpc-avoid-bottom .bpx-player-control-wrap{bottom:var(--bpc-bottom-avoid)}` CSS 与 applyAvoid 逻辑**（r56 v3 曾删掉，本次 r60 v3 是基于 r55 v2 的最小改动）。

### bug ②：非全屏下方 UI 没避让小横条（`--bpc-bottom-avoid` 没生效）
- 根因：r55 的 `/touch?type=state` 回 `bottom` = `AppStorage.bpcBottomAvoidPx`，该值在 `onPadWindowStageCreate()` 里读；但本机 `isSystemModePc=true`，该函数不执行 → `bottom=0`（r55 日志 `state … bottom=0.0`、无 `navAvoid` 日志）→ CSS `--bpc-bottom-avoid: 0px` 空转。
- 修：`web_engine/src/main/ets/ability/WebAbility.ets` 平板块（`deviceType==='tablet'`，必执行）直接读 `getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect.height`（本机 r55 日志实测 `bottom [910 1781 980 59]` → **59px**）→ `AppStorage.setOrCreate('bpcBottomAvoidPx', nb)`，并监听 `avoidAreaChange`（TYPE_NAVIGATION_INDICATOR）更新；日志 `[touch] navAvoid bottom=…` / `[touch] navAvoid change bottom=…`。
- 下游 r55 逻辑不变：`MediaSessionAdapter /touch?type=state` 继续返回 `bottom`（读 bpcBottomAvoidPx）；preload v3 收到 `bottom`（÷devicePixelRatio=CSS px）→ `--bpc-bottom-avoid` + 非全屏时 `html.bpc-avoid-bottom` → `.bpx-player-control-wrap { bottom: var(...) }`；HTML 全屏时不加 class（全屏不处理）。
- 只作用于播放器页（`player.html`）的播放器控制条；主页面不处理。

## 三、状态 / 产物（本轮未出包）

- asar：md5 `05536c45fe6db30fc8c5c6f4c39bf116` / sha256 `80c33abd74da6cae4e780b0186f6a93c5d9994c049a3b092fba7b89a520f1c3a` / 79,237,305 B / **47 补丁**（r55 的 46 + touch-gestures-v3）；`verify_asar.py` PASS；preload `node --check` 通过。
- 版本：`1.21.2.3120` / `102103120`（AppScope/app.json5）。
- **未构建 HAP、未复制 Download、未上传 GitCode 发行版**（主人平板不在；晚上回来再出包与平板验证）。
- 构建命令（下次）：`python3 scripts/build-signed.py --product default --build-mode release`。

## 四、晚上平板验证清单

1. 竖滑亮度/音量时同时左右滑 → 进度条不动；单独横滑仍拖进度；双指倍速仍可用。
2. 非全屏播放器：底部控制条（进度条/清晰度/倍速/音量/全屏钮）整体上移约 27.8 CSS px（59px ÷ 2.125），不压底部小横条；全屏不处理。
3. r55 已验项回归：触屏单击延迟 320ms 判双击、竖滑后点击/双击正常、全屏返回先退全屏、全屏 HUD、鼠标/键盘走桌面逻辑、2in1 不变。
4. 日志：`[touch] navAvoid bottom=59`、`[touch] state … bottom=27.8`（或 CSS px）、`[touch] diag … v3=1`。

## 五、回退说明（供以后查）

- r56–r59 的提交（`6213fd7`、`0e0a42d`、`324ca72`、`9cbe270`）仍保留在 git 历史里（已 push 到 gitcode main）；r60 提交是把树恢复为 r55 + 两修复。以后若要重新尝试平板避让，可参考这些提交与它们的 session 文档（已在 r60 删除，可从 git 历史取回）。
- HDR 相关工作按主人要求留到下一轮（待办见 `docs/TASKS.md` HDR 段）。
