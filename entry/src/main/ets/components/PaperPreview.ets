import { image } from '@kit.ImageKit';
import { ArchiveDoc, ExtractedField, PageFilter } from '../logic/Model';
import { formatMoney } from '../logic/Format';
import { ImageColorFilters } from '../services/ImageEnhancer';

/**
 * 票据纸张预览。
 *
 * 有真实扫描件时：显示归档页图 + 4×5 颜色矩阵滤镜（增强/黑白/灰度/原图，零 IO 切换）；
 * 无图（保险箱未解锁 / 图片损坏）时：退化为纯排版「票据纸」——与原型一致的白底票据卡片，
 * 让用户在列表/详情里仍能看到结构化信息，而不是一块占位灰。
 */
@ComponentV2
export struct PaperPreview {
  @Param title: string = '';
  @Param paperType: string = '';
  @Param sealText: string = '';
  @Param fields: ExtractedField[] = [];
  @Param amountCents: number = 0;
  @Param date: string = '';
  @Param filter: PageFilter = 'enhance';
  /** file:// URI；为空时显示排版纸。 */
  @Param imageSrc: string = '';
  @Param pixelMap: image.PixelMap | null = null;
  /** 保险箱密文：不允许显示图片，只显示脱敏排版。 */
  @Param locked: boolean = false;
  @Param maxImageHeight: number = 360;

  @Local imageFailed: boolean = false;

  private showRealImage(): boolean {
    return !this.locked && !this.imageFailed && (this.imageSrc.length > 0 || this.pixelMap !== null);
  }

  @Builder
  imageLayer() {
    if (this.pixelMap !== null) {
      Image(this.pixelMap)
        .width('100%')
        .constraintSize({ maxHeight: this.maxImageHeight })
        .objectFit(ImageFit.Contain)
        .borderRadius(8)
        .colorFilter(ImageColorFilters.forFilter(this.filter))
        .onError(() => {
          this.imageFailed = true;
        })
    } else {
      Image(this.imageSrc)
        .width('100%')
        .constraintSize({ maxHeight: this.maxImageHeight })
        .objectFit(ImageFit.Contain)
        .borderRadius(8)
        .colorFilter(ImageColorFilters.forFilter(this.filter))
        .onError(() => {
          this.imageFailed = true;
        })
    }
  }

  @Builder
  syntheticPaper() {
    Column() {
      Row() {
        Column({ space: 2 }) {
          Text(this.paperType.length > 0 ? this.paperType : '扫描件')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.paper_ink'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.title)
            .fontSize(10)
            .fontColor($r('app.color.paper_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Text(this.locked ? 'AES-256' : (this.sealText.length > 0 ? this.sealText : '已签章'))
          .fontSize(9)
          .fontColor($r('app.color.paper_seal'))
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .border({ width: 0.8, color: $r('app.color.paper_seal') })
          .borderRadius(4)
      }
      .width('100%')
      .padding({ bottom: 8 })
      .border({ width: { bottom: 1 }, color: $r('app.color.paper_line') })

      Column({ space: 6 }) {
        ForEach(this.fields, (field: ExtractedField) => {
          Row({ space: 8 }) {
            Text(field.label)
              .fontSize(11)
              .fontColor($r('app.color.paper_muted'))
              .width(72)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(field.value)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.paper_ink'))
              .layoutWeight(1)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        }, (field: ExtractedField, index: number) => `${index}_${field.key}`)
      }
      .width('100%')
      .padding({ top: 10, bottom: 10 })

      Row() {
        Text('端侧校正无水印')
          .fontSize(9)
          .fontColor($r('app.color.paper_muted'))
        Blank()
        if (this.amountCents > 0) {
          Text(formatMoney(this.amountCents))
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.paper_ink'))
        } else {
          Text(this.date)
            .fontSize(10)
            .fontColor($r('app.color.paper_ink_soft'))
        }
      }
      .width('100%')
      .padding({ top: 8 })
      .border({ width: { top: 0.5 }, color: $r('app.color.paper_line'), style: BorderStyle.Dashed })
    }
    .width('100%')
    .padding(16)
    .borderRadius(10)
    .backgroundColor($r('app.color.paper_bg'))
    .border({ width: 0.5, color: $r('app.color.paper_line') })
  }

  build() {
    Column() {
      if (this.showRealImage()) {
        this.imageLayer()
      } else {
        this.syntheticPaper()
      }
    }
    .width('100%')
    .padding(this.showRealImage() ? 8 : 0)
    .borderRadius(12)
    .backgroundColor(this.showRealImage() ? $r('app.color.paper_bg') : Color.Transparent)
    .border({ width: this.showRealImage() ? 0.5 : 0, color: $r('app.color.paper_line') })
  }
}

/** 票据预览所需的展示字段。 */
export interface PaperProps {
  paperType: string;
  sealText: string;
  fields: ExtractedField[];
}

/** 便捷构造：从归档文档取预览所需的展示字段。 */
export function paperPropsOf(doc: ArchiveDoc): PaperProps {
  const props: PaperProps = {
    paperType: doc.paperType,
    sealText: doc.sealText,
    fields: doc.fields
  };
  return props;
}
