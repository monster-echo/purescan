/**
 * 空状态：图标 + 说明 + 一个克制的文本/胶囊动作。
 * 用于文档库清空、报销单无发票、搜索无结果等。
 */
@ComponentV2
export struct EmptyState {
  @Param icon: Resource = $r('app.media.ic_empty_scan');
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param actionText: string = '';
  @Param onAction: () => void = () => {};

  build() {
    Column({ space: 12 }) {
      Column() {
        Image(this.icon)
          .width(34)
          .height(34)
          .fillColor($r('app.color.text_muted'))
      }
      .width(64)
      .height(64)
      .borderRadius(20)
      .backgroundColor($r('app.color.fill_subtle'))
      .justifyContent(FlexAlign.Center)

      Text(this.title)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
        .textAlign(TextAlign.Center)

      if (this.subtitle.length > 0) {
        Text(this.subtitle)
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
          .textAlign(TextAlign.Center)
          .maxLines(3)
      }

      if (this.actionText.length > 0) {
        Button(this.actionText)
          .height(34)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.ctrl_fill'))
          .borderRadius(17)
          .padding({ left: 18, right: 18 })
          .onClick(() => this.onAction())
      }
    }
    .width('100%')
    .padding({ left: 24, right: 24, top: 40, bottom: 40 })
    .margin({ left: 16, right: 16, top: 16 })
    .borderRadius(16)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 0.5, color: $r('app.color.divider') })
    .alignItems(HorizontalAlign.Center)
  }
}
