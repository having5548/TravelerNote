// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later
//
// 共享 UI 组件（纯展示，不含业务逻辑）。样式一律取自 Theme.ets 的 Linen Cobalt 令牌。
//
// 旧导出兼容：其他页面仍 import { CARD_RADIUS, CARD_PADDING, PAGE_PADDING, TITLE_SIZE,
// CARD_TITLE_SIZE, ON_IMAGE_SCRIM, ON_IMAGE_BAR, themeAccent, withAlpha, avoidTop, avoidBottom,
// BackButton, PageToolbar, PageHeading }，这里保留同名以免改到逻辑层调用点。
import { SettingsStore } from '../store/SettingsStore';
import {
  CARD_PAD,
  CONTENT_MAX_WIDTH,
  F_ACTION,
  F_BODY,
  F_CAPTION,
  F_CARD_TITLE,
  F_COUNT_PILL,
  F_LARGE_TITLE,
  F_OPTION_DESC,
  F_OPTION_TITLE,
  F_ROW_LABEL,
  F_ROW_SUB,
  F_SECTION,
  HEAD_RULE_GAP,
  HEAD_TO_CARD,
  ICON_SLOT,
  MARGIN,
  ON_ACCENT,
  RADIUS_CARD,
  RADIUS_FIELD,
  RADIUS_FULL,
  ROW_HEIGHT,
  ROW_HEIGHT_COMPACT,
  SECTION_GAP,
  W_BOLD,
  W_REGULAR,
  W_SEMIBOLD,
  accent,
  avoidBottom,
  avoidTop,
  card,
  cardFill,
  hairline,
  ink,
  paper,
  paperScrim,
  secondary,
  tertiary,
  well,
  withAlpha,
  bodyText
} from './Theme';

/* ---------------- 兼容旧导出（值已换成 Linen Cobalt 令牌） ---------------- */

export const CARD_RADIUS: number = RADIUS_CARD;
export const CARD_PADDING: number = CARD_PAD;
export const PAGE_PADDING: number = MARGIN;
export const TITLE_SIZE: number = F_LARGE_TITLE;
export const CARD_TITLE_SIZE: number = F_CARD_TITLE;
export const ON_IMAGE_SCRIM: string = '#8C000000';
export const ON_IMAGE_BAR: string = '#59000000';

export function themeAccent(): string {
  return accent();
}

export { withAlpha, avoidTop, avoidBottom, accent, paper, paperScrim, card, well, hairline, ink, secondary, tertiary, bodyText };

/* ---------------- 响应式骨架 ---------------- */

/**
 * 页面骨架：铺满屏的纸色底 + 居中限宽的内容列。
 * 同时把是否宽屏发布到 AppStorage（is_wide），供导航形态切换。
 */
@Component
export struct PageShell {
  @Prop onImage: boolean = false;
  /** 是否宽屏（平板/折叠展开）。用 @StorageProp 订阅，才能在旋转/分屏时重新布局。 */
  @StorageProp('is_wide') wide: boolean = false;
  @BuilderParam content: () => void = emptyBuilder;

  build() {
    Scroll() {
      Column() {
        this.content()
      }
      .width('100%')
      .constraintSize({ maxWidth: this.wide ? CONTENT_MAX_WIDTH : 99999 })
      .padding({ left: MARGIN, right: MARGIN })
      .onAreaChange((_old: Area, area: Area) => {
        AppStorage.setOrCreate('is_wide', (area.width as number) >= 600);
      })
    }
    .scrollBar(BarState.Off)
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .backgroundColor(this.onImage ? paperScrim() : paper())
  }
}

@Builder
function emptyBuilder() {
}

/* ---------------- Ruled Section Head ---------------- */

/** 23pt 粗标题 + 尾部沙色计数胶囊 + 下方 10pt 处 1pt 全宽暖色细线，再隔 14pt 到卡片。 */
@Component
export struct SectionHead {
  @Prop title: string = '';
  /** 计数胶囊文字，空串则不显示胶囊。 */
  @Prop count: string = '';
  /** 右上角文字动作（如「刷新」），空串则不显示。 */
  @Prop action: string = '';
  onAction: () => void = () => {};

  build() {
    Column() {
      Row({ space: 8 }) {
        Text(this.title)
          .fontSize(F_SECTION)
          .fontWeight(W_BOLD)
          .fontColor(ink())
          .layoutWeight(1)
        if (this.count.length > 0) {
          Text(this.count)
            .fontSize(F_COUNT_PILL)
            .fontWeight(W_SEMIBOLD)
            .fontColor(secondary())
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(RADIUS_FULL)
            .backgroundColor(well())
        }
        if (this.action.length > 0) {
          Text(this.action)
            .fontSize(F_ACTION)
            .fontWeight(W_SEMIBOLD)
            .fontColor(accent())
            .padding({ left: 4, right: 4, top: 6, bottom: 6 })
            .onClick(() => this.onAction())
        }
      }
      .width('100%')

      Divider()
        .strokeWidth(1)
        .color(hairline())
        .margin({ top: HEAD_RULE_GAP })
    }
    .width('100%')
    .margin({ top: SECTION_GAP, bottom: HEAD_TO_CARD })
  }
}

/* ---------------- 分组沙卡 ---------------- */

/** 分组沙卡：无阴影、无描边、无渐变，只有比纸深一档的沙色。 */
@Component
export struct SandCard {
  @Prop onImage: boolean = false;
  /** 卡内是否自带 16pt 内边距。 */
  @Prop padded: boolean = true;
  @BuilderParam content: () => void = emptyBuilder;

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .padding(this.padded ? CARD_PAD : 0)
    .borderRadius(RADIUS_CARD)
    .backgroundColor(cardFill(this.onImage))
  }
}

/** 卡内细线：从文字列开始，不压图标。 */
@Component
export struct InsetHairline {
  build() {
    Divider()
      .strokeWidth(1)
      .color(hairline())
      .margin({ left: ICON_SLOT + 14 })
  }
}

/* ---------------- 列表行 ---------------- */

/** 列表行：28pt 图标槽 + 14pt 间距 + 标签 / 副标题 + 尾部计数 + 箭头。 */
@Component
export struct ListRow {
  icon: Resource | null = null;
  /** 图标着色；默认强调色。 */
  iconTint: ResourceColor = '';
  @Prop label: string = '';
  @Prop sub: string = '';
  @Prop trailing: string = '';
  /** 尾部数值用墨色 17pt semibold（默认是 tertiary 13.5pt 的计数）。 */
  @Prop strongTrailing: boolean = false;
  @Prop showChevron: boolean = true;
  @Prop compact: boolean = false;
  /** 尾部文字动作（如「手动签到」）；非空时替代箭头，热区 44pt。 */
  @Prop actionLabel: string = '';
  onTap: () => void = () => {};
  onAction: () => void = () => {};

  build() {
    Row({ space: 14 }) {
      if (this.icon !== null) {
        Image(this.icon)
          .width(ICON_SLOT)
          .height(ICON_SLOT)
          .fillColor(this.iconTint === '' ? accent() : this.iconTint)
          .flexShrink(0)
      }
      Column({ space: 2 }) {
        Text(this.label)
          .fontSize(F_ROW_LABEL)
          .fontColor(ink())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.sub.length > 0) {
          Text(this.sub)
            .fontSize(F_ROW_SUB)
            .fontColor(secondary())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.trailing.length > 0) {
        Text(this.trailing)
          .fontSize(this.strongTrailing ? F_ROW_LABEL : F_ROW_SUB)
          .fontWeight(this.strongTrailing ? W_SEMIBOLD : W_REGULAR)
          .fontColor(this.strongTrailing ? ink() : tertiary())
          .maxLines(1)
      }
      if (this.actionLabel.length > 0) {
        Text(this.actionLabel)
          .fontSize(F_ACTION)
          .fontWeight(W_SEMIBOLD)
          .fontColor(accent())
          .height(44)
          .padding({ left: 12, right: 12 })
          .textAlign(TextAlign.Center)
          .onClick(() => this.onAction())
      } else if (this.showChevron) {
        Text('›')
          .fontSize(13)
          .fontWeight(W_SEMIBOLD)
          .fontColor(tertiary())
      }
    }
    .width('100%')
    .height(this.compact ? ROW_HEIGHT_COMPACT : ROW_HEIGHT)
    .padding({ left: CARD_PAD, right: CARD_PAD })
    .onClick(() => this.onTap())
  }
}

/* ---------------- 选中勾 / 胶囊 / 按钮 ---------------- */

/** 勾选：未选为强调色 55% 描边圆，选中为强调色实心圆 + 白勾。 */
@Component
export struct CheckMark {
  @Prop checked: boolean = false;

  build() {
    Stack() {
      Circle()
        .width(23)
        .height(23)
        .fill(this.checked ? accent() : Color.Transparent)
        .stroke(accent())
        .strokeWidth(1.6)
        .strokeOpacity(this.checked ? 1 : 0.55)
      if (this.checked) {
        Text('✓')
          .fontSize(11)
          .fontWeight(W_BOLD)
          .fontColor(ON_ACCENT)
      }
    }
    .width(23)
    .height(23)
  }
}

/** 胶囊：选中 = 强调色实心 + 白字；未选 = 沙卡底 + 正文色。 */
@Component
export struct Chip {
  @Prop label: string = '';
  @Prop selected: boolean = false;
  onTap: () => void = () => {};

  build() {
    Text(this.label)
      .fontSize(F_OPTION_DESC)
      .fontWeight(this.selected ? W_SEMIBOLD : 400)
      .fontColor(this.selected ? ON_ACCENT : bodyText())
      .height(32)
      .padding({ left: 14, right: 14 })
      .borderRadius(RADIUS_FULL)
      .backgroundColor(this.selected ? accent() : card())
      .textAlign(TextAlign.Center)
      .onClick(() => this.onTap())
  }
}

/** 主操作：强调色胶囊按钮。 */
@Component
export struct PrimaryButton {
  @Prop label: string = '';
  /** 不可用时降透明度且不响应点击。 */
  @Prop active: boolean = true;
  onTap: () => void = () => {};

  build() {
    Text(this.label)
      .fontSize(F_ACTION)
      .fontWeight(W_SEMIBOLD)
      .fontColor(ON_ACCENT)
      .height(44)
      .padding({ left: 20, right: 20 })
      .borderRadius(RADIUS_FULL)
      .backgroundColor(accent())
      .opacity(this.active ? 1 : 0.4)
      .textAlign(TextAlign.Center)
      .onClick(() => {
        if (this.active) {
          this.onTap();
        }
      })
  }
}

/** 次操作：强调色文字动作。 */
@Component
export struct TextAction {
  @Prop label: string = '';
  onTap: () => void = () => {};

  build() {
    Text(this.label)
      .fontSize(F_ACTION)
      .fontWeight(W_SEMIBOLD)
      .fontColor(accent())
      .padding({ left: 4, right: 4, top: 8, bottom: 8 })
      .onClick(() => this.onTap())
  }
}

/** 表单区大写小标题（13pt，secondary）。 */
@Component
export struct FormCaption {
  @Prop text: string = '';

  build() {
    Text(this.text.toUpperCase())
      .fontSize(F_CAPTION)
      .fontColor(secondary())
      .letterSpacing(0.3)
      .width('100%')
      .margin({ left: CARD_PAD, bottom: 8 })
  }
}

/* ---------------- 导航 ---------------- */

/** 返回箭头按钮：左上角圆形热区。 */
@Component
export struct BackButton {
  onBack: () => void = () => {};
  tint: ResourceColor = '';

  build() {
    Text('←')
      .fontSize(24)
      .fontWeight(W_SEMIBOLD)
      .width(44)
      .height(44)
      .textAlign(TextAlign.Center)
      .fontColor(this.tint === '' ? accent() : this.tint)
      .onClick(() => this.onBack())
  }
}

/** 工具栏：返回箭头 + 大标题（无底色横幅，只有纸色）。 */
@Component
export struct PageToolbar {
  @Prop title: string = '';
  @Prop showBack: boolean = true;
  /** 保留旧签名：工具栏不再压图，onImage 不改变外观。 */
  @Prop onImage: boolean = false;
  onBack: () => void = () => {};

  build() {
    Row({ space: 4 }) {
      if (this.showBack) {
        BackButton({ onBack: this.onBack })
      }
      Text(this.title)
        .fontSize(F_LARGE_TITLE)
        .fontWeight(W_BOLD)
        .fontColor(ink())
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: this.showBack ? 8 : MARGIN, right: MARGIN, top: 8 + avoidTop(), bottom: 4 })
  }
}

/** 页内大标题（首页 / 更多页）。 */
@Component
export struct PageHeading {
  @Prop title: string = '';
  @Prop trailing: string = '';
  @Prop onImage: boolean = false;
  @Prop widthPct: string = '100%';

  build() {
    Row({ space: 8 }) {
      Text(this.title)
        .fontSize(F_LARGE_TITLE)
        .fontWeight(W_BOLD)
        .fontColor(ink())
        .layoutWeight(1)
      if (this.trailing.length > 0) {
        Text(this.trailing)
          .fontSize(F_ROW_SUB)
          .fontColor(secondary())
      }
    }
    .width(this.widthPct)
    .padding({ top: 8 + avoidTop(), bottom: 4 })
  }
}
