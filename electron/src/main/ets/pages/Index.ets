// Copyright (c) 2024 Huawei Device Co., Ltd. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import { WebWindow } from 'web_engine';
import CustomChildProcess from '../process/CustomChildProcess';
import { KeyCode } from '@kit.InputKit';
import { uiObserver } from '@kit.ArkUI';
import { NativeContext } from 'web_engine/src/main/ets/interface/CommonInterface';
import JsBindingUtils from 'web_engine/src/main/ets/utils/JsBindingUtils';
import { CommandType, ContextType } from 'web_engine/src/main/ets/common/Constants';
import { common } from '@kit.AbilityKit';
import { AVVolumePanel } from '@kit.AudioKit';
import { BackRequestFile } from 'web_engine/src/main/ets/utils/BackRequestFile';
 

CustomChildProcess.toString();
let storage = LocalStorage.getShared();
@Entry(storage)
@Component
struct Index {
  @LocalStorageLink('xcomponentId') xComponentId: string = '';
  @LocalStorageProp('statusBarHeight') statusBarHeight: number = 0;
  // fix(pad-top v1, 2026-12-28 / r62): 平板普通模式 → 顶部状态栏避让（根容器 Stack 加 padding-top=状态栏高度；
  // Stack 背景铺满整窗（含状态栏区域）→ 不需要单独的状态栏颜色填充算法）；本窗口全屏（视频全屏）时 padding 归 0。
  @LocalStorageProp('bpcFsActive') fsActive: boolean = false;
  @StorageProp('bpcPadNormal') padNormal: number = 0;
  @StorageProp('bpcSafeTopPx') safeTopPx: number = 0;
  // feat(theme-system): 根容器底色（首帧主题色，铺满状态栏区域）。
  @LocalStorageProp('initialBackgroundColor') initialBackgroundColor: string = '#FFFFFF';
  // feat(touch-gestures v1, 2026-12-27 / r54): 系统媒体音量（隐藏系统音量条，网页 HUD 反馈）。
  @StorageProp('bpcTouchVolLevel') touchVolLevel: number = 50;
  @StorageProp('bpcTouchVolReady') touchVolReady: boolean = false;
  @State density: number = 0;
  private nativeContext: NativeContext =
    JsBindingUtils.getNativeContext(ContextType.kMainProcess);
 
  aboutToAppear(): void {
    uiObserver.on('densityUpdate', this.getUIContext(), (info: uiObserver.DensityInfo) => {
      this.density = info.density;
    });
  }
 
  aboutToDisappear(): void {
    uiObserver.off('densityUpdate', this.getUIContext());
  }

  onBackPress(): boolean {
    // fix(back-key v4, 2026-12-27 / r52): 系统返回 → BackRequestFile 写 .bpc-back-req（ability 级 + application 级 4 路径，
    // app.js 轮询应用级 /data/storage/el2/base/{cache,files}/.bpc-back-req）。r51 只写 haps/electron 路径 → 文件桥空转。
    try {
      let ctx: common.UIAbilityContext | undefined = undefined;
      try {
        ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      } catch (eCtx) {
      }
      BackRequestFile.write(ctx);
    } catch (eB) {
    }
    return true;
  }
  
  build() {
    Stack() {
      Row() {
        WebWindow()
      }.onKeyEvent((event?: KeyEvent) => {
        if (event) {
          if (event.type == KeyType.Down && event.keyCode == KeyCode.KEYCODE_ESCAPE) {
            event.stopPropagation();
          }
        }
      })
      .width('100%')
      .height('100%')
      if (this.touchVolReady) {
        AVVolumePanel({
          volumeLevel: this.touchVolLevel,
          volumeParameter: { position: { x: -1, y: -1 } }
        })
          .width(1)
          .height(1)
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
    // fix(pad-top v1, 2026-12-28 / r62): 「元素壳」根容器整体加状态栏高度 padding → 子元素整体下移；
    // 背景色在根容器自身上（padding 区域同样被背景铺满），状态栏区域透出主题底色。
    .backgroundColor(this.initialBackgroundColor)
    .padding({
      top: this.getPadTop(),
    })
  }
  getStatusBarHeight(): number {
    return this.getUIContext().px2vp(this.statusBarHeight);
  }
  // fix(pad-top v1, 2026-12-28 / r62): 仅平板且普通模式（bpcPadNormal=1）做顶部避让；视频全屏（本窗口 FULL_SCREEN）时归 0。
  getPadTop(): number {
    try {
      if (this.padNormal === 1) {
        return this.getUIContext().px2vp(this.fsActive ? 0 : this.safeTopPx);
      }
    } catch (ePad0) {
    }
    return this.getStatusBarHeight();
  }
}
