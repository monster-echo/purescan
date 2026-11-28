import { BREAKPOINTS, BreakpointType } from './Constants';

/**
 * 一多适配尺规：手机 / 折叠屏 / 平板 / 鸿蒙 PC 共用一套代码。
 *
 *  sm  < 600vp   手机竖屏、折叠屏外屏 —— 底部 3 Tab，列表全宽
 *  md  600~839   平板竖屏、手机横屏 —— 底部 3 Tab，内容居中限宽
 *  lg  840~1439  平板横屏、PC 窄窗 —— 三栏工作台（200 侧栏 + 300 列表 + 详情）
 *  xl  ≥ 1440    鸿蒙 PC 宽窗 —— 三栏工作台，详情栏更舒展
 */
export class Layout {
  static readonly BP_MD: number = BREAKPOINTS.md;
  static readonly BP_LG: number = BREAKPOINTS.lg;
  static readonly BP_XL: number = BREAKPOINTS.xl;
  static readonly BP_HYSTERESIS: number = BREAKPOINTS.hysteresis;

  /** PC 三栏：左窄侧栏 / 中栏列表 / 右栏详情。 */
  static readonly SIDEBAR_WIDTH: number = 200;
  static readonly LIST_WIDTH: number = 300;
  static readonly SIDEBAR_WIDTH_XL: number = 220;
  static readonly LIST_WIDTH_XL: number = 320;

  static breakpointFor(widthVp: number): BreakpointType {
    if (widthVp >= Layout.BP_XL) return 'xl';
    if (widthVp >= Layout.BP_LG) return 'lg';
    if (widthVp >= Layout.BP_MD) return 'md';
    return 'sm';
  }

  /** 带 16vp 滞回的断点解析：折叠屏在边界反复开合时不抖动。 */
  static resolveBreakpoint(widthVp: number, current: BreakpointType): BreakpointType {
    const next = Layout.breakpointFor(widthVp);
    if (next === current) return current;
    const boundary = Math.max(Layout.boundaryOf(current), Layout.boundaryOf(next));
    return Math.abs(widthVp - boundary) < Layout.BP_HYSTERESIS ? current : next;
  }

  private static boundaryOf(bp: BreakpointType): number {
    if (bp === 'xl') return Layout.BP_XL;
    if (bp === 'lg') return Layout.BP_LG;
    if (bp === 'md') return Layout.BP_MD;
    return 0;
  }

  /** PC / 平板横屏三栏工作台。 */
  static isWorkbench(bp: BreakpointType): boolean {
    return bp === 'lg' || bp === 'xl';
  }

  static isCompact(bp: BreakpointType): boolean {
    return bp === 'sm' || bp === 'md';
  }

  static sidebarWidth(bp: BreakpointType): number {
    return bp === 'xl' ? Layout.SIDEBAR_WIDTH_XL : Layout.SIDEBAR_WIDTH;
  }

  static listWidth(bp: BreakpointType): number {
    return bp === 'xl' ? Layout.LIST_WIDTH_XL : Layout.LIST_WIDTH;
  }

  /** 页面左右安全边距（列表卡片本身左右 16vp）。 */
  static gutter(bp: BreakpointType): number {
    if (bp === 'xl') return 40;
    if (bp === 'lg') return 32;
    if (bp === 'md') return 24;
    return 16;
  }

  /** 阅读类页面（设置/协议/隐私）宽度上限。 */
  static readingMax(bp: BreakpointType): number {
    return bp === 'sm' ? 620 : 760;
  }

  /** 文档库列表宽度上限。 */
  static listMax(bp: BreakpointType): number {
    return bp === 'sm' ? 620 : 860;
  }

  /** 表格/工具页宽度上限。 */
  static contentMax(bp: BreakpointType): number {
    if (bp === 'xl') return 1180;
    if (bp === 'lg') return 1020;
    if (bp === 'md') return 860;
    return 620;
  }

  /** 扫描结果键值面板 / 详情预览宽度。 */
  static detailMax(bp: BreakpointType): number {
    if (bp === 'xl') return 1120;
    if (bp === 'lg') return 1000;
    if (bp === 'md') return 820;
    return 620;
  }

  /** 底部 Tab 栏高度（含 Home 指示条行）。 */
  static readonly BOTTOM_BAR_HEIGHT: number = 52;
  static readonly HOME_INDICATOR_HEIGHT: number = 20;
  /** 导航大标题栏高度。 */
  static readonly NAV_HEIGHT: number = 56;
  /** 列表卡片圆角。 */
  static readonly CARD_RADIUS: number = 16;
}
