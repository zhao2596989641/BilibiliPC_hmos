// Copyright (c) 2024 Huawei Device Co., Ltd. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// feat(avsession v1, 2026-12-23): 系统播控中心接入（转译层 · 精简重建）。
// 与旧壳 MediaSessionAdapter 同协议，只保留 P2-1 所需能力:
//   preload 媒体桥 --POST /media/status--> 本 adapter --> AVSession --> 系统播控中心
//   播控中心命令 --GET /media/commands(长轮询)--> preload 执行 video.play/pause/currentTime
// 服务端要点:
//   1) keep-alive + 请求缓冲解析（TCP 分片安全）+ 长轮询（空闲 25s 一次请求）
//   2) 命令带自增 id（preload 按 id 去重），target=最后上报状态的窗口 iid
//   3) setAVMetadata / setAVPlaybackState 两步独立容错；空字段一律不带（官方强校验，
//      空值会抛 401 并中断后续调用链）
//   4) 播放状态变化检测 + 5s 节流（避免 AVSession SetAVPlaybackState in syncExecutor timeout）
//   5) 封面自己下载解码成 PixelMap（AVMetadata.mediaImage 只认 PixelMap/本地 uri）
//   6) 端口按分身分段 23333 + appIndex*10，并落盘 filesDir（preload 据此发现端口）
// 不含: 下载通知/碰一碰分享/快捷栏/托盘/开屏/主题等（P2-2 起按需加路由与钩子）。

import { injectable } from 'inversify';
import { BaseAdapter } from '../common/BaseAdapter';
import LogUtil from '../utils/LogUtil';
import common from '@ohos.app.ability.common';
import { avSession as AVSessionManager } from '@kit.AVSessionKit';
import { audio } from '@kit.AudioKit';
import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';
import { notificationManager } from '@kit.NotificationKit';
import { wantAgent, WantAgent } from '@kit.AbilityKit';
import Want from '@ohos.app.ability.Want';
import socket from '@ohos.net.socket';
import util from '@ohos.util';
import { BusinessError } from '@kit.BasicServicesKit';
import Inject from '../common/InjectModule';
import { AbilityManager } from '../common/AbilityManager';
import { ConfigData } from '../common/Constants';
import lazy { AppWindowAdapter } from './AppWindowAdapter';
import { ContextAdapter } from './ContextAdapter';
import { WebProxy } from '../interface/WebProxy';
import { QuickBarProgress } from './QuickBarProgress';
import { ContinuationShareAdapter } from './ContinuationShareAdapter';
import { ShareMetaService, PageReport } from '../utils/ShareMetaService';
import { StatusBarManagerAdapter } from './StatusBarManager';

const TAG: string = 'MediaSession';
const LISTEN_PORT: number = 23333;
const PORT_RETRY: number = 8;
// feat(appclone): 应用分身 —— 每个分身独占一段端口（主应用 23333，分身 N = 23333 + N*10）。
// 127.0.0.1 是全机共享的，不会因为沙箱不同而隔离；错开端口后 preload 才能连回自己的 server。
const APPCLONE_PORT_STEP: number = 10;
const APPCLONE_PORT_FILE: string = '/bridge_port.txt';
// 命令历史保留条数（命令带自增 id，preload 端点按 id 去重执行）
const CMD_HISTORY_MAX: number = 60;
// 长轮询单次挂起上限(秒)
const LONGPOLL_MAX_WAIT: number = 60;
// 连接缓冲硬上限——超出视为异常流量，丢弃整段防内存无限增长
const CONN_BUF_LIMIT: number = 131072;
// feat(dlnotify-v6, 2026-12-24): 下载通知回收——取消/删除任务后客户端不再上报，按「多久没进度」回收
const DL_REAP_IDLE_MS: number = 6000;
const DL_REAP_TICK_MS: number = 3000;
// fix(dl-table-cap): 四张状态表总上限（超过后淘汰最老的已完成条目并撤通知）
const DL_TABLE_MAX: number = 32;

interface MediaStatusPayload {
  // 上报实例标识（preload 端生成，用于区分窗口来源与命令目标）
  iid?: string;
  // 上报窗口的 OHOS 系统窗口 id（preload 经 bpc/windowId 取 BrowserWindow.getWindowId()，
  // 即 ArkTS window.getWindowProperties().id，如 611）。由 resolveWindowKey 映射成
  // CPF 的窗口键 browserN（N 如 4）后使用：
  //   1) 播控卡片点击时据此唤起对应播放窗（setLaunchAbility 的 bpcTargetWindow）
  //   2) 该窗口被关闭（hideWindow）时据此释放播控中心内容
  wid?: number;
  // 诊断用：Electron weak_map_id（win.id，如 2），与 ArkTS 窗口键不同源，不参与业务。
  eid?: number;
  title?: string;
  artist?: string;
  cover?: string;
  duration?: number; // 秒
  position?: number; // 秒
  state?: string;    // playing / paused / buffering
  // fix(progress-sync v1, 2026-12-26): 倍速（v.playbackRate）与触发事件（play/pause/seeked/seeking/waiting/playing/ratechange…）
  rate?: number;
  ev?: string;
  // 分P 前后集可用性（preload 探测播放器按钮存在性）→ AVMetadata.previousAssetId/nextAssetId
  hasPrev?: boolean;
  hasNext?: boolean;
  // 当前页面 URL（用于识别主窗预览 video 与提取 bvid/直播 id）
  url?: string;
  // fix(main-preview v1, 2026-12-26): 本窗口顶层 URL（preload 的 location.href）；主窗 index.html 预览 video
  // 的 ownerDocument URL 可能不含 index.html，用 top 再判一次兜底
  top?: string;
}

// feat(unread-notify v1, 2026-12-24): 站内未读通知转发（preload 检测标题 (n) → POST /notify）
interface NotifyPayload {
  title?: string;
  text?: string;
  url?: string;
}

// feat(dlnotify-v1, 2026-12-24): 下载进度上报（asar 主进程 emitDownloadProgressChange 直报 /download/progress）
interface DownloadProgressPayload {
  // 客户端发的 itemId 是数字（JSON 里无引号），不是字符串
  itemId?: string | number;
  title?: string;
  progress?: number; // 0-100（前端以 ${progress}% 渲染，为百分比值）
  speed?: number;
  status?: string;   // completed / error / damaged / downloading / ...
}

// feat(avcover-api): B 站网页侧从不上报封面（旧项目 2026-10-18 实测 cover 恒为 0），
// 封面由壳层按 bvid / 直播房号调官方接口取图再解码（旧壳 ShareMetaService 同源思路）。
interface ViewResp {
  code?: number;
  data?: ViewData;
}

interface ViewData {
  pic?: string;
  // fix(avsession-owner v1, 2026-12-26): view 接口同时给 UP 主名字（播控卡片第二行 = 作者）
  owner?: ViewOwner;
}

interface ViewOwner {
  name?: string;
}

interface LiveResp {
  code?: number;
  data?: LiveData;
}

interface LiveData {
  user_cover?: string;
  keyframe?: string;
  uid?: number;
}

interface LiveAnchorResp {
  code?: number;
  data?: LiveAnchorData;
}

interface LiveAnchorData {
  info?: LiveAnchorInfo;
}

interface LiveAnchorInfo {
  uname?: string;
}

interface CommandItem {
  id: number;
  cmd: string;
}

interface CommandsResponse {
  target: string;              // 活跃实例 id(空串=无指定, 任何实例可执行)
  cmds: Array<CommandItem>;    // 最近命令历史(preload 按 id 去重)
  lp?: number;                 // 长轮询能力标记
}

interface ConnState {
  client: socket.TCPSocketConnection;
  buf: Uint8Array;        // 尚未消费的字节(可能含半个请求)
  holding: boolean;       // 该连接有长轮询请求挂起中(解析循环暂停)
  lastActive: number;
}

interface Waiter {
  connId: number;
  timer: number;
}

interface ParsedRequest {
  consumed: number;
  method: string;
  path: string;
  body: string;
  closeRequested: boolean;
}

@injectable()
export class MediaSessionAdapter extends BaseAdapter {
  private context: common.Context | undefined = undefined;
  private session: AVSessionManager.AVSession | undefined = undefined;
  // fix(session-race v1, 2026-12-25): ensureSession 并发去重（在飞 Promise）+ 会话代次
  // （destroySession 自增；在飞创建回来发现代次变了就销毁刚建好的会话，避免泄漏/竞态）。
  private sessionCreating: Promise<void> | undefined = undefined;
  private sessionGen: number = 0;
  private tcpServer: socket.TCPSocketServer | undefined = undefined;
  private port: number = LISTEN_PORT;
  // 当前分身索引（0 = 主应用）。只用于端口分段与日志，不影响任何业务逻辑。
  private appIndex: number = 0;
  // 命令 id 自增序号 + 最近命令历史(preload 端按 id 去重执行)
  private cmdSeq: number = 0;
  private recentCommands: Array<CommandItem> = [];
  // 最后上报状态的实例 id(命令目标)
  private lastActiveIid: string = '';
  // 当前活跃播放窗的窗口 id（>0 有效；0 = 尚未上报/已关闭）
  private activePlayerWindowId: number = 0;
  // 已通过 hideWindow(关闭/隐藏) 的播放窗 id：在其重新显示前忽略它继续上报的状态，
  // 避免已"关闭"的隐藏页面把播控中心内容又建回来。
  private hiddenPlayerWindowId: number = 0;
  private launchAbilitySet: boolean = false;
  private launchAbilityWindowId: number = -1;
  private launchAbilityKnown: boolean = false;
  // AVSession 调用节流缓存——原实现每 status(约1次/秒)全量调用系统 API,
  // 导致 AVSession 服务 "SetAVPlaybackState in syncExecutor timeout" 频发。
  private lastMetaSig: string = '';
  private lastPlayState: boolean = false;
  // fix(progress-sync v1, 2026-12-26): 按华为 AVSession 规范只在「播放状态 / 播放位置 / 播放倍速」变化时更新
  // AVPlaybackState（华为《音视频播控问题定位》：否则系统会发生计算错误，进度条表现为跳变/不同步）。
  // 记录上次下发的值，用于变化判定（禁止 5s 周期重发；之前正是它导致每 ~10s 跳一次 + seek 后显示旧进度）。
  private lastSentState: AVSessionManager.PlaybackState | undefined = undefined;   // 尚未下发
  private lastSentElapsedMs: number = 0;       // 上次下发的 elapsedTime(ms)
  private lastSentUpdateTimeMs: number = 0;    // 上次下发的 updateTime(ms)
  private lastSentSpeed: number = 1;           // 上次下发的倍速
  // fix(avsession-buffering v1, 2026-12-26): 设备拒绝 setAVPlaybackState(state=PLAYBACK_STATE_BUFFERING)（401 state not valid）
  // → 首次遇到后置位，之后缓冲按 PLAY/PAUSE 上报（详见 handleMediaStatus 注释）。
  private bufferingStateBlocked: boolean = false;
  private encoder: util.TextEncoder = new util.TextEncoder();
  // keep-alive 连接表 + 长轮询等待表 + 自增连接号
  private conns: Map<number, ConnState> = new Map<number, ConnState>();
  private waiters: Array<Waiter> = [];
  private connSeq: number = 0;

  // ===== feat(avcover): 播控中心封面 =====
  // AVMetadata.mediaImage 的 string 形态只接受本地 uri；网页给的是 https://i0.hdslb.com/… 远端地址，
  // 系统播控进程不联网。正确做法是自己把图取回来解码成 image.PixelMap 再交给系统。
  private coverPixel: image.PixelMap | undefined = undefined;   // 当前生效的封面（交给系统的那份）
  private coverKey: string = '';        // coverPixel 对应的封面源标识（http url）
  private coverPendingKey: string = ''; // 正在下载/解码中的源（并发去重）
  private coverTryAt: number = 0;       // 上次发起时间（重试节流）
  private coverTrySrc: string = '';     // 上次发起的源（只对同一个源节流）
  // 封面晚到时要"用同一份字段重投"——所以把元数据快照下来
  private metaTitle: string = '';
  private metaArtist: string = '';
  private metaDuration: number = 0;
  private metaHasPrev: boolean = false;
  private metaHasNext: boolean = false;
  private metaIid: string = '';
  private metaTag: string = '';       // 封面文件 tag：bvid（视频）或 'live<roomId>'（直播）
  private metaCoverSrc: string = '';  // 当前元数据期望的封面源（丢弃过期解析结果用）
  // feat(avcover-api): tag → 封面图 URL 缓存（避免重复调 view/live 接口）
  private coverPicCache: Map<string, string> = new Map<string, string>();
  // fix(avsession-owner v1, 2026-12-26): tag → 作者名缓存（视频 view.owner.name / 直播主播 uname）。
  // 播控卡片第二行默认显示应用名"哔哩哔哩"，必须显式给 AVMetadata.artist 才是 UP 主/主播名。
  private coverArtistCache: Map<string, string> = new Map<string, string>();

  // feat(dlnotify-v1, 2026-12-24): 下载进度通知状态——itemId→通知id 映射 / 上次整数百分比 / 终态标记
  private dlNotifyIds: Map<string, number> = new Map<string, number>();
  private dlNotifySeq: number = 0;
  private dlLastPct: Map<string, number> = new Map<string, number>();
  private dlFinished: Map<string, boolean> = new Map<string, boolean>();
  private dlLastAt: Map<string, number> = new Map<string, number>();
  private dlReaperTimer: number = -1;
  // fix(S-M12, 2026-12-26 / r37): focusPlayerWindowOnLaunch 的两个延迟兜底 timer 记 id，stop() 时清
  private focusLaunchTimer1: number = -1;
  private focusLaunchTimer2: number = -1;
  // fix(min-close v1, 2026-12-27 / r41): 已知播放窗的窗口键（来自真实播放页 /media/status 的 wid 映射）。
  // 最小化窗口被系统 X 关闭时，WebAbility.onPrepareToTerminate 用它 + 主窗 id=1 判定是否「关闭=隐藏」窗口。
  private knownPlayerWindows: Set<number> = new Set<number>();
  private dlWantAgent: WantAgent | undefined = undefined;
  private dlTemplateChecked: boolean = false;
  private dlTemplateSupported: boolean = false;
  private dlNotifAuthTried: boolean = false;

  // ===== feat(touch-gestures v1, 2026-12-27 / r54): 平板播放页触屏手势桥 =====
  // preload 播放页在垂直滑动时 GET /touch/cmd?type=brightness|volume&value=0..1&wid=<系统窗口id>；
  // 亮度 → AppWindowAdapter.setWindowBrightness（窗口级）；音量 → AppStorage.bpcTouchVolLevel，由各页面
  // 常驻 AVVolumePanel（position=-1,-1 隐藏系统面板，自定义 HUD 在网页层）调节系统媒体音量。
  private touchVolumeMgr: audio.AudioVolumeManager | undefined = undefined;
  private touchBrightness: Map<number, number> = new Map<number, number>();
  private touchVolListener: ((ev: audio.VolumeEvent) => void) | undefined = undefined;

  // 启动入口: WebAbility.onWindowStageCreate 调用一次（start 内幂等）
  start(context: common.Context): void {
    if (this.context !== undefined) {
      return;
    }
    this.context = context;
    // 读当前分身索引。0 = 主应用，1..4 = 分身（上限 5 含主应用）。
    // ApplicationInfo.appIndex 是 API 12 起的系统字段；取不到就按 0 处理。
    try {
      const idx: number = context.applicationInfo.appIndex;
      this.appIndex = (idx !== undefined && idx !== null && idx > 0) ? idx : 0;
    } catch (eIdx) {
      this.appIndex = 0;
    }
    // feat(share-card): 分享元数据服务需要 filesDir 落盘缩略图
    try {
      ShareMetaService.init(context);
    } catch (eSm0) {
      LogUtil.warn(TAG, 'ShareMetaService init failed: ' + JSON.stringify(eSm0));
    }
    this.startHttpServer();
    // feat(touch-gestures v1, 2026-12-27 / r54): 音量面板状态/监听初始化
    this.initTouchBridge();
    // feat(dlnotify-v6): 启动下载通知回收器（取消/删除任务后客户端不再上报，只能靠超时回收）
    this.startDlNotifyReaper();
    // feat(quickbar): Dock 图标观看进度（Desktop Extension Kit quickBarManager，能力不支持则静默降级）
    try {
      QuickBarProgress.init(context);
    } catch (eQb) {
      LogUtil.warn(TAG, 'QuickBarProgress init failed: ' + JSON.stringify(eQb));
    }
  }

  // ==================== 系统通知(站内未读转发) ====================
  // feat(unread-notify v1, 2026-12-24): preload 检测到 document.title 前缀 (n) 且未读数增加时
  // POST /notify → 这里发一条系统通知；点击通知拉起 EntryAbility（主窗）。
  private async publishSystemNotification(payload: NotifyPayload): Promise<void> {
    if (this.context === undefined) {
      return;
    }
    try {
      const agent: WantAgent = await wantAgent.getWantAgent({
        wants: [
          {
            bundleName: this.selfBundleName(),
            abilityName: 'EntryAbility'
          }
        ],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      });
      const request: notificationManager.NotificationRequest = {
        id: Math.floor(Date.now() / 1000) % 2147483647,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: payload.title ?? '哔哩哔哩',
            text: payload.text ?? '',
            additionalText: ''
          }
        },
        wantAgent: agent
      };
      await notificationManager.publish(request);
      LogUtil.info(TAG, 'system notification published: ' + (payload.title ?? '') + ' / ' + (payload.text ?? ''));
    } catch (err) {
      LogUtil.error(TAG, 'publishSystemNotification failed: ' + JSON.stringify(err));
    }
  }

  // ==================== 系统通知(下载进度·圆环) feat(dlnotify-v1) ====================

  // 下载进度 → downloadTemplate 圆环通知：
  //   · itemId 映射固定通知 id：首次 publish 创建，后续同 id 更新（updateOnly+isAlertOnce 静默）；
  //   · 节流：整数百分比未变则跳过（主进程侧另有 500ms/任务节流兜底）；
  //   · 终态：completed/进度≥100 → 进度环消失（缓存完成）；error/damaged → 缓存失败；
  //   · 终态幂等：重复终态不重复发布；终态后再来非终态（同 itemId 重新下载）则重置状态。
  private async handleDownloadProgress(payload: DownloadProgressPayload): Promise<void> {
    try {
      if (this.context === undefined) {
        return;
      }
      const itemIdRaw = payload.itemId;
      const itemId: string =
        (itemIdRaw === undefined || itemIdRaw === null) ? '' : String(itemIdRaw);
      if (itemId.length === 0) {
        LogUtil.warn(TAG, 'download progress without itemId, skipped: ' +
          JSON.stringify(payload).substring(0, 160));
        return;
      }
      this.dlLastAt.set(itemId, Date.now());
      const titleRaw = payload.title;
      const title = (titleRaw !== undefined && titleRaw.length > 0) ? titleRaw : '哔哩哔哩视频';
      const pctRaw = payload.progress ?? 0;
      let pct = Math.round(pctRaw);
      if (pct < 0) {
        pct = 0;
      }
      if (pct > 100) {
        pct = 100;
      }
      const status = payload.status ?? '';
      const done = status === 'completed' || pct >= 100;
      const failed = status === 'error' || status === 'damaged';
      const finished = this.dlFinished.get(itemId) === true;
      if (finished && (done || failed)) {
        return;
      }
      if (finished && !done && !failed) {
        this.dlFinished.delete(itemId);
        this.dlLastPct.delete(itemId);
      }
      const lastPct = this.dlLastPct.get(itemId);
      if (!done && !failed && lastPct !== undefined && lastPct === pct) {
        return;
      }
      this.dlLastPct.set(itemId, pct);
      if (done || failed) {
        this.dlFinished.set(itemId, true);
      }
      let nid = this.dlNotifyIds.get(itemId);
      const firstPublish = nid === undefined;
      if (nid === undefined) {
        this.dlNotifySeq += 1;
        nid = 31000 + this.dlNotifySeq;
        this.dlNotifyIds.set(itemId, nid);
      }
      await this.publishDownloadNotification(nid, title, pct, done, failed, firstPublish);
    } catch (err) {
      LogUtil.error(TAG, 'handleDownloadProgress failed: ' + JSON.stringify(err));
    }
  }

  // 发布/更新下载模板通知（圆环）。wantAgent 复用缓存（点击拉起应用主窗）。
  private async publishDownloadNotification(nid: number, title: string, pct: number,
    done: boolean, failed: boolean, firstPublish: boolean): Promise<void> {
    try {
      if (!this.dlNotifAuthTried) {
        this.dlNotifAuthTried = true;
        try {
          const enabled = await notificationManager.isNotificationEnabled();
          LogUtil.info(TAG, 'notification enabled: ' + enabled);
          if (!enabled && this.context !== undefined) {
            await notificationManager.requestEnableNotification(this.context as common.UIAbilityContext);
            LogUtil.info(TAG, 'requestEnableNotification done');
          }
        } catch (authErr) {
          LogUtil.warn(TAG, 'ensureNotifyAuth failed: ' + JSON.stringify(authErr));
        }
      }
      if (!this.dlTemplateChecked) {
        this.dlTemplateChecked = true;
        try {
          this.dlTemplateSupported = await notificationManager.isSupportTemplate('downloadTemplate');
        } catch (e) {
          this.dlTemplateSupported = true;
        }
        LogUtil.info(TAG, 'downloadTemplate supported: ' + this.dlTemplateSupported);
      }
      if (!this.dlTemplateSupported) {
        return;
      }
      let agent = this.dlWantAgent;
      if (agent === undefined) {
        agent = await wantAgent.getWantAgent({
          wants: [
            {
              bundleName: this.selfBundleName(),
              abilityName: 'EntryAbility'
            }
          ],
          actionType: wantAgent.OperationType.START_ABILITY,
          requestCode: 0,
          actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
        });
        this.dlWantAgent = agent;
      }
      const fileName = title.length > 100 ? title.substring(0, 100) : title;
      let stateText = '正在下载 ' + pct + '%';
      if (done) {
        stateText = '下载完成';
      }
      if (failed) {
        stateText = '下载失败';
      }
      let mainTitle: string = '正在缓存';
      if (done) {
        mainTitle = '缓存完成';
      } else if (failed) {
        mainTitle = '缓存失败';
      }
      const template: notificationManager.NotificationTemplate = {
        name: 'downloadTemplate',
        data: {
          'title': mainTitle,
          'fileName': fileName,
          'progressValue': done ? 100 : pct
        }
      };
      const request: notificationManager.NotificationRequest = {
        id: nid,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: fileName,
            text: stateText,
            additionalText: done ? '' : pct + '%'
          }
        },
        notificationSlotType: notificationManager.SlotType.CONTENT_INFORMATION,
        template: template,
        wantAgent: agent,
        isAlertOnce: true
      };
      if (!firstPublish) {
        request.updateOnly = true;
      }
      await notificationManager.publish(request);
      LogUtil.info(TAG, `download notify id=${nid} pct=${pct} done=${done} failed=${failed} first=${firstPublish}`);
    } catch (err) {
      LogUtil.error(TAG, 'publishDownloadNotification failed: ' + JSON.stringify(err));
    }
  }

  // feat(dlnotify-v6): 下载通知回收器——只回收未到终态的通知；completed/error/damaged 保留。
  private startDlNotifyReaper(): void {
    if (this.dlReaperTimer !== -1) {
      return;
    }
    this.dlReaperTimer = setInterval(() => {
      this.reapStaleDlNotifications();
      this.trimFinishedDlNotifications();
    }, DL_REAP_TICK_MS);
  }

  // fix(dl-table-cap v1): 淘汰最老的已完成下载通知，给四张状态表封顶。
  private trimFinishedDlNotifications(): void {
    if (this.dlNotifyIds.size <= DL_TABLE_MAX) {
      return;
    }
    const drop: string[] = [];
    const excess: number = this.dlNotifyIds.size - DL_TABLE_MAX;
    this.dlNotifyIds.forEach((nid: number, itemId: string) => {
      if (drop.length >= excess) {
        return;
      }
      if (this.dlFinished.get(itemId) === true) {
        drop.push(itemId);
      }
    });
    for (let i = 0; i < drop.length; i++) {
      const itemId: string = drop[i];
      const nid: number | undefined = this.dlNotifyIds.get(itemId);
      if (nid === undefined) {
        continue;
      }
      this.dlNotifyIds.delete(itemId);
      this.dlLastPct.delete(itemId);
      this.dlFinished.delete(itemId);
      this.dlLastAt.delete(itemId);
      notificationManager.cancel(nid).then(() => {
        LogUtil.info(TAG, 'download notify trimmed id=' + nid + ' (cap=' + DL_TABLE_MAX + ')');
      }).catch((err: Error) => {
        LogUtil.warn(TAG, 'download notify trim cancel failed id=' + nid + ': ' + JSON.stringify(err));
      });
    }
  }

  private reapStaleDlNotifications(): void {
    if (this.dlNotifyIds.size === 0) {
      return;
    }
    const now: number = Date.now();
    const staleIds: string[] = [];
    this.dlNotifyIds.forEach((nid: number, itemId: string) => {
      if (this.dlFinished.get(itemId) === true) {
        return;
      }
      const at: number | undefined = this.dlLastAt.get(itemId);
      if (at === undefined || now - at >= DL_REAP_IDLE_MS) {
        staleIds.push(itemId);
      }
    });
    for (let i = 0; i < staleIds.length; i++) {
      const itemId: string = staleIds[i];
      const nid: number | undefined = this.dlNotifyIds.get(itemId);
      if (nid === undefined) {
        continue;
      }
      this.dlNotifyIds.delete(itemId);
      this.dlLastPct.delete(itemId);
      this.dlFinished.delete(itemId);
      this.dlLastAt.delete(itemId);
      notificationManager.cancel(nid).then(() => {
        LogUtil.info(TAG, 'download notify recycled id=' + nid + ' (no progress ' +
          DL_REAP_IDLE_MS + 'ms)');
      }).catch((err: Error) => {
        LogUtil.warn(TAG, 'download notify cancel failed id=' + nid + ': ' + JSON.stringify(err));
      });
    }
  }

  // ==================== AVSession ====================

  private async ensureSession(): Promise<void> {
    if (this.session !== undefined || this.context === undefined) {
      return;
    }
    // fix(session-race v1, 2026-12-25): 并发进入（多窗 status / 心跳）时只允许一个在飞创建，其余 await 同一个 Promise。
    if (this.sessionCreating !== undefined) {
      await this.sessionCreating;
      return;
    }
    const creator: Promise<void> = this.createSessionOnce(this.context, this.sessionGen);
    this.sessionCreating = creator;
    try {
      await creator;
    } finally {
      if (this.sessionCreating === creator) {
        this.sessionCreating = undefined;
      }
    }
  }

  private async createSessionOnce(ctx: common.Context, gen: number): Promise<void> {
    try {
      LogUtil.info(TAG, 'createAVSession begin (tag=bilibili_media, type=video)');
      const session = await AVSessionManager.createAVSession(ctx, 'bilibili_media', 'video');
      // 转译层: 命令经长轮询推送 → 网页 video 执行, 播控中心按钮全部有效(延迟 ~0ms)。
      session.on('play', () => {
        this.enqueueCommand('play');
      });
      session.on('pause', () => {
        this.enqueueCommand('pause');
      });
      session.on('seek', (time: number) => {
        this.enqueueCommand(`seek:${time}`);
      });
      session.on('playNext', () => {
        this.enqueueCommand('next');
      });
      session.on('playPrevious', () => {
        this.enqueueCommand('prev');
      });
      // 前进/后退 15s——播控中心对应按钮的显隐由"是否注册该命令"决定。
      session.on('fastForward', () => {
        this.enqueueCommand('forward15');
      });
      session.on('rewind', () => {
        this.enqueueCommand('backward15');
      });
      await session.activate();
      // fix(session-race v1): activate 期间若会话已被销毁（窗口隐藏等）→ 代次已变，丢弃刚建好的会话，避免泄漏。
      if (gen !== this.sessionGen) {
        try {
          await session.destroy();
        } catch (eStale) {
        }
        LogUtil.info(TAG, 'AVSession stale after activate (gen ' + gen + ' -> ' + this.sessionGen + '), dropped');
        return;
      }
      this.session = session;
      LogUtil.info(TAG, 'AVSession created and activated');
      // 设置 launch ability——播控卡片点击可拉起应用(官方实践)
      await this.refreshLaunchAbility();
    } catch (err) {
      LogUtil.error(TAG, 'createAVSession failed: ' + JSON.stringify(err));
    }
  }

  // 包名不硬编码——从应用上下文读真实 bundleName，免得 getWantAgent 指向不存在的包。
  private selfBundleName(): string {
    const ctx: common.Context | undefined = this.context;
    if (ctx !== undefined) {
      try {
        const n: string = ctx.applicationInfo.name;
        if (n.length > 0) {
          return n;
        }
      } catch (e) {
      }
    }
    return 'com.lyldeer.bilibiliPC';
  }

  // 把媒体桥上报告的系统窗口 id（window.getWindowProperties().id，如 611）映射成 CPF 的窗口键
  // 数字（browserN 的 N，如 4）。CPF 的 AppWindowAdapter 用 browserN 找 Ability，而 Electron 的
  // win.id（1,2,…）与 browserN、系统窗口 id 三者各不相同：v2 拿 win.id 当窗口键，
  // 导致 activateWindow(2)/restore(2) 找不到窗口、hideWindow(4) 对不上而无法释放播控。
  // 已是窗口键数字（直接可用）时原样返回；映射不出来时返回原值（调用方保持旧行为）。
  private resolveWindowKey(rawWid: number): number {
    if (!(rawWid > 0)) {
      return 0;
    }
    try {
      const mgr: AbilityManager = Inject.getOrCreate(AbilityManager);
      if (mgr.getProxy(rawWid) !== undefined) {
        return rawWid;
      }
      const byOrigin: string = mgr.getWindowIdByOriginWindow(rawWid);
      if (byOrigin.length > 0 && byOrigin.startsWith(ConfigData.WINDOW_PREFIX)) {
        const n: number = Number(byOrigin.substring(ConfigData.WINDOW_PREFIX.length));
        if (n > 0) {
          return n;
        }
      }
    } catch (eWid) {
    }
    return rawWid;
  }

  // 该窗口键是否对应一个已注册的 ArkTS Ability（AppWindowAdapter 的校验口径）。
  // 只有已注册的窗口键才能写进 bpcTargetWindow：不存在的键会让系统新建 Ability，
  // 并弹出 AbilityIdController 队列里的残留实例键 → 重复窗口 id → 崩溃（第三轮事故）。
  private isKnownWindowKey(wid: number): boolean {
    if (!(wid > 0)) {
      return false;
    }
    try {
      return Inject.getOrCreate(AbilityManager).getProxy(wid) !== undefined;
    } catch (eKnown) {
      return false;
    }
  }

  // 设置/刷新 launch ability——播控卡片点击时唤起"当前播放窗"（而不是 second-instance 拉起主窗）。
  // want 带 bpcLaunchTarget='player'：WebAbility.onNewWant 识别后调 focusPlayerWindowOnLaunch()
  // 激活播放窗并跳过 second-instance。
  // want 还带 bpcTargetWindow='browserN'：WebAbilityStage.onAcceptWant 直接把它作为实例键返回，
  // 系统就会把 onNewWant 交给播放窗对应的 Ability 并前置它的窗口，而不是落到"最后活跃"的
  // 主窗实例（第二轮播放窗最小化时卡片拉起主窗的根因）。
  // 刻意不写 want.parameters.instanceKey：AbilityIdController 的实例键队列
  // （cacheUniqueId/getUniqueId）只在 CPF 自身创建窗口链路里配对使用，外部启动往里塞键
  // 可能让后续无 xcomponentId 的 Ability 弹出陈旧键（窗口 id 撞车），不值当。
  // 当前无活跃播放窗（未上报 wid / 已关闭）时退回普通 want（主窗），保持默认行为。
  private async refreshLaunchAbility(): Promise<void> {
    if (this.session === undefined) {
      return;
    }
    const wid: number = this.activePlayerWindowId;
    const widKnown: boolean = this.isKnownWindowKey(wid);
    if (this.launchAbilitySet && this.launchAbilityWindowId === wid &&
      this.launchAbilityKnown === widKnown) {
      return;
    }
    try {
      const target: Want = {
        bundleName: this.selfBundleName(),
        abilityName: 'EntryAbility'
      };
      // 只有"窗口键已注册"才带目标参数；否则维持普通启动（主窗），绝不发不存在的窗口键。
      const usePlayer: boolean = wid > 0 && widKnown;
      if (usePlayer) {
        target.parameters = {
          'bpcLaunchTarget': 'player',
          'bpcTargetWindow': ConfigData.WINDOW_PREFIX + wid
        };
      }
      const agent: WantAgent = await wantAgent.getWantAgent({
        wants: [target],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      });
      await this.session.setLaunchAbility(agent);
      this.launchAbilitySet = true;
      this.launchAbilityWindowId = wid;
      this.launchAbilityKnown = widKnown;
      LogUtil.info(TAG, `setLaunchAbility ok (playerWid=${wid}, known=${widKnown}, ` +
        `bpcLaunchTarget=${usePlayer ? 'player' : 'none'}, ` +
        `bpcTargetWindow=${usePlayer ? (ConfigData.WINDOW_PREFIX + wid) : 'none'})`);
    } catch (err) {
      LogUtil.error(TAG, 'setLaunchAbility failed: ' + JSON.stringify(err));
    }
  }

  // 把指定播放窗拉到前台（AppWindowAdapter.activateWindow：showAbility；窗口最小化时先 restore）。
  private bringPlayerWindowToFront(wid: number, phase: string): void {
    try {
      const appWin: AppWindowAdapter = Inject.getOrCreate(AppWindowAdapter);
      appWin.activateWindow(wid);
      LogUtil.info(TAG, `session card launch[${phase}] -> activate player window id=${wid}`);
    } catch (err) {
      LogUtil.warn(TAG, `session card launch[${phase}] failed: ` + JSON.stringify(err));
    }
  }

  // WebAbility.onNewWant 调用：播控卡片点击（bpcLaunchTarget=player）时唤起当前播放窗。
  // 返回 true=已处理（调用方跳过 second-instance，避免拉起主窗）；false=无活跃播放窗，走默认路径。
  focusPlayerWindowOnLaunch(): boolean {
    const wid: number = this.activePlayerWindowId;
    if (wid <= 0) {
      return false;
    }
    if (!this.isKnownWindowKey(wid)) {
      // 窗口 id 尚未映射/对应 Ability 不存在：退回默认启动（可能是主窗），绝不激活不存在的窗口。
      LogUtil.warn(TAG, `session card launch -> player window id=${wid} has no ArkTS proxy, fallback`);
      return false;
    }
    // 立即拉一次；系统在 onNewWant 之后仍可能把主窗提到前台（第二轮实测约 5ms 后主窗
    // WINDOW_SHOWN / ACTIVE），再延迟兜底两次，确保最终停在前台播放窗。
    // activateWindow 幂等；若播放窗在这期间被关闭（activePlayerWindowId 变化）则放弃重试。
    this.bringPlayerWindowToFront(wid, 'now');
    if (this.focusLaunchTimer1 !== -1) {
      clearTimeout(this.focusLaunchTimer1);
    }
    if (this.focusLaunchTimer2 !== -1) {
      clearTimeout(this.focusLaunchTimer2);
    }
    this.focusLaunchTimer1 = setTimeout(() => {
      this.focusLaunchTimer1 = -1;
      if (this.activePlayerWindowId === wid) {
        this.bringPlayerWindowToFront(wid, 't+150ms');
      }
    }, 150);
    this.focusLaunchTimer2 = setTimeout(() => {
      this.focusLaunchTimer2 = -1;
      if (this.activePlayerWindowId === wid) {
        this.bringPlayerWindowToFront(wid, 't+450ms');
      }
    }, 450);
    return true;
  }

  // AppWindowAdapter.hideWindow(id) 调用：播放窗被关闭（Electron 关窗在 CPF 里是 hideAbility，
  // 页面实例仍在、隐藏后可能继续上报）。此时释放播控中心内容（销毁 AVSession 会话），
  // 并记住该 wid 忽略其后续上报，直到该窗口重新显示（onWindowShown）或再次被唤起。
  onWindowHidden(id: number): void {
    // id 来自 AppWindowAdapter（窗口键 browserN 的数字，如 4）；activePlayerWindowId 已映射为同口径；
    // 若仍是未映射的系统窗口 id（如 611），再解析一次做兜底匹配。
    let matched: boolean = (this.activePlayerWindowId === id);
    if (!matched && this.activePlayerWindowId > 0) {
      matched = (this.resolveWindowKey(this.activePlayerWindowId) === id);
    }
    if (!matched) {
      return;
    }
    LogUtil.info(TAG, `player window id=${id} hidden/closed -> release AVSession content`);
    try {
      QuickBarProgress.onPlayerClosed();
    } catch (eQbC) {
    }
    this.hiddenPlayerWindowId = id;
    this.activePlayerWindowId = 0;
    this.lastActiveIid = '';
    this.lastMetaSig = '';
    this.lastPlayState = false;
    this.lastSentState = undefined;
    this.lastSentElapsedMs = 0;
    this.lastSentUpdateTimeMs = 0;
    this.lastSentSpeed = 1;
    this.launchAbilityWindowId = -1;
    // fix(avsession-owner v1): 若此刻正有 createSessionOnce 在飞（首帧 status 触发的），代次 +1 让它
    // 回来后自行丢弃刚建好的会话，避免已隐藏窗口还留下活跃卡片。
    this.sessionGen++;
    // fix(avsession-release v2, 2026-12-26): 恢复 12-23 的「关窗立即释放播控中心」语义：destroy 会话
    // （r33 的 deactivate 保留会话会让卡片不立即消失——主人反馈）。抢建源 Chromium SystemMediaControls
    // 已由 CmdArgsHelper 的 --disable-features=HardwareMediaKeyHandling,MediaSessionService 关掉
    //（r33 日志实证 system_media_controls/OH_AVSession_Create/not broker uid 全 0）。
    this.destroySession().catch(() => {
    });
    // fix(tray-state v5): 关窗当帧就把托盘三项收掉（原来要等下一次 /share/page 心跳 ~5s；有直播窗时仍保持）
    this.refreshTrayPlayerState();
  }

  // AppWindowAdapter.showWindow(id) 调用：窗口重新显示 → 解除对该 wid 的忽略，
  // 下一次状态上报会重建 AVSession（launchAbility 随新的 wid 重新设置）。
  onWindowShown(id: number): void {
    if (this.hiddenPlayerWindowId === id) {
      this.hiddenPlayerWindowId = 0;
      LogUtil.info(TAG, `player window id=${id} shown again -> accept media status`);
    }
    // fix(tray-state v5): 重开播放窗当帧就刷新托盘三项（原来要等下一次 /share/page 心跳，最长 ~5s）
    this.refreshTrayPlayerState();
  }

  // fix(tray-state v5, 2026-12-26): 托盘三项（播放/暂停、小窗、静音）的显隐计算统一入口。
  // ignorePlayerPage = 播放窗被隐藏（关窗后）→ player.html 不算；冷启动预载空白页由
  // ShareMetaService.isRealPlayerUrl 按「URL 是否带媒体标识参数」剔除（B站给预载页加了 isWindowNewOpen=true）。
  private refreshTrayPlayerState(): void {
    try {
      Inject.getOrCreate(StatusBarManagerAdapter).updateMenuForPlayerState(
        ShareMetaService.hasPlayerWindow(this.isPlayerWindowHidden()));
    } catch (eTray) {
    }
  }

  // fix(tray-state v2, 2026-12-24): 播控中心的「播放窗是否已关闭/隐藏」判定（onWindowHidden 置位、
  // onWindowShown 清除）——托盘三项的显隐与播控中心共用同一判定，避免关闭播放窗后页面实例
  // 仍存活（hideAbility、visibilityState 不变）继续心跳导致托盘三项不消失。
  isPlayerWindowHidden(): boolean {
    return this.hiddenPlayerWindowId > 0;
  }

  // fix(min-close v1, 2026-12-27 / r41): 该窗口键是否为已知真实播放窗（用于最小化关窗补 hideAbility）
  isKnownPlayerWindow(id: number): boolean {
    return this.knownPlayerWindows.has(id);
  }

  private enqueueCommand(cmd: string): void {
    this.cmdSeq += 1;
    const item: CommandItem = { id: this.cmdSeq, cmd: cmd };
    this.recentCommands.push(item);
    if (this.recentCommands.length > CMD_HISTORY_MAX) {
      this.recentCommands.shift();
    }
    LogUtil.info(TAG, `enqueue command #${item.id}: ${cmd} (target=${this.lastActiveIid !== '' ? this.lastActiveIid : 'any'})`);
    // 长轮询——命令到达时立即唤醒全部挂起请求(转译延迟从 ≤1s 降至 ~0ms)
    this.flushWaiters();
  }

  // feat(quickbar-task): 快捷栏右键菜单「暂停 / 继续」的入口（QuickBarTasks.handleAction 调用）。
  // 直接用 AVSession 侧维护的 lastPlayState 判断该发哪条命令，不额外探测 video 元素。
  togglePlayFromQuickBar(): void {
    const cmd: string = this.lastPlayState ? 'pause' : 'play';
    LogUtil.info(TAG, 'quick bar toggle -> ' + cmd + ' (playing=' + this.lastPlayState + ')');
    this.enqueueCommand(cmd);
  }

  // feat(quickbar-task): 快捷栏右键菜单「首页/动态/历史/稍后再看」跳转入口。
  // 命令走现成的 /media/commands 长轮询通道；preload 的 execCommand 收到 nav:<hash> 后
  // 只在主窗（pathname 含 index.html）执行 location.hash = '#/' + hash。
  navigateToPage(hash: string): void {
    LogUtil.info(TAG, 'quick bar navigate -> ' + hash);
    this.enqueueCommand('nav:' + hash);
  }

  private async handleMediaStatus(payload: MediaStatusPayload): Promise<void> {
    try {
      const urlEarly: string = payload.url !== undefined ? payload.url : '';
      const topEarly: string = payload.top !== undefined ? payload.top : '';
      // 窗口 id（>0 有效）：preload 报系统窗口 id（如 611），这里映射成窗口键 browserN 的数字（如 4）。
      const widRaw: number = payload.wid !== undefined ? payload.wid : 0;
      const widVal: number = this.resolveWindowKey(widRaw);
      // 播控元数据是全局单例（整个应用只有一个 AVSession），谁最后上报谁赢。
      // fix(main-preview v1, 2026-12-26): 主窗（index.html#/page/…，含搜索页）里 hover 预览用的 <video> 也会走
      // 媒体桥，必须挡在播控之外。搜索页预览 video 的 ownerDocument URL 不含 index.html → 只判 url 漏过，
      // 20:47 日志出现 title=搜索-哔哩哔哩 的 status → 建了主窗 AVSession（卡片点击激活主窗 id=1）。
      // 三重判定：video 文档 URL / 本窗顶层 URL 含 index.html，或窗口键=1（主窗 browser1）。
      const isShellWin: boolean = MediaSessionAdapter.isShellUrl(urlEarly) ||
        MediaSessionAdapter.isShellUrl(topEarly) || widVal === 1;
      // fix(min-close v1, 2026-12-27 / r41): 记录真实播放窗（player.html，非主窗）的窗口键
      if (!isShellWin && widVal > 0 &&
        (urlEarly.indexOf('player.html') >= 0 || topEarly.indexOf('player.html') >= 0)) {
        this.knownPlayerWindows.add(widVal);
      }
      const titleRaw: string | undefined = payload.title;
      const title: string = (titleRaw !== undefined && titleRaw.length > 0) ? titleRaw : '哔哩哔哩';
      LogUtil.info(TAG, `status received: state=${payload.state ?? 'unknown'}, iid=${payload.iid ?? ''}, ` +
        `title=${title}, pos=${payload.position ?? 0}, ` +
        `cover=${payload.cover !== undefined && payload.cover.length > 0 ? '1' : '0'}, ` +
        `wid=${widRaw}${widVal !== widRaw ? ('->' + widVal) : ''}, eid=${payload.eid ?? 0}` +
        (isShellWin ? ', shell=1(skip-avsession)' : '') +
        `, url=${urlEarly.substring(0, 120)}, top=${topEarly.substring(0, 120)}`);
      // feat(share-card): 分享元数据服务预热（视频 view 接口 + 封面 + b23 短链）——
      // 全部在碰一碰回调之外完成，回调里只读缓存（3 秒铁律）。
      try {
        const urlNow: string = urlEarly;
        const curUrl: string | undefined = AppStorage.get<string>('mediaCurUrl');
        const curStr: string = curUrl !== undefined ? curUrl : '';
        const newIsVideo: boolean = urlNow.indexOf('BV') >= 0 || urlNow.indexOf('player.html') >= 0;
        const curIsVideo: boolean = curStr.indexOf('BV') >= 0 || curStr.indexOf('player.html') >= 0;
        if (newIsVideo || !curIsVideo) {
          AppStorage.setOrCreate('mediaCurTitle', titleRaw !== undefined ? titleRaw : '');
          AppStorage.setOrCreate('mediaCurUrl', urlNow);
        }
        ShareMetaService.onMediaStatus(urlNow, titleRaw !== undefined ? titleRaw : '',
          payload.cover !== undefined ? payload.cover : '',
          payload.iid !== undefined ? payload.iid : '');
      } catch (eSm) {
      }
      // 主窗预览 video 到此为止——不碰元数据/播放状态/命令目标。
      if (isShellWin) {
        return;
      }
      // 已关闭（隐藏）的播放窗仍可能继续上报（页面未销毁）：重新显示前忽略，避免播控内容被建回来。
      if (widVal > 0 && widVal === this.hiddenPlayerWindowId) {
        return;
      }
      // feat(quickbar): Dock 图标观看进度（播放窗媒体状态；暂停也更新为 PAUSED）
      try {
        // buffering 也算播放意图（Dock 进度条别在缓冲时闪成暂停态）
        QuickBarProgress.update(payload.position ?? 0, payload.duration ?? 0,
          payload.state === 'playing' || payload.state === 'buffering');
      } catch (eQbU) {
      }
      if (widVal > 0) {
        this.activePlayerWindowId = widVal;
      }
      // 记录活跃实例(命令目标)
      const iidVal: string | undefined = payload.iid;
      if (iidVal !== undefined && iidVal.length > 0) {
        // fix(share-v4): 新媒体实例出现(新窗口桥首报) → 通知分享适配器重新枚举本应用窗口并补注册
        if (iidVal !== this.lastActiveIid) {
          try {
            Inject.get(ContinuationShareAdapter).notifyWindowMaybeChanged();
          } catch (eShareWin) {
          }
        }
        this.lastActiveIid = iidVal;
      }
      await this.ensureSession();
      if (this.session === undefined) {
        return;
      }
      // wid 可能比首个 status 晚到：每次 status 都按需刷新 launchAbility 的 target 窗口。
      await this.refreshLaunchAbility();

      const durationSec: number = payload.duration ?? 0;
      const positionSec: number = payload.position ?? 0;
      // fix(progress-sync v1, 2026-12-26): preload 新增 state='buffering' / rate / ev 字段。
      // 旧 preload 只有 playing/paused，缺省按 paused 处理。
      const stateStr: string = payload.state !== undefined ? payload.state : 'paused';
      const isBuffering: boolean = stateStr === 'buffering';
      const playing: boolean = stateStr === 'playing' || stateStr === 'buffering';
      const evStr: string = payload.ev !== undefined ? payload.ev : '';
      let rateRaw: number = 1;
      if (payload.rate !== undefined && !isNaN(payload.rate) && payload.rate > 0 && payload.rate < 10) {
        rateRaw = payload.rate;
      }
      // fix(avsession-owner v1): preload 改为上报页面的 mediaSession.metadata.artist（B 站给了 UP 名），
      // 不再硬编码 '哔哩哔哩'；兼容旧 preload 传来的占位值直接丢弃。
      let artistStr: string = payload.artist !== undefined ? payload.artist.trim() : '';
      if (artistStr === '哔哩哔哩' || artistStr.toLowerCase() === 'bilibili') {
        artistStr = '';
      }
      const coverRaw: string = payload.cover !== undefined ? payload.cover : '';
      const hasPrevF: boolean = payload.hasPrev === true;
      const hasNextF: boolean = payload.hasNext === true;
      const bvid: string = MediaSessionAdapter.extractBvid(urlEarly);
      const liveId: string = bvid.length === 0 ? MediaSessionAdapter.extractLiveId(urlEarly) : '';
      // 封面文件的 tag（视频= bvid，直播= 'live'+roomId），用于 assetId
      const coverTag: string = bvid.length > 0 ? bvid : (liveId.length > 0 ? ('live' + liveId) : '');
      // 封面源优先级：网页上报的 artwork URL（实测基本拿不到）→ 壳层按 tag 调接口取图（主路径）
      const coverSrc: string = coverRaw.length > 0 ? coverRaw : (coverTag.length > 0 ? ('api:' + coverTag) : '');
      const metaSig: string = title + '|' + coverSrc + '|' + Math.round(durationSec) + '|' +
        artistStr + (hasPrevF ? '|p' : '') + (hasNextF ? '|n' : '');
      if (metaSig !== this.lastMetaSig) {
        this.lastMetaSig = metaSig;
        // 快照：封面晚到时要用同一份字段重投（见 setCoverPixel → applyMetadata）
        this.metaTitle = title;
        // 作者名优先用已解析到的官方名字（换视频/切回同一内容时不用等接口再闪回应用名）
        const cachedArtist: string | undefined = this.coverArtistCache.get(coverTag);
        this.metaArtist = artistStr.length > 0 ? artistStr :
          (cachedArtist !== undefined ? cachedArtist : '');
        this.metaDuration = durationSec;
        this.metaHasPrev = hasPrevF;
        this.metaHasNext = hasNextF;
        this.metaIid = payload.iid !== undefined ? payload.iid : '';
        this.metaTag = coverTag;
        this.metaCoverSrc = coverSrc;
        // 换视频（封面源变了）→ 先撤掉旧图。否则新封面解码完之前，
        // 播控卡片会显示"新标题 + 上一个视频的封面"，比暂时没图更误导。
        if (coverSrc !== this.coverKey) {
          this.dropCoverPixel();
        }
        this.applyMetadata();
      }
      // 封面异步解析：不在状态上报路径上等网络/解码（否则 5s 的上报节流会被撑爆）
      if (coverSrc.length > 0 && coverSrc !== this.coverKey && coverSrc !== this.coverPendingKey) {
        this.requestCover(coverSrc, coverTag, false);
      }

      // fix(progress-sync v1, 2026-12-26): 按华为 AVSession 规范（《音视频播控问题定位》+《基础播控》）：
      //   · 只在播放状态 / 播放位置 / 倍速变化时更新 AVPlaybackState（否则系统进度计算错误：
      //     原来每 5s 周期重发 → 播控中心 ~10s 跳一次、seek 后仍显示旧进度）；
      //   · 必须带 speed（PLAY/PAUSE=实际倍速，BUFFERING=0），播控中心用 elapsedTime+updateTime+speed 自行推进；
      //   · 缓冲/seek 中上报 PLAYBACK_STATE_BUFFERING，播控中心停止走进度；
      //   · 应用内/播控中心 seek 完成（ev='seeked'）→ 立即投「调节完毕」的状态与进度。
      const nowMs: number = Date.now();
      const posMs: number = Math.round(positionSec * 1000);
      // fix(avsession-buffering v1, 2026-12-26): 本机 AVSession 服务拒绝 setAVPlaybackState(state=PLAYBACK_STATE_BUFFERING)：
      // 20:41 日志 `[SetAVPlaybackState]state not valid` + 401（8 次，全部紧跟 state=buffering 的上报；BUFFERING 从未成功）。
      // 文档（AVSession FAQ）确实推荐 BUFFERING + speed 0，但设备实现不认 → 首次 401 后置 bufferingStateBlocked，
      // 之后缓冲按「PLAY（播放中）/PAUSE」上报（进度条随时长外推，退回 r33 语义），不再每缓冲一次刷一条 401。
      const wantBuffering: boolean = isBuffering && !this.bufferingStateBlocked;
      let avState: AVSessionManager.PlaybackState = AVSessionManager.PlaybackState.PLAYBACK_STATE_PLAY;
      if (wantBuffering) {
        avState = AVSessionManager.PlaybackState.PLAYBACK_STATE_BUFFERING;
      } else if (!playing) {
        avState = AVSessionManager.PlaybackState.PLAYBACK_STATE_PAUSE;
      }
      const speedToSend: number = wantBuffering ? 0 : rateRaw;
      const stateOrSpeedChanged: boolean = (this.lastSentState !== avState) || (this.lastSentSpeed !== speedToSend);
      let needSend: boolean = stateOrSpeedChanged || this.lastSentState === undefined;
      let reason: string = stateOrSpeedChanged ? 'state/speed' : 'init';
      if (!needSend) {
        // 位置是否偏离系统按上次 speed 外推的位置（>2s 视为跳变/漂移）
        let expectedMs: number = this.lastSentElapsedMs;
        if (this.lastSentState === AVSessionManager.PlaybackState.PLAYBACK_STATE_PLAY && this.lastSentSpeed > 0) {
          expectedMs = this.lastSentElapsedMs + (nowMs - this.lastSentUpdateTimeMs) * this.lastSentSpeed;
        }
        const posDiff: number = Math.abs(posMs - expectedMs);
        const forceEv: boolean = evStr === 'seeked' || evStr === 'seeking' || evStr === 'ratechange' ||
          evStr === 'play' || evStr === 'pause' || evStr === 'playing' || evStr === 'ended';
        if (forceEv) {
          needSend = true;
          reason = 'ev:' + evStr;
        } else if (posDiff > 2000) {
          needSend = true;
          reason = 'pos-drift:' + Math.round(posDiff);
        }
      }
      // lastPlayState 供快捷栏右键「暂停/继续」判断（buffering 也算播放意图）
      this.lastPlayState = playing;
      if (needSend) {
        this.lastSentState = avState;
        this.lastSentElapsedMs = posMs;
        this.lastSentUpdateTimeMs = nowMs;
        this.lastSentSpeed = speedToSend;
        try {
          await this.session.setAVPlaybackState({
            state: avState,
            speed: speedToSend,
            position: {
              elapsedTime: posMs,
              updateTime: nowMs
            }
          });
          const avStateName: string = avState === AVSessionManager.PlaybackState.PLAYBACK_STATE_BUFFERING ? 'BUFFERING' :
            (avState === AVSessionManager.PlaybackState.PLAYBACK_STATE_PLAY ? 'PLAY' : 'PAUSE');
          LogUtil.info(TAG, `setAVPlaybackState ok: state=${avStateName}, ` +
            `speed=${speedToSend}, pos=${Math.round(positionSec)}s, ev=${evStr}, why=${reason}`);
        } catch (stateErr) {
          LogUtil.error(TAG, 'setAVPlaybackState failed: ' + JSON.stringify(stateErr));
          if (avState === AVSessionManager.PlaybackState.PLAYBACK_STATE_BUFFERING) {
            // 设备不支持 BUFFERING 状态 → 记住，之后缓冲改用 PLAY/PAUSE 上报（避免每次缓冲刷 401）
            this.bufferingStateBlocked = true;
            LogUtil.warn(TAG, 'PLAYBACK_STATE_BUFFERING rejected by device; fallback to PLAY/PAUSE reporting');
          }
        }
      }
    } catch (err) {
      LogUtil.error(TAG, 'handleMediaStatus failed: ' + JSON.stringify(err));
    }
  }

  // ==================== 播控封面 ====================

  // 主窗壳页面（index.html#/page/…）：页面里的 <video> 都是 hover 预览，不是"正在看的视频"
  private static isShellUrl(url: string): boolean {
    if (url.length === 0) {
      return false;
    }
    if (url.indexOf('player.html') >= 0) {
      return false;   // 播放窗（视频/番剧/影视都在这里播）
    }
    return url.indexOf('index.html') >= 0;
  }

  private static extractBvid(url: string): string {
    try {
      const m = /BV[0-9A-Za-z]{10}/.exec(url);
      if (m !== null) {
        return m[0];
      }
    } catch (e) {
    }
    return '';
  }

  // 直播间 id（live.bilibili.com/<id>，也覆盖 /desktop|blanc|h5/<id> 形态）
  private static extractLiveId(url: string): string {
    try {
      const m = /live\.bilibili\.com\/(?:desktop\/|blanc\/|h5\/)?(\d+)/.exec(url);
      if (m !== null) {
        return m[1];
      }
    } catch (e) {
    }
    return '';
  }

  // 统一出口：用当前快照 + 当前封面投一次 AVMetadata。
  // 空字段一律不带（官方对 AVMetadata 做强类型校验，空值/非法值抛 401 并中断后续调用链）。
  private async applyMetadata(): Promise<void> {
    if (this.session === undefined) {
      return;
    }
    try {
      const metadata: AVSessionManager.AVMetadata = {
        // assetId 按内容变化（官方语义：唯一标识当前媒体）。
        assetId: 'bili:' + (this.metaTag.length > 0 ? this.metaTag : 'current'),
        title: this.metaTitle
      };
      if (this.metaArtist.length > 0) {
        metadata.artist = this.metaArtist;
      }
      if (this.metaDuration > 0) {
        metadata.duration = Math.round(this.metaDuration * 1000);
      }
      // 关键：传 PixelMap（不是 url）。系统播控进程只认这个。
      const pmNow: image.PixelMap | undefined = this.coverPixel;
      if (pmNow !== undefined) {
        metadata.mediaImage = pmNow;
      }
      const iidTag: string = this.metaIid.length > 0 ? this.metaIid : 'x';
      if (this.metaHasPrev) {
        metadata.previousAssetId = 'bilibili-prev-' + iidTag;
      }
      if (this.metaHasNext) {
        metadata.nextAssetId = 'bilibili-next-' + iidTag;
      }
      await this.session.setAVMetadata(metadata);
      LogUtil.info(TAG, `setAVMetadata ok: title=${this.metaTitle}, cover=` +
        `${this.coverPixel !== undefined ? ('pixel:' + this.coverKey) : 'none'}, dur=${Math.round(this.metaDuration)}s`);
    } catch (metaErr) {
      LogUtil.error(TAG, 'setAVMetadata failed: ' + JSON.stringify(metaErr));
    }
  }

  // 发起封面解析（异步、去重、失败静默——封面不该影响播控主功能）
  private requestCover(src: string, tag: string, force: boolean): void {
    if (src.length === 0 || this.session === undefined) {
      return;
    }
    if (src === this.coverKey || src === this.coverPendingKey) {
      return;
    }
    const now = Date.now();
    // 重试节流：同一个源 1.5s 内不重复拉
    if (!force && src === this.coverTrySrc && now - this.coverTryAt < 1500) {
      return;
    }
    this.coverTrySrc = src;
    this.coverTryAt = now;
    this.coverPendingKey = src;
    this.resolveCover(src, tag).then((pm: image.PixelMap | undefined) => {
      if (this.coverPendingKey === src) {
        this.coverPendingKey = '';
      }
      if (pm === undefined) {
        return;
      }
      this.setCoverPixel(src, pm);
    }).catch((err: Error) => {
      if (this.coverPendingKey === src) {
        this.coverPendingKey = '';
      }
      LogUtil.warn(TAG, 'requestCover failed: ' + JSON.stringify(err));
    });
  }

  // 撤掉当前封面（换视频时用）。延迟释放：系统侧可能还在读这张 PixelMap。
  private dropCoverPixel(): void {
    const old: image.PixelMap | undefined = this.coverPixel;
    this.coverPixel = undefined;
    this.coverKey = '';
    if (old !== undefined) {
      setTimeout(() => {
        try {
          old.release().catch(() => {
          });
        } catch (eOld) {
        }
      }, 2000);
    }
  }

  private setCoverPixel(src: string, pm: image.PixelMap): void {
    // fix(cover-race v1, 2026-12-26): 会话已销毁（关窗/隐藏）时在飞的封面解码结果直接丢弃并释放，
    // 否则写回 coverPixel 后 applyMetadata 因 session===undefined 直接 return，这张 PixelMap 无人释放。
    if (this.session === undefined) {
      try {
        pm.release().catch(() => {
        });
      } catch (eNoSess) {
      }
      return;
    }
    // 过期结果（期间已经换了视频/换了封面源）→ 直接丢弃，别让旧封面盖上去
    if (this.metaCoverSrc.length > 0 && src !== this.metaCoverSrc) {
      try {
        pm.release().catch(() => {
        });
      } catch (eStale) {
      }
      return;
    }
    if (src === this.coverKey && this.coverPixel !== undefined) {
      // 并发重复到达 → 丢弃新的，保留已在用的那份
      try {
        pm.release().catch(() => {
        });
      } catch (eR) {
      }
      return;
    }
    const old: image.PixelMap | undefined = this.coverPixel;
    this.coverPixel = pm;
    this.coverKey = src;
    // 封面变了 → 用同一份快照重投元数据（标题等保持不变）
    this.applyMetadata();
    if (old !== undefined) {
      // 系统侧可能还在读，延迟释放，避免 use-after-release
      setTimeout(() => {
        try {
          old.release().catch(() => {
          });
        } catch (eOld) {
        }
      }, 5000);
    }
  }

  // 封面源 → PixelMap。支持：file:// 或绝对路径 / http(s) 图片地址
  private async resolveCover(src: string, tag: string): Promise<image.PixelMap | undefined> {
    if (src.indexOf('api:') === 0) {
      // feat(avcover-api): 网页侧没给封面时按 tag 调官方接口取图
      return await this.resolveApiCover(tag);
    }
    if (src.indexOf('file://') === 0) {
      // file://<bundle>/data/storage/el2/base/files/… → 取其后的绝对路径
      const idx = src.indexOf('/data/');
      if (idx < 0) {
        return undefined;
      }
      return await this.decodeCoverFile(src.substring(idx), src);
    }
    // 协议相对地址（//i0.hdslb.com/...）必须先于绝对路径分支处理：
    // 旧壳把它当本地文件解码（永远失败），这里按 https 远端图处理。
    let url: string = src;
    if (url.indexOf('//') === 0) {
      url = 'https:' + url;
    } else if (url.indexOf('http://') === 0) {
      url = 'https://' + url.substring(7);
    }
    if (url.indexOf('/') === 0) {
      return await this.decodeCoverFile(url, src);
    }
    const buf = await this.downloadCover(url);
    if (buf === undefined) {
      return undefined;
    }
    return await this.decodeCoverBuffer(buf, src);
  }

  // fix(avsession-owner v1, 2026-12-26): 记住某 tag 的作者名并投给当前会话（只在仍是当前内容时生效）。
  private rememberArtist(tag: string, name: string): void {
    if (name.length === 0) {
      return;
    }
    if (this.coverArtistCache.size >= 200) {
      this.coverArtistCache.clear();
    }
    this.coverArtistCache.set(tag, name);
    this.applyArtistIfCurrent(tag, name);
  }

  private applyArtistIfCurrent(tag: string, name: string): void {
    if (name.length === 0 || tag !== this.metaTag) {
      return;
    }
    if (this.metaArtist === name) {
      return;
    }
    this.metaArtist = name;
    LogUtil.info(TAG, `artist resolved: ${name} <- ${tag}`);
    this.applyMetadata();
  }

  // feat(avcover-api): 按 tag 取封面图（B 站官方公开接口）
  //   视频 (bvid):   https://api.bilibili.com/x/web-interface/view?bvid=<bvid> → data.pic
  //   直播 (live<id>): https://api.live.bilibili.com/room/v1/Room/get_info?room_id=<id>
  //                    → data.user_cover（为空退 data.keyframe）
  // 结果缓存 tag→图 URL；取图/解码失败返回 undefined（下次状态上报会重试）。
  private async resolveApiCover(tag: string): Promise<image.PixelMap | undefined> {
    let pic: string = '';
    const cached: string | undefined = this.coverPicCache.get(tag);
    if (cached !== undefined) {
      pic = cached;
      const cachedArtist: string | undefined = this.coverArtistCache.get(tag);
      if (cachedArtist !== undefined) {
        this.applyArtistIfCurrent(tag, cachedArtist);
      }
    } else {
      if (tag.indexOf('BV') === 0) {
        const text: string = await this.getText('https://api.bilibili.com/x/web-interface/view?bvid=' + tag);
        if (text.length > 0) {
          try {
            const resp: ViewResp = JSON.parse(text) as ViewResp;
            if (resp.code === 0 && resp.data !== undefined && resp.data.pic !== undefined) {
              pic = resp.data.pic;
            } else {
              LogUtil.warn(TAG, `view api code=${resp.code ?? -1} for ${tag}`);
            }
            // fix(avsession-owner v1): UP 主名（播控卡片作者栏）
            if (resp.code === 0 && resp.data !== undefined && resp.data.owner !== undefined &&
              resp.data.owner.name !== undefined && resp.data.owner.name.length > 0) {
              this.rememberArtist(tag, resp.data.owner.name);
            }
          } catch (eJson) {
            LogUtil.warn(TAG, 'view api json failed: ' + JSON.stringify(eJson));
          }
        }
      } else if (tag.indexOf('live') === 0) {
        const roomId: string = tag.substring(4);
        const text: string = await this.getText('https://api.live.bilibili.com/room/v1/Room/get_info?room_id=' + roomId);
        let anchorUid: number = 0;
        if (text.length > 0) {
          try {
            const resp: LiveResp = JSON.parse(text) as LiveResp;
            if (resp.code === 0 && resp.data !== undefined) {
              if (resp.data.user_cover !== undefined && resp.data.user_cover.length > 0) {
                pic = resp.data.user_cover;
              } else if (resp.data.keyframe !== undefined) {
                pic = resp.data.keyframe;
              }
              if (resp.data.uid !== undefined && resp.data.uid > 0) {
                anchorUid = resp.data.uid;
              }
            } else {
              LogUtil.warn(TAG, `live api code=${resp.code ?? -1} for ${tag}`);
            }
          } catch (eJson) {
            LogUtil.warn(TAG, 'live api json failed: ' + JSON.stringify(eJson));
          }
        }
        // fix(avsession-owner v1): 直播间作者 = 主播名（get_info 只给 uid，再查 get_anchor_in_room）
        if (anchorUid > 0) {
          try {
            const at = await this.getText(
              'https://api.live.bilibili.com/live_user/v1/UserInfo/get_anchor_in_room?roomid=' + roomId);
            if (at.length > 0) {
              const ar: LiveAnchorResp = JSON.parse(at) as LiveAnchorResp;
              if (ar.code === 0 && ar.data !== undefined && ar.data.info !== undefined &&
                ar.data.info.uname !== undefined && ar.data.info.uname.length > 0) {
                this.rememberArtist(tag, ar.data.info.uname);
              }
            }
          } catch (eAnchor) {
            LogUtil.warn(TAG, 'anchor api failed: ' + JSON.stringify(eAnchor));
          }
        }
      }
      if (pic.length > 0) {
        if (pic.indexOf('//') === 0) {
          pic = 'https:' + pic;
        } else if (pic.indexOf('http://') === 0) {
          pic = 'https://' + pic.substring(7);
        }
        // fix(cover-race v1): 封面 URL 缓存加容量上限（原来只看过的 bvid/直播房永久留一条）
        if (this.coverPicCache.size >= 200) {
          this.coverPicCache.clear();
        }
        this.coverPicCache.set(tag, pic);
        LogUtil.info(TAG, `cover api ok: tag=${tag}, pic=${pic.substring(0, 90)}`);
      }
    }
    if (pic.length === 0) {
      return undefined;
    }
    const buf: ArrayBuffer | undefined = await this.downloadCover(pic);
    if (buf === undefined) {
      return undefined;
    }
    return await this.decodeCoverBuffer(buf, 'api:' + tag);
  }

  // 取文本接口（带 Referer/UA，超时 5s/8s；失败返回空串）
  private async getText(url: string): Promise<string> {
    let req: http.HttpRequest | undefined = undefined;
    try {
      req = http.createHttp();
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 5000,
        readTimeout: 8000,
        header: {
          'User-Agent': 'Mozilla/5.0 (HarmonyOS) bilibili-electron',
          'Referer': 'https://www.bilibili.com/'
        }
      };
      const resp: http.HttpResponse = await req.request(url, options);
      if (resp.responseCode !== 200 || resp.result === undefined) {
        LogUtil.warn(TAG, 'cover api http ' + resp.responseCode + ' for ' + url.substring(0, 90));
        return '';
      }
      return String(resp.result);
    } catch (e) {
      LogUtil.warn(TAG, 'cover api request failed: ' + JSON.stringify(e));
      return '';
    } finally {
      if (req !== undefined) {
        try {
          req.destroy();
        } catch (eD) {
        }
      }
    }
  }

  private async downloadCover(url: string): Promise<ArrayBuffer | undefined> {
    let req: http.HttpRequest | undefined = undefined;
    try {
      req = http.createHttp();
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 5000,
        readTimeout: 8000,
        header: {
          'User-Agent': 'Mozilla/5.0 (HarmonyOS) bilibili-electron',
          'Referer': 'https://www.bilibili.com/'
        }
      };
      const resp: http.HttpResponse = await req.request(url, options);
      if (resp.responseCode !== 200 || resp.result === undefined) {
        LogUtil.warn(TAG, 'cover http ' + resp.responseCode + ' for ' + url.substring(0, 90));
        return undefined;
      }
      return resp.result as ArrayBuffer;
    } catch (e) {
      LogUtil.warn(TAG, 'cover download failed: ' + JSON.stringify(e));
      return undefined;
    } finally {
      if (req !== undefined) {
        try {
          req.destroy();
        } catch (eD) {
        }
      }
    }
  }

  private async decodeCoverBuffer(buf: ArrayBuffer, tag: string): Promise<image.PixelMap | undefined> {
    let src: image.ImageSource | undefined = undefined;
    try {
      src = image.createImageSource(buf);
      return await this.scaleToPixel(src, tag);
    } catch (e) {
      LogUtil.warn(TAG, 'decode cover buffer failed: ' + JSON.stringify(e));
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

  private async decodeCoverFile(path: string, tag: string): Promise<image.PixelMap | undefined> {
    let file: fileIo.File | undefined = undefined;
    let src: image.ImageSource | undefined = undefined;
    try {
      file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      src = image.createImageSource(file.fd);
      return await this.scaleToPixel(src, tag);
    } catch (e) {
      LogUtil.warn(TAG, 'decode cover file failed: ' + JSON.stringify(e));
      return undefined;
    } finally {
      if (src !== undefined) {
        try {
          await src.release();
        } catch (eS) {
        }
      }
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (eF) {
        }
      }
    }
  }

  // 等比缩到长边 ≤800（官方播控模板：方形 800×800 上限 / 视频横向 16:9，超出由系统再裁切），
  // 统一 RGBA_8888 —— 避免把 4K 原图整块塞进 IPC。
  private async scaleToPixel(src: image.ImageSource, tag: string): Promise<image.PixelMap | undefined> {
    const info: image.ImageInfo = await src.getImageInfo();
    const sw: number = info.size.width;
    const sh: number = info.size.height;
    if (sw <= 0 || sh <= 0) {
      return undefined;
    }
    let tw: number = sw;
    let th: number = sh;
    const maxSide: number = 800;
    if (sw > maxSide || sh > maxSide) {
      const scale: number = Math.min(maxSide / sw, maxSide / sh);
      tw = Math.round(sw * scale);
      th = Math.round(sh * scale);
    }
    const dec: image.DecodingOptions = {
      desiredSize: { width: tw, height: th },
      desiredPixelFormat: image.PixelMapFormat.RGBA_8888
    };
    const pm: image.PixelMap = await src.createPixelMap(dec);
    LogUtil.info(TAG, `cover decoded: ${sw}x${sh} -> ${tw}x${th} <- ${tag.substring(0, 90)}`);
    return pm;
  }

  private async destroySession(): Promise<void> {
    const oldSession: AVSessionManager.AVSession | undefined = this.session;
    if (oldSession === undefined) {
      return;
    }
    // fix(session-race v1, 2026-12-25): 先置空 + 代次自增再 await destroy——
    // 期间到达的 status 不会再打在已销毁的会话上；在飞创建的 createSessionOnce 回来发现代次变了会自行丢弃。
    this.sessionGen++;
    this.session = undefined;
    this.launchAbilitySet = false;
    // 会话没了，封面也释放；元数据签名与播放状态快照清空，下次重建时会重投
    this.lastMetaSig = '';
    this.lastPlayState = false;
    this.lastSentState = undefined;
    this.lastSentElapsedMs = 0;
    this.lastSentUpdateTimeMs = 0;
    this.lastSentSpeed = 1;
    this.coverKey = '';
    this.coverPendingKey = '';
    const pmOld: image.PixelMap | undefined = this.coverPixel;
    this.coverPixel = undefined;
    try {
      await oldSession.destroy();
    } catch (err) {
      LogUtil.warn(TAG, 'destroy session failed: ' + JSON.stringify(err));
    }
    if (pmOld !== undefined) {
      try {
        await pmOld.release();
      } catch (ePm) {
      }
    }
  }

  // ==================== 本地 HTTP server (keep-alive) ====================

  private startHttpServer(): void {
    // API 24 起 TCPSocketServer 经工厂方法创建(类本身不再直接导出)
    const server = socket.constructTCPSocketServerInstance();
    this.tcpServer = server;
    // 按分身索引错开端口段（主应用 23333，分身 N = 23333 + N*10）。
    // 段内仍保留 PORT_RETRY 次 +1 重试：端口被系统占用时不至于整套失联。
    const basePort: number = LISTEN_PORT + this.appIndex * APPCLONE_PORT_STEP;
    LogUtil.info(TAG, `app clone: index=${this.appIndex}, basePort=${basePort}, ` +
      `filesDir=${this.context !== undefined ? this.context.filesDir : 'unknown'}`);
    this.tryListen(server, basePort, PORT_RETRY);
  }

  private tryListen(server: socket.TCPSocketServer, port: number, retry: number): void {
    // 使用 promise 形态的 listen(callback 形态返回 void,不可链式 .catch)
    server.listen({ address: '127.0.0.1', port: port, family: 1 }).then(() => {
      this.port = port;
      LogUtil.info(TAG, `media bridge listening on 127.0.0.1:${port} (keep-alive + long-poll)`);
      // 把实际监听端口落盘（不是 basePort，因为可能有 +1 重试），preload 读文件就知道连哪。
      this.persistBridgePort(port);
      server.on('connect', (client: socket.TCPSocketConnection) => {
        // 自增连接号(不依赖 clientId 语义), 连接级解析状态闭包持有
        this.connSeq += 1;
        const cid: number = this.connSeq;
        const st: ConnState = {
          client: client,
          buf: new Uint8Array(0),
          holding: false,
          lastActive: Date.now()
        };
        this.conns.set(cid, st);
        LogUtil.info(TAG, `media bridge conn opened id=${cid}, total=${this.conns.size}`);
        client.on('message', (value: socket.SocketMessageInfo) => {
          this.onConnData(cid, value);
        });
        client.on('close', () => {
          this.cleanupConn(cid, 'peer-close');
        });
      });
    }).catch((err: BusinessError) => {
      LogUtil.warn(TAG, `listen ${port} failed: ${JSON.stringify(err)}`);
      if (retry > 0) {
        // 段内 +1 重试；因为 STEP=10 > PORT_RETRY=8，永远不会越界撞进下一个分身的端口段
        this.tryListen(server, port + 1, retry - 1);
      }
    });
  }

  // 端口落盘 —— preload 跑在 renderer 进程里，拿不到 ArkTS 的 appIndex，
  // 但能读同一个沙箱里的文件（filesDir 按分身隔离，不会串）。
  // 内容两行：第 1 行端口，第 2 行分身索引（供 preload 打日志对账）。
  private persistBridgePort(port: number): void {
    if (this.context === undefined) {
      return;
    }
    const content: string = port.toString() + '\n' + this.appIndex.toString() + '\n';
    const path: string = this.context.filesDir + APPCLONE_PORT_FILE;
    this.writeBridgePortFile(path, content);
    // ArkTS 的 filesDir 在 haps/electron/files，而 preload 在 renderer 里拿不到
    // app.getPath('userData')；应用级 filesDir 就是 Electron 的 userData
    // （/data/storage/el2/base/files），renderer 可直接读；两个路径都在分身沙箱内。
    try {
      const appFilesPath: string = this.context.getApplicationContext().filesDir + APPCLONE_PORT_FILE;
      if (appFilesPath !== path) {
        this.writeBridgePortFile(appFilesPath, content);
      }
    } catch (eApp) {
      LogUtil.warn(TAG, 'persist bridge port to application filesDir failed: ' + JSON.stringify(eApp));
    }
  }

  private writeBridgePortFile(path: string, content: string): void {
    try {
      const file = fileIo.openSync(path,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(file.fd, content);
      } finally {
        fileIo.closeSync(file);
      }
      LogUtil.info(TAG, `bridge port persisted: ${path}`);
    } catch (e) {
      LogUtil.warn(TAG, 'persist bridge port failed: ' + path + ', ' + JSON.stringify(e));
    }
  }

  // 连接收包 —— 累积字节, 组包完整请求后逐个处理
  private onConnData(cid: number, value: socket.SocketMessageInfo): void {
    const st = this.conns.get(cid);
    if (st === undefined) {
      return;
    }
    try {
      st.lastActive = Date.now();
      const chunk = new Uint8Array(value.message as ArrayBuffer);
      st.buf = this.concatU8(st.buf, chunk);
      this.processBuffer(cid, st);
    } catch (err) {
      LogUtil.error(TAG, 'onConnData failed: ' + JSON.stringify(err));
    }
  }

  private processBuffer(cid: number, st: ConnState): void {
    // guard 仅防御性上限(每步 consumed ≥ 4, 理论必收敛); 128 足以覆盖真实场景的成批请求
    let guard = 0;
    while (!st.holding && guard < 128) {
      guard += 1;
      const parsed = this.tryParseRequest(st.buf);
      if (parsed === undefined) {
        break;
      }
      st.buf = this.sliceFrom(st.buf, parsed.consumed);
      this.dispatchRequest(cid, st, parsed.method, parsed.path, parsed.body, parsed.closeRequested);
    }
  }

  // 从缓冲中尝试解析一条完整请求(header \r\n\r\n + Content-Length body)
  private tryParseRequest(buf: Uint8Array): ParsedRequest | undefined {
    const n = buf.length;
    if (n < 4) {
      return undefined;
    }
    let headerEnd = -1;
    for (let i = 0; i + 3 < n; i++) {
      if (buf[i] === 13 && buf[i + 1] === 10 && buf[i + 2] === 13 && buf[i + 3] === 10) {
        headerEnd = i;
        break;
      }
    }
    if (headerEnd < 0) {
      // 头部未收齐; 超出硬上限视为异常流量, 整段消费并要求关闭
      if (n > CONN_BUF_LIMIT) {
        const junk: ParsedRequest = {
          consumed: n, method: 'BAD', path: '/bad', body: '', closeRequested: true
        };
        return junk;
      }
      return undefined;
    }
    const headerText = this.decodeBytes(this.sliceRange(buf, 0, headerEnd));
    const firstLineEnd = headerText.indexOf('\r\n');
    const requestLine = firstLineEnd >= 0 ? headerText.substring(0, firstLineEnd) : headerText;
    const parts = requestLine.split(' ');
    if (parts.length < 2) {
      const bad: ParsedRequest = {
        consumed: headerEnd + 4, method: 'BAD', path: '/bad', body: '', closeRequested: true
      };
      return bad;
    }
    const method = parts[0];
    const path = parts[1];
    let needBody = 0;
    const clMatch = /\r\nContent-Length:\s*(\d+)/i.exec(headerText);
    if (clMatch) {
      needBody = parseInt(clMatch[1]);
    }
    const total = headerEnd + 4 + needBody;
    if (n < total) {
      // body 未收齐(TCP 分片)——等下一片
      return undefined;
    }
    let body = '';
    if (needBody > 0) {
      body = this.decodeBytes(this.sliceRange(buf, headerEnd + 4, total));
    }
    const closeRequested = /Connection:\s*close/i.test(headerText);
    const req: ParsedRequest = {
      consumed: total,
      method: method,
      path: path,
      body: body,
      closeRequested: closeRequested
    };
    return req;
  }

  private dispatchRequest(cid: number, st: ConnState, method: string, path: string, body: string, closeRequested: boolean): void {
    if (method === 'POST' && path.startsWith('/media/status')) {
      let payload: MediaStatusPayload = {};
      try {
        payload = JSON.parse(body) as MediaStatusPayload;
      } catch (e) {
        LogUtil.error(TAG, `bad json (${body.length}B): ${body.substring(0, 150)}`);
        this.respond(cid, st.client, 400, '{"error":"bad json"}', closeRequested);
        return;
      }
      this.handleMediaStatus(payload);
      this.respond(cid, st.client, 200, '{"ok":true}', closeRequested);
    } else if (method === 'POST' && path.startsWith('/notify')) {
      // feat(unread-notify v1): 站内未读 → 系统通知
      let payload: NotifyPayload = {};
      try {
        payload = JSON.parse(body) as NotifyPayload;
      } catch (e) {
        LogUtil.error(TAG, `bad json (${body.length}B): ${body.substring(0, 150)}`);
        this.respond(cid, st.client, 400, '{"error":"bad json"}', closeRequested);
        return;
      }
      LogUtil.info(TAG, 'notify received: ' + (payload.title ?? '') + ' / ' + (payload.text ?? ''));
      this.publishSystemNotification(payload);
      this.respond(cid, st.client, 200, '{"ok":true}', closeRequested);
    } else if (method === 'POST' && path.startsWith('/download/progress')) {
      // feat(dlnotify-v1): 主进程下载进度 → 系统下载模板通知（圆环进度）
      let payload: DownloadProgressPayload = {};
      try {
        payload = JSON.parse(body) as DownloadProgressPayload;
      } catch (e) {
        LogUtil.error(TAG, `bad json (${body.length}B): ${body.substring(0, 150)}`);
        this.respond(cid, st.client, 400, '{"error":"bad json"}', closeRequested);
        return;
      }
      this.handleDownloadProgress(payload);
      this.respond(cid, st.client, 200, '{"ok":true}', closeRequested);
    } else if (method === 'POST' && path.startsWith('/share/page')) {
      // feat(share-card): preload 1s 页面轮询——上报"当前窗口在哪一页"（空间/直播/番剧/专栏/搜索/动态/全屏图片）。
      // 与 /media/status 分开：这些页面没有 video 元素，report() 会早退。
      let payload: PageReport = {};
      try {
        payload = JSON.parse(body) as PageReport;
      } catch (e) {
        LogUtil.error(TAG, `bad json (${body.length}B): ${body.substring(0, 150)}`);
        this.respond(cid, st.client, 400, '{"error":"bad json"}', closeRequested);
        return;
      }
      // feat(quickbar): 播放窗页面心跳 → Dock 进度续期；播放窗关闭(gone) → 回收。
      const pageUrl: string = payload.url !== undefined ? payload.url : '';
      const isPlayerPage: boolean = pageUrl.indexOf('player.html') >= 0;
      if (payload.kind === 'gone' && isPlayerPage) {
        try {
          QuickBarProgress.onPlayerClosed();
        } catch (eQbG) {
        }
      } else if (isPlayerPage) {
        try {
          QuickBarProgress.keepAlive();
        } catch (eQbK2) {
        }
      }
      try {
        ShareMetaService.onPageReport(payload);
      } catch (eSp) {
        LogUtil.warn(TAG, 'share/page failed: ' + JSON.stringify(eSp));
      }
      // feat(tray-state): 播放窗/直播窗开关 → 托盘菜单里「播放/暂停」「小窗」「静音」三项
      // 出现或消失（鸿蒙 StatusBarMenuItem 没有 disabled 字段，只能这个等价做法）。
      // StatusBarManagerAdapter 内部有状态去重，5s 一次心跳不会反复重建菜单。
      // fix(tray-state v5): 统一走 refreshTrayPlayerState（预载空白页由 isRealPlayerUrl 剔除）
      this.refreshTrayPlayerState();
      this.respond(cid, st.client, 200, '{"ok":true}', closeRequested);
    } else if (method === 'GET' && path.startsWith('/touch')) {
      // feat(touch-gestures v1, 2026-12-27 / r54): 触屏手势命令（亮度/系统音量/状态），见 handleTouchQuery。
      try {
        this.handleTouchQuery(cid, st.client, path, closeRequested);
      } catch (eTouch) {
        LogUtil.warn(TAG, '[touch] handler failed: ' + JSON.stringify(eTouch));
        this.respond(cid, st.client, 200, '{"ok":false}', closeRequested);
      }
    } else if (method === 'GET' && path.startsWith('/probe')) {
      // 诊断探针：只记日志，不参与任何业务（hello/hooked/found/diag/exec/httperr/bridgeport）
      const qIdxP = path.indexOf('?');
      const qText = qIdxP >= 0 ? path.substring(qIdxP + 1) : '';
      const shown = qText.length > 500 ? qText.substring(0, 500) : qText;
      LogUtil.info(TAG, 'probe: ' + shown);
      // feat(splash-overlay): 主窗网页 #bili-splash 被移除（首页内容就绪）→ 隐藏 ArkUI logo 覆盖层
      if (qText.indexOf('event=splashReady') >= 0) {
        AppStorage.setOrCreate('bpcSplashReady', true);
        LogUtil.info(TAG, 'splashReady received -> hide ArkUI splash overlay');
      }
      // feat(decor-theme v1, 2026-12-24): 网页侧主题 → 系统三键颜色（旧壳同款通道）。
      // 只存主窗/播放窗两个布尔值，WebAbility 定时轮询 AppStorage 后调 setDecorButtonStyle。
      if (qText.indexOf('event=theme-decor') >= 0) {
        let mainDark: number = -1;
        let playerDark: number = -1;
        const dparts: string[] = qText.split('&');
        for (let di = 0; di < dparts.length; di++) {
          const dkv: string = dparts[di];
          const deq: number = dkv.indexOf('=');
          if (deq < 0) {
            continue;
          }
          const dk: string = dkv.substring(0, deq);
          const dv: string = dkv.substring(deq + 1);
          if (dk === 'main') {
            mainDark = (dv === '1') ? 1 : 0;
          } else if (dk === 'player') {
            playerDark = (dv === '1') ? 1 : 0;
          }
        }
        try {
          if (mainDark >= 0) {
            AppStorage.setOrCreate('biliDecorMainDark', mainDark);
          }
          if (playerDark >= 0) {
            AppStorage.setOrCreate('biliDecorPlayerDark', playerDark);
          }
          LogUtil.info(TAG, 'decor theme <- main=' + mainDark + ' player=' + playerDark);
        } catch (eDecor) {
          LogUtil.warn(TAG, 'decor theme apply failed: ' + JSON.stringify(eDecor));
        }
      }
      // fix(single-decor v1, 2026-12-27 / r43): 单窗口模式主窗被视频/直播/universal surface 覆盖或恢复。
      // 主窗 preload 监听 Electron 主进程 window/mainCoveredChange 后上报；WebAbility 轮询 AppStorage
      // 调整主窗系统三键：首页 decorHeight 75/右边距 22，视频·直播 surface 48/17（与独立播放窗/直播窗对齐）。
      if (qText.indexOf('event=singleSurface') >= 0) {
        let coveredVal: number = 0;
        let surfaceVal: string = '';
        let swid: number = 0;
        const sparts: string[] = qText.split('&');
        for (let si = 0; si < sparts.length; si++) {
          const skv: string = sparts[si];
          const seq: number = skv.indexOf('=');
          if (seq < 0) {
            continue;
          }
          const sk: string = skv.substring(0, seq);
          const sv: string = skv.substring(seq + 1);
          if (sk === 'covered') {
            coveredVal = (sv === '1') ? 1 : 0;
          } else if (sk === 'surface') {
            surfaceVal = sv;
          } else if (sk === 'wid') {
            const n: number = parseInt(sv);
            swid = Number.isNaN(n) ? 0 : n;
          }
        }
        try {
          if (coveredVal === 1 && surfaceVal.length > 0 && swid > 0) {
            AppStorage.setOrCreate('biliSingleSurfaceWid', swid);
            AppStorage.setOrCreate('biliSingleSurface', surfaceVal);
          } else {
            const curSw: number | undefined = AppStorage.get<number>('biliSingleSurfaceWid');
            if (swid <= 0 || curSw === swid) {
              AppStorage.setOrCreate('biliSingleSurfaceWid', 0);
              AppStorage.setOrCreate('biliSingleSurface', '');
            }
          }
          // feat(touch-gestures v1): 单窗口视频 surface 关闭 → 恢复窗口亮度跟随系统（如果本次视频里调过）。
          if (coveredVal === 0 && swid > 0) {
            try {
              const restoreKey: number = this.resolveWindowKey(swid);
              if (restoreKey > 0 && this.touchBrightness.has(restoreKey)) {
                this.touchBrightness.delete(restoreKey);
                Inject.getOrCreate(AppWindowAdapter).setWindowBrightness(restoreKey, -1);
                LogUtil.info(TAG, '[touch] brightness restore on surface close window=' + restoreKey);
              }
            } catch (eRestore) {
            }
          }
          LogUtil.info(TAG, 'singleSurface <- covered=' + coveredVal + ' surface=' + surfaceVal + ' wid=' + swid);
        } catch (eSingle) {
          LogUtil.warn(TAG, 'singleSurface apply failed: ' + JSON.stringify(eSingle));
        }
      }
      // feat(quickbar): 播放窗页面心跳（preload 每 5s 一条 /probe?event=pageTick）→ Dock 进度续期。
      if (qText.indexOf('event=pageTick') >= 0) {
        try {
          QuickBarProgress.keepAlive();
        } catch (eQbK) {
        }
      }
      // feat(syswinbtn v2, 2026-12-24): 小窗模式 + 控件显隐 → 系统三键（旧壳 feat(mini-ctrl v2) 同款）。
      // preload 观察 .app_player 的 class（screen_mini / app_player--deactive）与 body.bili_mini，
      // 变化时 GET /probe?event=miniMode&mini=0|1&v=0|1&wid=<系统窗口id>：
      //   · biliMiniWid = 当前小窗的系统窗口 id（非小窗时仅当匹配才清零）；
      //   · biliMiniCtrl = 小窗控件显隐（v=0 收起 → 关闭 × 跟随隐藏；v=1 显示 → 出现）。
      // WebAbility 轮询后调 setWindowTitleButtonVisible(false, false, ctrlVisible)。
      if (qText.indexOf('event=miniMode') >= 0) {
        let miniVal: number = -1;
        let visVal: number = -1;
        let widVal: number = 0;
        const mparts: string[] = qText.split('&');
        for (let mi = 0; mi < mparts.length; mi++) {
          const mkv: string = mparts[mi];
          const meq: number = mkv.indexOf('=');
          if (meq < 0) {
            continue;
          }
          const mk: string = mkv.substring(0, meq);
          const mv: string = mkv.substring(meq + 1);
          if (mk === 'mini') {
            miniVal = (mv === '1') ? 1 : 0;
          } else if (mk === 'v') {
            visVal = (mv === '0') ? 0 : 1;
          } else if (mk === 'wid') {
            const n: number = parseInt(mv);
            widVal = Number.isNaN(n) ? 0 : n;
          }
        }
        try {
          if (miniVal === 1 && widVal > 0) {
            AppStorage.setOrCreate('biliMiniWid', widVal);
            if (visVal >= 0) {
              AppStorage.setOrCreate('biliMiniCtrl', visVal);
            }
          } else if (miniVal === 0 && widVal > 0) {
            const cur: number | undefined = AppStorage.get<number>('biliMiniWid');
            if (cur === widVal) {
              AppStorage.setOrCreate('biliMiniWid', 0);
              AppStorage.setOrCreate('biliMiniCtrl', 1);
            }
          }
          LogUtil.info(TAG, 'miniMode <- mini=' + miniVal + ' v=' + visVal + ' wid=' + widVal);
        } catch (eMini) {
          LogUtil.warn(TAG, 'miniMode apply failed: ' + JSON.stringify(eMini));
        }
      }
      this.respond(cid, st.client, 200, '{"ok":true}', closeRequested);
    } else if (method === 'GET' && path.startsWith('/media/commands')) {
      // 目标化命令响应——附活跃实例 id + 长轮询
      const qIdx = path.indexOf('?');
      const query = qIdx >= 0 ? path.substring(qIdx + 1) : '';
      let ackVal = -1;
      let waitVal = 0;
      const parts = query.split('&');
      for (let i = 0; i < parts.length; i++) {
        const kv = parts[i];
        const eq = kv.indexOf('=');
        if (eq < 0) {
          continue;
        }
        const k = kv.substring(0, eq);
        const v = kv.substring(eq + 1);
        if (k === 'ack') {
          if (/^\d+$/.test(v)) {
            ackVal = parseInt(v);
          }
        } else if (k === 'wait') {
          if (/^\d+$/.test(v)) {
            waitVal = parseInt(v);
          }
        }
      }
      if (waitVal > LONGPOLL_MAX_WAIT) {
        waitVal = LONGPOLL_MAX_WAIT;
      }
      const hasNew = this.cmdSeq > ackVal;
      if (waitVal > 0 && !hasNew && !closeRequested) {
        // 长轮询——无新命令时挂起该连接, 命令到达(flushWaiters)或超时后响应
        st.holding = true;
        const holdMs: number = waitVal * 1000;
        const timerId: number = setTimeout(() => {
          this.releaseWaiter(cid);
        }, holdMs);
        this.waiters.push({ connId: cid, timer: timerId });
      } else {
        this.respondCommands(cid, st);
      }
    } else {
      // 未匹配路由可见化——诊断"请求到达但路由未命中"类问题
      LogUtil.info(TAG, 'unhandled request: ' + method + ' ' + path);
      this.respond(cid, st.client, 404, '{}', closeRequested);
    }
  }

  // 组装命令响应(带长轮询能力标记)
  private respondCommands(cid: number, st: ConnState): void {
    const resp: CommandsResponse = {
      target: this.lastActiveIid,
      cmds: this.recentCommands,
      lp: 1
    };
    this.respond(cid, st.client, 200, JSON.stringify(resp), false);
  }

  // 长轮询超时释放
  private releaseWaiter(cid: number): void {
    let idxFound = -1;
    for (let i = 0; i < this.waiters.length; i++) {
      if (this.waiters[i].connId === cid) {
        idxFound = i;
        break;
      }
    }
    if (idxFound >= 0) {
      this.waiters.splice(idxFound, 1);
    }
    const st = this.conns.get(cid);
    if (st !== undefined) {
      st.holding = false;
      this.respondCommands(cid, st);
      this.processBuffer(cid, st);
    }
  }

  // 命令到达时立即唤醒全部挂起请求(目标过滤由 preload 端做, 与旧协议一致)
  private flushWaiters(): void {
    if (this.waiters.length === 0) {
      return;
    }
    const list = this.waiters;
    this.waiters = [];
    for (let i = 0; i < list.length; i++) {
      const w = list[i];
      try {
        clearTimeout(w.timer);
      } catch (e) {
      }
      const st = this.conns.get(w.connId);
      if (st !== undefined) {
        st.holding = false;
        this.respondCommands(w.connId, st);
        this.processBuffer(w.connId, st);
      }
    }
  }

  // 连接清理(对端关闭 / 发送失败 / 主动关闭)
  private cleanupConn(cid: number, reason: string): void {
    const st = this.conns.get(cid);
    if (st === undefined) {
      return;
    }
    let idxFound = -1;
    for (let i = 0; i < this.waiters.length; i++) {
      if (this.waiters[i].connId === cid) {
        idxFound = i;
        break;
      }
    }
    if (idxFound >= 0) {
      try {
        clearTimeout(this.waiters[idxFound].timer);
      } catch (e) {
      }
      this.waiters.splice(idxFound, 1);
    }
    this.conns.delete(cid);
    LogUtil.info(TAG, `media bridge conn closed id=${cid} (${reason}), total=${this.conns.size}`);
  }

  // 响应(keep-alive 语义; closeAfter=true 时发送完成后关闭连接)
  private respond(cid: number, client: socket.TCPSocketConnection, code: number, body: string, closeAfter: boolean): void {
    const bodyBytes = this.encodeUtf8(body);
    const header =
      `HTTP/1.1 ${code} ${code === 200 ? 'OK' : 'ERR'}\r\n` +
      'Content-Type: application/json; charset=utf-8\r\n' +
      `Content-Length: ${bodyBytes.byteLength}\r\n` +
      'Access-Control-Allow-Origin: *\r\n' +
      `Connection: ${closeAfter ? 'close' : 'keep-alive'}\r\n\r\n`;
    const merged = this.concatBytes(this.encodeUtf8(header), bodyBytes);
    client.send({ data: merged }).then(() => {
      if (closeAfter) {
        this.closeConn(cid);
      }
    }).catch((err: Error) => {
      LogUtil.warn(TAG, 'respond send failed: ' + JSON.stringify(err));
      // 发送失败说明连接已不可用——兜底清理, 释放等待表
      this.closeConn(cid);
    });
  }

  private closeConn(cid: number): void {
    const st = this.conns.get(cid);
    if (st !== undefined) {
      try {
        st.client.close().catch(() => {
        });
      } catch (e) {
      }
    }
    this.cleanupConn(cid, 'local-close');
  }

  // 字节工具 —— 连接解码(每调用新建 decoder, 流式接口在本实现中只用于一次性完整切片)
  private decodeBytes(u8: Uint8Array): string {
    const td = util.TextDecoder.create('utf-8');
    return td.decodeWithStream(u8);
  }

  private concatU8(a: Uint8Array, b: Uint8Array): Uint8Array {
    const merged = new Uint8Array(a.length + b.length);
    merged.set(a, 0);
    merged.set(b, a.length);
    return merged;
  }

  // [from, to) 手动拷贝(避免依赖 TypedArray.slice 的引擎实现差异)
  private sliceRange(buf: Uint8Array, from: number, to: number): Uint8Array {
    const out = new Uint8Array(to - from);
    for (let i = 0; i < out.length; i++) {
      out[i] = buf[from + i];
    }
    return out;
  }

  private sliceFrom(buf: Uint8Array, from: number): Uint8Array {
    return this.sliceRange(buf, from, buf.length);
  }

  private encodeUtf8(text: string): ArrayBuffer {
    // ArkTS 无全局 TextEncoder,使用 @ohos.util.TextEncoder
    const u8: Uint8Array = this.encoder.encodeInto(text);
    return u8.buffer as ArrayBuffer;
  }

  private concatBytes(a: ArrayBuffer, b: ArrayBuffer): ArrayBuffer {
    const ua = new Uint8Array(a);
    const ub = new Uint8Array(b);
    const merged = new Uint8Array(ua.length + ub.length);
    merged.set(ua, 0);
    merged.set(ub, ua.length);
    return merged.buffer as ArrayBuffer;
  }


  // ==================== feat(touch-gestures v1, 2026-12-27 / r54) ====================
  private initTouchBridge(): void {
    try {
      const mgr: audio.AudioVolumeManager = audio.getAudioManager().getVolumeManager();
      this.touchVolumeMgr = mgr;
      let level: number = 0;
      try {
        level = mgr.getVolumeByStream(audio.StreamUsage.STREAM_USAGE_MUSIC);
      } catch (eLv) {
      }
      // 页面 AVVolumePanel 初始值与当前系统媒体音量一致，避免挂载时把音量改掉；
      // ready 之前页面不渲染 AVVolumePanel（防止默认值被系统当成音量设置）。
      AppStorage.setOrCreate('bpcTouchVolLevel', level);
      AppStorage.setOrCreate('bpcTouchVolReady', true);
      try {
        const cb = (ev: audio.VolumeEvent): void => {
          LogUtil.info(TAG, '[touch] volumeChange volume=' + ev.volume);
        };
        this.touchVolListener = cb;
        mgr.on('volumeChange', cb);
      } catch (eOn) {
      }
      LogUtil.info(TAG, '[touch] bridge ready level=' + level + ' min=' + this.touchVolMin() + ' max=' + this.touchVolMax());
    } catch (e) {
      LogUtil.warn(TAG, '[touch] init audio failed: ' + JSON.stringify(e));
    }
  }

  private touchVolMin(): number {
    try {
      if (this.touchVolumeMgr !== undefined) {
        return this.touchVolumeMgr.getMinVolumeByStream(audio.StreamUsage.STREAM_USAGE_MUSIC);
      }
    } catch (e) {
    }
    return 0;
  }

  private touchVolMax(): number {
    try {
      if (this.touchVolumeMgr !== undefined) {
        return this.touchVolumeMgr.getMaxVolumeByStream(audio.StreamUsage.STREAM_USAGE_MUSIC);
      }
    } catch (e) {
    }
    return 15;
  }

  private touchVolCurrent(): number {
    try {
      if (this.touchVolumeMgr !== undefined) {
        return this.touchVolumeMgr.getVolumeByStream(audio.StreamUsage.STREAM_USAGE_MUSIC);
      }
    } catch (e) {
    }
    return 0;
  }

  private touchVolPercent(): number {
    const min: number = this.touchVolMin();
    const max: number = this.touchVolMax();
    const cur: number = this.touchVolCurrent();
    if (max > min) {
      return Math.min(1, Math.max(0, (cur - min) / (max - min)));
    }
    return 0.5;
  }

  // 把 preload 上报的系统窗口 id 解析成 CPF 窗口键（main=1 / browserN）。解析不到时退回当前活跃播放窗/活跃窗口。
  private resolveTouchWindowKey(wid: number): number {
    if (wid > 0) {
      const k: number = this.resolveWindowKey(wid);
      if (k > 0) {
        return k;
      }
    }
    if (this.activePlayerWindowId > 0) {
      const k2: number = this.resolveWindowKey(this.activePlayerWindowId);
      if (k2 > 0) {
        return k2;
      }
    }
    try {
      const active: WebProxy = Inject.getOrCreate(ContextAdapter).getActiveProxy();
      const idStr: string = active.getWindowId();
      const m: RegExpExecArray | null = /(\d+)$/.exec(idStr);
      if (m !== null) {
        const n: number = parseInt(m[1]);
        if (n > 0) {
          return n;
        }
      }
    } catch (e) {
    }
    return 0;
  }

  private clamp01(v: number): number {
    if (Number.isNaN(v)) {
      return 0;
    }
    return Math.min(1, Math.max(0, v));
  }

  // GET /touch/state?wid=... | /touch/cmd?type=brightness|volume|brightnessRestore&value=0..1&wid=...
  private handleTouchQuery(cid: number, client: socket.TCPSocketConnection, path: string, closeAfter: boolean): void {
    const qIndex: number = path.indexOf('?');
    const query: string = qIndex >= 0 ? path.substring(qIndex + 1) : '';
    let type: string = '';
    let valueRaw: string = '';
    let widRaw: string = '';
    const parts: string[] = query.split('&');
    for (let i = 0; i < parts.length; i++) {
      const part: string = parts[i];
      const eq: number = part.indexOf('=');
      if (eq < 0) {
        continue;
      }
      const k: string = part.substring(0, eq);
      const v: string = part.substring(eq + 1);
      if (k === 'type') {
        type = v;
      } else if (k === 'value') {
        valueRaw = v;
      } else if (k === 'wid') {
        widRaw = v;
      }
    }
    const widNum: number = parseInt(widRaw);
    const wid: number = Number.isNaN(widNum) ? 0 : widNum;
    const winKey: number = this.resolveTouchWindowKey(wid);
    if (type === 'state') {
      let b: number = 0.5;
      if (winKey > 0 && this.touchBrightness.has(winKey)) {
        const bv: number | undefined = this.touchBrightness.get(winKey);
        if (bv !== undefined) {
          b = bv;
        }
      }
      // fix(pad-ui v1, 2026-12-28 / r59): top/bottom = 状态栏/底部导航条避让高度(px)；pad = 平板普通模式标志（1/0）。
      // preload（pad-insets snippet）据此给 B 站页面注入 #app 上下 padding（平板普通模式 & 非 HTML 全屏时）。
      let bottomPx: number = 0;
      try {
        const bv: number | undefined = AppStorage.get<number>('bpcSafeBottomPx');
        if (bv !== undefined && bv > 0) {
          bottomPx = Math.round(bv);
        } else {
          const bv2: number | undefined = AppStorage.get<number>('bpcBottomAvoidPx');
          if (bv2 !== undefined && bv2 > 0) {
            bottomPx = Math.round(bv2);
          }
        }
      } catch (eBt0) {
      }
      let topPx: number = 0;
      try {
        const tv: number | undefined = AppStorage.get<number>('bpcSafeTopPx');
        if (tv !== undefined && tv > 0) {
          topPx = Math.round(tv);
        }
      } catch (eTp0) {
      }
      let padFlag: number = 0;
      try {
        const pv: number | undefined = AppStorage.get<number>('bpcPadNormal');
        if (pv === 1) {
          padFlag = 1;
        }
      } catch (ePd0) {
      }
      const reply: string = '{"ok":true,"volume":' + this.touchVolPercent().toFixed(4) +
        ',"brightness":' + b.toFixed(4) + ',"windowKey":' + winKey +
        ',"volumeLevel":' + this.touchVolCurrent() + ',"volumeMin":' + this.touchVolMin() +
        ',"volumeMax":' + this.touchVolMax() + ',"bottom":' + bottomPx +
        ',"top":' + topPx + ',"pad":' + padFlag + '}';
      this.respond(cid, client, 200, reply, closeAfter);
      return;
    }
    if (type === 'brightnessRestore') {
      if (winKey > 0) {
        this.touchBrightness.delete(winKey);
        Inject.getOrCreate(AppWindowAdapter).setWindowBrightness(winKey, -1);
        LogUtil.info(TAG, '[touch] brightness restore window=' + winKey);
      }
      this.respond(cid, client, 200, '{"ok":true}', closeAfter);
      return;
    }
    const value: number = this.clamp01(Number(valueRaw));
    if (winKey <= 0) {
      LogUtil.warn(TAG, '[touch] ' + type + ' ignored: no window (wid=' + wid + ')');
      this.respond(cid, client, 200, '{"ok":false,"error":"no-window"}', closeAfter);
      return;
    }
    if (type === 'brightness') {
      this.touchBrightness.set(winKey, value);
      Inject.getOrCreate(AppWindowAdapter).setWindowBrightness(winKey, value);
      LogUtil.info(TAG, '[touch] brightness window=' + winKey + ' value=' + value.toFixed(3) + ' (wid=' + wid + ')');
      this.respond(cid, client, 200, '{"ok":true,"kind":"brightness","value":' + value.toFixed(4) + '}', closeAfter);
      return;
    }
    if (type === 'volume') {
      const min: number = this.touchVolMin();
      const max: number = this.touchVolMax();
      const level: number = Math.round(min + value * (max - min));
      // 页面常驻 AVVolumePanel 绑定该 AppStorage：系统媒体音量随 volumeLevel 变化；
      // AVVolumePanel position 设为屏幕外，系统音量条不显示，由网页 HUD 反馈。
      AppStorage.setOrCreate('bpcTouchVolLevel', level);
      LogUtil.info(TAG, '[touch] volume window=' + winKey + ' value=' + value.toFixed(3) + ' level=' + level +
        ' (min=' + min + ',max=' + max + ',wid=' + wid + ')');
      this.respond(cid, client, 200, '{"ok":true,"kind":"volume","level":' + level + '}', closeAfter);
      return;
    }
    LogUtil.warn(TAG, '[touch] unknown type=' + type);
    this.respond(cid, client, 200, '{"ok":false,"error":"bad-type"}', closeAfter);
  }

  stop(): void {
    // fix(session-race v1, 2026-12-25): 原 stop() 漏清 dlReaperTimer（3s setInterval 常驻）。
    if (this.dlReaperTimer !== -1) {
      clearInterval(this.dlReaperTimer);
      this.dlReaperTimer = -1;
    }
    if (this.focusLaunchTimer1 !== -1) {
      clearTimeout(this.focusLaunchTimer1);
      this.focusLaunchTimer1 = -1;
    }
    if (this.focusLaunchTimer2 !== -1) {
      clearTimeout(this.focusLaunchTimer2);
      this.focusLaunchTimer2 = -1;
    }
    if (this.tcpServer !== undefined) {
      this.tcpServer.close();
      this.tcpServer = undefined;
    }
    // feat(touch-gestures v1, 2026-12-27 / r54): 退订系统音量监听
    try {
      if (this.touchVolListener !== undefined && this.touchVolumeMgr !== undefined) {
        this.touchVolumeMgr.off('volumeChange', this.touchVolListener);
        this.touchVolListener = undefined;
      }
    } catch (eTouchOff) {
    }
    for (let i = 0; i < this.waiters.length; i++) {
      try {
        clearTimeout(this.waiters[i].timer);
      } catch (e) {
      }
    }
    this.waiters = [];
    this.conns.clear();
    this.destroySession();
  }
}
