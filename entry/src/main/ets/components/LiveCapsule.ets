/**
 * 实况窗胶囊（应用内表达）。
 *
 * 设计文档 5.5 的实况窗在系统状态栏/通知中心呈现；V1.0 先在应用内以同构胶囊表达
 * 「导出进度 / 归档完成 / 端侧就绪」，行为（点按跳报销单）与系统实况窗保持一致，
 * 后续接入 Live View Kit 时只需替换外层的宿主位置。
 */
@ComponentV2
export struct LiveCapsule {
  @Param text: string = '端侧就绪';
  @Param percent: number = 100;
  @Param visible: boolean = true;
  @Param tone: string = 'idle';
  @Param onTap: () => void = () => {};

  build() {
    if (this.visible) {
      Row({ space: 6 }) {
        Stack() {
          Progress({ value: Math.min(100, Math.max(0, this.percent)), total: 100, type: ProgressType.Ring })
            .width(13)
            .height(13)
            .color($r('app.color.live_capsule_ring'))
            .backgroundColor('rgba(255,255,255,0.22)')
            .style({ strokeWidth: 2 })
          if (this.tone === 'done') {
            Text('✓')
              .fontSize(7)
              .fontColor($r('app.color.live_capsule_text'))
          }
        }
        .width(13)
        .height(13)

        Text(this.text)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.live_capsule_text'))
          .maxLines(1)
      }
      .height(24)
      .padding({ left: 10, right: 10 })
      .borderRadius(12)
      .backgroundColor($r('app.color.live_capsule_bg'))
      .border({ width: 0.5, color: $r('app.color.border_hairline') })
      .onClick(() => this.onTap())
    }
  }
}
