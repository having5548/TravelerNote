import { hilog } from '@kit.PerformanceAnalysisKit';
// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

import { Http } from './Http';
import { ApiConst } from './ApiConst';
import { MiyouApi } from './MiyouApi';
import { J } from './Models';

/**
 * 「我的角色」的官方数据源（对应 Android 版 net/Characters.kt）。
 *
 * 对齐 Snap.Hutao（胡桃工具箱）的 GameRecordClient：
 * 1. character/list（POST）拿角色列表（等级、命座、好感、武器）；
 * 2. character/detail（POST，body 带 character_ids）拿面板属性（selected_properties）、
 *    圣遗物详情（relics，含主副词条）与天赋等级。
 *
 * 两处签名都是 X4 盐 Gen2，且 body 也要参与签名（&b=<body>&q=<排序后的 query>）。
 */

export class CharProperty {
  type: number;
  name: string;
  base: string;
  add: string;
  total: string;

  constructor(type: number, name: string, base: string, add: string, total: string) {
    this.type = type;
    this.name = name;
    this.base = base;
    this.add = add;
    this.total = total;
  }
}

/** 圣遗物词条（主词条或副词条）。 */
export class RelicProperty {
  type: number;
  name: string;
  value: string;

  constructor(type: number, name: string, value: string) {
    this.type = type;
    this.name = name;
    this.value = value;
  }
}

/** 一件圣遗物。 */
export class RelicInfo {
  pos: number = 0;
  posName: string = '';
  setName: string = '';
  name: string = '';
  rarity: number = 0;
  level: number = 0;
  main: RelicProperty | null = null;
  subs: Array<RelicProperty> = [];
}

/** 天赋等级：战斗天赋（普攻 / 战技 / 爆发），固有天赋不显示。 */
export class SkillLevel {
  name: string;
  level: number;

  constructor(name: string, level: number) {
    this.name = name;
    this.level = level;
  }
}

export class OfficialCharacter {
  id: number = 0;
  name: string = '';
  element: number = 0;
  level: number = 0;
  rarity: number = 0;
  constellation: number = 0;
  fetter: number = 0;
  image: string = '';
  weaponName: string = '';
  weaponLevel: number = 0;
  weaponRarity: number = 0;
  weaponAffix: number = 0;
  reliquaryNames: Array<string> = [];
  /** 面板属性，来自 character/detail。 */
  properties: Array<CharProperty> = [];
  /** 圣遗物详情，来自 character/detail。 */
  relics: Array<RelicInfo> = [];
  /** 天赋等级（普攻 / 战技 / 爆发），来自 character/detail。 */
  skills: Array<SkillLevel> = [];
}

export class CharacterDetail {
  properties: Array<CharProperty>;
  relics: Array<RelicInfo>;
  skills: Array<SkillLevel>;

  constructor(properties: Array<CharProperty>, relics: Array<RelicInfo>, skills: Array<SkillLevel>) {
    this.properties = properties;
    this.relics = relics;
    this.skills = skills;
  }
}

/**
 * 角色列表请求结果。
 *
 * 保留 retcode / message 是刻意的：一旦失败只能把服务端的真实原因显示到界面上，
 * 否则用户只会看到"暂无展示角色"。
 */
export class CharacterListResult {
  characters: Array<OfficialCharacter>;
  retcode: number;
  message: string;

  constructor(characters: Array<OfficialCharacter>, retcode: number, message: string) {
    this.characters = characters;
    this.retcode = retcode;
    this.message = message;
  }

  get ok(): boolean {
    return this.retcode === 0;
  }

  /** 1034：需要人机验证，走 CardVerification 过验证后带 x-rpc-challenge 重放。 */
  get needVerification(): boolean {
    return this.retcode === 1034;
  }
}

/** 角色详情（面板 / 圣遗物 / 天赋）请求结果，按角色 id 索引。 */
export class CharacterDetailResult {
  details: Map<number, CharacterDetail>;
  retcode: number;
  message: string;

  constructor(details: Map<number, CharacterDetail>, retcode: number, message: string) {
    this.details = details;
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

/** 元素 id → 中文名（官方接口里 element 可能是数字，也可能是 'Cryo' 这样的英文名）。 */
export function elementName(element: number): string {
  let names = ['', '风', '岩', '雷', '草', '水', '火', '冰'];
  return element >= 1 && element <= 7 ? names[element] : '';
}

/**
 * 把接口里的 element 统一成 1-7 的数字。
 * 2026 年起接口改回英文名（Cryo/Hydro/...），老版本给的是数字，两种都要认。
 */
export function elementCode(v: Object | undefined | null): number {
  if (typeof v === 'number') {
    let n: number = v as number;
    return n >= 1 && n <= 7 ? n : 0;
  }
  let s: string = typeof v === 'string' ? v as string : '';
  if (s.length === 0) {
    return 0;
  }
  let keys: Array<string> = ['Anemo', 'Geo', 'Electro', 'Dendro', 'Hydro', 'Pyro', 'Cryo'];
  let i: number = keys.indexOf(s);
  return i >= 0 ? i + 1 : 0;
}

/**
 * 属性 id → 中文名。沿用胡桃工具箱 FightProperty 的本地化文案（与游戏内一致）。
 */
export function fightPropertyName(type: number): string {
  if (type === 1) {
    return '基础生命值';
  }
  if (type === 2 || type === 3 || type === 2000) {
    return '生命值';
  }
  if (type === 4) {
    return '基础攻击力';
  }
  if (type === 5 || type === 6 || type === 2001) {
    return '攻击力';
  }
  if (type === 7) {
    return '基础防御力';
  }
  if (type === 8 || type === 9 || type === 2002) {
    return '防御力';
  }
  if (type === 20) {
    return '暴击率';
  }
  if (type === 21) {
    return '抗暴击率';
  }
  if (type === 22) {
    return '暴击伤害';
  }
  if (type === 23) {
    return '元素充能效率';
  }
  if (type === 24) {
    return '伤害加成';
  }
  if (type === 26) {
    return '治疗加成';
  }
  if (type === 27) {
    return '受治疗加成';
  }
  if (type === 28 || type === 3006) {
    return '元素精通';
  }
  if (type === 29) {
    return '物理抗性';
  }
  if (type === 30 || type === 3024) {
    return '物理伤害加成';
  }
  if (type === 40) {
    return '火元素伤害加成';
  }
  if (type === 41) {
    return '雷元素伤害加成';
  }
  if (type === 42) {
    return '水元素伤害加成';
  }
  if (type === 43) {
    return '草元素伤害加成';
  }
  if (type === 44) {
    return '风元素伤害加成';
  }
  if (type === 45) {
    return '岩元素伤害加成';
  }
  if (type === 46) {
    return '冰元素伤害加成';
  }
  if (type === 50) {
    return '火元素抗性';
  }
  if (type === 51) {
    return '雷元素抗性';
  }
  if (type === 52) {
    return '水元素抗性';
  }
  if (type === 53) {
    return '草元素抗性';
  }
  if (type === 54) {
    return '风元素抗性';
  }
  if (type === 55) {
    return '岩元素抗性';
  }
  if (type === 56) {
    return '冰元素抗性';
  }
  if (type === 80) {
    return '冷却缩减';
  }
  return '';
}

/** 圣遗物部位：1 生之花 / 2 死之羽 / 3 时之沙 / 4 空之杯 / 5 理之冠。 */
export function relicPosName(pos: number, fromApi: string): string {
  if (fromApi.trim().length > 0) {
    return fromApi;
  }
  if (pos === 1) {
    return '生之花';
  }
  if (pos === 2) {
    return '死之羽';
  }
  if (pos === 3) {
    return '时之沙';
  }
  if (pos === 4) {
    return '空之杯';
  }
  if (pos === 5) {
    return '理之冠';
  }
  return '';
}

function parseProperties(arr: Array<Object> | null): Array<CharProperty> {
  let out: Array<CharProperty> = [];
  if (arr === null) {
    return out;
  }
  for (let i = 0; i < arr.length; i++) {
    let p = J.obj(arr[i]);
    if (p === null) {
      continue;
    }
    let type = J.num(p, 'property_type');
    let name = fightPropertyName(type);
    if (name.length === 0) {
      continue;
    }
    // "final" 是 Kotlin 关键字，属性名退一步叫 total
    out.push(new CharProperty(type, name, J.str(p, 'base'), J.str(p, 'add'), J.str(p, 'final')));
  }
  return out;
}

function parseRelicProperty(obj: Record<string, Object> | null): RelicProperty | null {
  if (obj === null) {
    return null;
  }
  let type = J.num(obj, 'property_type');
  let name = fightPropertyName(type);
  let value = J.str(obj, 'value');
  if (name.length === 0 || value.length === 0) {
    return null;
  }
  return new RelicProperty(type, name, value);
}

function parseRelics(arr: Array<Object> | null): Array<RelicInfo> {
  let out: Array<RelicInfo> = [];
  if (arr === null) {
    return out;
  }
  for (let i = 0; i < arr.length; i++) {
    let r = J.obj(arr[i]);
    if (r === null) {
      continue;
    }
    let subs: Array<RelicProperty> = [];
    let list = J.arr(r['sub_property_list']);
    if (list !== null) {
      for (let j = 0; j < list.length; j++) {
        let sub = parseRelicProperty(J.obj(list[j]));
        if (sub !== null) {
          subs.push(sub);
        }
      }
    }
    let pos = J.num(r, 'pos');
    let setObj = J.obj(r['set']);
    let relic = new RelicInfo();
    relic.pos = pos;
    relic.posName = relicPosName(pos, J.str(r, 'pos_name'));
    relic.setName = setObj === null ? '' : J.str(setObj, 'name');
    relic.name = J.str(r, 'name');
    relic.rarity = J.num(r, 'rarity');
    relic.level = J.num(r, 'level');
    relic.main = parseRelicProperty(J.obj(r['main_property']));
    relic.subs = subs;
    out.push(relic);
  }
  out.sort((a: RelicInfo, b: RelicInfo) => a.pos - b.pos);
  return out;
}

/**
 * 天赋等级。
 *
 * 战绩接口里 skill_type 只有两种（对齐胡桃工具箱的 SkillType）：
 * 1 = 战斗天赋（普通攻击 / 元素战技 / 元素爆发），2 = 固有天赋（不显示）。
 * 三条战斗天赋靠 skill_id 升序区分先后。
 */
function parseSkills(arr: Array<Object> | null): Array<SkillLevel> {
  let out: Array<SkillLevel> = [];
  if (arr === null) {
    return out;
  }
  // 战斗天赋先收集 [skill_id, level]，按 skill_id 升序后对应三个名字
  let combat: Array<number[]> = [];
  for (let i = 0; i < arr.length; i++) {
    let s = J.obj(arr[i]);
    if (s === null) {
      continue;
    }
    if (J.num(s, 'skill_type') !== 1) {
      continue;
    }
    combat.push([J.num(s, 'skill_id'), J.num(s, 'level')]);
  }
  combat.sort((a: number[], b: number[]) => a[0] - b[0]);
  let names: Array<string> = ['普通攻击', '元素战技', '元素爆发'];
  for (let i = 0; i < combat.length; i++) {
    let name = i < names.length ? names[i] : '天赋';
    out.push(new SkillLevel(name, combat[i][1]));
  }
  return out;
}

export function parseCharacterList(raw: string): CharacterListResult {
  try {
    let obj = J.root(raw);
    if (obj === null) {
      return new CharacterListResult([], -1, '响应解析失败');
    }
    let retcode = J.num(obj, 'retcode');
    let message = J.str(obj, 'message');
    if (retcode !== 0) {
      return new CharacterListResult([], retcode, message);
    }
    let data = J.obj(obj['data']);
    let arr = data === null ? null : J.arr(data['list']);
    if (arr === null) {
      return new CharacterListResult([], 0, message);
    }
    let list: Array<OfficialCharacter> = [];
    for (let i = 0; i < arr.length; i++) {
      let c = J.obj(arr[i]);
      if (c === null) {
        continue;
      }
      let weapon = J.obj(c['weapon']);
      let reliquaries: Array<string> = [];
      let rs = J.arr(c['reliquaries']);
      if (rs !== null) {
        for (let j = 0; j < rs.length; j++) {
          let r = J.obj(rs[j]);
          if (r === null) {
            continue;
          }
          let setObj = J.obj(r['set']);
          let setName = setObj === null ? '' : J.str(setObj, 'name');
          let name = J.str(r, 'name');
          let label = setName.length > 0 ? setName : name;
          if (label.length > 0) {
            reliquaries.push(label);
          }
        }
      }
      let ch = new OfficialCharacter();
      ch.id = J.num(c, 'id');
      ch.name = J.str(c, 'name');
      ch.element = elementCode(c['element']);
      ch.level = J.num(c, 'level');
      ch.rarity = J.num(c, 'rarity');
      ch.constellation = J.num(c, 'actived_constellation_num');
      ch.fetter = J.num(c, 'fetter');
      ch.image = J.str(c, 'image');
      ch.weaponName = weapon === null ? '' : J.str(weapon, 'name');
      ch.weaponLevel = weapon === null ? 0 : J.num(weapon, 'level');
      ch.weaponRarity = weapon === null ? 0 : J.num(weapon, 'rarity');
      ch.weaponAffix = weapon === null ? 0 : J.num(weapon, 'affix_level');
      ch.reliquaryNames = reliquaries;
      list.push(ch);
    }
    return new CharacterListResult(list, 0, message);
  } catch (e) {
    return new CharacterListResult([], -1, '响应解析失败');
  }
}

/** 按角色 id 合并详情（面板 / 圣遗物 / 天赋）。 */
export function mergeCharacterDetails(characters: Array<OfficialCharacter>,
  details: Map<number, CharacterDetail>): Array<OfficialCharacter> {
  let out: Array<OfficialCharacter> = [];
  for (let i = 0; i < characters.length; i++) {
    let c = characters[i];
    let d = details.get(c.id);
    if (d === undefined) {
      out.push(c);
      continue;
    }
    // ArkTS 无 data class copy，手工复制并填入详情字段
    let copy = new OfficialCharacter();
    copy.id = c.id;
    copy.name = c.name;
    copy.element = c.element;
    copy.level = c.level;
    copy.rarity = c.rarity;
    copy.constellation = c.constellation;
    copy.fetter = c.fetter;
    copy.image = c.image;
    copy.weaponName = c.weaponName;
    copy.weaponLevel = c.weaponLevel;
    copy.weaponRarity = c.weaponRarity;
    copy.weaponAffix = c.weaponAffix;
    copy.reliquaryNames = c.reliquaryNames;
    copy.properties = d.properties;
    copy.relics = d.relics;
    copy.skills = d.skills;
    out.push(copy);
  }
  return out;
}

/**
 * 拉取角色列表；query 为空，签名只带 body。
 * challenge 为 1034 人机验证换来的 x-rpc-challenge，首次请求传空串。
 */
export async function fetchCharacterList(cookie: string, deviceId: string, deviceFp: string,
  uid: string, region: string, challenge: string = ''): Promise<CharacterListResult> {
  let body = '{"role_id":"' + uid + '","server":"' + region + '"}';
  let headers = MiyouApi.recordHeaders(cookie, deviceId, deviceFp, '', body);
  if (challenge.trim().length > 0) {
    headers.set('x-rpc-challenge', challenge);
  }
  hilog.error(0xC0DE, 'CharReq', 'ck=%{public}s fp=%{public}s dev=%{public}s ds=%{public}s ua=%{public}s',
    cookie.slice(0, 120), deviceFp, deviceId, headers.get('DS') || '', (headers.get('User-Agent') || ''));
  let resp = await Http.post(ApiConst.CHARACTER_LIST_URL, body, headers);
  hilog.error(0xC0DE, 'CharApi', 'ret %{public}s', resp.body.slice(0, 200));
  return parseCharacterList(resp.body);
}

/**
 * 拉取角色详情（面板属性 + 圣遗物 + 天赋）。一次请求可以带全部角色 id
 * （胡桃工具箱也是把所有 id 塞进一个请求里）。
 */
export async function fetchCharacterDetail(cookie: string, deviceId: string, deviceFp: string,
  uid: string, region: string, ids: Array<number>, challenge: string = ''): Promise<CharacterDetailResult> {
  if (ids.length === 0) {
    return new CharacterDetailResult(new Map<number, CharacterDetail>(), 0, '');
  }
  let idParts: Array<string> = [];
  for (let i = 0; i < ids.length; i++) {
    idParts.push(ids[i].toString());
  }
  let body = '{"role_id":"' + uid + '","server":"' + region +
    '","character_ids":[' + idParts.join(',') + ']}';
  let headers = MiyouApi.recordHeaders(cookie, deviceId, deviceFp, '', body);
  if (challenge.trim().length > 0) {
    headers.set('x-rpc-challenge', challenge);
  }
  let resp = await Http.post(ApiConst.CHARACTER_DETAIL_URL, body, headers);
  return parseCharacterDetail(resp.body);
}

export function parseCharacterDetail(raw: string): CharacterDetailResult {
  try {
    let obj = J.root(raw);
    if (obj === null) {
      return new CharacterDetailResult(new Map<number, CharacterDetail>(), -1, '响应解析失败');
    }
    let retcode = J.num(obj, 'retcode');
    let message = J.str(obj, 'message');
    if (retcode !== 0) {
      return new CharacterDetailResult(new Map<number, CharacterDetail>(), retcode, message);
    }
    let data = J.obj(obj['data']);
    let arr = data === null ? null : J.arr(data['list']);
    if (arr === null) {
      return new CharacterDetailResult(new Map<number, CharacterDetail>(), 0, message);
    }
    let map = new Map<number, CharacterDetail>();
    for (let i = 0; i < arr.length; i++) {
      let c = J.obj(arr[i]);
      if (c === null) {
        continue;
      }
      let base = J.obj(c['base']);
      let id = base === null ? 0 : J.num(base, 'id');
      if (id === 0) {
        continue;
      }
      map.set(id, new CharacterDetail(
        parseProperties(J.arr(c['selected_properties'])),
        parseRelics(J.arr(c['relics'])),
        parseSkills(J.arr(c['skills']))
      ));
    }
    return new CharacterDetailResult(map, 0, message);
  } catch (e) {
    return new CharacterDetailResult(new Map<number, CharacterDetail>(), -1, '响应解析失败');
  }
}
