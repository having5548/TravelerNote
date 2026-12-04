// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

import preferences from '@ohos.data.preferences';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { CookieStore } from './CookieStore';

/**
 * 共享偏好辅助：把 Android 的多份 SharedPreferences（按 name 隔离的 XML 文件）
 * 映射为鸿蒙 preferences 的多个实例。同步接口足够快（底层是内存缓存 + 异步落盘）。
 *
 * Android 版用 EncryptedSharedPreferences 的地方，鸿蒙侧直接明文保存
 * （行为保持一致：凭证仍然只存本应用沙箱目录，无系统级加密差异说明）。
 */
export class Prefs {
  /** 缓存已打开的实例，避免重复 getPreferencesSync。 */
  private static cache: Map<string, preferences.Preferences> = new Map();

  static get(context: common.Context, name: string): preferences.Preferences {
    let hit = Prefs.cache.get(name);
    if (hit !== undefined) {
      return hit;
    }
    let opts: preferences.Options = { name: name };
    let p = preferences.getPreferencesSync(context, opts);
    Prefs.cache.set(name, p);
    return p;
  }

  static getString(p: preferences.Preferences, key: string): string | null {
    let v = p.getSync(key, '') as preferences.ValueType;
    if (typeof v !== 'string' || (v as string).length === 0) {
      return null;
    }
    return v as string;
  }

  static getLong(p: preferences.Preferences, key: string): number {
    let v = p.getSync(key, 0) as preferences.ValueType;
    return typeof v === 'number' ? v : 0;
  }

  static getBool(p: preferences.Preferences, key: string, def: boolean): boolean {
    let v = p.getSync(key, def) as preferences.ValueType;
    return typeof v === 'boolean' ? v : def;
  }

  static getInt(p: preferences.Preferences, key: string, def: number): number {
    let v = p.getSync(key, def) as preferences.ValueType;
    return typeof v === 'number' ? Math.trunc(v) : def;
  }

  static put(p: preferences.Preferences, key: string, value: preferences.ValueType): void {
    p.putSync(key, value);
    p.flush();
  }

  static remove(p: preferences.Preferences, key: string): void {
    p.deleteSync(key);
    p.flush();
  }

  static clear(p: preferences.Preferences): void {
    p.clearSync();
    p.flush();
  }

  static keys(p: preferences.Preferences): Array<string> {
    let all = p.getAllSync() as Record<string, preferences.ValueType>;
    let out: Array<string> = [];
    for (let k of Object.keys(all)) {
      out.push(k);
    }
    return out;
  }

  static getStringOf(p: preferences.Preferences, key: string): string | null {
    let all = p.getAllSync() as Record<string, preferences.ValueType>;
    let v = all[key];
    return typeof v === 'string' && (v as string).length > 0 ? v as string : null;
  }
}

/**
 * 多账号管理（对齐胡桃工具箱"同时缓存多个账号"的思路）。对应 Android 版 store/AccountStore.kt。
 *
 * - 索引存在 `accounts` 里：账号 id 列表 + 当前账号 + 上次刷新时间；
 * - 每个账号的凭证独立存在 `session_<id>` 里，互不干扰；
 * - 设备标识（device_id / 指纹）与账号无关，单独存在 `device` 里；
 * - 老版本只有一个 `session`：首次启动会把它迁移成第一个账号，保持已登录状态。
 */
export class AccountStore {
  private static readonly INDEX_PREFS = 'accounts';
  private static readonly LEGACY_PREFS = 'session';
  private static readonly DEVICE_PREFS = 'device';
  private static readonly KEY_IDS = 'ids';
  private static readonly KEY_ACTIVE = 'active';
  private static readonly KEY_LAST_REFRESH = 'last_refresh';

  private static readonly DEVICE_KEYS: Array<string> = [
    'device_id', 'device_fp', 'device_name', 'device_model',
    'device_fp_registered', 'device_fp_registered_at'
  ];

  /** UI 层在 EntryAbility 调 AccountStore.initialize(this.context) 注入；构造函数仍保留 context 入参。 */
  private static appContext: common.Context | null = null;

  static initialize(context: common.Context): void {
    AccountStore.appContext = context.getApplicationContext() as common.Context;
  }

  /** 兼容无 context 的调用点（AccountRefresher / BackgroundEngine）。 */
  static shared(): AccountStore | null {
    let c = AccountStore.appContext;
    return c === null ? null : new AccountStore(c);
  }

  static prefsName(id: string): string {
    return 'session_' + id;
  }

  static ids(): Array<string> {
    let s = AccountStore.shared();
    return s === null ? [] : s.ids();
  }

  static activeId(): string | null {
    let s = AccountStore.shared();
    return s === null ? null : s.activeId();
  }

  static label(id: string): string {
    let s = AccountStore.shared();
    return s === null ? id : s.label(id);
  }

  static setActive(id: string): void {
    let s = AccountStore.shared();
    if (s !== null) {
      s.setActive(id);
    }
  }

  static createActive(): string {
    let s = AccountStore.shared();
    return s === null ? '' : s.createActive();
  }

  private ctx: common.Context;
  private index: preferences.Preferences;

  constructor(context: common.Context) {
    this.ctx = context.getApplicationContext() as common.Context;
    this.index = Prefs.get(this.ctx, AccountStore.INDEX_PREFS);
    this.migrateLegacyIfNeeded();
  }

  private accountPrefs(id: string): preferences.Preferences {
    return Prefs.get(this.ctx, AccountStore.prefsName(id));
  }

  ids(): Array<string> {
    let raw = Prefs.getString(this.index, AccountStore.KEY_IDS);
    if (raw === null) {
      return [];
    }
    let parts = raw.split(',');
    let out: Array<string> = [];
    for (let i = 0; i < parts.length; i++) {
      if (parts[i].length > 0) {
        out.push(parts[i]);
      }
    }
    return out;
  }

  private saveIds(list: Array<string>): void {
    Prefs.put(this.index, AccountStore.KEY_IDS, list.join(','));
  }

  activeId(): string | null {
    return Prefs.getString(this.index, AccountStore.KEY_ACTIVE);
  }

  setActive(id: string): void {
    Prefs.put(this.index, AccountStore.KEY_ACTIVE, id);
  }

  /** 当前账号 id；没有就新建一个空账号。 */
  activeOrCreate(): string {
    let id = this.activeId();
    return id === null ? this.createActive() : id;
  }

  /** 新建一个空账号并设为当前账号（用于"添加账号"后走登录流程）。 */
  createActive(): string {
    let id = 'u' + util.generateRandomUUID(true).replace(/-/g, '').substring(0, 6);
    let all = this.ids();
    all.push(id);
    this.saveIds(all);
    this.setActive(id);
    return id;
  }

  remove(id: string): void {
    Prefs.clear(this.accountPrefs(id));
    let rest: Array<string> = [];
    let all = this.ids();
    for (let i = 0; i < all.length; i++) {
      if (all[i] !== id) {
        rest.push(all[i]);
      }
    }
    this.saveIds(rest);
    if (this.activeId() === id) {
      let next = rest.length > 0 ? rest[0] : '';
      Prefs.put(this.index, AccountStore.KEY_ACTIVE, next);
    }
  }

  hasCredential(id: string): boolean {
    let p = this.accountPrefs(id);
    return Prefs.getStringOf(p, 'cookie_token') !== null ||
      Prefs.getStringOf(p, 'stoken') !== null ||
      Prefs.getStringOf(p, 'login_ticket') !== null;
  }

  /** 账号展示名：昵称（UID）→ UID → 短 id。 */
  label(id: string): string {
    let p = this.accountPrefs(id);
    let nick = Prefs.getStringOf(p, 'role_nickname');
    let uid = Prefs.getStringOf(p, 'role_uid');
    if (nick !== null && uid !== null) {
      return nick + '（UID ' + uid + '）';
    }
    if (uid !== null) {
      return 'UID ' + uid;
    }
    if (nick !== null) {
      return nick;
    }
    return '账号 ' + id;
  }

  /** 上次统一刷新凭证的时间（用于"定时刷新"节流）。 */
  lastRefreshAt(): number {
    return Prefs.getLong(this.index, AccountStore.KEY_LAST_REFRESH);
  }

  markRefreshed(): void {
    Prefs.put(this.index, AccountStore.KEY_LAST_REFRESH, Date.now());
  }

  devicePrefs(): preferences.Preferences {
    return Prefs.get(this.ctx, AccountStore.DEVICE_PREFS);
  }

  /**
   * 老版本只有一个 `session`：迁移成第一个账号，
   * 并把其中的设备标识挪到 `device`（设备级），避免换账号时设备 id 变化触发风控。
   */
  private migrateLegacyIfNeeded(): void {
    if (this.ids().length > 0) {
      return;
    }
    let legacy = Prefs.get(this.ctx, AccountStore.LEGACY_PREFS);
    let all = legacy.getAllSync() as Record<string, preferences.ValueType>;
    let keys = Object.keys(all);
    if (keys.length === 0) {
      return;
    }

    let device = Prefs.get(this.ctx, AccountStore.DEVICE_PREFS);
    for (let i = 0; i < AccountStore.DEVICE_KEYS.length; i++) {
      let key = AccountStore.DEVICE_KEYS[i];
      let v = all[key];
      if (typeof v === 'string') {
        Prefs.put(device, key, v as string);
      }
    }

    let hasCredential = Prefs.getStringOf(legacy, 'cookie_token') !== null ||
      Prefs.getStringOf(legacy, 'stoken') !== null ||
      Prefs.getStringOf(legacy, 'login_ticket') !== null;
    if (hasCredential) {
      let id = 'u' + util.generateRandomUUID(true).replace(/-/g, '').substring(0, 6);
      let target = Prefs.get(this.ctx, AccountStore.prefsName(id));
      for (let i = 0; i < keys.length; i++) {
        let v = all[keys[i]];
        if (typeof v === 'string') {
          Prefs.put(target, keys[i], v as string);
        }
      }
      this.saveIds([id]);
      this.setActive(id);
    }
    Prefs.clear(legacy);
  }
}

/**
 * 多账号凭证的"定时刷新"。对应 Android 版 store/AccountRefresher.kt。
 *
 * Android 上不引入 WorkManager（避免新增依赖），采用前台触发 + 节流：
 * 每次打开应用检查一次，距上次刷新超过 6 小时就把所有已保存账号的
 * stoken → cookie_token / ltoken 重新换一遍，降低长期不用导致 cookie 失效的概率。
 */
export class AccountRefresher {
  /** 刷新间隔：6 小时。 */
  private static readonly INTERVAL_MS = 6 * 3600 * 1000;

  static refreshIfDue(context: common.Context): void {
    let accounts = new AccountStore(context);
    if (Date.now() - accounts.lastRefreshAt() < AccountRefresher.INTERVAL_MS) {
      return;
    }
    // ArkTS 无协程：发起异步任务，UI 层无需等待结果。
    AccountRefresher.refreshAll(context).then(() => {
    }).catch(() => {
    });
  }

  /** 手动强制刷新所有账号，返回成功刷新的账号数。 */
  static async refreshAll(context: common.Context): Promise<number> {
    let accounts = new AccountStore(context);
    let count = 0;
    let all = accounts.ids();
    for (let i = 0; i < all.length; i++) {
      let id = all[i];
      if (!accounts.hasCredential(id)) {
        continue;
      }
      let store = new CookieStore(context, id);
      try {
        let ok = await store.normalize();
        if (ok) {
          count++;
        }
      } catch (e) {
        // 单个账号失败不影响其他账号
      }
    }
    accounts.markRefreshed();
    return count;
  }
}
