// Copyright (c) 2024 Huawei Device Co., Ltd. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import bundleManager from '@ohos.bundle.bundleManager';
import { inject, injectable } from 'inversify';
import { BusinessError } from '@ohos.base';
import common from '@ohos.app.ability.common';
import { display, NodeContent, window } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import Want from '@ohos.app.ability.Want';
import { BaseAdapter } from '../common/BaseAdapter';
import LogUtil from '../utils/LogUtil';
import { AbilityManager } from '../common/AbilityManager';
import LogMethod from '../common/LogDecorator';
import { contextConstant, StartOptions } from '@kit.AbilityKit';
import { ILogin, ILoginInfo, NewWindowParam, PointCoordinate, WindowBound, kAbilityMap,
  AbilityType, NotificationAdapterImage } from '../interface/CommonInterface';
import LaunchHelper from '../utils/LaunchHelper';
import { ContextAdapter } from './ContextAdapter';
import { DeviceInfoAdapter } from "../adapter/DeviceInfoAdapter";
import { NativeThemeAdapter } from './NativeThemeAdapter';
import { NodeHandleManager } from '../common/NodeHandleManager';
import { ConfigData, kTitleBarHeightVP } from '../common/Constants';
import { WindowStyle } from '../common/WindowStyle';
import { computePadContentRect } from '../utils/PadRectUtil';
import CheckEmptyUtils from '../utils/CheckEmptyUtils';
import Inject from '../common/InjectModule';
// feat(avsession): 窗口关闭/显示通知播控转译层（释放/恢复播控中心内容）
import lazy { MediaSessionAdapter } from './MediaSessionAdapter';

const TAG: string = 'AppWindow';

@injectable()
export class AppWindowAdapter extends BaseAdapter {
  private abilityManager: AbilityManager;
  // fix(bundle-name v1, 2026-12-25): 原来默认值硬编码 CPF 原包名 com.huawei.ohos_chromium（不存在的包），
  // 只在构造函数的异步 getBundleInfoForSelf 回来后才被覆盖 → 冷启动首批 createWindow 会 startAbility 失败。
  // 改为构造函数里同步取一次当前包名（getBundleInfoForSelfSync），去掉异步覆盖的竞态。
  private bundleName: string = '';
  private bundleFlags = bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION |
                        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_METADATA;
  private queryWindowNum: number = 10;                      
  private ctxAdapter: ContextAdapter;
  private deviceInfoAdapter: DeviceInfoAdapter;
  private themeAdapter: NativeThemeAdapter;
  private nodeHandleManager: NodeHandleManager;
  private windowButtonVisibility: Map<number, boolean> = new Map<number, boolean>();
  private hiddenByElectron: Set<number> = new Set<number>();
  // fix(r74 / B6): 内容未就绪时挂起置前请求，等 WebAbility loadContent 完成后再补。
  private pendingRaiseIds: Set<number> = new Set<number>();
  private loginWindow: window.Window | null = null;
  private loginWindowOwnerId: number | null = null;
  private loginWindowCleanup: (() => void) | null = null;
  private loginWindowReconcile: (() => void) | null = null;
  private loginWindowRequestedVisible: boolean = false;
  private loginWindowAccountUeaActive: boolean = false;
  private loginWindowBounds: WindowBound | null = null;

  constructor(
    @inject(AbilityManager) abilityManager: AbilityManager,
    @inject(ContextAdapter) ctxAdapter: ContextAdapter,
    @inject(DeviceInfoAdapter) deviceInfoAdapter: DeviceInfoAdapter,
    @inject(NativeThemeAdapter) themeAdapter: NativeThemeAdapter,
    @inject(NodeHandleManager) nodeHandleManager: NodeHandleManager
  ) {
    super();
    this.abilityManager = abilityManager;
    this.ctxAdapter = ctxAdapter;
    this.deviceInfoAdapter = deviceInfoAdapter;
    this.themeAdapter = themeAdapter;
    this.nodeHandleManager = nodeHandleManager;

    try {
      const data: bundleManager.BundleInfo = bundleManager.getBundleInfoForSelfSync(this.bundleFlags);
      this.bundleName = data?.name;
    } catch (err) {
      let message = (err as BusinessError).message;
      LogUtil.error(TAG, `getBundleInfoForSelfSync failed.: ${message}`);
    }
  }

  private getWindow(id: number): window.Window | undefined {
    return this.abilityManager.getProxy(id)?.getWindow();
  }

  isHiddenWindow(id: number): boolean {
    return this.hiddenByElectron.has(id);
  }

  private applyShadow(windowClass: window.Window, id: number, hasShadow: boolean): void {
    if (deviceInfo.sdkApiVersion < 20) {
      LogUtil.warn(TAG, `[shadow] setWindowShadowEnabled requires API 20, current API is ${deviceInfo.sdkApiVersion}`);
      return;
    }
    try {
      windowClass.setWindowShadowEnabled(hasShadow).then(() => {
        LogUtil.info(TAG, `[shadow] setWindowShadowEnabled succeeded, id: ${id}, enabled: ${hasShadow}`);
      }).catch((err: BusinessError) => {
        LogUtil.error(TAG, `[shadow] setWindowShadowEnabled failed, id: ${id}: ${JSON.stringify(err)}`);
      });
    } catch (err) {
      LogUtil.warn(TAG, `[shadow] setWindowShadowEnabled unavailable, id: ${id}: ${JSON.stringify(err)}`);
    }
  }

  private backgroundColor(useDarkMode: boolean): string {
    if (useDarkMode || this.themeAdapter.isDarkMode()) {
      return NativeThemeAdapter.DARK_BACKGROUND_COLOR;
    }
    return NativeThemeAdapter.LIGHT_BACKGROUND_COLOR;
  }

  @LogMethod
  createWindow(param: NewWindowParam) {
    LogUtil.info(TAG, `[ohoswindow] in AppWindowAdapter createWindow, param is ${JSON.stringify(param)}`);
    let abilityName: string = kAbilityMap.get(param.ability_type) ?? 'EntryAbility';
    const want: Want = {
      bundleName: this.bundleName,
      abilityName: abilityName,
      parameters: {
        'xcomponentId': param.window_id,
        'hideTitleBar': param.hide_title_bar,
        'useDarkMode': param.use_dark_mode,
        'titleButtonVisible': param.caption_button_visible,
        'focusable': param.focusable,
        instanceKey: param.window_id,
        'electronManagedWindow': true,
        'webappWindow': param.app_id,
        'initStatus': param.status
      }
    };

    let windowClass = this.ctxAdapter.getActiveProxy().getWindow();
    const windowProp = windowClass?.getWindowProperties();
    let xComTop: number = 0;
    let uiContext = windowClass?.getUIContext();

    if (this.nativeContext.IsSupportNodeHandleFeature() &&
      !CheckEmptyUtils.isWindowBoundsEmpty(param.bounds) &&
      !param.hide_title_bar) {
      // Keep the bounds saved in Chromium consistent with the bounds in windowRectChange,
      // otherwise the window will shift downwards the next time it is created.
      xComTop = uiContext ? uiContext.vp2px(kTitleBarHeightVP.kDefault) : xComTop;
    }

    let options: StartOptions = {
      // BrowserWindow UIAbilities must be attached to the status bar item for
      // UIAbilityContext.hideAbility()/showAbility() to hide their Dock task
      // without terminating the Electron process (as in Electron 132/138).
      processMode: contextConstant.ProcessMode.ATTACH_TO_STATUS_BAR_ITEM,
      startupVisibility: contextConstant.StartupVisibility.STARTUP_SHOW,
      // feat(splash-hide v1, 2026-12-23): 动态创建的窗口（播放窗等）隐藏系统启动页——
      // 主窗冷启动的 startWindow 由启动器拉起 EntryAbility 时展示，不受这里影响；
      // 这里只影响 Electron 通过 startAbility 新建的窗口，避免视频页启动时闪一下系统启动页 logo。
      hideStartWindow: true,
      windowLeft: param.bounds.left,
      windowTop: param.bounds.top - xComTop,
      windowWidth: param.bounds.width,
      windowHeight: param.bounds.height + xComTop,
      minWindowWidth: uiContext ?
        uiContext.px2vp(param.window_limit.min_width === 0 ? 0 :
          param.window_limit.min_width) : 0,
      minWindowHeight: uiContext ?
        uiContext.px2vp(param.window_limit.min_height === 0 ? 0 :
          param.window_limit.min_height + xComTop) : 0,
      maxWindowWidth: uiContext ?
        uiContext.px2vp(param.window_limit.max_width === 0 ? 0 :
          param.window_limit.max_width) : 0,
      maxWindowHeight: uiContext ?
        uiContext.px2vp(param.window_limit.max_height === 0 ? 0 :
          param.window_limit.max_height + xComTop) : 0,
      startWindowBackgroundColor: this.backgroundColor(param.use_dark_mode),
    }
    if (param.display_id !== 0) {
      options.displayId = param.display_id;
    }
    // fix(splash-hide v2, 2026-12-23): 旧壳经验——非主窗显式传「透明启动图」，
    // 即使系统仍显示启动页，也只会看到主题底色而不会出现应用图标/logo。
    // 与 hideStartWindow / OPTIONAL_SHOW 三保险；主窗（若经此路径创建）保持默认。
    if (param.window_id !== ConfigData.DEFAULT_WINDOW_ID) {
      try {
        const transparent = new ArrayBuffer(64 * 64 * 4);
        const pm: image.PixelMap = image.createPixelMapSync(transparent, {
          size: { width: 64, height: 64 },
          pixelFormat: image.PixelMapFormat.RGBA_8888
        });
        options.startWindowIcon = pm;
        LogUtil.info(TAG, 'startWindowIcon transparent set for ' + param.window_id);
      } catch (eTransparent) {
        LogUtil.warn(TAG, 'transparent startWindowIcon failed: ' + JSON.stringify(eTransparent));
      }
    }
    LaunchHelper.LaunchWithOptions(this.ctxAdapter.getActiveContext(), want, options, true);
  }

  @LogMethod
  closeWindow(id: number) {
    this.hiddenByElectron.delete(id);
    this.windowButtonVisibility.delete(id);
    // feat(avsession): 窗口真正关闭 → 释放播控中心内容（非活跃播放窗会被转译层忽略）
    try {
      Inject.getOrCreate(MediaSessionAdapter).onWindowHidden(id);
    } catch (eMediaClose) {
    }
    let proxy = this.abilityManager.getProxy(id);
    proxy?.closeWindow();
  }

  @LogMethod
  hideWindow(id: number) {
    const proxy = this.abilityManager.getProxy(id);
    if (!proxy) {
      LogUtil.error(TAG, 'Failed to find and hide the window, id: ' + id);
      return;
    }
    this.hiddenByElectron.add(id);
    // feat(avsession): 播放窗关闭（Electron 关窗在 CPF 里走 hideAbility）→ 释放播控中心内容
    try {
      Inject.getOrCreate(MediaSessionAdapter).onWindowHidden(id);
    } catch (eMediaHide) {
    }
    const context = proxy.getWindowContext() as common.UIAbilityContext;
    context.hideAbility()
      .then(() => LogUtil.info(TAG, 'hideAbility success, id: ' + id))
      .catch((err: BusinessError) => {
        // Without a status bar item the platform rejects hideAbility(16000067).
        // A main Window has no hideWindow API; minimize it as a compatibility fallback.
        LogUtil.warn(TAG, 'hideAbility failed, falling back to minimize, id: ' + id +
          ', cause: ' + JSON.stringify(err));
        proxy.getWindow()?.minimize().catch((hideErr: BusinessError) => {
          this.hiddenByElectron.delete(id);
          LogUtil.error(TAG, 'minimize failed, id: ' + id + ', cause: ' + JSON.stringify(hideErr));
        });
      });
  }

  // fix(min-close v1, 2026-12-27 / r41): 最小化窗口点系统 X（任务栏缩略图/多任务视图叉号）时，
  // Electron 的 win.hide() 在 CPF OHOS 上是 no-op（窗口已 MINIMIZE，不走 native Hide → 没有 AppWindowAdapter::Hide
  // → 不会调 hideAbility），主窗/播放窗从任务栏关不掉。WebAbility.onPrepareToTerminate 检测到 MINIMIZE 后
  // 延迟调本方法：状态仍 MINIMIZE 且不是 Electron 已隐藏的窗口时，直接走 hideWindow → hideAbility（与前台关窗同路径）。
  hideIfMinimized(id: number): boolean {
    try {
      const proxy = this.abilityManager.getProxy(id);
      if (!proxy) {
        LogUtil.warn(TAG, `hideIfMinimized: no proxy, id=${id}`);
        return false;
      }
      if (this.hiddenByElectron.has(id)) {
        LogUtil.info(TAG, `hideIfMinimized: already hidden by Electron, skip id=${id}`);
        return false;
      }
      const win = proxy.getWindow();
      if (win === undefined) {
        LogUtil.warn(TAG, `hideIfMinimized: no window, id=${id}`);
        return false;
      }
      const status = win.getWindowStatus();
      if (status !== window.WindowStatusType.MINIMIZE) {
        LogUtil.info(TAG, `hideIfMinimized: not minimized (status=${status}), skip id=${id}`);
        return false;
      }
      LogUtil.info(TAG, `hideIfMinimized: id=${id} minimized -> hideWindow (hideAbility)`);
      this.hideWindow(id);
      return true;
    } catch (eHm) {
      LogUtil.warn(TAG, `hideIfMinimized failed, id=${id}: ${JSON.stringify(eHm)}`);
      return false;
    }
  }

  @LogMethod
  getWindowId(id: number): number {
    const windowId = this.getWindow(id)?.getWindowProperties().id;
    if (windowId === undefined) {
      LogUtil.error(TAG, 'getWindowId failed, return -1.');
      return -1;
    }
    return windowId;
  }

  @LogMethod
  showWindow(id: number) {
    LogUtil.info(TAG, `[ohoswindow] in AppWindowAdapter showWindow, id is ${id}`);
    const proxy = this.abilityManager.getProxy(id);
    if (!proxy) {
      LogUtil.error(TAG, '[ohoswindow] Failed to find and show the window, id: ' + id);
      return;
    }
    const wasHiddenByElectron: boolean = this.hiddenByElectron.delete(id);
    // feat(avsession): 窗口重新显示 → 允许其状态重新进入播控
    try {
      Inject.getOrCreate(MediaSessionAdapter).onWindowShown(id);
    } catch (eMediaShow) {
    }
    // fix(tablet-fullscreen-loop v1, 2026-12-27 / r47): 平板「全屏视频抽搐」。
    // 平板（自由多窗关）窗口默认 FULL_SCREEN；全屏切换/恢复时 Chromium 的 Show/Activate 会频繁走到这里。
    // 对已经在台前的 scene 再调 context.showAbility()（内部是 startAbility 自己）会被 SceneBoard 当成
    // 「再次唤起当前焦点 session」→ 直接 minimize；系统再以桌面图标 reason 拉起(onNewWant) → 恢复全屏 →
    // 又 Show → 又 showAbility → 又 minimize……实测 24 秒内 FULL_SCREEN↔MINIMIZE 抖动 20 轮
    // （hilog SetWindowState 2↔4、showAbility success 后紧跟 SCBMain minimize）。
    // showAbility 只用于把 Electron hideAbility() 隐藏的窗口重新显示（hideWindow 记在 hiddenByElectron）；
    // 没被 Electron 隐藏时（可见 / 最小化——最小化由 activateWindow 的 restore 负责）不调 showAbility。
    if (!wasHiddenByElectron) {
      let curStatus: window.WindowStatusType | undefined = undefined;
      try {
        curStatus = this.getWindow(id)?.getWindowStatus();
      } catch (eSt) {
        curStatus = undefined;
      }
      LogUtil.info(TAG, `showWindow: not hidden by Electron (status=${curStatus}), skip showAbility, id=${id}`);
      // fix(raise v1, 2026-12-29 / r72): Electron show()/focus() 对已可见但在后台的窗口不会置前；
      // 多窗口下这里通过同应用内焦点转移（shiftAppWindowFocus）把目标窗置前。
      this.raiseWindowToFront(id);
      return;
    }
    const context = proxy.getWindowContext() as common.UIAbilityContext;
    context.showAbility()
      .then(() => {
        LogUtil.info(TAG, 'showAbility success, id: ' + id);
        // fix(r74 / A4): showAbility 完成后再置前（不在同步点提前调用）。
        this.raiseWindowToFront(id);
      })
      .catch((err: BusinessError) => {
        LogUtil.warn(TAG, 'showAbility failed, falling back to restore, id: ' + id +
          ', cause: ' + JSON.stringify(err));
        proxy.getWindow()?.restore().then(() => {
          this.raiseWindowToFront(id);
        }).catch((showErr: BusinessError) =>
          LogUtil.error(TAG, 'restore failed, id: ' + id + ', cause: ' + JSON.stringify(showErr)));
      });
  }

  @LogMethod
  activateWindow(id: number) {
    LogUtil.info(TAG, `[ohoswindow] in AppWindowAdapter activateWindow, id is ${id}`);
    // feat(avsession): 最小化窗口要先 restore 才能回到前台——showAbility 只负责把
    // hideAbility 隐藏的窗口重新显示，对最小化状态无效（第二轮卡片唤起播放窗失败的原因之一）。
    // fix(r74 / A4): 去掉固定 120ms 定时器；最小化先等 restore 完成，再 showWindow + 置前。
    try {
      const windowClass = this.getWindow(id);
      if (windowClass !== undefined &&
        windowClass.getWindowStatus() === window.WindowStatusType.MINIMIZE) {
        LogUtil.info(TAG, `[ohoswindow] activateWindow restore minimized window, id is ${id}`);
        windowClass.restore().then(() => {
          LogUtil.info(TAG, `[ohoswindow] activateWindow restore success, id is ${id}`);
          this.showWindow(id);
          this.raiseWindowToFront(id);
        }).catch((err: BusinessError) => {
          LogUtil.warn(TAG,
            `[ohoswindow] activateWindow restore failed, id is ${id}: ${JSON.stringify(err)}`);
          this.showWindow(id);
          this.raiseWindowToFront(id);
        });
        return;
      }
    } catch (eStatus) {
      LogUtil.warn(TAG,
        `[ohoswindow] activateWindow get window status failed, id is ${id}: ${JSON.stringify(eStatus)}`);
    }
    this.showWindow(id);
    this.raiseWindowToFront(id);
  }

  // fix(raise v1, 2026-12-29 / r72): 把同应用内已在后台（可见但失焦）的目标窗口通过 shiftAppWindowFocus 置前。
  // 记录当前获焦窗口的系统 id（AppStorage bpcFocusedWindowId，由 WebAbility windowStageEvent/windowEvent 维护）；
  // 源窗口不是焦点时会失败，200ms 后用最新焦点 id 重试一次。
  private raiseWindowToFront(id: number): void {
    try {
      const proxy = this.abilityManager.getProxy(id);
      if (!proxy) {
        this.pendingRaiseIds.add(id);
        return;
      }
      // fix(r74 / B6): 目标内容尚未 loadContent 完成时先挂起，等 WebAbility 就绪回调再置前。
      if (typeof proxy.isContentReady === 'function' && !proxy.isContentReady()) {
        this.pendingRaiseIds.add(id);
        return;
      }
      this.pendingRaiseIds.delete(id);
      const target = proxy.getWindow();
      if (!target) {
        return;
      }
      const targetProps = target.getWindowProperties();
      const targetId: number = targetProps.id;
      if (targetId <= 0) {
        return;
      }
      let status: window.WindowStatusType | undefined = undefined;
      try {
        status = target.getWindowStatus();
      } catch (eSt) {
        status = undefined;
      }
      if (status === window.WindowStatusType.MINIMIZE) {
        return;
      }
      let focusedId: number = 0;
      try {
        const v: number | undefined = AppStorage.get<number>('bpcFocusedWindowId');
        focusedId = v === undefined ? 0 : v;
      } catch (eF) {
      }
      if (focusedId <= 0 || focusedId === targetId) {
        return;
      }
      window.shiftAppWindowFocus(focusedId, targetId).then(() => {
        try {
          AppStorage.setOrCreate('bpcFocusedWindowId', targetId);
        } catch (eSet) {
        }
        LogUtil.warn(TAG, '[raise] shift focus ok ' + focusedId + ' -> ' + targetId + ' id=' + id);
      }).catch((err: BusinessError) => {
        LogUtil.warn(TAG, '[raise] shift focus failed ' + focusedId + ' -> ' + targetId + ': ' + JSON.stringify(err));
        try {
          setTimeout(() => {
            try {
              let curFocused: number = 0;
              const v2: number | undefined = AppStorage.get<number>('bpcFocusedWindowId');
              curFocused = v2 === undefined ? 0 : v2;
              if (curFocused > 0 && curFocused !== targetId) {
                window.shiftAppWindowFocus(curFocused, targetId).then(() => {
                  try {
                    AppStorage.setOrCreate('bpcFocusedWindowId', targetId);
                  } catch (eSet2) {
                  }
                  LogUtil.warn(TAG, '[raise] shift focus retry ok ' + curFocused + ' -> ' + targetId);
                }).catch((err2: BusinessError) => {
                  LogUtil.warn(TAG, '[raise] shift focus retry failed: ' + JSON.stringify(err2));
                });
              }
            } catch (eRetry) {
            }
          }, 200);
        } catch (eRs) {
        }
      });
    } catch (eRaise) {
      LogUtil.warn(TAG, '[raise] exception: ' + JSON.stringify(eRaise));
    }
  }

  // fix(r74 / B6): WebAbility loadContent 完成后回调，补做挂起的置前。
  public notifyContentReady(id: number): void {
    if (this.pendingRaiseIds.has(id)) {
      this.pendingRaiseIds.delete(id);
      this.raiseWindowToFront(id);
    }
  }

  // fix(pad-top v2, 2026-12-28 / r63): 平板普通模式顶部避让（原生窗口内容矩形）。
  // full=true（视频全屏）：top=0 铺满整窗；full=false（退出全屏/还原）：top=状态栏高度（82px），内容整体下移。
  // 仅 deviceType=tablet 且 isPadNormalModel()（平板普通模式）时执行；2in1/自由多窗/电脑模式不动。
  private applyPadTopRect(windowClass: window.Window, id: number | string, full: boolean): void {
    try {
      if (deviceInfo.deviceType !== 'tablet' || this.ctxAdapter.isPadNormalModel() !== true) {
        return;
      }
      const proxy = this.abilityManager.getProxy(id);
      if (!proxy) {
        return;
      }
      const xcompId: string = proxy.getWindowId();
      if (!xcompId) {
        return;
      }
      // fix(r74 / B5): 视频全屏标志改为写本窗口 LocalStorage（经 WebAbility.setPadFsState），不再写全局 AppStorage，
      // 避免多窗口互相覆盖 / 切模式残留（页面改用 @LocalStorageProp('bpcPadFs')）。
      if (typeof proxy.setPadFsState === 'function') {
        try {
          proxy.setPadFsState(full);
        } catch (eFsSet) {
        }
      }
      // fix(pad-ui v1, 2026-12-28 / r66): 视频全屏 → 隐藏系统状态栏 + 底部导航条（沉浸）；退出全屏/还原 → 恢复显示。
      // 本机 maximize(ENTER_IMMERSIVE) 不支持，系统不会自动隐藏系统栏，必须显式切换。
      let immersive: boolean = false;
      try {
        immersive = AppStorage.get<number>('bpcStatusImmersive') === 1;
      } catch (eImmGet) {
        immersive = false;
      }
      try {
        // feat(status-immersive v1, r83): 状态栏沉浸 → 非全屏也隐藏状态栏；退出全屏时若沉浸仍开启则继续保持隐藏
        const showStatus: boolean = !full && !immersive;
        const showNav: boolean = !full;
        windowClass.setSpecificSystemBarEnabled('status', showStatus).then(() => {
          LogUtil.info(TAG, '[pad-top] sysbar status=' + (showStatus ? 1 : 0) + ' immersive=' + (immersive ? 1 : 0) + ' win=' + xcompId);
        }).catch((errBar: BusinessError) => {
          LogUtil.warn(TAG, '[pad-top] sysbar status failed: ' + JSON.stringify(errBar));
        });
        windowClass.setSpecificSystemBarEnabled('navigationIndicator', showNav).then(() => {
          LogUtil.info(TAG, '[pad-top] sysbar nav=' + (showNav ? 1 : 0) + ' win=' + xcompId);
        }).catch((errBar: BusinessError) => {
          LogUtil.warn(TAG, '[pad-top] sysbar nav failed: ' + JSON.stringify(errBar));
        });
      } catch (eSysBar) {
        LogUtil.warn(TAG, '[pad-top] sysbar threw: ' + JSON.stringify(eSysBar));
      }
      let topPx: number = 0;
      if (!full && !immersive) {
        try {
          const storedTop: number | undefined = AppStorage.get<number>('bpcSafeTopPx');
          if (storedTop !== undefined && storedTop > 0) {
            topPx = storedTop;
          }
        } catch (eStoredTop) {
        }
        if (topPx <= 0) {
          try {
            const sysArea = windowClass.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
            topPx = sysArea.topRect.height > 0 ? sysArea.topRect.height : 0;
          } catch (eArea) {
            topPx = 0;
          }
        }
      }
      const prop = windowClass.getWindowProperties();
      const windowBound: window.Rect = computePadContentRect(prop, topPx, 0, 0);
      this.nativeContext.OnWindowRectChange(xcompId, windowBound, 0);
      LogUtil.info(TAG, '[pad-top] appRect top=' + topPx + ' h=' + windowBound.height + ' w=' + windowBound.width +
        ' fs=' + (full ? 1 : 0) + ' win=' + xcompId);
    } catch (ePadTopRect) {
      LogUtil.warn(TAG, '[pad-top] appRect failed: ' + JSON.stringify(ePadTopRect));
    }
  }

  // fix(fs-sync v1, 2026-12-29 / r72): 供 WebAbility 全屏请求文件桥直接按原生状态同步「平板普通模式」的视频全屏
  // （bpcPadFs + 系统状态栏/导航条 + 顶部矩形）；非平板普通模式内部自动跳过。
  applyVideoFullscreenState(windowClass: window.Window, xcomponentId: string, full: boolean): void {
    this.applyPadTopRect(windowClass, xcomponentId, full);
  }

  @LogMethod
  setFullscreen(id: number) {
    let windowClass = this.getWindow(id);
    if (!windowClass) {
      LogUtil.error(TAG, 'Failed to obtain the main window.');
      return;
    }
    // fix(pad-top v2, 2026-12-28 / r63): 视频全屏（Electron setFullScreen）→ 顶部避让矩形归 0（内容铺满整窗）。
    this.applyPadTopRect(windowClass, id, true);

    if (this.deviceInfoAdapter.isNormalWindowMode()) {
      this.abilityManager.getProxy(id)?.updateAvoidAreaStatus(true);
    }

    // fix(fullscreen-hover v1, 2026-12-24): 原用 ENTER_IMMERSIVE_DISABLE_TITLE_AND_DOCK_HOVER（14+），
    // 全屏时鼠标移到屏幕上下热区**不显示**系统标题栏与 Dock 任务栏（主人实测不便）。
    // 改为 ENTER_IMMERSIVE：全屏时鼠标悬停热区显示标题栏和 Dock 栏（旧壳 setFullScreen 同款）。
    // 官方 window-faqs：FULL_SCREEN 自由窗口铺满屏幕默认无标题栏/dock，可用 maximize() 与
    // setTitleAndDockHoverShown() 配置 hover 热区是否显示；两者都调时以最后调用为准。
    // fix(r74 / B1-B2): 已经 FULL_SCREEN 时不再重复 maximize（平板普通模式主窗默认 FULL_SCREEN），
    // 与 fs 桥的状态守卫一致，避免 1300001 / 双路径并发。
    try {
      if (windowClass.getWindowStatus() === window.WindowStatusType.FULL_SCREEN) {
        LogUtil.info(TAG, 'setFullscreen: already FULL_SCREEN, skip maximize, id=' + id);
        return;
      }
    } catch (eFsSt) {
    }
    windowClass.maximize(window.MaximizePresentation.ENTER_IMMERSIVE)
      .then(() => {
        LogUtil.info(TAG, 'Succeeded in maximizing the window (immersive, hover shows title/dock).');
      }).catch((err: BusinessError) => {
        LogUtil.error(TAG, 'Failed to maximize the window. Cause:' + JSON.stringify(err));
      });
  }

  @LogMethod
  setBounds(id: number, bounds: WindowBound) {
    let windowClass = this.getWindow(id);
    if (!windowClass) {
      LogUtil.error(TAG, 'Failed to obtain the main window.');
      return;
    }

    const windowProp = windowClass.getWindowProperties();
    let xComBorder: number = windowProp?.drawableRect.left || 0;
    let xComTop: number = windowProp?.drawableRect.top || 0;
    bounds.left -= xComBorder;
    bounds.top -= xComTop;
    bounds.width = bounds.width + xComBorder + xComBorder;
    bounds.height = bounds.height + xComBorder + xComTop;

    try {
      // fix(fs-exit v2, 2026-12-25): 全屏态收到明显更小的目标矩形（≤ 当前 85%）= 上层要还原窗口
      // → 先 recover 再落 bounds（原状态守卫会整段跳过 setBounds，是「退全屏窗口不缩」的直接原因之一）。
      const curStatus = windowClass.getWindowStatus();
      if (curStatus === window.WindowStatusType.FULL_SCREEN) {
        let curW: number = 0;
        let curH: number = 0;
        try {
          const wp = windowClass.getWindowProperties();
          curW = wp.windowRect.width;
          curH = wp.windowRect.height;
        } catch (eW) {
        }
        const targetArea: number = bounds.width * bounds.height;
        const curArea: number = curW * curH;
        if (curW > 0 && curH > 0 && targetArea > 0 && targetArea <= curArea * 0.85) {
          LogUtil.info(TAG, 'setBounds in FULL_SCREEN: smaller rect -> recover first, id=' + id +
            ' target=' + bounds.width + 'x' + bounds.height + ' cur=' + curW + 'x' + curH);
          windowClass.recover().then(() => {
            try {
              setTimeout(() => {
                try {
                  windowClass?.moveWindowToAsync(bounds.left, bounds.top).then(() => {
                    windowClass?.resizeAsync(bounds.width, bounds.height).catch((err: BusinessError) => {
                      LogUtil.error(TAG, 'setBounds-after-recover resize failed: ' + JSON.stringify(err));
                    });
                  }).catch((err: BusinessError) => {
                    LogUtil.error(TAG, 'setBounds-after-recover move failed: ' + JSON.stringify(err));
                  });
                } catch (eA) {
                }
              }, 350);
            } catch (eT) {
            }
          }).catch((err: BusinessError) => {
            LogUtil.warn(TAG, 'setBounds recover failed: ' + JSON.stringify(err));
          });
          return;
        }
      }
      if (windowClass.getWindowStatus() !== window.WindowStatusType.MAXIMIZE &&
        windowClass.getWindowStatus() !== window.WindowStatusType.FULL_SCREEN) {
        windowClass.moveWindowToAsync(bounds.left, bounds.top)
          .then(() => {
            if (windowClass?.getWindowStatus() !== window.WindowStatusType.MAXIMIZE &&
              windowClass?.getWindowStatus() !== window.WindowStatusType.FULL_SCREEN) {
              windowClass?.resizeAsync(bounds.width, bounds.height)
                .catch((err: BusinessError) => {
                  LogUtil.error(TAG,
                    'Failed to change the window size. Cause:' + JSON.stringify(err) + ' window status:' +
                    windowClass?.getWindowStatus());
                });
            }
          }).catch((err: BusinessError) => {
          LogUtil.error(TAG, 'Failed to move the window. Cause:' + JSON.stringify(err) + ' window status:' +
          windowClass?.getWindowStatus());
        });
      }
    } catch (exception) {
      LogUtil.error(TAG, 'move the window exception. Cause:' + JSON.stringify(exception));
    }
  }

  @LogMethod
  setEnabled(enable: boolean, id: number): boolean {
    let windowClass = this.getWindow(id);
    if (!windowClass) {
      LogUtil.error(TAG, 'Failed to obtain the main window.');
      return false;
    }
    windowClass.setWindowTouchable(enable)
      .catch((err: BusinessError) => {
        LogUtil.error(TAG, 'Failed to set the window to be touchable. Cause:' + JSON.stringify(err));
        return false;
      });
    return true;
  }

  @LogMethod
  setWindowLimits(minWidth: number,
                  minHeight: number,
                  maxWidth: number,
                  maxHeight: number,
                  id: number) {
    let windowClass = this.getWindow(id);
    if (!windowClass) {
      LogUtil.error(TAG, 'Failed to obtain the main window.');
      return;
    }

    const windowProp = windowClass.getWindowProperties();
    let xComBorder: number = windowProp?.drawableRect.left || 0;
    let xComTop: number = windowProp?.drawableRect.top || 0;

    try {
      let windowLimits: window.WindowLimits = {
        minWidth: minWidth === 0 ? minWidth : minWidth + xComBorder + xComBorder,
        minHeight: minHeight === 0 ? minHeight : minHeight + xComTop + xComBorder,
        maxWidth: maxWidth === 0 ? maxWidth : maxWidth + xComBorder + xComBorder,
        maxHeight: maxHeight === 0 ? maxHeight : maxHeight + xComTop + xComBorder,
      };
      windowClass.setWindowLimits(windowLimits, true)
        .catch((err: BusinessError) => {
          LogUtil.error(TAG, 'Failed to change the window limits. Cause: ' + JSON.stringify(err));
        });
    } catch (exception) {
      LogUtil.error(TAG, 'change the window limits exception. Cause:' + JSON.stringify(exception));
    }
  }

  @LogMethod
  setWindowButtonVisibility(id: number, visible: boolean) {
    this.windowButtonVisibility.set(id, visible);
    let windowClass = this.getWindow(id);
    if (!windowClass) {
      LogUtil.warn(TAG, `Window is not ready when setting title button visibility, id: ${id}.`);
      return;
    }
    if (this.ctxAdapter.isPadNormalModel()) {
      LogUtil.info(TAG, 'tablet free multi-window model is disabled');
      return;
    }
    try {
      windowClass.setWindowTitleButtonVisible(visible, visible, visible);
    } catch (exception) {
      LogUtil.error(TAG, 'Failed to set window title button visibility. Cause: ' + JSON.stringify(exception));
    }
  }

  @LogMethod
  getWindowButtonVisibility(id: number): boolean {
    return this.windowButtonVisibility.get(id) ?? true;
  }

  @LogMethod
  maximize(id: number) {
    let windowClass = this.getWindow(id);
    if (!windowClass) {
      LogUtil.error(TAG, 'Failed to obtain the main window.');
      return;
    }

    if (windowClass.getWindowStatus() === window.WindowStatusType.MAXIMIZE) {
      return;
    }

    try {
      windowClass.maximize(window.MaximizePresentation.EXIT_IMMERSIVE).then(() => {
        LogUtil.info(TAG, 'Succeeded in maximizing the window.');
      }).catch((err: BusinessError) => {
        LogUtil.error(TAG, 'Failed to maximize the window. Cause:' + JSON.stringify(err));
      });

      if (!this.deviceInfoAdapter.isPcMode()) {
        this.abilityManager.getProxy(id)?.updateAvoidAreaStatus(false);
      }
    } catch (exception) {
      LogUtil.error(TAG, 'maximize the window exception. Cause:' + JSON.stringify(exception));
    }
  }

  @LogMethod
  unMaximize(id: number) {
    let windowClass = this.getWindow(id);
    if (!windowClass) {
      LogUtil.error(TAG, 'Failed to obtain the main window.');
      return;
    }
    // fix(pad-top v2, 2026-12-28 / r63): 退出视频全屏/还原 → 顶部避让矩形恢复为状态栏高度。
    this.applyPadTopRect(windowClass, id, false);
    // fix(r74 / B1): 平板普通模式主窗本就是 FULL_SCREEN，recover() 会尝试把它恢复成自由悬浮窗；
    // 与 WebAbility fs 桥 `if (isPad) return;` 同口径：普通模式不 recover。
    if (this.ctxAdapter.isPadNormalModel()) {
      LogUtil.info(TAG, 'fs-exit-skip-recover: id=' + id + ' padNormal=1');
      return;
    }
    // fix(fs-exit v2, 2026-12-25): 退全屏/还原入口留痕 + 350ms 后仍在 FULL_SCREEN 再 recover 一次
    // 背景（2026-12-25 日志）：全屏退出/关窗时会走这里，但偶发失败（1300001 = already MODE_RECOVER）
    // 或窗口没缩；老壳 11-28/12-05 的 fs-exit 系列就是修这个。
    // ArkTS 闭包里不做可选收窄：先固定到非空常量
    const win: window.Window = windowClass;
    let before: string = '';
    try { before = String(win.getWindowStatus()); } catch (e0) {}
    LogUtil.info(TAG, 'fs-exit-enter: id=' + id + ' status=' + before);
    // fix(fs-sync v1, 2026-12-29 / r72): 已经是 FLOATING（已还原）时不再 recover，避免 1300001（already MODE_RECOVER）刷错误。
    try {
      if (win.getWindowStatus() === window.WindowStatusType.FLOATING) {
        LogUtil.warn(TAG, 'fs-exit-skip-recover: id=' + id + ' already FLOATING');
        return;
      }
    } catch (eSkipFs) {
    }
    try {
      win.recover().then(() => {
        LogUtil.info(TAG, 'Succeeded in setting the system bar to be invisible.');
        try {
          setTimeout(() => {
            try {
              const st = win.getWindowStatus();
              if (st === window.WindowStatusType.FULL_SCREEN) {
                LogUtil.warn(TAG, 'fs-exit-retry: still FULL_SCREEN after recover, id=' + id);
                win.recover().then(() => {
                  LogUtil.info(TAG, 'fs-exit-retry-ok: id=' + id);
                }).catch((e2: BusinessError) => {
                  LogUtil.warn(TAG, 'fs-exit-retry-fail: id=' + id + ' ' + JSON.stringify(e2));
                });
              } else {
                LogUtil.info(TAG, 'fs-exit-ok: id=' + id + ' status=' + String(st));
              }
            } catch (e3) {}
          }, 350);
        } catch (e4) {}
      }).catch((err: BusinessError) => {
        LogUtil.error(TAG, 'Failed to recover the window. Cause: ' + JSON.stringify(err));
      });
    } catch (exception) {
      LogUtil.error(TAG, 'recover the window exception. Cause:' + JSON.stringify(exception));
    }
  }

  @LogMethod
  minimize(id: number) {
    let windowClass = this.getWindow(id);
    if (!windowClass) {
      LogUtil.error(TAG, 'Failed to obtain the main window.');
      return;
    }
    windowClass.minimize()
      .catch((err: BusinessError) => {
        LogUtil.error(TAG, 'Failed to minimize the window. Cause: ' + JSON.stringify(err));
      });
  }

  // feat(touch-gestures v1, 2026-12-27 / r54): 视频页左侧竖滑调窗口亮度（0~1；-1 恢复跟随系统）。
  // 窗口级窗口亮度，不改系统亮度；按窗口键定位（main=1，多窗口播放窗为对应 browserN）。
  setWindowBrightness(id: number, value: number): boolean {
    let windowClass = this.getWindow(id);
    if (!windowClass) {
      LogUtil.warn(TAG, '[touch] setWindowBrightness window not found id=' + id + ' value=' + value);
      return false;
    }
    const v: number = Math.min(1, Math.max(-1, value));
    try {
      windowClass.setWindowBrightness(v).then(() => {
        LogUtil.info(TAG, '[touch] setWindowBrightness ok id=' + id + ' value=' + v);
      }).catch((err: BusinessError) => {
        LogUtil.warn(TAG, '[touch] setWindowBrightness failed id=' + id + ' value=' + v + ' ' + JSON.stringify(err));
      });
      return true;
    } catch (e) {
      LogUtil.warn(TAG, '[touch] setWindowBrightness threw id=' + id + ' value=' + v + ' ' + JSON.stringify(e));
      return false;
    }
  }

  @LogMethod
  setTitle(title:string, id: number) {
    let proxy = this.abilityManager.getProxy(id);
    proxy?.setWindowTitle(title);
  }

  @LogMethod
  relaunch(): boolean {
    let applicationContext = this.ctxAdapter.getContext().getApplicationContext();
    let want: Want = {
      bundleName: this.bundleName,
      abilityName: 'EntryAbility'
    };
    try {
      applicationContext.restartApp(want);
      return true;
    } catch (err) {
      LogUtil.error(TAG, 'restartApp fail, error:' + JSON.stringify(err));
      return false;
    }
  }

  @LogMethod
  setAspectRatio(id: number, aspectRatio: number) {
    let windowClass = this.getWindow(id);
    try {
      if (aspectRatio <= 0) {
        windowClass?.resetAspectRatio()?.then(() => {
          LogUtil.info(TAG, 'Succeeded in setting aspect ratio of window.');
        }).catch((err: BusinessError) => {
          LogUtil.error(TAG, 'Failed to set the aspect ratio of window. Cause:' + JSON.stringify(err));
        });
      } else {
        let promise = deviceInfo.sdkApiVersion < 21 ? windowClass?.setAspectRatio(aspectRatio) :
          windowClass?.setContentAspectRatio(aspectRatio, false, true);
        promise?.then(() => {
          LogUtil.info(TAG, 'Succeeded in setting aspect ratio of window.');
        }).catch((err: BusinessError) => {
          LogUtil.error(TAG, 'Failed to set the aspect ratio of window. Cause:' + JSON.stringify(err));
        });
      }
    } catch (exception) {
      LogUtil.error(TAG, 'Failed to set the aspect ratio of window. Cause: ' + JSON.stringify(exception));
    }
  }

  @LogMethod
  setUseNativeFrame(id: number, useNativeFrame: boolean) {
    let windowClass = this.getWindow(id);
    try {
      windowClass?.setWindowDecorVisible(useNativeFrame);
      if (!this.ctxAdapter.isPadNormalModel()) {
        // fix(syswinbtn v1, 2026-12-24): 系统三键接入后，Electron 无边框窗口（useNativeFrame=false）
        // 不再隐藏系统三键——可见性由 WebAbility.applySystemButtons 统一管理
        // （普通窗口 max/min/close 三键；播放窗小窗只留关闭 ×）。
        if (useNativeFrame) {
          windowClass?.setWindowTitleButtonVisible(true, true, true);
        }
        windowClass?.setWindowTitleMoveEnabled(useNativeFrame);
      } else {
        LogUtil.info(TAG, 'tablet free multi-window model is disabled');
      }
    } catch (exception) {
      LogUtil.error(TAG, `Failed to set the visibility of window decor. Cause code: ${exception.code}, message: ${exception.message}`);
    }
  }

  @LogMethod
  setBackgroundColor(id: number, argbColor: number) {
    let windowClass = this.getWindow(id);
    const backgroundColor = WindowStyle.decimalColorToHex(argbColor);
    let data = WindowStyle.getStyleData(id) ?? {
      backgroundColor: backgroundColor,
      opacity: 1
    };
    data.backgroundColor = backgroundColor;
    WindowStyle.updateStyleData(id, data);
    WindowStyle.getUpdateStyleFunc(id)?.(data);
    windowClass?.setWindowBackgroundColor(`#${backgroundColor}`);
  }

  @LogMethod
  setOpacity(id: number, opacity: number) {
    let windowClass = this.getWindow(id);
    let data = WindowStyle.getStyleData(id) ?? {
      backgroundColor: 'ffffffff',
      opacity: opacity
    };
    data.opacity = opacity;
    WindowStyle.updateStyleData(id, data);
    WindowStyle.getUpdateStyleFunc(id)?.(data);
    windowClass?.setWindowBackgroundColor(
      `#${WindowStyle.decimalOpacityToHex(opacity)}${data.backgroundColor.slice(2)}`);
  }

  @LogMethod
  setContentProtection(id: number, enable: boolean) {
    let windowClass = this.getWindow(id);
    try {
      windowClass?.setWindowPrivacyMode(enable, (err: BusinessError) => {
        const errCode: number = err.code;
        if (errCode) {
          LogUtil.error(TAG, `Failed to set the window to privacy mode. Cause code: ${err.code}, message: ${err.message}`);
          return;
        }
        LogUtil.info(TAG, 'Succeeded in setting the window to privacy mode.');
      });
    } catch (exception) {
      LogUtil.error(TAG, `Failed to set the window to privacy mode. Cause code: ${exception.code}, message: ${exception.message}`);
    }
  }

  @LogMethod
  setMovable(id: number, movable: boolean) {
    let windowClass = this.getWindow(id);
    try {
      windowClass?.setWindowTitleMoveEnabled(movable);
    } catch (exception) {
      LogUtil.error(TAG, `Failed to set the window Movable. Cause code: ${exception.code}, message: ${exception.message}`);
    }
  }

  @LogMethod
  setResizable(id: number, resizable: boolean) {
    let windowClass = this.getWindow(id);
    try {
      windowClass?.setResizeByDragEnabled(resizable).then(() => {}).catch((err: BusinessError) => {
        LogUtil.error(TAG, `Failed to set the window resizable. Cause ${JSON.stringify(err)}`);
      });
    } catch (exception) {
      LogUtil.error(TAG, `Failed to set the window resizable. Cause code: ${exception.code}, message: ${exception.message}`);
    }
  }

  @LogMethod
  setFocusable(id: number, focusable: boolean): void {
    const windowClass = this.getWindow(id);
    try {
      windowClass?.setWindowFocusable(focusable).then(() => {
        LogUtil.info(TAG, `setWindowFocusable succeeded, id: ${id}, focusable: ${focusable}`);
      }).catch((err: BusinessError) => {
        LogUtil.error(TAG, `setWindowFocusable failed, id: ${id}: ${JSON.stringify(err)}`);
      });
    } catch (exception) {
      LogUtil.error(TAG, `setWindowFocusable threw, id: ${id}: ${JSON.stringify(exception)}`);
    }
  }

  @LogMethod
  startWindowMoving(id: number) {
    let window = this.getWindow(id);
    if (deviceInfo.sdkApiVersion >= 14) {
      window?.startMoving().then(() => {
      }).catch((err: BusinessError) => {
        LogUtil.error(TAG, `startWindowMoving fail, error info: ${JSON.stringify(err)}`);
      });
    } else {
      LogUtil.error(TAG, 'startWindowMoving fail, sdkApiVersion is less than 14');
    }
  }

  @LogMethod
  startWindowMovingWithOffset(id: number, offsetX: number, offsetY: number) {
    let window = this.getWindow(id);
    if (deviceInfo.sdkApiVersion >= 15) {
      window?.startMoving(offsetX, offsetY).then(() => {
      }).catch((err: BusinessError) => {
        LogUtil.error(TAG, `startWindowMovingWithOffset fail, error info: ${JSON.stringify(err)}`);
      });
    } else {
      LogUtil.error(TAG, 'startWindowMovingWithOffset fail, sdkApiVersion is less than 15');
    }
  }

  @LogMethod
  getWindowsByCoordinate(coordinate: PointCoordinate,
                         callback: (windowIds: Array<string>) => void) {
    let windowIds = new Array<string>();
    if (deviceInfo.sdkApiVersion >= 14) {
      try {
        window.getWindowsByCoordinate(coordinate.displayId, this.queryWindowNum,
          coordinate.x, coordinate.y).then((windows) => {
          for (let win of windows) {
            let originWindowId: number = win.getWindowProperties().id
            let windowId = this.abilityManager.getWindowIdByOriginWindow(originWindowId);
            if (windowId) {
              windowIds.push(windowId);
            }
          }
          callback(windowIds);
        }).catch((err: BusinessError) => {
          LogUtil.error(TAG, 'window.getWindowsByCoordinate fail, code:' + JSON.stringify(err.code) +
            ',message:' + JSON.stringify(err.message));
          callback(windowIds);
        });
      } catch (err) {
        LogUtil.error(TAG, 'getWindowsByCoordinate fail, error:' + JSON.stringify(err));
        callback(windowIds);
      }
    } else {
      LogUtil.error(TAG, 'getWindowsByCoordinate fail, sdkApiVersion is less than 14');
      callback(windowIds);
    }
	}

  @LogMethod
  restore(id: number) {
    let windowClass = this.getWindow(id);
    if (!windowClass) {
      LogUtil.error(TAG, 'Failed to obtain the main window.');
      return;
    }
    windowClass.restore().then(() => {
      LogUtil.info(TAG, 'Succeeded in restoring the window.');
    }).catch((err: BusinessError) => {
      LogUtil.error(TAG, 'Failed to restore the window. Cause: ' + JSON.stringify(err));
    });
  }

  @LogMethod
  getOriginWindowIds(windowIds: Array<number>): Array<number> {
    let originWindowIds = new Array<number>();
    try {
      for (let i = 0; i < windowIds.length; i++) {
        let originWindowId = this.abilityManager.getProxy(windowIds[i])?.getOriginWindowId();
        originWindowIds.push(originWindowId ? originWindowId : -1);
      }
    } catch (err) {
      let message = (err as BusinessError).message;
      LogUtil.error(TAG, `getOriginWindowIds failed.: ${message}`);
    }
    return originWindowIds;
  }

  @LogMethod
  shiftWindowMouseEvent(sourceId: number, targetId: number,
    callback: (result: boolean) => void): void {
    if (deviceInfo.sdkApiVersion >= 15) {
      try {
        let sourceOriginWindowId = this.abilityManager.getProxy(sourceId)?.getOriginWindowId();
        let targetOriginWindowId = this.abilityManager.getProxy(targetId)?.getOriginWindowId();
        window.shiftAppWindowPointerEvent(sourceOriginWindowId, targetOriginWindowId).then(() => {
          LogUtil.info(TAG, 'shiftWindowEvent success.');
          callback(true);
        }).catch((err: BusinessError) => {
          LogUtil.error(TAG, 'Failed to shiftWindowEvent. Cause: ' + JSON.stringify(err));
          callback(false);
        })
      } catch (err) {
        let message = (err as BusinessError).message;
        LogUtil.error(TAG, `shiftWindowEvent failed.: ${message}`);
        callback(false);
      }
    } else {
      LogUtil.error(TAG, 'shiftWindowEvent fail, sdkApiVersion is less than 15');
      callback(false);
    }
  }

  @LogMethod
  bind(id: string, callback: (nodeContent: NodeContent | undefined) => void) {
    let nodeContent = this.nodeHandleManager.getNodeContent(id);
    if (!nodeContent) {
      LogUtil.warn(TAG, 'bind node handle with node content failed, not find node content for id' + id);
      callback(undefined);
      return;
    }
    callback(nodeContent);
  }

  @LogMethod
  unbind(id: string, callback: (nodeContent: NodeContent | undefined) => void) {
    let nodeContent = this.nodeHandleManager.getNodeContent(id);
    if (!nodeContent) {
      LogUtil.warn(TAG, 'unbind node handle with node content failed, not find node content for id' + id);
      callback(undefined);
      return;
    }
    callback(nodeContent);
  }

  @LogMethod
  shiftWindowTouchEvent(sourceId: number, targetId: number,
    fingerId: number, callback: (result: boolean) => void): void {
    if (deviceInfo.sdkApiVersion >= 20) {
      try {
        let sourceOriginWindowId = this.abilityManager.getProxy(sourceId)?.getOriginWindowId();
        let targetOriginWindowId = this.abilityManager.getProxy(targetId)?.getOriginWindowId();
        window.shiftAppWindowTouchEvent(sourceOriginWindowId, targetOriginWindowId, fingerId).then(() => {
          LogUtil.info(TAG, 'shiftWindowTouchEvent success.');
          callback(true);
        }).catch((err: BusinessError) => {
          LogUtil.error(TAG, 'Failed to shiftWindowTouchEvent. Cause: ' + JSON.stringify(err));
          callback(false);
        })
      } catch (err) {
        let message = (err as BusinessError).message;
        LogUtil.error(TAG, `shiftWindowTouchEvent failed.: ${message}`);
        callback(false);
      }
    } else {
      LogUtil.error(TAG, 'shiftWindowTouchEvent fail, sdkApiVersion is less than 20');
      callback(false);
    }
  }

  @LogMethod
  showHuaweiQuickLogin(
      id: number,
      show: boolean,
      bounds: WindowBound,
      callback: (resultJson: string) => void): void {
    const logPrefix: string = `[QuickLogin][ownerWindowId=${id}]`;
    const makeLoginFailure = (errorCode: string, errorMessage: string): ILoginInfo => ({
      resultSchemaVersion: 1,
      status: false,
      authCode: '',
      unionId: '',
      openId: '',
      idToken: '',
      anonymousPhone: '',
      errorCode: errorCode,
      errorMessage: errorMessage
    });

    LogUtil.info(TAG,
      `${logPrefix} request received, show=${show}, bounds=(${bounds.left},${bounds.top},${bounds.width},${bounds.height}), ` +
      `activeOwner=${this.loginWindowOwnerId === null ? 'none' : this.loginWindowOwnerId}`);

    if (!show) {
      if (this.loginWindowOwnerId === id) {
        this.loginWindowRequestedVisible = false;
        LogUtil.info(TAG, `${logPrefix} temporary hide requested`);
        this.loginWindowReconcile?.();
      }
      return;
    }

    if (this.loginWindow || this.loginWindowOwnerId !== null) {
      if (this.loginWindowOwnerId === id) {
        this.loginWindowRequestedVisible = true;
        this.loginWindowBounds = bounds;
        LogUtil.info(TAG, `${logPrefix} existing request will be shown with updated bounds`);
        this.loginWindowReconcile?.();
      } else {
        LogUtil.warn(TAG, `${logPrefix} rejected because another quick login request is active`);
        callback(JSON.stringify(
          makeLoginFailure('LOGIN_IN_PROGRESS', 'A quick login window is already open')));
      }
      return;
    }

    const activeContext = this.ctxAdapter.getActiveContext() as common.UIAbilityContext;
    if (!activeContext) {
      callback(JSON.stringify(
        makeLoginFailure('CONTEXT_UNAVAILABLE', 'Failed to get active UI context')));
      return;
    }

    const config: window.Configuration = {
      name: 'quick_login',
      windowType: window.WindowType.TYPE_DIALOG,
      ctx: activeContext
    };
    let createCancelled: boolean = false;
    this.loginWindowOwnerId = id;
    this.loginWindowRequestedVisible = true;
    this.loginWindowAccountUeaActive = false;
    this.loginWindowBounds = bounds;
    this.loginWindowCleanup = () => {
      createCancelled = true;
      this.loginWindowOwnerId = null;
      this.loginWindowCleanup = null;
      this.loginWindowReconcile = null;
      this.loginWindowRequestedVisible = false;
      this.loginWindowAccountUeaActive = false;
      this.loginWindowBounds = null;
      callback(JSON.stringify(
        makeLoginFailure('LOGIN_CANCELLED', 'Quick login window was closed')));
    };

    LogUtil.info(TAG, `${logPrefix} creating TYPE_DIALOG login window`);
    // fix(quicklogin-throw v1, 2026-12-26): window.createWindow 可能同步抛 401/801/1300001…；
    // 原实现没 try/catch → 抛错时上面置位的 loginWindowOwnerId 等字段不复位，之后所有快捷登录
    // 永远走 LOGIN_IN_PROGRESS 被拒（直到重启）。包一层 try/catch，异常就复位并回失败。
    try {
    window.createWindow(config, (err: BusinessError, windowClass: window.Window) => {
      if (err.code) {
        LogUtil.error(TAG,
          `${logPrefix} failed to create login window, errorCode=${err.code}, errorMessage=${err.message}`);
        if (!createCancelled) {
          this.loginWindowOwnerId = null;
          this.loginWindowCleanup = null;
          this.loginWindowReconcile = null;
          this.loginWindowRequestedVisible = false;
          this.loginWindowAccountUeaActive = false;
          this.loginWindowBounds = null;
          callback(JSON.stringify(
            makeLoginFailure('CREATE_WINDOW_FAILED', 'Failed to create quick login window')));
        }
        return;
      }
      if (createCancelled) {
        windowClass.destroyWindow();
        return;
      }

      this.loginWindow = windowClass;
      let completed: boolean = false;
      let destroyed: boolean = false;
      let contentLoaded: boolean = false;
      const applyLatestBounds = (): void => {
        const latestBounds = this.loginWindowBounds;
        if (!latestBounds || destroyed) {
          return;
        }
        windowClass.moveWindowTo(latestBounds.left, latestBounds.top, (moveError: BusinessError) => {
          if (moveError.code) {
            LogUtil.error(TAG,
              `${logPrefix} failed to move login window, errorCode=${moveError.code}, errorMessage=${moveError.message}`);
          }
        });
        windowClass.resize(latestBounds.width, latestBounds.height, (resizeError: BusinessError) => {
          if (resizeError.code) {
            LogUtil.error(TAG,
              `${logPrefix} failed to resize login window, errorCode=${resizeError.code}, errorMessage=${resizeError.message}`);
          }
        });
      };
      const reconcileVisibility = (): void => {
        if (!contentLoaded || destroyed || completed) {
          return;
        }
        // Account Kit presents verification UI through this dialog's UI context.
        // Keep both the host window and Login.ets ancestry visible and interactive
        // while UEA is active so verification fields retain their input path.
        const shouldShow = this.loginWindowRequestedVisible || this.loginWindowAccountUeaActive;
        if (shouldShow) {
          windowClass.setWindowTouchable(true);
          windowClass.setWindowFocusable(true);
          applyLatestBounds();
          windowClass.showWindow((showError: BusinessError) => {
            if (showError.code) {
              LogUtil.error(TAG,
                `${logPrefix} failed to show login window, errorCode=${showError.code}, errorMessage=${showError.message}`);
              return;
            }
            LogUtil.info(TAG,
              `${logPrefix} login window available, accountUeaActive=${this.loginWindowAccountUeaActive}`);
            const latestShouldShow =
              this.loginWindowRequestedVisible || this.loginWindowAccountUeaActive;
            if (!destroyed && !completed && !latestShouldShow) {
              reconcileVisibility();
            }
          });
          return;
        }
        windowClass.setWindowTouchable(false);
        windowClass.setWindowFocusable(false);
        windowClass.moveWindowTo(-100000, -100000, (moveError: BusinessError) => {
          if (moveError.code) {
            LogUtil.error(TAG,
              `${logPrefix} failed to suspend login window, errorCode=${moveError.code}, errorMessage=${moveError.message}`);
            return;
          }
          LogUtil.info(TAG,
            `${logPrefix} login window temporarily hidden, requestedVisible=${this.loginWindowRequestedVisible}, ` +
            `accountUeaActive=${this.loginWindowAccountUeaActive}`);
          if (!destroyed && !completed &&
            this.loginWindowRequestedVisible && !this.loginWindowAccountUeaActive) {
            reconcileVisibility();
          }
        });
      };
      this.loginWindowReconcile = reconcileVisibility;

      const destroyLoginWindow = (): void => {
        if (destroyed) {
          return;
        }
        destroyed = true;
        if (this.loginWindow === windowClass) {
          this.loginWindow = null;
          this.loginWindowOwnerId = null;
          this.loginWindowCleanup = null;
          this.loginWindowReconcile = null;
          this.loginWindowRequestedVisible = false;
          this.loginWindowAccountUeaActive = false;
          this.loginWindowBounds = null;
        }
        windowClass.destroyWindow((destroyError: BusinessError) => {
          if (destroyError.code) {
            LogUtil.error(TAG,
              `${logPrefix} failed to destroy login window, errorCode=${destroyError.code}, errorMessage=${destroyError.message}`);
          } else {
            LogUtil.info(TAG, `${logPrefix} login window destroyed`);
          }
        });
      };
      const emitLoginResult = (loginInfo: ILoginInfo): void => {
        let resultJson: string;
        try {
          resultJson = JSON.stringify(loginInfo);
        } catch (serializationError) {
          LogUtil.error(TAG, `${logPrefix} failed to serialize login result`);
          resultJson = JSON.stringify(
            makeLoginFailure('RESULT_SERIALIZATION_FAILED', 'Failed to serialize quick login result'));
        }
        callback(resultJson);
      };
      const finish = (loginInfo: ILoginInfo): void => {
        if (completed) {
          LogUtil.warn(TAG, `${logPrefix} duplicate terminal callback ignored`);
          return;
        }
        completed = true;
        LogUtil.info(TAG,
          `${logPrefix} terminal callback received, status=${loginInfo.status}, errorCode=${loginInfo.errorCode ?? 'none'}, ` +
          `authCodePresent=${loginInfo.authCode.length > 0}, idTokenPresent=${loginInfo.idToken.length > 0}, ` +
          `anonymousPhonePresent=${loginInfo.anonymousPhone.length > 0}`);
        emitLoginResult(loginInfo);
        destroyLoginWindow();
      };
      this.loginWindowCleanup = () => {
        if (!completed) {
          completed = true;
          emitLoginResult(makeLoginFailure('LOGIN_CANCELLED', 'Quick login window was closed'));
        }
        destroyLoginWindow();
      };

      const parameters: Record<string, ILogin> = {
        'login': {
          loginCallbackFunc: finish,
          accountUeaStateCallbackFunc: (active: boolean) => {
            if (completed || destroyed || this.loginWindowOwnerId !== id) {
              return;
            }
            this.loginWindowAccountUeaActive = active;
            LogUtil.info(TAG, `${logPrefix} Account Kit UEA state updated, active=${active}`);
            reconcileVisibility();
          },
          ownerWindowId: id
        }
      };
      const storage = new LocalStorage(parameters);
      windowClass.loadContent('pages/Login', storage, (loadError: BusinessError) => {
        if (loadError.code) {
          LogUtil.error(TAG,
            `${logPrefix} failed to load pages/Login, errorCode=${loadError.code}, errorMessage=${loadError.message}`);
          finish(makeLoginFailure('LOAD_CONTENT_FAILED', 'Failed to load quick login content'));
          return;
        }
        windowClass.setWindowBackgroundColor('#00000000');
        contentLoaded = true;
        reconcileVisibility();
      });
    });
    } catch (eCreateWindow) {
      LogUtil.error(TAG, `${logPrefix} createWindow threw: ` + JSON.stringify(eCreateWindow));
      if (!createCancelled) {
        this.loginWindowOwnerId = null;
        this.loginWindowCleanup = null;
        this.loginWindowReconcile = null;
        this.loginWindowRequestedVisible = false;
        this.loginWindowAccountUeaActive = false;
        this.loginWindowBounds = null;
        callback(JSON.stringify(
          makeLoginFailure('CREATE_WINDOW_FAILED', 'Failed to create quick login window')));
      }
    }
  }

  @LogMethod
  closeHuaweiQuickLogin(id: number): void {
    const logPrefix: string = `[QuickLogin][ownerWindowId=${id}]`;
    if (this.loginWindowOwnerId !== id) {
      LogUtil.warn(TAG,
        `${logPrefix} close ignored; activeOwner=${this.loginWindowOwnerId === null ? 'none' : this.loginWindowOwnerId}`);
      return;
    }
    LogUtil.info(TAG, `${logPrefix} terminal close requested`);
    this.loginWindowCleanup?.();
  }

  @LogMethod
  setWindowIcon(id: number, icon: NotificationAdapterImage): void {
    if (deviceInfo.sdkApiVersion < 22) {
      LogUtil.error(TAG, 'setWindowIcon fail, sdkApiVersion is less than 22');
      return;
    }

    const context = this.abilityManager.getProxy(id)?.getWindowContext() as common.UIAbilityContext;
    if (context === undefined) {
      LogUtil.error(TAG, `getWindowContext() failed, windowId: ${id}`);
      return;
    }
    const options: image.InitializationOptions = {
      editable: false,
      pixelFormat: image.PixelMapFormat.BGRA_8888,
      size: { height: icon.height, width: icon.width }
    };
    image.createPixelMap(icon.buff, options).then((pixelMap) => {
      context.setMissionWindowIcon(pixelMap).catch((err: BusinessError) => {
        LogUtil.error(TAG, `setMissionWindowIcon failed, err: ${JSON.stringify(err)}`);
      });
    }).catch((err: BusinessError) => {
      LogUtil.error(TAG, `createPixelMap failed, err: ${JSON.stringify(err)}`);
    });
  }

  @LogMethod
  setWindowShadow(id: number, hasShadow: boolean): void {
    const windowClass = this.getWindow(id);
    if (windowClass === undefined) {
      LogUtil.info(TAG, `[shadow] Window is not ready; state remains queued, id: ${id}`);
      return;
    }
    this.applyShadow(windowClass, id, hasShadow);
  }
};
