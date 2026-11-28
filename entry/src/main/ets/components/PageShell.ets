import { BreakpointType } from '../common/Constants';
import { Layout } from '../common/Layout';

/**
 * 独立页面（路由器页面 / 弹层内容）的通用窗体：
 * 只做「内容宽度上限 + 居中」，手机端与全宽一致，平板/PC 上不无限拉宽。
 */
@ComponentV2
export struct PageShell {
  @Param breakpoint: BreakpointType = 'sm';
  /** >0 时使用指定上限，否则按断点取 readingMax。 */
  @Param maxWidth: number = 0;
  @BuilderParam content: () => void = this.emptyContent;

  @Builder
  emptyContent() {
  }

  build() {
    Row() {
      Column() {
        this.content()
      }
      .width('100%')
      .height('100%')
      .constraintSize({
        maxWidth: this.maxWidth > 0 ? this.maxWidth : Layout.readingMax(this.breakpoint)
      })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor($r('app.color.bg_primary'))
  }
}
