import { ProgressRing } from './ProgressRing';

/**
 * 首屏加载态：商店图标 + 品牌名 + 一行端侧承诺，冷启动 ≤1s 时一闪而过。
 */
@ComponentV2
export struct BrandLoading {
  @Param text: string = '端侧就绪中';

  build() {
    Column({ space: 14 }) {
      Image($r('app.media.ic_brand_purescan'))
        .width(64)
        .height(64)
        .borderRadius(16)

      Text('净扫')
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))

      Row({ space: 8 }) {
        ProgressRing({ percent: 100, diameter: 18, showText: false })
        Text(this.text)
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
      }
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.bg_primary'))
  }
}
