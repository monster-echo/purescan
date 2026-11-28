import { promptAction, router } from '@kit.ArkUI';
import { picker as filePicker } from '@kit.CoreFileKit';
import { AppStore } from '../services/AppStore';
import { PdfImportResult, PdfImportService } from '../services/PdfImportService';
import { DocPageMeta } from '../logic/Model';
import { Layout } from '../common/Layout';
import { EmptyState } from '../components/EmptyState';
import { ProgressRing } from '../components/ProgressRing';

/**
 * 从 PDF 导入电子发票（路由页 pages/PdfImportPage）。
 *
 * 这个页面解决什么问题：
 *   电子发票绝大多数是 PDF，直接拍照反而会丢精度。这里用 PDF Kit 把每一页渲染成 PNG，
 *   再逐页复制进 staging 作为扫描页 —— 后续复用与拍照扫描完全一致的端侧管线（OCR → 分类 → 抽取），
 *   既不用为 PDF 单独写一套文本解析，也不把文件上传到任何服务。
 *
 * 关键交互：
 *   1. 外部唤起（文件管理器「用净扫打开」/ Index）会把 PDF URI 放在路由参数 uri 里，进页自动转换；
 *   2. 没有 uri 时展示说明 + 「选择 PDF 文件」，走系统 DocumentViewPicker（仅 .pdf）；
 *   3. 转换进度用 ProgressRing + 文案展示；成功后展示缩略图列表 + 「开始识别」跳 ScanProcessPage；
 *   4. 失败时展示 PdfImportService 给出的 error，并提供「重新选择 PDF」与「改用拍照 / 相册」。
 *
 * 降级策略：
 *   - 设备不支持 PDF Kit（canIUse 守护在 Service 内）：直接展示错误文案，引导改用拍照 / 相册；
 *   - 未持有 uri / 用户取消选择：停留在说明页，不产生任何临时文件；
 *   - 未交接给处理页就返回：清理 staging/{sessionId}，避免 PDF 渲染页残留沙箱。
 */
@Entry
@ComponentV2
struct PdfImportPage {
  @Local store: AppStore = AppStore.getInstance();
  /** idle | importing | done | error */
  @Local phase: string = 'idle';
  @Local percent: number = 0;
  @Local progressLabel: string = '正在读取 PDF';
  @Local errorText: string = '';
  @Local pages: DocPageMeta[] = [];
  @Local pageCount: number = 0;
  @Local fileName: string = '';
  @Local pdfUri: string = '';

  private sessionId: string = '';
  /** 已把 staging 页交给 ScanProcessPage：返回本页时不再清理 / 不重复导入。 */
  private handedOff: boolean = false;
  private disposed: boolean = false;

  aboutToAppear(): void {
    const params = router.getParams() as Record<string, string>;
    if (!params) return;
    const value: string = params['uri'];
    const uri: string = value ? value : '';
    if (uri.length === 0) return;
    this.pdfUri = uri;
    this.fileName = this.guessName(uri);
    this.waitStore(0);
  }

  aboutToDisappear(): void {
    this.disposed = true;
  }

  onPageShow(): void {
    if (this.handedOff) {
      // 从处理页回来：本次 PDF 已交接（归档或取消），重置成可重新导入的状态
      this.handedOff = false;
      this.pages = [];
      this.pageCount = 0;
      this.pdfUri = '';
      this.fileName = '';
      this.sessionId = '';
      this.percent = 0;
      this.progressLabel = '正在读取 PDF';
      this.phase = 'idle';
    }
  }

  onBackPress(): boolean {
    // 未交接就离开：清掉本次 PDF 渲染出的 staging 页
    if (!this.handedOff) {
      this.cleanupStaging();
    }
    return false;
  }

  private guessName(uri: string): string {
    const parts: string[] = uri.split('/');
    if (parts.length === 0) return 'PDF 文件';
    const last: string = parts[parts.length - 1];
    return last.length > 0 ? last : 'PDF 文件';
  }

  /** Index / EntryAbility 与 AppStore.init 并行启动：等 store 就绪后再碰 files。 */
  private waitStore(attempt: number): void {
    if (this.disposed) return;
    if (this.store.initialized) {
      this.startImport();
      return;
    }
    if (attempt >= 50) {
      this.phase = 'error';
      this.errorText = '应用尚未就绪，请返回重试';
      return;
    }
    setTimeout(() => {
      this.waitStore(attempt + 1);
    }, 120);
  }

  private startImport(): void {
    if (this.pdfUri.length === 0) {
      this.phase = 'idle';
      return;
    }
    this.doImport().catch((_e: Error) => {
      this.phase = 'error';
      this.errorText = 'PDF 导入失败，请改用图片或拍照导入';
    });
  }

  private async doImport(): Promise<void> {
    this.cleanupStaging();
    this.handedOff = false;
    this.sessionId = `pdf_${Date.now()}`;
    this.phase = 'importing';
    this.percent = 0;
    this.progressLabel = '正在读取 PDF';
    const result: PdfImportResult = await PdfImportService.importPdf(
      this.store.getContext(),
      this.store.files,
      this.pdfUri,
      this.sessionId,
      (percent: number, label: string): void => {
        this.percent = percent;
        this.progressLabel = label;
      }
    );
    if (result.error.length > 0) {
      this.phase = 'error';
      this.errorText = result.error;
      this.cleanupStaging();
      return;
    }
    if (result.pages.length === 0) {
      this.phase = 'error';
      this.errorText = 'PDF 中没有可导入的页面，请确认文件内容后重试';
      this.cleanupStaging();
      return;
    }
    this.pages = result.pages;
    this.pageCount = result.pageCount;
    this.phase = 'done';
  }

  private choosePdf(): void {
    this.pickPdf().catch((_e: Error) => {
      this.phase = 'error';
      this.errorText = '未找到可用的文件选择器，请改用拍照或相册导入';
    });
  }

  private async pickPdf(): Promise<void> {
    const documentPicker: filePicker.DocumentViewPicker = new filePicker.DocumentViewPicker(this.store.getContext());
    const options: filePicker.DocumentSelectOptions = new filePicker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    options.fileSuffixFilters = ['PDF 文档|.pdf'];
    const uris: string[] = await documentPicker.select(options);
    if (uris.length === 0) return;
    this.pdfUri = uris[0];
    this.fileName = this.guessName(uris[0]);
    await this.doImport();
  }

  private startRecognize(): void {
    if (this.pages.length === 0 || this.handedOff) return;
    this.handedOff = true;
    router.pushUrl({
      url: 'pages/ScanProcessPage',
      params: {
        pages: JSON.stringify(this.pages),
        categoryHint: 'invoice',
        sessionId: this.sessionId
      }
    }).catch((_e: Error) => {
      this.handedOff = false;
      promptAction.showToast({ message: '页面跳转失败，请重试' });
    });
  }

  private cleanupStaging(): void {
    if (this.sessionId.length > 0) {
      this.store.files.clearStaging(this.sessionId);
      this.sessionId = '';
    }
  }

  private leavePage(): void {
    try {
      const state = router.getState();
      if (state && state.index > 0) {
        router.back();
        return;
      }
      router.replaceUrl({ url: 'pages/Index' }).catch((_e: Error) => {});
    } catch (_e) {
      router.back();
    }
  }

  // ---------------- UI ----------------

  @Builder
  topBar() {
    Row({ space: 10 }) {
      Column() {
        Image($r('app.media.ic_chevron_left'))
          .width(16)
          .height(16)
          .fillColor($r('app.color.text_primary'))
      }
      .width(36)
      .height(36)
      .borderRadius(18)
      .backgroundColor($r('app.color.ctrl_fill'))
      .justifyContent(FlexAlign.Center)
      .onClick(() => this.leavePage())

      Text('从 PDF 导入')
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))

      Blank()
    }
    .width('100%')
    .height(56)
    .padding({ left: 16, right: 16 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  contentWrap() {
    Row() {
      Column() {
        if (this.phase === 'importing') {
          this.importingView()
        } else if (this.phase === 'done') {
          this.doneView()
        } else if (this.phase === 'error') {
          this.errorView()
        } else {
          this.idleView()
        }
      }
      .width('100%')
      .height('100%')
      .constraintSize({ maxWidth: Layout.contentMax(this.store.currentBreakpoint) })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  idleView() {
    Scroll() {
      Column({ space: 14 }) {
        EmptyState({
          icon: $r('app.media.ic_tool_import'),
          title: '从 PDF 导入电子发票',
          subtitle: '支持标准电子发票 / 合同 PDF：逐页渲染成图片后走端侧识别，PDF 原文不出本机。',
          actionText: '选择 PDF 文件',
          onAction: () => this.choosePdf()
        })

        // 隐私路径说明：只经系统安全选择器临时读取，导入后立刻复制进沙箱
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.lock'))
              .fontSize(13)
              .fontColor([$r('app.color.text_secondary')])
            Text('仅通过系统文件选择器读取，导入后立即复制进应用沙箱')
              .fontSize(11.5)
              .fontColor($r('app.color.text_secondary'))
              .layoutWeight(1)
          }
          .width('100%')

          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.exclamationmark_circle_fill'))
              .fontSize(13)
              .fontColor([$r('app.color.text_muted')])
            Text('PDF Kit 不可用时（部分模拟器）会给出明确提示，可改用拍照 / 相册')
              .fontSize(11.5)
              .fontColor($r('app.color.text_secondary'))
              .layoutWeight(1)
          }
          .width('100%')
        }
        .width('100%')
        .padding(12)
        .borderRadius(12)
        .backgroundColor($r('app.color.fill_subtle'))
        .alignItems(HorizontalAlign.Start)

        Button('改用拍照 / 相册')
          .width('100%')
          .height(42)
          .fontSize(13.5)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.ctrl_fill'))
          .borderRadius(21)
          .onClick(() => this.leavePage())
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 24 })
    }
      .align(Alignment.Top)
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  importingView() {
    Column({ space: 14 }) {
      ProgressRing({ percent: this.percent, diameter: 72 })

      Text(this.progressLabel)
        .fontSize(13)
        .fontColor($r('app.color.text_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      if (this.fileName.length > 0) {
        Text(this.fileName)
          .fontSize(11.5)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: 16, right: 16 })
      }

      Text('PDF 仅在本机渲染与识别，不上传任何服务器')
        .fontSize(10.5)
        .fontColor($r('app.color.text_muted'))
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ left: 24, right: 24, top: 40, bottom: 40 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  thumbnailStrip() {
    Scroll() {
      Row({ space: 10 }) {
        ForEach(this.pages, (page: DocPageMeta, index: number) => {
          Stack({ alignContent: Alignment.BottomEnd }) {
            Image(`file://${this.store.files.abs(page.thumbPath)}`)
              .width(76)
              .height(102)
              .objectFit(ImageFit.Cover)
              .borderRadius(8)
              .backgroundColor($r('app.color.paper_bg'))
              .border({ width: 0.5, color: $r('app.color.divider') })

            Text(`${index + 1}`)
              .fontSize(9.5)
              .fontColor($r('app.color.bg_card'))
              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
              .margin(5)
              .borderRadius(6)
              .backgroundColor($r('app.color.scrim_backdrop'))
          }
        }, (page: DocPageMeta, index: number) => `${index}_${page.imagePath}`)
      }
    }
      .align(Alignment.Top)
    .width('100%')
    .height(104)
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
  }

  @Builder
  doneView() {
    Scroll() {
      Column({ space: 14 }) {
        Row({ space: 10 }) {
          Column() {
            Image($r('app.media.ic_cat_invoice'))
              .width(22)
              .height(22)
              .fillColor($r('app.color.text_primary'))
          }
          .width(44)
          .height(44)
          .borderRadius(12)
          .backgroundColor($r('app.color.fill_subtle'))
          .justifyContent(FlexAlign.Center)

          Column({ space: 2 }) {
            Text(this.fileName.length > 0 ? this.fileName : 'PDF 文件')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(`已转换 ${this.pageCount} 页 · 可继续端侧识别`)
              .fontSize(11.5)
              .fontColor($r('app.color.text_secondary'))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Text('重新选择')
            .fontSize(12)
            .fontColor($r('app.color.brand_primary'))
            .onClick(() => this.choosePdf())
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 12 })
        .borderRadius(16)
        .backgroundColor($r('app.color.bg_card'))
        .border({ width: 0.5, color: $r('app.color.divider') })
        .alignItems(VerticalAlign.Center)

        this.thumbnailStrip()

        Text('开始识别后可在结果面板校对发票号码、金额与分类，再保存归档。')
          .fontSize(11.5)
          .fontColor($r('app.color.text_secondary'))

        Button('开始识别')
          .width('100%')
          .height(44)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.brand_on'))
          .backgroundColor($r('app.color.brand_primary'))
          .borderRadius(22)
          .onClick(() => this.startRecognize())

        Text('逐页渲染与识别全程端侧完成，PDF 原文不上云')
          .fontSize(10.5)
          .fontColor($r('app.color.text_muted'))
          .textAlign(TextAlign.Center)
          .width('100%')
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 24 })
      .alignItems(HorizontalAlign.Start)
    }
      .align(Alignment.Top)
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  errorView() {
    Scroll() {
      Column({ space: 14 }) {
        Column({ space: 12 }) {
          Column() {
            SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
              .fontSize(26)
              .fontColor([$r('app.color.dot_warn')])
          }
          .width(56)
          .height(56)
          .borderRadius(28)
          .backgroundColor($r('app.color.fill_subtle'))
          .justifyContent(FlexAlign.Center)

          Text('PDF 导入失败')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))

          Text(this.errorText.length > 0 ? this.errorText : 'PDF 无法解析，请改用图片或拍照导入')
            .fontSize(12.5)
            .lineHeight(19)
            .fontColor($r('app.color.text_secondary'))
            .textAlign(TextAlign.Center)
            .maxLines(4)
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 26, bottom: 26 })
        .borderRadius(16)
        .backgroundColor($r('app.color.bg_card'))
        .border({ width: 0.5, color: $r('app.color.divider') })
        .alignItems(HorizontalAlign.Center)

        Row({ space: 10 }) {
          Button('重新选择 PDF')
            .layoutWeight(1)
            .height(44)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.brand_on'))
            .backgroundColor($r('app.color.brand_primary'))
            .borderRadius(22)
            .onClick(() => this.choosePdf())

          Button('改用拍照 / 相册')
            .layoutWeight(1)
            .height(44)
            .fontSize(13.5)
            .fontColor($r('app.color.text_primary'))
            .backgroundColor($r('app.color.ctrl_fill'))
            .borderRadius(22)
            .onClick(() => this.leavePage())
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 20, bottom: 24 })
      .alignItems(HorizontalAlign.Center)
    }
      .align(Alignment.Top)
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  build() {
    Column() {
      this.topBar()
      this.contentWrap()
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
  }
}
