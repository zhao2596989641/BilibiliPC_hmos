// fix(r74, 2026-12-29 / D2): 平板普通模式原生内容矩形公式统一入口。
// 三处原实现（WebAbility.applyPadWindowRect / AppWindowAdapter.applyPadTopRect /
// WebAbility.onPadWindowStageCreate 的 avoidAreaChange）在 delta=0 时等价：
//   left = windowRect.left + drawableRect.left
//   top  = windowRect.top + topPx（先归零 drawableRect.top 再加状态栏高度）
//   width = drawableRect.width + deltaW
//   height = drawableRect.height + drawableRect.top - topPx + deltaH
import { window } from '@kit.ArkUI';

export function computePadContentRect(prop: window.WindowProperties, topPx: number,
                                      deltaW: number = 0, deltaH: number = 0): window.Rect {
  const dTop: number = prop.drawableRect.top;
  const dHeight: number = prop.drawableRect.height;
  const dLeft: number = prop.drawableRect.left;
  const dWidth: number = prop.drawableRect.width;
  return {
    left: prop.windowRect.left + dLeft,
    top: prop.windowRect.top + topPx,
    width: dWidth + deltaW,
    height: dHeight + dTop - topPx + deltaH,
  };
}
