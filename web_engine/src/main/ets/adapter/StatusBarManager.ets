// Copyright (c) 2024 Huawei Device Co., Ltd. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import { injectable, inject } from 'inversify';
import { image } from '@kit.ImageKit';
import { JSON } from '@kit.ArkTS';
import { statusBarManager } from '@kit.StatusBarExtensionKit';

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
  let whiteTrayIcon: image.PixelMap | undefined = this.convertImagePixelMap(whiteWidth, whiteHeight, whiteIconBuffer);
  let blackTrayIcon: image.PixelMap | undefined;

  if (blackWidth !== undefined && blackHeight !== undefined && blackIconBuffer !== undefined) {
    blackTrayIcon = this.convertImagePixelMap(blackWidth, blackHeight, blackIconBuffer);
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

  private convertImagePixelMap(width: number, height: number, buff: ArrayBuffer): image.PixelMap | undefined {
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
    try {
      return image.createPixelMapSync(buff, opts);
    } catch (error) {
      LogUtil.error(TAG, 'failed convert image pixel map because: ' +  JSON.stringify(error));
      return undefined;
    }
  }
}