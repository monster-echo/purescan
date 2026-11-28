import { ExtractedField } from '../logic/Model';

/**
 * 结构化字段行：label 灰字 + value 主墨色；低置信度字段前置 6px 琥珀点。
 * 点击由父组件打开校对弹窗。
 */
@ComponentV2
export struct PaperFieldRow {
  @Param field: ExtractedField = { key: '', label: '', value: '', confidence: 1, edited: false };
  @Param showDivider: boolean = true;
  @Param lowConfidence: boolean = false;
  @Param editable: boolean = true;
  @Param onTap: () => void = () => {};

  build() {
    Column() {
      Row({ space: 8 }) {
        Text(this.field.label)
          .fontSize(13)
          .fontColor($r('app.color.text_secondary'))
          .width(86)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.lowConfidence) {
          Row()
            .width(6)
            .height(6)
            .borderRadius(3)
            .backgroundColor($r('app.color.dot_warn'))
        }

        Text(this.field.value.length > 0 ? this.field.value : '待补充')
          .fontSize(13.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.field.value.length > 0
            ? $r('app.color.text_primary') : $r('app.color.text_muted'))
          .layoutWeight(1)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.editable) {
          Image($r('app.media.ic_chevron_right'))
            .width(16)
            .height(16)
            .fillColor($r('app.color.text_muted'))
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 46 })
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      if (this.showDivider) {
        Divider()
          .color($r('app.color.divider'))
          .margin({ left: 16 })
      }
    }
    .width('100%')
    .onClick(() => {
      if (this.editable) this.onTap();
    })
  }
}
