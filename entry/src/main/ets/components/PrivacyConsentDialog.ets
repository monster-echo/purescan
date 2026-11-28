import { PRIVACY_POINTS } from '../common/Constants';

/**
 * 首启隐私合规弹窗（设计文档 5.4 · 3）：
 * 24px 圆角居中模态，标题居中，正文说明 100% 端侧处理与最小权限，
 * 内嵌可点击的《用户协议》《隐私政策》，底部双按钮由 0.5px 十字细线分隔。
 *
 * 合规要点：不同意必须能退出；同意按钮不得默认勾选、不得与协议阅读捆绑成同一按钮。
 */
@ComponentV2
export struct PrivacyConsentDialog {
  @Param onAgree: () => void = () => {};
  @Param onDecline: () => void = () => {};
  @Param onOpenTerms: () => void = () => {};
  @Param onOpenPrivacy: () => void = () => {};

  @Builder
  actionButton(text: string, primary: boolean, onTap: () => void) {
    Text(text)
      .layoutWeight(1)
      .height(48)
      .fontSize(15)
      .fontWeight(primary ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(primary ? $r('app.color.brand_primary') : $r('app.color.text_secondary'))
      .textAlign(TextAlign.Center)
      .onClick(() => onTap())
  }

  build() {
    Stack() {
      // 遮罩
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.scrim_backdrop'))
        .backdropBlur(8)

      Column() {
        Column({ space: 10 }) {
          Text('温馨提示')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
            .textAlign(TextAlign.Center)

          Text('欢迎使用净扫。本应用采用 100% 端侧离线处理机制：扫描件、OCR 文本与抽取字段只存放于本机沙箱，不上传任何服务器。')
            .fontSize(13)
            .lineHeight(20)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')

          Column({ space: 6 }) {
            ForEach(PRIVACY_POINTS, (point: string) => {
              Row({ space: 6 }) {
                Text('·')
                  .fontSize(13)
                  .fontColor($r('app.color.text_muted'))
                Text(point)
                  .fontSize(12)
                  .lineHeight(18)
                  .fontColor($r('app.color.text_secondary'))
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
            }, (point: string) => point)
          }
          .width('100%')
          .padding(12)
          .borderRadius(12)
          .backgroundColor($r('app.color.fill_subtle'))

          Text() {
            Span('阅读并同意 ')
            Span('《用户协议》')
              .fontColor($r('app.color.brand_primary'))
              .onClick(() => this.onOpenTerms())
            Span(' 与 ')
            Span('《隐私政策》')
              .fontColor($r('app.color.brand_primary'))
              .onClick(() => this.onOpenPrivacy())
            Span(' 后继续使用。')
          }
          .fontSize(12)
          .lineHeight(18)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 22, bottom: 16 })

        // 0.5px 十字细线分隔的双按钮
        Column() {
          Divider()
            .color($r('app.color.divider'))
          Row() {
            this.actionButton('不同意并退出', false, () => this.onDecline())
            Divider()
              .vertical(true)
              .height(26)
              .color($r('app.color.divider'))
            this.actionButton('同意并继续', true, () => this.onAgree())
          }
          .width('100%')
          .height(48)
        }
        .width('100%')
      }
      .width('88%')
      .constraintSize({ maxWidth: 420 })
      .borderRadius(24)
      .backgroundColor($r('app.color.bg_elevated'))
      .border({ width: 0.5, color: $r('app.color.border_hairline') })
      .clip(true)
      .shadow({ radius: 24, color: 'rgba(0, 0, 0, 0.18)', offsetX: 0, offsetY: 8 })
    }
    .width('100%')
    .height('100%')
  }
}
