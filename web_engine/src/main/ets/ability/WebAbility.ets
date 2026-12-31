// Copyright (c) 2024 Huawei Device Co., Ltd. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import LogUtil from '../utils/LogUtil';
import fs from '@ohos.file.fs';
import window from '@ohos.window';
import { display } from '@kit.ArkUI';
import Want from '@ohos.app.ability.Want';
import AbilityConstant from '@ohos.app.ability.AbilityConstant';
import { ContextAdapter } from '../adapter/ContextAdapter';
import { AppWindowAdapter } from '../adapter/AppWindowAdapter';
import { deviceInfo, settings } from '@kit.BasicServicesKit';
import { DisplayAdapter } from  '../adapter/DisplayAdapter';
import { NativeThemeAdapter } from '../adapter/NativeThemeAdapter';
import { AbilityManager } from '../common/AbilityManager';
import { Configuration } from '@ohos.app.ability.Configuration';
import Inject from '../common/InjectModule';
import { AdapterType, CaptionButtonRect, WindowBound, WinLimits, WindowStatus } from '../interface/CommonInterface';
import CheckEmptyUtils from '../utils/CheckEmptyUtils';
import { WebBaseAbility } from './WebBaseAbility';
import { WindowStyle, IStyleData, IUpdateStyle } from '../common/WindowStyle';
import { CommandType, ConfigData } from '../common/Constants';
import { PermissionManagerAdapter } from '../adapter/PermissionManagerAdapter';
import { ConfigurationConstant } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import lazy { GlobalThisHelper } from '../utils/GlobalThisHelper';
import { CmdArgsHelper } from '../utils/CmdArgsHelper';
// feat(avsession): 系统播控中心转译层入口
import { MediaSessionAdapter } from '../adapter/MediaSessionAdapter';
import { ContinuationShareAdapter } from '../adapter/ContinuationShareAdapter';
// fix(quickbar-coldstart v1): 冷启动 Dock 快捷方式动作的补执行入口（appInit 之前的动作被暂存）
import { QuickBarTasks } from '../adapter/QuickBarTasks';
// feat(theme-system v3): 系统深浅色落盘给 Electron preload
import { SystemThemeFile } from '../utils/SystemThemeFile';
// fix(back-key v4, 2026-12-27 / r52): 系统返回请求写入（含 application 级路径）
import { BackRequestFile } from '../utils/BackRequestFile';
import { AutoStartFile } from '../utils/AutoStartFile';
import { PadModeFile } from '../utils/PadModeFile';
import { computePadContentRect } from '../utils/PadRectUtil';

const TAG: string = 'WebAbility';

interface SecondInstancePayload {
  argv: string[];
  workingDirectory: string;
  additionalData?: Object;
}

export class WebAbility extends WebBaseAbility {
  private static WINDOW_CLOSE: number = 1000;
  private abilityManager: AbilityManager | undefined = undefined;
  private displayAdapter : DisplayAdapter | undefined = undefined;
  private nativeThemeAdapter: NativeThemeAdapter | undefined = undefined;
  private contextAdapter: ContextAdapter | undefined = undefined;
  private createElectronWindowForExternalInstance: boolean = false;
  private restoreHiddenWindowForExternalRelaunch: boolean = false;
  // feat(decor-theme v1, 2026-12-24): 系统三键颜色跟随应用内主题（旧壳同款）
  private decorTimer: number = -1;
  // feat(status-immersive v1, 2026-12-31 / r83): 状态栏沉浸设置（app.js 落盘 .bpc-status-immersive，300ms 轮询；缺省 0=保持显示状态栏+顶部避让）
  private statusImmersiveTimer: number = -1;
  private statusImmersiveLast: number = -1;
  private statusBarStyleSig: string = '';
  // feat(syswinbtn v1, 2026-12-24): 系统三键接入（替换网页自绘三键）
  // decorStyleSig = 颜色+按钮几何签名；decorBtnState = 可见性状态（max/min/close 三位）；
  // windowSystemId = 本窗口 OHOS 系统窗口 id（与 preload 上报的小窗 wid 对账）。
  private decorStyleSig: string = '';
  private decorBtnState: string = '';
  private decorHeightSig: string = '';
  private windowSystemId: number = 0;
  // fix(pad-r68 v1): 上一次 windowStatus，用于识别自由多窗(FLOATING=4) ↔ 普通全屏/最大化切换。
  private lastWindowStatus: number = -1;
  // fix(pad-r71 v1, 2026-12-29): display scale 变化（普通模式 ↔ 自由多窗 dpi 2.125↔1.8）时本窗口视口重算。
  private displayChangeRegistered: boolean = false;
  private onDisplayChangeForViewport = (displayId: number): void => {
    try {
      if (deviceInfo.deviceType !== 'tablet') {
        return;
      }
      const win: window.Window | undefined = this.abilityManager?.getProxy(this.xcomponentId)?.getWindow();
      if (win === undefined) {
        return;
      }
      LogUtil.info(TAG, '[pad-top] display change id=' + displayId + ' -> nudge win=' + this.xcomponentId);
      this.scheduleViewportNudge(win, 250);
      this.scheduleViewportNudge(win, 900);
    } catch (eDispCb) {
      LogUtil.warn(TAG, '[pad-top] display change nudge failed: ' + JSON.stringify(eDispCb));
    }
  };
  // fix(fs-sync v1, 2026-12-29 / r72): app.js .bpc-fs-req 文件桥轮询状态（只处理 wid 匹配本窗口的新请求）。
  private fsReqTimer: number = -1;
  private fsReqLastT: number = 0;
  private fsReqStartAt: number = 0;
  private fsReqGen: number = 0;
  // fix(r74, 2026-12-29): 生命周期/内容就绪/按窗口状态/可清定时器
  private destroyed: boolean = false;
  private contentLoaded: boolean = false;
  private pageStorage: LocalStorage | undefined = undefined;
  private padFsFull: boolean = false;
  private timeoutIds: Array<number> = [];
  // perf(o2, 2026-12-25): setDecorButtonStyle 失败记忆（同一 sig 最多试 3 次，之后放弃直到 sig 变化）。
  private decorFailSig: string = '';
  private decorFailCount: number = 0;

  onConfigurationUpdate(config: Configuration) {
    if (config.colorMode !== undefined) {
      AppStorage.setOrCreate('systemColorMode', config.colorMode);
      this.nativeThemeAdapter?.setSystemNativeTheme(config.colorMode);
      // feat(theme-system v3): 系统深浅色变化 → 落盘，preload 轮询到后重新上色并广播 config/themeChange
      try {
        SystemThemeFile.writeByMode(this.context, config.colorMode);
      } catch (eSysThemeWrite) {
        LogUtil.warn(TAG, 'write system theme file failed (configUpdate): ' + JSON.stringify(eSysThemeWrite));
      }
    }
    if (config.fontSizeScale !== undefined) {
      this.displayAdapter?.onSystemFontSizeChange(config.fontSizeScale);
    } else {
      this.displayAdapter?.onSystemFontSizeChange(1.0);
    }
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam) {
    LogUtil.info(TAG, '[ohoswindow] in WebAbility onCreate.');
    super.onCreate(want, launchParam);
    this.contextAdapter = Inject.get(ContextAdapter);
    const hiddenWindowId = this.contextAdapter.getHiddenWindowId();
    if (this.electronManagedWindow) {
      this.contextAdapter.clearHiddenWindowId(this.xcomponentId);
    }
    this.restoreHiddenWindowForExternalRelaunch =
      GlobalThisHelper.isLaunched() && !this.electronManagedWindow &&
      this.context.abilityInfo.name === 'EntryAbility' &&
      hiddenWindowId !== '';
    if (this.restoreHiddenWindowForExternalRelaunch) {
      // The visible UIAbility was terminated by BrowserWindow.hide(), but the
      // BrowserWindow and its ArkUI node are still alive. Reuse the system's
      // desktop relaunch ability as that window's new host instead of creating
      // a second placeholder ability and racing it against BrowserWindow.show().
      this.abilityId = hiddenWindowId;
      this.xcomponentId = this.abilityId;
      this.electronManagedWindow = true;
    }
    this.createElectronWindowForExternalInstance =
      GlobalThisHelper.isLaunched() && !this.electronManagedWindow &&
      !this.restoreHiddenWindowForExternalRelaunch;
    this.nativeContext.OnAbilityCreated(this.abilityId);

    this.abilityManager = Inject.get(AbilityManager);
    this.nativeThemeAdapter = Inject.get(NativeThemeAdapter);

    // feat(theme-system): 冷启动把系统 colorMode 同步给 Electron nativeTheme，
    // 保证「跟随系统」在首帧、主窗背景色与渲染层主题计算时就能生效（运行时由 onConfigurationUpdate 更新）。
    this.syncStartupSystemTheme('onCreate');

    Inject.get(PermissionManagerAdapter).initPermissions();
  }

  // feat(theme-system): 把系统 colorMode 同步到 Electron nativeTheme 与 AppStorage（幂等）。
  private syncStartupSystemTheme(phase: string): void {
    try {
      const sysMode = this.context.config?.colorMode;
      if (sysMode !== undefined && sysMode !== ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET) {
        AppStorage.setOrCreate('systemColorMode', sysMode);
        this.nativeThemeAdapter?.setSystemNativeTheme(sysMode);
        LogUtil.info(TAG, `startup system colorMode synced (${phase}): ${sysMode}`);
      } else {
        LogUtil.warn(TAG, `startup system colorMode unavailable (${phase}): ${JSON.stringify(sysMode)}`);
      }
      // feat(theme-system v3): 同步写系统主题文件（未知值不会覆盖旧文件）
      try {
        SystemThemeFile.writeByMode(this.context, sysMode);
      } catch (eSysThemeWrite2) {
        LogUtil.warn(TAG, 'write system theme file failed (' + phase + '): ' + JSON.stringify(eSysThemeWrite2));
      }
    } catch (eThemeStart) {
      LogUtil.warn(TAG, `startup system colorMode sync failed (${phase}): ` + JSON.stringify(eThemeStart));
    }
  }

  // feat(theme-system): 深色开屏的第一帧底色——应用层深色优先（useDarkMode），否则跟随系统 colorMode。
  private startupBackgroundColor(): string {
    let dark: boolean = this.useDarkMode;
    try {
      const mode = this.context.config?.colorMode;
      if (mode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK) {
        dark = true;
      }
    } catch (eBg) {
    }
    try {
      if (!dark && this.nativeThemeAdapter?.isDarkMode() === true) {
        dark = true;
      }
    } catch (eBg2) {
    }
    return dark ? '#17181A' : '#FFFFFF';
  }

  // feat(autostart-detect v1, 2026-12-27): 回到前台时重新查询系统「开机自启动」开关（事件驱动，不轮询）——
  // 用户从系统设置改完开关切回应用即可更新，无需重启软件。
  onForeground(): void {
    super.onForeground();
    try {
      AutoStartFile.refresh(this.context);
    } catch (eAutoFg) {
    }
  }

  // Cross-device continuation restores the window stage via onWindowStageRestore
  // (NOT onWindowStageCreate). Without this, a continuation launch never loads
  // the window content, so the electron browser never starts and the window
  // hangs. Delegate to the normal create path so content loads and electron
  // comes up.
  onWindowStageRestore(windowStage: window.WindowStage): void {
    LogUtil.info(TAG, '[ohoswindow] in WebAbility onWindowStageRestore -> create path');
    this.onWindowStageCreate(windowStage);
  }

  onWindowStageCreate(windowStage: window.WindowStage) {
    LogUtil.info(TAG, '[ohoswindow] in WebAbility onWindowStageCreate.');
    super.onWindowStageCreate(windowStage);
    this.destroyed = false;
    this.contentLoaded = false;
    // feat(status-immersive v1, r83): 读取状态栏沉浸开关（上次会话持久化文件；缺省 0）
    try {
      const immInit: number = this.readStatusImmersiveFromDisk();
      const immVal: number = immInit === 1 ? 1 : 0;
      this.statusImmersiveLast = immVal;
      AppStorage.setOrCreate('bpcStatusImmersive', immVal);
      LogUtil.info(TAG, '[status-immersive] init file=' + immInit + ' val=' + immVal + ' win=' + this.xcomponentId);
    } catch (eImmInit) {
    }
    // fix(r74 / B4): fs 请求过滤起点提前到 Ability 窗口创建开始（不放在 loadContent 回调里）。
    this.fsReqStartAt = Date.now();
    // feat(harmony-window-mode v1, 2026-12-29 / r70): 启动即把平台模式（普通=1 / 自由多窗·电脑=0）落盘给 app.js，
    // 由主进程按「鸿蒙设置」计算有效 windowMode；判断源与 pad-top/三键/搜索框一致（isPadNormalModel → bpcPadNormal）。
    try {
      if (deviceInfo.deviceType === 'tablet') {
        // 先同步一次 window_pcmode_switch_status（默认 false 会把自由多窗误判成普通模式），保证首写值正确。
        try {
          this.contextAdapter?.updateWindowPcmodeSwitchStatus(this.context);
        } catch (ePcmodeUpd) {
        }
      }
      // fix(r74, 2026-12-29 / B3): 不再按 tablet 门控——2in1 / 其他形态也首写 0（自由多窗/电脑模式），
      // 避免 2in1 冷启动缺 .bpc-pad-mode 时 app.js harmony-window-mode 读不到平台模式。
      const padModeInit: number = this.contextAdapter?.isPadNormalModel() === true ? 1 : 0;
      PadModeFile.write(this.context, padModeInit);
    } catch (ePadModeInit) {
    }
    // feat(theme-system): onCreate 时若系统 colorMode 尚未下发，这里在加载页面前再同步一次。
    this.syncStartupSystemTheme('onWindowStageCreate');
    // feat(splash-overlay): 主窗（重新）创建时重置网页 splash 就绪标志，让 ArkUI logo 层先盖住黑屏。
    if (this.xcomponentId === ConfigData.DEFAULT_WINDOW_ID) {
      AppStorage.setOrCreate('bpcSplashReady', false);
    }

    // feat(avsession): 转译层入口——本地媒体桥 server 随首个 ability 启动(start 内幂等)。
    // 失败只记日志，绝不影响窗口创建与页面加载。
    try {
      Inject.get(MediaSessionAdapter).start(this.context);
    } catch (err) {
      LogUtil.error(TAG, 'MediaSessionAdapter start failed: ' + JSON.stringify(err));
    }

    // fix(quickbar-coldstart v1): 冷启动时同步到达的 Dock 快捷方式动作在 appInit 之前被暂存，这里补执行。
    try {
      QuickBarTasks.flushPending();
    } catch (errQb) {
      LogUtil.warn(TAG, 'QuickBarTasks flushPending failed: ' + JSON.stringify(errQb));
    }

    // feat(share): 碰一碰/隔空传送分享入口——随首个 ability 启动(start 内幂等;
    // 枚举非主窗注册 knockShare/gesturesShare 监听, 分享当前视频/页面大卡给手机端直达 B 站)。
    try {
      Inject.get(ContinuationShareAdapter).start(this.context, windowStage);
    } catch (errShare) {
      LogUtil.error(TAG, 'ContinuationShareAdapter start failed: ' + JSON.stringify(errShare));
    }

    if (this.checkSingleInstance()) {
      LogUtil.warn(TAG, 'repeat launch from desktop, need terminate');
      return;
    }

    this.abilityManager?.addProxy(this);

    // fix(pad-r71 v1, 2026-12-29): 每个 WebAbility 实例（主窗/播放窗/直播窗/外链窗）各自监听 display change，
    // 在密度切换后对自身窗口做 1px 视口重算（r70 日志：自由多窗预加载的播放窗 browser17 在 2.125 下建窗、
    // display scale 变 1.8 后 viewport 仍 1090x664 → 视频页右侧/下侧空白；直播/外链窗同链路）。
    try {
      if (this.displayChangeRegistered !== true && deviceInfo.deviceType === 'tablet') {
        display.on('change', this.onDisplayChangeForViewport);
        this.displayChangeRegistered = true;
      }
    } catch (eDispReg) {
      LogUtil.warn(TAG, '[pad-top] register display change failed: ' + JSON.stringify(eDispReg));
    }

    let mainWindow = windowStage.getMainWindowSync();
    this.nativeContext.OnWindowCreated(this.abilityId, this.originWindowId, this.getWindowName(mainWindow),
      this.xcomponentId, AdapterType.kAppWindow);

    try {
      windowStage.on('windowStageEvent', (event) => {
        if (event === window.WindowStageEventType.ACTIVE) {
          // fix(raise v1, 2026-12-29 / r72): 记录当前获焦窗口的系统 id，供 AppWindowAdapter 同应用内焦点转移置前用。
          try {
            const focusSid: number = windowStage.getMainWindowSync().getWindowProperties().id;
            if (focusSid > 0) {
              AppStorage.setOrCreate('bpcFocusedWindowId', focusSid);
            }
          } catch (eFocusSid) {
          }
          if (!GlobalThisHelper.isWebappWindow(this.xcomponentId)) {
            GlobalThisHelper.pushActiveBrowserId(this.xcomponentId);
            LogUtil.info(TAG, `[ohoswindow] stage ACTIVE -> active browser id ${this.xcomponentId}`);
          }
          const widgetId = Number(this.xcomponentId.substring(ConfigData.WINDOW_PREFIX.length));
          if (Inject.getOrCreate(AppWindowAdapter).isHiddenWindow(widgetId)) {
            // SceneBoard can foreground a hidden/minimized window without onNewWant.
            LogUtil.info(TAG, '[ohoswindow] restore hidden window on stage activation');
            this.nativeContext.ExecuteCommand(CommandType.kSecondInstance, {
              user_data: JSON.stringify({ restoreWindowOnly: true })
            });
          }
        } else if (event === window.WindowStageEventType.INACTIVE) {
          // fix(r74 / A4): 本窗口失焦且当前记录还是它就清 0，避免关闭/隐藏后 bpcFocusedWindowId 残留。
          try {
            const ownSid: number = windowStage.getMainWindowSync().getWindowProperties().id;
            const curFocus: number | undefined = AppStorage.get<number>('bpcFocusedWindowId');
            if (curFocus !== undefined && curFocus > 0 && curFocus === ownSid) {
              AppStorage.setOrCreate('bpcFocusedWindowId', 0);
            }
          } catch (eInactiveSid) {
          }
        }
      });
    } catch (exception) {
      LogUtil.error(
        TAG,
        'Failed to register windowStageEvent callback: ' +
          JSON.stringify(exception));
    }

    windowStage.getMainWindow((err, data) => {
      if (err.code) {
        LogUtil.error(TAG, 'Failed to obtain the main window: ' + JSON.stringify(err));
        return;
      }

      // fix(r74 / A4): 首窗/冷启动时播种 bpcFocusedWindowId（不依赖 ACTIVE 监听是否错过）。
      try {
        if (data.isFocused()) {
          const seedSid: number = data.getWindowProperties().id;
          if (seedSid > 0) {
            AppStorage.setOrCreate('bpcFocusedWindowId', seedSid);
          }
        }
      } catch (eSeedFocus) {
      }

      // feat(theme-system): 深色开屏——Index/NodeHandle 首帧前把原生窗口底色设成与 startWindow 一致，
      // 避免深色系统下 startWindow(深底 logo) → ArkUI 页面(默认白) 的白闪。
      try {
        const bootBg = this.startupBackgroundColor();
        data.setWindowBackgroundColor(bootBg);
        LogUtil.info(TAG, 'startup window background: ' + bootBg);
      } catch (eBootBg) {
        LogUtil.warn(TAG, 'startup window background failed: ' + JSON.stringify(eBootBg));
      }

      try {
        data.on('windowStatusChange', (status) => {
          this.nativeContext.OnWindowStatusChange(this.xcomponentId, status);
          // fix(pad-top v3, 2026-12-28 / r64): 不再用 window status 判「视频全屏」——本机主窗口启动即
          // FULL_SCREEN(1)（非自由窗口主窗默认状态，见 MCP《window-mode-overview》），r63 据此把
          // applyPadWindowRect 的 top 算成 0（日志三次 applyRect 全是 top=0）→ 避让矩形实际从未下发。
          // 顶部避让统一由 padTopInset()（状态栏高度 + 视频全屏标志 AppStorage.bpcPadFs）计算。
          LogUtil.info(TAG, '[pad-top] windowStatus=' + status + ' win=' + this.xcomponentId);
          // fix(pad-r68 v1, 2026-12-28): 自由多窗 ↔ 普通模式切换时同步 bpcPadNormal（页面根 padding / /touch pad /
          // 三键显隐），并在密度切换后做一次 1px 矩形抖动，让 Chromium 按新 scale 重算现有窗口 viewport
          // （r67 日志：FLOATING 窗口 1644x1233 在 scale 2.125 时算成 774x581，随后 scale 变 1.8 不重算 →
          // 元素溢出；回普通模式 scale 2.125 后停在 1556x978 → 元素紧缩）。
          const prevStatus: number = this.lastWindowStatus;
          this.lastWindowStatus = status;
          const modeChanged: boolean = status !== prevStatus &&
            (status === window.WindowStatusType.FLOATING || prevStatus === window.WindowStatusType.FLOATING);
          this.syncPadNormalState(data, modeChanged);
          this.applyPadWindowRect(data);
          if (status === window.WindowStatusType.MINIMIZE || this.deviceModeChangeEvent === undefined) {
            return;
          }
          LogUtil.info(TAG, 'Send device mode change event, xcomponentId: ' +
                            this.xcomponentId + ', deviceModeChangeEvent: ' +
                            this.deviceModeChangeEvent + ', status: ' + status);
          this.nativeContext.OnDeviceModeChange(this.xcomponentId, this.deviceModeChangeEvent, status);
          this.setDeviceModeChangeEvent(undefined);
        })
      } catch (exception) {
        LogUtil.error(TAG,'Failed to listener for window status changes: ' + JSON.stringify(exception));
      }

      try {
        data.on('windowSizeChange', (size) => {
          const prop = data.getWindowProperties();
          // fix(pad-top v3, 2026-12-28 / r64): 平板普通模式顶部避让 —— 窗口尺寸/矩形回调也要带上状态栏 inset，
          // 否则启动时这些全窗事件（pending 到 widget 创建后回放）会把 OnWindowInitSize 的 drawableTop=82 覆盖成全窗（r63 日志已证）。
          const padInset: number = this.padTopInset(data);
          let windowBound: WindowBound = {
            left: prop.windowRect.left + prop.drawableRect.left,
            top: prop.windowRect.top + prop.drawableRect.top + padInset,
            width: size.width - prop.drawableRect.left - prop.drawableRect.left,
            height: size.height - prop.drawableRect.left - prop.drawableRect.top - padInset,
          };
          this.nativeContext.OnWindowSizeChange(this.xcomponentId, windowBound);
        });
      } catch (exception) {
        LogUtil.error(TAG,'Failed to listener for window size changes: ' + JSON.stringify(exception));
      }

      try {
        data.on("windowRectChange", (option) => {
          const prop = data.getWindowProperties();
          const rect = option.rect;
          // fix(pad-top v3, 2026-12-28 / r64): 同 windowSizeChange —— 带状态栏 inset（视频全屏标志=1 时 inset=0）。
          const padInset: number = this.padTopInset(data);
          let windowBound: window.Rect = {
            left: rect.left + prop.drawableRect.left,
            top: rect.top + prop.drawableRect.top + padInset,
            width: rect.width - prop.drawableRect.left - prop.drawableRect.left,
            height: rect.height - prop.drawableRect.left - prop.drawableRect.top - padInset,
          };
          this.nativeContext.OnWindowRectChange(this.xcomponentId,
            windowBound,
            option.reason.valueOf());
        });
      } catch (exception) {
        LogUtil.error(TAG,'Failed to listener for window rect changes: ' + JSON.stringify(exception));
      }

      try {
        data.on('windowEvent', (type) => {
          if (type === window.WindowEventType.WINDOW_ACTIVE) {
            try {
              const activeSid: number = data.getWindowProperties().id;
              if (activeSid > 0) {
                AppStorage.setOrCreate('bpcFocusedWindowId', activeSid);
              }
            } catch (eActiveSid) {
            }
          }
          if (type == window.WindowEventType.WINDOW_SHOWN) {
            const prop = data.getWindowProperties();
            // fix(pad-top v3, 2026-12-28 / r64): 窗口显示回调同样带状态栏 inset。
            const padInset: number = this.padTopInset(data);
            let windowBound: WindowBound = {
              left: prop.windowRect.left + prop.drawableRect.left,
              top: prop.windowRect.top + prop.drawableRect.top + padInset,
              width: prop.windowRect.width - prop.drawableRect.left - prop.drawableRect.left,
              height: prop.windowRect.height - prop.drawableRect.left - prop.drawableRect.top - padInset,
            };
            this.nativeContext.OnWindowRectChange(this.xcomponentId, windowBound, 0);
            // fix(pad-r71 v1, 2026-12-29): 播放窗/直播窗/外链窗首次（或再次）显示时做一次视口抖动，
            // 防止 Chromium 建窗时的旧 scale viewport 残留（见 scheduleViewportNudge 注释）。
            if (this.xcomponentId !== ConfigData.DEFAULT_WINDOW_ID) {
              this.scheduleViewportNudge(data, 250);
              this.scheduleViewportNudge(data, 900);
            }
          }
          this.nativeContext.OnWindowEvent(this.xcomponentId, type.valueOf());
        });
      } catch (exception) {
        LogUtil.error(TAG, 'Failed to register callback: ' + JSON.stringify(exception));
      }

      try {
        data.on("windowVisibilityChange", (visible) => {
          this.nativeContext.OnWindowVisibilityChange(this.xcomponentId, visible);
        });
      } catch (exception) {
       LogUtil.error(TAG, 'Failed to register callback: ' + JSON.stringify(exception));
      }

      try {
        data.on('keyboardHeightChange', (height) => {
          this.nativeContext.OnKeyboardHeightChange(this.xcomponentId, height);
        });
      } catch (exception) {
        LogUtil.error(TAG, 'Failed to listener for keyboard height changes: ' + JSON.stringify(exception));
      }

      try {
        data.on('displayIdChange', (displayId) => {
          this.nativeContext.OnWindowDisplayIdChange(this.xcomponentId, displayId);
        });
      } catch (exception) {
        LogUtil.error(TAG, `register displayIdChange listener fail, xcomponentId:${this.xcomponentId},
                      exception: ${JSON.stringify(exception)}`);
      }

      if (this.initStatus === WindowStatus.MAXIMIZE &&
        data.getWindowStatus() !== window.WindowStatusType.MAXIMIZE) {
        data.maximize(window.MaximizePresentation.EXIT_IMMERSIVE).then(() => {
          LogUtil.warn(TAG,
            `[ohoswindow] Window starts maximized.`);
        }).catch((err: BusinessError) => {
          LogUtil.error(TAG,
            `[ohoswindow] Window fails to start from {${data.getWindowStatus()}} to maximized. Cause:` +
            JSON.stringify(err));
        });
      } else if (this.initStatus === WindowStatus.FULL_SCREEN &&
        data.getWindowStatus() !== window.WindowStatusType.FULL_SCREEN) {
        // fix(fullscreen-hover v1, 2026-12-24): 与 setFullscreen 一致——全屏时悬停热区显示标题栏/Dock。
        data.maximize(window.MaximizePresentation.ENTER_IMMERSIVE).then(() => {
          LogUtil.warn(TAG,
            `[ohoswindow] Window starts fullscreen.`);
        }).catch((err: BusinessError) => {
          LogUtil.error(TAG,
            `[ohoswindow] Window fails to start from {${data.getWindowStatus()}} to fullscreen. Cause:` +
              JSON.stringify(err));
        });
      }

      if (deviceInfo.deviceType === "tablet") {
        try {
          let isLayoutFullScreen = true;
          data.setWindowLayoutFullScreen(isLayoutFullScreen)
            .then(() => {
              LogUtil.info(TAG, 'Succeeded in setting the window layout to full-screen mode.');
            })
            .catch((err: BusinessError) => {
              LogUtil.error(TAG, 'Failed to set the window layout to full-screen mode. Cause:' + JSON.stringify(err));
            });
          // fix(tablet-statusbar, 2026-12-27 / r55): 主人要求平板顶部状态栏不隐藏（原 r45 起 false 隐藏导致平板无状态栏）。
          // 仅改可见性，窗口仍 layout full-screen；顶部避让由 statusBarHeight（TYPE_SYSTEM 区域）padding 完成。
          const statusImmersiveInit: boolean = AppStorage.get<number>('bpcStatusImmersive') === 1;
          const statusVisibleInit: boolean = !(this.contextAdapter?.isPadNormalModel() === true && statusImmersiveInit);
          let promise = data.setSpecificSystemBarEnabled('status', statusVisibleInit);
          promise.then(() => {
            LogUtil.info(TAG, 'Succeeded in setting the system bar to be visible.');
          }).catch((err: BusinessError) => {
            LogUtil.error(TAG,
              `Failed to set the system bar to be visible. Cause code: ${err.code}, message: ${err.message}`);
          });
          let sysBarProps: window.SystemBarProperties = {
            statusBarColor: '#0000FF00',
            navigationBarColor: '#0000FF00',
          };
          data.setWindowSystemBarProperties(sysBarProps)
            .then(() => {
              LogUtil.info(TAG, 'Succeeded in setting the system bar properties.');
            })
            .catch((err: BusinessError) => {
              LogUtil.error(TAG, 'Failed to set the system bar properties. Cause: ' + JSON.stringify(err));
            });
          try {
            this.applyStatusBarStyle(data, this.xcomponentId ? this.xcomponentId : ConfigData.DEFAULT_WINDOW_ID);
          } catch (eSbs0) {
          }
          // fix(touch-avoid v1, 2026-12-28 / r60): 底部导航条（小横条）避让高度 → AppStorage.bpcBottomAvoidPx（px）。
          // r55 把读取放在 onPadWindowStageCreate（本机 isSystemModePc=true 不执行）→ /touch?type=state 的 bottom 恒 0、
          // preload 的 .bpc-avoid-bottom（--bpc-bottom-avoid）不生效；这里改到平板通用块读取，并监听 avoidAreaChange 更新。
          try {
            const readNavBottom = (): void => {
              try {
                const navArea = data.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
                let nb: number = navArea.bottomRect.height;
                if (nb < 0) {
                  nb = 0;
                }
                AppStorage.setOrCreate('bpcBottomAvoidPx', nb);
                LogUtil.info(TAG, '[touch] navAvoid bottom=' + nb);
              } catch (eNb) {
                LogUtil.warn(TAG, '[touch] navAvoid read failed: ' + JSON.stringify(eNb));
              }
            };
            readNavBottom();
            data.on('avoidAreaChange', (ev: window.AvoidAreaOptions) => {
              try {
                if (ev.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
                  let nb: number = ev.area.bottomRect.height;
                  if (nb < 0) {
                    nb = 0;
                  }
                  AppStorage.setOrCreate('bpcBottomAvoidPx', nb);
                  LogUtil.info(TAG, '[touch] navAvoid change bottom=' + nb);
                }
              } catch (eNb2) {
              }
            });
          } catch (eNav0) {
            LogUtil.warn(TAG, '[touch] navAvoid setup failed: ' + JSON.stringify(eNav0));
          }
          // fix(pad-top v1, 2026-12-28 / r62): 平板普通模式 → 顶部状态栏避让。
          // bpcPadNormal = 平板且普通模式（isPadNormalModel；自由多窗/2in1/电脑模式不避让）；
          // bpcSafeTopPx = 状态栏高度（px，本机 82）；页面（NodeHandleWindow/Index）给根容器 Stack 加 padding-top，
          // 根容器背景铺满整窗（含状态栏区域）→ 无需单独的状态栏颜色填充算法。
          try {
            const padNormal: number = this.contextAdapter?.isPadNormalModel() === true ? 1 : 0;
            AppStorage.setOrCreate('bpcPadNormal', padNormal);
            const readTopAvoid = (): void => {
              try {
                const sysArea = data.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
                let tp: number = sysArea.topRect.height;
                if (tp < 0) {
                  tp = 0;
                }
                AppStorage.setOrCreate('bpcSafeTopPx', tp);
                LogUtil.info(TAG, '[pad-top] padNormal=' + padNormal + ' top=' + tp + ' win=' + this.xcomponentId);
              } catch (eTp) {
                LogUtil.warn(TAG, '[pad-top] read top failed: ' + JSON.stringify(eTp));
              }
            };
            readTopAvoid();
            data.on('avoidAreaChange', (ev: window.AvoidAreaOptions) => {
              try {
                if (ev.type === window.AvoidAreaType.TYPE_SYSTEM) {
                  let tp: number = ev.area.topRect.height;
                  if (tp < 0) {
                    tp = 0;
                  }
                  // fix(pad-top v5, 2026-12-28 / r66): 全屏视频时状态栏被隐藏 → TYPE_SYSTEM.top 会变 0；此时不要把 0
                  // 写进 bpcSafeTopPx/storage（退出全屏后要恢复 82）。正常平板普通模式下状态栏不会为 0 → 忽略 0 兜底。
                  if (tp > 0) {
                    AppStorage.setOrCreate('bpcSafeTopPx', tp);
                    // fix(pad-top v2, 2026-12-28 / r63): 同步本窗口 LocalStorage.statusBarHeight 与原生窗口内容矩形。
                    try {
                      storage.setOrCreate('statusBarHeight', tp);
                    } catch (eStT) {
                    }
                    try {
                      this.displayAdapter?.setStatusBarHeight(tp);
                    } catch (eDispT) {
                    }
                    try {
                      if (deviceInfo.sdkApiVersion >= 20) {
                        this.nativeContext.OnAvoidAreaChangeCallback(tp);
                      }
                    } catch (eCbT) {
                    }
                  } else {
                    LogUtil.info(TAG, '[pad-top] change top=0 ignored (keep last) win=' + this.xcomponentId);
                  }
                  this.applyPadWindowRect(data);
                  LogUtil.info(TAG, '[pad-top] change top=' + tp + ' win=' + this.xcomponentId);
                }
              } catch (eTp2) {
              }
            });
          } catch (ePadTop) {
            LogUtil.warn(TAG, '[pad-top] setup failed: ' + JSON.stringify(ePadTop));
          }
        } catch (exception) {
          LogUtil.error(TAG, 'Failed to set window status on pad onWindowStageCreate');
        }
      }
    });

    // fix(pad-top v2, 2026-12-28 / r63): 顶部避让改走「原生窗口内容矩形」——平板走 NodeContent(ContentSlot) 链路，
    // ArkUI 根容器 padding 不会移动 Chromium 画出来的内容（r62 根 Stack padding 实测无效）；CPF 原本在
    // onPadWindowStageCreate 里把 statusBarHeight 写进 LocalStorage → WebNodeHandleWindow.setDefaultBounds()
    // 用 drawableRect.top+statusBarHeight 调 OnWindowInitSize；本机 isSystemModePc=true 跳过该函数 → statusBarHeight 恒 0。
    // 这里在 loadContent 之前同步读取状态栏高度（仅平板+普通模式），写 AppStorage/DisplayAdapter/本窗口 storage。
    let padTopInitPx: number = 0;
    try {
      if (deviceInfo.deviceType === 'tablet' && this.contextAdapter?.isPadNormalModel() === true) {
        const padWindow = windowStage.getMainWindowSync();
        const padSysArea = padWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
        padTopInitPx = padSysArea.topRect.height > 0 ? padSysArea.topRect.height : 0;
        AppStorage.setOrCreate('bpcPadNormal', 1);
        AppStorage.setOrCreate('bpcSafeTopPx', padTopInitPx);
        this.displayAdapter?.setStatusBarHeight(padTopInitPx);
        LogUtil.info(TAG, '[pad-top] init top=' + padTopInitPx + ' win=' + this.xcomponentId);
      }
    } catch (ePadInit) {
      LogUtil.warn(TAG, '[pad-top] init failed: ' + JSON.stringify(ePadInit));
    }

    const para: Record<string, Object | string[] | IUpdateStyle | boolean> = {
      'abilityId': this.abilityId,
      'originWindowId': this.originWindowId,
      'xcomponentId': this.xcomponentId,
      'startUri': this.startUri,
      'appId': this.appId,
      'cmdArgs': this.cmdArgs,
      'restoreHiddenWindowForExternalRelaunch': this.restoreHiddenWindowForExternalRelaunch,
      'initialBackgroundColor': this.startupBackgroundColor(),
      'showSplashOverlay': this.xcomponentId === ConfigData.DEFAULT_WINDOW_ID,
      'window': windowStage.getMainWindowSync(),
      'updateStyle': {
        'registerUpdateStyleFunction': WindowStyle.registerUpdateStyleFunction,
        'removeUpdateStyleFunction': WindowStyle.removeUpdateStyleFunction
      }
    };
    let storage: LocalStorage = new LocalStorage(para);
    this.pageStorage = storage;
    this.padFsFull = false;
    // fix(r74 / B5): bpcPadFs 改为本窗口 LocalStorage（页面用 @LocalStorageProp('bpcPadFs')），
    // 多窗口/跨模式互不污染；AppWindowAdapter 通过 WebProxy.setPadFsState 更新本窗口值。
    try {
      storage.setOrCreate('bpcPadFs', 0);
    } catch (eFsInit) {
    }
    if (padTopInitPx > 0) {
      try {
        const initSbTop: number = AppStorage.get<number>('bpcStatusImmersive') === 1 ? 0 : padTopInitPx;
        storage.setOrCreate('statusBarHeight', initSbTop);
      } catch (eSbInit) {
      }
    }
    // fix(pad-top v2, 2026-12-28 / r63): 页面加载后再补两次顶部避让矩形（保证 OnWindowInitSize 之后原生窗口也收到调整；
    // 首次 800ms、二次 2000ms，均为幂等设置）。仅平板普通模式生效（applyPadWindowRect 内判定）。
    try {
      this.scheduleTimeout(() => {
        try {
          const padWinA = windowStage.getMainWindowSync();
          this.applyPadWindowRect(padWinA);
        } catch (ePadTA) {
        }
      }, 800);
      this.scheduleTimeout(() => {
        try {
          const padWinB = windowStage.getMainWindowSync();
          this.applyPadWindowRect(padWinB);
        } catch (ePadTB) {
        }
      }, 2000);
    } catch (ePadT) {
    }
    windowStage.loadContent(this.getContentPath(), storage, (err, data) => {
      if (err.code) {
        LogUtil.error(TAG, 'Failed to load the content: ' + JSON.stringify(err));
        return;
      }
      // fix(r74 / B6): 内容就绪后通知 AppWindowAdapter 补做挂起的置前（避免提前 shiftAppWindowFocus）。
      this.contentLoaded = true;
      try {
        if (this.xcomponentId.startsWith(ConfigData.WINDOW_PREFIX)) {
          const readyWid: number = Number(this.xcomponentId.substring(ConfigData.WINDOW_PREFIX.length));
          if (readyWid > 0) {
            Inject.getOrCreate(AppWindowAdapter).notifyContentReady(readyWid);
          }
        }
      } catch (eContentReady) {
      }

      let window: window.Window = windowStage.getMainWindowSync();
      // fix(pad-r71 v1, 2026-12-29): 非主窗（播放窗/直播窗/外链窗）页面加载完成后补两轮 1px 视口抖动：
      // 这类窗口的 Chromium BrowserWindow 往往在模式切换（旧 scale）时就已建好，HarmonyOS Ability 稍后才真正启动；
      // 启动时 display scale 已是新值，但 Chromium 不会主动重算已有窗口 viewport → 右侧/下侧空白。
      if (this.xcomponentId !== ConfigData.DEFAULT_WINDOW_ID) {
        this.scheduleViewportNudge(window, 700);
        this.scheduleViewportNudge(window, 1500);
      }
      // hide title bar
      // fix(loadcontent-try v1, 2026-12-26): 这几个 window API 可同步抛 801/1300002/1300004；
      // 不包 try 的话一次抛错会跳过后面的 decorTimer/rect 监听/limits 整段初始化。
      try {
        window.setWindowDecorVisible(!this.hideTitleBar);
      } catch (eDecorVis) {
        LogUtil.warn(TAG, 'setWindowDecorVisible failed: ' + JSON.stringify(eDecorVis));
      }
      // feat(decor-theme v1, 2026-12-24): 系统三键颜色跟随应用内主题。
      // 主题桥上报 → MediaSessionAdapter 写 AppStorage.biliDecorMainDark/biliDecorPlayerDark；
      // 这里先按系统色兜底，随后定时轮询 AppStorage 重设 setDecorButtonStyle。
      // feat(syswinbtn v1, 2026-12-24): 同时接入系统三键（替换网页自绘三键）：
      //   · 主窗/播放窗普通状态：最大化/最小化/关闭 三键全显示；
      //   · 小窗模式（preload 探针 miniMode 上报的 biliMiniWid 与本窗口系统 id 一致）：只留关闭 ×；
      //   · 三键几何对齐当前网页按钮：间距 10vp；距右 主窗 32 / 播放窗 17 / 小窗 12；
      //   · decorHeight 主窗 75 / 其余 48（小窗 55），让系统按钮垂直居中于现有头部。
      const decorWinId: string = this.xcomponentId ? this.xcomponentId : ConfigData.DEFAULT_WINDOW_ID;
      try {
        this.windowSystemId = window.getWindowProperties().id;
      } catch (eWinId) {
        this.windowSystemId = 0;
      }
      // fix(fs-sync v1, 2026-12-29 / r72): 启动全屏请求文件桥（app.js 写 .bpc-fs-req；wid 匹配本窗口后按原生状态执行）。
      if (this.windowSystemId > 0) {
        this.startFsReqBridge(window);
      }
      try {
        const targetDecorH: number = (decorWinId === ConfigData.DEFAULT_WINDOW_ID) ? 75 : 48;
        const hBefore: number = window.getWindowDecorHeight();
        window.setWindowDecorHeight(targetDecorH);
        this.decorHeightSig = String(targetDecorH);
        LogUtil.info(TAG, 'winbtn: decorHeight ' + hBefore + ' -> ' + targetDecorH + ' (win=' + decorWinId + ')');
      } catch (eDecorH) {
        LogUtil.warn(TAG, 'winbtn: setWindowDecorHeight failed: ' + JSON.stringify(eDecorH));
      }
      this.applySystemButtons(window, decorWinId);
      try {
        this.applyDecorButtonColor(window, decorWinId);
        this.applyStatusBarStyle(window, decorWinId);
        if (this.decorTimer >= 0) {
          clearInterval(this.decorTimer);
        }
        // perf(o2, 2026-12-25): 轮询降频 500/200 → 1000/500ms（状态签名没变时 tick 只做两次字符串比较）。
        const decorInterval: number = (decorWinId === ConfigData.DEFAULT_WINDOW_ID) ? 1000 : 500;
        this.decorTimer = setInterval(() => {
          try {
            this.applyDecorButtonColor(window, decorWinId);
            this.applySystemButtons(window, decorWinId);
            this.applyStatusBarStyle(window, decorWinId);
          } catch (eDecorTick) {
          }
        }, decorInterval);
      } catch (eDecorTimer) {
        LogUtil.warn(TAG, 'decor timer start failed: ' + JSON.stringify(eDecorTimer));
      }
      try {
        this.startStatusImmersiveBridge(window, decorWinId);
      } catch (eImmBridge) {
        LogUtil.warn(TAG, '[status-immersive] start bridge failed: ' + JSON.stringify(eImmBridge));
      }
      try {
        window.setResizeByDragEnabled(this.resizable);
      } catch (eResizeDrag) {
        LogUtil.warn(TAG, 'setResizeByDragEnabled failed: ' + JSON.stringify(eResizeDrag));
      }
      window.setWindowFocusable(this.focusable).then(() => {
        LogUtil.info(TAG, `Succeeded in setting initial window focusable: ${this.focusable}.`);
      }).catch((err: BusinessError) => {
        LogUtil.error(TAG, `Failed to set initial window focusable. Cause: ${JSON.stringify(err)}`);
      });

      let isPCStatus = settings.getValueSync(this.context, 'isSystemModePc', '', settings.domainName.USER_PROPERTY);
      if (deviceInfo.deviceType === 'tablet' && isPCStatus !== 'true') {
        this.onPadWindowStageCreate(window, storage);
      }

      if (this.contextAdapter?.isPadNormalModel() === false) {
        // feat(syswinbtn v1, 2026-12-24): 系统三键可见性统一由 applySystemButtons 管理（上面已调用）。
        try {
          window.setWindowTitleMoveEnabled(!this.hideTitleBar);
          windowStage.setWindowModal(this.isModal);
          if (this.isPanel)
            window.setTitleAndDockHoverShown(false, false);
        } catch (exception) {
          LogUtil.error(TAG, 'Failed to set window title move/modal capability: ' + JSON.stringify(exception));
        }
      } else {
        LogUtil.info(TAG, 'tablet free multi-window model is disabled');
      }

      // window title button rect change callback must registered after loadContent/setUIContent
      try {
        window.on("windowTitleButtonRectChange", (titleButtonRect) => {
          let rect: CaptionButtonRect = {
            right: vp2px(titleButtonRect.right),
            top: vp2px(titleButtonRect.top),
            width: vp2px(titleButtonRect.width),
            height: vp2px(titleButtonRect.height)
          };
          // feat(syswinbtn v1, 2026-12-24): 系统三键已显示，始终上报真实三键矩形。
          this.nativeContext.OnCaptionButtonRectChange(this.xcomponentId, rect);
        });
      } catch (exception) {
        LogUtil.error(TAG, 'Failed to register window title button change callback: ' + JSON.stringify(exception));
      }

      if (deviceInfo.sdkApiVersion >= 15) {
        this.nativeContext.RegisterWindowEventFilter(window.getWindowProperties().id);
      }

      if(deviceInfo.deviceType == 'tablet') {
        const context: Context = getContext(this);
        let res: boolean = settings.registerKeyObserver(context,
          'window_pcmode_switch_status', settings.domainName.USER_PROPERTY, () => {
          this.contextAdapter?.updateWindowPcmodeSwitchStatus(context);
          // fix(pad-r68 v1): 模式设置变化后立即同步 bpcPadNormal，不等下一次 windowStatusChange。
          try {
            this.syncPadNormalState(windowStage.getMainWindowSync(), true);
          } catch (ePadSync) {
          }
        });
        LogUtil.info(TAG, 'register window_pcmode_switch_status,res:' + res + ',xcomponentId:' + this.xcomponentId);
        if (res) {
          this.contextAdapter?.updateWindowPcmodeSwitchStatus(context);
        }
        // feat(harmony-window-mode v1, 2026-12-29 / r70): 设置观察器就绪后再落盘一次平台模式，保证 app.js 拿到正确值。
        try {
          PadModeFile.write(this.context, this.contextAdapter?.isPadNormalModel() === true ? 1 : 0);
        } catch (ePadModeReg) {
        }
      }

      try {
        if (this.xcomponentId === ConfigData.DEFAULT_WINDOW_ID) {
          let windowLimits: window.WindowLimits | undefined = this.getWindow()?.getWindowLimits();
          let uiContext = window.getUIContext();
          let limits: WinLimits = {
            max_height: Math.ceil(uiContext.px2vp(windowLimits?.maxHeight ?? 0)),
            max_width: Math.ceil(uiContext.px2vp(windowLimits?.maxWidth ?? 0)),
            min_height: Math.ceil(uiContext.px2vp(windowLimits?.minHeight ?? 0)),
            min_width: Math.ceil(uiContext.px2vp(windowLimits?.minWidth ?? 0))
          }
          this.nativeContext.SetSystemWindowLimits(limits);
        }
      } catch (exception) {
        LogUtil.error(TAG, 'Failed to get window limits or get ui context:' + JSON.stringify(exception));
      }

      if (this.createElectronWindowForExternalInstance) {
        this.createElectronWindowForExternalInstance = false;
        LogUtil.info(TAG, `Create Electron BrowserWindow for external instance: ${this.xcomponentId}`);
        this.nativeContext.ExecuteCommand(CommandType.kSecondInstance, {
          widget_id: this.xcomponentId,
          user_data: JSON.stringify([])
        });
      }
    });

  }

  onWindowStageDestroy() {
    LogUtil.info(TAG, '[ohoswindow] in WebAbility onWindowStageDestroy.');
    // fix(r74 / A5): 窗口销毁后旧定时器/重试链一律不再执行；fsReqGen 自增让在途 fs 重试链丢弃。
    this.destroyed = true;
    this.contentLoaded = false;
    this.fsReqGen++;
    this.clearAllTimeouts();
    try {
      const curFocused: number | undefined = AppStorage.get<number>('bpcFocusedWindowId');
      if (curFocused !== undefined && curFocused > 0 && curFocused === this.windowSystemId) {
        AppStorage.setOrCreate('bpcFocusedWindowId', 0);
      }
    } catch (eFocusClr) {
    }
    this.pageStorage = undefined;
    if (this.fsReqTimer >= 0) {
      clearInterval(this.fsReqTimer);
      this.fsReqTimer = -1;
    }
    try {
      if (this.displayChangeRegistered === true) {
        display.off('change', this.onDisplayChangeForViewport);
        this.displayChangeRegistered = false;
      }
    } catch (eDispOff) {
    }
    if (this.decorTimer >= 0) {
      clearInterval(this.decorTimer);
      this.decorTimer = -1;
    }
    if (this.statusImmersiveTimer >= 0) {
      clearInterval(this.statusImmersiveTimer);
      this.statusImmersiveTimer = -1;
    }
    if (CheckEmptyUtils.isEmpty(this.xcomponentId)) {
      LogUtil.warn(TAG, 'onWindowStageDestroy component is not instantiated');
      return;
    }
    if (deviceInfo.sdkApiVersion >= 15) {
      let originWindowId = this.abilityManager?.getOriginWindowId(this.xcomponentId);
      this.nativeContext.ClearWindowEventFilter(originWindowId);
    }
    // Main window is destroyed, release UI related resources
    this.abilityManager?.removeProxy(this.xcomponentId);
    this.nativeContext.OnWindowClosed(this.abilityId, this.originWindowId);
    this.nativeContext.OnAbilityDestroyed(this.abilityId);
    GlobalThisHelper.delActiveBrowserId(this.xcomponentId);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    // fix(onwant-log v1, 2026-12-26): 原来每次桌面/托盘/播控卡片唤起都全量 JSON.stringify(want) + launchParam +
    // 12 个字段逐一 stringify（info 级）；want.parameters 可能带 additionalData/cmdArgs 大对象。改为只打关键字段。
    const __params: Record<string, Object> | undefined = want?.parameters as Record<string, Object> | undefined;
    let __paramKeys: string = '';
    if (__params !== undefined && __params !== null) {
      __paramKeys = Object.keys(__params).join(',');
    }
    LogUtil.info(TAG, '[ohoswindow] in WebAbility onNewWant, action=' + String(want?.action ?? '') +
      ', uri=' + String(want?.uri ?? '') +
      ', launchReason=' + String(launchParam?.launchReason ?? '') +
      ', launchReasonMessage=' + String(launchParam?.launchReasonMessage ?? '') +
      ', paramKeys=' + __paramKeys);
    super.onNewWant(want, launchParam);
    this.handleContinueRestore(want, launchParam);
    let uriNotNull = want["uri"] !== undefined && want["uri"] !== '';
    // feat(avsession): 系统播控卡片点击（want 带 bpcLaunchTarget=player）→ 优先唤起当前播放窗。
    // 媒体适配器记着当前播放窗的窗口 id，这里调 activateWindow(wid) 激活它并跳过
    // second-instance（否则 libelectron 会把主窗拉起来）。无活跃播放窗时退回默认路径（主窗）。
    if (want !== undefined && want !== null && want.parameters?.['bpcLaunchTarget'] === 'player') {
      let bpcHandled: boolean = false;
      try {
        bpcHandled = Inject.getOrCreate(MediaSessionAdapter).focusPlayerWindowOnLaunch();
      } catch (eBpcFocus) {
        LogUtil.warn(TAG, '[ohoswindow] session card launch focus failed: ' + JSON.stringify(eBpcFocus));
      }
      if (bpcHandled) {
        LogUtil.info(TAG, '[ohoswindow] session card launch -> player window activated, skip second-instance');
        return;
      }
      LogUtil.info(TAG, '[ohoswindow] session card launch -> no active player window, fallback to main instance');
    }
    const params = want?.parameters;
    const openInNewWindow = params?.['openInNewWindow'];
    const isNewWindowRequest = openInNewWindow === true || openInNewWindow === 'true' ||
      params?.['ohos.extra.param.key.createAppInstance'] === true ||
      params?.['ohos.extra.param.key.createNewAppInstance'] === true;
    // launchParam can retain the previous launch reason for an in-process Want.
    // Use this Want's reason, or a SceneBoard caller when only launchParam has it.
    const wantLaunchReason = params?.['ohos.params.launchReasonMessage'];
    const isDesktopIconLaunch = wantLaunchReason === 'ReasonMessage_DesktopIcon' ||
      (wantLaunchReason === undefined && launchParam?.launchReasonMessage === 'ReasonMessage_DesktopIcon' &&
        params?.['ohos.aafwk.param.callerBundleName'] === 'com.ohos.sceneboard');
    const isPlainDesktopIcon = isDesktopIconLaunch && params?.['isShellCall'] !== true &&
      !isNewWindowRequest && !uriNotNull && params?.['cmdArgs'] === undefined &&
      params?.['additionalData'] === undefined;
    if (isPlainDesktopIcon) {
      LogUtil.info(TAG, '[ohoswindow] restore window for desktop icon relaunch');
      this.nativeContext.ExecuteCommand(CommandType.kSecondInstance, {
        user_data: JSON.stringify({ restoreWindowOnly: true })
      });
    } else {
      this.emitSecondInstance(want);
    }
    if (uriNotNull) {
      let uri = want['uri'] as string;
      if (uri.startsWith("file://docs/")) {
        this.openNewWindow(uri.replace("file://docs/", "file:///"));
      } else if (uri.startsWith("file:///")) {
        this.openNewWindow(uri);
      } else {
        LogUtil.debug(TAG, `Trigger open-url event. uri = ${uri}`);
        this.openURL(uri);
      }
    }
  }

  private emitSecondInstance(want: Want): void {
    const params = want?.parameters;
    const isInternalWindow = params?.['instanceKey'] !== undefined ||
      params?.['xcomponentId'] !== undefined;
    if (isInternalWindow) {
      LogUtil.info(TAG, '[ohoswindow] skip second-instance for internal window launch');
      return;
    }

    const argv = CmdArgsHelper.getCmdArgs(params?.['cmdArgs']);
    const uri = want?.['uri'];
    if (typeof uri === 'string' && uri !== '') {
      argv.push(uri.startsWith('file://docs/') ? uri.replace('file://docs/', 'file:///') : uri);
    }
    if (argv.length === 0) {
      argv.push('electron');
    }

    const workingDirectory = params?.['workingDirectory'];
    const payload: SecondInstancePayload = {
      argv: argv,
      workingDirectory: typeof workingDirectory === 'string' ? workingDirectory : ''
    };
    const additionalData = params?.['additionalData'];
    if (additionalData !== undefined) {
      payload.additionalData = additionalData;
    }

    LogUtil.info(TAG, '[ohoswindow] emitSecondInstance payload=' + JSON.stringify(payload));
    this.nativeContext.ExecuteCommand(CommandType.kSecondInstance, {
      user_data: JSON.stringify(payload)
    });
  }

  // feat(back-key v1, 2026-12-27 / r49): 系统返回（平板侧滑/返回键）适配——不能让它「退出整个软件」。
  // 背景：targetSdkVersion≥12 时 UIAbility.onBackPressed 默认返回 true → 系统把 UIAbility 移到后台
  // （用户体感＝整个应用退出）；期望是「返回上一级」。
  // 页面层 @Entry 的 onBackPress（pages/Index.ets、pages/NodeHandleWindow.ets）已经先一步把返回交给
  // nativeContext.OnBackToLastPage（Chromium 侧按历史后退）；这里兜底：万一页面层没被回调（不同窗口/形态），
  // 能力层也走同一条路，避免默认的「移到后台」。
  onBackPressed(): boolean {
    LogUtil.info(TAG, '[back] WebAbility.onBackPressed xcomponentId=' + this.xcomponentId);
    try {
      // fix(back-key v4, 2026-12-27 / r52): 写 .bpc-back-req（ability 级 + application 级 4 路径；app.js 轮询应用级路径）。
      // r51 只写 haps/electron 路径 → app.js 查 /data/storage/el2/base/{cache,files} 永远看不到。
      // 不走 OnBackToLastPage（→ Minimize 回桌面）；也不走 kSecondInstance（execute_command_singleton 只 restore window）。
      BackRequestFile.write(this.context);
    } catch (eBack) {
      LogUtil.warn(TAG, '[back] write .bpc-back-req failed: ' + JSON.stringify(eBack));
    }
    return true;
  }

  onPrepareToTerminate(): boolean {
    if (this.hidingByApi) {
      LogUtil.info(TAG, 'Skip close event while hiding window: ' + this.xcomponentId);
      return true;
    }
    // fix(min-close v1, 2026-12-27 / r41): 系统任务栏 hover 缩略图 X / 多任务缩略图 X 关最小化窗口时，
    // CPF 只把 WINDOW_CLOSE 传给 Electron；app.js 走 handleMainWindowClose/handlePlayerWindowClose 调 win.hide()，
    // 但最小化窗口的 hide() 在 CPF OHOS 上不走 native Hide（无 AppWindowAdapter::Hide/hideAbility）→ 关不掉。
    // 对「关闭=隐藏」的主窗(browser1)与已知播放窗（MediaSessionAdapter.knownPlayerWindows），延迟 200ms
    // 等 Electron close 流程跑完，再让壳层补一次 hideIfMinimized（hideWindow→hideAbility，与前台关窗同路径，
    // 释放播控/托盘并让任务栏项消失）。直播/上传等关闭=销毁的窗口不在此列（仍由 Electron destroy）。
    try {
      let termWid: number = 0;
      if (this.xcomponentId !== undefined && this.xcomponentId.startsWith(ConfigData.WINDOW_PREFIX)) {
        termWid = Number(this.xcomponentId.substring(ConfigData.WINDOW_PREFIX.length));
      }
      const termWin = this.getWindow();
      if (termWid > 0 && termWin !== undefined &&
        termWin.getWindowStatus() === window.WindowStatusType.MINIMIZE &&
        (termWid === 1 || Inject.getOrCreate(MediaSessionAdapter).isKnownPlayerWindow(termWid))) {
        LogUtil.info(TAG, `min-close: minimized window id=${termWid} requested close -> schedule hideIfMinimized`);
        this.scheduleTimeout(() => {
          try {
            Inject.getOrCreate(AppWindowAdapter).hideIfMinimized(termWid);
          } catch (eMinClose) {
            LogUtil.warn(TAG, 'min-close hide failed: ' + JSON.stringify(eMinClose));
          }
        }, 200);
      }
    } catch (eMinClose0) {
      LogUtil.warn(TAG, 'min-close check failed: ' + JSON.stringify(eMinClose0));
    }
    this.nativeContext.OnWindowEvent(this.xcomponentId, WebAbility.WINDOW_CLOSE);
    return true;
  }

  // fix(pad-top v3, 2026-12-28 / r64): 平板普通模式顶部避让高度（px）。
  // - 非平板 / 非普通模式（2in1、自由多窗、电脑模式）→ 0（不做避让）；
  // - 视频全屏（AppWindowAdapter.setFullscreen → AppStorage bpcPadFs=1）→ 0（内容铺满整窗）；
  // - 其余 → 状态栏高度（TYPE_SYSTEM.topRect.height，本机 82px）。
  private padTopInset(windowClass: window.Window): number {
    try {
      if (deviceInfo.deviceType !== 'tablet' || this.contextAdapter?.isPadNormalModel() !== true) {
        return 0;
      }
      if (this.padFsFull) {
        return 0;
      }
      // feat(status-immersive v1, r83): 状态栏沉浸 → 不做顶部避让（内容铺满整窗）
      if (AppStorage.get<number>('bpcStatusImmersive') === 1) {
        return 0;
      }
      let inset: number = 0;
      try {
        const sysArea = windowClass.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
        inset = sysArea.topRect.height > 0 ? sysArea.topRect.height : 0;
      } catch (eInsetArea) {
        inset = 0;
      }
      // fix(pad-top v5, 2026-12-28 / r66): 退出全屏瞬间状态栏可能尚未恢复上报（top=0）→ 回退到上次记录的非零值。
      if (inset <= 0) {
        try {
          const storedTop: number | undefined = AppStorage.get<number>('bpcSafeTopPx');
          if (storedTop !== undefined && storedTop > 0) {
            inset = storedTop;
          }
        } catch (eInsetStored) {
        }
      }
      return inset;
    } catch (eInset) {
      return 0;
    }
  }

  // fix(pad-top v2, 2026-12-28 / r63): 平板普通模式顶部避让（原生窗口内容矩形）。
  // fix(pad-top v3, 2026-12-28 / r64): 去掉 status 参数 —— 不再用 window status 判全屏（本机启动即 FULL_SCREEN=1），
  // 改由 padTopInset() 统一算（状态栏高度 / 视频全屏标志）。OnWindowRectChange 的 pos/size 语义：
  // pos=(left, top=状态栏高度)、size=(宽, 全高-状态栏高度)，即原生把 Chromium 内容窗口放在状态栏下方。
  private applyPadWindowRect(windowClass: window.Window, deltaW: number = 0, deltaH: number = 0): void {
    try {
      // fix(pad-r68 v1): 不再在非普通模式早退——自由多窗需要把原生内容矩形复位为整窗（padTopInset() 此时=0）；
      // 否则模式切换后可能残留 top=82 的旧矩形。仅非平板跳过。
      if (deviceInfo.deviceType !== 'tablet') {
        return;
      }
      const topPx: number = this.padTopInset(windowClass);
      const prop = windowClass.getWindowProperties();
      const windowBound: window.Rect = computePadContentRect(prop, topPx, deltaW, deltaH);
      this.nativeContext.OnWindowRectChange(this.xcomponentId, windowBound, 0);
      LogUtil.info(TAG, '[pad-top] applyRect top=' + windowBound.top + ' h=' + windowBound.height +
        ' w=' + windowBound.width + ' inset=' + topPx +
        (deltaW !== 0 || deltaH !== 0 ? ' nudge=' + deltaW + ',' + deltaH : '') + ' win=' + this.xcomponentId);
    } catch (ePadRect) {
      LogUtil.warn(TAG, '[pad-top] applyRect failed: ' + JSON.stringify(ePadRect));
    }
  }

  // fix(r74 / A5): 统一登记可取消定时器；窗口销毁后不再回调已关闭窗口。
  private scheduleTimeout(cb: () => void, delayMs: number): number {
    let id: number = 0;
    id = setTimeout(() => {
      const idx: number = this.timeoutIds.indexOf(id);
      if (idx >= 0) {
        this.timeoutIds.splice(idx, 1);
      }
      if (this.destroyed) {
        return;
      }
      try {
        cb();
      } catch (eTimerCb) {
        LogUtil.warn(TAG, '[timer] callback failed: ' + JSON.stringify(eTimerCb));
      }
    }, delayMs);
    this.timeoutIds.push(id);
    return id;
  }

  private clearAllTimeouts(): void {
    for (let i = 0; i < this.timeoutIds.length; i++) {
      try {
        clearTimeout(this.timeoutIds[i]);
      } catch (eTimerClr) {
      }
    }
    this.timeoutIds = [];
  }

  // fix(r74 / B5): AppWindowAdapter（经 WebProxy）按窗口更新视频全屏标志，写本窗口 LocalStorage。
  public setPadFsState(full: boolean): void {
    this.padFsFull = full;
    try {
      this.pageStorage?.setOrCreate('bpcPadFs', full ? 1 : 0);
    } catch (ePadFsState) {
    }
  }

  // fix(r74 / B6): AppWindowAdapter 用来判断目标窗口内容是否已加载完成后再置前。
  public isContentReady(): boolean {
    return this.contentLoaded;
  }

  // fix(pad-r71 v1, 2026-12-29): 用 1px 矩形抖动触发 Chromium OnBoundsChanged，按当前 display scale 重算 viewport。
  // 仅平板生效（applyPadWindowRect 内部再判 deviceInfo.tablet）。baseDelay 时缩 1px、+170ms 还原；
  // 调用方按需调度两轮（如 250/900 或 700/1500）覆盖系统 density 回调先后与 Ability/窗口创建时序不定。
  private scheduleViewportNudge(win: window.Window | undefined, baseDelay: number): void {
    if (win === undefined || deviceInfo.deviceType !== 'tablet') {
      return;
    }
    try {
      this.scheduleTimeout(() => {
        try {
          this.applyPadWindowRect(win, -1, 0);
        } catch (eNudge1) {
        }
      }, baseDelay);
      this.scheduleTimeout(() => {
        try {
          this.applyPadWindowRect(win, 0, 0);
        } catch (eNudge2) {
        }
      }, baseDelay + 170);
      LogUtil.info(TAG, '[pad-top] viewport nudge scheduled win=' + this.xcomponentId + ' delay=' + baseDelay);
    } catch (eNudge) {
      LogUtil.warn(TAG, '[pad-top] viewport nudge schedule failed: ' + JSON.stringify(eNudge));
    }
  }

  // fix(fs-sync v1, 2026-12-29 / r72): 全屏请求文件桥（app.js handleSetFullScreen → .bpc-fs-req：`<t> <wid> <fs>`）。
  // 背景/三键还原后 Electron/CPF 的 fullscreen 状态会失步（r72 日志 15:02 fs-exit retry 3 次全无效）；
  // 这里按本窗口真实原生状态直接 maximize(ENTER_IMMERSIVE)/recover()，不再完全依赖 Electron setFullScreen。
  // fix(r74 / B4): fsReqStartAt 在 onWindowStageCreate 开始就写入，只丢弃早于本 Ability 创建时间的旧请求；
  // 不再用 loadContent 回调时间减 2s 过滤（慢加载窗口的首个请求会被误丢）。
  private startFsReqBridge(win: window.Window): void {
    if (this.fsReqTimer >= 0) {
      return;
    }
    this.fsReqTimer = setInterval(() => {
      this.pollFsReq(win);
    }, 100);
    LogUtil.warn(TAG, '[fs-bridge] start win=' + this.xcomponentId + ' sysId=' + this.windowSystemId);
  }

  private pollFsReq(win: window.Window): void {
    try {
      if (this.destroyed || this.windowSystemId <= 0) {
        return;
      }
      // fix(r74 / A11): 按窗口分文件（app.js 写 .bpc-fs-req-<wid>），多窗口互不覆盖。
      const path: string = '/data/storage/el2/base/cache/.bpc-fs-req-' + this.windowSystemId;
      let text: string = '';
      try {
        text = fs.readTextSync(path).trim();
      } catch (eRead) {
        return;
      }
      if (text.length === 0) {
        return;
      }
      const parts: string[] = text.split(' ');
      if (parts.length < 3) {
        return;
      }
      const reqT: number = Number(parts[0]);
      const wid: number = Number(parts[1]);
      const want: boolean = parts[2] === '1';
      if (!(reqT > 0) || !(wid > 0)) {
        return;
      }
      if (reqT < this.fsReqStartAt) {
        return;
      }
      if (wid !== this.windowSystemId) {
        return;
      }
      if (reqT <= this.fsReqLastT) {
        return;
      }
      this.fsReqLastT = reqT;
      this.fsReqGen++;
      const gen: number = this.fsReqGen;
      LogUtil.warn(TAG, '[fs-bridge] got wid=' + wid + ' fs=' + (want ? 1 : 0) + ' t=' + reqT + ' win=' + this.xcomponentId);
      this.applyFsReqNative(win, want, 0, gen);
    } catch (ePoll) {
    }
  }

  private applyFsReqNative(win: window.Window, want: boolean, attempt: number, gen: number): void {
    try {
      if (this.destroyed || gen !== this.fsReqGen) {
        return; // 窗口已销毁 / 已收到更新的全屏请求（快速切换），丢弃旧重试链
      }
      let isPad: boolean = false;
      try {
        isPad = this.contextAdapter?.isPadNormalModel() === true;
      } catch (ePadMode) {
        isPad = false;
      }
      // 平板普通模式：同步 bpcPadFs / 系统状态栏导航条 / 顶部矩形（与 AppWindowAdapter.setFullscreen/unMaximize 同源）。
      try {
        Inject.getOrCreate(AppWindowAdapter).applyVideoFullscreenState(win, this.xcomponentId, want);
      } catch (ePadApply) {
      }
      const status = win.getWindowStatus();
      if (want) {
        if (status !== window.WindowStatusType.FULL_SCREEN) {
          LogUtil.warn(TAG, '[fs-bridge] maximize attempt=' + attempt + ' status=' + status + ' win=' + this.xcomponentId);
          win.maximize(window.MaximizePresentation.ENTER_IMMERSIVE).then(() => {
            if (attempt < 3) {
              this.scheduleTimeout(() => {
                this.applyFsReqNative(win, want, attempt + 1, gen);
              }, 400);
            }
          }).catch((err: BusinessError) => {
            LogUtil.warn(TAG, '[fs-bridge] maximize failed attempt=' + attempt + ': ' + JSON.stringify(err));
            if (attempt < 3) {
              this.scheduleTimeout(() => {
                this.applyFsReqNative(win, want, attempt + 1, gen);
              }, 400);
            }
          });
        } else {
          LogUtil.warn(TAG, '[fs-bridge] want=1 already FULL_SCREEN win=' + this.xcomponentId);
        }
      } else {
        if (isPad) {
          return;
        }
        if (status === window.WindowStatusType.FULL_SCREEN) {
          LogUtil.warn(TAG, '[fs-bridge] recover attempt=' + attempt + ' win=' + this.xcomponentId);
          win.recover().then(() => {
            if (attempt < 3) {
              this.scheduleTimeout(() => {
                this.applyFsReqNative(win, want, attempt + 1, gen);
              }, 350);
            }
          }).catch((err: BusinessError) => {
            LogUtil.warn(TAG, '[fs-bridge] recover failed attempt=' + attempt + ': ' + JSON.stringify(err));
            if (attempt < 3) {
              this.scheduleTimeout(() => {
                this.applyFsReqNative(win, want, attempt + 1, gen);
              }, 350);
            }
          });
        }
      }
    } catch (eApply) {
      LogUtil.warn(TAG, '[fs-bridge] apply exception: ' + JSON.stringify(eApply));
    }
  }

  // fix(pad-r68 v1): 同步「平板普通模式」标志；free multi-window / 2in1 时归 0，页面根 padding 与 /touch pad 随之复位。
  private syncPadNormalState(win: window.Window | undefined, refreshScale: boolean): void {
    try {
      const padNormal: number = this.contextAdapter?.isPadNormalModel() === true ? 1 : 0;
      let prev: number | undefined = undefined;
      try {
        prev = AppStorage.get<number>('bpcPadNormal');
      } catch (ePrev) {
      }
      AppStorage.setOrCreate('bpcPadNormal', padNormal);
      // feat(harmony-window-mode v1, 2026-12-29 / r70): 平台模式变化（普通模式 ↔ 自由多窗/电脑）落盘，app.js 即时切换单/多窗口行为。
      try {
        PadModeFile.write(this.context, padNormal);
      } catch (ePadModeSync) {
      }
      // fix(r74 / B5): 离开普通模式或模式切换时复位本窗口视频全屏标志，避免残留 1 让顶部避让丢失。
      if (padNormal !== 1 || (prev !== undefined && prev !== padNormal)) {
        this.setPadFsState(false);
      }
      LogUtil.info(TAG, '[pad-top] padNormal sync=' + padNormal + ' prev=' + String(prev) +
        ' refresh=' + (refreshScale ? 1 : 0) + ' win=' + this.xcomponentId);
      if (win === undefined) {
        return;
      }
      // 立即应用新 pad 状态下的内容矩形，并让系统三键立即按新模式刷新（不必等 decorTimer）。
      this.applyPadWindowRect(win);
      try {
        this.applyTabletStatusBarVisibility(win);
      } catch (eSbVis) {
      }
      try {
        this.applySystemButtons(win, this.xcomponentId ? this.xcomponentId : ConfigData.DEFAULT_WINDOW_ID);
      } catch (eBtn) {
      }
      try {
        this.applyDecorButtonColor(win, this.xcomponentId ? this.xcomponentId : ConfigData.DEFAULT_WINDOW_ID);
      } catch (eClr) {
      }
      if (!refreshScale || deviceInfo.deviceType !== 'tablet') {
        return;
      }
      // 密度切换后 Chromium OhosScreen::OnDisplayEvent 只更新 display scale，不重算已有窗口的 viewport；
      // fix(r74 / D3): 350/520/900/1070 等价于 scheduleViewportNudge(350) + scheduleViewportNudge(900)，复用并纳入 A5 清理。
      try {
        this.scheduleViewportNudge(win, 350);
        this.scheduleViewportNudge(win, 900);
      } catch (eNudge) {
      }
    } catch (eSync) {
      LogUtil.warn(TAG, '[pad-top] padNormal sync failed: ' + JSON.stringify(eSync));
    }
  }

  // feat(status-immersive v1, 2026-12-31 / r83): 读取 app.js 落盘的状态栏沉浸开关（1=沉浸，0=关闭，-1=文件不存在）
  private readStatusImmersiveFromDisk(): number {
    const paths: string[] = [
      '/data/storage/el2/base/cache/.bpc-status-immersive',
      '/data/storage/el2/base/files/.bpc-status-immersive'
    ];
    for (let i = 0; i < paths.length; i++) {
      try {
        const t: string = fs.readTextSync(paths[i]).trim();
        if (t === '1') { return 1; }
        if (t === '0') { return 0; }
      } catch (eReadImm) {
      }
    }
    return -1;
  }

  private isStatusImmersive(): boolean {
    try {
      return AppStorage.get<number>('bpcStatusImmersive') === 1;
    } catch (eIsImm) {
      return false;
    }
  }

  // 平板普通模式状态栏显隐：沉浸=隐藏；自由多窗/电脑模式或视频全屏时按原逻辑（自由模式恢复显示；视频全屏由 applyPadTopRect 处理）
  private applyTabletStatusBarVisibility(win: window.Window | undefined): void {
    if (win === undefined || deviceInfo.deviceType !== 'tablet') {
      return;
    }
    try {
      const padNormal: boolean = this.contextAdapter?.isPadNormalModel() === true;
      const immersive: boolean = this.isStatusImmersive();
      const show: boolean = !(padNormal && (immersive || this.padFsFull));
      win.setSpecificSystemBarEnabled('status', show).then(() => {
        LogUtil.info(TAG, '[status-immersive] status visible=' + (show ? 1 : 0) +
          ' pad=' + (padNormal ? 1 : 0) + ' immersive=' + (immersive ? 1 : 0) +
          ' fs=' + (this.padFsFull ? 1 : 0) + ' win=' + this.xcomponentId);
      }).catch((err: BusinessError) => {
        LogUtil.warn(TAG, '[status-immersive] set status failed: ' + JSON.stringify(err));
      });
    } catch (eVis) {
      LogUtil.warn(TAG, '[status-immersive] set status threw: ' + JSON.stringify(eVis));
    }
  }

  // 状态栏图标/文字颜色跟随应用内主题（主窗用 biliDecorMainDark，其它窗用 biliDecorPlayerDark；未上报时退回系统色）
  private applyStatusBarStyle(win: window.Window, winId: string): void {
    if (deviceInfo.deviceType !== 'tablet') {
      return;
    }
    try {
      let dark: number = -1;
      const key: string = (winId === ConfigData.DEFAULT_WINDOW_ID) ? 'biliDecorMainDark' : 'biliDecorPlayerDark';
      const v: number | undefined = AppStorage.get<number>(key);
      if (v === 0 || v === 1) {
        dark = v;
      }
      if (dark < 0) {
        const mv: number | undefined = AppStorage.get<number>('biliDecorMainDark');
        if (mv === 0 || mv === 1) {
          dark = mv;
        }
      }
      if (dark < 0) {
        dark = this.needDarkMode() ? 1 : 0;
      }
      const sig: string = String(dark) + '|' + (this.padFsFull ? '1' : '0');
      if (sig === this.statusBarStyleSig) {
        return;
      }
      const contentColor: string = dark === 1 ? '#FFFFFF' : '#000000';
      const sysBarProps: window.SystemBarProperties = {
        statusBarColor: '#0000FF00',
        navigationBarColor: '#0000FF00',
        statusBarContentColor: contentColor,
        navigationBarContentColor: contentColor
      };
      win.setWindowSystemBarProperties(sysBarProps).then(() => {
        this.statusBarStyleSig = sig;
        LogUtil.info(TAG, '[statusbar-color] content=' + (dark === 1 ? 'white' : 'black') + ' win=' + winId);
      }).catch((err: BusinessError) => {
        LogUtil.warn(TAG, '[statusbar-color] set failed: ' + JSON.stringify(err));
      });
    } catch (eSbs) {
      LogUtil.warn(TAG, '[statusbar-color] threw: ' + JSON.stringify(eSbs));
    }
  }

  // 轮询 .bpc-status-immersive（300ms）：设置变化后即时显隐状态栏、更新顶部避让与页面根 padding（AppStorage bpcStatusImmersive）
  private startStatusImmersiveBridge(win: window.Window, winId: string): void {
    if (this.statusImmersiveTimer >= 0) {
      clearInterval(this.statusImmersiveTimer);
      this.statusImmersiveTimer = -1;
    }
    this.statusImmersiveTimer = setInterval(() => {
      try {
        if (this.destroyed) {
          return;
        }
        const val: number = this.readStatusImmersiveFromDisk();
        if (val < 0) {
          return;
        }
        const prev: number | undefined = AppStorage.get<number>('bpcStatusImmersive');
        if (prev === val) {
          return;
        }
        AppStorage.setOrCreate('bpcStatusImmersive', val);
        this.statusImmersiveLast = val;
        LogUtil.info(TAG, '[status-immersive] change ' + String(prev) + ' -> ' + val + ' win=' + this.xcomponentId);
        this.applyTabletStatusBarVisibility(win);
        this.applyPadWindowRect(win);
        this.applyStatusBarStyle(win, winId);
      } catch (eTickImm) {
      }
    }, 300);
  }

  private onPadWindowStageCreate(windowClass: window.Window, storage: LocalStorage) {
    this.updateAvoidAreaStatus(false);

    let avoidArea = windowClass.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
    let statusBarHeight = avoidArea.topRect.height;
    storage.setOrCreate('statusBarHeight', statusBarHeight);
    this.displayAdapter?.setStatusBarHeight(statusBarHeight);

    // feat(touch-input v2, 2026-12-27 / r55): 底部导航条（小横条）避让高度 → AppStorage.bpcBottomAvoidPx（px），
    // 由 MediaSessionAdapter /touch?type=state 下发给 preload，非全屏播放器控制条整体上移避让。
    try {
      let navArea = windowClass.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      let navBottom = navArea.bottomRect.height;
      if (navBottom < 0) {
        navBottom = 0;
      }
      AppStorage.setOrCreate('bpcBottomAvoidPx', navBottom);
      LogUtil.info(TAG, '[touch] navAvoid bottom=' + navBottom);
    } catch (eNav0) {
      LogUtil.warn(TAG, '[touch] navAvoid read failed: ' + JSON.stringify(eNav0));
    }

    windowClass.on('avoidAreaChange', (data) => {
      if (data.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
        let navBottom = data.area.bottomRect.height;
        if (navBottom < 0) {
          navBottom = 0;
        }
        AppStorage.setOrCreate('bpcBottomAvoidPx', navBottom);
        LogUtil.info(TAG, '[touch] navAvoid change bottom=' + navBottom);
        return;
      }
      if (data.type !== window.AvoidAreaType.TYPE_SYSTEM) {
        return;
      }

      let statusBarHeight = data.area.topRect.height;
      storage.setOrCreate('statusBarHeight', statusBarHeight);
      LogUtil.info(TAG, 'Avoidarea changes,statusBarHeight:' + statusBarHeight);
      this.displayAdapter?.setStatusBarHeight(statusBarHeight);

      if (deviceInfo.sdkApiVersion >= 20) {
        this.nativeContext.OnAvoidAreaChangeCallback(statusBarHeight);
      }

      // fix(r74 / D2): 与 applyPadWindowRect / applyPadTopRect 共用同一矩形公式。
      const prop = windowClass.getWindowProperties();
      const windowBound: window.Rect = computePadContentRect(prop, this.padTopInset(windowClass), 0, 0);
      this.nativeContext.OnWindowRectChange(this.xcomponentId, windowBound, 0);
    });
  }

  private checkSingleInstance(): boolean {
    if (!CheckEmptyUtils.isEmpty(this.xcomponentId)) {
      return false;
    }
    this.openNewWindow(this.startUri);
    this.closeWindow();
    return true;
  }

  private openNewWindow(open_url: string) {
    this.nativeContext.ExecuteCommand(CommandType.kNewWindow, { url: open_url });
  }

  public getWindowName(window: window.Window) {
    try {
      let prop = window.getWindowProperties();
      if (prop && prop.name) {
        return prop.name;
      }
    } catch (error) {
      LogUtil.warn(TAG, `Failed to get main window name, id: ${this.xcomponentId}`);
    }
    return "";
  }

  private openURL(url: string) {
    LogUtil.debug(TAG, 'openURL is called, url: ' + url);
    this.nativeContext.ExecuteCommand(CommandType.kOpenURL, { url: url });
  }

  private needDarkMode(): boolean {
    if (this.useDarkMode) {
      return true;
    }
    try {
      const currentColorMode: ConfigurationConstant.ColorMode | undefined = this.context.config.colorMode;
      if (currentColorMode !== undefined) {
        return currentColorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      }
    } catch (eNd) {
    }
    return false;
  }

  // feat(syswinbtn v1, 2026-12-24): 小窗模式判据——preload 探针上报的 biliMiniWid 与本窗口系统 id 一致。
  private isMiniWindow(winId: string): boolean {
    try {
      if (this.windowSystemId <= 0) {
        return false;
      }
      const miniWid: number | undefined = AppStorage.get<number>('biliMiniWid');
      return miniWid !== undefined && miniWid === this.windowSystemId;
    } catch (eMini) {
      return false;
    }
  }

  // feat(login-winbtn v1, 2026-12-27): 登录窗识别——render/login.html 的 HTML 标题固定「登录-哔哩哔哩」，
  // Electron 主进程更新标题时经 AppWindowAdapter.setTitle → WebBaseAbility.setWindowTitle → this.windowTitle 记下。
  // 只精确匹配（避免视频标题含「登录」字样时误伤播放窗）。
  private isLoginWindow(): boolean {
    return this.windowTitle === '登录-哔哩哔哩';
  }

  // 标题到达（如登录窗页面 <title> 解析后）立即重算系统三键，不等 decorTimer。
  protected onWindowTitleChanged(title: string): void {
    try {
      if (this.windowStage === undefined || title.length === 0) {
        return;
      }
      const win: window.Window = this.windowStage.getMainWindowSync();
      this.applySystemButtons(win, this.xcomponentId ? this.xcomponentId : ConfigData.DEFAULT_WINDOW_ID);
    } catch (eTitleHook) {
    }
  }

  // fix(single-decor v1, 2026-12-27 / r43): 单窗口模式下主窗被视频/直播/universal surface 覆盖时，
  // preload 监听 Electron 主进程 window/mainCoveredChange → /probe?event=singleSurface 写入
  // AppStorage.biliSingleSurfaceWid/biliSingleSurface；仅当 wid 匹配本窗系统 id 时生效（主窗 browser1）。
  private singleMainSurface(winId: string): string {
    try {
      if (winId !== ConfigData.DEFAULT_WINDOW_ID || this.windowSystemId <= 0) {
        return '';
      }
      const sw: number | undefined = AppStorage.get<number>('biliSingleSurfaceWid');
      const sv: string | undefined = AppStorage.get<string>('biliSingleSurface');
      if (sw === this.windowSystemId && sv !== undefined && sv.length > 0) {
        return sv;
      }
    } catch (eSS) {
    }
    return '';
  }

  // 三键关闭按钮距窗口右边：对齐当前网页三键的位置（主窗 40 内边距-8 负边距=32；
  // 播放窗 12 内边距+5 mr_xs=17；小窗拖条 margin-right 12）。
  // fix(decor-margin-range v1, 2026-12-25): SDK `DecorButtonStyle.closeButtonRightMargin` 只允许
  // 6~22vp（默认 20）——主窗原值 32 越界 → setDecorButtonStyle 同步抛 401（out of range params），
  // 主窗三键配色从未生效（日志实证：成功行全是 margin=17，无 margin=32）。网页 32 无法达到，取上限 22。
  // fix(single-decor v1, 2026-12-27 / r43): 单窗口 surface（视频/直播）主窗用 17；小窗（含单窗口小窗主窗）12。
  private decorRightMargin(winId: string, mini: boolean): number {
    if (mini) {
      return 12;
    }
    if (winId === ConfigData.DEFAULT_WINDOW_ID) {
      return this.singleMainSurface(winId).length > 0 ? 17 : 22;
    }
    return 17;
  }

  // feat(syswinbtn v2, 2026-12-24): 系统三键可见性（普通窗口 max/min/close 三键；小窗只留关闭 ×，
  // 且关闭 × 跟随播放控件显隐——旧壳 feat(mini-ctrl v2) 同款：biliMiniCtrl=0 时三键全隐藏）。
  // 只在状态变化时调用系统接口；main/mini/ctrl 状态由 preload 探针 → AppStorage 驱动。
  private applySystemButtons(win: window.Window, winId: string): void {
    try {
      const isPadButtonSupported: boolean = deviceInfo.deviceType === 'tablet' && deviceInfo.sdkApiVersion >= 18;
      if (deviceInfo.deviceType !== '2in1' && !isPadButtonSupported) {
        return;
      }
      // fix(pad-ui v1, 2026-12-28 / r66): 平板普通模式（isPadNormalModel）不需要系统三键 → 所有窗口/页面统一隐藏
      // 最小化/最大化/关闭三键；也不做 decorHeight/右边距等「三键避让」几何对齐（网页占位另由 preload CSS display:none 取消）。
      if (deviceInfo.deviceType === 'tablet' && this.contextAdapter?.isPadNormalModel() === true) {
        if (this.decorBtnState !== '000') {
          try {
            win.setWindowTitleButtonVisible(false, false, false);
            this.decorBtnState = '000';
            LogUtil.info(TAG, 'winbtn: pad-normal hide all=000 (win=' + winId + ')');
          } catch (ePadBtn) {
            LogUtil.warn(TAG, 'winbtn: pad-normal hide failed: ' + JSON.stringify(ePadBtn));
          }
        }
        return;
      }
      const mini: boolean = this.isMiniWindow(winId);
      const loginWin: boolean = this.isLoginWindow();
      let ctrlVisible: boolean = true;
      if (mini) {
        try {
          const cv: number | undefined = AppStorage.get<number>('biliMiniCtrl');
          if (cv === 0) {
            ctrlVisible = false;
          }
        } catch (eCv) {
        }
      }
      const surf: string = this.singleMainSurface(winId);
      // fix(single-decor v1, 2026-12-27 / r43): 单窗口主窗被视频/直播覆盖时按 48 对齐（首页 75），
      // 小窗 55；decorHeight 单独签名，避免按钮可见性状态不变时高度不更新。
      const targetH: number = mini ? 55 :
        ((winId === ConfigData.DEFAULT_WINDOW_ID && surf.length === 0) ? 75 : 48);
      const hSig: string = String(targetH);
      if (hSig !== this.decorHeightSig) {
        try {
          const hBefore: number = win.getWindowDecorHeight();
          win.setWindowDecorHeight(targetH);
          this.decorHeightSig = hSig;
          LogUtil.info(TAG, 'winbtn: decorHeight ' + hBefore + ' -> ' + targetH +
            ' (win=' + winId + ', mini=' + mini + ', single=' + surf + ')');
        } catch (eH) {
          LogUtil.warn(TAG, 'winbtn: setWindowDecorHeight failed: ' + JSON.stringify(eH));
        }
      }
      // feat(login-winbtn v1, 2026-12-27): 登录窗只保留系统关闭 ×（最大/最小对固定尺寸的登录对话框无意义）。
      const wantMax: boolean = !mini && !loginWin;
      const wantMin: boolean = !mini && !loginWin;
      const wantClose: boolean = mini ? ctrlVisible : true;
      const stateKey: string = (wantMax ? '1' : '0') + (wantMin ? '1' : '0') + (wantClose ? '1' : '0');
      if (stateKey !== this.decorBtnState) {
        win.setWindowTitleButtonVisible(wantMax, wantMin, wantClose);
        this.decorBtnState = stateKey;
        LogUtil.info(TAG, 'winbtn: max/min/close=' + stateKey + ' (win=' + winId +
          ', mini=' + mini + ', ctrl=' + ctrlVisible + ', login=' + loginWin +
          ', sysId=' + this.windowSystemId + ')');
      }
    } catch (exception) {
      LogUtil.warn(TAG, 'winbtn: setWindowTitleButtonVisible failed: ' + JSON.stringify(exception));
    }
  }

  // feat(decor-theme v1, 2026-12-24): 应用三键颜色 + 几何（间距 10、距右按窗口/小窗）。
  // 优先级：AppStorage 里网页上报的值 > 系统深浅色。只在值变化时调用系统接口。
  private applyDecorButtonColor(win: window.Window, winId: string): void {
    try {
      const isPadButtonSupported: boolean = deviceInfo.deviceType === 'tablet' && deviceInfo.sdkApiVersion >= 18;
      if (deviceInfo.deviceType !== '2in1' && !isPadButtonSupported) {
        return;
      }
      // fix(pad-ui v1, 2026-12-28 / r66): 平板普通模式系统三键已隐藏 → 不做三键颜色/几何（右边距）避让。
      if (deviceInfo.deviceType === 'tablet' && this.contextAdapter?.isPadNormalModel() === true) {
        return;
      }
      let dark: number = -1;
      try {
        const key: string = (winId === ConfigData.DEFAULT_WINDOW_ID) ?
          'biliDecorMainDark' : 'biliDecorPlayerDark';
        const v: number | undefined = AppStorage.get<number>(key);
        if (v === 0 || v === 1) {
          dark = v;
        }
      } catch (eGet) {
      }
      if (dark < 0) {
        // 网页还没上报（启动早期 / 媒体桥没起来）→ 退回系统色，至少不会全白
        dark = this.needDarkMode() ? 1 : 0;
      }
      const mini: boolean = this.isMiniWindow(winId);
      const rawMargin: number = this.decorRightMargin(winId, mini);
      // fix(decor-margin-range v1): 兜底 clamp 到 SDK 允许的 6~22vp（越界 = 401 out of range params）
      const rightMargin: number = Math.max(6, Math.min(22, rawMargin));
      if (rawMargin !== rightMargin) {
        LogUtil.error(TAG, 'decor margin out of SDK range [6,22]: raw=' + rawMargin + ' -> clamp ' + rightMargin +
          ' (win=' + winId + ')');
      }
      const styleSig: string = dark + '|' + rightMargin;
      if (styleSig === this.decorStyleSig) {
        return;
      }
      // perf(o2, 2026-12-25): 失败记忆——setDecorButtonStyle 抛 401（out of range params，某些窗口状态不支持）时
      // 原实现不更新 decorStyleSig → 每 200/500ms 重试一次（实测 2.5 分钟 286 条）。同一 sig 最多试 3 次，
      // 之后直接放弃；主题/几何再变（sig 变了）会重新尝试。
      if (styleSig === this.decorFailSig && this.decorFailCount >= 3) {
        return;
      }
      const buttonStyle: window.DecorButtonStyle = {
        colorMode: (dark === 1) ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK :
          ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT,
        spacingBetweenButtons: 10,
        closeButtonRightMargin: rightMargin
      };
      try {
        win.setDecorButtonStyle(buttonStyle);
      } catch (eStyle) {
        if (styleSig === this.decorFailSig) {
          this.decorFailCount++;
        } else {
          this.decorFailSig = styleSig;
          this.decorFailCount = 1;
        }
        LogUtil.warn(TAG, 'setDecorButtonStyle failed: ' + JSON.stringify(eStyle) +
          ' (sig=' + styleSig + ', fail#' + this.decorFailCount + ')');
        return;
      }
      this.decorStyleSig = styleSig;
      this.decorFailSig = '';
      this.decorFailCount = 0;
      LogUtil.info(TAG, 'decor button -> ' + (dark === 1 ? 'dark' : 'light') +
        ' margin=' + rightMargin + ' (win=' + winId + ', mini=' + mini + ')');
    } catch (exception) {
      LogUtil.warn(TAG, 'setDecorButtonStyle failed: ' + JSON.stringify(exception));
    }
  }
};
