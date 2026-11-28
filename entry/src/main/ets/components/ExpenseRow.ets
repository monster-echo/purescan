import { ArchiveDoc } from '../logic/Model';
import { daysUntil, formatMoney } from '../logic/Format';
import { CheckCircle } from './CheckCircle';

/**
 * 报销单勾选行（设计文档 5.3 · 3）：
 *  圆形勾选框 + 标题（重复票号前置红点）+ 日期·销方 + 右侧等宽金额。
 */
@ComponentV2
export struct ExpenseRow {
  @Param doc: ArchiveDoc = ExpenseDocPlaceholder.build();
  @Param showDivider: boolean = true;
  @Param onToggle: () => void = () => {};

  private seller(): string {
    const field = this.doc.fields.find((item) => item.key === 'sellerName');
    return field ? field.value : this.doc.date;
  }

  private warnText(): string {
    if (this.doc.duplicate) return '重复票号';
    if (this.doc.expiryDate.length > 0) return `${daysUntil(this.doc.expiryDate)} 天到期`;
    return '';
  }

  build() {
    Column() {
      Row({ space: 12 }) {
        CheckCircle({ checked: this.doc.checked, onTap: () => this.onToggle() })

        Column({ space: 3 }) {
          Row({ space: 6 }) {
            if (this.doc.duplicate) {
              Row()
                .width(6)
                .height(6)
                .borderRadius(3)
                .backgroundColor($r('app.color.semantic_danger'))
            }
            Text(this.doc.title)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.doc.reimbursed
                ? $r('app.color.text_secondary') : $r('app.color.text_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')

          Text(this.doc.duplicate
            ? `${this.doc.date} · ${this.seller()} · 重复票号已默认排除`
            : `${this.doc.date} · ${this.seller()}`)
            .fontSize(12)
            .fontColor(this.doc.duplicate
              ? $r('app.color.semantic_danger') : $r('app.color.text_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Column({ space: 2 }) {
          Text(formatMoney(this.doc.amountCents))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
          if (this.doc.reimbursed) {
            Text('已报销')
              .fontSize(10)
              .fontColor($r('app.color.text_muted'))
          }
        }
        .alignItems(HorizontalAlign.End)
      }
      .width('100%')
      .constraintSize({ minHeight: 58 })
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      if (this.showDivider) {
        Divider()
          .color($r('app.color.divider'))
          .margin({ left: 56 })
      }
    }
    .width('100%')
    .onClick(() => this.onToggle())
  }
}

class ExpenseDocPlaceholder {
  static build(): ArchiveDoc {
    return {
      id: '', title: '', category: 'invoice', tags: [], date: '', createdAt: 0, updatedAt: 0,
      paperType: '', sealText: '', fields: [], ocrText: '', amountCents: 0, expiryDate: '',
      inVault: false, duplicate: false, lowConfidenceKey: '', pages: [], checked: false,
      reimbursed: false, source: 'demo'
    };
  }
}
