import { hilog } from '@kit.PerformanceAnalysisKit';
// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

import { Http } from './Http';
import { ApiConst } from './ApiConst';
import { parseDeviceFp } from './Models';
import { CookieStore } from '../store/CookieStore';
import { util } from '@kit.ArkTS';

/**
 * 设备指纹注册（对应 Android 版 net/DeviceFp.kt）。
 *
 * 战绩类接口对设备指纹敏感：如果本地随机生成的 13 位 hex 从未向官方注册过，
 * 很容易被风控判定为异常环境，接口返回 retcode 5003（当前账号存在风险，暂无数据）。
 *
 * 流程对齐 Snap.Hutao（MIT，胡桃工具箱）的 UserFingerprintService：
 * 先本地随机 13 位 hex，再用 public-data-api 的 device-fp/api/getFp 注册，
 * 拿到服务器认可的 device_fp 后缓存 7 天（存 preferences），之后一直用它做 x-rpc-device_fp。
 */
export class DeviceFp {
  private static readonly TTL_MS: number = 7 * 24 * 60 * 60 * 1000;

  /** 返回可用的设备指纹；注册失败则退回本地随机值（可能仍被风控）。 */
  static async ensure(store: CookieStore): Promise<string> {
    let local = store.deviceFp();
    let saved = store.registeredFp();
    let savedAt = store.registeredFpAt();
    if (saved !== null && saved.trim().length > 0 && Date.now() - savedAt < DeviceFp.TTL_MS) {
      return saved;
    }
    let registered = await DeviceFp.register(store.deviceId(), local);
    if (registered !== null) {
      store.saveRegisteredFp(registered);
      return registered;
    }
    return saved !== null ? saved : local;
  }

  private static async register(deviceId: string, localFp: string): Promise<string | null> {
    let device = DeviceFp.randomUpperAndNumber(12);
    let product = DeviceFp.randomUpperAndNumber(6);
    let ext = new Map<string, Object>();
    ext.set('proxyStatus', 0);
    ext.set('isRoot', 0);
    ext.set('romCapacity', '512');
    ext.set('deviceName', device);
    ext.set('productName', product);
    ext.set('romRemain', '512');
    ext.set('hostname', 'dg02-pool03-kvm87');
    ext.set('screenSize', '1440x2905');
    ext.set('isTablet', 0);
    ext.set('aaid', '');
    ext.set('model', device);
    ext.set('brand', 'XiaoMi');
    ext.set('hardware', 'qcom');
    ext.set('deviceType', 'OP5913L1');
    ext.set('devId', 'REL');
    ext.set('serialNumber', 'unknown');
    ext.set('sdCapacity', 512215);
    ext.set('buildTime', '1693626947000');
    ext.set('buildUser', 'android-build');
    ext.set('simState', 5);
    ext.set('ramRemain', '239814');
    ext.set('appUpdateTimeDiff', 1702604034482);
    ext.set('deviceInfo', 'XiaoMi/' + product + '/OP5913L1:13/SKQ1.221119.001/T.118e6c7-5aa23-73911:user/release-keys');
    ext.set('vaid', '');
    ext.set('buildType', 'user');
    ext.set('sdkVersion', '34');
    ext.set('ui_mode', 'UI_MODE_TYPE_NORMAL');
    ext.set('isMockLocation', 0);
    ext.set('cpuType', 'arm64-v8a');
    ext.set('isAirMode', 0);
    ext.set('ringMode', 2);
    ext.set('chargeStatus', 1);
    ext.set('manufacturer', 'XiaoMi');
    ext.set('emulatorStatus', 0);
    ext.set('appMemory', '512');
    ext.set('osVersion', '14');
    ext.set('vendor', 'unknown');
    ext.set('accelerometer', '1.4883357x7.1712894x6.2847486');
    ext.set('sdRemain', 239600);
    ext.set('buildTags', 'release-keys');
    ext.set('packageName', 'com.mihoyo.hyperion');
    ext.set('networkType', 'WiFi');
    ext.set('oaid', '');
    ext.set('debugStatus', 1);
    ext.set('ramCapacity', '469679');
    ext.set('magnetometer', '20.081251x-27.487501x2.1937501');
    ext.set('display', product + '_13.1.0.181(CN01)');
    ext.set('appInstallTimeDiff', 1688455751496);
    ext.set('packageVersion', '2.20.1');
    ext.set('gyroscope', '0.030226856x0.014647375x0.010652636');
    ext.set('batteryStatus', 100);
    ext.set('hasKeyboard', 0);
    ext.set('board', 'taro');

    // 手工拼 ext_fields JSON（ArkTS 不能 JSON.stringify Map）
    let extParts: Array<string> = [];
    ext.forEach((value: Object, key: string) => {
      if (typeof value === 'number') {
        extParts.push('"' + key + '":' + value);
      } else {
        extParts.push('"' + key + '":"' + value + '"');
      }
    });
    let extJson = '{' + extParts.join(',') + '}';
    // 服务端要求 ext_fields 是「JSON 字符串」（转义后的），不是嵌套对象；Android 端
    // JSONObject.put 会自动转义，这里要手工转义，否则 getFp 一律 -502。
    let escaped = extJson.replace(/\\/g, '\\\\').replace(/"/g, '\\"');

    let body = '{"device_id":"' + DeviceFp.randomLowerHex(16) +
      '","bbs_device_id":"' + deviceId +
      '","seed_id":"' + util.generateRandomUUID(true) +
      '","seed_time":"' + Date.now().toString() +
      '","platform":"2"' +
      ',"device_fp":"' + localFp +
      '","app_name":"bbs_cn"' +
      ',"ext_fields":"' + escaped + '"}';

    let headers = new Map<string, string>();
    headers.set('User-Agent', ApiConst.UA_DESKTOP);
    headers.set('Accept', 'application/json');
    headers.set('Content-Type', 'application/json');
    try {
      let resp = await Http.post(ApiConst.DEVICE_FP_URL, body, headers);
      hilog.error(0xC0DE, 'FpReg', '%{public}s', resp.body.slice(0, 200));
      let fp = parseDeviceFp(resp.body);
      hilog.error(0xC0DE, 'FpReg', 'parsed=%{public}s', fp === null ? 'null' : fp);
      return fp;
    } catch (e) {
      return null;
    }
  }

  private static randomUpperAndNumber(length: number): string {
    let chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    let out = '';
    for (let i = 0; i < length; i++) {
      out += chars.charAt(Math.floor(Math.random() * chars.length));
    }
    return out;
  }

  private static randomLowerHex(length: number): string {
    let chars = '0123456789abcdef';
    let out = '';
    for (let i = 0; i < length; i++) {
      out += chars.charAt(Math.floor(Math.random() * chars.length));
    }
    return out;
  }
}
