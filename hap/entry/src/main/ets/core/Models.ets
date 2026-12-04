// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

/**
 * 数据模型与 JSON 解析（对应 Android 版 net/Models.kt）。
 *
 * ArkTS 禁止 any 与对象字面量类型，所有解析改为手工取字段：
 * JSON.parse 得到 Record<string, Object>，经 J 辅助类按 key 取 string/number/boolean，
 * 缺字段时给安全默认值，语义与 Kotlin 的 optString/optInt/optBoolean 一致。
 */

/** JSON 宽松取值工具（对齐 org.json 的 opt* 系列）。 */
export class J {
  /** 解析整段 JSON；失败返回 null。 */
  static root(raw: string): Record<string, Object> | null {
    try {
      return J.obj(JSON.parse(raw) as Object);
    } catch (e) {
      return null;
    }
  }

  /** 把 Object 收窄成对象表；不是对象返回 null。 */
  static obj(v: Object | undefined | null): Record<string, Object> | null {
    if (v === undefined || v === null) {
      return null;
    }
    if (typeof v === 'object' && !Array.isArray(v)) {
      return v as Record<string, Object>;
    }
    return null;
  }

  /** 把 Object 收窄成数组；不是数组返回 null。 */
  static arr(v: Object | undefined | null): Array<Object> | null {
    if (v === undefined || v === null) {
      return null;
    }
    if (Array.isArray(v)) {
      return v as Array<Object>;
    }
    return null;
  }

    /** 取一个本身是字符串的原始 JSON 值（如 image_urls 数组元素）。 */
  static strRaw(v: Object | undefined | null): string {
    return typeof v === 'string' ? v as string : '';
  }

  static str(o: Record<string, Object>, k: string): string {
    let v: Object = o[k];
    if (typeof v === 'string') {
      return v as string;
    }
    if (typeof v === 'number') {
      return (v as number).toString();
    }
    return '';
  }

  static num(o: Record<string, Object>, k: string): number {
    let v: Object = o[k];
    if (typeof v === 'number') {
      return v as number;
    }
    if (typeof v === 'string') {
      let n = parseInt(v as string, 10);
      if (!isNaN(n)) {
        return n;
      }
    }
    return 0;
  }

  static bool(o: Record<string, Object>, k: string): boolean {
    let v: Object = o[k];
    return typeof v === 'boolean' ? v as boolean : false;
  }
}

/** 「变体名 → Cookie 串」，对应 Kotlin 的 Pair<String, String>。 */
export class NamedCookie {
  name: string;
  cookie: string;

  constructor(name: string, cookie: string) {
    this.name = name;
    this.cookie = cookie;
  }
}

/** 原神游戏角色。 */
export class GameRole {
  uid: string = '';
  region: string = '';
  nickname: string = '';
  level: number = 0;
}

/** 派遣探索。 */
export class Expedition {
  avatarSideIcon: string = '';
  status: string = '';
  remainedTime: number = 0;
}

/** 质变仪恢复时间。 */
export class RecoveryTime {
  day: number = 0;
  hour: number = 0;
  minute: number = 0;
  second: number = 0;
  reached: boolean = false;
}

/** 质变仪。 */
export class Transformer {
  obtained: boolean = false;
  recoveryTime: RecoveryTime | null = null;
}

/** 原神实时便签。 */
export class DailyNote {
  currentResin: number = 0;
  maxResin: number = 0;
  resinRecoveryTime: number = 0;
  finishedTaskNum: number = 0;
  totalTaskNum: number = 0;
  isExtraTaskRewardReceived: boolean = false;
  currentExpeditionNum: number = 0;
  maxExpeditionNum: number = 0;
  expeditions: Array<Expedition> = [];
  currentHomeCoin: number = 0;
  maxHomeCoin: number = 0;
  homeCoinRecoveryTime: number = 0;
  remainResinDiscountNum: number = 0;
  resinDiscountNumLimit: number = 0;
  transformer: Transformer | null = null;
}

/** 二维码登录票据。 */
export class QrTicket {
  url: string = '';
  ticket: string = '';
}

/** 二维码登录状态结果。 */
export class QrStatus {
  status: string = '';
  stoken: string = '';
  mid: string = '';
  stuid: string = '';
}

/** 短信验证码发送结果。 */
export class CaptchaSent {
  actionType: string = '';
  countdown: string = '';
  sentNew: string = '';
}

/** 登录凭证（stoken 体系）。 */
export class LoginTokens {
  stoken: string = '';
  mid: string = '';
  stuid: string = '';
}

/** AIGIS 人机验证信息。 */
export class AigisInfo {
  sessionId: string = '';
  gt: string = '';
  challenge: string = '';
  riskType: string = '';
}

export function parseQrTicket(raw: string): QrTicket | null {
  let obj = J.root(raw);
  if (obj === null || J.num(obj, 'retcode') !== 0) {
    return null;
  }
  let d = J.obj(obj['data']);
  if (d === null) {
    return null;
  }
  let out = new QrTicket();
  out.url = J.str(d, 'url');
  out.ticket = J.str(d, 'ticket');
  return out;
}

export function parseQrStatus(raw: string): QrStatus | null {
  let obj = J.root(raw);
  if (obj === null || J.num(obj, 'retcode') !== 0) {
    return null;
  }
  let d = J.obj(obj['data']);
  if (d === null) {
    return null;
  }
  let userInfo = J.obj(d['user_info']);
  let tokens = J.arr(d['tokens']);
  let stoken = '';
  if (tokens !== null && tokens.length > 0) {
    for (let i = 0; i < tokens.length; i++) {
      let t = J.obj(tokens[i]);
      if (t === null) {
        continue;
      }
      if (J.num(t, 'token_type') === 1) {
        stoken = J.str(t, 'token');
        break;
      }
    }
  }
  if (stoken.length === 0 && tokens !== null && tokens.length > 0) {
    let first = J.obj(tokens[0]);
    if (first !== null) {
      stoken = J.str(first, 'token');
    }
  }
  let out = new QrStatus();
  out.status = J.str(d, 'status');
  out.stoken = stoken;
  out.mid = userInfo === null ? '' : J.str(userInfo, 'mid');
  out.stuid = userInfo === null ? '' : J.str(userInfo, 'aid');
  return out;
}

export function parseCaptchaSent(raw: string): CaptchaSent | null {
  let obj = J.root(raw);
  if (obj === null || J.num(obj, 'retcode') !== 0) {
    return null;
  }
  let d = J.obj(obj['data']);
  if (d === null) {
    return null;
  }
  let out = new CaptchaSent();
  out.actionType = J.str(d, 'action_type');
  out.countdown = J.str(d, 'countdown');
  out.sentNew = J.str(d, 'sent_new');
  return out;
}

export function parseLoginTokens(raw: string): LoginTokens | null {
  let obj = J.root(raw);
  if (obj === null || J.num(obj, 'retcode') !== 0) {
    return null;
  }
  let d = J.obj(obj['data']);
  if (d === null) {
    return null;
  }
  let userInfo = J.obj(d['user_info']);
  let token = J.obj(d['token']);
  let out = new LoginTokens();
  out.stoken = token === null ? '' : J.str(token, 'token');
  out.mid = userInfo === null ? '' : J.str(userInfo, 'mid');
  out.stuid = userInfo === null ? '' : J.str(userInfo, 'aid');
  return out;
}

/** 解析接口返回的 x-rpc-aigis 头（JSON 字符串）。 */
export function parseAigis(aigis: string): AigisInfo | null {
  let outer = J.root(aigis);
  if (outer === null) {
    return null;
  }
  let sessionId = J.str(outer, 'session_id');
  let dataRaw = J.str(outer, 'data');
  let data: Record<string, Object> | null;
  if (dataRaw.length > 0) {
    data = J.root(dataRaw);
  } else {
    data = J.obj(outer['data']);
  }
  let out = new AigisInfo();
  out.sessionId = sessionId;
  out.gt = data === null ? '' : J.str(data, 'gt');
  out.challenge = data === null ? '' : J.str(data, 'challenge');
  out.riskType = data === null ? '' : J.str(data, 'risk_type');
  return out;
}

/** 取角色结果：除了列表，还带回服务端 retcode/message，便于把真实原因显示给用户。 */
export class RolesResult {
  roles: Array<GameRole>;
  retcode: number;
  message: string;

  constructor(roles: Array<GameRole>, retcode: number, message: string) {
    this.roles = roles;
    this.retcode = retcode;
    this.message = message;
  }

  get ok(): boolean {
    return this.retcode === 0;
  }
}

export function parseRolesResult(raw: string, onlyGenshin: boolean = false): RolesResult {
  let retcode = -1;
  let message = '';
  let roles: Array<GameRole> = [];
  let obj = J.root(raw);
  if (obj !== null) {
    retcode = J.num(obj, 'retcode');
    message = J.str(obj, 'message');
    roles = parseGameRoles(raw, onlyGenshin);
  }
  return new RolesResult(roles, retcode, message);
}

/**
 * 解析角色列表。
 * onlyGenshin 为 true 时只保留原神（hk4e_cn / hk4e_global）——stoken 接口会连同星铁、绝区零
 * 的角色一起返回，不过滤会把别的游戏 uid 当成原神 uid。
 */
export function parseGameRoles(raw: string, onlyGenshin: boolean = false): Array<GameRole> {
  let out: Array<GameRole> = [];
  let obj = J.root(raw);
  if (obj === null || J.num(obj, 'retcode') !== 0) {
    return out;
  }
  let d = J.obj(obj['data']);
  if (d === null) {
    return out;
  }
  let arr = J.arr(d['list']);
  if (arr === null) {
    return out;
  }
  for (let i = 0; i < arr.length; i++) {
    let it = J.obj(arr[i]);
    if (it === null) {
      continue;
    }
    if (onlyGenshin) {
      let biz = J.str(it, 'game_biz').toLowerCase();
      if (biz !== 'hk4e_cn' && biz !== 'hk4e_global') {
        continue;
      }
    }
    let r = new GameRole();
    r.uid = J.str(it, 'game_uid');
    r.region = J.str(it, 'region');
    r.nickname = J.str(it, 'nickname');
    r.level = J.num(it, 'level');
    out.push(r);
  }
  return out;
}

/** widget v2 返回：树脂/家园/派遣/委托 + 是否已签到。 */
export class WidgetResult {
  note: DailyNote | null;
  hasSigned: boolean;
  message: string;

  constructor(note: DailyNote | null, hasSigned: boolean, message: string) {
    this.note = note;
    this.hasSigned = hasSigned;
    this.message = message;
  }
}

function parseDailyNoteData(d: Record<string, Object>): DailyNote {
  let note = new DailyNote();
  note.currentResin = J.num(d, 'current_resin');
  note.maxResin = J.num(d, 'max_resin');
  note.resinRecoveryTime = J.num(d, 'resin_recovery_time');
  note.finishedTaskNum = J.num(d, 'finished_task_num');
  note.totalTaskNum = J.num(d, 'total_task_num');
  note.isExtraTaskRewardReceived = J.bool(d, 'is_extra_task_reward_received');
  note.currentExpeditionNum = J.num(d, 'current_expedition_num');
  note.maxExpeditionNum = J.num(d, 'max_expedition_num');
  note.currentHomeCoin = J.num(d, 'current_home_coin');
  note.maxHomeCoin = J.num(d, 'max_home_coin');
  note.homeCoinRecoveryTime = J.num(d, 'home_coin_recovery_time');
  note.remainResinDiscountNum = J.num(d, 'remain_resin_discount_num');
  note.resinDiscountNumLimit = J.num(d, 'resin_discount_num_limit');
  let expArr = J.arr(d['expeditions']);
  if (expArr !== null) {
    for (let i = 0; i < expArr.length; i++) {
      let e = J.obj(expArr[i]);
      if (e === null) {
        continue;
      }
      let ex = new Expedition();
      ex.avatarSideIcon = J.str(e, 'avatar_side_icon');
      ex.status = J.str(e, 'status');
      ex.remainedTime = J.num(e, 'remained_time');
      note.expeditions.push(ex);
    }
  }
  let t = J.obj(d['transformer']);
  if (t !== null) {
    let transformer = new Transformer();
    transformer.obtained = J.bool(t, 'obtained');
    let r = J.obj(t['recovery_time']);
    if (r !== null) {
      let rt = new RecoveryTime();
      rt.day = J.num(r, 'Day');
      rt.hour = J.num(r, 'Hour');
      rt.minute = J.num(r, 'Minute');
      rt.second = J.num(r, 'Second');
      rt.reached = J.bool(r, 'reached');
      transformer.recoveryTime = rt;
    }
    note.transformer = transformer;
  }
  return note;
}

export function parseWidgetResult(raw: string): WidgetResult {
  let obj = J.root(raw);
  if (obj === null) {
    return new WidgetResult(null, false, '解析失败');
  }
  let retcode = J.num(obj, 'retcode');
  let message = J.str(obj, 'message');
  if (retcode !== 0) {
    let msg = 'retcode=' + retcode + ' ' + message;
    return new WidgetResult(null, false, msg.trim());
  }
  let d = J.obj(obj['data']);
  if (d === null) {
    return new WidgetResult(null, false, '无数据');
  }
  return new WidgetResult(parseDailyNoteData(d), J.bool(d, 'has_signed'), message);
}

/** 解析 getMultiTokenByLoginTicket 回包中的 token_type -> token 映射。 */
export function parseTokens(raw: string): Map<number, string> {
  let map = new Map<number, string>();
  let obj = J.root(raw);
  if (obj === null || J.num(obj, 'retcode') !== 0) {
    return map;
  }
  let d = J.obj(obj['data']);
  if (d === null) {
    return map;
  }
  let arr = J.arr(d['list']);
  if (arr === null) {
    return map;
  }
  for (let i = 0; i < arr.length; i++) {
    let it = J.obj(arr[i]);
    if (it === null) {
      continue;
    }
    let type = J.num(it, 'token_type');
    let token = J.str(it, 'token');
    if (type >= 0 && token.length > 0) {
      map.set(type, token);
    }
  }
  return map;
}

/** 解析 getCookieAccountInfoBySToken 回包。 */
export class CookieAccountInfo {
  cookieToken: string = '';
  accountId: string = '';
  uid: string = '';
}

export function parseCookieAccountInfo(raw: string): CookieAccountInfo | null {
  let obj = J.root(raw);
  if (obj === null || J.num(obj, 'retcode') !== 0) {
    return null;
  }
  let d = J.obj(obj['data']);
  if (d === null) {
    return null;
  }
  let out = new CookieAccountInfo();
  out.cookieToken = J.str(d, 'cookie_token');
  out.accountId = J.str(d, 'account_id');
  out.uid = J.str(d, 'uid');
  return out;
}

// 角色数据已改为官方战绩接口，见 core/Characters.ets

/** 解析 account/ma-cn-session/app/exchange 回包：data.token.token + data.user_info.aid。 */
export class ExchangeToken {
  token: string = '';
  tokenType: number = 0;
  aid: string = '';
  uid: string = '';
}

export function parseExchangeToken(raw: string): ExchangeToken | null {
  let obj = J.root(raw);
  if (obj === null || J.num(obj, 'retcode') !== 0) {
    return null;
  }
  let d = J.obj(obj['data']);
  if (d === null) {
    return null;
  }
  let tokenObj = J.obj(d['token']);
  if (tokenObj === null) {
    return null;
  }
  let token = J.str(tokenObj, 'token');
  if (token.trim().length === 0) {
    return null;
  }
  let user = J.obj(d['user_info']);
  let out = new ExchangeToken();
  out.token = token;
  out.tokenType = J.num(tokenObj, 'token_type');
  out.aid = user === null ? '' : J.str(user, 'aid');
  out.uid = user === null ? '' : J.str(user, 'uid');
  return out;
}

// ---------- 原神游戏每日签到（luna） ----------

export class LunaInfo {
  isSign: boolean = false;
  totalSignDay: number = 0;
  today: string = '';
  firstBind: boolean = false;
  message: string = '';
}

export function parseLunaInfo(raw: string): LunaInfo {
  let obj = J.root(raw);
  if (obj === null) {
    let fail = new LunaInfo();
    fail.message = '解析失败';
    return fail;
  }
  let retcode = J.num(obj, 'retcode');
  if (retcode !== 0) {
    let fail = new LunaInfo();
    fail.message = ('retcode=' + retcode + ' ' + J.str(obj, 'message')).trim();
    return fail;
  }
  let d = J.obj(obj['data']);
  if (d === null) {
    let fail = new LunaInfo();
    fail.message = '无数据';
    return fail;
  }
  let out = new LunaInfo();
  out.isSign = J.bool(d, 'is_sign');
  out.totalSignDay = J.num(d, 'total_sign_day');
  out.today = J.str(d, 'today');
  out.firstBind = J.bool(d, 'first_bind');
  return out;
}

export class LunaSignResult {
  ok: boolean;
  already: boolean;
  needCaptcha: boolean;
  gt: string;
  challenge: string;
  message: string;

  constructor(ok: boolean, already: boolean, needCaptcha: boolean, gt: string, challenge: string, message: string) {
    this.ok = ok;
    this.already = already;
    this.needCaptcha = needCaptcha;
    this.gt = gt;
    this.challenge = challenge;
    this.message = message;
  }
}

export function parseLunaSign(raw: string): LunaSignResult {
  let obj = J.root(raw);
  if (obj === null) {
    return new LunaSignResult(false, false, false, '', '', '解析失败');
  }
  let retcode = J.num(obj, 'retcode');
  let message = J.str(obj, 'message');
  if (retcode === 0) {
    let d = J.obj(obj['data']);
    let success = d === null ? 0 : J.num(d, 'success');
    if (success === 1) {
      return new LunaSignResult(false, false, true,
        d === null ? '' : J.str(d, 'gt'),
        d === null ? '' : J.str(d, 'challenge'), message);
    }
    return new LunaSignResult(true, false, false, '', '', message);
  }
  if (retcode === -5003) {
    let msg = message.length > 0 ? message : '今日已签到';
    return new LunaSignResult(true, true, false, '', '', msg);
  }
  let msg2 = ('retcode=' + retcode + ' ' + message).trim();
  return new LunaSignResult(false, false, false, '', '', msg2);
}

// ---------- 原神签到奖励日历（event/luna/home） ----------

/** 单日签到奖励。 */
export class LunaAward {
  icon: string = '';
  name: string = '';
  cnt: number = 0;
}

/** 本月签到奖励列表，按"第几天"顺序排列；message 只用于失败时的诊断提示。 */
export class LunaHome {
  awards: Array<LunaAward>;
  message: string;

  constructor(awards: Array<LunaAward>, message: string = '') {
    this.awards = awards;
    this.message = message;
  }
}

export function parseLunaHome(raw: string): LunaHome {
  let obj = J.root(raw);
  if (obj === null) {
    return new LunaHome([], '解析失败');
  }
  let retcode = J.num(obj, 'retcode');
  if (retcode !== 0) {
    return new LunaHome([], ('retcode=' + retcode + ' ' + J.str(obj, 'message')).trim());
  }
  let d = J.obj(obj['data']);
  let arr = d === null ? null : J.arr(d['awards']);
  if (arr === null) {
    return new LunaHome([], '响应缺少 awards 字段');
  }
  let list: Array<LunaAward> = [];
  for (let i = 0; i < arr.length; i++) {
    let it = J.obj(arr[i]);
    if (it === null) {
      continue;
    }
    let a = new LunaAward();
    a.icon = J.str(it, 'icon');
    a.name = J.str(it, 'name');
    a.cnt = J.num(it, 'cnt');
    list.push(a);
  }
  return new LunaHome(list);
}

// ---------- 社区（论坛）签到 ----------

/** 通用接口回包。 */
export class ApiResp {
  retcode: number;
  message: string;
  raw: string;

  constructor(retcode: number, message: string, raw: string) {
    this.retcode = retcode;
    this.message = message;
    this.raw = raw;
  }
}

/** 社区签到结果。 */
export class SignResult {
  ok: boolean;
  alreadySigned: boolean;
  needCaptcha: boolean;
  message: string;
  raw: string;

  constructor(ok: boolean, alreadySigned: boolean, needCaptcha: boolean, message: string, raw: string) {
    this.ok = ok;
    this.alreadySigned = alreadySigned;
    this.needCaptcha = needCaptcha;
    this.message = message;
    this.raw = raw;
  }
}

/** 极验验证码初始化信息。 */
export class GeetestChallenge {
  gt: string = '';
  challenge: string = '';
}

/** 验证码校验结果：challenge 用于 x-rpc-challenge。 */
export class VerificationPass {
  challenge: string = '';
}

export function parseApiResp(raw: string): ApiResp {
  let obj = J.root(raw);
  if (obj === null) {
    return new ApiResp(-1, '响应解析失败', raw);
  }
  return new ApiResp(J.num(obj, 'retcode'), J.str(obj, 'message'), raw);
}

// ---------- 原神签到补签（event/luna/resign_info） ----------

/**
 * 补签信息（字段口径与胡桃工具箱 SignInRewardReSignInfo 对齐）。
 */
export class LunaResignInfo {
  missedDays: number = 0;
  signDays: number = 0;
  signedToday: boolean = false;
  resignToday: number = 0;
  resignMonth: number = 0;
  limitDaily: number = 0;
  limitMonthly: number = 0;
  coinCost: number = 0;
  coinCount: number = 0;
  cost: number = 0;
  rule: string = '';
  message: string = '';

  /** 还有漏签、且今日/本月补签次数没到上限时才允许补签。 */
  get canResign(): boolean {
    return this.missedDays > 0 &&
      (this.limitDaily <= 0 || this.resignToday < this.limitDaily) &&
      (this.limitMonthly <= 0 || this.resignMonth < this.limitMonthly);
  }
}

export function parseLunaResignInfo(raw: string): LunaResignInfo {
  let empty = new LunaResignInfo();
  let obj = J.root(raw);
  if (obj === null) {
    empty.message = '解析失败';
    return empty;
  }
  let retcode = J.num(obj, 'retcode');
  if (retcode !== 0) {
    empty.message = ('retcode=' + retcode + ' ' + J.str(obj, 'message')).trim();
    return empty;
  }
  let d = J.obj(obj['data']);
  if (d === null) {
    empty.message = '无数据';
    return empty;
  }
  let out = new LunaResignInfo();
  out.missedDays = J.num(d, 'sign_cnt_missed');
  out.signDays = J.num(d, 'sign_days');
  out.signedToday = J.bool(d, 'signed');
  out.resignToday = J.num(d, 'resign_cnt_daily');
  out.resignMonth = J.num(d, 'resign_cnt_monthly');
  out.limitDaily = J.num(d, 'resign_limit_daily');
  out.limitMonthly = J.num(d, 'resign_limit_monthly');
  out.coinCost = J.num(d, 'coin_cost');
  out.coinCount = J.num(d, 'coin_cnt');
  out.cost = J.num(d, 'cost');
  out.rule = J.str(d, 'rule');
  return out;
}

// ---------- 米游币（社区任务状态 getUserMissionsState?point_sn=myb） ----------

/**
 * 社区任务状态里的米游币信息：signedToday 为 null 表示这次查不到。
 */
export class BbsMissions {
  signedToday: boolean | null;
  totalPoints: number = 0;
  todayGot: number = 0;
  todayCanGet: number = 0;

  constructor(signedToday: boolean | null, totalPoints: number, todayGot: number, todayCanGet: number) {
    this.signedToday = signedToday;
    this.totalPoints = totalPoints;
    this.todayGot = todayGot;
    this.todayCanGet = todayCanGet;
  }
}

export function parseBbsMissions(raw: string): BbsMissions | null {
  let obj = J.root(raw);
  if (obj === null || J.num(obj, 'retcode') !== 0) {
    return null;
  }
  let d = J.obj(obj['data']);
  if (d === null) {
    return null;
  }
  let signed: boolean | null = null;
  let states = J.arr(d['states']);
  if (states !== null) {
    signed = false;
    for (let i = 0; i < states.length; i++) {
      let s = J.obj(states[i]);
      if (s === null) {
        continue;
      }
      if (J.num(s, 'mission_id') === 58) {
        signed = J.bool(s, 'is_get_award');
        break;
      }
    }
  }
  return new BbsMissions(signed, J.num(d, 'total_points'), J.num(d, 'already_received_points'),
    J.num(d, 'can_get_points'));
}

export function parseGeetestChallenge(raw: string): GeetestChallenge | null {
  let obj = J.root(raw);
  if (obj === null || J.num(obj, 'retcode') !== 0) {
    return null;
  }
  let d = J.obj(obj['data']);
  if (d === null) {
    return null;
  }
  let out = new GeetestChallenge();
  out.gt = J.str(d, 'gt');
  out.challenge = J.str(d, 'challenge');
  return out;
}

export function parseVerificationPass(raw: string): VerificationPass | null {
  let obj = J.root(raw);
  if (obj === null || J.num(obj, 'retcode') !== 0) {
    return null;
  }
  let d = J.obj(obj['data']);
  if (d === null) {
    return null;
  }
  let out = new VerificationPass();
  out.challenge = J.str(d, 'challenge');
  return out;
}

/** 解析 device-fp/api/getFp 回包里的 device_fp。 */
export function parseDeviceFp(raw: string): string | null {
  let obj = J.root(raw);
  if (obj === null || J.num(obj, 'retcode') !== 0) {
    return null;
  }
  let d = J.obj(obj['data']);
  if (d === null) {
    return null;
  }
  let fp = J.str(d, 'device_fp');
  return fp.trim().length > 0 ? fp : null;
}

// ---------- 战绩：深境螺旋 / 幻想真境剧诗（api-takumi-record，字段与 Snap.Hutao 对齐） ----------

/** 战绩里的角色。 */
export class RecordAvatar {
  id: number = 0;
  icon: string = '';
  level: number = 0;
  rarity: number = 0;
}

export class AbyssBattle {
  index: number = 0;
  avatars: Array<RecordAvatar> = [];
}

export class AbyssLevel {
  index: number = 0;
  star: number = 0;
  maxStar: number = 0;
  battles: Array<AbyssBattle> = [];
}

export class AbyssFloor {
  index: number = 0;
  star: number = 0;
  maxStar: number = 0;
  levels: Array<AbyssLevel> = [];
}

/** 深境螺旋本期战绩。 */
export class SpiralAbyss {
  totalStar: number = 0;
  maxFloor: string = '';
  totalBattleTimes: number = 0;
  totalWinTimes: number = 0;
  isUnlock: boolean = false;
  floors: Array<AbyssFloor> = [];
  message: string = '';
}

/** 幻想真境剧诗战绩。 */
export class RoleCombat {
  hasData: boolean = false;
  difficultyId: number = 0;
  maxRoundId: number = 0;
  medalNum: number = 0;
  coinNum: number = 0;
  avatars: Array<RecordAvatar> = [];
  message: string = '';
}

/** 深境螺旋里的角色用 id/icon 字段。 */
function parseAbyssAvatars(arr: Array<Object> | null): Array<RecordAvatar> {
  let out: Array<RecordAvatar> = [];
  if (arr === null) {
    return out;
  }
  for (let i = 0; i < arr.length; i++) {
    let a = J.obj(arr[i]);
    if (a === null) {
      continue;
    }
    let av = new RecordAvatar();
    av.id = J.num(a, 'id');
    av.icon = J.str(a, 'icon');
    av.level = J.num(a, 'level');
    av.rarity = J.num(a, 'rarity');
    out.push(av);
  }
  return out;
}

/** 剧诗里的角色用 avatar_id/image 字段。 */
function parseTheaterAvatars(arr: Array<Object> | null): Array<RecordAvatar> {
  let out: Array<RecordAvatar> = [];
  if (arr === null) {
    return out;
  }
  for (let i = 0; i < arr.length; i++) {
    let a = J.obj(arr[i]);
    if (a === null) {
      continue;
    }
    let id = J.num(a, 'avatar_id');
    if (id <= 0) {
      continue;
    }
    let av = new RecordAvatar();
    av.id = id;
    av.icon = J.str(a, 'image');
    av.level = J.num(a, 'level');
    av.rarity = J.num(a, 'rarity');
    out.push(av);
  }
  return out;
}

export function parseSpiralAbyss(raw: string): SpiralAbyss {
  let obj = J.root(raw);
  if (obj === null) {
    let fail = new SpiralAbyss();
    fail.message = '解析失败';
    return fail;
  }
  let retcode = J.num(obj, 'retcode');
  let message = J.str(obj, 'message');
  if (retcode !== 0) {
    let fail = new SpiralAbyss();
    fail.message = ('retcode=' + retcode + ' ' + message).trim();
    return fail;
  }
  let d = J.obj(obj['data']);
  if (d === null) {
    let fail = new SpiralAbyss();
    fail.message = '无数据';
    return fail;
  }
  let out = new SpiralAbyss();
  out.totalStar = J.num(d, 'total_star');
  out.maxFloor = J.str(d, 'max_floor');
  out.totalBattleTimes = J.num(d, 'total_battle_times');
  out.totalWinTimes = J.num(d, 'total_win_times');
  out.isUnlock = J.bool(d, 'is_unlock');
  let floorArr = J.arr(d['floors']);
  if (floorArr !== null) {
    for (let i = 0; i < floorArr.length; i++) {
      let f = J.obj(floorArr[i]);
      if (f === null) {
        continue;
      }
      let floor = new AbyssFloor();
      floor.index = J.num(f, 'index');
      floor.star = J.num(f, 'star');
      floor.maxStar = J.num(f, 'max_star');
      let levelArr = J.arr(f['levels']);
      if (levelArr !== null) {
        for (let j = 0; j < levelArr.length; j++) {
          let l = J.obj(levelArr[j]);
          if (l === null) {
            continue;
          }
          let level = new AbyssLevel();
          level.index = J.num(l, 'index');
          level.star = J.num(l, 'star');
          level.maxStar = J.num(l, 'max_star');
          let battleArr = J.arr(l['battles']);
          if (battleArr !== null) {
            for (let k = 0; k < battleArr.length; k++) {
              let b = J.obj(battleArr[k]);
              if (b === null) {
                continue;
              }
              let battle = new AbyssBattle();
              battle.index = J.num(b, 'index');
              battle.avatars = parseAbyssAvatars(J.arr(b['avatars']));
              level.battles.push(battle);
            }
          }
          floor.levels.push(level);
        }
      }
      out.floors.push(floor);
    }
  }
  return out;
}

export function parseRoleCombat(raw: string): RoleCombat {
  let obj = J.root(raw);
  if (obj === null) {
    let fail = new RoleCombat();
    fail.message = '解析失败';
    return fail;
  }
  let retcode = J.num(obj, 'retcode');
  let message = J.str(obj, 'message');
  if (retcode !== 0) {
    let fail = new RoleCombat();
    fail.message = ('retcode=' + retcode + ' ' + message).trim();
    return fail;
  }
  let data = J.obj(obj['data']);
  if (data === null) {
    let fail = new RoleCombat();
    fail.message = '无数据';
    return fail;
  }
  let detail = J.obj(data['detail']);
  let stat = detail === null ? null : J.obj(detail['stat']);
  let avatars = new Map<number, RecordAvatar>();
  let roundsArr = detail === null ? null : J.arr(detail['rounds_data']);
  if (roundsArr !== null) {
    for (let i = 0; i < roundsArr.length; i++) {
      let round = J.obj(roundsArr[i]);
      if (round === null) {
        continue;
      }
      let list = parseTheaterAvatars(J.arr(round['avatars']));
      for (let j = 0; j < list.length; j++) {
        avatars.set(list[j].id, list[j]);
      }
    }
  }
  let backup = parseTheaterAvatars(detail === null ? null : J.arr(detail['backup_avatars']));
  for (let j = 0; j < backup.length; j++) {
    avatars.set(backup[j].id, backup[j]);
  }
  let out = new RoleCombat();
  out.hasData = J.bool(data, 'has_data');
  out.difficultyId = stat === null ? 0 : J.num(stat, 'difficulty_id');
  out.maxRoundId = stat === null ? 0 : J.num(stat, 'max_round_id');
  out.medalNum = stat === null ? 0 : J.num(stat, 'medal_num');
  out.coinNum = stat === null ? 0 : J.num(stat, 'coin_num');
  out.avatars = Array.from(avatars.values());
  return out;
}
