// Copyright (c) 2024 Huawei Device Co., Ltd. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import { injectable, inject } from 'inversify';
import { image } from '@kit.ImageKit';
import { JSON } from '@kit.ArkTS';
import { statusBarManager } from '@kit.StatusBarExtensionKit';
import common from '@ohos.app.ability.common';
import display from '@ohos.display';

import { BaseAdapter } from '../common/BaseAdapter';
import LogUtil from '../utils/LogUtil';
import LogMethod from '../common/LogDecorator';
import emitter from '@ohos.events.emitter';
import { ContextAdapter } from './ContextAdapter';
import { deviceInfo } from '@kit.BasicServicesKit';

const TAG: string = 'statusBar';
const TRAY_IMAGE_EDITABLE: boolean = false;
const TRAY_IMAGE_PIXEL_FORMAT: number = 4;
const MENU_TYPE_SEPARATOR: number = 3;
// feat(tray-state): 托盘菜单里随「播放窗/直播窗开关」出现/消失的三项，按 label 前缀识别
const MENU_LABEL_PLAY: string = '播放';
const MENU_LABEL_MINI: string = '小窗';
const MENU_LABEL_MUTE: string = '静音';
const MENU_LABEL_UNMUTE: string = '取消静音';

interface MenuItem {
  title?: string,
  subTitle?: string,
  menuAction?: statusBarManager.StatusBarMenuAction,
  subMenu?: MenuItem[]
};

interface MenuRawData {
  acceleratorWorksWhenHidden?: boolean,
  checked?: boolean,
  commandId?: number,
  enabled?: boolean,
  label?: string,
  registerAccelerator?: boolean,
  role?: string,
  sublabel?: string,
  submenu?: MenuRawData[],
  toolTip?: string,
  type?: number,
  visible?: boolean
}

@injectable()
export class StatusBarManagerAdapter extends BaseAdapter {
  private TITLE: string = '';
  private isCreated: boolean = false;
  private quickOperationHeight: number = 100;
  private leftClickCallback: Function | undefined;
  private rightMenuCallback: Function | undefined;
  // fix(tray-menu-dedupe v1, 2026-12-24): 同样菜单不重复下发；移除后清空签名。
  private lastMenuSig: string = '';
  // feat(tray-hd, 2026-12-24): 托盘图标改用应用自带的高清 PNG（96×96，来自旧壳
  // resources/base/media/tray_white.png / tray_black.png）——客户端 WinTemplate.png 只有 16px，
  // 系统按 24vp 显示发糊；且鸿蒙规范状态栏图标应为黑白单色。加载一次后缓存。
  private trayIconWhite: image.PixelMap | undefined = undefined;
  private trayIconBlack: image.PixelMap | undefined = undefined;
  // feat(tray-state): 保留客户端最近一次给的菜单原文 + 最近一次「有没有播放窗/直播窗」结论
  private lastMenuRaw: MenuRawData[] | undefined = undefined;
  private lastHasPlayer: boolean | undefined = undefined;
  private ctxAdapter: ContextAdapter;

  constructor(
    @inject(ContextAdapter) ctxAdapter: ContextAdapter
  ) {
    super();
    this.ctxAdapter = ctxAdapter;
  }

@LogMethod
async SetImage(
  whiteWidth: number,
  whiteHeight: number,
  whiteIconBuffer: ArrayBuffer,
  onCompleted: (ret: boolean) => void,
  callback: () => void,
  blackWidth?: number,
  blackHeight?: number,
  blackIconBuffer?: ArrayBuffer
) {
  // feat(tray-hd): 首选应用自带的高清单色图标（96×96 资源，按密度缩到 ≤24vp，加载一次后缓存）
  let whiteTrayIcon: image.PixelMap | undefined = this.trayIconWhite;
  let blackTrayIcon: image.PixelMap | undefined = this.trayIconBlack;
  if (whiteTrayIcon === undefined || blackTrayIcon === undefined) {
    const ctx: common.Context | undefined = this.ctxAdapter.getActiveContext();
    if (ctx !== undefined) {
      if (whiteTrayIcon === undefined) {
        whiteTrayIcon = await this.loadTrayIcon(ctx, $r('app.media.tray_white').id, 'tray_white');
        this.trayIconWhite = whiteTrayIcon;
      }
      if (blackTrayIcon === undefined) {
        blackTrayIcon = await this.loadTrayIcon(ctx, $r('app.media.tray_black').id, 'tray_black');
        this.trayIconBlack = blackTrayIcon;
      }
    }
  }
  // 兜底：资源没加载出来 → 用客户端 buffer 的 alpha 现刷黑白（只有 16/32px，会糊但不至于没图标）
  if (whiteTrayIcon === undefined || blackTrayIcon === undefined) {
    whiteTrayIcon = this.convertImagePixelMap(whiteWidth, whiteHeight, this.monoBuffer(whiteIconBuffer, 255), true);
    blackTrayIcon = this.convertImagePixelMap(whiteWidth, whiteHeight, this.monoBuffer(whiteIconBuffer, 0), true);
    if (whiteTrayIcon === undefined || blackTrayIcon === undefined) {
      whiteTrayIcon = this.convertImagePixelMap(whiteWidth, whiteHeight, whiteIconBuffer);
      blackTrayIcon = whiteTrayIcon;
      LogUtil.warn(TAG, 'tray hd icon unavailable, fallback to original color icon');
    } else {
      LogUtil.warn(TAG, 'tray hd icon unavailable, fallback to mono from client buffer');
    }
  } else {
    LogUtil.info(TAG, 'tray hd icon ready (scaled to <=24vp white+black)');
  }
  if (blackWidth !== undefined && blackHeight !== undefined && blackIconBuffer !== undefined) {
    LogUtil.info(TAG, 'client provided black icon, ignored (hd resource wins)');
  }

  if (!this.isCreated) {
    try {
      statusBarManager.addToStatusBar(this.ctxAdapter.getActiveContext(), {
        icons: {
          white: whiteTrayIcon,
          black: blackTrayIcon ?? whiteTrayIcon
        },
        quickOperation: {
          title: this.TITLE,
          height: this.quickOperationHeight,
          moduleName: "electron",
          abilityName: "",
        },
        statusBarGroupMenu: [],
      }, () => {
        this.leftClickCallback = callback;
        statusBarManager.on('statusBarIconClick', () => {
          this.leftClickCallback?.();
        });
        let rightMenuClickCallback = (eventData: emitter.EventData) => {
          LogUtil.info(TAG, `rightMenuClickCallback is called. menuCode: ${eventData?.data?.menuCode}`);
          this.rightMenuCallback?.(Number(eventData?.data?.menuCode));
        }
        statusBarManager.on('rightMenuClick', rightMenuClickCallback);
        this.isCreated = true;
        onCompleted && onCompleted(true);
      });
    } catch (err) {
      LogUtil.error(TAG, `addToStatusBar failed. err: ${JSON.stringify(err)}`);
      onCompleted && onCompleted(false);
    }
  } else {
    try {
      statusBarManager.updateStatusBarIcon(this.ctxAdapter.getActiveContext(), {
        white: whiteTrayIcon,
        black: blackTrayIcon ?? whiteTrayIcon
      }, () => {
        onCompleted && onCompleted(true);
      });
    } catch(err) {
      LogUtil.error(TAG, `updateStatusBarIcon failed. err: ${JSON.stringify(err)}`);
      onCompleted && onCompleted(false);
    }
  }
}

  @LogMethod
  SetToolTips(tooltips: string) {
    try {
      if (deviceInfo.sdkApiVersion >= 22) {
        statusBarManager.updateStatusBarHoverTips(this.ctxAdapter.getActiveContext(), tooltips);
      }
    } catch (error) {
      LogUtil.error(TAG, `updateStatusBarHoverTips failed. error code: ${error.code}, error message: ${error.message}`);
    }
  }

  @LogMethod
  SetContextMenu(menu_model: string, onCompleted: (ret: boolean) => void, callback: (id: Number) => void) {
    LogUtil.debug(TAG, `JS SetContextMenu:: ${menu_model}`);
    try {
      let menu_json: MenuRawData[] = JSON.parse(menu_model) as MenuRawData[];
      this.lastMenuRaw = menu_json;
      // fix(tray-state v3, 2026-12-25): 启动时 Electron 先下发全量菜单（含播放三项），
      // 此时还没有任何 /share/page 上报、lastHasPlayer 为 undefined——原来直接按全量渲染，
      // 主页加载出来之前托盘右键里一直挂着「播放/暂停」「小窗」「静音」三项。
      // 默认按「没有播放窗/直播窗」渲染（enabled=false 会被 buildGroupMenus 跳过），
      // 等真实页面状态上报（updateMenuForPlayerState）再显示；updateMenuForPlayerState
      // 先于菜单到达时也会记下状态（见该函数）由这里应用。
      if (this.lastHasPlayer === undefined) {
        this.lastHasPlayer = false;
      }
      for (let mi = 0; mi < menu_json.length; mi++) {
        const rawItem: MenuRawData = menu_json[mi];
        if (rawItem.type !== MENU_TYPE_SEPARATOR && StatusBarManagerAdapter.isPlayerMenuLabel(rawItem.label)) {
          rawItem.enabled = this.lastHasPlayer;
        }
      }
      const groups: statusBarManager.StatusBarGroupMenu[] = this.buildGroupMenus(menu_json);
      if (groups.length === 0) {
        LogUtil.warn(TAG, 'menu is empty after grouping, skip update');
        onCompleted && onCompleted(false);
        return;
      }
      const sig: string = this.menuSignature(groups);
      if (sig === this.lastMenuSig) {
        LogUtil.debug(TAG, 'menu unchanged, skip updateStatusBarMenu');
        this.rightMenuCallback = callback;
        onCompleted && onCompleted(true);
        return;
      }
      try {
        LogUtil.info(TAG, `updateStatusBarMenu: ${groups.length} group(s), sizes=` +
          groups.map((g: statusBarManager.StatusBarGroupMenu) => String(g.length)).join('/'));
        statusBarManager.updateStatusBarMenu(this.ctxAdapter.getActiveContext(), groups, () => {onCompleted && onCompleted(true)});
        this.lastMenuSig = sig;
      } catch (err){
        LogUtil.info(TAG, `updateStatusBarMenu failed. err: ${JSON.stringify(err)}`);
        onCompleted && onCompleted(false);
      }
      this.rightMenuCallback = callback;
    } catch (err) {
      LogUtil.error(TAG, 'SetContextMenu Error: ' + err);
      onCompleted && onCompleted(false);
    }
  }

  @LogMethod
  async RemoveFromStatusBar(onCompleted: (ret: boolean) => void) {
    try {
      try {
        statusBarManager.removeFromStatusBar(this.ctxAdapter.getActiveContext(), () => {
          this.isCreated = false;
          onCompleted && onCompleted(true);
        });
      } catch (err) {
        LogUtil.info(TAG, `removeFromStatusBar failed. err: ${JSON.stringify(err)}`);
        onCompleted && onCompleted(false);
      }
    } catch (err) {
      LogUtil.error(TAG, 'RemoveFromStatusBar Error: ' + err);
      onCompleted && onCompleted(false);
    } finally {
      statusBarManager.off('statusBarIconClick');
      statusBarManager.off('rightMenuClick');
      // fix(tray-menu-dedupe v1): 移除后系统菜单已清空，签名必须失效，否则下次会误跳过
      this.lastMenuSig = '';
    }
  }

  // fix(tray-group, 2026-12-24): 按 Electron 的 separator 切分成多个分组（系统组间画细横线）。
  // 原实现把 separator 也转成菜单项（title=undefined）→ 系统渲染成空白行；enabled=false 也未过滤。
  private buildGroupMenus(jsonData: MenuRawData[]): statusBarManager.StatusBarGroupMenu[] {
    const groups: statusBarManager.StatusBarGroupMenu[] = [];
    let cur: statusBarManager.StatusBarMenuItem[] = [];
    for (let i = 0; i < jsonData.length; i++) {
      const raw: MenuRawData = jsonData[i];
      if (raw.type === MENU_TYPE_SEPARATOR) {
        if (cur.length > 0) {
          groups.push(this.processData(cur) as statusBarManager.StatusBarMenuItem[]);
          cur = [];
        }
        continue;
      }
      // 鸿蒙 StatusBarMenuItem 没有 disabled 字段，只能跳过不可用项
      if (raw.enabled === false || raw.visible === false) {
        continue;
      }
      cur.push(this.transformMenuItem(raw) as statusBarManager.StatusBarMenuItem);
    }
    if (cur.length > 0) {
      groups.push(this.processData(cur) as statusBarManager.StatusBarMenuItem[]);
    }
    return groups;
  }

  private menuSignature(groups: statusBarManager.StatusBarGroupMenu[]): string {
    try {
      return JSON.stringify(groups.map((g: statusBarManager.StatusBarGroupMenu) =>
        g.map((it: statusBarManager.StatusBarMenuItem) => [it.title, it.subMenu === undefined ? 0 : it.subMenu.length])));
    } catch (e) {
      return '';
    }
  }

  private recurse(items: MenuItem[] | undefined, isTopLevel: boolean = true): undefined | MenuItem[] {
    if (items === undefined) {
      return items;
    }
    items.map((item: MenuItem) => {
      if (!isTopLevel) {
        item.subTitle = item.title;
        item.title = undefined;
      }
      this.recurse(item.subMenu, false);
    });
    return items;
  }

  private processData(rawData: statusBarManager.StatusBarMenuItem[]): MenuItem[] {
    let modifiedData: MenuItem[] = JSON.parse(JSON.stringify(rawData)) as MenuItem[];
    return this.recurse(modifiedData) as MenuItem[];
  }

  private transformMenuItem(jsonItem: MenuRawData): statusBarManager.StatusBarMenuItem | statusBarManager.StatusBarSubMenuItem {
    const menuAction: statusBarManager.StatusBarMenuAction = {
      abilityName: 'StatusBarEntryAbility',
      // fix(tray-module v1, 2026-12-24): 本工程没有 entry 模块；StatusBarEntryAbility 属于 electron 模块。
      moduleName: 'electron',
      notifyOnly: true,
      menuCode: jsonItem.commandId?.toString()
    };

    const menuItem: statusBarManager.StatusBarMenuItem = {
      title: jsonItem.label as string,
      menuAction: menuAction
    };

    if (jsonItem.submenu && jsonItem.submenu.length > 0) {
      menuItem.subMenu = jsonItem.submenu.map((subItem) => this.transformMenuItem(subItem) as statusBarManager.StatusBarSubMenuItem);
    }

    return menuItem;
  }

  private transformJsonToMenus(jsonData: MenuRawData[]): statusBarManager.StatusBarMenuItem[] {
    return jsonData.map(item => this.transformMenuItem(item) as statusBarManager.StatusBarMenuItem);
  }

  // feat(tray-state): 按「当前有没有播放窗/直播窗」重建托盘菜单。
  // 鸿蒙 StatusBarMenuItem 没有 disabled 字段，只能不可用时整项移除、可用时再放回来。
  // 识别播放相关项靠 label 前缀（这几项是我们在 app.js 里写的，文案可控）。
  updateMenuForPlayerState(hasPlayer: boolean): void {
    if (this.lastMenuRaw === undefined || this.lastMenuRaw.length === 0) {
      // fix(tray-state v3): 菜单还没到（启动竞态）→ 先记下状态，SetContextMenu 到达时按它渲染
      this.lastHasPlayer = hasPlayer;
      return;
    }
    if (this.lastHasPlayer === hasPlayer) {
      return;
    }
    this.lastHasPlayer = hasPlayer;
    const patched: MenuRawData[] = [];
    for (let i = 0; i < this.lastMenuRaw.length; i++) {
      const raw: MenuRawData = this.lastMenuRaw[i];
      if (raw.type !== MENU_TYPE_SEPARATOR && StatusBarManagerAdapter.isPlayerMenuLabel(raw.label)) {
        raw.enabled = hasPlayer;
      }
      patched.push(raw);
    }
    const groups: statusBarManager.StatusBarGroupMenu[] = this.buildGroupMenus(patched);
    if (groups.length === 0) {
      return;
    }
    const sig: string = this.menuSignature(groups);
    if (sig === this.lastMenuSig) {
      return;
    }
    try {
      statusBarManager.updateStatusBarMenu(this.ctxAdapter.getActiveContext(), groups, () => {});
      this.lastMenuSig = sig;
      LogUtil.info(TAG, 'menu refreshed for player state: hasPlayer=' + hasPlayer +
        ', groups=' + groups.length);
    } catch (err) {
      LogUtil.warn(TAG, 'refresh menu failed: ' + JSON.stringify(err));
    }
  }

  private static isPlayerMenuLabel(label: string | undefined): boolean {
    if (label === undefined || label === null || label.length === 0) {
      return false;
    }
    return label.indexOf(MENU_LABEL_PLAY) === 0 ||
      label.indexOf(MENU_LABEL_MINI) === 0 ||
      label.indexOf(MENU_LABEL_MUTE) === 0 ||
      label.indexOf(MENU_LABEL_UNMUTE) === 0;
  }

  // feat(tray-mono): 系统状态栏（托盘）图标要求**单色**——同一形状出黑白两套，系统按深浅色主题挑。
  // 客户端只给一张 16/32px 彩色 PNG（WinTemplate.png 粉+白），系统不会自动染色。
  // 这里只取 alpha 当形状遮罩，把 RGB 一律刷成白/黑（像素格式 BGRA_8888：前 3 字节 BGR，第 4 字节 alpha）。
  private monoBuffer(src: ArrayBuffer, tone: number): ArrayBuffer {
    const from: Uint8Array = new Uint8Array(src);
    const dst: Uint8Array = new Uint8Array(from.length);
    dst.set(from);
    for (let i = 0; i + 3 < dst.length; i += 4) {
      dst[i] = tone;
      dst[i + 1] = tone;
      dst[i + 2] = tone;
    }
    return dst.buffer as ArrayBuffer;
  }

  // feat(tray-hd): statusBarManager 的 white/black 只接受 ≤24vp 图标；24vp 对应像素随屏幕密度变化
  // （1.8 → 43.2px），不能写死；解码时用 desiredSize 降采样 + sourceDensity 标注，避免
  // 「The size of the pixelmap exceeds the limit」。
  private trayDensity(): number {
    let density: number = 1.8;
    try {
      const d: display.Display = display.getDefaultDisplaySync();
      if (d !== undefined && d.densityPixels !== undefined && d.densityPixels > 0) {
        density = d.densityPixels;
      }
    } catch (e) {
      LogUtil.warn(TAG, `tray icon get density failed, fallback 1.8: ${JSON.stringify(e)}`);
    }
    return density;
  }

  private trayIconTargetPx(): number {
    const density: number = this.trayDensity();
    // 24vp 换算成 px；硬上限 48px（防 density 异常放大图标）
    const px: number = Math.floor(24 * density) - 1;
    return Math.min(48, Math.max(16, px));
  }

  // 从模块资源里取 PNG → 按目标尺寸解码成 PixelMap（只加载一次，之后复用）
  private async loadTrayIcon(ctx: common.Context, resId: number,
    tag: string): Promise<image.PixelMap | undefined> {
    let src: image.ImageSource | undefined = undefined;
    try {
      const bytes: Uint8Array = await ctx.resourceManager.getMediaContent(resId);
      if (bytes === undefined || bytes.length === 0) {
        LogUtil.warn(TAG, `tray icon empty: ${tag}`);
        return undefined;
      }
      const ab: ArrayBuffer =
        bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
      const density: number = this.trayDensity();
      src = image.createImageSource(ab, { sourceDensity: Math.round(160 * density) });
      const target: number = this.trayIconTargetPx();
      const dec: image.DecodingOptions = {
        desiredSize: { width: target, height: target },
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      };
      const pm: image.PixelMap = await src.createPixelMap(dec);
      const info: image.ImageInfo = pm.getImageInfoSync();
      if (info.size.width > target || info.size.height > target) {
        const ratio: number = target / Math.max(info.size.width, info.size.height);
        try {
          await pm.scale(ratio, ratio);
        } catch (eScale) {
          LogUtil.warn(TAG, `tray icon scale fallback failed (${tag}): ${JSON.stringify(eScale)}`);
        }
        const scaled: image.ImageInfo = pm.getImageInfoSync();
        LogUtil.warn(TAG, `tray icon oversize after decode: ${tag} ${info.size.width}x${info.size.height} ` +
          `-> ${scaled.size.width}x${scaled.size.height} (target ${target}px)`);
      } else {
        LogUtil.info(TAG, `tray icon decoded: ${tag} ${info.size.width}x${info.size.height} ` +
          `(target ${target}px, 24vp)`);
      }
      return pm;
    } catch (e) {
      LogUtil.warn(TAG, `tray icon load failed (${tag}): ${JSON.stringify(e)}`);
      return undefined;
    } finally {
      if (src !== undefined) {
        try {
          await src.release();
        } catch (eS) {
        }
      }
    }
  }

  private convertImagePixelMap(width: number, height: number, buff: ArrayBuffer,
    unpremul: boolean = false): image.PixelMap | undefined {
    if (width === 0 || height === 0) {
      LogUtil.warn(TAG, 'image is empty, no conversion required');
      return undefined;
    }
    let opts: image.InitializationOptions = {
      editable: TRAY_IMAGE_EDITABLE,
      pixelFormat: TRAY_IMAGE_PIXEL_FORMAT,
      size: {
        height: height,
        width: width
      }
    }
    if (unpremul) {
      // feat(tray-mono): 单色图是自己刷的直通色（RGB 不预乘 alpha），显式声明 UNPREMUL，否则半透明边缘发灰
      opts.alphaType = image.AlphaType.UNPREMUL;
    }
    try {
      return image.createPixelMapSync(buff, opts);
    } catch (error) {
      LogUtil.error(TAG, 'failed convert image pixel map because: ' +  JSON.stringify(error));
      return undefined;
    }
  }
}