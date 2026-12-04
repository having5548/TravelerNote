// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

import { Http } from './Http';
import { ApiConst } from './ApiConst';
import { J } from './Models';

/**
 * 游戏公告（与米哈游启动器同一份数据）。对应 Android 版 net/Announcement.kt。
 *
 * 对齐胡桃工具箱（Snap.Hutao）的 AnnouncementService：
 * 1. getAnnList 拿公告分组与条目（标题 / 副标题 / 横幅 / 起止时间 / 标签）；
 * 2. getAnnContent 拿公告正文 HTML，按 ann_id 合并进列表。
 *
 * 两个接口都是普通 GET，不需要登录、不需要 DS 签名，只需要带 UA。
 */

export class NewsNotice {
  annId: number = 0;
  title: string = '';
  subtitle: string = '';
  banner: string = '';
  typeLabel: string = '';
  tagLabel: string = '';
  /** 1 = 活动公告（有起止时间）/ 其它为游戏公告、版本信息等。 */
  type: number = 0;
  startMs: number = 0;
  endMs: number = 0;
  content: string = '';
}

export class AnnouncementGroup {
  typeId: number;
  typeLabel: string;
  notices: Array<NewsNotice>;

  constructor(typeId: number, typeLabel: string, notices: Array<NewsNotice>) {
    this.typeId = typeId;
    this.typeLabel = typeLabel;
    this.notices = notices;
  }
}

export class AnnouncementResult {
  groups: Array<AnnouncementGroup>;
  retcode: number;
  message: string;

  constructor(groups: Array<AnnouncementGroup>, retcode: number, message: string) {
    this.groups = groups;
    this.retcode = retcode;
    this.message = message;
  }

  get ok(): boolean {
    return this.retcode === 0;
  }

  get total(): number {
    let sum = 0;
    for (let i = 0; i < this.groups.length; i++) {
      sum += this.groups[i].notices.length;
    }
    return sum;
  }
}

/**
 * 清掉正文里被转义的时间标签（形如 &lt;t class="t_gl"&gt;7天&lt;/t&gt;），只保留文字。
 * Kotlin 版用正则替换；ArkTS 侧同样用 RegExp，编译失败时兜底显示原文。
 */
export function cleanNoticeHtml(html: string): string {
  if (html.trim().length === 0) {
    return html;
  }
  try {
    let re = new RegExp('&lt;t class="t_(?:gl|lc)".*?&gt;(?:<span .*?>)?(.*?)(?:</span>)?&lt;/t&gt;', 's');
    return html.replace(re, (match: string, p1: string): string => p1);
  } catch (t) {
    return html;
  }
}

/** 解析 "yyyy-MM-dd HH:mm:ss"（中国时区口径与 Kotlin SimpleDateFormat 一致）。 */
function parseTime(raw: string): number {
  if (raw.trim().length === 0) {
    return 0;
  }
  let m = raw.match(/^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}):(\d{2})$/);
  if (m === null) {
    return 0;
  }
  let ms = Date.UTC(parseInt(m[1], 10), parseInt(m[2], 10) - 1, parseInt(m[3], 10),
    parseInt(m[4], 10) - 8, parseInt(m[5], 10), parseInt(m[6], 10));
  return isNaN(ms) ? 0 : ms;
}

function cleanSubtitle(raw: string): string {
  return raw.replace('\r<br>', '').replace('<br />', '').replace('\n', '').trim();
}

function mergeContent(contentMap: Map<number, string>, typeId: number, typeLabel: string,
  arr: Array<Object>): AnnouncementGroup {
  let notices: Array<NewsNotice> = [];
  for (let i = 0; i < arr.length; i++) {
    let a = J.obj(arr[i]);
    if (a === null) {
      continue;
    }
    let annId = J.num(a, 'ann_id');
    let title = J.str(a, 'title');
    if (title.length === 0) {
      continue;
    }
    let html = contentMap.get(annId);
    let n = new NewsNotice();
    n.annId = annId;
    n.title = title;
    n.subtitle = cleanSubtitle(J.str(a, 'subtitle'));
    n.banner = J.str(a, 'banner');
    let tl = J.str(a, 'type_label');
    n.typeLabel = tl.length > 0 ? tl : typeLabel;
    n.tagLabel = J.str(a, 'tag_label');
    n.type = J.num(a, 'type');
    n.startMs = parseTime(J.str(a, 'start_time'));
    n.endMs = parseTime(J.str(a, 'end_time'));
    n.content = cleanNoticeHtml(html === undefined ? '' : html);
    notices.push(n);
  }
  return new AnnouncementGroup(typeId, typeLabel, notices);
}

export function parseAnnouncementList(raw: string): Array<AnnouncementGroup> {
  try {
    let obj = J.root(raw);
    if (obj === null || J.num(obj, 'retcode') !== 0) {
      return [];
    }
    let data = J.obj(obj['data']);
    let arr = data === null ? null : J.arr(data['list']);
    if (arr === null) {
      return [];
    }
    let groups: Array<AnnouncementGroup> = [];
    for (let i = 0; i < arr.length; i++) {
      let g = J.obj(arr[i]);
      if (g === null) {
        continue;
      }
      let typeId = J.num(g, 'type_id') !== 0 ? J.num(g, 'type_id') : i + 1;
      let typeLabel = J.str(g, 'type_label');
      let list = J.arr(g['list']);
      if (list === null) {
        continue;
      }
      let group = mergeContent(new Map<number, string>(), typeId, typeLabel, list);
      if (group.notices.length > 0) {
        groups.push(group);
      }
    }
    return groups;
  } catch (e) {
    return [];
  }
}

export function parseAnnouncementContent(raw: string): Map<number, string> {
  let map = new Map<number, string>();
  try {
    let obj = J.root(raw);
    if (obj === null || J.num(obj, 'retcode') !== 0) {
      return map;
    }
    let data = J.obj(obj['data']);
    let arr = data === null ? null : J.arr(data['list']);
    if (arr === null) {
      return map;
    }
    for (let i = 0; i < arr.length; i++) {
      let c = J.obj(arr[i]);
      if (c === null) {
        continue;
      }
      let id = J.num(c, 'ann_id');
      let content = J.str(c, 'content');
      if (id !== 0 && content.trim().length > 0) {
        map.set(id, content);
      }
    }
    return map;
  } catch (e) {
    return map;
  }
}

function groupOrder(typeId: number): number {
  if (typeId === 1) {
    return 0;
  }
  if (typeId === 2) {
    return 1;
  }
  return 2;
}

/**
 * 拉取公告列表。
 *
 * 实测（2026-09）：platform=android/ios 在这个接口上返回的是空列表（只有 pc 有数据），
 * 所以不做多平台合并，只取 pc —— 之前"游戏公告获取不全"的真正原因是界面侧写死只显示前 12 条。
 * 活动公告（type_id = 1）排最前，其次游戏公告（2）；活动公告内部按截止时间升序。
 */
export async function fetchAnnouncements(region: string): Promise<AnnouncementResult> {
  try {
    let listResp = await Http.get(ApiConst.annListUrl(region), Announcement.headers());
    let listObj = J.root(listResp.body);
    if (listObj === null) {
      return new AnnouncementResult([], -1, '响应解析失败');
    }
    let retcode = J.num(listObj, 'retcode');
    if (retcode !== 0) {
      return new AnnouncementResult([], retcode, J.str(listObj, 'message'));
    }

    let groups = parseAnnouncementList(listResp.body);
    if (groups.length === 0) {
      return new AnnouncementResult([], 0, '');
    }

    groups.sort((a: AnnouncementGroup, b: AnnouncementGroup) => groupOrder(a.typeId) - groupOrder(b.typeId));
    for (let i = 0; i < groups.length; i++) {
      let g = groups[i];
      if (g.typeId === 1) {
        g.notices.sort((a: NewsNotice, b: NewsNotice) => {
          let av = a.endMs === 0 ? Number.MAX_VALUE : a.endMs;
          let bv = b.endMs === 0 ? Number.MAX_VALUE : b.endMs;
          return av - bv;
        });
      }
    }
    return new AnnouncementResult(groups, 0, '');
  } catch (e) {
    let msg = e instanceof Error && e.message !== undefined ? e.message : '网络错误';
    return new AnnouncementResult([], -1, msg);
  }
}

// 公告正文缓存：进详情时才拉，30 分钟内复用（对应 Kotlin @Volatile 字段）。
let noticeCache: Map<number, string> | null = null;
let noticeCacheAt = 0;

/** 拉取全部公告正文并按 ann_id 索引（带 30 分钟内存缓存）。 */
export async function fetchAnnouncementContents(region: string): Promise<Map<number, string>> {
  if (noticeCache !== null && Date.now() - noticeCacheAt < 30 * 60000) {
    return noticeCache;
  }
  try {
    let resp = await Http.get(ApiConst.annContentUrl(region), Announcement.headers());
    let map = parseAnnouncementContent(resp.body);
    if (map.size > 0) {
      noticeCache = map;
      noticeCacheAt = Date.now();
    }
    return map;
  } catch (e) {
    let empty = new Map<number, string>();
    return noticeCache !== null ? noticeCache : empty;
  }
}

export class Announcement {
  static async fetch(): Promise<AnnouncementResult> {
    return fetchAnnouncements('cn_gf01');
  }

  static headers(): Map<string, string> {
    let headers = new Map<string, string>();
    headers.set('User-Agent', ApiConst.UA_DESKTOP);
    headers.set('Accept', 'application/json');
    return headers;
  }
}
