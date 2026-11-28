/**
 * HDS 搜索框（设计文档 5.2 · 2）：36px 高、18px 圆角、浅灰胶囊底 + 放大镜 + 精炼占位符。
 */
@ComponentV2
export struct HdsSearch {
  @Param placeholder: string = '搜索票据、税号、全文';
  @Param text: string = '';
  @Param onTextChange: (value: string) => void = () => {};
  /** 回车 / 搜索动作（部分页面需要跳搜索页）。 */
  @Param onSubmit: () => void = () => {};
  @Param onInputFocus: () => void = () => {};

  build() {
    Row({ space: 8 }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(15)
        .fontColor([$r('app.color.text_muted')])

      TextInput({ text: this.text, placeholder: this.placeholder })
        .layoutWeight(1)
        .height(36)
        .padding(0)
        .backgroundColor(Color.Transparent)
        .fontSize(14)
        .fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_muted'))
        .placeholderFont({ size: 14 })
        .caretColor($r('app.color.brand_primary'))
        .maxLines(1)
        .onChange((value: string) => this.onTextChange(value))
        .onSubmit(() => this.onSubmit())
        .onFocus(() => this.onInputFocus())

      if (this.text.length > 0) {
        Column() {
          SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
            .fontSize(16)
            .fontColor([$r('app.color.text_muted')])
        }
        .width(22)
        .height(22)
        .justifyContent(FlexAlign.Center)
        .onClick(() => this.onTextChange(''))
      }
    }
    .width('100%')
    .height(36)
    .padding({ left: 12, right: 10 })
    .borderRadius(18)
    .backgroundColor($r('app.color.ctrl_fill'))
  }
}
