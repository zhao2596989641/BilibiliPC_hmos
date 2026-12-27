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
  @LocalStorageProp('statusBarHeight') statusBarHeight: number = 0;
  // feat(theme-system): 深色开屏第一帧的 ArkUI 底色（由 WebAbility 按系统/应用主题传入，默认白）。
  @LocalStorageProp('initialBackgroundColor') initialBackgroundColor: string = '#FFFFFF';
  // feat(splash-overlay, 2026-12-23): 主窗在网页内容就绪前盖一层与 startWindow 同款的 logo，
  // 消除「startWindow → 黑屏 → 白闪 → 网页大 logo」的割裂；preload 探测 #bili-splash 移除后
  // 通过媒体桥 /probe?event=splashReady 置 AppStorage.bpcSplashReady=true，本层随之隐藏。
  @LocalStorageProp('showSplashOverlay') showSplashOverlay: boolean = false;
  @StorageProp('bpcSplashReady') splashReady: boolean = false;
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
    // fix(back-key v2, 2026-12-27 / r50): 系统返回 → 交给 Electron 做网页历史后退（webContents.goBack）。
    // 不再调 nativeContext.OnBackToLastPage：CPF 的 OhosToplevelWindow::OnBackToLastPage() 走
    // delegate()->OnBackToLastPage() → widget ExecuteCommand(IDC_BACK)，Electron 不处理 → 返回 false →
    // 直接 Minimize()（回桌面）。改走 kSecondInstance 自定义参数 --bpc-back，主进程 app.js 拦截 → 当前
    // 聚焦窗口 webContents 历史后退（canGoBack 才退）。
    try {
      this.nativeContext.ExecuteCommand(CommandType.kSecondInstance, {
        user_data: JSON.stringify({ argv: ['electron', '--bpc-back'], workingDirectory: '' })
      });
    } catch (eBack) {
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
      .padding({
        top: this.getStatusBarHeight(),
      })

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
    }
    .width('100%')
    .height('100%')
  }

  getStatusBarHeight(): number {
    return this.getUIContext().px2vp(this.statusBarHeight);
  }
}
