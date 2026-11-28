/**
 * HDS 导航标题栏（设计文档 5.2 · 1）：
 *  左对齐 26px SemiBold 大标题 + 14px 端侧锁标识；
 *  右侧最多 1–2 枚 36×36 圆形浅灰底纯线条图标按钮。
 *
 * 全局唯一扫描入口放在文档库标题右侧（相机圆钮），这里只做「位置」不做业务。
 */
@ComponentV2
export struct NavHeader {
  @Param title: string = '';
  @Param showLock: boolean = false;
  /** 端侧锁脉冲：归档成功后轻轻放大一下。 */
  @Param lockPulse: boolean = false;
  @Param onLockClick: () => void = () => {};
  /** 是否显示相机主入口（仅文档库）。 */
  @Param showScan: boolean = false;
  @Param onScanClick: () => void = () => {};
  /** 次入口（工具）：默认不显示。 */
  @Param showTools: boolean = false;
  @Param onToolsClick: () => void = () => {};

  @Builder
  circleButton(isPrimary: boolean, icon: Resource, onTap: () => void) {
    Column() {
      Image(icon)
        .width(20)
        .height(20)
        .fillColor(isPrimary ? $r('app.color.brand_primary') : $r('app.color.text_primary'))
    }
    .width(36)
    .height(36)
    .borderRadius(18)
    .backgroundColor($r('app.color.ctrl_fill'))
    .justifyContent(FlexAlign.Center)
    .onClick(() => onTap())
  }

  build() {
    Row() {
      Row({ space: 7 }) {
        Text(this.title)
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.showLock) {
          Column() {
            SymbolGlyph($r('sys.symbol.lock'))
              .fontSize(14)
              .fontColor([$r('app.color.text_secondary')])
          }
          .width(24)
          .height(24)
          .borderRadius(12)
          .justifyContent(FlexAlign.Center)
          .scale({ x: this.lockPulse ? 1.18 : 1, y: this.lockPulse ? 1.18 : 1 })
          .animation({ duration: 220, curve: Curve.Friction })
          .onClick(() => this.onLockClick())
        }
      }
      .layoutWeight(1)

      Row({ space: 8 }) {
        if (this.showTools) {
          this.circleButton(false, $r('app.media.ic_tool_merge'), () => this.onToolsClick())
        }
        if (this.showScan) {
          this.circleButton(true, $r('app.media.ic_camera_scan'), () => this.onScanClick())
        }
      }
    }
    .width('100%')
    .height(56)
    .padding({ left: 16, right: 16, top: 6 })
    .alignItems(VerticalAlign.Center)
  }
}
