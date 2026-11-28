/**
 * HDS 分组小标题（设计文档 5.2 · 4）：13px 次级灰字，与卡片左边缘对齐，
 * 右侧最多保留 1 个纯文本小动作（全选 / 清空 / 锁定）。
 */
@ComponentV2
export struct SubHeader {
  @Param title: string = '';
  @Param actionText: string = '';
  @Param actionDanger: boolean = false;
  @Param onAction: () => void = () => {};
  /** 右侧纯文本（无动作），例如「7 份」。 */
  @Param valueText: string = '';

  build() {
    Row() {
      Text(this.title)
        .fontSize(13)
        .fontColor($r('app.color.text_secondary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      Blank()

      if (this.actionText.length > 0) {
        Text(this.actionText)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.actionDanger
            ? $r('app.color.semantic_danger') : $r('app.color.brand_primary'))
          .padding({ left: 10, top: 4, bottom: 4 })
          .onClick(() => this.onAction())
      } else if (this.valueText.length > 0) {
        Text(this.valueText)
          .fontSize(13)
          .fontColor($r('app.color.text_muted'))
      }
    }
    .width('100%')
    .height(32)
    .padding({ left: 4, right: 4 })
  }
}
