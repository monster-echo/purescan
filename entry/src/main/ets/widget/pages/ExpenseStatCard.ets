const expenseStatStorage = new LocalStorage();

/**
 * 2×4「净扫 · 待报销」统计卡。
 *
 * 金额与报销单页面勾选状态实时同步（主进程每次勾选都会刷新卡片）。
 * 点「报销单」进报销 Tab。
 */
@Entry(expenseStatStorage)
@Component
struct ExpenseStatCard {
  @LocalStorageProp('hasData') hasData: boolean = false;
  @LocalStorageProp('expenseCount') expenseCount: number = 0;
  @LocalStorageProp('expenseTotalText') expenseTotalText: string = '0.00';

  build() {
    Row({ space: 12 }) {
      Column({ space: 4 }) {
        Row({ space: 5 }) {
          Text('待报销')
            .fontSize(12)
            .fontColor('#71717A')
          Text(`${this.expenseCount} 张`)
            .fontSize(12)
            .fontColor('#0A59F7')
            .fontWeight(FontWeight.Medium)
        }
        .width('100%')

        Text(`¥ ${this.expenseTotalText}`)
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor('#09090B')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text(this.hasData ? '已勾选 · 一键出 PDF + CSV' : '归档发票后自动汇总')
          .fontSize(10)
          .fontColor('#A1A1AA')
          .maxLines(1)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Column() {
        Button('报销单')
          .height(34)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor('#0A59F7')
          .backgroundColor('#140A59F7')
          .borderRadius(17)
          .onClick(() => {
            postCardAction(this, {
              action: 'router',
              abilityName: 'EntryAbility',
              params: { menuCode: 'expense' }
            });
          })
      }
      .justifyContent(FlexAlign.Center)
    }
    .width('100%')
    .height('100%')
    .padding(18)
    .backgroundColor('#FFFFFF')
    .borderRadius(20)
    .clip(true)
  }
}
