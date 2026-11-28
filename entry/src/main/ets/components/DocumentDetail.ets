import { promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { AppStore } from '../services/AppStore';
import { ImageColorFilters } from '../services/ImageEnhancer';
import { PdfExportService, PdfImageInput } from '../services/PdfExportService';
import { ShareService } from '../services/ShareService';
import { ArchiveDoc, categoryLabel, ExtractedField, PageFilter } from '../logic/Model';
import { daysUntil, formatMoney } from '../logic/Format';
import { PaperPreview } from './PaperPreview';
import { SubHeader } from './SubHeader';
import { PaperFieldRow } from './PaperFieldRow';

/**
 * 文档详情内容（手机 bindSheet / PC 右栏共用）。
 *
 * 结构（对齐设计文档 5.3 · 1 的详情面板）：
 *  1. 顶部滤镜切换（增强 / 黑白 / 灰度 / 原图，零 IO 颜色矩阵）
 *  2. 纸张预览（真实扫描件；保险箱未解锁时显示脱敏排版纸）
 *  3. 结构化字段（点击行内弹窗校对，低置信度字段带琥珀点）
 *  4. OCR 全文（可展开，支持复制）
 *  5. 底部三枚克制操作：导出 PDF / 入保险箱 / 删除
 */
@ComponentV2
export struct DocumentDetail {
  @Param doc: ArchiveDoc = DetailPlaceholder.build();
  @Param wide: boolean = false;
  @Param onChanged: () => void = () => {};
  @Param onClose: () => void = () => {};

  @Local store: AppStore = AppStore.getInstance();
  @Local filter: PageFilter = 'enhance';
  @Local editing: boolean = false;
  @Local editKey: string = '';
  @Local editLabel: string = '';
  @Local editValue: string = '';
  @Local ocrExpanded: boolean = false;
  @Local vaultPixelMap: image.PixelMap | null = null;
  @Local busy: boolean = false;

  aboutToAppear(): void {
    this.loadVaultPreview();
  }

  // 注意：vaultPixelMap 由 AppStore 统一缓存并在锁定保险箱时释放，
  // 组件销毁时不要再 release，否则解锁期间其它页面会拿到已释放的 PixelMap。

  private async loadVaultPreview(): Promise<void> {
    if (!this.doc.inVault || !this.store.vaultUnlocked || this.doc.pages.length === 0) return;
    const page = this.doc.pages[0];
    const pixelMap = await this.store.loadVaultPage(this.doc.id, page.index, page.imagePath);
    if (pixelMap) this.vaultPixelMap = pixelMap;
  }

  private imageSrc(): string {
    if (this.doc.pages.length === 0) return '';
    if (this.doc.inVault) return '';
    const page = this.doc.pages[0];
    if (!page.imagePath) return '';
    return `file://${this.store.files.abs(page.imagePath)}`;
  }

  private visibleFields(): ExtractedField[] {
    if (this.doc.inVault && !this.store.vaultUnlocked) {
      return this.doc.fields.map((field: ExtractedField): ExtractedField => ({
        key: field.key,
        label: field.label,
        value: field.value.length > 4
          ? `${field.value.slice(0, 2)}${'*'.repeat(Math.max(2, field.value.length - 4))}${field.value.slice(-2)}`
          : '****',
        confidence: field.confidence,
        edited: field.edited
      }));
    }
    return this.doc.fields;
  }

  private expiryHint(): string {
    if (!this.doc.expiryDate) return '';
    const days = daysUntil(this.doc.expiryDate);
    if (days < 0) return '已到期';
    if (days <= 30) return `${days} 天后到期`;
    return `到期日 ${this.doc.expiryDate}`;
  }

  private openEdit(field: ExtractedField): void {
    if (this.doc.inVault && !this.store.vaultUnlocked) {
      promptAction.showToast({ message: '请先解锁保险箱' });
      return;
    }
    this.editKey = field.key;
    this.editLabel = field.label;
    this.editValue = field.value;
    this.editing = true;
  }

  private async exportPdf(): Promise<void> {
    if (this.busy) return;
    if (this.doc.inVault && !this.store.vaultUnlocked) {
      promptAction.showToast({ message: '请先解锁保险箱' });
      return;
    }
    this.busy = true;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      let rel = '';
      if (this.doc.inVault) {
        // 保险箱文档：密文页先解密成 PixelMap → JPEG，再封装 PDF（不留明文临时文件之外的副本）
        rel = await PdfExportService.exportDecryptedDocument(this.store.files, this.doc,
          async (pageIndex: number): Promise<PdfImageInput | null> => {
            const page = this.doc.pages[pageIndex];
            if (!page) return null;
            const pixelMap = await this.store.loadVaultPage(this.doc.id, page.index, page.imagePath);
            if (pixelMap === null) return null;
            try {
              const info = await pixelMap.getImageInfo();
              const jpeg = await this.store.files.encodeJpeg(pixelMap, 3000, 85);
              const image: PdfImageInput = {
                jpeg: jpeg, width: info.size.width, height: info.size.height
              };
              return image;
            } finally {
              // 不清 AppStore 缓存的 PixelMap（解锁期间复用），这里只释放临时引用
            }
          },
          (percent: number, label: string) => {
            this.store.pulseLiveCapsule(label, percent);
          });
      } else {
        rel = PdfExportService.exportDocument(this.store.files, this.doc, (percent: number, label: string) => {
          this.store.pulseLiveCapsule(label, percent);
        });
      }
      const abs = this.store.files.abs(rel);
      const shared = await ShareService.shareFile(context, abs, this.doc.title, '净扫导出 · 无水印');
      if (!shared) promptAction.showToast({ message: '已导出到本地导出的 PDF' });
      this.store.pulseLiveCapsule('PDF 已就绪', 100, 'done');
    } catch (e) {
      promptAction.showToast({ message: '导出失败，请检查存储空间' });
    } finally {
      this.busy = false;
    }
  }

  private async toggleVault(): Promise<void> {
    const result = await this.store.toggleVault(this.doc.id);
    promptAction.showToast({ message: result.message });
    if (result.ok) {
      this.onChanged();
      if (this.store.libraryCategory === 'vault' && !this.doc.inVault) this.onClose();
    }
  }

  private confirmDelete(): void {
    this.getUIContext().showAlertDialog({
      title: '删除文档',
      message: `确认删除《${this.doc.title}》？原始扫描件与抽取字段将一并移除，且不可撤销。`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '删除',
        fontColor: $r('app.color.semantic_danger'),
        action: () => {
          this.store.deleteDoc(this.doc.id).then(() => {
            promptAction.showToast({ message: '已删除' });
            this.onChanged();
            this.onClose();
          });
        }
      }
    });
  }

  @Builder
  filterChips() {
    Row({ space: 6 }) {
      ForEach(['enhance', 'bw', 'gray', 'original'] as PageFilter[], (mode: PageFilter) => {
        Text(ImageColorFilters.labelOf(mode))
          .fontSize(12)
          .fontWeight(this.filter === mode ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.filter === mode
            ? $r('app.color.brand_primary') : $r('app.color.text_secondary'))
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .borderRadius(14)
          .backgroundColor(this.filter === mode
            ? $r('app.color.brand_tint') : $r('app.color.fill_subtle'))
          .onClick(() => {
            this.filter = mode;
          })
      }, (mode: PageFilter) => mode)
    }
    .width('100%')
    .justifyContent(FlexAlign.End)
  }

  @Builder
  fieldEditorSheet() {
    Column({ space: 16 }) {
      Text(this.editLabel)
        .fontSize(13)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
      TextInput({ text: this.editValue, placeholder: '请输入正确内容' })
        .height(44)
        .fontSize(15)
        .backgroundColor($r('app.color.bg_input'))
        .borderRadius(10)
        .padding({ left: 12, right: 12 })
        .onChange((value: string) => {
          this.editValue = value;
        })
      Row({ space: 10 }) {
        Button('取消')
          .layoutWeight(1)
          .height(42)
          .fontSize(15)
          .fontColor($r('app.color.text_secondary'))
          .backgroundColor($r('app.color.ctrl_fill'))
          .borderRadius(21)
          .onClick(() => {
            this.editing = false;
          })
        Button('保存')
          .layoutWeight(1)
          .height(42)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor($r('app.color.brand_primary'))
          .borderRadius(21)
          .onClick(() => {
            const value = this.editValue.trim();
            if (value.length === 0) {
              promptAction.showToast({ message: '内容不能为空' });
              return;
            }
            this.store.updateFieldValue(this.doc.id, this.editKey, value).then(() => {
              this.editing = false;
              promptAction.showToast({ message: '字段已校对' });
              this.onChanged();
            });
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 28 })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  actionBar() {
    Row({ space: 8 }) {
      Button('导出 PDF')
        .layoutWeight(1)
        .height(38)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor($r('app.color.brand_primary'))
        .borderRadius(19)
        .enabled(!this.busy)
        .onClick(() => this.exportPdf())

      Button(this.doc.inVault ? '移出保险箱' : '入保险箱')
        .layoutWeight(1)
        .height(38)
        .fontSize(14)
        .fontColor($r('app.color.text_primary'))
        .backgroundColor($r('app.color.ctrl_fill'))
        .borderRadius(19)
        .onClick(() => this.toggleVault())

      Button('删除')
        .layoutWeight(1)
        .height(38)
        .fontSize(14)
        .fontColor($r('app.color.semantic_danger'))
        .backgroundColor($r('app.color.ctrl_fill'))
        .borderRadius(19)
        .onClick(() => this.confirmDelete())
    }
    .width('100%')
    .padding({ top: 8, bottom: 8 })
  }

  @Builder
  fieldsSection() {
    Column() {
      SubHeader({
        title: this.doc.inVault && !this.store.vaultUnlocked ? '结构化字段（已加密）' : '结构化字段',
        actionText: '复制全文',
        onAction: () => ShareService.copyText(this.doc.ocrText)
      })
      Column() {
        ForEach(this.visibleFields(), (field: ExtractedField, index: number) => {
          PaperFieldRow({
            field: field,
            showDivider: index < this.visibleFields().length - 1,
            lowConfidence: this.doc.lowConfidenceKey === field.key,
            onTap: () => this.openEdit(field)
          })
        }, (field: ExtractedField, index: number) => `${index}_${field.key}`)
      }
      .width('100%')
      .borderRadius(16)
      .backgroundColor($r('app.color.bg_card'))
      .border({ width: 0.5, color: $r('app.color.divider') })
      .clip(true)
    }
    .width('100%')
  }

  @Builder
  ocrSection() {
    Column({ space: 8 }) {
      SubHeader({
        title: 'OCR 全文',
        actionText: this.ocrExpanded ? '收起' : '展开',
        onAction: () => {
          this.ocrExpanded = !this.ocrExpanded;
        }
      })
      Column({ space: 8 }) {
        Text(this.doc.ocrText.length > 0
          ? (this.ocrExpanded ? this.doc.ocrText : this.doc.ocrText.slice(0, 96) +
            (this.doc.ocrText.length > 96 ? ' …' : ''))
          : '该文档没有可用的 OCR 文本')
          .fontSize(12)
          .lineHeight(19)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .maxLines(this.ocrExpanded ? 200 : 4)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.ocrExpanded) {
          Row({ space: 8 }) {
            Button('复制全文')
              .height(30)
              .fontSize(12)
              .fontColor($r('app.color.text_primary'))
              .backgroundColor($r('app.color.ctrl_fill'))
              .borderRadius(15)
              .onClick(() => ShareService.copyText(this.doc.ocrText))
            Blank()
          }
          .width('100%')
        }
      }
      .width('100%')
      .padding(14)
      .borderRadius(16)
      .backgroundColor($r('app.color.bg_card'))
      .border({ width: 0.5, color: $r('app.color.divider') })
    }
    .width('100%')
  }

  @Builder
  headerSection() {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Text(this.doc.title)
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .layoutWeight(1)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.doc.duplicate) {
          Text('重复票号')
            .fontSize(10)
            .fontColor($r('app.color.semantic_danger'))
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .border({ width: 0.8, color: $r('app.color.semantic_danger') })
            .borderRadius(4)
        }
      }
      .width('100%')

      Row({ space: 8 }) {
        Text(`${categoryLabel(this.doc.category)} · ${this.doc.date}`)
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
        if (this.expiryHint().length > 0) {
          Row()
            .width(6)
            .height(6)
            .borderRadius(3)
            .backgroundColor($r('app.color.dot_warn'))
          Text(this.expiryHint())
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
        }
        Blank()
        if (this.doc.category === 'invoice' && this.doc.amountCents > 0) {
          Text(formatMoney(this.doc.amountCents))
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
        }
      }
      .width('100%')
    }
    .width('100%')
  }

  build() {
    Column() {
      Scroll() {
        Column({ space: 14 }) {
          this.headerSection()
          this.filterChips()

          if (this.wide) {
            Row({ space: 16 }) {
              Column() {
                PaperPreview({
                  title: this.doc.title,
                  paperType: this.doc.paperType,
                  sealText: this.doc.sealText,
                  fields: this.visibleFields(),
                  amountCents: this.doc.amountCents,
                  date: this.doc.date,
                  filter: this.filter,
                  imageSrc: this.imageSrc(),
                  pixelMap: this.vaultPixelMap,
                  locked: this.doc.inVault && !this.store.vaultUnlocked,
                  maxImageHeight: 420
                })
              }
              .layoutWeight(5)

              Column({ space: 14 }) {
                this.fieldsSection()
                this.actionBar()
              }
              .layoutWeight(6)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          } else {
            PaperPreview({
              title: this.doc.title,
              paperType: this.doc.paperType,
              sealText: this.doc.sealText,
              fields: this.visibleFields(),
              amountCents: this.doc.amountCents,
              date: this.doc.date,
              filter: this.filter,
              imageSrc: this.imageSrc(),
              pixelMap: this.vaultPixelMap,
              locked: this.doc.inVault && !this.store.vaultUnlocked,
              maxImageHeight: 340
            })
          }

          if (!this.wide) {
            this.fieldsSection()
          }
          this.ocrSection()
          if (!this.wide) {
            this.actionBar()
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 24 })
      }
      .align(Alignment.Top)
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .bindSheet(this.editing, this.fieldEditorSheet(), {
      height: 260,
      dragBar: true,
      showClose: false,
      title: { title: '校对字段' },
      backgroundColor: $r('app.color.bg_elevated'),
      onDisappear: () => {
        this.editing = false;
      }
    })
  }
}

class DetailPlaceholder {
  static build(): ArchiveDoc {
    return {
      id: '', title: '', category: 'other', tags: [], date: '', createdAt: 0, updatedAt: 0,
      paperType: '', sealText: '', fields: [], ocrText: '', amountCents: 0, expiryDate: '',
      inVault: false, duplicate: false, lowConfidenceKey: '', pages: [], checked: false,
      reimbursed: false, source: 'demo'
    };
  }
}
