// Copyright (c) 2024 Huawei Device Co., Ltd. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import common from '@ohos.app.ability.common';
import { inject, injectable } from 'inversify';
import Base from '@ohos.base';
import commonEventManager from '@ohos.commonEventManager';
import image from '@ohos.multimedia.image';
import notificationManager from '@ohos.notificationManager';
import wantAgent, { WantAgent } from '@ohos.app.ability.wantAgent';
import { BaseAdapter } from '../common/BaseAdapter';
import LogUtil from '../utils/LogUtil';
import LogMethod from '../common/LogDecorator';
import { NotificationAdapterRequest, NotificationAdapterImage, NotificationAdapterButton } from '../interface/CommonInterface'
import { ContextAdapter } from './ContextAdapter';
import { deviceInfo } from '@kit.BasicServicesKit';

const TAG: string = 'Notification';
const GROUP_NAME: string = 'chromeJSNotificationGroup';
const NOTIFICATION_IMAGE_EDITABLE: boolean = false;
const NOTIFICATION_IMAGE_PIXEL_FORMAT: number = 4;
const ICON_MAX_SIZE: number = 30720;
const HUNDRED: number = 100;
const CLICK_WANT_AGENT_REQUEST_CODE: number = 100;
const CLICK_EVENT: string = 'chrome.notification.click';
const CLOSE_EVENT: string = 'chrome.notification.close';
const BUTTON_CLICK_EVENT: string = 'chrome.notification.button.click';

@injectable()
export class NotificationAdapter extends BaseAdapter {
  private customEventSubscriber: commonEventManager.CommonEventSubscriber | undefined = undefined;
  private ctxAdapter: ContextAdapter;

  constructor(@inject(ContextAdapter) ctxAdapter: ContextAdapter) {
    super();
    this.ctxAdapter = ctxAdapter;
    this.init();
  }

  override init() {
    this.createSubscriber();
  }

  override unInit() {
    this.removeSubscriber();
  }

  @LogMethod
  async sendNotification(request: NotificationAdapterRequest) {
    this.checkNotificationAuthorization(async (grant) => {
      if (grant) {
        let notificationRequest = await this.createNotificationRequest(request);
        notificationManager.publish(notificationRequest)
          .then(() => {
            LogUtil.info(TAG, `notification pushed id=${request.notificationId} slot=${notificationRequest.notificationSlotType} title=${request.title}`);
          })
          .catch((error: Base.BusinessError) => {
            LogUtil.error(TAG, `notification push failed :${JSON.stringify(error.message)}`);
          });
      }
    })
  }

  @LogMethod
  async closeNotification(notificationId: number) {
    notificationManager.cancel(notificationId);
  }

  @LogMethod
  getAllNotification(callback: Function) {
    notificationManager.getActiveNotifications()
      .then((data: Array<notificationManager.NotificationRequest>) => {
        let notificationIds: Array<number> = new Array<number>();
        for (let i = 0; i < data.length; i++) {
          if (data[i].id !== undefined) {
            let notificationId: number = data[i].id as number;
            notificationIds.push(notificationId);
          }
        }
        callback(notificationIds);
      }).catch((err: Base.BusinessError) => {
      LogUtil.error(TAG, `getActiveNotificationCount fail: ${JSON.stringify(err)}`);
      callback(new Array<number>());
    });
  }

  // fix(r79, 2026-12-30): CPF 原生通知绑定补全 —— libadapter.so 会调用 NotificationAdapter.CheckNotificationEnabled /
  // NotificationAdapter.RequestNotificationPermission，但官方模板 NotificationAdapterBind.ets 未绑定，
  // 导致 Electron Notification.isSupported() 拿不到结果（B站 NotificationService 直接跳过，一条系统通知都不发）。
  // CheckNotificationEnabled 固定返回 true：「是否支持/可以发」由 sendNotification 内的授权流程决定，
  // 否则首次未授权时 isSupported()=false 会先短路，永远走不到 requestEnableNotification。
  @LogMethod
  checkNotificationEnabled(): boolean {
    try {
      const enabled = notificationManager.isNotificationEnabledSync();
      LogUtil.info(TAG, `checkNotificationEnabled enabled=${enabled}`);
      if (!enabled) {
        this.requestNotificationPermission();
      }
      return true;
    } catch (e) {
      LogUtil.warn(TAG, `isNotificationEnabledSync failed: ${JSON.stringify(e)}`);
      return true;
    }
  }

  @LogMethod
  requestNotificationPermission(): void {
    try {
      notificationManager.isNotificationEnabled().then((enable: boolean) => {
        if (enable) {
          return;
        }
        let activeContext = this.ctxAdapter.getActiveContext() as common.UIAbilityContext;
        if (!activeContext) {
          LogUtil.error(TAG, 'requestNotificationPermission: Failed to get active context');
          return;
        }
        notificationManager.requestEnableNotification(activeContext).then(() => {
          LogUtil.info(TAG, 'requestEnableNotification granted');
        }).catch((err: Base.BusinessError) => {
          LogUtil.error(TAG, `requestEnableNotification fail: ${JSON.stringify(err)}`);
        });
      }).catch((err: Base.BusinessError) => {
        LogUtil.error(TAG, `requestNotificationPermission isNotificationEnabled fail: ${JSON.stringify(err)}`);
      });
    } catch (e) {
      LogUtil.error(TAG, `requestNotificationPermission exception: ${JSON.stringify(e)}`);
    }
  }

  // fix(r79, 2026-12-30): 按实际通知类型设置鸿蒙通知渠道（notificationSlotType），不能留空（默认 OTHER_TYPES 不弹窗）。
  // 原生 B 站 PC 端的系统通知只有三类推送：每周必看（热门内容推送）、关注UP主更新、主播开播提醒；
  // 它们都是用户在「推送设置」中主动订阅的提醒 → 服务提醒 SERVICE_INFORMATION（支持横幅/锁屏/铃声，具体以系统通知设置为准）。
  // 若后续接入私信/回复/@/赞等互动消息，应走社交通信 SOCIAL_COMMUNICATION。
  private resolveNotificationSlotType(request: NotificationAdapterRequest): notificationManager.SlotType {
    const text = `${request.title || ''} ${request.message || ''}`;
    if (text.indexOf('每周必看') >= 0 || text.indexOf('更新啦') >= 0 || text.indexOf('开播啦') >= 0) {
      return notificationManager.SlotType.SERVICE_INFORMATION;
    }
    if (request.silent) {
      return deviceInfo.sdkApiVersion < 23
        ? notificationManager.SlotType.CONTENT_INFORMATION
        : notificationManager.SlotType.SOCIAL_COMMUNICATION;
    }
    return notificationManager.SlotType.SOCIAL_COMMUNICATION;
  }

  private checkNotificationAuthorization(callback: (grant: boolean)=>void) {
    notificationManager.isNotificationEnabled().then((enable) => {
      if (enable) {
        callback(true);
      } else {
        let activeContext = this.ctxAdapter.getActiveContext() as common.UIAbilityContext;
        if (!activeContext) {
          LogUtil.error(TAG, 'Failed to get active context');
          callback(false);
          return;
        }
        notificationManager.requestEnableNotification(activeContext).then(() => {
          callback(true);
        }).catch((err: Base.BusinessError) => {
          LogUtil.error(TAG, `requestEnableNotification fail: ${JSON.stringify(err)}`);
          callback(false);
        })
      }
    }).catch((err: Base.BusinessError) => {
      LogUtil.error(TAG, `isNotificationEnabled fail: ${JSON.stringify(err)}`);
      callback(false);
    })
  }


  private async createNotificationRequest(
        request: NotificationAdapterRequest): Promise<notificationManager.NotificationRequest> {
    let notificationRequest: notificationManager.NotificationRequest = {
      id: request.notificationId,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
      },
      tapDismissed: false,
      groupName: GROUP_NAME,
      notificationFlags: {
        soundEnabled: 0
      }
    };
    let normal: notificationManager.NotificationBasicContent = {
      title: request.title,
      text: request.message
    };
    notificationRequest.content.normal = normal;
    let notificationIcon = await this.convertImagePixelMap(request.icon);
    if (notificationIcon) {
      notificationIcon = await this.verifyNotificationIcon(notificationIcon);
      notificationRequest.largeIcon = notificationIcon;
    }
    if (request.requireInteraction) {
      notificationRequest.extraInfo = {
        'hw_keep_headsup_sticky': true
      }
    }
    if (request.timestamp) {
      notificationRequest.deliveryTime = request.timestamp;
    }
    // fix(r79, 2026-12-30): 显式设置渠道类型（默认 OTHER_TYPES 不会弹窗）；B站三类推送走服务提醒，其余保持原逻辑。
    notificationRequest.notificationSlotType = this.resolveNotificationSlotType(request);
    if (request.silent) {
      if (notificationRequest.notificationFlags) {
        notificationRequest.notificationFlags.soundEnabled = 2;
      }
    } else if (notificationRequest.notificationFlags) {
      notificationRequest.notificationFlags.soundEnabled = 0;
    }
    await this.createWantAgent(request.notificationId, CLICK_EVENT, undefined)
      .then((data) => {
        notificationRequest.wantAgent = data;
      })
    await this.createWantAgent(request.notificationId, CLOSE_EVENT, undefined)
      .then((data) => {
        notificationRequest.removalWantAgent = data;
      })
    if (request.buttons !== undefined && request.buttons.length > 0) {
      await this.createActionButtons(request.notificationId, request.buttons)
        .then((data) => {
          notificationRequest.actionButtons = data;
        })
    }
    return notificationRequest;
  }

  private async convertImagePixelMap(requestImage: NotificationAdapterImage)
    : Promise<image.PixelMap | undefined>  {
    let pixmap: image.PixelMap;
    if (requestImage.width === 0 || requestImage.height === 0) {
      LogUtil.warn(TAG, 'image is empty, no conversion required');
      return undefined;
    }
    let opts: image.InitializationOptions = {
      editable: NOTIFICATION_IMAGE_EDITABLE,
      pixelFormat: NOTIFICATION_IMAGE_PIXEL_FORMAT,
      size: {
        height: requestImage.height,
        width: requestImage.width
      }
    }
    try {
      pixmap = await image.createPixelMap(requestImage.buff, opts);
      return pixmap;
    } catch (error) {
      LogUtil.error(TAG, 'failed convert pixel map: ' +  JSON.stringify(error));
      return undefined;
    }
  }

  private async verifyNotificationIcon(notificationIcon: image.PixelMap)
    : Promise<image.PixelMap> {
    if (notificationIcon.getPixelBytesNumber() > ICON_MAX_SIZE) {
      let ratio: number = ICON_MAX_SIZE / notificationIcon.getPixelBytesNumber();
      ratio = Math.floor(Math.sqrt(ratio) * HUNDRED) / HUNDRED ;
      await notificationIcon.scale(ratio, ratio);
    }
    return notificationIcon;
  }

  private async createWantAgent(notificationId: number,
    actionName: string,
    buttonIndex: number | undefined): Promise<WantAgent> {
    let wantAgentInfo: wantAgent.WantAgentInfo = {
      wants: [
        {
          action: actionName,
        }
      ],
      actionType: wantAgent.OperationType.SEND_COMMON_EVENT,
      requestCode: CLICK_WANT_AGENT_REQUEST_CODE,
      actionFlags: [wantAgent.WantAgentFlags.CONSTANT_FLAG],
    };
    if (buttonIndex) {
      wantAgentInfo.wants[0].parameters = {
        notificationId: notificationId,
        buttonIndex: buttonIndex
      }
    } else {
      wantAgentInfo.wants[0].parameters = {
        notificationId: notificationId,
      }
    }
    let clickWantAgent: WantAgent = await wantAgent.getWantAgent(wantAgentInfo);
    return clickWantAgent;
  }

  private subscribeCallBack(err: Base.BusinessError,
    data: commonEventManager.CommonEventData) {
    if (err) {
      LogUtil.error(TAG, `Failed to subscribe event. Cause ${JSON.stringify(err)}`);
      return;
    }
    let notificationId: number = data.parameters?.notificationId;
    switch (data.event) {
      case CLICK_EVENT:
        this.nativeContext.OnNotificationClickCallback(notificationId);
        break;
      case CLOSE_EVENT:
        this.nativeContext.OnNotificationCloseCallback(notificationId);
        break;
      case BUTTON_CLICK_EVENT:
        let buttonIndex: number = data.parameters?.buttonIndex;
        this.nativeContext.OnNotificationButtonClickCallback(notificationId, buttonIndex);
        break;
      default:
        break;
    }
  }

  private createSubscriberCallBack(err: Base.BusinessError,
    data: commonEventManager.CommonEventSubscriber) {
    if (err) {
      LogUtil.error(TAG, `Failed to create subscriber. Cause ${JSON.stringify(err)}`);
      return;
    }
    if (data) {
      this.customEventSubscriber = data;
      commonEventManager.subscribe(data,
        (err, data) => this.subscribeCallBack(err, data));
    } else {
      LogUtil.error(TAG, `The envent subscriber does not exist`);
    }
  }

  private createSubscriber() {
    let subscribeInfo: commonEventManager.CommonEventSubscribeInfo = {
      events: [CLICK_EVENT, CLOSE_EVENT, BUTTON_CLICK_EVENT],
    }
    commonEventManager.createSubscriber(subscribeInfo,
      (err, data) => this.createSubscriberCallBack(err,data));
  }

  private removeSubscriber() {
    if (this.customEventSubscriber) {
      commonEventManager.unsubscribe(this.customEventSubscriber);
      this.customEventSubscriber = undefined;
    }
  }

  private async createActionButtons(notificationId: number,
    buttons: Array<NotificationAdapterButton>)
    : Promise<Array<notificationManager.NotificationActionButton>> {
    let actionButtons = new Array<notificationManager.NotificationActionButton>();
    for (let button of buttons) {
      await this.createWantAgent(notificationId, BUTTON_CLICK_EVENT, button.buttonIndex)
        .then((data) => {
          let actionButton: notificationManager.NotificationActionButton = {
            title: button.title,
            wantAgent: data,
          }
          actionButtons.push(actionButton);
        })
    }
    return actionButtons;
  }
}