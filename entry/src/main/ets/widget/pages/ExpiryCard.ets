const expiryStorage = new LocalStorage();

/**
 * 4×4「净扫 · 到期提醒」卡片。
 *
 * 展示最近两份即将到期的合同/证件与剩余天数；数据来自主进程的提醒快照。
 * 点任意行进入文档库继续处理。
 */
@Entry(expiryStorage)
@Component
struct ExpiryCard {
  @LocalStorageProp('hasData') hasData: boolean = false;
  @LocalStorageProp('expiryTitle') expiryTitle: string = '暂无到期提醒';
  @LocalStorageProp('expiryDays') expiryDays: number = -1;
  @LocalStorageProp('expiryText') expiryText: string = '';
  @LocalStorageProp('secondTitle') secondTitle: string = '';
  @LocalStorageProp('secondDays') secondDays: number = -1;
  @LocalStorageProp('secondText') secondText: string = '';

  @Builder
  expiryRow(title: string, days: number, daysText: string, showDivider: boolean) {
    Column() {
      Row({ space: 8 }) {
        Row()
          .width(6)
          .height(6)
          .borderRadius(3)
          .backgroundColor(days >= 0 && days <= 30 ? '#D97706' : '#A1A1AA')
        Text(title)
          .fontSize(13)
          .fontColor('#18181B')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(daysText)
          .fontSize(12)
          .fontColor('#71717A')
      }
      .width('100%')
      .height(36)

      if (showDivider) {
        Divider()
          .color('#F0F0F2')
          .margin({ left: 14 })
      }
    }
    .width('100%')
  }

  build() {
    Column() {
      Row() {
        Text('即将到期')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#09090B')
        Blank()
        Text(this.expiryDays >= 0 ? '本地提醒 · 不联网' : '无提醒')
          .fontSize(10)
          .fontColor('#A1A1AA')
      }
      .width('100%')
      .padding({ bottom: 8 })

      Divider().color('#F0F0F2')

      if (this.expiryDays >= 0) {
        this.expiryRow(this.expiryTitle, this.expiryDays, this.expiryText, this.secondDays >= 0)
        if (this.secondDays >= 0) {
          this.expiryRow(this.secondTitle, this.secondDays, this.secondText, false)
        }
      } else {
        Column({ space: 4 }) {
          Text('暂无即将到期的合同或证件')
            .fontSize(12)
            .fontColor('#71717A')
          Text('扫描合同/证件后自动抽取到期日')
            .fontSize(10)
            .fontColor('#A1A1AA')
        }
        .width('100%')
        .padding({ top: 18, bottom: 18 })
        .alignItems(HorizontalAlign.Start)
      }

      Blank()

      Button('打开文档库')
        .width('100%')
        .height(34)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor('#18181B')
        .backgroundColor('#F4F4F5')
        .borderRadius(17)
        .onClick(() => {
          postCardAction(this, {
            action: 'router',
            abilityName: 'EntryAbility',
            params: { menuCode: 'library' }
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
