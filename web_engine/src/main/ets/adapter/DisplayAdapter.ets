// Copyright (c) 2024 Huawei Device Co., Ltd. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import { inject, injectable } from 'inversify';
import { BusinessError } from '@ohos.base';
import { display } from '@kit.ArkUI';
import { BaseAdapter } from '../common/BaseAdapter';
import LogUtil from '../utils/LogUtil';
import LogMethod from '../common/LogDecorator';
import { ContextAdapter } from './ContextAdapter';
import { common } from '@kit.AbilityKit';
import { WindowBound } from '../interface/CommonInterface';
import { DeviceInfoAdapter } from '../adapter/DeviceInfoAdapter';

// feat(hdr v1, 2026-12-28 / r61): 传给 CPF Chromium（ohos/adapter/screen/screen_adapter.cc ScreenAdapter::ConvertDisplay）的显示对象。
// 原生只读取下列字段（id/name/alive/state/refreshRate/rotation/width/height/densityDPI/orientation/
// densityPixels/scaledDensity/xDPI/yDPI/colorSpaces）；HDR 时把 display.hdrFormats 对应的 HDR 色域补进 colorSpaces。
export interface ChromiumDisplayBase {
  id: number;
  name: string;
  alive: boolean;
  state: number;
  refreshRate: number;
  rotation: number;
  width: number;
  height: number;
  densityDPI: number;
  orientation: number;
  densityPixels: number;
  scaledDensity: number;
  xDPI: number;
  yDPI: number;
  colorSpaces: Array<number>;
}

export interface CompleteDisplay {
  id: number;
  baseDisplay: Object | undefined;
  availArea: display.Rect | undefined;
}

export interface BrightnessInfo {
  currentHeadroom: number;
  maxHeadroom: number;
  sdrNits: number;
}

@injectable()
export class DisplayAdapter extends BaseAdapter {
  private static TAG: string = 'DisplayAdapter';
  private static VIRTUAL_ID: number = 1000;
  private fontSizeScale: number = 1.0;
  private ctxAdapter: ContextAdapter;
  private hasInit: boolean = false;
  private statusBarHeight: number = 0;
  private isAvailableAreaMonitor: boolean = false;
  private deviceInfoAdapter: DeviceInfoAdapter;
  // fix(display-off v1, 2026-12-25): 保存每个 display 的 availableAreaChange 回调（原 off 传的是新建的箭头函数，
  // 引用不同永远摘不掉 → 多屏热插拔累积监听）。
  private availableAreaHandlers: Map<number, (rect: display.Rect) => void> =
    new Map<number, (rect: display.Rect) => void>();
  private static invalidDisplay: CompleteDisplay = {
    id: -1,
    baseDisplay: undefined,
    availArea: undefined,
  };

  // fix(hdr v1, 2026-12-28 / r61): 失败/不支持时回退到 MCP《@ohos.display》BrightnessInfo 文档默认值
  // （currentHeadroom=1.0 / maxHeadroom=1.0 / sdrNits=500.0），不再传 -1 给 CPF（负亮度/负 headroom 会造成 HDR 输出异常）。
  private static invalidBrightnessInfo: BrightnessInfo = {
    currentHeadroom: 1.0,
    maxHeadroom: 1.0,
    sdrNits: 500.0,
  };

  constructor(@inject(ContextAdapter) ctxAdapter: ContextAdapter,
    @inject(DeviceInfoAdapter) deviceInfoAdapter: DeviceInfoAdapter) {
    super();
    this.ctxAdapter = ctxAdapter;
    this.deviceInfoAdapter = deviceInfoAdapter;
  }

  override init() {
    let activeContext = this.ctxAdapter.getActiveContext() as common.UIAbilityContext ||
                        this.ctxAdapter.getActiveContext() as common.UIExtensionContext;
    if (!activeContext) {
      return;
    }
    if (activeContext.config.fontSizeScale !== undefined) {
      this.fontSizeScale = activeContext.config.fontSizeScale;
    }
  }

  @LogMethod
  getPrimaryDisplay(callback: (completeDisplay: CompleteDisplay) => void) { 
    try {
      let displayClass: display.Display = display.getPrimaryDisplaySync();
      displayClass.getAvailableArea().then((availArea) => {
        let completeDisplay: CompleteDisplay = {
          id: displayClass.id,
          baseDisplay: this.buildDisplayForChromium(displayClass),
          availArea: availArea,
        }
        LogUtil.info(DisplayAdapter.TAG,
          'getPrimaryDisplay, displayId: ' + displayClass.id +
          ', AvailArea.width: ' + availArea.width + ', height: '+ availArea.height);
        callback(completeDisplay);
      }).catch((err: BusinessError) => {
        LogUtil.error(DisplayAdapter.TAG, `Failed to get the available area in this display.
          Code: ${err.code}, message: ${err.message}`);
        callback(DisplayAdapter.invalidDisplay);
      })
    } catch (exception) {
      LogUtil.error(DisplayAdapter.TAG,
        'Failed to obtain the default display object. Code: ' + JSON.stringify(exception));
      callback(DisplayAdapter.invalidDisplay);
    }
  }

  @LogMethod
  getBrightnessInfo(displayId: number, callback: (brightnessInfo: BrightnessInfo) => void) {
    try {
      let displayBrightnessInfo = display.getBrightnessInfo(displayId);
      if (!displayBrightnessInfo) {
        // fix(hdr v1, 2026-12-28 / r61): 必须回调，否则 CPF ScreenAdapter::GetDisplayBrightnessInfo 的 promise 永不完成（死等）；
        // 回退文档默认值（headroom 1.0 / sdrNits 500.0）。
        LogUtil.error(DisplayAdapter.TAG, '[hdr] Failed to displayBrightnessInfo, use defaults.');
        callback(DisplayAdapter.invalidBrightnessInfo);
        return;
      }
      let brightnessInfo: BrightnessInfo = {
        currentHeadroom: displayBrightnessInfo.currentHeadroom,
        maxHeadroom: displayBrightnessInfo.maxHeadroom,
        sdrNits: displayBrightnessInfo.sdrNits,
      }
      LogUtil.info(DisplayAdapter.TAG, '[hdr] brightnessInfo displayId=' + displayId +
        ' currentHeadroom=' + brightnessInfo.currentHeadroom + ' maxHeadroom=' + brightnessInfo.maxHeadroom +
        ' sdrNits=' + brightnessInfo.sdrNits);
      callback(brightnessInfo);
    } catch (exception) {
      LogUtil.error(DisplayAdapter.TAG,
        '[hdr] getBrightnessInfo failed, use defaults. Code: ' + JSON.stringify(exception));
      callback(DisplayAdapter.invalidBrightnessInfo);
    }
  }

  // feat(hdr v1, 2026-12-28 / r61): HDR 显示能力桥接。
  // 参考：MCP《@ohos.display》Display.colorSpaces/hdrFormats、《@ohos.graphics.hdrCapability》HDRFormat、
  //       CPF-Chromium v144-openharmony：ui/ozone/platform/ohos/host/ohos_screen.cc（ConvertOhosDisplayColorSpace /
  //       ConvertDisplay：colorSpaces 含 BT2020_PQ(10)→CreateHDR10 / 含 BT2020_HLG(9)→CreateHLG 才设 DisplayColorSpaces HDR 输出
  //       RGBA_1010102 + sdrNits/headroom）与 ohos/adapter/screen/screen_adapter.cc（读 display["colorSpaces"]）。
  // 现状：日志显示平板 display.colorSpaces 只传了 UNKNOWN(0)（Chromium 警告 "unsupported colorspace: 0"）→ CPF 认为屏幕是 SDR，
  //       HDR 视频不会走 HDR 输出；按华为文档以 Display.hdrFormats 判定 HDR 能力（VIDEO_HDR10=2 / VIDEO_HLG=1 / VIDEO_HDR_VIVID=3），
  //       补齐对应色域（BT2020_PQ=10 / BT2020_HLG=9）后交给 Chromium，其余字段原样透传；不直接改原 Display 对象。
  private buildDisplayForChromium(d: display.Display): Object {
    try {
      const raw: Array<number> = [];
      for (let i = 0; i < d.colorSpaces.length; i++) {
        raw.push(d.colorSpaces[i] as number);
      }
      const fmts: Array<number> = [];
      for (let i = 0; i < d.hdrFormats.length; i++) {
        fmts.push(d.hdrFormats[i] as number);
      }
      const derived: Array<number> = [];
      if (fmts.indexOf(2) >= 0) {
        derived.push(10); // VIDEO_HDR10 → BT2020_PQ
      }
      if (fmts.indexOf(1) >= 0 || fmts.indexOf(3) >= 0) {
        derived.push(9); // VIDEO_HLG / VIDEO_HDR_VIVID → BT2020_HLG
      }
      const added: Array<number> = [];
      for (let i = 0; i < derived.length; i++) {
        if (raw.indexOf(derived[i]) < 0 && added.indexOf(derived[i]) < 0) {
          added.push(derived[i]);
        }
      }
      const merged: Array<number> = [];
      for (let i = 0; i < added.length; i++) {
        merged.push(added[i]);
      }
      for (let i = 0; i < raw.length; i++) {
        merged.push(raw[i]);
      }
      this.logHdrDisplayOnce(d.id, raw, fmts, added, merged, added.length > 0);
      if (added.length === 0) {
        return d;
      }
      const clone: ChromiumDisplayBase = {
        id: d.id,
        name: d.name,
        alive: d.alive,
        state: d.state as number,
        refreshRate: d.refreshRate,
        rotation: d.rotation,
        width: d.width,
        height: d.height,
        densityDPI: d.densityDPI,
        orientation: d.orientation as number,
        densityPixels: d.densityPixels,
        scaledDensity: d.scaledDensity,
        xDPI: d.xDPI,
        yDPI: d.yDPI,
        colorSpaces: merged,
      };
      return clone;
    } catch (exception) {
      LogUtil.warn(DisplayAdapter.TAG,
        '[hdr] buildDisplayForChromium failed, use raw display: ' + JSON.stringify(exception));
      return d;
    }
  }

  private static lastHdrDisplayLog: string = '';

  private logHdrDisplayOnce(id: number, raw: Array<number>, fmts: Array<number>, added: Array<number>,
    merged: Array<number>, bridged: boolean): void {
    try {
      const sig: string = id + '|' + raw.join(',') + '|' + fmts.join(',') + '|' + bridged;
      if (sig === DisplayAdapter.lastHdrDisplayLog) {
        return;
      }
      DisplayAdapter.lastHdrDisplayLog = sig;
      LogUtil.info(DisplayAdapter.TAG, '[hdr] display id=' + id + ' rawColorSpaces=[' + raw.join(',') +
        '] hdrFormats=[' + fmts.join(',') + '] added=[' + added.join(',') + '] merged=[' + merged.join(',') +
        '] bridged=' + (bridged ? 1 : 0));
    } catch (eLog) {
    }
  }
 
  @LogMethod
  getALLDisplays(callback: (completeDisplays: Array<CompleteDisplay>,
                            length: number) => void) {
    try {
      display.getAllDisplays((err: BusinessError, baseDisplays: Array<display.Display>) => {
        const errCode: number = err.code;
        if (errCode) {
          LogUtil.error(DisplayAdapter.TAG,
            'Failed to obtain all the display objects. Code: ' + JSON.stringify(err));
          callback([], 0);
          return;
        }
 
        Promise.all(baseDisplays.map(baseDisplay => baseDisplay.getAvailableArea()))
          .then(availAreas => {
            if (this.deviceInfoAdapter.isNormalWindowMode()) {
              let primaryDisplayId = display.getPrimaryDisplaySync().id;
              let primaryIndex = baseDisplays.findIndex(baseDisplay => baseDisplay.id === primaryDisplayId);
              if (primaryIndex !== -1) {
                availAreas[primaryIndex].top += this.statusBarHeight;
                availAreas[primaryIndex].height -= this.statusBarHeight;
              }
            }

            let completeDisplays: Array<CompleteDisplay> = [];
            for (let i = 0; i < baseDisplays.length; i++) {
              let cd: CompleteDisplay = {
                id: baseDisplays[i].id,
                baseDisplay: this.buildDisplayForChromium(baseDisplays[i]),
                availArea: availAreas[i],
              };
              completeDisplays.push(cd);
            }
            for (let i = 0; i < completeDisplays.length; i++) {
              LogUtil.info(DisplayAdapter.TAG,
                'getAllDisplays, displayId: ' + completeDisplays[i].id +
                ', AvailArea.width: ' +completeDisplays[i].availArea?.width +
                ', height:'+ completeDisplays[i].availArea?.height);
            }
            callback(completeDisplays, completeDisplays.length);
          })
          .catch((err: BusinessError) => {
            LogUtil.error(DisplayAdapter.TAG, `Failed to get the available area in all displays.
              Code: ${err.code}, message: ${err.message}`);
            callback([], 0);
          });
      });
    } catch (exception) {
      callback([], 0);
      LogUtil.error(DisplayAdapter.TAG,
        'Failed to obtain all the display object. Code: ' + JSON.stringify(exception));
    }
  }

  @LogMethod
  registerDisplayMonitor() {
    try {
      display.on("add", this.onAddCallback);
      display.on("remove", this.onRemoveCallback);
      display.on("change", this.onChangeCallback);
    } catch (exception) {
      LogUtil.error(DisplayAdapter.TAG, 'Failed to register callback. Code: ' + JSON.stringify(exception));
    }
    this.registerFoldStatusMonitor();
  }

  // App fold posture: only foldable devices have FoldStatus. Seed the initial
  // value (display.on('foldStatusChange') does not fire on register) then
  // forward every change to native. FoldStatus is ETS-only (the native SDK
  // exposes FoldDisplayMode only); getFoldStatus/foldStatusChange are
  // @since 10 / crossplatform @since 20, so guard the whole block.
  private registerFoldStatusMonitor() {
    try {
      if (!display.isFoldable()) {
        return;
      }
      this.nativeContext.OnFoldStatusInit(display.getFoldStatus());
      display.on('foldStatusChange', (status: display.FoldStatus) => {
        LogUtil.info(DisplayAdapter.TAG, '[fold] foldStatusChange: ' + status);
        this.nativeContext.OnFoldStatusChangeCallback(status);
      });
    } catch (exception) {
      LogUtil.error(DisplayAdapter.TAG,
        '[fold] Failed to register foldStatusChange. Code: ' + JSON.stringify(exception));
    }
  }

  private checkVirtualId(displayId: number) : boolean {
    if(displayId >= DisplayAdapter.VIRTUAL_ID){
        return true;
    }
    return false;
  }

  private onAddCallback = (data: number) => {
    try {
      if (this.checkVirtualId(data)) {
        LogUtil.warn(DisplayAdapter.TAG, JSON.stringify(data) + ' is a virtual display in onAddCallback');
        return;
      }
      this.nativeContext.OnDisplayChangeCallback("add", data);

      // After API 20, the available area is monitored via NDK, eliminating the need
      // to register and unregister monitoring as the screens increase or decrease.
      if (this.isAvailableAreaMonitor) {
        let addDisplay = display.getDisplayByIdSync(data);
        const handler: (rect: display.Rect) => void = (rect: display.Rect) => {
          this.onAvailableAreaChangeCallback(rect, addDisplay.id);
        };
        this.availableAreaHandlers.set(data, handler);
        addDisplay.on('availableAreaChange', handler);
      }
    } catch (exception) {
      LogUtil.error(DisplayAdapter.TAG, 'Add event callback fail. Code: ' + JSON.stringify(exception));
    }
  }

  private onRemoveCallback = (data: number) => {
    try {
      if (this.checkVirtualId(data)) {
        LogUtil.warn(DisplayAdapter.TAG, JSON.stringify(data) + ' is a virtual display in onRemoveCallback');
        return;
      }
      this.nativeContext.OnDisplayChangeCallback("remove", data);

      if (this.isAvailableAreaMonitor) {
        let removeDisplay = display.getDisplayByIdSync(data);
        const handler: ((rect: display.Rect) => void) | undefined = this.availableAreaHandlers.get(data);
        if (handler !== undefined) {
          removeDisplay.off('availableAreaChange', handler);
          this.availableAreaHandlers.delete(data);
        } else {
          removeDisplay.off('availableAreaChange');
        }
      }
    } catch (exception) {
      LogUtil.error(DisplayAdapter.TAG, 'remove event callback fail. Code: ' + JSON.stringify(exception));
    }
  }

  private onChangeCallback = (data: number) => {
    try {
      if (this.checkVirtualId(data)) {
        LogUtil.warn(DisplayAdapter.TAG, JSON.stringify(data) + ' is a virtual display in onChangeCallback');
        return;
      }
      this.nativeContext.OnDisplayChangeCallback("change", data);
    } catch (exception) {
      LogUtil.error(DisplayAdapter.TAG, 'Change event callback fail. Code: ' + JSON.stringify(exception));
    }
  }

  @LogMethod
  getFontSizeScale(): number {
    if (!this.hasInit) {
      this.init();
      this.hasInit = true;
    }
    return this.fontSizeScale;
  }

  onSystemFontSizeChange(fontSizeZoom: number = 1.0) {
    this.fontSizeScale = fontSizeZoom;
    this.nativeContext.OnFontSizeChangeCallback(fontSizeZoom);
  }

  @LogMethod
  registerAvailableAreaMonitor() {
    try {
      display.getAllDisplays((err: BusinessError, baseDisplays: Array<display.Display>) => {
        const errCode: number = err.code;
        if (errCode) {
          LogUtil.error(DisplayAdapter.TAG,
            'Failed to obtain all the display objects. Code: ' + JSON.stringify(err));
          return;
        }

        baseDisplays.forEach((baseDisplay) => {
          if (this.checkVirtualId(baseDisplay.id)) {
            return;
          }

          baseDisplay.on('availableAreaChange', (rect: display.Rect) => {
            this.onAvailableAreaChangeCallback(rect, baseDisplay.id);
          });
        });
      });

      // Indicates that the available area are monitored on the ETS side through
      // system interfaces. After API 20, this monitoring will be implemented via
      // NDK.
      this.isAvailableAreaMonitor = true;
    } catch (exception) {
      LogUtil.error(DisplayAdapter.TAG,
        'Failed to register available area change callback of all the display object. Code: ' + JSON.stringify(exception));
    }
  }

  private onAvailableAreaChangeCallback(rect: display.Rect, displayId: number) {
    try {
      let statusBarHeight = 0;
      if (this.deviceInfoAdapter.isNormalWindowMode() && displayId === display.getPrimaryDisplaySync().id) {
        statusBarHeight = this.statusBarHeight;
      }
      
      let availableArea: WindowBound = {
        left: rect.left,
        top: rect.top + statusBarHeight,
        width: rect.width,
        height: rect.height - statusBarHeight
      }
      this.nativeContext.OnAvailableAreaChangeCallback(availableArea, displayId);
    } catch (exception) {
      LogUtil.error(DisplayAdapter.TAG, 'AvailableAreaChange event callback fail. Code: ' + JSON.stringify(exception));
    }
  }

  public setStatusBarHeight(statusBarHeight: number) {
    this.statusBarHeight = statusBarHeight;
  }

  public availableAreaUpdateByStatusBar() {
    try {
      if (!this.isAvailableAreaMonitor) {
        return;
      }
      let displayClass: display.Display = display.getPrimaryDisplaySync();
      displayClass.getAvailableArea().then((availableArea) => {
        this.onAvailableAreaChangeCallback(availableArea, displayClass.id);
      }).catch((err: BusinessError) => {
        LogUtil.error(DisplayAdapter.TAG, `Failed to get the available area in this display. 
          Code: ${err.code}, message: ${err.message}`);
      });
    } catch (exception) {
      LogUtil.error(DisplayAdapter.TAG, 'Failed to update available area by status bar. Code: ' + JSON.stringify(exception));
    }
  }
}
