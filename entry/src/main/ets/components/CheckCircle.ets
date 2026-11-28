/**
 * HarmonyOS 圆形勾选框（20×20）。
 * 未选中：1.5px 描边圆；选中：品牌蓝底 + 白色对勾。
 */
@ComponentV2
export struct CheckCircle {
  @Param checked: boolean = false;
  @Param boxSize: number = 20;
  @Param onTap: () => void = () => {};

  build() {
    Stack() {
      if (this.checked) {
        Text('✓')
          .fontSize(this.boxSize * 0.62)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
      }
    }
    .width(this.boxSize)
    .height(this.boxSize)
    .borderRadius(this.boxSize / 2)
    .backgroundColor(this.checked ? $r('app.color.brand_primary') : Color.Transparent)
    .border({
      width: this.checked ? 0 : 1.5,
      color: this.checked ? $r('app.color.brand_primary') : $r('app.color.text_muted')
    })
    .onClick(() => this.onTap())
  }
}
