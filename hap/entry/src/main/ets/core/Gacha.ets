// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

import { DS } from './Ds';
import { Http } from './Http';
import { ApiConst } from './ApiConst';
import { J } from './Models';

/**
 * 一条祈愿记录。字段与米哈游 getGachaLog 返回一一对应（见胡桃 GachaLogItem）。
 * 对应 Android 版 net/Gacha.kt 的 data class GachaRecord。
 */
export class GachaRecord {
  uid: string = '';
  gachaType: number = 0;
  itemId: string = '';
  count: number = 1;
  time: string = '';
  name: string = '';
  itemType: string = '';
  rankType: number = 0;
  id: string = '';
}

export class GachaPage {
  list: Array<GachaRecord>;
  retcode: number;
  message: string;

  constructor(list: Array<GachaRecord>, retcode: number, message: string) {
    this.list = list;
    this.retcode = retcode;
    this.message = message;
  }

  get ok(): boolean {
    return this.retcode === 0;
  }
}

export class GachaAuthKey {
  authkey: string = '';
  authkeyVer: string = '1';
  signType: string = '2';
}

/** 抓取进度，给界面实时显示「正在取哪个池、第几页、已取多少条」。 */
export class GachaProgress {
  poolIndex: number;
  poolCount: number;
  type: number;
  page: number;
  poolFetched: number;
  totalFetched: number;

  constructor(poolIndex: number, poolCount: number, type: number,
    page: number, poolFetched: number, totalFetched: number) {
    this.poolIndex = poolIndex;
    this.poolCount = poolCount;
    this.type = type;
    this.page = page;
    this.poolFetched = poolFetched;
    this.totalFetched = totalFetched;
  }

  get poolName(): string {
    return GachaApi.typeName(this.type);
  }
}

/** fetch 的结果：records + 错误哨兵（null = 成功）。对应 Kotlin 的 Pair。 */
export class GachaFetchResult {
  records: Array<GachaRecord>;
  error: string | null;

  constructor(records: Array<GachaRecord>, error: string | null) {
    this.records = records;
    this.error = error;
  }
}

function delay(ms: number): Promise<void> {
  return new Promise<void>((resolve) => {
    setTimeout(resolve, ms);
  });
}

/**
 * 祈愿记录接口（国服）。
 *
 * - authkey 用 SToken 走 binding/api/genAuthKey（POST JSON + LK2 盐 + DS1）换取；
 * - 记录本身是公开接口 public-operation-hk4e.mihoyo.com/gacha_info/api/getGachaLog，
 *   只要 authkey 有效即可翻页，不再需要 cookie。
 * - 每页 20 条，end_id 作为游标向前翻，直到返回空列表。
 * - 增量与全量共用同一套翻页：增量只要碰到本地已有的 id 就停。
 */
export class GachaApi {
  /** 卡池类型：新手 / 常驻 / 角色活动 / 武器活动 / 角色活动2 / 集录祈愿。 */
  static readonly GACHA_TYPES: Array<number> = [100, 200, 301, 302, 400, 500];

  /** 被风控时返回的哨兵错误，交给界面翻译成人话。 */
  static readonly RATE_LIMITED: string = 'rate_limited';

  /** authkey 过期 / Cookie 失效（-101 / -100 / 10001）。 */
  static readonly AUTH_EXPIRED: string = 'auth_expired';

  /** 单页条数（接口上限就是 20）。 */
  private static readonly PAGE_SIZE: number = 20;

  /** 单个池最多翻多少页（防御死循环）。 */
  private static readonly MAX_PAGE: number = 400;

  /** 页与页之间的最小间隔；被风控时另按指数退避追加等待。 */
  private static readonly PAGE_GAP_MS: number = 200;

  /** 卡池与卡池之间的间隔。 */
  private static readonly POOL_GAP_MS: number = 600;

  private static readonly READ_TRY: number = 3;
  private static readonly FIRST_BACKOFF_MS: number = 1200;

  static typeName(type: number): string {
    if (type === 100) {
      return '新手祈愿';
    }
    if (type === 200) {
      return '常驻祈愿';
    }
    if (type === 301) {
      return '角色活动祈愿';
    }
    if (type === 302) {
      return '武器活动祈愿';
    }
    if (type === 400) {
      return '角色活动祈愿-2';
    }
    if (type === 500) {
      return '集录祈愿';
    }
    return '祈愿 ' + type;
  }

  static parseAuthKey(raw: string): GachaAuthKey | null {
    try {
      let obj = J.root(raw);
      if (obj === null || J.num(obj, 'retcode') !== 0) {
        return null;
      }
      let data = J.obj(obj['data']);
      if (data === null) {
        return null;
      }
      let key = J.str(data, 'authkey');
      if (key.trim().length === 0) {
        return null;
      }
      let out = new GachaAuthKey();
      out.authkey = key;
      out.authkeyVer = J.str(data, 'authkey_ver').length > 0 ? J.str(data, 'authkey_ver') : '1';
      out.signType = J.str(data, 'sign_type').length > 0 ? J.str(data, 'sign_type') : '2';
      return out;
    } catch (e) {
      return null;
    }
  }

  static parsePage(raw: string): GachaPage {
    try {
      let obj = J.root(raw);
      if (obj === null) {
        return new GachaPage([], -1, '解析失败');
      }
      let retcode = J.num(obj, 'retcode');
      let message = J.str(obj, 'message');
      let data = J.obj(obj['data']);
      let arr = data === null ? null : J.arr(data['list']);
      let list: Array<GachaRecord> = [];
      if (arr !== null) {
        for (let i = 0; i < arr.length; i++) {
          let o = J.obj(arr[i]);
          if (o === null) {
            continue;
          }
          let r = new GachaRecord();
          r.uid = J.str(o, 'uid');
          r.gachaType = J.num(o, 'gacha_type');
          r.itemId = J.str(o, 'item_id');
          r.count = J.num(o, 'count') > 0 ? J.num(o, 'count') : 1;
          r.time = J.str(o, 'time');
          r.name = J.str(o, 'name');
          r.itemType = J.str(o, 'item_type');
          r.rankType = J.num(o, 'rank_type');
          r.id = J.str(o, 'id');
          list.push(r);
        }
      }
      return new GachaPage(list, retcode, message);
    } catch (e) {
      return new GachaPage([], -1, '解析失败');
    }
  }

  /**
   * 用 SToken（Cookie 串）换 authkey。国服才支持（game_biz 固定 hk4e_cn）。
   * 失败返回 null，由调用方提示用户换一种导入方式。
   */
  static async requestAuthKey(stokenCookie: string, deviceId: string, deviceFp: string,
    uid: string, region: string): Promise<GachaAuthKey | null> {
    try {
      if (stokenCookie.trim().length === 0) {
        return null;
      }
      let uidNum = parseInt(uid, 10);
      if (isNaN(uidNum)) {
        uidNum = 0;
      }
      let body = '{"auth_appid":"' + ApiConst.GACHA_AUTH_APPID +
        '","game_biz":"hk4e_cn"' +
        ',"game_uid":' + uidNum +
        ',"region":"' + region + '"}';
      let headers = new Map<string, string>();
      headers.set('User-Agent', ApiConst.UA_DESKTOP_CURRENT);
      headers.set('Accept', 'application/json');
      headers.set('x-rpc-app_version', ApiConst.BBS_VERSION_CURRENT);
      headers.set('x-rpc-client_type', '2');
      headers.set('x-rpc-device_id', deviceId);
      headers.set('x-rpc-device_fp', deviceFp);
      headers.set('Referer', ApiConst.APP_REFERER);
      headers.set('Cookie', stokenCookie);
      headers.set('DS', DS.gen1(ApiConst.LK2_SALT_CURRENT));
      let r = await Http.post(ApiConst.GACHA_AUTH_KEY_URL, body, headers);
      if (r.code < 200 || r.code > 299) {
        return null;
      }
      return GachaApi.parseAuthKey(r.body);
    } catch (e) {
      return null;
    }
  }

  static buildLogUrl(key: GachaAuthKey, gachaType: number, endId: string): string {
    let url = ApiConst.GACHA_LOG_URL +
      '?lang=zh-cn' +
      '&auth_appid=' + ApiConst.GACHA_AUTH_APPID +
      '&authkey=' + encodeURIComponent(key.authkey) +
      '&authkey_ver=' + key.authkeyVer +
      '&sign_type=' + key.signType +
      '&gacha_type=' + gachaType +
      '&size=' + GachaApi.PAGE_SIZE;
    if (endId.trim().length > 0) {
      url += '&end_id=' + endId;
    }
    return url;
  }

  /** -101 authkey 超时 / -100 token 无效 / 10001 需要登录。 */
  private static isAuthExpired(page: GachaPage): boolean {
    return page.retcode === -101 || page.retcode === -100 || page.retcode === 10001;
  }

  /** -110 / visit too frequently。 */
  private static isTooFrequent(page: GachaPage): boolean {
    let lower = page.message.toLowerCase();
    return page.retcode === -110 ||
      lower.indexOf('frequent') >= 0 ||
      page.message.indexOf('频繁') >= 0;
  }

  /** 读一页；被风控就按 1.2s / 2.4s / 3.6s 退避重试。 */
  private static async readPage(key: GachaAuthKey, gachaType: number, endId: string): Promise<GachaPage> {
    let emptyHeaders = new Map<string, string>();
    let resp = await Http.get(GachaApi.buildLogUrl(key, gachaType, endId), emptyHeaders);
    let page = GachaApi.parsePage(resp.body);
    let tries = 0;
    while (GachaApi.isTooFrequent(page) && tries < GachaApi.READ_TRY) {
      await delay(GachaApi.FIRST_BACKOFF_MS * (tries + 1));
      tries++;
      resp = await Http.get(GachaApi.buildLogUrl(key, gachaType, endId), emptyHeaders);
      page = GachaApi.parsePage(resp.body);
    }
    return page;
  }

  /**
   * 翻一个卡池。incremental 为真时碰到本地已有的 id 立即停 —— 快照是「由新到旧」，
   * 一旦撞上旧记录，更早的必然是本地已有的。
   */
  private static async fetchPool(key: GachaAuthKey, gachaType: number, incremental: boolean,
    known: Set<string>, onPage: (page: number, got: number) => void): Promise<GachaPage> {
    let all: Array<GachaRecord> = [];
    let endId = '0';
    let page = 0;
    while (page < GachaApi.MAX_PAGE) {
      let r = await GachaApi.readPage(key, gachaType, endId);
      if (!r.ok) {
        return new GachaPage(all, r.retcode, r.message);
      }
      if (r.list.length === 0) {
        break;
      }
      page++;
      for (let i = 0; i < r.list.length; i++) {
        all.push(r.list[i]);
      }
      onPage(page, all.length);
      // 不满一页说明已经到底（省掉最后一次空请求）
      if (r.list.length < GachaApi.PAGE_SIZE) {
        break;
      }
      if (incremental) {
        let hit = false;
        for (let i = 0; i < r.list.length; i++) {
          if (known.has(r.list[i].id)) {
            hit = true;
            break;
          }
        }
        if (hit) {
          break;
        }
      }
      endId = r.list[r.list.length - 1].id;
      if (endId.trim().length === 0) {
        break;
      }
      await delay(GachaApi.PAGE_GAP_MS);
    }
    return new GachaPage(all, 0, '');
  }

  /**
   * 拉记录。incremental 真 = 只取本地还没有的（秒级）；假 = 从最新翻到最早（全量更新）。
   * 即使中途失败，已读到的记录也会带回来。
   */
  static async fetch(key: GachaAuthKey, incremental: boolean, knownIds: Set<string>,
    onProgress: (p: GachaProgress) => void = (p: GachaProgress) => {}): Promise<GachaFetchResult> {
    let all: Array<GachaRecord> = [];
    let error: string | null = null;
    let count = GachaApi.GACHA_TYPES.length;
    for (let index = 0; index < count; index++) {
      let type = GachaApi.GACHA_TYPES[index];
      let before = all.length;
      let page = await GachaApi.fetchPool(key, type, incremental, knownIds,
        (p: number, got: number) => {
          onProgress(new GachaProgress(index + 1, count, type, p, got, before + got));
        });
      for (let i = 0; i < page.list.length; i++) {
        all.push(page.list[i]);
      }
      if (!page.ok) {
        if (GachaApi.isAuthExpired(page)) {
          error = GachaApi.AUTH_EXPIRED;
        } else if (GachaApi.isTooFrequent(page)) {
          error = GachaApi.RATE_LIMITED;
        } else {
          error = '读取' + GachaApi.typeName(type) + '失败：' + page.message + '（' + page.retcode + '）';
        }
        break;
      }
      if (index < count - 1) {
        await delay(GachaApi.POOL_GAP_MS);
      }
    }
    return new GachaFetchResult(all, error);
  }
}
