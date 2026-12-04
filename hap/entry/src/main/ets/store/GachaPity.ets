// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

/**
 * 出金概率与保底模型（社区通行数值，与游戏一致）。对应 Android 版 store/GachaPity.kt：
 * - 角色池（100 / 200 / 301 / 400 / 500）：基础 0.6%，第 74 抽起每抽 +6%，第 90 抽必出；
 * - 武器池（302）：基础 0.7%，第 63 抽起每抽 +7%，第 80 抽必出。
 * 概率只用来回答「还要等多久」，不参与任何记录筛选。
 */
export class PityModel {
  static hardPity(type: number): number {
    return type === 302 ? 80 : 90;
  }

  private static baseRate(type: number): number {
    return type === 302 ? 0.007 : 0.006;
  }

  private static softStart(type: number): number {
    return type === 302 ? 63 : 74;
  }

  private static step(type: number): number {
    return type === 302 ? 0.07 : 0.06;
  }

  /** 第 n 抽出金的概率（n 从 1 数起，包含已经垫掉的抽数）。 */
  static rateAt(type: number, n: number): number {
    if (n >= PityModel.hardPity(type)) {
      return 1.0;
    }
    let base = PityModel.baseRate(type);
    let soft = PityModel.softStart(type);
    if (n < soft) {
      return base;
    }
    return Math.min(1.0, base + PityModel.step(type) * (n - soft + 1));
  }

  /** 以当前垫抽为前提，算「还要多少抽」的分布。 */
  static forecast(type: number, pity: number): ForecastResult {
    let own = Math.max(0, pity);
    let remaining = Math.max(0, PityModel.hardPity(type) - own);
    let survival = 1.0;
    let expected = 0.0;
    let within10 = 0.0;
    for (let t = 1; t <= remaining; t++) {
      let hit = survival * PityModel.rateAt(type, own + t);
      expected += hit * t;
      if (t <= 10) {
        within10 += hit;
      }
      survival -= hit;
      if (survival <= 1e-9) {
        break;
      }
    }
    return new ForecastResult(remaining, expected, within10);
  }
}

export class ForecastResult {
  /** 距离硬保底还剩多少抽。 */
  remaining: number;
  /** 期望还要多少抽才出金。 */
  expected: number;
  /** 接下来 10 抽内出金的概率（0..1）。 */
  within10: number;

  constructor(remaining: number, expected: number, within10: number) {
    this.remaining = remaining;
    this.expected = expected;
    this.within10 = within10;
  }
}

/** 五星是活动 UP，还是歪到了常驻。判定不了（常驻 / 集录 / 新手池、名字缺失）就是 NONE。 */
export enum FiveVerdict {
  UP,
  LOST,
  NONE
}

/** 常驻五星名单与 UP 判定（判「歪」和推断 UP 五星都要用）。 */
export class StandardFive {
  /** 常驻祈愿里的五星角色。 */
  private static readonly CHARACTERS: Array<string> = [
    '迪卢克', '琴', '莫娜', '七七', '刻晴', '提纳里', '迪希雅', '梦见月瑞希'
  ];

  /** 常驻祈愿里的五星武器。 */
  private static readonly WEAPONS: Array<string> = [
    '天空之刃', '天空之傲', '天空之卷', '天空之翼', '天空之脊',
    '阿莫斯之弓', '狼的末路', '风鹰剑', '四风原典', '和璞鸢'
  ];

  private static has(list: Array<string>, name: string): boolean {
    return list.indexOf(name) >= 0;
  }

  /** 某个池子的常驻五星名单。 */
  static standardNames(type: number): Array<string> {
    if (type === 301 || type === 400) {
      return StandardFive.CHARACTERS;
    }
    if (type === 302) {
      return StandardFive.WEAPONS;
    }
    let all: Array<string> = [];
    for (let i = 0; i < StandardFive.CHARACTERS.length; i++) {
      all.push(StandardFive.CHARACTERS[i]);
    }
    for (let i = 0; i < StandardFive.WEAPONS.length; i++) {
      all.push(StandardFive.WEAPONS[i]);
    }
    return all;
  }

  /**
   * 只有活动池才有 UP 概念：角色活动祈愿里出现常驻五星＝歪，武器活动祈愿里出现常驻五星武器＝歪。
   * 常驻祈愿 / 集录祈愿 / 新手祈愿不标（集录走的是命定值，没有「歪」这回事）。
   */
  static verdict(type: number, name: string): FiveVerdict {
    if (name.trim().length === 0) {
      return FiveVerdict.NONE;
    }
    if (type === 301 || type === 400) {
      return StandardFive.has(StandardFive.CHARACTERS, name) ? FiveVerdict.LOST : FiveVerdict.UP;
    }
    if (type === 302) {
      return StandardFive.has(StandardFive.WEAPONS, name) ? FiveVerdict.LOST : FiveVerdict.UP;
    }
    return FiveVerdict.NONE;
  }
}
