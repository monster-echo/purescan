/**
 * HDS 列表行（设计文档 5.2 · 5）：
 * 标准行高 52vp、0.5px 缩进分割线（无图标缩进 16vp，带缩略图标缩进 52vp）、
 * 右侧标准 › 箭头、等宽数值或 Toggle。
 *
 * chevron 必须用 16×16 SVG + fillColor（SymbolGlyph 的 chevron 实测占位只有 7.5×14vp，
 * 达不到华为评审「图标 ≥8vp」硬指标）。
 */
@ComponentV2
export struct HdsRow {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param valueText: string = '';
  @Param valueMuted: boolean = true;
  @Param danger: boolean = false;
  @Param showChevron: boolean = false;
  @Param showDivider: boolean = true;
  @Param icon: Resource = $r('app.media.ic_cat_other');
  @Param showIcon: boolean = false;
  @Param iconTint: ResourceColor = $r('app.color.text_secondary');
  @Param symbol: Resource = $r('sys.symbol.circle');
  @Param showSymbol: boolean = false;
  @Param onTap: () => void = () => {};

  @Builder
  lead() {
    if (this.showIcon) {
      Column() {
        Image(this.icon)
          .width(18)
          .height(18)
          .fillColor(this.iconTint)
      }
      .width(28)
      .height(30)
      .borderRadius(8)
      .backgroundColor($r('app.color.fill_subtle'))
      .justifyContent(FlexAlign.Center)
    } else if (this.showSymbol) {
      Column() {
        SymbolGlyph(this.symbol)
          .fontSize(18)
          .fontColor([this.iconTint])
      }
      .width(28)
      .height(30)
      .borderRadius(8)
      .backgroundColor($r('app.color.fill_subtle'))
      .justifyContent(FlexAlign.Center)
    }
  }

  build() {
    Column() {
      Row({ space: 12 }) {
        this.lead()

        Column({ space: 2 }) {
          Text(this.title)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.danger ? $r('app.color.semantic_danger') : $r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          if (this.subtitle.length > 0) {
            Text(this.subtitle)
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.valueText.length > 0) {
          Text(this.valueText)
            .fontSize(this.valueMuted ? 13 : 14)
            .fontWeight(this.valueMuted ? FontWeight.Normal : FontWeight.Medium)
            .fontColor(this.valueMuted ? $r('app.color.text_secondary') : $r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }

        if (this.showChevron) {
          Image($r('app.media.ic_chevron_right'))
            .width(16)
            .height(16)
            .fillColor($r('app.color.text_muted'))
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      if (this.showDivider) {
        Divider()
          .color($r('app.color.divider'))
          .margin({ left: this.showIcon || this.showSymbol ? 52 : 16 })
      }
    }
    .width('100%')
    .onClick(() => this.onTap())
  }
}
