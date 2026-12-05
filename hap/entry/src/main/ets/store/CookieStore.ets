import { hilog } from '@kit.PerformanceAnalysisKit';
// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

import preferences from '@ohos.data.preferences';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { MiyouApi } from '../core/MiyouApi';
import { NamedCookie } from '../core/Models';
import { AccountStore, Prefs } from './AccountStore';

/**
 * 登录态与设备标识持久化。对应 Android 版 store/CookieStore.kt。
 *
 * 凭证按账号隔离（`session_<id>`，见 AccountStore），设备标识全局共用（`device`），
 * 这样同时缓存多个账号也不会互相串号，换账号时设备指纹保持不变。
 */
export class CookieStore {
  private static appContext: common.Context | null = null;

  static initialize(context: common.Context): void {
    CookieStore.appContext = context.getApplicationContext() as common.Context;
  }

  static shared(): CookieStore {
    let c = CookieStore.appContext;
    if (c === null) {
      throw new Error('CookieStore not initialized');
    }
    return new CookieStore(c);
  }

  // ---- 静态便捷入口（页面/后台以当前账号语义直接调用） ----
  static deviceId(): string { return CookieStore.shared().deviceId(); }
  static deviceFp(): string { return CookieStore.shared().deviceFp(); }
  static deviceName(): string { return CookieStore.shared().deviceName(); }
  static deviceModel(): string { return CookieStore.shared().deviceModel(); }
  static accountId(): string | null { return CookieStore.shared().accountId(); }
  static ltuid(): string | null { return CookieStore.shared().ltuid(); }
  static stuid(): string | null { return CookieStore.shared().stuid(); }
  static cookieToken(): string | null { return CookieStore.shared().cookieToken(); }
  static ltoken(): string | null { return CookieStore.shared().ltoken(); }
  static stoken(): string | null { return CookieStore.shared().stoken(); }
  static mid(): string | null { return CookieStore.shared().mid(); }
  static roleUid(): string | null { return CookieStore.shared().roleUid(); }
  static roleRegion(): string | null { return CookieStore.shared().roleRegion(); }
  static stokenCookieStr(): string { return CookieStore.shared().stokenCookieStr(); }
  static recordCookieStr(): string { return CookieStore.shared().recordCookieStr(); }
  static fullCookie(): string { return CookieStore.shared().fullCookie(); }
  static saveRole(uid: string, region: string, nickname: string): void { CookieStore.shared().saveRole(uid, region, nickname); }
  static saveLoginTokens(stoken: string, mid: string, stuid: string): void { CookieStore.shared().saveLoginTokens(stoken, mid, stuid); }
  static normalize(): Promise<boolean> { return CookieStore.shared().normalize(); }
  static clear(): void { CookieStore.shared().clear(); }
  static lunaCookieFor(uid: string, region: string): string {
    let s = CookieStore.shared();
    let c = s.cookieByKind(s.lunaCookieKind());
    return c.length > 0 ? c : s.fullCookie();
  }

  private ctx: common.Context;
  private accounts: AccountStore;

  /** 账号级：登录凭证 + 角色缓存。accountId 为空时用当前账号（没有就新建）。 */
  private sp: preferences.Preferences;

  /** 设备级：与账号无关。 */
  private device: preferences.Preferences;

  constructor(context: common.Context, accountId: string | null = null) {
    this.ctx = context.getApplicationContext() as common.Context;
    this.accounts = new AccountStore(this.ctx);
    let id = accountId === null ? this.accounts.activeOrCreate() : accountId;
    this.sp = Prefs.get(this.ctx, AccountStore.prefsName(id));
    this.device = Prefs.get(this.ctx, 'device');
  }

  // ---- 设备标识（全局共用） ----

  deviceId(): string {
    let id = Prefs.getString(this.device, 'device_id');
    if (id === null) {
      id = util.generateRandomUUID(true);
      Prefs.put(this.device, 'device_id', id);
    }
    return id;
  }

  deviceFp(): string {
    // 优先返回官方注册过的指纹（7 天内），未注册的随机指纹会被战绩接口风控（5003）
    let reg = Prefs.getString(this.device, 'device_fp_registered');
    let regAt = Prefs.getLong(this.device, 'device_fp_registered_at');
    if (reg !== null && reg.trim().length > 0 && Date.now() - regAt < 7 * 24 * 60 * 60 * 1000) {
      return reg;
    }
    let fp = Prefs.getString(this.device, 'device_fp');
    if (fp === null) {
      let hex = '0123456789abcdef';
      let sb = '';
      for (let i = 0; i < 13; i++) {
        sb += hex.charAt(Math.floor(Math.random() * 16));
      }
      fp = sb;
      Prefs.put(this.device, 'device_fp', fp);
    }
    return fp;
  }

  deviceName(): string {
    let saved = Prefs.getString(this.device, 'device_name');
    if (saved !== null) {
      return saved;
    }
    // 鸿蒙侧没有 Build.MANUFACTURER/MODEL：用设备品牌占位，UI 层可覆写。
    let name = 'OpenHarmony Device';
    Prefs.put(this.device, 'device_name', name);
    return name;
  }

  deviceModel(): string {
    let saved = Prefs.getString(this.device, 'device_model');
    if (saved !== null) {
      return saved;
    }
    let model = 'OpenHarmony';
    Prefs.put(this.device, 'device_model', model);
    return model;
  }

  /** 已在官方注册过的设备指纹（7 天有效期），见 core/DeviceFp.ets。 */
  registeredFp(): string | null {
    return Prefs.getString(this.device, 'device_fp_registered');
  }

  registeredFpAt(): number {
    return Prefs.getLong(this.device, 'device_fp_registered_at');
  }

  saveRegisteredFp(fp: string): void {
    Prefs.put(this.device, 'device_fp_registered', fp);
    Prefs.put(this.device, 'device_fp_registered_at', Date.now());
  }

  // ---- 登录态（当前账号） ----

  isLoggedIn(): boolean {
    return this.get('cookie_token') !== null && this.get('account_id') !== null;
  }

  hasAnyCredential(): boolean {
    return this.get('cookie_token') !== null ||
      this.get('stoken') !== null ||
      this.get('login_ticket') !== null;
  }

  get(key: string): string | null {
    return Prefs.getString(this.sp, key);
  }

  put(key: string, value: string): void {
    Prefs.put(this.sp, key, value);
  }

  remove(key: string): void {
    Prefs.remove(this.sp, key);
  }

  /** 只清当前账号的凭证，不影响其他账号。 */
  clear(): void {
    Prefs.clear(this.sp);
  }

  roleUid(): string | null {
    return this.get('role_uid');
  }

  roleRegion(): string | null {
    return this.get('role_region');
  }

  roleNickname(): string | null {
    return this.get('role_nickname');
  }

  saveRole(uid: string, region: string, nickname: string): void {
    this.put('role_uid', uid);
    this.put('role_region', region);
    this.put('role_nickname', nickname);
  }

  /** 保存扫码/短信登录得到的 stoken 体系凭证。 */
  saveLoginTokens(stoken: string, mid: string, stuid: string): void {
    this.put('stoken', stoken);
    this.put('mid', mid);
    this.put('stuid', stuid);
    if (this.ltuid() === null) {
      this.put('ltuid', stuid);
    }
    // 换了账号就清掉旧角色缓存，避免 uid/region 串号导致签到 10002
    this.remove('role_uid');
    this.remove('role_region');
    this.remove('role_nickname');
  }

  /** 解析原始 Cookie 串并落盘。 */
  saveRawCookie(raw: string): void {
    let map = CookieStore.parseCookie(raw);
    let keys = Object.keys(map);
    for (let i = 0; i < keys.length; i++) {
      let k = keys[i];
      let v = map[k];
      if ((v as string).length > 0) {
        Prefs.put(this.sp, k, v as string);
      }
    }
  }

  /** 优先取 v1 key，缺失时回退 v2 key。 */
  private pick(first: string, second: string): string | null {
    let a = this.get(first);
    if (a !== null) {
      return a;
    }
    return this.get(second);
  }

  stuid(): string | null {
    return this.pick('stuid', 'stuid_v2');
  }

  stoken(): string | null {
    return this.pick('stoken', 'stoken_v2');
  }

  mid(): string | null {
    return this.pick('mid', 'mid_v2');
  }

  private joinPairs(pairs: Array<string>): string {
    return pairs.join(';');
  }

  /** 仅 stoken 体系的 Cookie（widget 实时数据用）。 */
  stokenCookieStr(): string {
    let parts: Array<string> = [];
    let su = this.stuid();
    let st = this.stoken();
    let md = this.mid();
    if (su !== null) {
      parts.push('stuid=' + su);
    }
    if (st !== null) {
      parts.push('stoken=' + st);
    }
    if (md !== null) {
      parts.push('mid=' + md);
    }
    return this.joinPairs(parts);
  }

  /** 胡桃工具箱风格：仅 account_id + cookie_token。 */
  cookieTokenCookieStr(): string {
    let parts: Array<string> = [];
    let aid = this.accountId();
    let ct = this.cookieToken();
    if (aid !== null) {
      parts.push('account_id=' + aid);
    }
    if (ct !== null) {
      parts.push('cookie_token=' + ct);
    }
    return this.joinPairs(parts);
  }

  /**
   * 战绩接口用 Cookie：对齐 Snap.Hutao 的 CookieType.Cookie（cookie_token 体系 + ltoken 体系）。
   */
  recordCookieStr(): string {
    let parts: Array<string> = [];
    let aid = this.accountId();
    let ct = this.cookieToken();
    let ltuid = this.ltuid();
    let ltoken = this.ltoken();
    if (aid !== null) {
      parts.push('account_id=' + aid);
    }
    if (ct !== null) {
      parts.push('cookie_token=' + ct);
    }
    if (ltuid !== null) {
      parts.push('ltuid=' + ltuid);
    }
    if (ltoken !== null) {
      parts.push('ltoken=' + ltoken);
    }
    return this.joinPairs(parts);
  }

  ltoken(): string | null {
    return this.pick('ltoken', 'ltoken_v2');
  }

  ltuid(): string | null {
    return this.pick('ltuid', 'ltuid_v2');
  }

  cookieToken(): string | null {
    return this.get('cookie_token');
  }

  accountId(): string | null {
    return this.get('account_id');
  }

  loginTicket(): string | null {
    return this.get('login_ticket');
  }

  loginUid(): string | null {
    return this.get('login_uid');
  }

  /**
   * 签到 / 社区接口可用的 Cookie 变体（按优先级，元素是「变体名 → Cookie 串」）。
   *
   * 米哈游这两组接口对登录态的接受面不一样：签到接口历史上吃 account_id+cookie_token，
   * 社区接口吃 ltoken，而扫码/短信登录拿到的只有 stoken 体系。所以这里把手上有的都列出来，
   * 由调用方逐个探一次（同一轮里只用第一个成功的，结果缓存进偏好）。
   */
  cookieCandidates(): Array<NamedCookie> {
    let list: Array<NamedCookie> = [];
    let cookieTokenCookie = this.cookieTokenCookieStr();
    if (cookieTokenCookie.length > 0) {
      list.push(new NamedCookie('cookie_token', cookieTokenCookie));
    }
    let lt = this.ltoken();
    let ltuid = this.ltuid();
    if (lt !== null || ltuid !== null) {
      let ltokenCookie = '';
      if (ltuid !== null) {
        ltokenCookie += 'ltuid=' + ltuid;
      }
      if (lt !== null) {
        if (ltokenCookie.length > 0) {
          ltokenCookie += '; ';
        }
        ltokenCookie += 'ltoken=' + lt;
      }
      list.push(new NamedCookie('ltoken', ltokenCookie));
    }
    let stokenCookie = this.stokenCookieStr();
    if (stokenCookie.length > 0) {
      list.push(new NamedCookie('stoken', stokenCookie));
    }
    let full = this.fullCookie();
    let dup = false;
    for (let i = 0; i < list.length; i++) {
      if (list[i].cookie === full) {
        dup = true;
        break;
      }
    }
    if (full.length > 0 && !dup) {
      list.push(new NamedCookie('full', full));
    }
    return list;
  }

  /** 上次探明可用的签到 Cookie 变体名（cookie_token / ltoken / stoken / full）。 */
  lunaCookieKind(): string | null {
    return this.get('luna_cookie_kind');
  }

  saveLunaCookieKind(kind: string): void {
    this.put('luna_cookie_kind', kind);
  }

  /** 上次探明可用的社区 Cookie 变体名。 */
  bbsCookieKind(): string | null {
    return this.get('bbs_cookie_kind');
  }

  saveBbsCookieKind(kind: string): void {
    this.put('bbs_cookie_kind', kind);
  }

  /** 按变体名取出当前 Cookie；取不到返回空串。 */
  cookieByKind(kind: string | null): string {
    if (kind === null || kind.length === 0) {
      return '';
    }
    let all = this.cookieCandidates();
    for (let i = 0; i < all.length; i++) {
      if (all[i].name === kind) {
        return all[i].cookie;
      }
    }
    return '';
  }

  /** 生成携带全部已归一化 token 的 Cookie 串。 */
  fullCookie(): string {
    let parts: Array<string> = [];
    let add = (k: string, v: string | null): void => {
      if (v !== null) {
        parts.push(k + '=' + v);
      }
    };
    add('stuid', this.stuid());
    add('stoken', this.stoken());
    add('mid', this.mid());
    add('ltuid', this.ltuid());
    add('ltoken', this.ltoken());
    add('account_id', this.accountId());
    add('cookie_token', this.cookieToken());
    return this.joinPairs(parts);
  }

  /**
   * 归一化登录态：优先用 login_ticket 换 stoken，再用 stoken 换 cookie_token / ltoken。
   * 返回是否成功获得可用的 cookie_token。
   */
  async normalize(): Promise<boolean> {
    if (this.cookieToken() !== null && this.accountId() !== null) {
      return true;
    }

    let curStoken = this.stoken();
    let curStuid = this.stuid();
    let curMid = this.mid();

    let ticket = this.loginTicket();
    let loginUid = this.loginUid();
    if (curStoken === null && ticket !== null && loginUid !== null) {
      let tokens = await MiyouApi.fetchTokensByLoginTicket(ticket, loginUid);
      // token_type 1 = stoken
      let st = tokens.get(1);
      if (st !== undefined) {
        curStoken = st;
        this.put('stoken', st);
        if (curStuid === null) {
          this.put('stuid', loginUid);
          curStuid = loginUid;
        }
      }
      let lt = tokens.get(2);
      if (lt !== undefined) {
        this.put('ltoken', lt);
        if (this.ltuid() === null) {
          this.put('ltuid', loginUid);
        }
      }
    }

    if (curStoken !== null && curStuid !== null) {
      let suid: string = curStuid;
      let stk: string = curStoken;
      let curMidStr: string = curMid === null ? '' : curMid;

      // 新 Passport 交换接口（POST JSON）：stoken → cookie_token / ltoken
      let nowCookie = await MiyouApi.exchangeTokenByStoken(stk, curMidStr, suid,
        this.deviceId(), this.deviceFp(), 4);
      if (nowCookie !== null && nowCookie.token.length > 0) {
        this.put('cookie_token', nowCookie.token);
        let aid = nowCookie.aid.length > 0 ? nowCookie.aid : (nowCookie.uid.length > 0 ? nowCookie.uid : suid);
        this.put('account_id', aid);
      } else {
        // 旧接口兜底（部分账号仍然只有这条路）
        let info = await MiyouApi.fetchCookieTokenByStoken(suid, stk, curMidStr,
          this.deviceId(), this.deviceFp());
        if (info !== null && info.cookieToken.length > 0) {
          this.put('cookie_token', info.cookieToken);
          let aid = info.accountId.length > 0 ? info.accountId : (info.uid.length > 0 ? info.uid : suid);
          this.put('account_id', aid);
        }
      }

      let nowLtoken = await MiyouApi.exchangeTokenByStoken(stk, curMidStr, suid,
        this.deviceId(), this.deviceFp(), 2);
      if (nowLtoken !== null && nowLtoken.token.length > 0) {
        this.put('ltoken', nowLtoken.token);
        if (this.ltuid() === null) {
          this.put('ltuid', nowLtoken.aid.length > 0 ? nowLtoken.aid : suid);
        }
      } else {
        let lt2 = await MiyouApi.fetchLtokenByStoken(suid, stk, curMidStr,
          this.deviceId(), this.deviceFp());
        if (lt2 !== null && lt2.length > 0) {
          this.put('ltoken', lt2);
          if (this.ltuid() === null) {
            this.put('ltuid', suid);
          }
        }
      }
    }

    return this.cookieToken() !== null && this.accountId() !== null;
  }

  /**
   * 强制刷新登录凭证：stoken → cookie_token / ltoken（不判断已有值是否为 null）。
   * cookie_token 有效期很短，长期放置后 game_record / character/list 一律回 -100，
   * 靠本方法续期；stoken 本身失效时返回 false。
   */
  async refreshTokens(): Promise<boolean> {
    let stk = this.stoken();
    let suid = this.stuid();
    let curMidStr = this.mid() === null ? '' : (this.mid() as string);
    if (stk === null || suid === null) {
      return false;
    }
    let got = false;
    let nowCookie = await MiyouApi.exchangeTokenByStoken(stk, curMidStr, suid,
      this.deviceId(), this.deviceFp(), 4);
    hilog.error(0xC0DE, 'TokenRefresh', 'ex4 null=%{public}s toklen=%{public}d tok=%{public}s stored=%{public}s', nowCookie === null ? '1' : '0', nowCookie === null ? -1 : nowCookie.token.length, nowCookie === null ? '' : nowCookie.token.slice(0, 24), (this.get('cookie_token') || '').slice(0, 24));
    if (nowCookie !== null && nowCookie.token.length > 0) {
      this.put('cookie_token', nowCookie.token);
      let aid = nowCookie.aid.length > 0 ? nowCookie.aid : (nowCookie.uid.length > 0 ? nowCookie.uid : suid);
      this.put('account_id', aid);
      got = true;
    }
    let nowLtoken = await MiyouApi.exchangeTokenByStoken(stk, curMidStr, suid,
      this.deviceId(), this.deviceFp(), 2);
    hilog.error(0xC0DE, 'TokenRefresh', 'ex2 null=%{public}s toklen=%{public}d', nowLtoken === null ? '1' : '0', nowLtoken === null ? -1 : nowLtoken.token.length);
    if (nowLtoken !== null && nowLtoken.token.length > 0) {
      this.put('ltoken', nowLtoken.token);
      if (this.ltuid() === null) {
        this.put('ltuid', nowLtoken.aid.length > 0 ? nowLtoken.aid : suid);
      }
      got = true;
    }
    return got;
  }

  /** 节流版刷新：2 小时内只刷一次；force 时不看时间戳。结果写进偏好供诊断。 */
  async ensureFreshTokens(force: boolean = false): Promise<boolean> {
    if (this.stoken() === null) {
      return false;
    }
    let last = this.get('tokens_refreshed_at');
    let lastAt = last === null ? 0 : parseInt(last, 10);
    if (!force && !isNaN(lastAt) && Date.now() - lastAt < 2 * 3600 * 1000) {
      return true;
    }
    let ok = await this.refreshTokens();
    if (ok) {
      this.put('tokens_refreshed_at', Date.now().toString());
    }
    return ok;
  }

  /** 后台统一刷新所有账号的凭证，避免长期不用导致 cookie 失效（由 AccountStore 节流）。 */
  accountIdForDisplay(): string | null {
    return this.accountId();
  }

  /** 解析 "k=v; k2=v2" 形式的 Cookie 串。 */
  static parseCookie(raw: string): Record<string, string> {
    let map: Record<string, string> = {};
    let parts = raw.split(';');
    for (let i = 0; i < parts.length; i++) {
      let part = parts[i];
      let idx = part.indexOf('=');
      if (idx <= 0) {
        continue;
      }
      let k = part.substring(0, idx).trim();
      let v = part.substring(idx + 1).trim();
      if (k.length > 0) {
        map[k] = v;
      }
    }
    return map;
  }
}
