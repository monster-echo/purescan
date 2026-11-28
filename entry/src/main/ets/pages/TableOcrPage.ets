import { promptAction, router } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import {
  DocType, DocumentScanner, DocumentScannerConfig, DocumentScannerResultCallback, EditTab, FilterId,
  SaveOption, ShootingMode
} from '@kit.VisionKit';
import { AppStore } from '../services/AppStore';
import { FileStore } from '../services/FileStore';
import { PipelineInput, PipelineResult, ScanPipeline } from '../services/ScanPipeline';
import { ShareService } from '../services/ShareService';
import { DocPageMeta, ScanDraft } from '../logic/Model';
import { Layout } from '../common/Layout';
import { HdsGroup } from '../components/HdsGroup';
import { HdsRow } from '../components/HdsRow';
import { ProgressRing } from '../components/ProgressRing';

/** 图片尺寸（给 staging 页元数据填宽高）。 */
interface TableImageSize {
  width: number;
  height: number;
}

/**
 * 表格识别（Beta，路由页 pages/TableOcrPage）。
 *
 * 这个页面解决什么问题：
 *   把纸质表格变成可继续编辑的 Excel。识别与结构还原直接复用系统「文档扫描控件」的
 *   SHEET 模式（Vision Kit 端侧完成，不依赖自研模型），一次只拍一页：
 *   - 用户在系统控件里选「导出 Excel」→ 拿到的 .xlsx 复制进本机 exports/，直接系统分享；
 *   - 用户选「保存 JPG」→ 先把页图落 staging，再走统一的端侧管线（OCR → 抽取）归档为表格文档。
 *
 * 关键交互：
 *   1. 进入页面先看说明与能力清单（系统控件不允许被自定义 UI 遮挡，所以说明放在启动之前）；
 *   2. 点「开始表格识别」→ 全屏交给 DocumentScanner，本页不再盖任何自绘组件；
 *   3. 结果回调 code=200：按 saveType 分流；code=-1（用户取消）直接返回上一页；
 *   4. JPG 归档走 ScanPipeline（categoryHint:'table'），识别进度在自绘加载层里展示。
 *
 * 降级策略：
 *   - 无 SystemCapability.AI.Component.DocScan（模拟器 / PC）：说明页展示不可用提示，
 *     不提供启动按钮，返回上一页；
 *   - JPG 归档时免费版额度已满：提示升级 Pro，不再写库（避免弹出失败写入）；
 *   - 导出 / 归档失败：Toast 提示并清理 staging，页面停在说明页可重试。
 */
@Entry
@ComponentV2
struct TableOcrPage {
  @Local store: AppStore = AppStore.getInstance();
  /** 是否已进入系统表格扫描控件（全屏模式）。 */
  @Local started: boolean = false;
  @Local busy: boolean = false;
  @Local busyLabel: string = '正在准备表格页';
  @Local percent: number = 0;
  /** 最近一次导出的文件名（说明页展示，给用户一个落点）。 */
  @Local lastExportName: string = '';

  private scannerSupported: boolean = false;
  private config: DocumentScannerConfig = {
    supportType: [DocType.SHEET],
    maxShotCount: 1,
    isGallerySupported: true,
    saveOptions: [SaveOption.JPG, SaveOption.EXCEL],
    editTabs: [] as EditTab[],
    defaultFilterId: FilterId.STRENGTHEN,
    defaultShootingMode: ShootingMode.AUTO,
    isShareable: false
  };
  private pipeline: ScanPipeline = new ScanPipeline();

  /** SHEET 扫描结果：code=200 成功、code=-1 取消。 */
  private resultCallback: DocumentScannerResultCallback =
    (code: number, saveType: SaveOption, uris: string[]): void => {
      // 先卸掉系统控件，后续自绘加载层不会遮挡系统 UI
      this.started = false;
      if (code === -1) {
        this.leavePage();
        return;
      }
      if (code !== 200 || uris.length === 0) {
        promptAction.showToast({ message: '未获取到表格图像，请重试' });
        return;
      }
      if (saveType === SaveOption.EXCEL) {
        this.exportExcel(uris[0]).catch((_e: Error) => {
          this.busy = false;
          promptAction.showToast({ message: '表格导出失败，请重试' });
        });
        return;
      }
      // JPG：先 staging 再走端侧抽取管线，最后归档为「表格」文档
      this.archiveJpg(uris).catch((_e: Error) => {
        this.busy = false;
        promptAction.showToast({ message: '表格识别失败，请重试' });
      });
    };

  aboutToAppear(): void {
    this.scannerSupported = this.supportSheetScan();
    this.config = {
      supportType: [DocType.SHEET],
      maxShotCount: 1,
      isGallerySupported: true,
      saveOptions: [SaveOption.JPG, SaveOption.EXCEL],
      editTabs: [] as EditTab[],
      defaultFilterId: FilterId.STRENGTHEN,
      defaultShootingMode: ShootingMode.AUTO,
      isShareable: false
    };
  }

  aboutToDisappear(): void {
    this.pipeline.release().catch(() => {});
  }

  onBackPress(): boolean {
    // 处理（导出 / 归档）中不允许返回，避免中途丢状态
    return this.busy;
  }

  private supportSheetScan(): boolean {
    try {
      return canIUse('SystemCapability.AI.Component.DocScan');
    } catch (_e) {
      return false;
    }
  }

  /** 从图片字节读取宽高（失败时给 A4 默认值，不阻塞识别）。 */
  private async measure(bytes: Uint8Array): Promise<TableImageSize> {
    try {
      const source: image.ImageSource = image.createImageSource(bytes.buffer);
      try {
        const info: image.ImageInfo = await source.getImageInfo();
        return { width: info.size.width, height: info.size.height };
      } finally {
        source.release().catch(() => {});
      }
    } catch (_e) {
      return { width: 1240, height: 1754 };
    }
  }

  /** 外部 URI → staging 页元数据（与 ScanPage 保持同一套落盘方式）。 */
  private async buildStagingPages(files: FileStore, uris: string[],
    sessionId: string): Promise<DocPageMeta[]> {
    const pages: DocPageMeta[] = [];
    for (let i = 0; i < uris.length; i++) {
      this.busyLabel = `正在导入第 ${i + 1} / ${uris.length} 页`;
      const bytes: Uint8Array = await files.readUriBytes(uris[i]);
      const rel: string = await files.saveStaging(sessionId, i, bytes);
      const size: TableImageSize = await this.measure(bytes);
      const meta: DocPageMeta = {
        index: i,
        imagePath: rel,
        thumbPath: rel,
        filter: 'enhance',
        width: size.width,
        height: size.height
      };
      pages.push(meta);
    }
    return pages;
  }

  /** Excel 分支：把控件产出的 .xlsx 复制进本机 exports/，再用系统分享面板导出。 */
  private async exportExcel(uri: string): Promise<void> {
    if (!this.store.isPro()) {
      promptAction.showToast({ message: '免费版仅支持预览表格，导出 .xlsx 需升级净扫 Pro' });
      this.getUIContext().getRouter().pushUrl({ url: 'pages/ProStorePage' }).catch(() => {});
      return;
    }
    this.busy = true;
    this.percent = 45;
    this.busyLabel = '正在导出 .xlsx';
    const fileName = `表格识别_${Date.now()}.xlsx`;
    try {
      const bytes: Uint8Array = await this.store.files.readUriBytes(uri);
      const rel: string = this.store.files.newExportRel(fileName);
      this.store.files.writeBytes(rel, bytes);
      this.lastExportName = fileName;
      this.percent = 100;
      this.busy = false;
      await ShareService.shareFile(
        this.store.getContext(),
        this.store.files.abs(rel),
        '表格识别结果',
        '系统表格识别导出，全程端侧完成，不上云'
      );
      promptAction.showToast({ message: `已导出 ${fileName}` });
    } catch (_e) {
      this.busy = false;
      promptAction.showToast({ message: '表格导出失败，请重试' });
    }
  }

  /** JPG 分支：staging → 端侧管线（OCR/抽取）→ 归档为表格文档。 */
  private async archiveJpg(uris: string[]): Promise<void> {
    if (!this.store.canArchiveMore()) {
      promptAction.showToast({ message: '免费版最多归档 100 份，升级 Pro 可无限归档' });
      return;
    }
    const sessionId = `table_${Date.now()}`;
    this.busy = true;
    this.percent = 0;
    this.busyLabel = '正在准备表格页';
    try {
      const pages: DocPageMeta[] = await this.buildStagingPages(this.store.files, uris, sessionId);
      if (pages.length === 0) {
        this.store.files.clearStaging(sessionId);
        this.busy = false;
        promptAction.showToast({ message: '没有可识别的表格页，请重试' });
        return;
      }
      const input: PipelineInput = {
        pages: pages,
        existingDocs: this.store.docs,
        categoryHint: 'table'
      };
      const result: PipelineResult = await this.pipeline.process(
        this.store.files,
        input,
        (percent: number, label: string): void => {
          this.percent = percent;
          this.busyLabel = label;
        }
      );
      if (!this.store.canArchiveMore()) {
        this.store.files.clearStaging(sessionId);
        this.busy = false;
        promptAction.showToast({ message: '免费版最多归档 100 份，升级 Pro 可无限归档' });
        return;
      }
      const draft: ScanDraft = result.draft;
      draft.category = 'table';
      await this.store.saveDraft(draft);
      this.store.files.clearStaging(sessionId);
      this.busy = false;
      promptAction.showToast({ message: '表格已归档至文档库' });
      this.leavePage();
    } catch (_e) {
      this.store.files.clearStaging(sessionId);
      this.busy = false;
      promptAction.showToast({ message: '表格识别失败，请重试' });
    }
  }

  private startScan(): void {
    if (!this.scannerSupported) {
      promptAction.showToast({ message: '当前设备不支持系统表格识别控件' });
      return;
    }
    this.started = true;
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

  // ---------------- 说明页 UI ----------------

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

      Text('表格识别')
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))

      Text('Beta')
        .fontSize(10)
        .fontColor($r('app.color.brand_primary'))
        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        .borderRadius(6)
        .backgroundColor($r('app.color.brand_tint'))

      Blank()
    }
    .width('100%')
    .height(56)
    .padding({ left: 16, right: 16 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  heroCard() {
    Column({ space: 12 }) {
      Column() {
        Image($r('app.media.ic_cat_table'))
          .width(30)
          .height(30)
          .fillColor($r('app.color.text_primary'))
      }
      .width(60)
      .height(60)
      .borderRadius(18)
      .backgroundColor($r('app.color.fill_subtle'))
      .justifyContent(FlexAlign.Center)

      Text('把纸质表格转成 Excel')
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))

      Text('系统表格扫描控件逐行还原单元格结构，识别与导出全程端侧完成；导出 .xlsx 不上云，也不加任何水印。')
        .fontSize(12.5)
        .lineHeight(19)
        .fontColor($r('app.color.text_secondary'))
        .textAlign(TextAlign.Center)
        .maxLines(4)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 24, bottom: 24 })
    .borderRadius(16)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 0.5, color: $r('app.color.divider') })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  capabilityList() {
    HdsGroup() {
      HdsRow({
        title: '识别方式',
        subtitle: '系统文档扫描控件 · Vision Kit 端侧',
        valueText: '端侧',
        showSymbol: true,
        symbol: $r('sys.symbol.lock'),
        iconTint: $r('app.color.text_secondary')
      })
      HdsRow({
        title: '可导出格式',
        subtitle: '系统控件内选择 JPG 或 Excel',
        valueText: '.xlsx / .jpg',
        showSymbol: true,
        symbol: $r('sys.symbol.rectangle_on_rectangle'),
        iconTint: $r('app.color.text_secondary')
      })
      HdsRow({
        title: '单次页数',
        subtitle: '一张表格一页，多页请分次识别',
        valueText: '1 页',
        showDivider: false,
        showSymbol: true,
        symbol: $r('sys.symbol.textformat'),
        iconTint: $r('app.color.text_secondary')
      })
    }
  }

  @Builder
  introContent() {
    Column({ space: 14 }) {
      this.heroCard()
      this.capabilityList()

      if (this.lastExportName.length > 0) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
            .fontSize(13)
            .fontColor([$r('app.color.semantic_ok')])
          Text(`上次导出：${this.lastExportName}`)
            .fontSize(11.5)
            .fontColor($r('app.color.text_secondary'))
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .padding(10)
        .borderRadius(10)
        .backgroundColor($r('app.color.fill_subtle'))
      }

      if (this.scannerSupported) {
        Button('开始表格识别')
          .width('100%')
          .height(44)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.brand_on'))
          .backgroundColor($r('app.color.brand_primary'))
          .borderRadius(22)
          .onClick(() => this.startScan())

        Text('系统表格识别由 Vision Kit 端侧完成，导出 .xlsx 不上云')
          .fontSize(10.5)
          .fontColor($r('app.color.text_muted'))
          .textAlign(TextAlign.Center)
          .width('100%')
      } else {
        Row({ space: 8 }) {
          Column()
            .width(6)
            .height(6)
            .borderRadius(3)
            .backgroundColor($r('app.color.dot_warn'))
          Text('当前设备不支持系统表格扫描控件（模拟器 / PC 常见），请改用拍照扫描后在文档库中查看。')
            .fontSize(11.5)
            .fontColor($r('app.color.text_secondary'))
            .layoutWeight(1)
            .maxLines(3)
        }
        .width('100%')
        .padding(10)
        .borderRadius(10)
        .backgroundColor($r('app.color.fill_subtle'))

        Button('返回上一页')
          .width('100%')
          .height(44)
          .fontSize(14)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.ctrl_fill'))
          .borderRadius(22)
          .onClick(() => this.leavePage())
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 4, bottom: 24 })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  introLayer() {
    Column() {
      this.topBar()
      Scroll() {
        Row() {
          Column() {
            this.introContent()
          }
          .width('100%')
          .constraintSize({ maxWidth: Layout.contentMax(this.store.currentBreakpoint) })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
      }
      .align(Alignment.Top)
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
  }

  @Builder
  busyLayer() {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.scrim_backdrop'))

      Column({ space: 12 }) {
        ProgressRing({ percent: this.percent, diameter: 64 })
        Text(this.busyLabel)
          .fontSize(12.5)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text('识别与导出全程端侧完成')
          .fontSize(10.5)
          .fontColor($r('app.color.text_muted'))
      }
      .padding({ left: 30, right: 30, top: 20, bottom: 20 })
      .borderRadius(20)
      .backgroundColor($r('app.color.bg_elevated'))
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Stack() {
      if (this.started && this.scannerSupported) {
        // 系统表格扫描控件：全屏独占，不叠加任何自定义 UI
        DocumentScanner({ scannerConfig: this.config, onResult: this.resultCallback })
          .size({ width: '100%', height: '100%' })
      } else {
        this.introLayer()
      }

      if (this.busy) {
        this.busyLayer()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
  }
}
