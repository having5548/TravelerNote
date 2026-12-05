// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

import { GachaRecord } from '../core/Gacha';
import { FiveVerdict, ForecastResult, PityModel, StandardFive } from './GachaPity';

/**
 * 祈愿记录的卡池切分与统计。对应 Android 版 store/GachaPools.kt。
 *
 * 一个卡池 = 一次轮换（不是祈愿类型）：角色活动祈愿的两张池子（301 / 400）在同一次
 * 轮换里同时开、同时关，垫抽也是一起算的，所以并成一个卡池；武器活动祈愿（302）
 * 单独成池；常驻（200）/ 新手（100）不轮换，整段记录就是一个池子；集录祈愿（500）按
 * UP 集合变化切。
 *
 * [upFive] 是从记录里推断出来的 UP 五星（非常驻五星，按首次出现排序），
 * 游戏本身不提供卡池元数据，所以它只是「这一轮里出过哪些非常驻五星」。
 */
export class PoolFive {
  record: GachaRecord;
  pity: number;
  verdict: FiveVerdict;
  hard: boolean;
  /** 大保底周期抽数：从上一个「UP 五星」出金起算（歪了不清零，对齐胡桃 TotalCyclePull）。 */
  upCycle: number;

  constructor(record: GachaRecord, pity: number, verdict: FiveVerdict, hard: boolean, upCycle: number) {
    this.record = record;
    this.pity = pity;
    this.verdict = verdict;
    this.hard = hard;
    this.upCycle = upCycle;
  }
}

export class GachaPool {
  /** 归组后的类型：400 并进 301。 */
  groupType: number;
  /** 时间正序的记录。 */
  records: Array<GachaRecord>;
  /** 推断出来的 UP 五星名字，按首次出现排序。 */
  upFive: Array<string>;
  /** 五星明细，时间倒序（最新在上面）。垫抽按整段历史累计，不随开新一期清零。 */
  fiveStars: Array<PoolFive>;
  /** 段末已垫抽数（距上一个五星）。 */
  pity: number;
  /** 段末距上一个四星（含五星）的抽数。 */
  fourPity: number;
  /** 是否是该类型最新的一期（只有最新一期的「已垫」对下一个未知五星有意义）。 */
  latest: boolean;

  constructor(groupType: number, records: Array<GachaRecord>, upFive: Array<string>,
    fiveStars: Array<PoolFive>, pity: number, fourPity: number, latest: boolean) {
    this.groupType = groupType;
    this.records = records;
    this.upFive = upFive;
    this.fiveStars = fiveStars;
    this.pity = pity;
    this.fourPity = fourPity;
    this.latest = latest;
  }

  get total(): number {
    return this.records.length;
  }

  get fourCount(): number {
    let n = 0;
    for (let i = 0; i < this.records.length; i++) {
      if (this.records[i].rankType === 4) {
        n++;
      }
    }
    return n;
  }

  get threeCount(): number {
    let n = 0;
    for (let i = 0; i < this.records.length; i++) {
      let rank = this.records[i].rankType;
      if (rank >= 1 && rank <= 3) {
        n++;
      }
    }
    return n;
  }

  /** 五星平均抽数；没有五星时为 null。 */
  get avgPity(): number | null {
    if (this.fiveStars.length === 0) {
      return null;
    }
    let sum = 0;
    for (let i = 0; i < this.fiveStars.length; i++) {
      sum += this.fiveStars[i].pity;
    }
    return sum / this.fiveStars.length;
  }

  /** UP 五星的平均抽数（按大保底周期，歪不清零）；只对活动池有意义。 */
  get upAvg(): number | null {
    let ups: Array<PoolFive> = [];
    for (let i = 0; i < this.fiveStars.length; i++) {
      if (this.fiveStars[i].verdict === FiveVerdict.UP) {
        ups.push(this.fiveStars[i]);
      }
    }
    if (ups.length === 0) {
      return null;
    }
    let sum = 0;
    for (let i = 0; i < ups.length; i++) {
      sum += ups[i].upCycle;
    }
    return sum / ups.length;
  }

  get upCount(): number {
    let n = 0;
    for (let i = 0; i < this.fiveStars.length; i++) {
      if (this.fiveStars[i].verdict === FiveVerdict.UP) {
        n++;
      }
    }
    return n;
  }

  get lostCount(): number {
    let n = 0;
    for (let i = 0; i < this.fiveStars.length; i++) {
      if (this.fiveStars[i].verdict === FiveVerdict.LOST) {
        n++;
      }
    }
    return n;
  }

  /** 最非（吃抽最多的那次出金）。 */
  get worst(): number | null {
    let best: number | null = null;
    for (let i = 0; i < this.fiveStars.length; i++) {
      let p = this.fiveStars[i].pity;
      if (best === null || p > best) {
        best = p;
      }
    }
    return best;
  }

  /** 最欧。 */
  get best(): number | null {
    let best: number | null = null;
    for (let i = 0; i < this.fiveStars.length; i++) {
      let p = this.fiveStars[i].pity;
      if (best === null || p < best) {
        best = p;
      }
    }
    return best;
  }

  /** 以段末垫抽为前提的「还要多少抽」。 */
  get forecast(): ForecastResult {
    return PityModel.forecast(this.groupType, this.pity);
  }

  /** 记录里最早的一抽（yyyy.MM.dd）。 */
  get startDate(): string {
    return this.records.length > 0 ? GachaPools.dateOf(this.records[0].time) : '—';
  }

  /** 记录里最新的一抽。 */
  get endDate(): string {
    let last = this.records.length > 0 ? this.records[this.records.length - 1].time : null;
    return last === null ? '—' : GachaPools.dateOf(last);
  }
}

/** 整段历史的连续计数（每条五星的 pity、垫抽与四星间隔、大保底周期）。 */
class Counters {
  fiveAt: Map<string, number> = new Map();
  tailFive: Map<string, number> = new Map();
  tailFour: Map<string, number> = new Map();
  upCycleAt: Map<string, number> = new Map();
}

export class GachaPools {
  /** 角色活动祈愿（400 是它的第二张池子）。 */
  static readonly CHARACTER = 301;

  /** 展示顺序：活动池在前，常驻/新手在后。 */
  private static readonly ORDER: Array<number> = [301, 302, 500, 200, 100];

  static groupOf(type: number): number {
    return type === 400 ? GachaPools.CHARACTER : type;
  }

  static dateOf(raw: string | null): string {
    if (raw === null || raw.length < 10) {
      return '—';
    }
    return raw.substring(0, 10).split('-').join('.');
  }

  /** 全部卡池，最新的在前。所有类型整段历史并成一张卡（对齐胡桃：总抽数 + 全部五星一起看）。 */
  static pools(records: Array<GachaRecord>): Array<GachaPool> {
    let groups: Map<number, Array<GachaRecord>> = new Map();
    let keyOrder: Array<number> = [];
    for (let i = 0; i < records.length; i++) {
      let r = records[i];
      if (r.gachaType <= 0) {
        continue;
      }
      let g = GachaPools.groupOf(r.gachaType);
      let list = groups.get(g);
      if (list === undefined) {
        list = [];
        groups.set(g, list);
        keyOrder.push(g);
      }
      list.push(r);
    }
    let keys: Array<number> = [];
    for (let i = 0; i < GachaPools.ORDER.length; i++) {
      if (groups.has(GachaPools.ORDER[i])) {
        keys.push(GachaPools.ORDER[i]);
      }
    }
    let extra = keyOrder.slice().sort((a: number, b: number) => a - b);
    for (let i = 0; i < extra.length; i++) {
      if (GachaPools.ORDER.indexOf(extra[i]) < 0 && keys.indexOf(extra[i]) < 0) {
        keys.push(extra[i]);
      }
    }
    let out: Array<GachaPool> = [];
    for (let i = 0; i < keys.length; i++) {
      let key = keys[i];
      let list = groups.get(key) as Array<GachaRecord>;
      list.sort((a: GachaRecord, b: GachaRecord) => {
        if (a.time !== b.time) {
          return a.time < b.time ? -1 : 1;
        }
        return a.id < b.id ? -1 : (a.id > b.id ? 1 : 0);
      });
      let counters = GachaPools.counters(list, key);
      // 一段式：整段历史并成一张卡，段末垫抽对「下一个未知五星」有意义
      out.push(GachaPools.build(key, list, counters, true));
    }
    return out;
  }

  /**
   * 整段历史的连续计数：每条五星的 pity、每条记录之后的垫抽与四星间隔，
   * 以及每条五星的大保底周期（从上一个 UP 出金起算，歪不清零，跨卡池段连续）。
   */
  private static counters(list: Array<GachaRecord>, type: number): Counters {
    let c = new Counters();
    let five = 0;
    let four = 0;
    let sinceUp = 0;
    for (let i = 0; i < list.length; i++) {
      let r = list[i];
      five++;
      four++;
      sinceUp++;
      if (r.rankType === 5) {
        c.fiveAt.set(r.id, five);
        five = 0;
        if (StandardFive.verdict(type, r.name) === FiveVerdict.UP) {
          // 胡桃口径：只有出 UP 才重置大保底周期，歪了继续累计
          c.upCycleAt.set(r.id, sinceUp);
          sinceUp = 0;
        }
      }
      if (r.rankType >= 4) {
        four = 0;
      }
      c.tailFive.set(r.id, five);
      c.tailFour.set(r.id, four);
    }
    return c;
  }

  private static build(type: number, segment: Array<GachaRecord>, counters: Counters,
    latest: boolean): GachaPool {
    let hard = PityModel.hardPity(type);
    let fives: Array<PoolFive> = [];
    for (let i = 0; i < segment.length; i++) {
      let r = segment[i];
      if (r.rankType !== 5) {
        continue;
      }
      let pity = counters.fiveAt.has(r.id) ? (counters.fiveAt.get(r.id) as number) : 1;
      let verdict = StandardFive.verdict(type, r.name);
      let upCycle = counters.upCycleAt.has(r.id) ? (counters.upCycleAt.get(r.id) as number) : pity;
      fives.push(new PoolFive(r, pity, verdict, pity >= hard, upCycle));
    }
    fives.reverse();
    let last = segment.length > 0 ? segment[segment.length - 1].id : null;
    let tailFive = last !== null && counters.tailFive.has(last) ? (counters.tailFive.get(last) as number) : 0;
    let tailFour = last !== null && counters.tailFour.has(last) ? (counters.tailFour.get(last) as number) : 0;
    return new GachaPool(type, segment, GachaPools.upFiveOf(segment, type),
      fives, tailFive, tailFour, latest);
  }

  private static upFiveOf(list: Array<GachaRecord>, type: number): Array<string> {
    let standard = StandardFive.standardNames(type);
    let ups: Array<string> = [];
    for (let i = 0; i < list.length; i++) {
      let r = list[i];
      if (r.rankType === 5 && r.name.length > 0 && standard.indexOf(r.name) < 0
        && ups.indexOf(r.name) < 0) {
        ups.push(r.name);
      }
    }
    return ups;
  }
}
