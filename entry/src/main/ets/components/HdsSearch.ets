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
    Column() {
      Search({ value: this.text, placeholder: this.placeholder })
        .width('100%')
        .height(40)
        .borderRadius(20)
        .backgroundColor($r('app.color.ctrl_fill'))
        .placeholderFont({ size: 14 })
        .textFont({ size: 14 })
        .fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_muted'))
        .onChange((value: string) => this.onTextChange(value))
        .onSubmit(() => this.onSubmit())
        .onFocus(() => this.onInputFocus())
    }
    .width('100%')
  }

}
