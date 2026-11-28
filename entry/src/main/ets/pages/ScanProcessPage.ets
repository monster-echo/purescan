import { curves, promptAction, router } from '@kit.ArkUI';
import { AppStore } from '../services/AppStore';
import { PipelineInput, PipelineResult, ScanPipeline } from '../services/ScanPipeline';
import { DocCategory, DocPageMeta, ExtractedField, ScanDraft, cloneField } from '../logic/Model';
import { normalizeDate, parseAmountToCents, todayString } from '../logic/Format';
import { ProgressRing } from '../components/ProgressRing';
import { SubHeader } from '../components/SubHeader';

/** 结果面板里的分类胶囊。 */
interface CategoryPill {
  category: DocCategory;
  label: string;
}

/** 手动补充字段的可选项。 */
interface FieldOption {
  key: string;
  label: string;
}

/**
 * 端侧处理画布 + 结果面板（路由页 pages/ScanProcessPage，设计文档 5.3-2 核心画布）。
 *
 * 这个页面解决什么问题：
 *   扫描页（或 PDF 导入页）把 staging 页图交过来后，这里跑端侧管线（OCR → 分类 → 字段抽取 → 查重），
 *   过程中用「绿框吸附 + 白光扫过 + 圆环增长」把不可见的计算变成可感知的物理动作；
 *   结束后从底部滑出白色结果面板，让用户校对字段、改分类、看重复票号，最后保存归档。
 *
 * 关键交互：
 *   1. aboutToAppear 解析路由参数 pages/categoryHint/sessionId，创建 ScanPipeline 并 process；
 *   2. 处理中：深色全屏 + 顶部「端侧处理中」锁标 + 中间第一页纸 + 底部 ProgressRing 文案；
 *   3. 结果态：底部 28 圆角白色面板 —— 标题 / 可编辑字段（低置信 6px 琥珀点）/ 6 个分类胶囊 /
 *      重复票号红点提示 / 到期日（合同、证件）/ 保存归档 + 重拍；
 *   4. OCR 不可用（result.ocrOk=false）时顶部提示条 + 允许手动补字段，默认分类回落到入口提示或发票；
 *   5. 免费版归档到 100 份后不再写入，只提示升级 Pro（可跳 ProStorePage），仍允许查看与校对结果。
 *
 * 降级策略：
 *   - OCR 不支持的设备：管线仍返回可手动编辑的草稿，页面顶部提示「可手动填写字段」；
 *   - 处理异常：进入错误态，可重试或返回重拍；
 *   - 取消 / 重拍 / 保存成功后统一清 staging/{sessionId}，避免临时页堆积。
 */
@Entry
@ComponentV2
struct ScanProcessPage {
  @Local store: AppStore = AppStore.getInstance();
  /** processing | result | error */
  @Local phase: string = 'processing';
  @Local percent: number = 0;
  @Local progressLabel: string = '正在端侧校正页面';
  @Local errorText: string = '端侧处理失败，请重试';
  @Local busy: boolean = false;
  /** 处理结果面板是否已就位（配合 .translate/.animation 做底部滑出）。 */
  @Local panelShown: boolean = false;

  // 路由参数
  @Local pages: DocPageMeta[] = [];
  @Local categoryHint: DocCategory | '' = '';
  @Local sessionId: string = '';

  // 草稿的界面镜像（逐项 @Local，避免依赖未观察对象内部字段）
  @Local category: DocCategory = 'invoice';
  @Local title: string = '';
  @Local paperType: string = '';
  @Local sealText: string = '';
  @Local dateText: string = '';
  @Local amountCents: number = 0;
  @Local expiryDate: string = '';
  @Local fields: ExtractedField[] = [];
  @Local duplicate: boolean = false;
  @Local lowConfidenceKey: string = '';
  @Local ocrText: string = '';
  @Local ocrOk: boolean = true;
  @Local notice: string = '';

  // 行内校对状态
  @Local editingKey: string = '';
  @Local editingValue: string = '';

  // 动效
  @Local snapped: boolean = false;
  @Local beamOn: boolean = false;
  @Local saved: boolean = false;

  private pipeline: ScanPipeline = new ScanPipeline();
  private readonly categoryPills: CategoryPill[] = [
    { category: 'invoice', label: '发票' },
    { category: 'contract', label: '合同' },
    { category: 'vault', label: '证件' },
    { category: 'receipt', label: '收据' },
    { category: 'table', label: '表格' },
    { category: 'other', label: '其他' }
  ];

  aboutToAppear(): void {
    this.parseRoute();
    if (this.pages.length === 0) {
      this.phase = 'error';
      this.errorText = '没有可处理的扫描页，请返回重新拍摄';
      return;
    }
    this.replayAnimations();
    this.processPages().catch((_e: Error) => {
      this.phase = 'error';
      this.errorText = '端侧处理失败，请返回重拍或点击重新处理';
    });
  }

  aboutToDisappear(): void {
    this.pipeline.release().catch(() => {});
  }

  onBackPress(): boolean {
    // 系统返回 / 侧滑返回：未保存时清掉本次 staging
    if (!this.saved) {
      this.cleanupStaging();
    }
    return false;
  }

  // ---------------- 路由参数 ----------------

  private paramOf(params: Record<string, string>, key: string): string {
    const value: string = params[key];
    return value ? value : '';
  }

  private parseCategory(raw: string): DocCategory | '' {
    if (raw === 'invoice') return 'invoice';
    if (raw === 'contract') return 'contract';
    if (raw === 'vault') return 'vault';
    if (raw === 'receipt') return 'receipt';
    if (raw === 'table') return 'table';
    if (raw === 'other') return 'other';
    return '';
  }

  private parseRoute(): void {
    const params = router.getParams() as Record<string, string>;
    if (!params) return;
    const rawPages: string = this.paramOf(params, 'pages');
    const rawHint: string = this.paramOf(params, 'categoryHint');
    const rawSession: string = this.paramOf(params, 'sessionId');
    this.categoryHint = this.parseCategory(rawHint);
    this.sessionId = rawSession;
    if (rawPages.length > 0) {
      try {
        const parsed = JSON.parse(rawPages) as DocPageMeta[];
        // 参数来自路由跳转方（ScanPage / PdfImportPage / Index），这里只做最小健壮性校验
        if (parsed && parsed.length > 0) {
          this.pages = parsed;
        }
      } catch (_e) {
        // 参数损坏：交给空页错误态处理
      }
    }
    // 兼容没带 sessionId 的调用方：从 staging/{id}/page_n.jpg 反解
    if (this.sessionId.length === 0 && this.pages.length > 0) {
      const parts: string[] = this.pages[0].imagePath.split('/');
      if (parts.length >= 3 && parts[0] === 'staging') {
        this.sessionId = parts[1];
      }
    }
  }

  // ---------------- 端侧管线 ----------------

  private async processPages(): Promise<void> {
    this.phase = 'processing';
    this.percent = 0;
    this.progressLabel = '正在端侧校正页面';
    this.panelShown = false;
    const input: PipelineInput = {
      pages: this.pages,
      existingDocs: this.store.docs
    };
    const hint: DocCategory | '' = this.categoryHint;
    if (hint !== '') {
      input.categoryHint = hint as DocCategory;
    }
    const result: PipelineResult = await this.pipeline.process(
      this.store.files,
      input,
      (percent: number, label: string): void => {
        this.percent = percent;
        this.progressLabel = label;
      }
    );
    this.applyResult(result);
  }

  private applyResult(result: PipelineResult): void {
    const draft: ScanDraft = result.draft;
    this.category = draft.category;
    this.title = draft.title;
    this.paperType = draft.paperType;
    this.sealText = draft.sealText;
    this.dateText = draft.date;
    this.amountCents = draft.amountCents;
    this.expiryDate = draft.expiryDate;
    this.fields = draft.fields;
    this.duplicate = draft.duplicate;
    this.lowConfidenceKey = draft.lowConfidenceKey;
    this.ocrText = draft.ocrText;
    this.ocrOk = result.ocrOk;
    this.notice = result.notice;
    // OCR 不可用时的兜底分类：优先沿用入口模式，其次按「发票」兜底
    if (!result.ocrOk) {
      const hint: DocCategory | '' = this.categoryHint;
      if (hint !== '') {
        this.category = hint as DocCategory;
      } else if (this.category === 'other') {
        this.category = 'invoice';
      }
    }
    this.phase = 'result';
    // 下一帧再置位，让底部面板的 translate 产生滑入动画
    setTimeout(() => {
      this.panelShown = true;
    }, 30);
  }

  /** 重放「绿框吸附 + 白光扫过」动效（处理中的物理反馈）。 */
  private replayAnimations(): void {
    this.snapped = false;
    this.beamOn = false;
    setTimeout(() => {
      this.snapped = true;
    }, 200);
    setTimeout(() => {
      this.beamOn = true;
    }, 320);
  }

  /** 第一页 staging 图的 file:// URI（处理中和结果态都用它做纸张预览）。 */
  private firstPageUri(): string {
    if (this.pages.length === 0) return '';
    return `file://${this.store.files.abs(this.pages[0].imagePath)}`;
  }

  private previewWidth(): number {
    const width: number = this.store.windowWidthVp > 0 ? this.store.windowWidthVp : 360;
    const height: number = this.store.windowHeightVp > 0 ? this.store.windowHeightVp : 780;
    const byWidth = Math.min(252, width - 128);
    const byHeight = (height - 340) / 1.33;
    return Math.round(Math.max(132, Math.min(byWidth, byHeight)));
  }

  private previewHeight(): number {
    return Math.round(this.previewWidth() * 1.33);
  }

  // ---------------- 结果面板数据 ----------------

  private categoryLabelOf(category: DocCategory): string {
    for (let i = 0; i < this.categoryPills.length; i++) {
      if (this.categoryPills[i].category === category) return this.categoryPills[i].label;
    }
    return '其他';
  }

  private headline(): string {
    if (this.paperType.length > 0) return this.paperType;
    return `${this.categoryLabelOf(this.category)}扫描件`;
  }

  private subhead(): string {
    const status: string = this.ocrOk ? '已自动识别' : '待手动补充';
    return `${status} · ${this.categoryLabelOf(this.category)} · ${this.visibleFields().length} 个字段`;
  }

  private visibleFields(): ExtractedField[] {
    return this.fields.filter((field: ExtractedField) => field.key !== 'expiryDate');
  }

  private isLowField(field: ExtractedField): boolean {
    return field.confidence < 0.85 || field.key === this.lowConfidenceKey;
  }

  private showExpiryRow(): boolean {
    return this.category === 'contract' || this.category === 'vault';
  }

  private addOptions(): FieldOption[] {
    let pool: FieldOption[] = [];
    if (this.category === 'invoice') {
      pool = [
        { key: 'invoiceNumber', label: '发票号码' },
        { key: 'sellerName', label: '销方名称' },
        { key: 'totalAmount', label: '价税合计' },
        { key: 'buyerTaxId', label: '购方税号' }
      ];
    } else if (this.category === 'contract') {
      pool = [
        { key: 'partyA', label: '甲方' },
        { key: 'partyB', label: '乙方' },
        { key: 'signDate', label: '签署日期' }
      ];
    } else if (this.category === 'vault') {
      pool = [
        { key: 'holder', label: '姓名' },
        { key: 'idNumber', label: '证件号码' },
        { key: 'authority', label: '签发机关' }
      ];
    } else if (this.category === 'receipt') {
      pool = [
        { key: 'totalAmount', label: '合计金额' },
        { key: 'date', label: '日期' }
      ];
    } else if (this.category === 'table') {
      pool = [{ key: 'totalAmount', label: '合计金额' }];
    } else {
      pool = [
        { key: 'docType', label: '文档类型' },
        { key: 'date', label: '日期' }
      ];
    }
    return pool.filter((option: FieldOption) => {
      return !this.fields.some((field: ExtractedField) => field.key === option.key && field.value.length > 0);
    });
  }

  // ---------------- 行内校对 ----------------

  private beginEdit(key: string, value: string): void {
    this.editingKey = key;
    this.editingValue = value;
  }

  private cancelEdit(): void {
    this.editingKey = '';
    this.editingValue = '';
  }

  private confirmEdit(): void {
    const key: string = this.editingKey;
    if (key.length === 0) return;
    const value: string = this.editingValue.trim();
    if (key === '__title__') {
      if (value.length > 0) this.title = value;
    } else if (key === '__expiry__') {
      if (value.length === 0) {
        this.expiryDate = '';
      } else {
        const normalized: string = normalizeDate(value);
        if (normalized.length === 0) {
          promptAction.showToast({ message: '日期格式应为 YYYY-MM-DD' });
          return;
        }
        this.expiryDate = normalized;
      }
    } else {
      this.fields = this.fields.map((field: ExtractedField) => {
        if (field.key !== key) return field;
        const copy: ExtractedField = cloneField(field);
        copy.value = value;
        copy.edited = true;
        copy.confidence = 1;
        return copy;
      });
      if (this.lowConfidenceKey === key) {
        this.lowConfidenceKey = '';
      }
    }
    this.cancelEdit();
  }

  private addField(option: FieldOption): void {
    const exists: boolean = this.fields.some((field: ExtractedField) => field.key === option.key);
    if (!exists) {
      const created: ExtractedField = {
        key: option.key,
        label: option.label,
        value: '',
        confidence: 0.5,
        edited: false
      };
      this.fields = this.fields.concat([created]);
    }
    this.beginEdit(option.key, '');
  }

  private selectCategory(category: DocCategory): void {
    this.category = category;
    // 只有合同 / 证件有到期语义：切走时清空到期日并结束校对
    if (category !== 'contract' && category !== 'vault') {
      this.expiryDate = '';
      if (this.editingKey === '__expiry__') {
        this.cancelEdit();
      }
    }
  }

  // ---------------- 保存 / 取消 ----------------

  private titleForSave(): string {
    const trimmed: string = this.title.trim();
    if (trimmed.length > 0) return trimmed;
    if (this.paperType.length > 0) return this.paperType;
    return '扫描文档';
  }

  /** 金额以「价税合计 / 合计金额」字段为准，避免用户校对后金额还是旧值。 */
  private amountForSave(): number {
    for (let i = 0; i < this.fields.length; i++) {
      const field: ExtractedField = this.fields[i];
      if (field.key !== 'totalAmount') continue;
      const cents: number = parseAmountToCents(field.value);
      if (cents > 0) return cents;
    }
    return this.amountCents;
  }

  /** 业务日期优先取校对后的开票/签署日期字段，其次用管线给的日期。 */
  private dateForSave(): string {
    for (let i = 0; i < this.fields.length; i++) {
      const field: ExtractedField = this.fields[i];
      if (field.key !== 'issueDate' && field.key !== 'signDate' && field.key !== 'date') continue;
      const normalized: string = normalizeDate(field.value);
      if (normalized.length > 0) return normalized;
    }
    const normalized: string = normalizeDate(this.dateText);
    return normalized.length > 0 ? normalized : todayString();
  }

  private fieldsForSave(): ExtractedField[] {
    const out: ExtractedField[] = [];
    for (let i = 0; i < this.fields.length; i++) {
      const field: ExtractedField = this.fields[i];
      if (field.key === 'expiryDate') {
        if (this.expiryDate.length > 0) {
          const copy: ExtractedField = cloneField(field);
          copy.value = this.expiryDate;
          out.push(copy);
        }
        continue;
      }
      // 用户手动补了字段却没有填值：不落库，避免详情页出现一堆空行
      if (field.value.trim().length === 0 && field.edited) continue;
      out.push(field);
    }
    return out;
  }

  private recomputeLowConfidenceKey(): string {
    if (this.lowConfidenceKey.length > 0) {
      const stillLow: boolean = this.fields.some((field: ExtractedField) => {
        return field.key === this.lowConfidenceKey && !field.edited && field.confidence < 0.85;
      });
      if (stillLow) return this.lowConfidenceKey;
    }
    for (let i = 0; i < this.fields.length; i++) {
      const field: ExtractedField = this.fields[i];
      if (!field.edited && field.confidence < 0.85) return field.key;
    }
    return '';
  }

  private saveDoc(): void {
    this.doSave().catch((_e: Error) => {
      this.busy = false;
      promptAction.showToast({ message: '保存失败，请重试' });
    });
  }

  private async doSave(): Promise<void> {
    if (this.busy) return;
    if (!this.store.canArchiveMore()) {
      promptAction.showToast({ message: '免费版最多归档 100 份，升级 Pro 可无限归档' });
      return;
    }
    this.busy = true;
    const draft: ScanDraft = {
      category: this.category,
      title: this.titleForSave(),
      paperType: this.paperType,
      sealText: this.sealText,
      date: this.dateForSave(),
      amountCents: this.amountForSave(),
      expiryDate: this.expiryDate,
      fields: this.fieldsForSave(),
      ocrText: this.ocrText,
      pages: this.pages,
      duplicate: this.duplicate,
      lowConfidenceKey: this.recomputeLowConfidenceKey(),
      source: 'scan'
    };
    try {
      await this.store.saveDraft(draft);
      this.saved = true;
      this.cleanupStaging();
      promptAction.showToast({ message: '已归档至文档库' });
      this.leavePage();
    } finally {
      this.busy = false;
    }
  }

  private cleanupStaging(): void {
    if (this.sessionId.length > 0) {
      this.store.files.clearStaging(this.sessionId);
    }
  }

  private retake(): void {
    if (!this.saved) {
      this.cleanupStaging();
    }
    this.leavePage();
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

  private retryProcess(): void {
    if (this.pages.length === 0) {
      this.leavePage();
      return;
    }
    this.replayAnimations();
    this.processPages().catch((_e: Error) => {
      this.phase = 'error';
      this.errorText = '端侧处理失败，请返回重拍';
    });
  }

  private openPro(): void {
    router.pushUrl({ url: 'pages/ProStorePage' }).catch((_e: Error) => {});
  }

  // ---------------- 处理中画布 ----------------

  @Builder
  processTopBar() {
    Row() {
      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.lock'))
          .fontSize(13)
          .fontColor([$r('app.color.paper_bg')])
        Text('端侧处理中')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.paper_bg'))
      }

      Blank()

      Text('不上云 · 不留痕')
        .fontSize(10.5)
        .fontColor($r('app.color.paper_muted'))
    }
    .width('100%')
    .height(48)
    .padding({ left: 16, right: 16 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  previewFrame() {
    Stack() {
      Column()
        .width(18)
        .height(18)
        .border({ width: { top: 3, left: 3 }, color: $r('app.color.scan_edge') })
        .borderRadius({ topLeft: 5 })
        .position({ x: -3, y: -3 })
      Column()
        .width(18)
        .height(18)
        .border({ width: { top: 3, right: 3 }, color: $r('app.color.scan_edge') })
        .borderRadius({ topRight: 5 })
        .position({ x: this.previewWidth() - 15, y: -3 })
      Column()
        .width(18)
        .height(18)
        .border({ width: { bottom: 3, left: 3 }, color: $r('app.color.scan_edge') })
        .borderRadius({ bottomLeft: 5 })
        .position({ x: -3, y: this.previewHeight() - 15 })
      Column()
        .width(18)
        .height(18)
        .border({ width: { bottom: 3, right: 3 }, color: $r('app.color.scan_edge') })
        .borderRadius({ bottomRight: 5 })
        .position({ x: this.previewWidth() - 15, y: this.previewHeight() - 15 })
    }
    .width(this.previewWidth())
    .height(this.previewHeight())
    .scale({ x: this.snapped ? 1 : 1.06, y: this.snapped ? 1 : 1.06 })
    .opacity(this.snapped ? 1 : 0)
    .animation({ duration: 480, curve: curves.springCurve(0, 1, 328, 34) })
  }

  @Builder
  processPreview() {
    Stack() {
      Image(this.firstPageUri())
        .width(this.previewWidth())
        .height(this.previewHeight())
        .objectFit(ImageFit.Contain)
        .borderRadius(6)
        .backgroundColor($r('app.color.paper_bg'))
        .shadow({ radius: 26, color: 'rgba(0, 0, 0, 0.55)', offsetX: 10, offsetY: 16 })

      // 白光扫过
      Column()
        .width(this.previewWidth())
        .height(Math.max(24, this.previewHeight() * 0.3))
        .backgroundColor($r('app.color.scan_beam'))
        .opacity(this.beamOn ? 0.45 : 0)
        .blur(16)
        .position({ x: 0, y: 0 })
        .translate({ y: this.beamOn ? this.previewHeight() * 0.7 : -this.previewHeight() * 0.3 })
        .animation({
          duration: 680,
          curve: Curve.EaseInOut,
          iterations: -1,
          playMode: PlayMode.Alternate
        })

      this.previewFrame()
    }
    .width(this.previewWidth())
    .height(this.previewHeight())
  }

  @Builder
  progressCard() {
    Column({ space: 10 }) {
      ProgressRing({ percent: this.percent, diameter: 64 })

      Text(this.progressLabel)
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      Row({ space: 6 }) {
        Column().width(5).height(5).borderRadius(2.5).backgroundColor($r('app.color.dot_warn'))
        Text('识别 · 分类 · 抽取字段')
          .fontSize(10.5)
          .fontColor($r('app.color.text_muted'))
      }
    }
    .padding({ left: 26, right: 26, top: 16, bottom: 16 })
    .borderRadius(20)
    .backgroundColor($r('app.color.bg_glass'))
  }

  @Builder
  processingLayer() {
    Column() {
      Row()
        .width('100%')
        .height(this.store.safeTopVp)
      this.processTopBar()

      Column({ space: 16 }) {
        this.processPreview()
        Text('正在校正纸张边缘、去阴影并识别文字')
          .fontSize(11)
          .fontColor($r('app.color.paper_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)

      Column() {
        this.progressCard()
      }
      .width('100%')
      .padding({ bottom: 30 })
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height('100%')
  }

  // ---------------- 错误态 ----------------

  @Builder
  errorLayer() {
    Column({ space: 14 }) {
      SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
        .fontSize(34)
        .fontColor([$r('app.color.dot_warn')])

      Text(this.errorText)
        .fontSize(13)
        .fontColor($r('app.color.paper_bg'))
        .textAlign(TextAlign.Center)
        .padding({ left: 32, right: 32 })

      Row({ space: 12 }) {
        Button('返回重拍')
          .height(40)
          .fontSize(13.5)
          .fontColor($r('app.color.paper_bg'))
          .backgroundColor($r('app.color.scan_edge_tint'))
          .borderRadius(20)
          .padding({ left: 20, right: 20 })
          .onClick(() => this.retake())

        Button('重新处理')
          .height(40)
          .fontSize(13.5)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.scan_ink'))
          .backgroundColor($r('app.color.paper_bg'))
          .borderRadius(20)
          .padding({ left: 20, right: 20 })
          .onClick(() => this.retryProcess())
      }
      .margin({ top: 6 })
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.store.safeTopVp, bottom: this.store.safeBottomVp })
    .justifyContent(FlexAlign.Center)
  }

  // ---------------- 结果态：顶部纸张 + 底部面板 ----------------

  @Builder
  resultCanvas() {
    Column() {
      Row()
        .width('100%')
        .height(this.store.safeTopVp)
      Row() {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
            .fontSize(13)
            .fontColor([$r('app.color.semantic_ok')])
          Text('端侧识别完成')
            .fontSize(12)
            .fontColor($r('app.color.paper_bg'))
        }

        Blank()

        Text('校对后保存归档')
          .fontSize(10.5)
          .fontColor($r('app.color.paper_muted'))
      }
      .width('100%')
      .height(44)
      .padding({ left: 16, right: 16 })
      .alignItems(VerticalAlign.Center)

      Column() {
        Image(this.firstPageUri())
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Contain)
          .borderRadius(6)
      }
      .width('100%')
      .height('22%')
      .padding({ left: 24, right: 24 })
      .justifyContent(FlexAlign.Center)

      Blank()
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  noticeBar() {
    Row({ space: 8 }) {
      Column()
        .width(6)
        .height(6)
        .borderRadius(3)
        .backgroundColor($r('app.color.dot_warn'))
      Text(this.notice.length > 0
        ? this.notice
        : '当前设备未返回可识别文字，可手动填写字段')
        .fontSize(11.5)
        .fontColor($r('app.color.text_secondary'))
        .layoutWeight(1)
        .maxLines(3)
    }
    .width('100%')
    .padding(10)
    .borderRadius(10)
    .backgroundColor($r('app.color.fill_subtle'))
  }

  @Builder
  duplicateBar() {
    Row({ space: 8 }) {
      Column()
        .width(6)
        .height(6)
        .borderRadius(3)
        .backgroundColor($r('app.color.semantic_danger'))
      Text('检测到重复发票号码，保存后将默认不勾选报销')
        .fontSize(11.5)
        .fontColor($r('app.color.text_secondary'))
        .layoutWeight(1)
        .maxLines(2)
    }
    .width('100%')
    .padding(10)
    .borderRadius(10)
    .backgroundColor($r('app.color.fill_subtle'))
  }

  @Builder
  limitBar() {
    Row({ space: 8 }) {
      Column()
        .width(6)
        .height(6)
        .borderRadius(3)
        .backgroundColor($r('app.color.semantic_danger'))
      Text('免费版归档已达上限，保存前请升级 Pro')
        .fontSize(11.5)
        .fontColor($r('app.color.text_secondary'))
        .layoutWeight(1)
        .maxLines(2)
      Text('去升级')
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.brand_primary'))
        .padding({ left: 6 })
        .onClick(() => this.openPro())
    }
    .width('100%')
    .padding(10)
    .borderRadius(10)
    .backgroundColor($r('app.color.fill_subtle'))
  }

  @Builder
  titleRow() {
    Column() {
      Row({ space: 8 }) {
        Text('文档标题')
          .fontSize(13)
          .fontColor($r('app.color.text_secondary'))
          .width(86)

        if (this.editingKey === '__title__') {
          TextInput({ text: this.editingValue })
            .layoutWeight(1)
            .height(30)
            .padding({ left: 8, right: 8 })
            .fontSize(13)
            .fontColor($r('app.color.text_primary'))
            .backgroundColor($r('app.color.bg_input'))
            .borderRadius(8)
            .caretColor($r('app.color.brand_primary'))
            .onChange((value: string) => {
              this.editingValue = value;
            })
            .onSubmit(() => this.confirmEdit())

          SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
            .fontSize(20)
            .fontColor([$r('app.color.semantic_ok')])
            .onClick(() => this.confirmEdit())
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([$r('app.color.text_muted')])
            .onClick(() => this.cancelEdit())
        } else {
          Text(this.title.length > 0 ? this.title : '待补充')
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.title.length > 0
              ? $r('app.color.text_primary') : $r('app.color.text_muted'))
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .onClick(() => this.beginEdit('__title__', this.title))

          Image($r('app.media.ic_chevron_right'))
            .width(16)
            .height(16)
            .fillColor($r('app.color.text_muted'))
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 46 })
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      Divider()
        .color($r('app.color.divider'))
        .margin({ left: 16 })
    }
    .width('100%')
  }

  @Builder
  fieldRow(field: ExtractedField, isLast: boolean) {
    Column() {
      Row({ space: 8 }) {
        if (this.isLowField(field)) {
          Column()
            .width(6)
            .height(6)
            .borderRadius(3)
            .backgroundColor($r('app.color.dot_warn'))
        }

        Text(field.label)
          .fontSize(13)
          .fontColor($r('app.color.text_secondary'))
          .width(86)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .onClick(() => this.beginEdit(field.key, field.value))

        if (this.editingKey === field.key) {
          TextInput({ text: this.editingValue })
            .layoutWeight(1)
            .height(30)
            .padding({ left: 8, right: 8 })
            .fontSize(13)
            .fontColor($r('app.color.text_primary'))
            .backgroundColor($r('app.color.bg_input'))
            .borderRadius(8)
            .caretColor($r('app.color.brand_primary'))
            .onChange((value: string) => {
              this.editingValue = value;
            })
            .onSubmit(() => this.confirmEdit())

          SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
            .fontSize(20)
            .fontColor([$r('app.color.semantic_ok')])
            .onClick(() => this.confirmEdit())
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([$r('app.color.text_muted')])
            .onClick(() => this.cancelEdit())
        } else {
          Text(field.value.length > 0 ? field.value : '待补充')
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(field.value.length > 0
              ? $r('app.color.text_primary') : $r('app.color.text_muted'))
            .layoutWeight(1)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .onClick(() => this.beginEdit(field.key, field.value))

          Image($r('app.media.ic_chevron_right'))
            .width(16)
            .height(16)
            .fillColor($r('app.color.text_muted'))
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 46 })
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      if (!isLast) {
        Divider()
          .color($r('app.color.divider'))
          .margin({ left: 16 })
      }
    }
    .width('100%')
  }

  @Builder
  expiryRow(isLast: boolean) {
    Column() {
      Row({ space: 8 }) {
        Text('到期日')
          .fontSize(13)
          .fontColor($r('app.color.text_secondary'))
          .width(86)

        if (this.editingKey === '__expiry__') {
          TextInput({ text: this.editingValue, placeholder: 'YYYY-MM-DD' })
            .layoutWeight(1)
            .height(30)
            .padding({ left: 8, right: 8 })
            .fontSize(13)
            .fontColor($r('app.color.text_primary'))
            .placeholderColor($r('app.color.text_muted'))
            .backgroundColor($r('app.color.bg_input'))
            .borderRadius(8)
            .caretColor($r('app.color.brand_primary'))
            .onChange((value: string) => {
              this.editingValue = value;
            })
            .onSubmit(() => this.confirmEdit())

          SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
            .fontSize(20)
            .fontColor([$r('app.color.semantic_ok')])
            .onClick(() => this.confirmEdit())
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([$r('app.color.text_muted')])
            .onClick(() => this.cancelEdit())
        } else {
          Text(this.expiryDate.length > 0 ? this.expiryDate : '未设置')
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.expiryDate.length > 0
              ? $r('app.color.text_primary') : $r('app.color.text_muted'))
            .layoutWeight(1)
            .onClick(() => this.beginEdit('__expiry__', this.expiryDate))

          Image($r('app.media.ic_chevron_right'))
            .width(16)
            .height(16)
            .fillColor($r('app.color.text_muted'))
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 46 })
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      if (!isLast) {
        Divider()
          .color($r('app.color.divider'))
          .margin({ left: 16 })
      }
    }
    .width('100%')
  }

  @Builder
  addFieldChips() {
    Column({ space: 6 }) {
      if (this.addOptions().length > 0) {
        Text('补充字段')
          .fontSize(11)
          .fontColor($r('app.color.text_muted'))
          .width('100%')

        Scroll() {
          Row({ space: 8 }) {
            ForEach(this.addOptions(), (option: FieldOption) => {
              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(12)
                  .fontColor([$r('app.color.brand_primary')])
                Text(option.label)
                  .fontSize(12)
                  .fontColor($r('app.color.brand_primary'))
              }
              .height(28)
              .padding({ left: 10, right: 10 })
              .borderRadius(14)
              .backgroundColor($r('app.color.brand_tint'))
              .onClick(() => this.addField(option))
            }, (option: FieldOption) => option.key)
          }
        }
      .align(Alignment.Top)
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
        .height(30)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  categoryPicker() {
    Scroll() {
      Row({ space: 8 }) {
        ForEach(this.categoryPills, (item: CategoryPill) => {
          Row({ space: 4 }) {
            if (this.category === item.category) {
              SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                .fontSize(12)
                .fontColor([$r('app.color.brand_primary')])
            }
            Text(item.label)
              .fontSize(12.5)
              .fontWeight(this.category === item.category ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.category === item.category
                ? $r('app.color.brand_primary') : $r('app.color.text_secondary'))
          }
          .height(30)
          .padding({ left: 12, right: 12 })
          .borderRadius(15)
          .backgroundColor(this.category === item.category
            ? $r('app.color.brand_tint') : $r('app.color.ctrl_fill'))
          .border({
            width: 0.5,
            color: this.category === item.category
              ? $r('app.color.brand_primary') : Color.Transparent
          })
          .onClick(() => this.selectCategory(item.category))
        }, (item: CategoryPill) => item.category)
      }
    }
      .align(Alignment.Top)
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
    .height(30)
  }

  @Builder
  fieldGroup() {
    Column() {
      this.titleRow()

      ForEach(this.visibleFields(), (field: ExtractedField, index: number) => {
        this.fieldRow(field, index === this.visibleFields().length - 1 && !this.showExpiryRow())
      }, (field: ExtractedField, index: number) => `${index}_${field.key}`)

      if (this.visibleFields().length === 0 && !this.showExpiryRow()) {
        Text('未抽取到字段，可在下方「补充字段」手动填写')
          .fontSize(12)
          .fontColor($r('app.color.text_muted'))
          .width('100%')
          .padding({ left: 16, right: 16, top: 12, bottom: 12 })
      }

      if (this.showExpiryRow()) {
        this.expiryRow(true)
      }
    }
    .width('100%')
    .borderRadius(16)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 0.5, color: $r('app.color.divider') })
    .clip(true)
  }

  @Builder
  resultPanel() {
    Column() {
      Row()
        .width(36)
        .height(4)
        .borderRadius(2)
        .backgroundColor($r('app.color.divider'))
        .margin({ top: 8, bottom: 6 })

      Row() {
        Column({ space: 3 }) {
          Text(this.headline())
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.subhead())
            .fontSize(11.5)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Row({ space: 10 }) {
          Text('重拍')
            .fontSize(12.5)
            .fontColor($r('app.color.brand_primary'))
            .padding({ left: 2, right: 2, top: 4, bottom: 4 })
            .onClick(() => this.retake())

          Column() {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(15)
              .fontColor([$r('app.color.text_secondary')])
          }
          .width(30)
          .height(30)
          .borderRadius(15)
          .backgroundColor($r('app.color.ctrl_fill'))
          .justifyContent(FlexAlign.Center)
          .onClick(() => this.retake())
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 4, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column({ space: 12 }) {
          if (!this.ocrOk) {
            this.noticeBar()
          }
          if (this.duplicate) {
            this.duplicateBar()
          }

          SubHeader({ title: '识别字段' })
          this.fieldGroup()
          this.addFieldChips()

          SubHeader({ title: '分类' })
          this.categoryPicker()

          if (!this.store.canArchiveMore()) {
            this.limitBar()
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 14 })
        .alignItems(HorizontalAlign.Start)
      }
      .align(Alignment.Top)
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .scrollable(ScrollDirection.Vertical)
      .edgeEffect(EdgeEffect.Spring)

      Row({ space: 10 }) {
        Button('重拍')
          .layoutWeight(1)
          .height(44)
          .fontSize(14)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.ctrl_fill'))
          .borderRadius(22)
          .onClick(() => this.retake())

        Button(this.busy ? '正在保存' : '保存归档')
          .layoutWeight(2)
          .height(44)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.brand_on'))
          .backgroundColor($r('app.color.brand_primary'))
          .borderRadius(22)
          .enabled(!this.busy)
          .opacity(this.busy ? 0.6 : 1)
          .onClick(() => this.saveDoc())
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 18 + this.store.safeBottomVp })
    }
    .width('100%')
    .height('70%')
    .backgroundColor($r('app.color.bg_elevated'))
    .borderRadius({ topLeft: 28, topRight: 28 })
    .border({ width: { top: 0.5 }, color: $r('app.color.border_hairline') })
    .translate({ y: this.panelShown ? '0%' : '100%' })
    .animation({ duration: 340, curve: Curve.Friction })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 深色画布铺满（含系统栏区域）
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.scan_ink'))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      if (this.phase === 'processing') {
        this.processingLayer()
      } else if (this.phase === 'result') {
        this.resultCanvas()
        this.resultPanel()
      } else {
        this.errorLayer()
      }

      if (this.busy) {
        Column({ space: 12 }) {
          LoadingProgress()
            .width(34)
            .height(34)
            .color($r('app.color.scan_edge'))
          Text('正在写入本机文档库')
            .fontSize(12.5)
            .fontColor($r('app.color.paper_bg'))
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor($r('app.color.scrim_strong'))
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.scan_ink'))
  }
}
