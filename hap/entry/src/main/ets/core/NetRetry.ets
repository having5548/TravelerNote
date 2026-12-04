// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

/**
 * 网络重试与"人话"错误文案（对应 Android 版 net/NetRetry.kt）。
 *
 * Kotlin 版用 Thread.sleep 同步重试；鸿蒙侧全部异步，所以 block 是 () => Promise<T>，
 * 等待用 Promise + setTimeout 实现。
 */
export class NetRetry {
  private static readonly DELAYS: Array<number> = [400, 1200, 2500];

  static sleep(ms: number): Promise<void> {
    return new Promise<void>((resolve) => {
      setTimeout(resolve, ms);
    });
  }

  /**
   * 执行 block，遇到可重试的网络故障时按 delays 间隔重试；
   * 非网络故障（例如解析失败、参数错误）立即抛出，不做无谓等待。
   */
  static async withRetry<T>(delays: Array<number> = NetRetry.DELAYS, block: () => Promise<T>): Promise<T> {
    let attempt = 0;
    for (; ;) {
      try {
        return await block();
      } catch (t) {
        let err = t as Error;
        if (attempt >= delays.length || !NetRetry.isTransient(err)) {
          throw err;
        }
        await NetRetry.sleep(delays[attempt]);
        attempt++;
      }
    }
  }

  /** 是否是"等一会儿就好"的网络故障（DNS / 连不上 / 超时 / 网络不可达）。 */
  static isTransient(t: Error): boolean {
    let msg = t.message === undefined || t.message === null ? '' : t.message.toLowerCase();
    return msg.indexOf('unable to resolve host') >= 0 ||
      msg.indexOf('failed to connect') >= 0 ||
      msg.indexOf('timed out') >= 0 ||
      msg.indexOf('connection reset') >= 0 ||
      msg.indexOf('network is unreachable') >= 0 ||
      msg.indexOf('getaddrinfo') >= 0 ||
      msg.indexOf('econnrefused') >= 0 ||
      msg.indexOf('econnreset') >= 0;
  }

  /** 短句文案：别把英文异常原样丢给用户。 */
  static friendlyMessage(t: Error, fallback: string = '暂时获取失败'): string {
    let msg = t.message === undefined || t.message === null ? '' : t.message.toLowerCase();
    if (msg.indexOf('unable to resolve host') >= 0 || msg.indexOf('getaddrinfo') >= 0) {
      return '网络不可用（检查设备联网后重试）';
    }
    if (msg.indexOf('timed out') >= 0) {
      return '网络超时，请稍后重试';
    }
    if (msg.indexOf('failed to connect') >= 0 || msg.indexOf('econnrefused') >= 0) {
      return '连接服务器失败，请稍后重试';
    }
    if (t.message !== undefined && t.message.trim().length > 0) {
      return t.message;
    }
    return fallback;
  }
}
