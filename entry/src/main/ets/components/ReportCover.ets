import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { UIContext } from '@kit.ArkUI';
import { formatMoneyChinese, parseAmountToCents } from '../logic/Format';

const LOG_TAG = 'PureScanCover';
/** A4 竖版设计尺寸（620 : 877 ≈ 1 : 1.414），快照时按屏幕密度等比放大。 */
const COVER_WIDTH_VP: number = 620;
const COVER_HEIGHT_VP: number = 877;
/** 明细表最多渲染行数，超出用省略行提示。 */
const MAX_TABLE_ROWS: number = 30;

/** 封面统计项（张数 / 合计 / 重复项）。 */
export interface ReportStat {
  label: string;
  value: string;
}

/** 封面明细行（index 从 1 开始）。 */
export interface ReportRow {
  index: number;
  title: string;
  date: string;
  amount: string;
}

/** 封面快照结果：JPEG 字节 + 实际像素尺寸（调用方用于 PDF 页面尺寸）。 */
export interface CoverImage {
  jpeg: Uint8Array;
  width: number;
  height: number;
}

/**
 * 报销包 / 证件拼版共用的 A4 封面渲染组件。
 *
 * 设计（对齐《需求与设计文档》F12 / 5.3 · 3）：
 *  - 白底纸感：品牌标 + 标题 + 月份 + 统计行（张数 / 合计 / 重复项）+ 明细表 + 合计大写 + 端侧脚注；
 *  - 中文排版走 UI 资源与系统字体，PDF 里只是一张 A4 JPEG，不依赖 PDF 内嵌字体；
 *  - 纯展示组件，不持有页面状态：由调用方用 @Builder 组装后在离屏快照里渲染。
 *
 * 降级：
 *  - snapshotCover 任何环节（快照 / 取图 / JPEG 编码）失败都返回 null，
 *    调用方（报销包导出）应回退为 PdfWriter 的英文文字封面，保证导出链路不中断。
 */
@ComponentV2
export struct ReportCover {
  /** 封面标题，如「报销包」。 */
  @Param title: string = '报销包';
  /** 副标题，如「2026 年 11 月」。 */
  @Param subtitle: string = '';
  /** 统计行：张数 / 合计 / 重复项。 */
  @Param stats: ReportStat[] = [];
  /** 明细行（index 从 1 开始）。 */
  @Param rows: ReportRow[] = [];
  /** 合计金额文案，如「¥ 2,460.00」。 */
  @Param total: string = '';
  /** 底部说明 / 备注。 */
  @Param note: string = '';

  private visibleRows(): ReportRow[] {
    if (this.rows.length > MAX_TABLE_ROWS) {
      return this.rows.slice(0, MAX_TABLE_ROWS);
    }
    return this.rows;
  }

  private hiddenCount(): number {
    return this.rows.length > MAX_TABLE_ROWS ? this.rows.length - MAX_TABLE_ROWS : 0;
  }

  /** 合计金额转中文大写（失败返回空串，不展示该行）。 */
  private totalChinese(): string {
    const cents = parseAmountToCents(this.total);
    return cents > 0 ? formatMoneyChinese(cents) : '';
  }

  @Builder
  brandHeader() {
    Row({ space: 9 }) {
      Image($r('app.media.ic_brand_purescan'))
        .width(28)
        .height(28)
        .borderRadius(7)

      Column({ space: 1 }) {
        Text('净扫 PureScan')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.paper_ink'))
        Text('ON-DEVICE SCANNER')
          .fontSize(7.5)
          .fontColor($r('app.color.paper_muted'))
      }
      .alignItems(HorizontalAlign.Start)

      Blank()

      Text('A4 · 端侧生成')
        .fontSize(8.5)
        .fontColor($r('app.color.paper_muted'))
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  titleBlock() {
    Column({ space: 6 }) {
      Text(this.title)
        .fontSize(26)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.paper_ink'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
      if (this.subtitle.length > 0) {
        Text(this.subtitle)
          .fontSize(11)
          .fontColor($r('app.color.paper_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  statsRow() {
    Row() {
      ForEach(this.stats, (stat: ReportStat, index: number) => {
        Column({ space: 4 }) {
          Text(stat.label)
            .fontSize(9.5)
            .fontColor($r('app.color.paper_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(stat.value)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.paper_ink'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }, (stat: ReportStat, index: number) => `${index}_${stat.label}`)
    }
    .width('100%')
  }

  @Builder
  tableHeader() {
    Row() {
      Text('序号')
        .width(30)
        .fontSize(9)
        .fontColor($r('app.color.paper_muted'))
      Text('项目')
        .layoutWeight(1)
        .fontSize(9)
        .fontColor($r('app.color.paper_muted'))
      Text('日期')
        .width(84)
        .textAlign(TextAlign.Center)
        .fontSize(9)
        .fontColor($r('app.color.paper_muted'))
      Text('金额')
        .width(88)
        .textAlign(TextAlign.End)
        .fontSize(9)
        .fontColor($r('app.color.paper_muted'))
    }
    .width('100%')
    .height(20)
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: 0.8 }, color: $r('app.color.paper_ink') })
    .margin({ bottom: 4 })
  }

  @Builder
  tableRow(row: ReportRow, showDivider: boolean) {
    Column() {
      Row() {
        Text(`${row.index}`)
          .width(30)
          .fontSize(9)
          .fontColor($r('app.color.paper_muted'))
        Text(row.title)
          .layoutWeight(1)
          .fontSize(10.5)
          .fontColor($r('app.color.paper_ink'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(row.date)
          .width(84)
          .textAlign(TextAlign.Center)
          .fontSize(9)
          .fontColor($r('app.color.paper_ink_soft'))
          .maxLines(1)
        Text(row.amount)
          .width(88)
          .textAlign(TextAlign.End)
          .fontSize(10.5)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.paper_ink'))
          .maxLines(1)
      }
      .width('100%')
      .height(15)
      .alignItems(VerticalAlign.Center)

      if (showDivider) {
        Divider()
          .color($r('app.color.paper_line'))
          .strokeWidth(0.5)
      }
    }
    .width('100%')
  }

  @Builder
  tableBlock() {
    Column() {
      this.tableHeader()

      ForEach(this.visibleRows(), (row: ReportRow, index: number) => {
        this.tableRow(row, index < this.visibleRows().length - 1)
      }, (row: ReportRow, index: number) => `${index}_${row.index}_${row.title}`)

      if (this.rows.length === 0) {
        Text('本次没有明细数据')
          .fontSize(10)
          .fontColor($r('app.color.paper_muted'))
          .width('100%')
          .padding({ top: 12 })
      }

      if (this.hiddenCount() > 0) {
        Text(`… 其余 ${this.hiddenCount()} 条明细已省略`)
          .fontSize(9)
          .fontColor($r('app.color.paper_muted'))
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 8 })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .clip(true)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  footerBlock() {
    Column({ space: 7 }) {
      Divider()
        .color($r('app.color.paper_line'))
        .strokeWidth(0.5)
        .margin({ bottom: 3 })

      Row() {
        Text('合计（人民币）')
          .fontSize(10.5)
          .fontColor($r('app.color.paper_muted'))
        Blank()
        Text(this.total.length > 0 ? this.total : '¥ 0.00')
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.paper_ink'))
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)

      if (this.totalChinese().length > 0) {
        Text(`大写：${this.totalChinese()}`)
          .fontSize(10)
          .fontColor($r('app.color.paper_ink_soft'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }

      if (this.note.length > 0) {
        Text(this.note)
          .fontSize(8.5)
          .lineHeight(13)
          .fontColor($r('app.color.paper_muted'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }

      Text('净扫 · 100% 端侧处理 · 无水印')
        .fontSize(8.5)
        .fontColor($r('app.color.paper_muted'))
        .width('100%')
        .textAlign(TextAlign.Center)
        .margin({ top: 3 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      this.brandHeader()

      Column() {
        this.titleBlock()
        Divider()
          .color($r('app.color.paper_ink'))
          .strokeWidth(1.2)
          .margin({ top: 12, bottom: 12 })
        this.statsRow()
        Column() {
          this.tableBlock()
        }
        .width('100%')
        .layoutWeight(1)
        .margin({ top: 12 })
      }
      .width('100%')
      .layoutWeight(1)
      .margin({ top: 18 })
      .alignItems(HorizontalAlign.Start)

      this.footerBlock()
    }
    .width(COVER_WIDTH_VP)
    .height(COVER_HEIGHT_VP)
    .padding({ left: 40, right: 40, top: 34, bottom: 26 })
    .backgroundColor($r('app.color.paper_bg'))
    .alignItems(HorizontalAlign.Start)
  }
}

/**
 * 离屏快照 A4 封面 → JPEG 字节 + 像素尺寸。
 *
 * 实现：UIContext.getComponentSnapshot().createFromBuilder(builder, 200, true) 渲染
 * 620×877vp 的 ReportCover，再由 ImagePacker 以 JPEG quality 85 编码。
 * 任何异常（snapshot 不支持 / PixelMap 为空 / 编码失败）都返回 null，由调用方降级。
 *
 * @param uiContext 页面 UIContext（this.getUIContext()）
 * @param builder 调用方的 @Builder（如 `() => { this.coverBuilder() }`），本文件不持有页面状态
 */
export async function snapshotCover(uiContext: UIContext, builder: CustomBuilder):
  Promise<CoverImage | null> {
  let pixelMap: image.PixelMap | null = null;
  try {
    const snap = uiContext.getComponentSnapshot();
    const captured = await snap.createFromBuilder(builder, 200, true);
    if (!captured) {
      hilog.warn(0x0001, LOG_TAG, 'createFromBuilder returned empty pixel map');
      return null;
    }
    pixelMap = captured;
    const info = await pixelMap.getImageInfo();
    const width = info.size.width;
    const height = info.size.height;
    if (width <= 0 || height <= 0) {
      hilog.warn(0x0001, LOG_TAG, 'invalid cover size %{public}dx%{public}d', width, height);
      return null;
    }
    const packer = image.createImagePacker();
    try {
      const buffer = await packer.packing(pixelMap, { format: 'image/jpeg', quality: 85 });
      if (buffer.byteLength === 0) {
        hilog.warn(0x0001, LOG_TAG, 'packing cover returned empty buffer');
        return null;
      }
      return { jpeg: new Uint8Array(buffer), width: width, height: height };
    } finally {
      await packer.release().catch(() => {});
    }
  } catch (e) {
    hilog.warn(0x0001, LOG_TAG, 'snapshot cover failed: %{public}s',
      e instanceof Error ? e.message : JSON.stringify(e));
    return null;
  } finally {
    if (pixelMap !== null) {
      await pixelMap.release().catch(() => {});
    }
  }
}
