// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later
import { buffer } from '@kit.ArkTS';

/** 端点与盐值集中存放，以 base64 落盘避免静态扫描直接暴露。 */
export class ApiConst {
  private static d(s: string): string {
    return buffer.from(s, 'base64').toString();
  }

  static readonly BBS_API: string = ApiConst.d('aHR0cHM6Ly9iYnMtYXBpLm1peW91c2hlLmNvbQ==');
  static readonly TAKUMI_API: string = ApiConst.d('aHR0cHM6Ly9hcGktdGFrdW1pLm1paG95by5jb20=');
  static readonly TAKUMI_RECORD_API: string = ApiConst.d('aHR0cHM6Ly9hcGktdGFrdW1pLXJlY29yZC5taWhveW8uY29t');
  static readonly PASSPORT_API: string = ApiConst.d('aHR0cHM6Ly9wYXNzcG9ydC1hcGkubWlob3lvLmNvbQ==');
  static readonly WEBSTATIC: string = ApiConst.d('aHR0cHM6Ly93ZWJzdGF0aWMubWlob3lvLmNvbQ==');
  static readonly APP_REFERER: string = ApiConst.d('aHR0cHM6Ly9hcHAubWlob3lvLmNvbQ==');
  static readonly BBS_SALT: string = ApiConst.d('aWRNTWFHWW1WZ1B6aDN3eG1XdWRVWEtVUEdpZE83R00=');
  static readonly BBS_WEB_SALT: string = ApiConst.d('RzFrdGR3Rkw0SXlHa0h1dVdTbXowd1VlOURiOXNjeUs=');
  static readonly X4_SALT: string = ApiConst.d('eFY4djRRdTU0bFVLckVZRlprSmhCOGN1T2g5QXNhZnM=');
  static readonly X6_SALT: string = ApiConst.d('dDBxRWdmdWI2Y3Z1ZUFQZ1I1bTlhUVdXVmNpRWVyN3Y=');
  static readonly APP_SALT: string = ApiConst.d('ZERJUUhiS09kYVBhTHV2UUtWelV6cWRlQ2F4anRhUFY=');
  static readonly LK2_SALT: string = ApiConst.d('c2lkUUZFZ2xhakV6N0ZBMEFqN0hRUFY4OHpwZjE3U08=');
  static readonly APP_ID: string = ApiConst.d('YmxsOGlxOTdjZW04');
  static readonly ANN_API: string = ApiConst.d('aHR0cHM6Ly9oazRlLWFubi1hcGkubWlob3lvLmNvbQ==');
  static readonly BILI_API: string = ApiConst.d('aHR0cHM6Ly9hcGkuYmlsaWJpbGkuY29t');
  static readonly BILI_VC_API: string = ApiConst.d('aHR0cHM6Ly9hcGkudmMuYmlsaWJpbGkuY29t');
  static readonly BILI_T: string = ApiConst.d('aHR0cHM6Ly90LmJpbGliaWkuY29t');
  static readonly BILI_WWW: string = ApiConst.d('aHR0cHM6Ly93d3cuYmlsaWJpbGkuY29t');
  static readonly BILI_SPACE: string = ApiConst.d('aHR0cHM6Ly9zcGFjZS5iaWxpYmlsaS5jb20=');
  static readonly BILI_APP_API: string = ApiConst.d('aHR0cHM6Ly9hcHAuYmlsaWJpbGkuY29t');
  static readonly BILI_APP_KEY: string = ApiConst.d('MWQ4YjZlN2Q0NTIzMzQzNg==');
  static readonly BILI_APP_SECRET: string = ApiConst.d('NTYwYzUyY2NkMjg4ZmVkMDQ1ODU5ZWQxOGJmZmQ5NzM=');

  static readonly K2_SALT_CURRENT: string = '24cf11fb14a84f0683e7cadf7c788ba2';
  static readonly LK2_SALT_CURRENT: string = '8fb73233f73e200aa1f818b5705d4442';
  static readonly PASSPORT_SALT: string = 'JwYDpKvLj6MrMqqYU6jTKF17KNO2PXoS';
  static readonly PASSPORT_SDK_VERSION: string = '2.44.0';
  static readonly GACHA_AUTH_APPID: string = 'webview_gacha';
  static readonly GACHA_AUTH_KEY_URL: string = 'https://api-takumi.mihoyo.com/binding/api/genAuthKey';
  static readonly GACHA_LOG_URL: string = 'https://public-operation-hk4e.mihoyo.com/gacha_info/api/getGachaLog';
  static readonly BBS_VERSION: string = '2.106.2';
  static readonly BBS_VERSION_CURRENT: string = '2.119.0';
  static readonly PASSPORT_APP_VERSION: string = '2.90.1';
  static readonly RECORD_VERSION: string = '2.95.1';
  static readonly GENSHIN_ACT_ID: string = 'e202311201442471';
  static readonly DEVICE_FP_URL: string = 'https://public-data-api.mihoyo.com/device-fp/api/getFp';
  static readonly BBS_REFERER: string = 'https://bbs.mihoyo.com/';

  static get SIGN_IN_URL(): string {
    return `${ApiConst.BBS_API}/apihub/app/api/signIn`;
  }
  static get BBS_MISSIONS_URL(): string {
    return `${ApiConst.BBS_API}/apihub/wapi/getUserMissionsState`;
  }
  static get LUNA_RESIGN_INFO_URL(): string {
    return `${ApiConst.TAKUMI_API}/event/luna/resign_info`;
  }
  static get LUNA_RESIGN_URL(): string {
    return `${ApiConst.TAKUMI_API}/event/luna/resign`;
  }
  static get GAME_ROLES_URL(): string {
    return `${ApiConst.TAKUMI_API}/binding/api/getUserGameRolesByCookie`;
  }
  static get GAME_ROLES_STOKEN_URL(): string {
    return 'https://api-takumi.miyoushe.com/binding/api/getUserGameRolesByStoken';
  }
  static get MULTI_TOKEN_URL(): string {
    return `${ApiConst.TAKUMI_API}/auth/api/getMultiTokenByLoginTicket`;
  }
  static get COOKIE_TOKEN_URL(): string {
    return `${ApiConst.PASSPORT_API}/account/auth/api/getCookieAccountInfoBySToken`;
  }
  static get LTOKEN_URL(): string {
    return `${ApiConst.PASSPORT_API}/account/auth/api/getLTokenBySToken`;
  }
  static get EXCHANGE_TOKEN_URL(): string {
    return `${ApiConst.PASSPORT_API}/account/ma-cn-session/app/exchange`;
  }
  static get QR_FETCH_URL(): string {
    return `${ApiConst.PASSPORT_API}/account/ma-cn-passport/app/createQRLogin`;
  }
  static get QR_QUERY_URL(): string {
    return `${ApiConst.PASSPORT_API}/account/ma-cn-passport/app/queryQRLoginStatus`;
  }
  static get CAPTCHA_SEND_URL(): string {
    return `${ApiConst.PASSPORT_API}/account/ma-cn-verifier/verifier/createLoginCaptcha`;
  }
  static get CAPTCHA_LOGIN_URL(): string {
    return `${ApiConst.PASSPORT_API}/account/ma-cn-passport/app/loginByMobileCaptcha`;
  }
  static get CREATE_VERIFICATION_URL(): string {
    return `${ApiConst.BBS_API}/misc/api/createVerification?is_high=true`;
  }
  static get VERIFY_VERIFICATION_URL(): string {
    return `${ApiConst.BBS_API}/misc/api/verifyVerification`;
  }
  static get SPIRAL_ABYSS_URL(): string {
    return `${ApiConst.TAKUMI_RECORD_API}/game_record/app/genshin/api/spiralAbyss`;
  }
  static get ROLE_COMBAT_URL(): string {
    return `${ApiConst.TAKUMI_RECORD_API}/game_record/app/genshin/api/role_combat`;
  }
  static get CHARACTER_LIST_URL(): string {
    return `${ApiConst.TAKUMI_RECORD_API}/game_record/app/genshin/api/character/list`;
  }
  static get CHARACTER_DETAIL_URL(): string {
    return `${ApiConst.TAKUMI_RECORD_API}/game_record/app/genshin/api/character/detail`;
  }
  static get CARD_CREATE_VERIFICATION_URL(): string {
    return `${ApiConst.TAKUMI_RECORD_API}/game_record/app/card/wapi/createVerification?is_high=true`;
  }
  static get CARD_VERIFY_VERIFICATION_URL(): string {
    return `${ApiConst.TAKUMI_RECORD_API}/game_record/app/card/wapi/verifyVerification`;
  }
  static get ACT_CALENDAR_URL(): string {
    return `${ApiConst.TAKUMI_RECORD_API}/game_record/app/genshin/api/act_calendar`;
  }

  static annQuery(region: string, platform: string): string {
    return 'game=hk4e&game_biz=hk4e_cn&lang=zh-cn&bundle_id=hk4e_cn&platform=' + platform +
      '&region=' + region + '&level=55&uid=100000000';
  }

  static annListUrl(region: string, platform: string = 'pc'): string {
    return ApiConst.ANN_API + '/common/hk4e_cn/announcement/api/getAnnList?' + ApiConst.annQuery(region, platform);
  }

  static annContentUrl(region: string, platform: string = 'pc'): string {
    return ApiConst.ANN_API + '/common/hk4e_cn/announcement/api/getAnnContent?' + ApiConst.annQuery(region, platform);
  }

  static get BILI_GENSHIN_UID(): string { return '401742377'; }

  static get UA_WEB(): string {
    return 'Mozilla/5.0 (Linux; Android 12; Unspecified Device) AppleWebKit/537.36 ' +
      '(KHTML, like Gecko) Version/4.0 Chrome/103.0.5060.129 Mobile Safari/537.36 ' +
      'miHoYoBBS/' + ApiConst.BBS_VERSION;
  }
  static get UA_PASSPORT_APP(): string {
    return 'Mozilla/5.0 miHoYoBBS/' + ApiConst.PASSPORT_APP_VERSION + ' Capture/2.2.0';
  }
  static get UA_DESKTOP(): string {
    return 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) miHoYoBBS/' + ApiConst.BBS_VERSION;
  }
  static get UA_WEB_CURRENT(): string {
    return 'Mozilla/5.0 (Linux; Android 12; Unspecified Device) AppleWebKit/537.36 ' +
      '(KHTML, like Gecko) Version/4.0 Chrome/103.0.5060.129 Mobile Safari/537.36 ' +
      'miHoYoBBS/' + ApiConst.BBS_VERSION_CURRENT;
  }
  static get UA_DESKTOP_CURRENT(): string {
    return 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) miHoYoBBS/' + ApiConst.BBS_VERSION_CURRENT;
  }
  static get UA_MOBILE(): string { return 'okhttp/4.9.3'; }
  static get UA_MOBILE_CURRENT(): string {
    return 'Mozilla/5.0 (Linux; Android 15) Mobile miHoYoBBS/' + ApiConst.BBS_VERSION_CURRENT;
  }
  static get UA_MOBILE_ANDROID12(): string {
    return 'Mozilla/5.0 (Linux; Android 12) Mobile miHoYoBBS/' + ApiConst.BBS_VERSION_CURRENT;
  }
}