// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Linen Cobalt 设计令牌（唯一权威：H:\mycode\.tmp\design-linen-cobalt.md）。
// 只含样式常量与纯函数，不含业务逻辑；页面只允许通过这里取色、取尺寸。
import { SettingsStore } from '../store/SettingsStore';

/* ---------------- 表面与文字（走 base / dark 资源限定词，自动跟随明暗） ---------------- */

export function paper(): Resource {
  return $r('app.color.linen_paper');
}

export function card(): Resource {
  return $r('app.color.linen_card');
}

export function well(): Resource {
  return $r('app.color.linen_well');
}

export function hairline(): Resource {
  return $r('app.color.linen_hairline');
}

export function ink(): Resource {
  return $r('app.color.linen_ink');
}

export function bodyText(): Resource {
  return $r('app.color.linen_text');
}

export function secondary(): Resource {
  return $r('app.color.linen_secondary');
}

export function tertiary(): Resource {
  return $r('app.color.linen_tertiary');
}

/** 压在软件背景图上的纸色遮罩（背景层用）。 */
export function paperScrim(): Resource {
  return $r('app.color.linen_paper_scrim');
}

/** 压在软件背景图上的沙卡底色（略透，让背景图透出一点）。 */
export function cardOnImage(): Resource {
  return $r('app.color.linen_card_on_image');
}

/* ---------------- 强调色：只用于可点元素与「当前」 ---------------- */

export const COBALT: string = '#2E5AD8';
export const COBALT_DARK: string = '#5A80F0';

/** 当前是否深色（EntryAbility / 设置页发布到 AppStorage is_dark）。 */
export function isDark(): boolean {
  return AppStorage.get<boolean>('is_dark') ?? false;
}

/** 写 is_dark。night：1=浅 2=深 0=跟随系统（此时必须传 systemDark）。 */
export function publishDark(night: number, systemDark: boolean): void {
  AppStorage.setOrCreate('is_dark', night === 2 ? true : (night === 1 ? false : systemDark));
}

/** '#RRGGBB' 与白色按 ratio 混合（深色模式下提亮自定义主题色，保证对比度）。 */
export function lighten(color: string, ratio: number): string {
  const hex: string = color.startsWith('#') ? color.substring(1) : color;
  if (hex.length !== 6) {
    return color;
  }
  const r: number = parseInt(hex.substring(0, 2), 16);
  const g: number = parseInt(hex.substring(2, 4), 16);
  const b: number = parseInt(hex.substring(4, 6), 16);
  const mix = (v: number): number => Math.round(v + (255 - v) * ratio);
  const toHex = (v: number): string => {
    const s: string = v.toString(16);
    return s.length < 2 ? '0' + s : s;
  };
  return '#' + toHex(mix(r)) + toHex(mix(g)) + toHex(mix(b));
}

/**
 * 可点元素色：用户未选主题色（ACCENT_AUTO）时用 cobalt；选了则跟随所选主题色。
 * 深色模式下 AUTO 用 cobalt 的深色变体，自选色提亮 25%。
 */
export function accent(): string {
  const v: number = AppStorage.get<number>('theme_accent') ?? SettingsStore.ACCENT_AUTO;
  if (v === SettingsStore.ACCENT_AUTO) {
    return isDark() ? COBALT_DARK : COBALT;
  }
  const base: string = SettingsStore.accentColor(v);
  return isDark() ? lighten(base, 0.25) : base;
}

/** 把 '#RRGGBB' 转成带透明度的 '#AARRGGBB'。 */
export function withAlpha(color: string, alphaHex: string): string {
  const hex: string = color.startsWith('#') ? color.substring(1) : color;
  return '#' + alphaHex + hex;
}

/** 强调色 10%（紧急胶囊底、选中行底）。 */
export function accentSoft(): string {
  return withAlpha(accent(), '1A');
}

/** 强调色 22%（非当前柱）。 */
export function accentRest(): string {
  return withAlpha(accent(), '38');
}

/** 强调色实心上的文字色。 */
export const ON_ACCENT: string = '#FFFFFF';

/** 沙卡底色：有背景图时用略透的沙色，否则纯沙卡。 */
export function cardFill(onImage: boolean): ResourceColor {
  return onImage ? cardOnImage() : card();
}

/* ---------------- 圆角 / 间距 ---------------- */

export const RADIUS_CARD: number = 16;
export const RADIUS_FIELD: number = 11;
export const RADIUS_BAR: number = 5;
export const RADIUS_FULL: number = 9999;

export const MARGIN: number = 20;
export const CARD_PAD: number = 16;
export const ROW_HEIGHT: number = 62;
export const ROW_HEIGHT_COMPACT: number = 50;
export const ICON_SLOT: number = 28;
export const SECTION_GAP: number = 30;
export const HEAD_TO_CARD: number = 14;
export const HEAD_RULE_GAP: number = 10;

/* ---------------- 字号 / 字重 ---------------- */

export const F_LARGE_TITLE: number = 34;
export const F_HERO: number = 40;
export const F_STAT: number = 26;
export const F_SECTION: number = 23;
export const F_FIELD: number = 19;
export const F_CARD_TITLE: number = 18;
export const F_ROW_LABEL: number = 17;
export const F_OPTION_TITLE: number = 17;
export const F_BODY: number = 16;
export const F_ACTION: number = 16;
export const F_OPTION_DESC: number = 14.5;
export const F_ROW_SUB: number = 13.5;
export const F_COUNT_PILL: number = 14;
export const F_CAPTION: number = 13;
export const F_CHART_LABEL: number = 12.5;

export const W_REGULAR: number = 400;
export const W_SEMIBOLD: number = 600;
export const W_BOLD: number = 700;

/* ---------------- 安全区与响应式 ---------------- */

/** 状态栏高度（沉浸式下顶部避让，EntryAbility 发布）。 */
export function avoidTop(): number {
  return AppStorage.get<number>('avoid_top') ?? 0;
}

/** 导航条高度（沉浸式下底部避让，EntryAbility 发布）。 */
export function avoidBottom(): number {
  return AppStorage.get<number>('avoid_bottom') ?? 0;
}

/** 宽屏断点（vp）：≥600 走平板双栏。 */
export const WIDE_BREAKPOINT: number = 600;
/** 平板上内容列的最大宽度（单列卡片流，只是更宽）。 */
export const CONTENT_MAX_WIDTH: number = 760;

/** 页面根容器 onAreaChange 里调用：把是否宽屏发布到 AppStorage is_wide。 */
export function publishWidth(widthVp: number): void {
  AppStorage.setOrCreate('is_wide', widthVp >= WIDE_BREAKPOINT);
}

/** 当前是否宽屏（平板 / 折叠展开）。 */
export function isWide(): boolean {
  return AppStorage.get<boolean>('is_wide') ?? false;
}
