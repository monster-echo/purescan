const quickScanStorage = new LocalStorage();

/**
 * 2×2「净扫 · 快捷扫描」卡片。
 *
 * 全卡只有一个动作：点「扫描」直接进端侧文档扫描（menuCode=scan）。
 * 数据只读 formBindingData 注入的文档数，卡片自身不取数。
 */
@Entry(quickScanStorage)
@Component
struct QuickScanCard {
  @LocalStorageProp('hasData') hasData: boolean = false;
  @LocalStorageProp('docCount') docCount: number = 0;
  @LocalStorageProp('invoiceCount') invoiceCount: number = 0;

  @Builder
  lockBadge() {
    Row({ space: 3 }) {
      Text('端侧')
        .fontSize(9)
        .fontColor('#71717A')
        .fontWeight(FontWeight.Medium)
      Text('·')
        .fontSize(9)
        .fontColor('#A1A1AA')
      Text('不联网')
        .fontSize(9)
        .fontColor('#71717A')
    }
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Image($r('app.media.ic_brand_purescan'))
          .width(24)
          .height(24)
          .borderRadius(7)
        Text('净扫')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#09090B')
        Blank()
        this.lockBadge()
      }
      .width('100%')

      Blank()

      Column({ space: 3 }) {
        Text(this.hasData ? `已归档 ${this.docCount} 份` : '还没有扫描记录')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor('#18181B')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.hasData ? `发票 ${this.invoiceCount} 张 · 本地存储` : '点下方按钮开始第一次扫描')
          .fontSize(10)
          .fontColor('#71717A')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Blank()

      Button('扫描')
        .width('100%')
        .height(38)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FFFFFF')
        .backgroundColor('#0A59F7')
        .borderRadius(10)
        .onClick(() => {
          postCardAction(this, {
            action: 'router',
            abilityName: 'EntryAbility',
            params: { menuCode: 'scan' }
          });
        })
    }
    .width('100%')
    .height('100%')
    .padding(16)
    .backgroundColor('#FFFFFF')
    .borderRadius(20)
    .clip(true)
  }
}
