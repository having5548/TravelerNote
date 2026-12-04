// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

import { Http } from './Http';
import { ApiConst } from './ApiConst';
import { DS } from './Ds';
import { J } from './Models';

/**
 * 原神官方 B 站账号的内容。对应 Android 版 net/BiliDynamic.kt。
 *
 * B 站把空间动态接口（x/polymer/web-dynamic/v1/feed/space）加上了风控：
 * 不带登录态直接请求会返回 -412 request was banned，加上 buvid3 / bili_ticket
 * 与 wbi 签名也一样（实测）。所以这里分两条路：
 *
 * 1. 官方投稿 + 专栏：走客户端接口 app.bilibili.com/x/v2/space（appkey 签名，无需登录）。
 *    返回 735 条投稿视频与 246 篇专栏，每条都自带官方深链
 *    bilibili://video/<aid>、bilibili://article/<id> —— 正好用来唤起哔哩哔哩客户端。
 * 2. 真实动态（图文）：鸿蒙侧由 UI 层的 Web 组件打开官方动态页，
 *    拦截页面自己发出的 feed/space 响应（页面里带着 B 站自己发的风控 cookie），
 *    再交给 parseCapturedDynamics 解析。拿不到就只显示第 1 条路的内容。
 */

export class BiliDynamicItem {
  id: string = '';
  pubMs: number = 0;
  /** 动态正文 / 专栏摘要 / 视频标题。 */
  text: string = '';
  images: Array<string> = [];
  /** 动态 / 视频 / 专栏。 */
  kind: string = '';
  isVideo: boolean = false;
  bvid: string = '';
  aid: number = 0;
  /** 视频时长、播放量等一行补充信息。 */
  meta: string = '';
  /** B 站官方深链（bilibili://video/... 或 bilibili://article/...）。 */
  deepLink: string = '';
  webUrl: string = '';
}

export class BiliDynamicResult {
  items: Array<BiliDynamicItem>;
  retcode: number;
  message: string;

  constructor(items: Array<BiliDynamicItem>, retcode: number, message: string) {
    this.items = items;
    this.retcode = retcode;
    this.message = message;
  }

  get ok(): boolean {
    return this.retcode === 0;
  }
}

const BILI_UA = 'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) ' +
  'Chrome/122.0.0.0 Mobile Safari/537.36';

/** 客户端接口用 appkey + md5(query + appsecret) 签名，不需要登录态。 */
function appSign(query: string): string {
  return DS.md5(query + ApiConst.BILI_APP_SECRET);
}

/**
 * 拼 query 时所有参数（含 ts）必须按 key 字母序排列：
 * 服务端是按排序后的参数重算签名的，顺序不对会直接返回 -3 签名错误（实测）。
 */
function appApiUrl(path: string, params: Array<[string, string]>): string {
  let ts = String(Math.floor(Date.now() / 1000));
  let all: Array<[string, string]> = [];
  for (let i = 0; i < params.length; i++) {
    all.push(params[i]);
  }
  all.push(['appkey', ApiConst.BILI_APP_KEY]);
  all.push(['ts', ts]);
  all.sort((a: [string, string], b: [string, string]) => a[0] < b[0] ? -1 : (a[0] > b[0] ? 1 : 0));
  let parts: Array<string> = [];
  for (let i = 0; i < all.length; i++) {
    parts.push(all[i][0] + '=' + all[i][1]);
  }
  let query = parts.join('&');
  return ApiConst.BILI_APP_API + path + '?' + query + '&sign=' + appSign(query);
}

function appHeaders(): Map<string, string> {
  let headers = new Map<string, string>();
  headers.set('User-Agent', BILI_UA);
  headers.set('Accept', 'application/json');
  return headers;
}

function durationText(seconds: number): string {
  if (seconds <= 0) {
    return '';
  }
  let h = Math.floor(seconds / 3600);
  let m = Math.floor((seconds % 3600) / 60);
  let s = seconds % 60;
  let mm = m < 10 ? '0' + m : String(m);
  let ss = s < 10 ? '0' + s : String(s);
  if (h > 0) {
    let hh = h < 10 ? '0' + h : String(h);
    return hh + ':' + mm + ':' + ss;
  }
  return mm + ':' + ss;
}

function httpsUp(url: string): string {
  return url.replace('http://', 'https://');
}

function parseVideos(data: Record<string, Object>): Array<BiliDynamicItem> {
  let archive = J.obj(data['archive']);
  let arr = archive === null ? null : J.arr(archive['item']);
  let out: Array<BiliDynamicItem> = [];
  if (arr === null) {
    return out;
  }
  for (let i = 0; i < arr.length; i++) {
    let v = J.obj(arr[i]);
    if (v === null) {
      continue;
    }
    let title = J.str(v, 'title');
    let bvid = J.str(v, 'bvid');
    let aid = J.num(v, 'param');
    if (title.trim().length === 0 || (bvid.length === 0 && aid === 0)) {
      continue;
    }
    let cover = httpsUp(J.str(v, 'cover'));
    let meta = durationText(J.num(v, 'duration'));
    let view = J.str(v, 'view_content');
    if (view.trim().length > 0) {
      meta = meta.length > 0 ? meta + ' · ' + view + '播放' : view + '播放';
    }
    let uri = J.str(v, 'uri');
    let item = new BiliDynamicItem();
    item.id = bvid.length > 0 ? bvid : String(aid);
    item.pubMs = J.num(v, 'ctime') * 1000;
    item.text = title;
    item.images = cover.length > 0 ? [cover] : [];
    item.kind = '视频';
    item.isVideo = true;
    item.bvid = bvid;
    item.aid = aid;
    item.meta = meta;
    // 官方深链形如 bilibili://video/<aid>?cid=...
    item.deepLink = uri.indexOf('bilibili://') === 0 ? uri : 'bilibili://video/' + aid;
    item.webUrl = bvid.length > 0 ? ApiConst.BILI_WWW + '/video/' + bvid : '';
    out.push(item);
  }
  return out;
}

function parseArticles(data: Record<string, Object>): Array<BiliDynamicItem> {
  let article = J.obj(data['article']);
  let arr = article === null ? null : J.arr(article['item']);
  let out: Array<BiliDynamicItem> = [];
  if (arr === null) {
    return out;
  }
  for (let i = 0; i < arr.length; i++) {
    let a = J.obj(arr[i]);
    if (a === null) {
      continue;
    }
    let title = J.str(a, 'title');
    let id = J.num(a, 'id');
    if (title.trim().length === 0 || id === 0) {
      continue;
    }
    let banner = J.str(a, 'banner_url');
    let cover = banner.length > 0 ? banner : '';
    if (cover.length === 0) {
      let imgs = J.arr(a['image_urls']);
      if (imgs !== null && imgs.length > 0) {
        let first = J.strRaw(imgs[0]);
        cover = first;
      }
    }
    cover = httpsUp(cover);
    let view = 0;
    let stats = J.obj(a['stats']);
    if (stats !== null) {
      view = J.num(stats, 'view');
    }
    let item = new BiliDynamicItem();
    item.id = String(id);
    item.pubMs = J.num(a, 'publish_time') * 1000;
    item.text = title + '\n' + J.str(a, 'summary');
    item.images = cover.length > 0 ? [cover] : [];
    item.kind = '专栏';
    item.isVideo = false;
    item.bvid = '';
    item.aid = 0;
    item.meta = view > 0 ? view + '阅读' : '';
    item.deepLink = 'bilibili://article/' + id;
    item.webUrl = ApiConst.BILI_WWW + '/read/cv' + id;
    out.push(item);
  }
  return out;
}

/** 官方投稿 + 专栏（客户端接口，无需登录，稳定可用）。 */
export class BiliDynamic {
  static async fetch(): Promise<BiliDynamicResult> {
    return fetchOfficialBiliContent();
  }
}

export async function fetchOfficialBiliContent(): Promise<BiliDynamicResult> {
  try {
    let url = appApiUrl('/x/v2/space', [
      ['build', '7860000'],
      ['mobi_app', 'android'],
      ['platform', 'android'],
      ['ps', '20'],
      ['vmid', ApiConst.BILI_GENSHIN_UID]
    ]);
    let resp = await Http.get(url, appHeaders());
    let obj = J.root(resp.body);
    if (obj === null) {
      return new BiliDynamicResult([], -1, '响应解析失败');
    }
    let code = J.num(obj, 'code');
    if (code !== 0) {
      return new BiliDynamicResult([], code, J.str(obj, 'message'));
    }
    let data = J.obj(obj['data']);
    if (data === null) {
      return new BiliDynamicResult([], 0, '');
    }
    let items: Array<BiliDynamicItem> = [];
    let videos = parseVideos(data);
    for (let i = 0; i < videos.length; i++) {
      items.push(videos[i]);
    }
    let articles = parseArticles(data);
    for (let i = 0; i < articles.length; i++) {
      items.push(articles[i]);
    }
    items.sort((a: BiliDynamicItem, b: BiliDynamicItem) => b.pubMs - a.pubMs);
    return new BiliDynamicResult(items, 0, '');
  } catch (e) {
    let msg = e instanceof Error && e.message !== undefined ? e.message : '网络错误';
    return new BiliDynamicResult([], -1, msg);
  }
}

function collectImages(arr: Array<Object> | null): Array<string> {
  let out: Array<string> = [];
  if (arr === null) {
    return out;
  }
  for (let i = 0; i < arr.length; i++) {
    let o = J.obj(arr[i]);
    if (o === null) {
      continue;
    }
    let url = J.str(o, 'url');
    if (url.length === 0) {
      url = J.str(o, 'src');
    }
    if (url.length > 0) {
      out.push(httpsUp(url));
    }
  }
  return out;
}

function distinct(list: Array<string>): Array<string> {
  let seen = new Set<string>();
  let out: Array<string> = [];
  for (let i = 0; i < list.length; i++) {
    if (!seen.has(list[i])) {
      seen.add(list[i]);
      out.push(list[i]);
    }
  }
  return out;
}

/**
 * 解析 Web 组件捕获到的动态。鸿蒙 UI 层的 JS 已把 feed/space 响应裁剪成
 * {items:[{id_str,type,pub_ts,text,pics,aid,bvid}]}，过桥的数据量小很多。
 */
export function parseCapturedDynamics(raw: string): BiliDynamicResult {
  try {
    let obj = J.root(raw);
    if (obj === null) {
      return new BiliDynamicResult([], -1, '动态解析失败');
    }
    let arr = J.arr(obj['items']);
    if (arr === null) {
      return new BiliDynamicResult([], 0, '');
    }
    let items: Array<BiliDynamicItem> = [];
    for (let i = 0; i < arr.length; i++) {
      let it = J.obj(arr[i]);
      if (it === null) {
        continue;
      }
      let type = J.str(it, 'type');
      let aid = J.num(it, 'aid');
      let bvid = J.str(it, 'bvid');
      let isVideo = aid > 0 || bvid.length > 0 || type === 'DYNAMIC_TYPE_AV';
      let images = collectImages(J.arr(it['pics']));
      let idStr = J.str(it, 'id_str');
      let text = J.str(it, 'text').trim();
      if (idStr.length === 0 && text.length === 0 && images.length === 0) {
        continue;
      }
      let item = new BiliDynamicItem();
      item.id = idStr;
      item.pubMs = J.num(it, 'pub_ts') * 1000;
      item.text = text;
      item.images = distinct(images);
      item.kind = isVideo ? '视频' : '动态';
      item.isVideo = isVideo;
      item.bvid = bvid;
      item.aid = aid;
      item.meta = '';
      item.deepLink = isVideo && aid > 0 ? 'bilibili://video/' + aid : '';
      item.webUrl = isVideo && bvid.length > 0
        ? ApiConst.BILI_WWW + '/video/' + bvid
        : ApiConst.BILI_T + '/' + idStr;
      items.push(item);
    }
    return new BiliDynamicResult(items, 0, '');
  } catch (e) {
    return new BiliDynamicResult([], -1, '动态解析失败');
  }
}
