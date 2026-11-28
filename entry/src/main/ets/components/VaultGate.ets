/**
 * 保险箱原地生物解锁门（设计文档 5.3 · 1）：
 * 不跳新页面、不使用金色渐变；点击后圆环描边闭合 900ms，核验通过由父层直接展开加密证件列表。
 */
@ComponentV2
export struct VaultGate {
  @Param unlocking: boolean = false;
  @Param message: string = '';
  @Param onUnlock: () => void = () => {};

  @Local ringValue: number = 0;

  private startAnimation(): void {
    this.ringValue = 0;
    this.getUIContext().animateTo({ duration: 900, curve: Curve.Friction }, () => {
      this.ringValue = 100;
    });
    this.onUnlock();
  }

  build() {
    Column({ space: 16 }) {
      Stack() {
        Progress({ value: this.ringValue, total: 100, type: ProgressType.Ring })
          .width(64)
          .height(64)
          .color($r('app.color.brand_primary'))
          .backgroundColor($r('app.color.divider'))
          .style({ strokeWidth: 3 })

        SymbolGlyph($r('sys.symbol.lock_fill'))
          .fontSize(22)
          .fontColor([$r('app.color.text_primary')])
      }
      .width(64)
      .height(64)

      Column({ space: 4 }) {
        Text(this.unlocking ? '生物核验中' : '保险箱已锁定')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text(this.message.length > 0
          ? this.message
          : '证件与合同由 HUKS 硬件密钥加密，通过人脸/指纹解锁后可查看')
          .fontSize(12)
          .fontColor(this.message.length > 0
            ? $r('app.color.semantic_danger') : $r('app.color.text_secondary'))
          .textAlign(TextAlign.Center)
          .maxLines(3)
      }
      .alignItems(HorizontalAlign.Center)

      Button(this.unlocking ? '核验中…' : '面容 / 指纹解锁')
        .height(36)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor($r('app.color.brand_primary'))
        .borderRadius(18)
        .padding({ left: 20, right: 20 })
        .enabled(!this.unlocking)
        .onClick(() => {
          if (this.unlocking) return;
          this.startAnimation();
        })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 36, bottom: 36 })
    .margin({ left: 16, right: 16, top: 20 })
    .borderRadius(16)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 0.5, color: $r('app.color.divider') })
    .alignItems(HorizontalAlign.Center)
  }
}
