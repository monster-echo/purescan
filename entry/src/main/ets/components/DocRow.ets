import { ArchiveDoc, categoryLabel, categoryIcon } from '../logic/Model';
import { daysUntil, formatMoney } from '../logic/Format';

/**
 * 文档库列表行（设计文档 5.3 · 1）：
 *  lead 缩略图标 + 标题（前置 6px 状态点）+ 日期·分类副标题 + 右侧金额/到期 + ›。
 *
 *  状态点语义（克制的 6px 圆点，不用大面积彩底）：
 *   红点 = 重复票号；琥珀点 = 低置信字段待核对 / 30 天内到期。
 */
@ComponentV2
export struct DocRow {
  @Param doc: ArchiveDoc = AppDocPlaceholder.build();
  @Param showDivider: boolean = true;
  /** PC 三栏工作台选中态。 */
  @Param selected: boolean = false;
  @Param onTap: () => void = () => {};

  private dotColor(): ResourceColor | null {
    if (this.doc.duplicate) return $r('app.color.semantic_danger');
    if (this.doc.lowConfidenceKey.length > 0) return $r('app.color.dot_warn');
    if (this.doc.expiryDate.length > 0 && daysUntil(this.doc.expiryDate) <= 30 &&
      daysUntil(this.doc.expiryDate) >= 0) {
      return $r('app.color.dot_warn');
    }
    return null;
  }

  private tailText(): string {
    if (this.doc.category === 'invoice' && this.doc.amountCents > 0) {
      return formatMoney(this.doc.amountCents);
    }
    if (this.doc.expiryDate.length > 0) {
      const days = daysUntil(this.doc.expiryDate);
      if (days >= 0 && days <= 999) return `${days} 天到期`;
    }
    if (this.doc.date.length >= 10) return this.doc.date.slice(5);
    return '';
  }

  private tailMuted(): boolean {
    if (this.doc.category === 'invoice' && this.doc.amountCents > 0) return false;
    return true;
  }

  build() {
    Column() {
      Row({ space: 12 }) {
        // lead：票据形状缩略图标
        Column() {
          Image($r(`app.media.${categoryIcon(this.doc.category)}`))
            .width(16)
            .height(16)
            .fillColor($r('app.color.text_secondary'))
        }
        .width(28)
        .height(34)
        .borderRadius(7)
        .backgroundColor($r('app.color.fill_subtle'))
        .border({ width: 0.5, color: $r('app.color.border_hairline') })
        .justifyContent(FlexAlign.Center)

        Column({ space: 3 }) {
          Row({ space: 6 }) {
            if (this.dotColor() !== null) {
              Row()
                .width(6)
                .height(6)
                .borderRadius(3)
                .backgroundColor(this.dotColor() as ResourceColor)
            }
            Text(this.doc.title)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')

          Text(`${this.doc.date} · ${this.doc.inVault ? '保险箱' : categoryLabel(this.doc.category)}`)
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Row({ space: 6 }) {
          if (this.tailText().length > 0) {
            Text(this.tailText())
              .fontSize(this.tailMuted() ? 13 : 14)
              .fontWeight(this.tailMuted() ? FontWeight.Normal : FontWeight.Medium)
              .fontColor(this.tailMuted()
                ? $r('app.color.text_secondary') : $r('app.color.text_primary'))
              .maxLines(1)
          }
          Image($r('app.media.ic_chevron_right'))
            .width(16)
            .height(16)
            .fillColor($r('app.color.text_muted'))
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 62 })
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      if (this.showDivider) {
        Divider()
          .color($r('app.color.divider'))
          .margin({ left: 56 })
      }
    }
    .width('100%')
    .backgroundColor(this.selected ? $r('app.color.brand_tint') : Color.Transparent)
    .onClick(() => this.onTap())
  }
}

/** @Param 不能为 null，这里给 DocRow 一个安全的占位文档。 */
class AppDocPlaceholder {
  static build(): ArchiveDoc {
    return {
      id: '', title: '', category: 'other', tags: [], date: '', createdAt: 0, updatedAt: 0,
      paperType: '', sealText: '', fields: [], ocrText: '', amountCents: 0, expiryDate: '',
      inVault: false, duplicate: false, lowConfidenceKey: '', pages: [], checked: false,
      reimbursed: false, source: 'demo'
    };
  }
}
