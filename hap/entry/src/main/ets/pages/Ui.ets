// 共享 UI 样式助手：对齐 Android Material 3 主题（圆角卡片、工具栏、返回箭头）。
// 只放样式与纯展示组件，不含任何业务逻辑。
import { SettingsStore } from '../store/SettingsStore';

/** 卡片圆角（等效 Android M3 CornerLarge 16dp）。 */
export const CARD_RADIUS: number = 16;
/** 卡片内边距。 */
export const CARD_PADDING: number = 16;
/** 页面水平边距。 */
export const PAGE_PADDING: number = 16;
/** 页面大标题字号（TextAppearance.Material3.TitleLarge 等效）。 */
export const TITLE_SIZE: number = 22;
/** 卡片标题字号（TextAppearance.Material3.TitleMedium 等效）。 */
export const CARD_TITLE_SIZE: number = 16;
/** 压在背景图上的文字底衬（黑色 55%，保证白字对比度 ≥ 4.5:1）。 */
export const ON_IMAGE_SCRIM: string = '#8C000000';
/** 压在背景图上的工具栏底色（黑色 35%，整条工具栏更轻）。 */
export const ON_IMAGE_BAR: string = '#59000000';

/** 读取当前主题强调色（AppStorage theme_accent，未设置或 AUTO 回落 Blue）。 */
export function themeAccent(): string {
  const v: number = AppStorage.get<number>('theme_accent') ?? SettingsStore.ACCENT_AUTO;
  return SettingsStore.accentColor(v);
}

/** 把强调色转成带透明度的底色：'#RRGGBB' + alphaHex（如 '33'），明暗模式都可见。 */
export function withAlpha(color: string, alphaHex: string): string {
  const hex: string = color.startsWith('#') ? color.substring(1) : color;
  return '#' + alphaHex + hex;
}

/** 状态栏高度（沉浸式下顶部避让，EntryAbility 发布）。 */
export function avoidTop(): number {
  return AppStorage.get<number>('avoid_top') ?? 0;
}

/** 导航条高度（沉浸式下底部避让，EntryAbility 发布）。 */
export function avoidBottom(): number {
  return AppStorage.get<number>('avoid_bottom') ?? 0;
}

/** 返回箭头按钮：左上角圆形热区（等效 MaterialToolbar navigationIcon ic_back）。 */
@Component
export struct BackButton {
  onBack: () => void = () => {};
  /** 箭头颜色，空串表示跟随系统明暗。 */
  tint: string = '';

  build() {
    Text('←')
      .fontSize(24)
      .fontWeight(FontWeight.Medium)
      .width(40)
      .height(40)
      .textAlign(TextAlign.Center)
      .fontColor(this.tint.length > 0 ? this.tint : undefined)
      .onClick(() => this.onBack())
  }
}

/** 工具栏行：返回箭头 + 大标题（等效 MaterialToolbar TitleLarge）。 */
@Component
export struct PageToolbar {
  title: string = '';
  showBack: boolean = true;
  /** true 表示工具栏压在背景图上，标题与箭头转白并加深色底衬。 */
  onImage: boolean = false;
  onBack: () => void = () => {};

  build() {
    Row({ space: 8 }) {
      if (this.showBack) {
        BackButton({ onBack: this.onBack, tint: this.onImage ? '#FFFFFF' : '' })
      }
      Text(this.title)
        .fontSize(TITLE_SIZE)
        .fontWeight(FontWeight.Bold)
        .layoutWeight(1)
        .fontColor(this.onImage ? Color.White : undefined)
    }
    .width('100%')
    .padding({ left: 4, right: PAGE_PADDING, top: 8 + avoidTop(), bottom: 8 })
    .backgroundColor(this.onImage ? ON_IMAGE_BAR : Color.Transparent)
  }
}

/**
 * 页内标题行：大标题 + 可选右侧说明。
 * 压在背景图上时自动加深色底衬并转白，无背景图时透明并跟随系统明暗。
 */
@Component
export struct PageHeading {
  title: string = '';
  trailing: string = '';
  onImage: boolean = false;
  widthPct: string = '100%';

  build() {
    Row({ space: 8 }) {
      Text(this.title)
        .fontSize(TITLE_SIZE)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.onImage ? Color.White : undefined)
        .layoutWeight(1)
      if (this.trailing.length > 0) {
        Text(this.trailing)
          .fontSize(13)
          .opacity(0.8)
          .fontColor(this.onImage ? Color.White : undefined)
      }
    }
    .width(this.widthPct)
    .padding({ left: 14, right: 14, top: 8, bottom: 8 })
    .borderRadius(14)
    .backgroundColor(this.onImage ? ON_IMAGE_SCRIM : Color.Transparent)
  }
}
