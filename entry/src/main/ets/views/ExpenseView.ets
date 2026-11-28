import { promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { AppStore } from '../services/AppStore';
import { NavHeader } from '../components/NavHeader';
import { HdsGroup } from '../components/HdsGroup';
import { ExpenseRow } from '../components/ExpenseRow';
import { SubHeader } from '../components/SubHeader';
import { EmptyState } from '../components/EmptyState';
import { ProgressRing } from '../components/ProgressRing';
import { ReportCover, snapshotCover, ReportStat, ReportRow, CoverImage } from '../components/ReportCover';
import { ArchiveDoc } from '../logic/Model';
import { formatMoney } from '../logic/Format';
import { buildExpenseRows, currentMonthKey, monthTitle } from '../logic/ExpenseCalc';
import { PdfExportService, ExpensePackFiles } from '../services/PdfExportService';
import { ShareService } from '../services/ShareService';

/**
 * 报销单 Tab（设计文档 5.3 · 3）。
 *
 * - 勾选发票时底部合计以 tabular-nums 平滑滚动（用 @Local 插值动画）；
 * - 重复票号自动取消勾选并红点提示；
 * - 导出报销包：进度圆环 + 三步呼吸圆点（PDF 拼版 / CSV 汇总 / 防重校验），
 *   完成后展示 .pdf 与 .csv 成品并直接系统分享。
 */
@ComponentV2
export struct ExpenseView {
  @Param compact: boolean = true;
  @Param onOpenPro: () => void = () => {};

  @Local store: AppStore = AppStore.getInstance();
  @Local displayTotal: number = 0;
  @Local showExport: boolean = false;
  @Local exporting: boolean = false;
  @Local exportPercent: number = 0;
  @Local exportLabel: string = '';
  @Local exportDone: boolean = false;
  @Local exportError: string = '';
  @Local packFiles: ExpensePackFiles | null = null;
  @Local packPdfName: string = '报销包.pdf';
  @Local packCsvName: string = '报销汇总.csv';

  aboutToAppear(): void {
    this.displayTotal = this.store.expenseSummary().totalCents;
  }

  private animateTotal(target: number): void {
    const start = this.displayTotal;
    if (start === target) return;
    this.getUIContext().animateTo({ duration: 260, curve: Curve.FastOutSlowIn }, () => {
      this.displayTotal = target;
    });
  }

  private refreshTotal(): void {
    this.animateTotal(this.store.expenseSummary().totalCents);
  }

  private async toggleInvoice(doc: ArchiveDoc): Promise<void> {
    if (doc.duplicate && !doc.checked) {
      promptAction.showToast({ message: '注意：该发票号码存在重复记录' });
    }
    await this.store.toggleChecked(doc.id);
    this.refreshTotal();
  }

  private async toggleAll(): Promise<void> {
    const invoices = this.store.invoices();
    const allChecked = invoices.length > 0 && invoices.every((doc) => doc.checked);
    await this.store.setAllInvoicesChecked(!allChecked);
    this.refreshTotal();
  }

  private async startExport(): Promise<void> {
    if (!this.store.canExportExpensePack()) {
      promptAction.showToast({ message: '免费版仅可体验导出 1 次报销包，升级 Pro 不限次数' });
      this.onOpenPro();
      return;
    }
    const validation = this.store.checkedDocs().length;
    if (validation === 0) {
      promptAction.showToast({ message: '请先勾选至少一张发票' });
      return;
    }
    this.showExport = true;
    this.exporting = true;
    this.exportDone = false;
    this.exportPercent = 0;
    this.exportError = '';
    this.packFiles = null;
    this.exportLabel = '准备导出';
    try {
      // 1) 用离屏快照把「报销封面」渲染成 A4 JPEG（中文排版随 UI 走，不依赖 PDF 字体）
      this.exportLabel = '正在渲染封面';
      this.exportPercent = 3;
      const monthKey = currentMonthKey();
      const summary = this.store.expenseSummary();
      const rowList: ReportRow[] = buildExpenseRows(this.store.docs).slice(0, 30).map((row) => {
        const item: ReportRow = {
          index: row.index,
          title: row.title,
          date: row.date,
          amount: formatMoney(row.amountCents)
        };
        return item;
      });
      const stats: ReportStat[] = [
        { label: '发票张数', value: `${summary.count} 张` },
        { label: '价税合计', value: formatMoney(summary.totalCents) },
        { label: '重复票号', value: `${summary.duplicateCount} 张` }
      ];
      let cover: CoverImage | null = null;
      try {
        cover = await snapshotCover(this.getUIContext(), () => {
          this.coverCanvas(monthKey, stats, rowList);
        });
      } catch (_e) {
        cover = null;
      }

      // 2) PDF + CSV 并发生成（PDF 拼版 + 汇总表）
      this.exporting = true;
      const files = await PdfExportService.exportExpensePack(
        this.store.files, this.store.docs, monthKey,
        cover ? cover.jpeg : undefined,
        (percent: number, label: string) => {
          this.exportPercent = Math.max(this.exportPercent, percent);
          this.exportLabel = label;
          this.store.pulseLiveCapsule(`导出 ${Math.round(percent)}%`, percent);
        },
        cover ? cover.width : 1240,
        cover ? cover.height : 1754
      );
      this.packFiles = files;
      this.packPdfName = files.pdfRel.substring(files.pdfRel.lastIndexOf('/') + 1);
      this.packCsvName = files.csvRel.substring(files.csvRel.lastIndexOf('/') + 1);
      this.exportPercent = 100;
      this.exportLabel = '报销包已就绪';
      this.exportDone = true;
      this.exporting = false;
      await this.store.recordExpenseExport();
      this.store.pulseLiveCapsule('报销包就绪', 100, 'done');
    } catch (e) {
      this.exporting = false;
      this.exportError = '导出失败，请检查存储空间后重试';
      this.exportLabel = '导出失败';
    }
  }

  @Builder
  coverCanvas(monthKey: string, stats: ReportStat[], rows: ReportRow[]) {
    ReportCover({
      title: '报销包',
      subtitle: `${monthTitle(monthKey)} · PureScan 净扫`,
      stats: stats,
      rows: rows,
      total: formatMoney(this.store.expenseSummary().totalCents),
      note: '本票据包由净扫在端侧生成，不含任何广告或水印。'
    })
  }

  @Builder
  exportSheet() {
    Column({ space: 16 }) {
      if (this.exporting) {
        Column({ space: 14 }) {
          ProgressRing({ percent: this.exportPercent, diameter: 84, label: this.exportLabel })
          Row({ space: 18 }) {
            this.stepDot('PDF 拼版', this.exportPercent >= 5, this.exportPercent < 70 && this.exporting)
            this.stepDot('CSV 汇总', this.exportPercent >= 72, this.exportPercent >= 70 && this.exportPercent < 92)
            this.stepDot('防重校验', this.exportPercent >= 94, this.exportPercent >= 92)
          }
          Text(`已勾选 ${this.store.checkedDocs().length} 张 · 合计 ${formatMoney(this.store.expenseSummary().totalCents)}`)
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
        .padding({ top: 8, bottom: 8 })
      } else if (this.exportError.length > 0) {
        Column({ space: 10 }) {
          Text(this.exportError)
            .fontSize(14)
            .fontColor($r('app.color.semantic_danger'))
          Button('重试')
            .height(38)
            .fontSize(14)
            .fontColor(Color.White)
            .backgroundColor($r('app.color.brand_primary'))
            .borderRadius(19)
            .onClick(() => this.startExport())
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
        .padding({ top: 20, bottom: 20 })
      } else if (this.exportDone && this.packFiles !== null) {
        Column({ space: 14 }) {
          HdsGroup() {
            this.fileRow(this.packPdfName, 'PDF 拼版 · 逐张 A4 · 无水印')
            Divider().color($r('app.color.divider')).margin({ left: 16 })
            this.fileRow(this.packCsvName, 'UTF-8 财务导入表')
          }
          Text('同时分享 PDF 与 CSV')
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
          Button('系统分享')
            .width('100%')
            .height(42)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor($r('app.color.brand_primary'))
            .borderRadius(21)
            .onClick(() => {
              if (this.packFiles === null) return;
              const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
              ShareService.shareFiles(context,
                [this.packFiles.pdfAbs, this.packFiles.csvAbs],
                '净扫报销包', '净扫 · 端侧生成 · 无水印');
            })
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 28 })
  }

  @Builder
  fileRow(title: string, subtitle: string) {
    Row({ space: 12 }) {
      Column() {
        Image($r('app.media.ic_cat_invoice'))
          .width(18)
          .height(18)
          .fillColor($r('app.color.text_secondary'))
      }
      .width(28)
      .height(30)
      .borderRadius(8)
      .backgroundColor($r('app.color.fill_subtle'))
      .justifyContent(FlexAlign.Center)

      Column({ space: 2 }) {
        Text(title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text(subtitle)
          .fontSize(11)
          .fontColor($r('app.color.text_secondary'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Row()
        .width(6)
        .height(6)
        .borderRadius(3)
        .backgroundColor($r('app.color.semantic_ok'))
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  stepDot(label: string, done: boolean, active: boolean) {
    Row({ space: 6 }) {
      Row()
        .width(6)
        .height(6)
        .borderRadius(3)
        .backgroundColor(done
          ? $r('app.color.semantic_ok')
          : (active ? $r('app.color.brand_primary') : $r('app.color.text_muted')))
        .opacity(active ? 0.4 : 1)
      Text(label)
        .fontSize(12)
        .fontColor(active
          ? $r('app.color.text_primary') : $r('app.color.text_secondary'))
    }
  }

  @Builder
  summaryBar() {
    Row({ space: 12 }) {
      Column({ space: 2 }) {
        Text(`已选 ${this.store.checkedDocs().length} 张`)
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
        Text(formatMoney(this.displayTotal))
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Button('导出报销包')
        .height(40)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor($r('app.color.brand_primary'))
        .borderRadius(20)
        .enabled(this.store.checkedDocs().length > 0)
        .opacity(this.store.checkedDocs().length > 0 ? 1 : 0.4)
        .onClick(() => this.startExport())
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .borderRadius(16)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 0.5, color: $r('app.color.border_hairline') })
  }

  build() {
    Column() {
      NavHeader({ title: '报销单' })

      Column() {
        Scroll() {
          Column() {
            if (this.store.invoices().length === 0) {
              EmptyState({
                title: '暂无发票记录',
                subtitle: '扫描或用系统扫描控件导入发票后，这里会自动按发票号去重并汇总。',
                actionText: '恢复演示',
                onAction: () => {
                  this.store.restoreDemoData().then(() => {
                    this.refreshTotal();
                  });
                }
              })
            } else {
              SubHeader({
                title: '可勾选发票',
                actionText: this.store.invoices().every((doc) => doc.checked) ? '清空' : '全选',
                onAction: () => {
                  this.toggleAll();
                },
                valueText: `${this.store.invoices().length} 张`
              })

              HdsGroup() {
                ForEach(this.store.invoices(), (doc: ArchiveDoc, index: number) => {
                  ExpenseRow({
                    doc: doc,
                    showDivider: index < this.store.invoices().length - 1,
                    onToggle: () => {
                      this.toggleInvoice(doc);
                    }
                  })
                }, (doc: ArchiveDoc, index: number) => `${doc.id}_${doc.checked}_${doc.duplicate}`)
              }

              if (this.store.expenseSummary().duplicateCount > 0) {
                Row({ space: 6 }) {
                  Row()
                    .width(6)
                    .height(6)
                    .borderRadius(3)
                    .backgroundColor($r('app.color.semantic_danger'))
                  Text('检测到重复发票号码，已默认取消勾选；仍可手动勾选，但报销包会标注重复项。')
                    .fontSize(11)
                    .fontColor($r('app.color.text_secondary'))
                    .layoutWeight(1)
                }
                .width('100%')
                .padding({ top: 10, left: 4, right: 4 })
                .alignItems(VerticalAlign.Top)
              }

              Row({ space: 6 }) {
                Image($r('app.media.ic_shield_offline'))
                  .width(12)
                  .height(12)
                  .fillColor($r('app.color.text_muted'))
                Text('去重、合计与拼版全部在端侧完成，报销明细不出本机')
                  .fontSize(10.5)
                  .fontColor($r('app.color.text_muted'))
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 18, bottom: 12 })
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 12 })
        }
      .align(Alignment.Top)
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .layoutWeight(1)

      if (this.store.invoices().length > 0) {
        Column() {
          this.summaryBar()
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 4, bottom: 10 })
        .backgroundColor($r('app.color.bg_glass'))
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
    .bindSheet(this.showExport, this.exportSheet(), {
      height: 460,
      dragBar: true,
      showClose: !this.exporting,
      title: { title: '导出报销包' },
      backgroundColor: $r('app.color.bg_elevated'),
      onDisappear: () => {
        this.showExport = false;
        if (this.exporting) this.exporting = false;
      }
    })
  }
}
