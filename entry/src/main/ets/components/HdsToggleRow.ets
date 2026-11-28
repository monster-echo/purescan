/**
 * HDS 开关行：左侧标题/说明，右侧 44×24 标准胶囊 Toggle（设计与原生一致）。
 */
@ComponentV2
export struct HdsToggleRow {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param checked: boolean = false;
  @Param showDivider: boolean = true;
  @Param onToggle: (checked: boolean) => void = () => {};

  build() {
    Column() {
      Row({ space: 12 }) {
        Column({ space: 2 }) {
          Text(this.title)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.subtitle.length > 0) {
            Text(this.subtitle)
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Toggle({ type: ToggleType.Switch, isOn: this.checked })
          .selectedColor($r('app.color.brand_primary'))
          .switchPointColor(Color.White)
          .width(44)
          .height(24)
          .onChange((isOn: boolean) => this.onToggle(isOn))
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 12 })
      .alignItems(VerticalAlign.Center)

      if (this.showDivider) {
        Divider()
          .color($r('app.color.divider'))
          .margin({ left: 16 })
      }
    }
    .width('100%')
  }
}
