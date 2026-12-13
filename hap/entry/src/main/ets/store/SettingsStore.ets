// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

import preferences from '@ohos.data.preferences';
import { common } from '@kit.AbilityKit';
import { Prefs } from './AccountStore';

/**
 * 应用设置。对应 Android 版 store/SettingsStore.kt。
 * watch/ 相关的 Shizuku / 手表同步设置是 Android 专属依赖，不移植。
 */
export class SettingsStore {
  static readonly ACCENT_AUTO = -1;
  static readonly ACCENT_COUNT = 6;

  private static appContext: common.Context | null = null;

  /** UI 层在 EntryAbility 调 SettingsStore.initialize(this.context)。 */
  static initialize(context: common.Context): void {
    SettingsStore.appContext = context.getApplicationContext() as common.Context;
  }

  /** 兼容需要默认实例的调用点（如 CaptchaSolver.solve 的参数由 UI 传入，通常不需要）。 */
  /** 静态便捷入口：页面直接读写"已完成引导"标记。 */
  static get onboardingDone(): boolean {
    let c = SettingsStore.appContext;
    return c === null ? false : new SettingsStore(c).getOnboardingDone();
  }

  static set onboardingDone(v: boolean) {
    let c = SettingsStore.appContext;
    if (c !== null) {
      new SettingsStore(c).setOnboardingDone(v);
    }
  }

  static shared(): SettingsStore | null {
    let c = SettingsStore.appContext;
    return c === null ? null : new SettingsStore(c);
  }

  private sp: preferences.Preferences;

  constructor(context: common.Context) {
    this.sp = Prefs.get(context.getApplicationContext() as common.Context, 'settings');
  }

  getSeamlessCaptcha(): boolean {
    return Prefs.getBool(this.sp, 'seamless_captcha', false);
  }

  setSeamlessCaptcha(value: boolean): void {
    Prefs.put(this.sp, 'seamless_captcha', value);
  }

  /**
   * 打码接口地址。留空表示未配置，此时无感验证自动回退到网页手动验证。
   * 不预置任何第三方地址：本应用全局禁用明文流量，
   * 只有 https 地址才可能真正生效。
   */
  getCaptchaApi(): string {
    let v = Prefs.getString(this.sp, 'captcha_api');
    return v === null ? '' : v;
  }

  setCaptchaApi(value: string): void {
    Prefs.put(this.sp, 'captcha_api', value);
  }

  getCaptchaUserkey(): string {
    let v = Prefs.getString(this.sp, 'captcha_userkey');
    return v === null ? '' : v;
  }

  setCaptchaUserkey(value: string): void {
    Prefs.put(this.sp, 'captcha_userkey', value);
  }

  /**
   * 主题强调色：0..5 对应 Blue/Teal/Purple/Rose/Orange/Green 六套色板，
   * ACCENT_AUTO 表示跟随系统（鸿蒙侧取不到动态取色时由 UI 层回落 Blue）。
   */
  getThemeAccent(): number {
    return Prefs.getInt(this.sp, 'theme_accent', SettingsStore.ACCENT_AUTO);
  }

  setThemeAccent(value: number): void {
    Prefs.put(this.sp, 'theme_accent', value);
  }

  getBackgroundSource(): number {
    return Prefs.getInt(this.sp, 'background_source', 0);
  }

  setBackgroundSource(value: number): void {
    Prefs.put(this.sp, 'background_source', value);
  }

  /** 背景材质：0=无（原图清晰） 1=磨砂（云母风格） 2=亚克力（轻模糊+雾面）。 */
  getBgEffect(): number {
    return Prefs.getInt(this.sp, 'bg_effect', 0);
  }

  setBgEffect(value: number): void {
    Prefs.put(this.sp, 'bg_effect', value);
  }

  /** 磨砂程度（0-10）：雾面浓淡，与亚克力程度各自独立保存。 */
  getFrostLevel(): number {
    return Prefs.getInt(this.sp, 'bg_frost_level', 3);
  }

  setFrostLevel(value: number): void {
    Prefs.put(this.sp, 'bg_frost_level', value);
  }

  /** 亚克力程度（0-10）：模糊与雾面强度，与磨砂程度各自独立保存。 */
  getAcrylicLevel(): number {
    return Prefs.getInt(this.sp, 'bg_acrylic_level', 3);
  }

  setAcrylicLevel(value: number): void {
    Prefs.put(this.sp, 'bg_acrylic_level', value);
  }

  /** 是否已完成首次引导页（免责声明 + 隐私政策 + 输入同意语）。 */
  getOnboardingDone(): boolean {
    return Prefs.getBool(this.sp, 'onboarding_done', false);
  }

  setOnboardingDone(value: boolean): void {
    Prefs.put(this.sp, 'onboarding_done', value);
  }

  getCharSource(): number {
    return Prefs.getInt(this.sp, 'char_source', 0);
  }

  setCharSource(value: number): void {
    Prefs.put(this.sp, 'char_source', value);
  }

  // ---------------- 外观 ----------------

  /** 六套主题强调色板（与 SettingsPage 的 ACCENT_COLORS、Android colors_m3.xml 一致）。 */
  static readonly ACCENT_COLORS: Array<string> = ['#2E5AD8', '#006A6A', '#6146CC', '#AF2362', '#8E4E00', '#006D41'];

  /** 取主题强调色：0..5 对应色板，ACCENT_AUTO（旧「跟随系统」值）或非法值回落 Blue。 */
  static accentColor(value: number): string {
    return SettingsStore.ACCENT_COLORS[value >= 0 && value < SettingsStore.ACCENT_COLORS.length ? value : 0];
  }

  /** 暗夜模式：0=跟随系统 1=浅色 2=深色。 */
  getNightMode(): number {
    return Prefs.getInt(this.sp, 'night_mode', 0);
  }

  setNightMode(value: number): void {
    Prefs.put(this.sp, 'night_mode', value);
  }
}
