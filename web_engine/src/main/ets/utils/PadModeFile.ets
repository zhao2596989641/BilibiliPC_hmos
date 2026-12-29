// feat(harmony-window-mode v1, 2026-12-29 / r70): 平板平台模式落盘文件桥（ArkTS → app.js）。
// 复用与 pad-top / 三键避让 / 搜索框 / pad-ui 相同的判断源 AppStorage.bpcPadNormal（WebAbility 内由
// ContextAdapter.isPadNormalModel() 算出）：1=平板普通模式，0=自由多窗/电脑模式。
// app.js 每 120ms 读取应用级 cache 的 .bpc-pad-mode，按「鸿蒙设置」（普通模式/自由多窗·电脑模式各自
// 单窗口/多窗口/跟随软件设置）计算有效 windowMode，平台切换后立即生效。
// fix(r74, 2026-12-29): 写盘逻辑改走 AppBridgeFile（统一 4 路径去重 + try/finally 关 fd）。
import common from '@ohos.app.ability.common';
import LogUtil from './LogUtil';
import { AppBridgeFile } from './AppBridgeFile';

const TAG: string = 'PadMode';
const FILE_NAME: string = '.bpc-pad-mode';

export class PadModeFile {
  static write(ctx: common.Context | undefined, padNormal: number): boolean {
    if (ctx === undefined) {
      LogUtil.warn(TAG, 'write ' + FILE_NAME + ' skipped: ctx undefined');
      return false;
    }
    const value: string = padNormal === 1 ? '1' : '0';
    const res = AppBridgeFile.write(ctx, FILE_NAME, value);
    LogUtil.info(TAG, 'write ' + FILE_NAME + ': value=' + value + ' ok=' + res.ok + '/' + res.paths.length);
    return res.ok > 0;
  }
}
