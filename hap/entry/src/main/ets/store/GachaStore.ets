// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

import fs from '@ohos.file.fs';
import { common } from '@kit.AbilityKit';
import { GachaRecord } from '../core/Gacha';
import { J } from '../core/Models';

/**
 * 祈愿记录的本地存储（files/gacha.json），以及 UIGF 文件导入。
 * 对应 Android 版 store/GachaStore.kt。
 *
 * 记录按 id 去重：同一个账号反复刷新只会补齐新增的条目，不会产生重复。
 * 所有解析都做容错 —— 未知的新角色 / 新字段只影响显示名字，不能让页面崩掉。
 */
export class GachaStore {
  private static appContext: common.Context | null = null;

  static initialize(context: common.Context): void {
    GachaStore.appContext = context.getApplicationContext() as common.Context;
  }

  private static filePath(context: common.Context): string {
    let ctx = context.getApplicationContext() as common.Context;
    return ctx.filesDir + '/gacha.json';
  }

  static load(context: common.Context): Array<GachaRecord> {
    let path = GachaStore.filePath(context);
    let text = '';
    try {
      text = fs.readTextSync(path);
    } catch (e) {
      return [];
    }
    try {
      let root = J.root(text);
      if (root === null) {
        return [];
      }
      // files/gacha.json 顶层就是数组：包一层取出再逐条解析
      let wrap = J.root('{"items":' + text + '}');
      if (wrap === null) {
        return [];
      }
      let arr = J.arr(wrap['items']);
      if (arr === null) {
        return [];
      }
      let out: Array<GachaRecord> = [];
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
        out.push(r);
      }
      return out;
    } catch (e) {
      return [];
    }
  }

  static save(context: common.Context, records: Array<GachaRecord>): void {
    let parts: Array<string> = [];
    for (let i = 0; i < records.length; i++) {
      let r = records[i];
      parts.push('{' +
        '"uid":' + JSON.stringify(r.uid) + ',' +
        '"gacha_type":' + r.gachaType + ',' +
        '"item_id":' + JSON.stringify(r.itemId) + ',' +
        '"count":' + r.count + ',' +
        '"time":' + JSON.stringify(r.time) + ',' +
        '"name":' + JSON.stringify(r.name) + ',' +
        '"item_type":' + JSON.stringify(r.itemType) + ',' +
        '"rank_type":' + r.rankType + ',' +
        '"id":' + JSON.stringify(r.id) + '}');
    }
    let text = '[' + parts.join(',') + ']';
    try {
      let file = fs.openSync(GachaStore.filePath(context),
        fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, text);
      fs.closeSync(file);
    } catch (e) {
      // 写盘失败只影响本次缓存，不在 UI 层崩溃
    }
  }

  /**
   * 去重用的键：优先用官方 id；老版本 UIGF（v2 / v3）没有 id，
   * 用 uid + 池 + 时间 + 物品拼一个稳定键，保证重复导入不会翻倍、也不会被丢掉。
   */
  private static keyOf(r: GachaRecord): string {
    return r.id.length > 0 ? r.id : (r.uid + '_' + r.gachaType + '_' + r.time + '_' + r.itemId);
  }

  /** 合并：按 id 去重，新的在前（记录时间倒序）。 */
  static merge(existing: Array<GachaRecord>, incoming: Array<GachaRecord>): Array<GachaRecord> {
    let map: Map<string, GachaRecord> = new Map();
    let order: Array<string> = [];
    for (let i = 0; i < existing.length; i++) {
      let key = GachaStore.keyOf(existing[i]);
      if (key.length > 0) {
        if (!map.has(key)) {
          order.push(key);
        }
        map.set(key, existing[i]);
      }
    }
    for (let i = 0; i < incoming.length; i++) {
      let key = GachaStore.keyOf(incoming[i]);
      if (key.length > 0 && !map.has(key)) {
        map.set(key, incoming[i]);
        order.push(key);
      }
    }
    let out: Array<GachaRecord> = [];
    for (let i = 0; i < order.length; i++) {
      out.push(map.get(order[i]) as GachaRecord);
    }
    out.sort((a: GachaRecord, b: GachaRecord) => {
      if (a.time !== b.time) {
        return a.time < b.time ? 1 : -1;
      }
      return a.id < b.id ? -1 : (a.id > b.id ? 1 : 0);
    });
    return out;
  }

  /** UIGF 导入结果：records + 失败原因（null 表示成功）。 */
  static emptyResult(error: string): GachaImportResult {
    return new GachaImportResult([], error);
  }
}

export class GachaImportResult {
  records: Array<GachaRecord>;
  error: string | null;

  constructor(records: Array<GachaRecord>, error: string | null) {
    this.records = records;
    this.error = error;
  }
}

/**
 * UIGF 文本解析。v4 与 v2 / v3 都兼容：
 * - v4：顶层 hk4e[]，每项 uid + list[]；
 * - v2 / v3：顶层 list[]，uid 与 gacha_type 写在每条记录上。
 * 条目字段 item_id / time / name / gacha_type / rank_type / id / count，
 * 缺失时给安全默认值，绝不让新角色 / 新字段把导入搞崩。
 */
export function parseUigf(text: string): GachaImportResult {
  try {
    let root = J.root(text);
    if (root === null) {
      return new GachaImportResult([], '解析失败：文件格式不对');
    }
    let out: Array<GachaRecord> = [];
    // UIGF v4：{"info":…,"hk4e":[{"uid":…,"list":[…]}]}
    let v4 = J.arr(root['hk4e']);
    // UIGF v2 / v3：{"info":…,"list":[{"uid":…,"gacha_type":…}, …]}（uid 与池写在每条上）
    let flat = v4 === null ? J.arr(root['list']) : null;
    if (v4 === null && flat === null) {
      return new GachaImportResult([], '不是 UIGF 文件：既没有 hk4e 也没有 list');
    }
    if (flat !== null) {
      for (let j = 0; j < flat.length; j++) {
        let o = J.obj(flat[j]);
        if (o === null) {
          continue;
        }
        let type = J.num(o, 'gacha_type');
        if (type <= 0) {
          continue;
        }
        out.push(GachaStoreRecord(o, '', type));
      }
      return new GachaImportResult(out, out.length === 0 ? '文件里没有可导入的记录' : null);
    }
    let arr = v4 as Array<Object>;
    for (let i = 0; i < arr.length; i++) {
      let pool = J.obj(arr[i]);
      if (pool === null) {
        continue;
      }
      let uid = J.str(pool, 'uid');
      let list = J.arr(pool['list']);
      if (list === null) {
        continue;
      }
      let fallbackType = J.num(pool, 'gacha_type');
      for (let j = 0; j < list.length; j++) {
        let o = J.obj(list[j]);
        if (o === null) {
          continue;
        }
        let type = J.num(o, 'gacha_type');
        if (type <= 0) {
          type = fallbackType;
        }
        if (type <= 0) {
          continue;
        }
        let uidStr = J.str(o, 'uid');
        out.push(GachaStoreRecord(o, uidStr.length > 0 ? uidStr : uid, type));
      }
    }
    return new GachaImportResult(out, out.length === 0 ? '文件里没有可导入的记录' : null);
  } catch (e) {
    let msg = e instanceof Error && e.message !== undefined ? e.message : '文件格式不对';
    return new GachaImportResult([], '解析失败：' + msg);
  }
}

function GachaStoreRecord(o: Record<string, Object>, uidFallback: string, type: number): GachaRecord {
  let r = new GachaRecord();
  r.uid = J.str(o, 'uid');
  if (r.uid.length === 0) {
    r.uid = uidFallback;
  }
  r.gachaType = type;
  r.itemId = J.str(o, 'item_id');
  r.count = J.num(o, 'count') > 0 ? J.num(o, 'count') : 1;
  r.time = J.str(o, 'time');
  r.name = J.str(o, 'name');
  r.itemType = J.str(o, 'item_type');
  r.rankType = J.num(o, 'rank_type');
  r.id = J.str(o, 'id');
  return r;
}

/**
 * 导出成 UIGF v4.0 文本：{"info":{…},"hk4e":[{"uid":…,"list":[…]}]}。
 * 记录按时间正序写（与官方接口一致），缺 uid 的记录归进空串组。
 */
export function buildUigf(records: Array<GachaRecord>, now: number): string {
  let sorted = records.slice();
  sorted.sort((a: GachaRecord, b: GachaRecord) => {
    if (a.time !== b.time) {
      return a.time < b.time ? -1 : 1;
    }
    return a.id < b.id ? -1 : (a.id > b.id ? 1 : 0);
  });
  let uids: Array<string> = [];
  let byUid: Map<string, Array<GachaRecord>> = new Map();
  for (let i = 0; i < sorted.length; i++) {
    let r = sorted[i];
    let list = byUid.get(r.uid);
    if (list === undefined) {
      list = [];
      byUid.set(r.uid, list);
      uids.push(r.uid);
    }
    list.push(r);
  }
  let hk4e: Array<string> = [];
  for (let i = 0; i < uids.length; i++) {
    let uid = uids[i];
    let list = byUid.get(uid) as Array<GachaRecord>;
    let items: Array<string> = [];
    for (let j = 0; j < list.length; j++) {
      let r = list[j];
      let uidOut = r.uid.length > 0 ? r.uid : uid;
      let count = r.count > 0 ? r.count : 1;
      items.push('{' +
        '"uid":' + JSON.stringify(uidOut) + ',' +
        '"gacha_type":' + r.gachaType + ',' +
        '"item_id":' + JSON.stringify(r.itemId) + ',' +
        '"count":' + count + ',' +
        '"time":' + JSON.stringify(r.time) + ',' +
        '"name":' + JSON.stringify(r.name) + ',' +
        '"lang":"zh-cn",' +
        '"item_type":' + JSON.stringify(r.itemType) + ',' +
        '"rank_type":' + r.rankType + ',' +
        '"id":' + JSON.stringify(r.id) + '}');
    }
    hk4e.push('{' + '"uid":' + JSON.stringify(uid) + ',"list":[' + items.join(',') + ']}');
  }
  let firstUid = uids.length > 0 ? uids[0] : '';
  return '{' +
    '"info":{' +
    '"uid":' + JSON.stringify(firstUid) + ',' +
    '"export_app":"TravelerNote",' +
    '"export_timestamp":' + now + ',' +
    '"uigf_version":"v4.0.0"},' +
    '"hk4e":[' + hk4e.join(',') + ']}';
}
