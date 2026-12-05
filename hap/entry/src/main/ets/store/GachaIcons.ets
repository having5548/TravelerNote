// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { J } from '../core/Models';

/**
 * 祈愿物品图标：rawfile/gacha_icons.json 里是「中文名 → 米游社观测枢图鉴图片地址」的映射。
 * 对应 Android 版 ui/GachaIcons.kt。名字对不上时返回空串，由调用方退回通用祈愿图标。
 */
export class GachaIcons {
  private static table: Map<string, string> | null = null;

  private static build(context: common.Context): Map<string, string> {
    const cached = GachaIcons.table;
    if (cached !== null) {
      return cached;
    }
    const map: Map<string, string> = new Map();
    try {
      const u8 = context.resourceManager.getRawFileContentSync('gacha_icons.json');
      const text = new util.TextDecoder().decodeToString(u8);
      const root = J.root(text);
      if (root !== null) {
        GachaIcons.collect(J.obj(root['chars']), map);
        GachaIcons.collect(J.obj(root['weapons']), map);
      }
    } catch (e) {
    }
    GachaIcons.table = map;
    return map;
  }

  private static collect(part: Record<string, Object> | null, into: Map<string, string>): void {
    if (part === null) {
      return;
    }
    const names = Object.keys(part);
    for (let i = 0; i < names.length; i++) {
      const name = names[i];
      const url = J.strRaw(part[name]).trim();
      if (url.length > 0) {
        into.set(name, url);
      }
    }
  }

  /** 名字对应的图片地址；没有返回空串。 */
  static url(context: common.Context, name: string): string {
    const key = name.trim();
    if (key.length === 0) {
      return '';
    }
    const map = GachaIcons.build(context);
    const hit = map.get(key);
    if (hit !== undefined) {
      return hit;
    }
    // 旅行者在记录里可能只写「旅行者」，图鉴里是「旅行者·风」这种带元素的
    if (key === '旅行者') {
      let found = '';
      map.forEach((value: string, name2: string) => {
        if (found.length === 0 && name2.indexOf('旅行者') === 0) {
          found = value;
        }
      });
      return found;
    }
    return '';
  }
}
