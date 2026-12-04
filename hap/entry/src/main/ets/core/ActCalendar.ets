// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

import { Http } from './Http';
import { ApiConst } from './ApiConst';
import { MiyouApi } from './MiyouApi';
import { J } from './Models';

/**
 * 游戏内活动日历 + UP 池（对应 Android 版 net/ActCalendar.kt）。
 *
 * 对齐胡桃工具箱（Snap.Hutao）的 GameRecordClient.GetActCalendarAsync：
 * POST game_record/app/genshin/api/act_calendar，body 为 {"role_id":..,"server":..}，
 * X4 盐 Gen2 且 body 参与签名；响应里 act_list / fixed_act_list 是活动，
 * avatar_card_pool_list / weapon_card_pool_list / mixed_card_pool_list 是 UP 池。
 */

export class NewsAct {
  id: number = 0;
  name: string = '';
  desc: string = '';
  startMs: number = 0;
  endMs: number = 0;
  /** 1 未开始 / 2 进行中。 */
  status: number = 0;
  countdownSeconds: number = 0;
  rewards: Array<string> = [];
  strategy: string = '';
}

export class PoolItem {
  name: string;
  icon: string;
  rarity: number;

  constructor(name: string, icon: string, rarity: number) {
    this.name = name;
    this.icon = icon;
    this.rarity = rarity;
  }
}

export class NewsCardPool {
  poolId: number = 0;
  poolName: string = '';
  versionName: string = '';
  /** 1 角色活动祈愿 / 2 武器活动祈愿 / 3 集录祈愿。 */
  poolType: number = 0;
  startMs: number = 0;
  endMs: number = 0;
  /** 1 未开始 / 2 进行中。 */
  poolStatus: number = 0;
  countdownSeconds: number = 0;
  items: Array<PoolItem> = [];

  /**
   * 服务端给的开池状态：true 进行中 / false 未开始 / null 接口没给。
   * 集录祈愿的 start_timestamp 有时是整期区间的起点，按本地时间算容易误判，
   * 能用服务端状态就优先用它。
   */
  get serverOngoing(): boolean | null {
    if (this.poolStatus === 2) {
      return true;
    }
    if (this.poolStatus === 1) {
      return false;
    }
    return null;
  }
}

export class ActCalendarResult {
  acts: Array<NewsAct>;
  pools: Array<NewsCardPool>;
  retcode: number;
  message: string;

  constructor(acts: Array<NewsAct>, pools: Array<NewsCardPool>, retcode: number, message: string) {
    this.acts = acts;
    this.pools = pools;
    this.retcode = retcode;
    this.message = message;
  }

  get ok(): boolean {
    return this.retcode === 0;
  }

  get needVerification(): boolean {
    return this.retcode === 1034;
  }
}

export function cardPoolTypeName(type: number): string {
  if (type === 1) {
    return '角色活动祈愿';
  }
  if (type === 2) {
    return '武器活动祈愿';
  }
  if (type === 3) {
    return '集录祈愿';
  }
  return '祈愿';
}

function parseRewards(arr: Array<Object> | null): Array<string> {
  let out: Array<string> = [];
  if (arr === null) {
    return out;
  }
  for (let i = 0; i < arr.length; i++) {
    let r = J.obj(arr[i]);
    if (r === null) {
      continue;
    }
    let name = J.str(r, 'name');
    if (name.length === 0) {
      continue;
    }
    let num = J.num(r, 'num');
    out.push(num > 1 ? name + '\u00d7' + num : name);
  }
  return out;
}

function parseAct(obj: Record<string, Object>): NewsAct | null {
  let name = J.str(obj, 'name');
  if (name.length === 0) {
    return null;
  }
  let act = new NewsAct();
  act.id = J.num(obj, 'id');
  act.name = name;
  act.desc = J.str(obj, 'desc');
  act.startMs = J.num(obj, 'start_timestamp') * 1000;
  act.endMs = J.num(obj, 'end_timestamp') * 1000;
  act.status = J.num(obj, 'status');
  act.countdownSeconds = J.num(obj, 'countdown_seconds');
  act.rewards = parseRewards(J.arr(obj['reward_list']));
  act.strategy = J.str(obj, 'strategy');
  return act;
}

function parseActs(src: Record<string, Object>): Array<NewsAct> {
  let out: Array<NewsAct> = [];
  let keys: Array<string> = ['act_list', 'fixed_act_list', 'selected_act_list'];
  for (let k = 0; k < keys.length; k++) {
    let arr = J.arr(src[keys[k]]);
    if (arr === null) {
      continue;
    }
    for (let i = 0; i < arr.length; i++) {
      let a = J.obj(arr[i]);
      if (a === null) {
        continue;
      }
      let act = parseAct(a);
      if (act === null) {
        continue;
      }
      let dup = false;
      for (let j = 0; j < out.length; j++) {
        if (out[j].id === act.id) {
          dup = true;
          break;
        }
      }
      if (!dup) {
        out.push(act);
      }
    }
  }
  return out;
}

function parsePools(arr: Array<Object> | null, type: number): Array<NewsCardPool> {
  let out: Array<NewsCardPool> = [];
  if (arr === null) {
    return out;
  }
  for (let i = 0; i < arr.length; i++) {
    let p = J.obj(arr[i]);
    if (p === null) {
      continue;
    }
    let name = J.str(p, 'pool_name');
    if (name.length === 0) {
      continue;
    }
    let items: Array<PoolItem> = [];
    let itemKeys: Array<string> = ['avatars', 'weapon'];
    for (let k = 0; k < itemKeys.length; k++) {
      let list = J.arr(p[itemKeys[k]]);
      if (list === null) {
        continue;
      }
      for (let j = 0; j < list.length; j++) {
        let it = J.obj(list[j]);
        if (it === null) {
          continue;
        }
        let itemName = J.str(it, 'name');
        if (itemName.length === 0) {
          continue;
        }
        items.push(new PoolItem(itemName, J.str(it, 'icon'), J.num(it, 'rarity')));
      }
    }
    let pool = new NewsCardPool();
    pool.poolId = J.num(p, 'pool_id');
    pool.poolName = name;
    pool.versionName = J.str(p, 'version_name');
    pool.poolType = J.num(p, 'pool_type') !== 0 ? J.num(p, 'pool_type') : type;
    pool.startMs = J.num(p, 'start_timestamp') * 1000;
    pool.endMs = J.num(p, 'end_timestamp') * 1000;
    pool.poolStatus = J.num(p, 'pool_status');
    pool.countdownSeconds = J.num(p, 'countdown_seconds');
    pool.items = items;
    out.push(pool);
  }
  return out;
}

export function parseActCalendar(raw: string): ActCalendarResult {
  try {
    let obj = J.root(raw);
    if (obj === null) {
      return new ActCalendarResult([], [], -1, '响应解析失败');
    }
    let retcode = J.num(obj, 'retcode');
    let message = J.str(obj, 'message');
    if (retcode !== 0) {
      return new ActCalendarResult([], [], retcode, message);
    }
    let data = J.obj(obj['data']);
    if (data === null) {
      return new ActCalendarResult([], [], 0, message);
    }
    let acts = parseActs(data);
    // 卡池：除三份主列表，接口还会给 selected_*（当期选中的池子，集录祈愿尤其常见），
    // 漏读会让「明明开着却看不到」。按 pool_id / 池名去重后合并。
    let pools: Array<NewsCardPool> = [];
    let keys: Array<number[]> = [
      [1, 1], [2, 2], [3, 3], [4, 1], [5, 3]
    ];
    let keyNames: Array<string> = [
      'avatar_card_pool_list', 'weapon_card_pool_list', 'mixed_card_pool_list',
      'selected_avatar_card_pool_list', 'selected_mixed_card_pool_list'
    ];
    for (let k = 0; k < keys.length; k++) {
      let type = keys[k][1];
      let list = parsePools(J.arr(data[keyNames[k]]), type);
      for (let i = 0; i < list.length; i++) {
        let pool = list[i];
        let dup = false;
        for (let j = 0; j < pools.length; j++) {
          let old = pools[j];
          if ((pool.poolId !== 0 && old.poolId === pool.poolId) || old.poolName === pool.poolName) {
            dup = true;
            break;
          }
        }
        if (!dup) {
          pools.push(pool);
        }
      }
    }
    return new ActCalendarResult(acts, pools, 0, message);
  } catch (e) {
    return new ActCalendarResult([], [], -1, '响应解析失败');
  }
}

/** 拉取活动日历；challenge 为 1034 人机验证换来的 x-rpc-challenge。 */
export async function fetchActCalendar(cookie: string, deviceId: string, deviceFp: string,
  uid: string, region: string, challenge: string = ''): Promise<ActCalendarResult> {
  let body = '{"role_id":"' + uid + '","server":"' + region + '"}';
  let headers = MiyouApi.recordHeaders(cookie, deviceId, deviceFp, '', body);
  if (challenge.trim().length > 0) {
    headers.set('x-rpc-challenge', challenge);
  }
  let resp = await Http.post(ApiConst.ACT_CALENDAR_URL, body, headers);
  return parseActCalendar(resp.body);
}
