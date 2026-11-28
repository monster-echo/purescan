/**
 * 进度圆环（报销包导出 / 扫描处理）：
 * 76px 圆环 + 中心百分比，配合三步呼吸圆点表达「PDF 拼版 · CSV 汇总 · 防重校验」。
 */
@ComponentV2
export struct ProgressRing {
  @Param percent: number = 0;
  @Param diameter: number = 76;
  @Param showText: boolean = true;
  @Param label: string = '';

  build() {
    Column({ space: 8 }) {
      Stack() {
        Progress({ value: this.percent, total: 100, type: ProgressType.Ring })
          .width(this.diameter)
          .height(this.diameter)
          .color($r('app.color.brand_primary'))
          .backgroundColor($r('app.color.divider'))
          .style({ strokeWidth: 4 })

        if (this.showText) {
          Text(`${Math.round(this.percent)}%`)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
        }
      }
      .width(this.diameter)
      .height(this.diameter)

      if (this.label.length > 0) {
        Text(this.label)
          .fontSize(11)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .alignItems(HorizontalAlign.Center)
  }
}
