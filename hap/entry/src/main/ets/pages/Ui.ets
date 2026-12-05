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

/** 读取当前主题强调色（AppStorage theme_accent，未设置或 AUTO 回落 Blue）。 */
export function themeAccent(): string {
  const v: number = AppStorage.get<number>('theme_accent') ?? SettingsStore.ACCENT_AUTO;
  return SettingsStore.accentColor(v);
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

  build() {
    Text('←')
      .fontSize(24)
      .fontWeight(FontWeight.Medium)
      .width(40)
      .height(40)
      .textAlign(TextAlign.Center)
      .onClick(() => this.onBack())
  }
}

/** 工具栏行：返回箭头 + 大标题（等效 MaterialToolbar TitleLarge）。 */
@Component
export struct PageToolbar {
  title: string = '';
  showBack: boolean = true;
  onBack: () => void = () => {};

  build() {
    Row({ space: 8 }) {
      if (this.showBack) {
        BackButton({ onBack: this.onBack })
      }
      Text(this.title)
        .fontSize(TITLE_SIZE)
        .fontWeight(FontWeight.Bold)
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 4, right: PAGE_PADDING, top: 8 + avoidTop(), bottom: 8 })
  }
}
