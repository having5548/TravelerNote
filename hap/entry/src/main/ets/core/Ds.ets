// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';

/** miHoYo 动态签名（DS）生成。算法：md5("salt={salt}&t={t}&r={r}[&b={body}&q={query}]") */
export class DS {
  private static LOWER: string = 'abcdefghijklmnopqrstuvwxyz0123456789';

  static md5(input: string): string {
    let md = cryptoFramework.createMd('MD5');
    md.updateSync({ data: new util.TextEncoder().encodeInto(input) });
    let out = md.digestSync();
    return DS.toHex(out.data);
  }

  static toHex(bytes: Uint8Array): string {
    let s = '';
    for (let i = 0; i < bytes.length; i++) {
      s += (bytes[i] >> 4).toString(16) + (bytes[i] & 0x0F).toString(16);
    }
    return s;
  }

  private static randomText(len: number): string {
    let sb = '';
    for (let i = 0; i < len; i++) {
      sb += DS.LOWER.charAt(Math.floor(Math.random() * DS.LOWER.length));
    }
    return sb;
  }

  private static randomNum(): string {
    return (100001 + Math.floor(Math.random() * 100000)).toString();
  }

  /** 第一代签名：只含 salt/t/r。 */
  static gen1(salt: string): string {
    let t = Math.floor(Date.now() / 1000).toString();
    let r = DS.randomText(6);
    return t + ',' + r + ',' + DS.md5('salt=' + salt + '&t=' + t + '&r=' + r);
  }

  /** 第二代签名：含 body 与 query（r 为数字）。 */
  static gen2(salt: string, body: string, query: string): string {
    let t = Math.floor(Date.now() / 1000).toString();
    let r = DS.randomNum();
    return t + ',' + r + ',' + DS.md5('salt=' + salt + '&t=' + t + '&r=' + r + '&b=' + body + '&q=' + query);
  }

  /** 第二代签名（r 用 6 位小写字母+数字），Passport 交换接口要求这种写法。 */
  static gen2Text(salt: string, body: string, query: string): string {
    let t = Math.floor(Date.now() / 1000).toString();
    let r = DS.randomText(6);
    return t + ',' + r + ',' + DS.md5('salt=' + salt + '&t=' + t + '&r=' + r + '&b=' + body + '&q=' + query);
  }
}
