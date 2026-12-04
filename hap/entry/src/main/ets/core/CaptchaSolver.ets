// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

import { Http } from './Http';
import { ApiConst } from './ApiConst';
import { SettingsStore } from '../store/SettingsStore';
import { J } from './Models';

/**
 * 无感验证：调用第三方打码接口自动识别极验验证码。
 * 对应 Android 版 net/CaptchaSolver.kt。
 * 默认关闭；未配置 userkey 时返回 null，由上层回退到网页手动验证。
 */
export class Solution {
  validate: string;
  challenge: string;

  constructor(validate: string, challenge: string) {
    this.validate = validate;
    this.challenge = challenge;
  }
}

export class CaptchaSolver {
  /** 返回 null 表示无解：上层回退网页手动验证。 */
  static async solve(settings: SettingsStore, gt: string, challenge: string): Promise<Solution | null> {
    if (!settings.getSeamlessCaptcha()) {
      return null;
    }
    let userkey = settings.getCaptchaUserkey().trim();
    let api = settings.getCaptchaApi().trim();
    if (userkey.length === 0 || api.length === 0) {
      return null;
    }
    // 本应用禁用明文流量（网络层只走 https），
    // 旧的 http 打码地址（含历史版本遗留的默认值）必然请求失败，直接当作未配置处理。
    let lower = api.toLowerCase();
    if (lower.indexOf('https://') !== 0) {
      return null;
    }

    let url = api + (api.indexOf('?') >= 0 ? '&' : '?') +
      'userkey=' + encodeURIComponent(userkey) +
      '&gt=' + encodeURIComponent(gt) +
      '&challenge=' + encodeURIComponent(challenge) +
      '&isJson=2';
    let headers = new Map<string, string>();
    headers.set('User-Agent', ApiConst.UA_WEB);
    let resp = await Http.get(url, headers);
    try {
      let obj = J.root(resp.body);
      if (obj === null) {
        return null;
      }
      if (J.str(obj, 'status') !== '0') {
        return null;
      }
      let raw = J.str(obj, 'data');
      let idx = raw.indexOf('|');
      if (idx <= 0) {
        return null;
      }
      let c = raw.substring(0, idx).trim();
      let v = raw.substring(idx + 1).trim();
      if (c.length === 0 || v.length === 0) {
        return null;
      }
      return new Solution(v, c);
    } catch (e) {
      return null;
    }
  }
}
