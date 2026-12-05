import { hilog } from '@kit.PerformanceAnalysisKit';
// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

import { DS } from './Ds';
import { Rsa } from './Rsa';
import { Http, HttpResult } from './Http';
import { ApiConst } from './ApiConst';
import {
  J, NamedCookie, SignResult, GeetestChallenge, VerificationPass, RolesResult, GameRole,
  parseApiResp, parseGeetestChallenge, parseVerificationPass, parseRolesResult,
  parseTokens, parseCookieAccountInfo, parseExchangeToken, parseWidgetResult,
  parseQrTicket, parseQrStatus, parseCaptchaSent, parseLoginTokens,
  parseSpiralAbyss, parseRoleCombat, parseLunaInfo, parseLunaHome, parseLunaSign,
  parseLunaResignInfo, parseBbsMissions,
  WidgetResult, SpiralAbyss, RoleCombat, LunaInfo, LunaHome, LunaSignResult,
  LunaResignInfo, BbsMissions, QrTicket, QrStatus, CaptchaSent, LoginTokens,
  CookieAccountInfo, ExchangeToken
} from './Models';
import { util } from '@kit.ArkTS';

/**
 * 米游社相关接口封装（对应 Android 版 net/MiyouApi.kt）。
 *
 * Kotlin 版是同步 object；鸿蒙 Http 是异步的，所以这里全部改成 async 静态方法。
 * Cookie 一律由参数传入，MiyouApi 本身不持有任何账号状态，也不依赖 Context。
 */

/** 短信验证码发送回包：sent 为解析出的验证码信息，aigis 为 x-rpc-aigis 头原样字符串。 */
export class SmsCaptchaResp {
  sent: CaptchaSent | null;
  aigis: string;

  constructor(sent: CaptchaSent | null, aigis: string) {
    this.sent = sent;
    this.aigis = aigis;
  }
}

/** 短信登录回包：tokens 为登录凭证，aigis 为人机验证头原样字符串。 */
export class SmsLoginResp {
  tokens: LoginTokens | null;
  aigis: string;

  constructor(tokens: LoginTokens | null, aigis: string) {
    this.tokens = tokens;
    this.aigis = aigis;
  }
}

/** widget v2 的候选参数组合（对应 Kotlin 局部 data class Try）。 */
class WidgetTry {
  clientType: string;
  version: string;
  ua: string;
  referer: string;
  salt: string;

  constructor(clientType: string, version: string, ua: string, referer: string, salt: string) {
    this.clientType = clientType;
    this.version = version;
    this.ua = ua;
    this.referer = referer;
    this.salt = salt;
  }
}

export class MiyouApi {
  private static baseHeaders(deviceId: string, clientType: string, version: string, ua: string): Map<string, string> {
    let headers = new Map<string, string>();
    headers.set('x-rpc-client_type', clientType);
    headers.set('x-rpc-app_version', version);
    headers.set('x-rpc-device_id', deviceId);
    headers.set('User-Agent', ua);
    headers.set('Accept-Encoding', 'gzip');
    headers.set('Accept', 'application/json');
    return headers;
  }

  // ---------- 社区（论坛）签到：只在用户手动点击时调用，不参与自动流程 ----------

  private static bbsSignHeaders(deviceId: string, deviceFp: string): Map<string, string> {
    let headers = MiyouApi.baseHeaders(deviceId, '2', ApiConst.BBS_VERSION, ApiConst.UA_MOBILE);
    headers.set('DS', DS.gen1(ApiConst.BBS_SALT));
    headers.set('x-rpc-channel', 'miyousheluodi');
    headers.set('x-rpc-verify_key', ApiConst.APP_ID);
    headers.set('x-rpc-device_fp', deviceFp);
    headers.set('x-rpc-device_name', 'Mi 10');
    headers.set('x-rpc-device_model', 'Mi 10');
    headers.set('x-rpc-sys_version', '12');
    headers.set('x-rpc-h265_supported', '1');
    headers.set('x-rpc-csm_source', 'home');
    headers.set('Referer', ApiConst.APP_REFERER);
    return headers;
  }

  private static retcodeOf(raw: string): string {
    let obj = J.root(raw);
    if (obj === null) {
      return '未知';
    }
    let v: Object = obj['retcode'];
    if (typeof v === 'number') {
      return (v as number).toString();
    }
    if (typeof v === 'string') {
      return v as string;
    }
    return '未知';
  }

  private static blankTo(message: string, fallback: string): string {
    return message.trim().length > 0 ? message : fallback;
  }

  /** 米游社社区签到（仅原神分区 gids=2）。仅限用户手动触发。 */
  static async signIn(cookie: string, deviceId: string, deviceFp: string): Promise<SignResult> {
    let body = '{"gids": "2"}';
    let headers = MiyouApi.bbsSignHeaders(deviceId, deviceFp);
    headers.set('DS', DS.gen2(ApiConst.X6_SALT, body, ''));
    headers.set('Cookie', cookie);

    let resp = await Http.post(ApiConst.SIGN_IN_URL, body, headers);
    let parsed = parseApiResp(resp.body);
    if (parsed.retcode === 0) {
      return new SignResult(true, false, false, MiyouApi.blankTo(parsed.message, '社区签到成功'), resp.body);
    }
    if (parsed.retcode === 1034) {
      return new SignResult(false, false, true, '需要人机验证', resp.body);
    }
    if (parsed.retcode === -5003 || parsed.retcode === 1008) {
      return new SignResult(true, true, false, MiyouApi.blankTo(parsed.message, '社区今日已签到'), resp.body);
    }
    // 服务端在「今天已打过卡」时也可能回 0 以外的普通码 +「打卡失败或重复打卡」，按文案兜底
    if (parsed.message.indexOf('重复打卡') >= 0 || parsed.message.indexOf('已签到') >= 0) {
      return new SignResult(true, true, false, parsed.message, resp.body);
    }
    if (parsed.retcode === -100) {
      return new SignResult(false, false, false, '登录态已过期', resp.body);
    }
    let msg = MiyouApi.blankTo(parsed.message, 'retcode=' + MiyouApi.retcodeOf(resp.body));
    return new SignResult(false, false, false, '签到失败：' + msg, resp.body);
  }

  /**
   * 查询社区每日打卡任务状态（mission 58 = 今日签到）+ 米游币（余额 / 今日收支）。
   * 这是只读查询，不会触发签到；返回 null 表示查询失败。自动流程允许调用本方法。
   */
  static async fetchBbsMissions(cookie: string, deviceId: string = ''): Promise<BbsMissions | null> {
    try {
      let url = ApiConst.BBS_MISSIONS_URL + '?point_sn=myb';
      // 社区接口的现行口径（对齐胡桃重制版 Bbs/User/UserClient）：
      // client_type 2 + 新版 K2 盐的 Gen1 签名 + 2.119.0 + 移动端 UA + bbs Referer，Cookie 用 stoken
      let headers = MiyouApi.baseHeaders(deviceId, '2', ApiConst.BBS_VERSION_CURRENT, ApiConst.UA_MOBILE_CURRENT);
      headers.set('DS', DS.gen1(ApiConst.K2_SALT_CURRENT));
      headers.set('Referer', ApiConst.BBS_REFERER);
      headers.set('Cookie', cookie);
      let resp = await Http.get(url, headers);
      return parseBbsMissions(resp.body);
    } catch (e) {
      return null;
    }
  }

  /** 只关心"今天签到没有"的旧入口（社区签到状态显示用）。 */
  static async fetchBbsSignedToday(cookie: string): Promise<boolean | null> {
    let missions = await MiyouApi.fetchBbsMissions(cookie);
    return missions === null ? null : missions.signedToday;
  }

  /** 用已通过验证的 challenge 重试社区签到。仅限用户手动触发。 */
  static async signInWithChallenge(cookie: string, deviceId: string, deviceFp: string, challenge: string): Promise<SignResult> {
    let body = '{"gids": "2"}';
    let headers = MiyouApi.bbsSignHeaders(deviceId, deviceFp);
    headers.set('DS', DS.gen2(ApiConst.X6_SALT, body, ''));
    headers.set('x-rpc-challenge', challenge);
    headers.set('Cookie', cookie);

    let resp = await Http.post(ApiConst.SIGN_IN_URL, body, headers);
    let parsed = parseApiResp(resp.body);
    if (parsed.retcode === 0) {
      return new SignResult(true, false, false, MiyouApi.blankTo(parsed.message, '社区签到成功'), resp.body);
    }
    if (parsed.retcode === 1034) {
      return new SignResult(false, false, true, '需要人机验证', resp.body);
    }
    if (parsed.retcode === -5003 || parsed.retcode === 1008) {
      return new SignResult(true, true, false, MiyouApi.blankTo(parsed.message, '社区今日已签到'), resp.body);
    }
    // 与 signIn 同口径：人机验证后重试若撞上「重复打卡」，说明今天其实已经签过
    if (parsed.message.indexOf('重复打卡') >= 0 || parsed.message.indexOf('已签到') >= 0) {
      return new SignResult(true, true, false, parsed.message, resp.body);
    }
    let msg = MiyouApi.blankTo(parsed.message, 'retcode=' + parsed.retcode);
    return new SignResult(false, false, false, msg, resp.body);
  }

  /** 初始化社区签到的人机验证（极验）。 */
  static async createVerification(cookie: string, deviceId: string, deviceFp: string): Promise<GeetestChallenge | null> {
    let headers = MiyouApi.bbsSignHeaders(deviceId, deviceFp);
    headers.set('Cookie', cookie);
    let resp = await Http.get(ApiConst.CREATE_VERIFICATION_URL, headers);
    return parseGeetestChallenge(resp.body);
  }

  /** 提交极验结果，换取可直接放进 x-rpc-challenge 的 challenge。 */
  static async verifyVerification(cookie: string, deviceId: string, deviceFp: string,
    gtChallenge: string, validate: string, seccode: string): Promise<VerificationPass | null> {
    let body = '{"geetest_challenge":"' + gtChallenge +
      '","geetest_validate":"' + validate +
      '","geetest_seccode":"' + seccode + '"}';
    let headers = MiyouApi.bbsSignHeaders(deviceId, deviceFp);
    headers.set('Cookie', cookie);
    let resp = await Http.post(ApiConst.VERIFY_VERIFICATION_URL, body, headers);
    return parseVerificationPass(resp.body);
  }

  /**
   * 国服取角色的官方通道，对齐 Snap.Hutao.Remastered 的 BindingClient2.GetUserGameRolesBySTokenAsync：
   * 主机 api-takumi.miyoushe.com、x-rpc-client_type: 2、DS1 + 新 K2 盐、Cookie 只带 stoken 体系、
   * Referer 固定 https://app.mihoyo.com、UA 用桌面版 miHoYoBBS/2.119.0。
   * 注意：该接口会连同星铁/绝区零的角色一起返回，parseRolesResult 内按 game_biz 过滤。
   */
  static async fetchRolesByStokenResult(stokenCookie: string, deviceId: string, deviceFp: string): Promise<RolesResult> {
    let headers = MiyouApi.baseHeaders(deviceId, '2', ApiConst.BBS_VERSION_CURRENT, ApiConst.UA_DESKTOP_CURRENT);
    if (deviceFp.trim().length > 0) {
      headers.set('x-rpc-device_fp', deviceFp);
    }
    headers.set('DS', DS.gen1(ApiConst.K2_SALT_CURRENT));
    headers.set('Referer', ApiConst.APP_REFERER);
    headers.set('Cookie', stokenCookie);
    let resp = await Http.get(ApiConst.GAME_ROLES_STOKEN_URL, headers);
    return parseRolesResult(resp.body, true);
  }

  /** 备用：用 stoken 获取绑定的原神角色（cookie 方式拿不到时使用）。 */
  static async fetchRolesByStoken(stokenCookie: string, deviceId: string): Promise<Array<GameRole>> {
    let result = await MiyouApi.fetchRolesByStokenResult(stokenCookie, deviceId, '');
    return result.roles;
  }

  /** 获取账号绑定的原神角色列表。 */
  static async fetchRoles(cookie: string, deviceId: string): Promise<Array<GameRole>> {
    let result = await MiyouApi.fetchRolesResult(cookie, deviceId);
    return result.roles;
  }

  /**
   * 取角色并带回服务端 retcode/message。
   * 2026-11 起该接口校验「4X 盐 + DS2 + x-rpc-client_type: 5」；
   * 旧的「K2 盐 + DS1」会被判成登录状态失效（retcode -100）。
   */
  static async fetchRolesResult(cookie: string, deviceId: string): Promise<RolesResult> {
    let query = 'game_biz=hk4e_cn';
    let url = ApiConst.GAME_ROLES_URL + '?' + query;
    let headers = MiyouApi.baseHeaders(deviceId, '5', ApiConst.BBS_VERSION_CURRENT, ApiConst.UA_WEB_CURRENT);
    headers.set('Referer', ApiConst.WEBSTATIC);
    headers.set('Origin', ApiConst.WEBSTATIC);
    headers.set('x-rpc-channel', 'miyousheluodi');
    headers.set('X-Requested-With', 'com.mihoyo.hyperion');
    headers.set('Cookie', cookie);

    // 当前校验：4X 盐 + DS2
    headers.set('DS', DS.gen2(ApiConst.X4_SALT, '', query));
    let nowResp = await Http.get(url, headers);
    let nowResult = parseRolesResult(nowResp.body);
    if (nowResult.ok) {
      return nowResult;
    }

    // 兼容旧校验：K2 盐 + DS1（灰度/老账号下旧签名仍可能通过）
    headers.set('DS', DS.gen1(ApiConst.BBS_WEB_SALT));
    let legacyResp = await Http.get(url, headers);
    let legacyResult = parseRolesResult(legacyResp.body);
    if (legacyResult.ok) {
      return legacyResult;
    }
    if (legacyResult.message.trim().length > 0 && legacyResult.retcode === 0) {
      return legacyResult;
    }
    return nowResult;
  }

  /** 用 login_ticket 换取多类型 token。 */
  static async fetchTokensByLoginTicket(loginTicket: string, loginUid: string): Promise<Map<number, string>> {
    let encTicket = encodeURIComponent(loginTicket);
    let encUid = encodeURIComponent(loginUid);
    let url = ApiConst.MULTI_TOKEN_URL + '?login_ticket=' + encTicket + '&uid=' + encUid + '&token_types=3';
    let headers = MiyouApi.baseHeaders('', '5', ApiConst.BBS_VERSION, ApiConst.UA_WEB);
    headers.delete('x-rpc-device_id');
    let resp = await Http.get(url, headers);
    return parseTokens(resp.body);
  }

  /** 用 stoken 换取 cookie_token / account_id（旧 GET 接口，现已多回 -464/1002，仅兜底保留）。 */
  static async fetchCookieTokenByStoken(stuid: string, stoken: string, mid: string,
    deviceId: string, deviceFp: string): Promise<CookieAccountInfo | null> {
    let url = ApiConst.COOKIE_TOKEN_URL + '?stoken=' + encodeURIComponent(stoken);
    let headers = MiyouApi.passportTokenHeaders(stuid, stoken, mid, deviceId, deviceFp, '2');
    headers.set('DS', DS.gen2(ApiConst.X4_SALT, '', 'stoken=' + stoken));
    headers.set('x-rpc-aigis', '');
    let resp = await Http.get(url, headers);
    return parseCookieAccountInfo(resp.body);
  }

  /** 用 stoken 换取 ltoken（旧 GET 接口，仅兜底保留）。 */
  static async fetchLtokenByStoken(stuid: string, stoken: string, mid: string,
    deviceId: string, deviceFp: string): Promise<string | null> {
    let url = ApiConst.LTOKEN_URL + '?stoken=' + encodeURIComponent(stoken);
    let headers = MiyouApi.passportTokenHeaders(stuid, stoken, mid, deviceId, deviceFp, '5');
    headers.set('DS', DS.gen2(ApiConst.X4_SALT, '', 'stoken=' + stoken));
    let resp = await Http.get(url, headers);
    let obj = J.root(resp.body);
    if (obj === null || J.num(obj, 'retcode') !== 0) {
      return null;
    }
    let d = J.obj(obj['data']);
    if (d === null) {
      return null;
    }
    let ltoken = J.str(d, 'ltoken');
    return ltoken.length > 0 ? ltoken : null;
  }

  /**
   * 新的 Passport 交换接口：POST JSON 用 stoken 换 cookie_token（dstTokenType=4）或 ltoken（dstTokenType=2）。
   * 旧的 GET 接口现在回 -464 / 1002，换成这个接口是 Snap.Hutao.Remastered 现在的做法。
   */
  static async exchangeTokenByStoken(stoken: string, mid: string, aid: string,
    deviceId: string, deviceFp: string, dstTokenType: number): Promise<ExchangeToken | null> {
    if (stoken.trim().length === 0 || mid.trim().length === 0) {
      return null;
    }
    let body = '{"dst_token_type":' + dstTokenType +
      ',"src_token":{"token":"' + stoken + '","token_type":1}' +
      ',"mid":"' + mid + '"}';
    let headers = new Map<string, string>();
    headers.set('User-Agent', ApiConst.UA_MOBILE_ANDROID12);
    headers.set('Accept', 'application/json');
    headers.set('x-rpc-sys_version', '12');
    headers.set('x-rpc-lifecycle_id', util.generateRandomUUID(true));
    headers.set('x-rpc-app_id', ApiConst.APP_ID);
    headers.set('x-rpc-app_version', ApiConst.BBS_VERSION_CURRENT);
    headers.set('x-rpc-client_type', '2');
    headers.set('x-rpc-device_id', deviceId);
    headers.set('x-rpc-device_name', '');
    headers.set('x-rpc-game_biz', 'bbs_cn');
    headers.set('x-rpc-sdk_version', ApiConst.PASSPORT_SDK_VERSION);
    headers.set('x-rpc-account_version', ApiConst.PASSPORT_SDK_VERSION);
    headers.set('DS', DS.gen2Text(ApiConst.PASSPORT_SALT, body, ''));
    if (deviceFp.trim().length > 0) {
      headers.set('x-rpc-device_fp', encodeURIComponent(deviceFp));
    }
    let resp = await Http.post(ApiConst.EXCHANGE_TOKEN_URL, body, headers);
    hilog.error(0xC0DE, 'ExRaw', 'dst%{public}d %{public}s', dstTokenType, resp.body.slice(0, 260));
    return parseExchangeToken(resp.body);
  }

  private static passportTokenHeaders(stuid: string, stoken: string, mid: string,
    deviceId: string, deviceFp: string, clientType: string): Map<string, string> {
    let headers = new Map<string, string>();
    headers.set('User-Agent', ApiConst.UA_DESKTOP);
    headers.set('x-rpc-app_version', ApiConst.BBS_VERSION);
    headers.set('x-rpc-client_type', clientType);
    headers.set('x-requested-with', 'com.mihoyo.hyperion');
    headers.set('Referer', ApiConst.WEBSTATIC);
    headers.set('x-rpc-device_id', deviceId);
    headers.set('x-rpc-device_fp', deviceFp);
    headers.set('Accept-Encoding', 'gzip');
    headers.set('Cookie', MiyouApi.buildStokenCookie(stuid, stoken, mid));
    return headers;
  }

  /**
   * 通过 widget v2 接口获取树脂等实时数据（stoken 通道，替代易风控的 dailyNote）。
   * 部分机型/版本会出现 10001 invalid request，这里尝试多种官方参数组合。
   */
  static async fetchWidgetResin(cookie: string, deviceId: string, deviceFp: string): Promise<WidgetResult> {
    let query = 'game_id=2';
    let url = ApiConst.TAKUMI_RECORD_API + '/game_record/app/genshin/aapi/widget/v2?' + query;

    let attempts: Array<WidgetTry> = [
      new WidgetTry('5', ApiConst.RECORD_VERSION, ApiConst.UA_DESKTOP, '', ApiConst.X6_SALT),
      new WidgetTry('2', ApiConst.BBS_VERSION, ApiConst.UA_MOBILE, ApiConst.APP_REFERER, ApiConst.X6_SALT),
      new WidgetTry('2', '2.11.1', ApiConst.UA_MOBILE, ApiConst.APP_REFERER, ApiConst.X6_SALT),
      new WidgetTry('2', '2.40.0', ApiConst.UA_MOBILE, ApiConst.APP_REFERER, ApiConst.X6_SALT),
      new WidgetTry('5', ApiConst.RECORD_VERSION, ApiConst.UA_DESKTOP, '', ApiConst.X4_SALT)
    ];

    let lastMsg = '';
    for (let i = 0; i < attempts.length; i++) {
      let a = attempts[i];
      let headers = MiyouApi.baseHeaders(deviceId, a.clientType, a.version, a.ua);
      headers.set('DS', DS.gen2(a.salt, '', query));
      headers.set('x-rpc-device_fp', deviceFp);
      headers.set('Cookie', cookie);
      if (a.referer.length > 0) {
        headers.set('Referer', a.referer);
      }
      let resp = await Http.get(url, headers);
      let parsed = parseWidgetResult(resp.body);
      if (parsed.note !== null) {
        return parsed;
      }
      lastMsg = lastMsg.length === 0 ? parsed.message : lastMsg + ' | ' + parsed.message;
    }
    return new WidgetResult(null, false, lastMsg.length > 0 ? lastMsg : 'retcode=10001 invalid request');
  }

  // ---------- 登录：二维码 ----------

  private static qrHeaders(body: string, deviceId: string, deviceFp: string,
    deviceName: string, deviceModel: string): Map<string, string> {
    let headers = new Map<string, string>();
    headers.set('User-Agent', ApiConst.UA_PASSPORT_APP);
    headers.set('Accept', '*/*');
    headers.set('Accept-Language', 'zh-cn');
    headers.set('x-rpc-client_type', '3');
    headers.set('x-rpc-app_version', ApiConst.PASSPORT_APP_VERSION);
    headers.set('x-rpc-device_id', deviceId);
    headers.set('x-rpc-device_fp', deviceFp);
    headers.set('x-rpc-game_biz', 'bbs_cn');
    headers.set('x-rpc-app_id', ApiConst.APP_ID);
    headers.set('x-rpc-sdk_version', ApiConst.PASSPORT_APP_VERSION);
    headers.set('x-rpc-device_model', deviceModel);
    headers.set('x-rpc-device_name', deviceName);
    headers.set('x-rpc-account_version', ApiConst.PASSPORT_APP_VERSION);
    headers.set('DS', DS.gen2(ApiConst.APP_SALT, body, ''));
    headers.set('Content-Type', 'application/json; charset=UTF-8');
    return headers;
  }

  /** 生成登录二维码。 */
  static async createQrLogin(deviceId: string, deviceFp: string,
    deviceName: string, deviceModel: string): Promise<QrTicket | null> {
    let body = '{}';
    let headers = MiyouApi.qrHeaders(body, deviceId, deviceFp, deviceName, deviceModel);
    let resp = await Http.post(ApiConst.QR_FETCH_URL, body, headers);
    return parseQrTicket(resp.body);
  }

  /** 查询二维码登录状态。 */
  static async queryQrLogin(ticket: string, deviceId: string, deviceFp: string,
    deviceName: string, deviceModel: string): Promise<QrStatus | null> {
    let body = '{"ticket":"' + ticket + '"}';
    let headers = MiyouApi.qrHeaders(body, deviceId, deviceFp, deviceName, deviceModel);
    let resp = await Http.post(ApiConst.QR_QUERY_URL, body, headers);
    return parseQrStatus(resp.body);
  }

  // ---------- 登录：手机号 ----------

  private static smsHeaders(aigis: string, deviceId: string, deviceFp: string,
    deviceName: string, deviceModel: string, create: boolean): Map<string, string> {
    let headers = new Map<string, string>();
    headers.set('x-rpc-aigis', aigis);
    headers.set('x-rpc-app_version', ApiConst.BBS_VERSION);
    headers.set('x-rpc-client_type', '2');
    headers.set('x-rpc-app_id', ApiConst.APP_ID);
    headers.set('x-rpc-device_fp', deviceFp);
    headers.set('x-rpc-device_name', deviceName);
    headers.set('x-rpc-device_id', deviceId);
    headers.set('x-rpc-device_model', deviceModel);
    headers.set('User-Agent', ApiConst.UA_WEB);
    headers.set('Content-Type', 'application/json');
    if (create) {
      headers.set('Referer', 'https://user.miyoushe.com/');
      headers.set('x-rpc-game_biz', 'hk4e_cn');
    }
    return headers;
  }

  /** 发送短信验证码。 */
  static async sendSmsCaptcha(phone: string, aigis: string, deviceId: string, deviceFp: string,
    deviceName: string, deviceModel: string): Promise<SmsCaptchaResp> {
    let body = '{"area_code":"' + await Rsa.encrypt('+86') +
      '","mobile":"' + await Rsa.encrypt(phone) + '"}';
    let headers = MiyouApi.smsHeaders(aigis, deviceId, deviceFp, deviceName, deviceModel, true);
    let resp = await Http.post(ApiConst.CAPTCHA_SEND_URL, body, headers);
    let aigisHeader = resp.headers.get('x-rpc-aigis');
    return new SmsCaptchaResp(parseCaptchaSent(resp.body), aigisHeader === undefined ? '' : aigisHeader);
  }

  /** 用短信验证码登录。 */
  static async loginBySmsCaptcha(phone: string, captcha: string, actionType: string, aigis: string,
    deviceId: string, deviceFp: string, deviceName: string, deviceModel: string): Promise<SmsLoginResp> {
    let body = '{"area_code":"' + await Rsa.encrypt('+86') +
      '","mobile":"' + await Rsa.encrypt(phone) +
      '","action_type":"' + actionType +
      '","captcha":"' + captcha + '"}';
    let headers = MiyouApi.smsHeaders(aigis, deviceId, deviceFp, deviceName, deviceModel, false);
    let resp = await Http.post(ApiConst.CAPTCHA_LOGIN_URL, body, headers);
    let aigisHeader = resp.headers.get('x-rpc-aigis');
    return new SmsLoginResp(parseLoginTokens(resp.body), aigisHeader === undefined ? '' : aigisHeader);
  }

  private static buildStokenCookie(stuid: string, stoken: string, mid: string): string {
    let parts: Array<string> = [];
    if (stuid.length > 0) {
      parts.push('stuid=' + stuid);
    }
    if (stoken.length > 0) {
      parts.push('stoken=' + stoken);
    }
    if (mid.length > 0) {
      parts.push('mid=' + mid);
    }
    return parts.join(';');
  }

  // ---------- 战绩（api-takumi-record）：签名方式对齐 Snap.Hutao ----------

  /**
   * 战绩类请求头。与 Snap.Hutao 的 GameRecordClient 一致：
   * DS 用 X4 盐的 Gen2，且参与签名的 query 要按 & 拆开后字母序重新拼接；
   * POST 请求的 body 也要参与签名（见 core/Characters.ets、core/CardVerification.ets）。
   */
  static recordHeaders(cookie: string, deviceId: string, deviceFp: string,
    query: string, body: string = ''): Map<string, string> {
    let sortedQuery = query.split('&').sort().join('&');
    // x-rpc-app_version 必须与 UA 中的版本号一致，版本对不上容易被风控判为异常环境（5003）。
    let headers = MiyouApi.baseHeaders(deviceId, '5', ApiConst.BBS_VERSION, ApiConst.UA_DESKTOP);
    headers.set('DS', DS.gen2(ApiConst.X4_SALT, body, sortedQuery));
    headers.set('Referer', ApiConst.WEBSTATIC + '/app/community-game-records/index.html');
    headers.set('x-rpc-device_fp', deviceFp);
    headers.set('x-rpc-tool_verison', 'v5.0.1-ys');
    headers.set('Cookie', cookie);
    return headers;
  }

  /** 深境螺旋战绩。scheduleType：1 = 本期，2 = 上期。 */
  static async fetchSpiralAbyss(cookie: string, deviceId: string, deviceFp: string,
    uid: string, region: string, scheduleType: number = 1): Promise<SpiralAbyss> {
    let query = 'role_id=' + uid + '&schedule_type=' + scheduleType + '&server=' + region;
    let resp = await Http.get(ApiConst.SPIRAL_ABYSS_URL + '?' + query,
      MiyouApi.recordHeaders(cookie, deviceId, deviceFp, query));
    return parseSpiralAbyss(resp.body);
  }

  /** 幻想真境剧诗战绩。 */
  static async fetchRoleCombat(cookie: string, deviceId: string, deviceFp: string,
    uid: string, region: string): Promise<RoleCombat> {
    let query = 'active=1&need_detail=true&role_id=' + uid + '&server=' + region;
    let resp = await Http.get(ApiConst.ROLE_COMBAT_URL + '?' + query,
      MiyouApi.recordHeaders(cookie, deviceId, deviceFp, query));
    return parseRoleCombat(resp.body);
  }

  // ---------- 原神游戏每日签到（luna，发游戏内邮件奖励） ----------

  private static lunaHeaders(cookie: string, deviceId: string): Map<string, string> {
    // 胡桃工具箱风格：XRpc 头 + x-rpc-signgame + LK2 盐的 Gen1 签名
    // 2025 下半年的口径：app_version 2.119.0 + 新 LK2 盐，旧盐会回 -100「请登录后重试」
    let headers = new Map<string, string>();
    headers.set('Accept', 'application/json');
    headers.set('User-Agent', ApiConst.UA_DESKTOP_CURRENT);
    headers.set('x-rpc-app_version', ApiConst.BBS_VERSION_CURRENT);
    headers.set('x-rpc-client_type', '5');
    headers.set('x-rpc-device_id', deviceId);
    headers.set('x-rpc-signgame', 'hk4e');
    headers.set('DS', DS.gen1(ApiConst.LK2_SALT_CURRENT));
    headers.set('Cookie', cookie);
    return headers;
  }

  /**
   * 逐个试候选 Cookie 查一次签到状态，返回第一个可用的（变体名 + cookie）。
   * 查询是只读的，可以安全地探；探到就缓存变体名，下次直接命中。
   */
  static async pickLunaCookie(candidates: Array<NamedCookie>, deviceId: string,
    uid: string, region: string): Promise<NamedCookie | null> {
    for (let i = 0; i < candidates.length; i++) {
      let c = candidates[i];
      try {
        let info = await MiyouApi.fetchLunaInfo(c.cookie, deviceId, uid, region);
        if (info.message.trim().length === 0) {
          return c;
        }
      } catch (e) {
        continue;
      }
    }
    return null;
  }

  /** 逐个试候选 Cookie 查一次米游币任务，返回第一个可用的。 */
  static async pickBbsCookie(candidates: Array<NamedCookie>, deviceId: string): Promise<NamedCookie | null> {
    for (let i = 0; i < candidates.length; i++) {
      let c = candidates[i];
      try {
        let missions = await MiyouApi.fetchBbsMissions(c.cookie, deviceId);
        if (missions !== null) {
          return c;
        }
      } catch (e) {
        continue;
      }
    }
    return null;
  }

  /** 查询原神每日签到状态（uid/region 必须与账号绑定一致）。 */
  static async fetchLunaInfo(cookie: string, deviceId: string, uid: string, region: string): Promise<LunaInfo> {
    let url = ApiConst.TAKUMI_API + '/event/luna/info?lang=zh-cn&act_id=' + ApiConst.GENSHIN_ACT_ID +
      '&uid=' + uid + '&region=' + region;
    let resp = await Http.get(url, MiyouApi.lunaHeaders(cookie, deviceId));
    return parseLunaInfo(resp.body);
  }

  /** 本月签到奖励日历：按"第几天"顺序返回每天能领什么。 */
  static async fetchLunaHome(cookie: string, deviceId: string): Promise<LunaHome> {
    let url = ApiConst.TAKUMI_API + '/event/luna/home?lang=zh-cn&act_id=' + ApiConst.GENSHIN_ACT_ID;
    let resp = await Http.get(url, MiyouApi.lunaHeaders(cookie, deviceId));
    return parseLunaHome(resp.body);
  }

  /** 原神每日签到（必要时带极验参数重试）。 */
  static async signLuna(cookie: string, deviceId: string, uid: string, region: string,
    challenge: string = '', validate: string = '', seccode: string = ''): Promise<LunaSignResult> {
    let headers = MiyouApi.lunaHeaders(cookie, deviceId);
    MiyouApi.withCaptcha(headers, challenge, validate, seccode);
    let resp = await Http.post(ApiConst.TAKUMI_API + '/event/luna/sign',
      MiyouApi.lunaSignBody(uid, region), headers);
    return parseLunaSign(resp.body);
  }

  /** 补签信息：本月漏签天数、补签次数上限、每次补签花多少米游币（只读，不发补签）。 */
  static async fetchLunaResignInfo(cookie: string, deviceId: string, uid: string, region: string): Promise<LunaResignInfo> {
    let url = ApiConst.LUNA_RESIGN_INFO_URL + '?lang=zh-cn&act_id=' + ApiConst.GENSHIN_ACT_ID +
      '&uid=' + uid + '&region=' + region;
    let resp = await Http.get(url, MiyouApi.lunaHeaders(cookie, deviceId));
    return parseLunaResignInfo(resp.body);
  }

  /**
   * 原神每日签到补签：补上本月漏签的天数，会消耗米游币（数量见 resign_info.coin_cost）。
   * 请求体与 /event/luna/sign 一致；遇到极验风控时同样用 x-rpc-challenge 重试。
   */
  static async resignLuna(cookie: string, deviceId: string, uid: string, region: string,
    challenge: string = '', validate: string = '', seccode: string = ''): Promise<LunaSignResult> {
    let headers = MiyouApi.lunaHeaders(cookie, deviceId);
    MiyouApi.withCaptcha(headers, challenge, validate, seccode);
    let resp = await Http.post(ApiConst.LUNA_RESIGN_URL, MiyouApi.lunaSignBody(uid, region), headers);
    return parseLunaSign(resp.body);
  }

  private static lunaSignBody(uid: string, region: string): string {
    return '{"act_id":"' + ApiConst.GENSHIN_ACT_ID + '","region":"' + region + '","uid":"' + uid + '"}';
  }

  private static withCaptcha(headers: Map<string, string>,
    challenge: string, validate: string, seccode: string): void {
    if (challenge.trim().length === 0) {
      return;
    }
    headers.set('x-rpc-challenge', challenge);
    headers.set('x-rpc-validate', validate);
    headers.set('x-rpc-seccode', seccode.length > 0 ? seccode : validate + '|jordan');
  }
}
