// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';

/**
 * 米哈游 passport 登录接口使用的 RSA 加密（1024 位，PKCS#1 v1.5）。
 */
export class Rsa {
  private static readonly MODULUS_HEX: string =
    'c3bde91d3cc1cddc06219bfbe4b494fe609afb708e4372c34aa9db31e43657d200' +
    'ee585b888f377006eb6b2183cd9912751bcc9b0c817ba035b6784a66e6c31b2fd' +
    'cecf44c5709dbeaae7e75a842dbaa3d17c6d3132296821c5488e743df3e94c557' +
    'd5edfe19b2570a24a0e5c59401200a7f900a01ace766c5a1832dca2fb111';

  /** 公钥不可变，缓存复用。 */
  private static key: cryptoFramework.PubKey | null = null;

  private static async getKey(): Promise<cryptoFramework.PubKey> {
    if (Rsa.key !== null) {
      return Rsa.key;
    }
    let gen = cryptoFramework.createAsyKeyGenerator('RSA1024');
    let nBuf = Rsa.hexToBytes(Rsa.MODULUS_HEX);
    let eBuf = new Uint8Array([0x01, 0x00, 0x01]);
    let pair = await gen.convertKey({ data: nBuf }, { data: eBuf });
    Rsa.key = pair.pubKey;
    return Rsa.key;
  }

  private static hexToBytes(hex: string): Uint8Array {
    let out = new Uint8Array(hex.length / 2);
    for (let i = 0; i < out.length; i++) {
      out[i] = parseInt(hex.substr(i * 2, 2), 16);
    }
    return out;
  }

  static async encrypt(text: string): Promise<string> {
    let pub = await Rsa.getKey();
    let cipher = cryptoFramework.createCipher('RSA1024|PKCS1');
    await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, pub, null);
    let input = new util.TextEncoder().encodeInto(text);
    let out = await cipher.doFinal({ data: input });
    let base64 = new util.Base64Helper();
    return base64.encodeToStringSync(out.data);
  }
}
