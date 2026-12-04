@Entry
@Component
struct Index {
  @State message: string = '旅行者便签 · 鸿蒙版';

  build() {
    Column({ space: 16 }) {
      Text(this.message)
        .fontSize(28)
        .fontWeight(FontWeight.Bold)
      Text('移植阶段一：骨架（祈愿分析 / 签到核心陆续接入）')
        .fontSize(14)
        .opacity(0.6)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
  }
}
