// fix(r74, 2026-12-29): 应用级文件桥统一写盘 helper（原 PadModeFile / BackRequestFile / AutoStartFile /
// SystemThemeFile 四份重复逻辑合并）。open/write/close 用 try/finally，write 抛错时也关闭 fd（修 A10 fd 泄漏）；
// 路径按 ability 级 + application 级的 cache/files 去重；返回成功路径数供调用方记日志/去重。
import fs from '@ohos.file.fs';
import common from '@ohos.app.ability.common';
import LogUtil from './LogUtil';

export interface AppBridgeWriteResult {
  ok: number;
  paths: string[];
  failed: string[];
}

export class AppBridgeFile {
  static collectPaths(ctx: common.Context): string[] {
    const paths: string[] = [];
    const pushPath = (p: string): void => {
      if (p.length > 0 && paths.indexOf(p) < 0) {
        paths.push(p);
      }
    };
    try {
      pushPath(ctx.cacheDir);
    } catch (e0) {
    }
    try {
      pushPath(ctx.filesDir);
    } catch (e1) {
    }
    try {
      const appCtx = ctx.getApplicationContext();
      if (appCtx) {
        pushPath(appCtx.cacheDir);
        pushPath(appCtx.filesDir);
      }
    } catch (e2) {
    }
    return paths;
  }

  static write(ctx: common.Context, fileName: string, content: string): AppBridgeWriteResult {
    const dirs: string[] = AppBridgeFile.collectPaths(ctx);
    const result: AppBridgeWriteResult = { ok: 0, paths: [], failed: [] };
    for (let i = 0; i < dirs.length; i++) {
      const fullPath: string = dirs[i] + '/' + fileName;
      result.paths.push(fullPath);
      let file: fs.File | undefined = undefined;
      try {
        file = fs.openSync(fullPath, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
        fs.writeSync(file.fd, content);
        result.ok++;
      } catch (e3) {
        result.failed.push(fullPath);
        LogUtil.warn('AppBridgeFile', 'write failed ' + fullPath + ': ' + JSON.stringify(e3));
      } finally {
        if (file !== undefined) {
          try {
            fs.closeSync(file);
          } catch (eClose) {
          }
        }
      }
    }
    return result;
  }
}
