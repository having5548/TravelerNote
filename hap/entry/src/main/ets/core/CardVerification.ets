// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

import { Http } from './Http';
import { ApiConst } from './ApiConst';
import { MiyouApi } from './MiyouApi';
import { GeetestChallenge, VerificationPass, parseGeetestChallenge, parseVerificationPass } from './Models';

/**
 * 战绩接口（api-takumi-record）返回 retcode 1034「需要人机验证」时的 card wapi 验证流程。
 * 对应 Android 版 net/CardVerification.kt。
 *
 * 与社区签到的 misc/api/createVerification 不是同一套接口，必须用带
 * x-rpc-challenge_game: 2（原神）和 x-rpc-challenge_path（必须是完整的接口 URL）的
 * card 接口，流程对齐胡桃工具箱 Snap.Hutao 的 CardClient + GeetestService：
 *
 * 1. GET  card/wapi/createVerification?is_high=true → gt / challenge；
 * 2. 用极验解出 geetest_challenge / validate / seccode；
 * 3. POST card/wapi/verifyVerification → 换回真正要放进 x-rpc-challenge 的 challenge；
 * 4. 带上 x-rpc-challenge 重放原战绩请求。
 */
export class CardVerification {
  /** x-rpc-challenge_game：2 = 原神（见 CardVerificationHeaders.Create）。 */
  static readonly CHALLENGE_GAME = '2';

  /** 服务端要求 challenge_path 为完整接口地址，与胡桃 toolbox 一致。 */
  static get challengePath(): string {
    return ApiConst.CHARACTER_LIST_URL;
  }

  private static headers(cookie: string, deviceId: string, deviceFp: string,
    query: string, body: string = ''): Map<string, string> {
    let h = MiyouApi.recordHeaders(cookie, deviceId, deviceFp, query, body);
    h.set('x-rpc-challenge_game', CardVerification.CHALLENGE_GAME);
    h.set('x-rpc-challenge_path', CardVerification.challengePath);
    return h;
  }

  /** 初始化人机验证，返回极验参数。 */
  static async create(cookie: string, deviceId: string, deviceFp: string): Promise<GeetestChallenge | null> {
    let query = 'is_high=true';
    let resp = await Http.get(ApiConst.CARD_CREATE_VERIFICATION_URL,
      CardVerification.headers(cookie, deviceId, deviceFp, query));
    return parseGeetestChallenge(resp.body);
  }

  /** 提交极验结果，换取可直接放进 x-rpc-challenge 的 challenge。 */
  static async verify(cookie: string, deviceId: string, deviceFp: string,
    gtChallenge: string, validate: string, seccode: string): Promise<VerificationPass | null> {
    let body = '{"geetest_challenge":"' + gtChallenge +
      '","geetest_validate":"' + validate +
      '","geetest_seccode":"' + seccode + '"}';
    let resp = await Http.post(
      ApiConst.CARD_VERIFY_VERIFICATION_URL,
      body,
      CardVerification.headers(cookie, deviceId, deviceFp, '', body)
    );
    return parseVerificationPass(resp.body);
  }
}
