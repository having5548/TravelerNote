// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later
import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';

export class HttpResult {
  code: number = 0;
  body: string = '';
  headers: Map<string, string> = new Map();

  constructor(code: number, body: string, headers: Map<string, string>) {
    this.code = code;
    this.body = body;
    this.headers = headers;
  }
}

/** 轻量 HTTP 客户端（@ohos.net.http），对应 Android 版 Http.kt。 */
export class Http {
  private static readonly CONNECT_TIMEOUT = 12000;
  private static readonly READ_TIMEOUT = 18000;

  static async get(url: string, headers: Map<string, string>): Promise<HttpResult> {
    return Http.request(url, http.RequestMethod.GET, '', headers);
  }

  static async post(url: string, body: string, headers: Map<string, string>): Promise<HttpResult> {
    return Http.request(url, http.RequestMethod.POST, body, headers);
  }

  private static async request(url: string, method: http.RequestMethod,
    body: string, headers: Map<string, string>): Promise<HttpResult> {
    let client = http.createHttp();
    try {
      let headerObj: Record<string, string> = {};
      headers.forEach((v: string, k: string) => {
        if (k.length > 0 && v.length > 0) {
          headerObj[k] = v;
        }
      });
      if (method === http.RequestMethod.POST && headers.get('Content-Type') === undefined) {
        headerObj['Content-Type'] = 'application/json; charset=UTF-8';
      }
      let opt: http.HttpRequestOptions = {
        method: method,
        header: headerObj,
        connectTimeout: Http.CONNECT_TIMEOUT,
        readTimeout: Http.READ_TIMEOUT,
        usingCache: false
      };
      if (method === http.RequestMethod.POST && body.length > 0) {
        opt.extraData = body;
      }
      let resp = await client.request(url, opt);
      let hm = new Map<string, string>();
      let rh = resp.header as Record<string, string>;
      if (rh) {
        for (let k of Object.keys(rh)) {
          let v = rh[k];
          if (Array.isArray(v)) {
            let arr = v as Array<string>;
            hm.set(k.toLowerCase(), arr.length > 0 ? arr[0] : '');
          } else {
            hm.set(k.toLowerCase(), v);
          }
        }
      }
      return new HttpResult(resp.responseCode, typeof resp.result === 'string'
        ? resp.result : new util.TextDecoder().decodeToString(new Uint8Array(resp.result as ArrayBuffer)), hm);
    } catch (e) {
      return new HttpResult(0, '', new Map());
    } finally {
      client.destroy();
    }
  }
}