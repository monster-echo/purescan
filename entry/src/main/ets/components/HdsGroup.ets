/**
 * HDS 圆角分组列表容器（设计文档 5.2 · 5）：
 * 16px 圆角、左右 16vp 安全边距（由父容器控制）、0.5px 描边、内容裁剪。
 */
@ComponentV2
export struct HdsGroup {
  @Param marginHorizontal: number = 0;
  @BuilderParam content: () => void = this.emptyContent;

  @Builder
  emptyContent() {
  }

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .margin({ left: this.marginHorizontal, right: this.marginHorizontal })
    .borderRadius(16)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 0.5, color: $r('app.color.divider') })
    .clip(true)
  }
}
