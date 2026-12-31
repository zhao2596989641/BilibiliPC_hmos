/*
 * Copyright (c) 2023-2025 Huawei Device Co., Ltd.
 * Redistribution and use in source and binary forms, with or without modification,
 * are permitted provided that the following conditions are met:
 *
 * 1. Redistributions of source code must retain the above copyright notice, this list of
 *    conditions and the following disclaimer.
 *
 * 2. Redistributions in binary form must reproduce the above copyright notice, this list
 *    of conditions and the following disclaimer in the documentation and/or other materials
 *    provided with the distribution.
 *
 * 3. Neither the name of the copyright holder nor the names of its contributors may be used
 *    to endorse or promote products derived from this software without specific prior written
 *    permission.
 *
 * THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
 * "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO,
 * THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR
 * PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR
 * CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
 * EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO,
 * PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS;
 * OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY,
 * WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR
 * OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF
 * ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
 */
 
import { WebNodeHandleWindow } from 'web_engine';
import CustomChildProcess from '../process/CustomChildProcess';
import { KeyCode } from '@kit.InputKit';
import { uiObserver } from '@kit.ArkUI';
import { NativeContext } from 'web_engine/src/main/ets/interface/CommonInterface';
import JsBindingUtils from 'web_engine/src/main/ets/utils/JsBindingUtils';
import { CommandType, ContextType } from 'web_engine/src/main/ets/common/Constants';
import { common } from '@kit.AbilityKit';
import { AVVolumePanel } from '@kit.AudioKit';
import { BackRequestFile } from 'web_engine/src/main/ets/utils/BackRequestFile';


interface IStyleData {
  backgroundColor: string,
  opacity: number
};

interface IUpdateStyle {
  registerUpdateStyleFunction: Function,
  removeUpdateStyleFunction: Function
};

CustomChildProcess.toString();
let storage = LocalStorage.getShared();
@Entry(storage)
@Component
struct NodeHandleWindow {
  @LocalStorageLink('updateStyle') updateStyle: IUpdateStyle = {
    registerUpdateStyleFunction: (id: string, initStyle: IStyleData,
      func: (style: IStyleData) => void) => {},
    removeUpdateStyleFunction: (id: string) => {}
  };
  @LocalStorageLink('xcomponentId') xComponentId: string = '';
  // fix(pad-top v4, 2026-12-28 / r65): 平板普通模式顶部避让——根容器 Stack padding-top。
  // r62 曾用同一写法但 `bpcFsActive` 在 storage 创建时被初始化为 (getWindowStatus()===FULL_SCREEN)=true
  //（非自由窗口主窗启动即 FULL_SCREEN=1）→ getPadTop() 恒 0，r62「ArkUI padding 无效」的结论是错的；
  // r65 改用 AppStorage 的 bpcPadNormal / bpcSafeTopPx / bpcPadFs（视频全屏标志），不再读 window status。
  @StorageProp('bpcPadNormal') padNormal: number = 0;
  // feat(status-immersive v1, r83): 状态栏沉浸（1=隐藏状态栏并取消顶部避让）
  @StorageProp('bpcStatusImmersive') statusImmersive: number = 0;
  @StorageProp('bpcSafeTopPx') safeTopPx: number = 0;
  @LocalStorageProp('bpcPadFs') padFs: number = 0;
  // feat(theme-system): 深色开屏第一帧的 ArkUI 底色（由 WebAbility 按系统/应用主题传入，默认白）。
  @LocalStorageProp('initialBackgroundColor') initialBackgroundColor: string = '#FFFFFF';
  // feat(splash-overlay, 2026-12-23): 主窗在网页内容就绪前盖一层与 startWindow 同款的 logo，
  // 消除「startWindow → 黑屏 → 白闪 → 网页大 logo」的割裂；preload 探测 #bili-splash 移除后
  // 通过媒体桥 /probe?event=splashReady 置 AppStorage.bpcSplashReady=true，本层随之隐藏。
  @LocalStorageProp('showSplashOverlay') showSplashOverlay: boolean = false;
  @StorageProp('bpcSplashReady') splashReady: boolean = false;
  // feat(touch-gestures v1, 2026-12-27 / r54): 系统媒体音量（AVVolumePanel）；position=-1,-1 隐藏系统面板，
  // 视觉反馈由网页 HUD 提供；MediaSessionAdapter 收到 preload /touch?type=volume 时更新该 AppStorage。
  @StorageProp('bpcTouchVolLevel') touchVolLevel: number = 50;
  @StorageProp('bpcTouchVolReady') touchVolReady: boolean = false;
  @State private splashFallbackDone: boolean = false;
  private splashFallbackTimer: number = -1;
  @State density: number = 0;
  private nativeContext: NativeContext =
    JsBindingUtils.getNativeContext(ContextType.kMainProcess);
  private initStyle: IStyleData = {
    backgroundColor: 'ffffffff',
    opacity: 1
  };

  @State private backgroundColor_: string = `#${this.initStyle.backgroundColor}`;
  @State private opacity_: number = this.initStyle.opacity;

  aboutToAppear(): void {
    // feat(theme-system): 先按启动主题铺底色，避免深色系统下页面默认白闪；Electron 之后
    // 通过 setBackgroundColor 推来的样式仍会覆盖这里（最终以应用主题/网页内容为准）。
    try {
      const bootBg = (this.initialBackgroundColor || '#FFFFFF').replace('#', '');
      if (bootBg.length === 6 || bootBg.length === 8) {
        this.initStyle = { backgroundColor: bootBg, opacity: 1 };
        this.backgroundColor_ = `#${bootBg}`;
      }
    } catch (eBoot) {
    }
    // feat(splash-overlay): 30s 兜底——probe 失败时也要把 overlay 撤掉，不能永久挡住页面。
    if (this.showSplashOverlay) {
      this.splashFallbackTimer = setTimeout(() => {
        this.splashFallbackDone = true;
      }, 30000);
    }
    this.updateStyle.registerUpdateStyleFunction(
      this.xComponentId, this.initStyle, (style: IStyleData) => {
        this.backgroundColor_ = `#${style.backgroundColor}`;
        this.opacity_ = style.opacity;
      });
    uiObserver.on('densityUpdate', this.getUIContext(), (info: uiObserver.DensityInfo) => {
      this.density = info.density;
    });
  }

  aboutToDisappear(): void {
    if (this.splashFallbackTimer >= 0) {
      clearTimeout(this.splashFallbackTimer);
      this.splashFallbackTimer = -1;
    }
    this.updateStyle.removeUpdateStyleFunction(this.xComponentId);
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
        WebNodeHandleWindow()
      }.onKeyEvent((event?: KeyEvent) => {
        if (event) {
          if (event.type == KeyType.Down && event.keyCode == KeyCode.KEYCODE_ESCAPE) {
            event.stopPropagation();
          }
        }
      })
      .backgroundColor(this.backgroundColor_)
      .opacity(this.opacity_)
      .width('100%')
      .height('100%')

      if (this.showSplashOverlay && !this.splashReady && !this.splashFallbackDone) {
        Column() {
          Image($r('app.media.bilibili'))
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.ScaleDown)
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.initialBackgroundColor)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .hitTestBehavior(HitTestMode.None)
        .zIndex(10)
      }
      // feat(touch-gestures v1, 2026-12-27 / r54): 常驻系统音量面板（隐藏系统 UI，仅借 volumeLevel 调系统媒体音量）。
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
    // fix(pad-top v1, 2026-12-28 / r62): 根容器背景铺满整窗（状态栏区域透出主题底色）。
    // fix(pad-top v4, 2026-12-28 / r65): r62 的 padding 因 bpcFsActive 误真恒 0（从未生效过，结论被推翻）；
    // 现与 r64 的原生内容矩形（Chromium 内容 2800×1758）配合：根容器 padding-top=82px → Row/ContentSlot 的
    // XComponent 节点被 ArkUI 布局到 y=82（高 1758）→ Chromium 内容落到 82..1840；视频全屏 padFs=1 → padding 0。
    .backgroundColor(this.backgroundColor_)
    .padding({ top: this.getPadTop() })
  }

  // fix(pad-top v4, 2026-12-28 / r65): 平板普通模式（bpcPadNormal=1）→ 状态栏高度；视频全屏（bpcPadFs=1）→ 0；
  // 其余形态（2in1 / 自由多窗 / 电脑模式）→ 0。
  // fix(pad-r69 v1, 2026-12-29): r68 切自由多窗时 bpcPadNormal 已同步为 0，但这里回退到 LocalStorage
  // statusBarHeight（启动时写入的 82，切换模式后从不更新）→ 根 padding 仍是 82px，自由多窗顶部留出系统
  // 状态栏空白。非平板普通模式一律不再加顶部 padding（原生内容矩形由 WebAbility.applyPadWindowRect 处理）。
  getPadTop(): number {
    try {
      if (this.padNormal === 1) {
        if (this.padFs === 1 || this.statusImmersive === 1) {
          return 0;
        }
        return this.getUIContext().px2vp(this.safeTopPx);
      }
    } catch (ePad0) {
    }
    return 0;
  }
}
