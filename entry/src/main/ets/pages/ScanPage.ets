import { curves, promptAction, router } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import {
  DocType, DocumentScanner, DocumentScannerConfig, DocumentScannerResultCallback, EditTab, FilterId,
  SaveOption, ShootingMode
} from '@kit.VisionKit';
import { camera, cameraPicker as picker } from '@kit.CameraKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { picker as filePicker } from '@kit.CoreFileKit';
import { AppStore } from '../services/AppStore';
import { DocCategory, DocPageMeta } from '../logic/Model';

/** 顶部模式胶囊（发票 / 合同 / 证件）。 */
interface ScanModePill {
  category: DocCategory;
  label: string;
}

/** 图片尺寸（只用于给 staging 页元数据填宽高）。 */
interface ScanImageSize {
  width: number;
  height: number;
}

/**
 * 扫描入口页（路由页 pages/ScanPage）。
 *
 * 这个页面解决什么问题：
 *   全应用唯一的扫描入口。优先直接承载系统「文档扫描控件」（Vision Kit DocumentScanner），
 *   取景、边缘校正、滤镜、多页连拍全部由系统完成，本应用只拿到最终 JPG 的 URI，
 *   不申请相机权限、不接触相机流 —— 这是「100% 端侧 + 最小权限」承诺的落地点。
 *
 * 关键交互：
 *   1. 系统控件可用：整页交给 DocumentScanner，自定义 UI 一律不盖在系统控件上（控件不允许被遮挡）；
 *      结果回调 code=200 后，把每页 readUriBytes → saveStaging，再带 pages JSON 跳 ScanProcessPage；
 *   2. 系统控件不可用（部分 PC / 模拟器）：退化为自绘深色「相机就绪」画布 ——
 *      顶部关闭 ✕ / 模式胶囊 / 重拍，中间白色纸张示意 + 四角 #16A34A 弹簧吸附框 + 白光扫光，
 *      底部 64px 白色圆形快门 + 相册 / PDF 两个次级入口；
 *      快门走系统相机选择器（CameraKit cameraPicker），相册走 photoAccessHelper，PDF 走系统文件选择器；
 *   3. 模式胶囊的选中项会写进 AppStore.lastScanCategoryHint，并作为路由参数 categoryHint 传给处理页，
 *      仅在自动分类置信度不高时才作为提示使用（管线内已有该逻辑）。
 *
 * 降级策略：
 *   - SystemCapability.AI.Component.DocScan 不支持 → 自绘画布 + 系统选择器（无需任何相机权限）；
 *   - 相机选择器不可用 → Toast 引导改用相册导入；
 *   - 读取 URI / 写 staging 失败 → 清掉本次 session 的临时目录，回到可重试状态。
 */
@Entry
@ComponentV2
struct ScanPage {
  @Local store: AppStore = AppStore.getInstance();
  /** 是否使用系统文档扫描控件（不支持时走自绘降级画布）。 */
  @Local useScanner: boolean = false;
  /** staging 转换中的全屏加载态（此时系统控件已卸载，不会遮挡系统 UI）。 */
  @Local busy: boolean = false;
  @Local busyText: string = '正在准备扫描页';
  /** 当前模式胶囊下标（发票 / 合同 / 证件）。 */
  @Local modeIndex: number = 0;
  /** 四角绿框是否已弹簧吸附。 */
  @Local snapped: boolean = false;
  /** 白光是否开始扫过纸面。 */
  @Local beamOn: boolean = false;
  /** 选择器（相机 / 相册 / 文件）打开中，防重复点击。 */
  @Local choosing: boolean = false;

  private readonly modes: ScanModePill[] = [
    { category: 'invoice', label: '发票' },
    { category: 'contract', label: '合同' },
    { category: 'vault', label: '证件' }
  ];
  /** 单次会话最大页数：免费 10 / Pro 50。 */
  private pageLimit: number = 10;
  /** 当前设备是否走系统文档扫描控件（ingest 时 useScanner 已置 false，需另记一份）。 */
  private scannerMode: boolean = false;
  /** 系统文档扫描控件配置（aboutToAppear 里按套餐额度重新初始化）。 */
  private config: DocumentScannerConfig = {
    supportType: [DocType.DOC],
    maxShotCount: 10,
    isGallerySupported: true,
    saveOptions: [SaveOption.JPG],
    editTabs: [EditTab.ROTATE_TAB, EditTab.DELETE_TAB, EditTab.RESHOOT_TAB],
    defaultFilterId: FilterId.STRENGTHEN,
    defaultShootingMode: ShootingMode.MANUAL,
    isShareable: false
  };

  /** 系统文档扫描控件回调：code=200 成功、code=-1 用户取消。 */
  private resultCallback: DocumentScannerResultCallback =
    (code: number, _saveType: SaveOption, uris: string[]): void => {
      if (code === 200 && uris.length > 0) {
        this.ingest(uris).catch((_e: Error) => {
          this.resetAfterFailure();
        });
        return;
      }
      if (code === -1) {
        // 用户关闭了系统扫描界面：直接回上一页（文档库）
        this.leavePage();
        return;
      }
      promptAction.showToast({ message: '未获取到扫描页，请重试或改用相册导入' });
    };

  aboutToAppear(): void {
    this.pageLimit = this.store.scanPageLimit();
    this.config = {
      supportType: [DocType.DOC],
      maxShotCount: this.pageLimit,
      isGallerySupported: true,
      saveOptions: [SaveOption.JPG],
      editTabs: [EditTab.ROTATE_TAB, EditTab.DELETE_TAB, EditTab.RESHOOT_TAB],
      defaultFilterId: FilterId.STRENGTHEN,
      defaultShootingMode: ShootingMode.MANUAL,
      isShareable: false
    };
    this.modeIndex = this.initialModeIndex();
    this.scannerMode = this.supportDocScan();
    this.useScanner = this.scannerMode;
    if (!this.useScanner) {
      this.replayPreview();
    }
  }

  onPageShow(): void {
    // 从 ScanProcessPage 返回（保存 / 取消 / 重拍）：恢复扫描控件，重新对焦
    if (this.busy) {
      this.busy = false;
      this.busyText = '正在准备扫描页';
    }
    this.choosing = false;
    this.scannerMode = this.supportDocScan();
    this.useScanner = this.scannerMode;
    if (!this.useScanner) {
      this.replayPreview();
    }
  }

  onPageHide(): void {
    this.choosing = false;
  }

  /** 设备是否具备系统文档扫描控件能力。 */
  private supportDocScan(): boolean {
    try {
      return canIUse('SystemCapability.AI.Component.DocScan');
    } catch (_e) {
      return false;
    }
  }

  /** 默认模式：沿用上一次扫描的模式提示，没有则发票。 */
  private initialModeIndex(): number {
    const hint: DocCategory | '' = this.store.lastScanCategoryHint;
    for (let i = 0; i < this.modes.length; i++) {
      if (this.modes[i].category === hint) return i;
    }
    return 0;
  }

  /**
   * 传给端侧管线的分类提示：
   *  - 系统控件模式没有模式胶囊，沿用上次扫描选择（'' 表示不做提示，交给自动分类）；
   *  - 自绘降级画布用当前选中的模式胶囊。
   */
  private categoryHintForPipeline(): DocCategory | '' {
    if (this.scannerMode) {
      return this.store.lastScanCategoryHint;
    }
    for (let i = 0; i < this.modes.length; i++) {
      if (i === this.modeIndex) return this.modes[i].category;
    }
    return '';
  }

  /** 切换模式胶囊：写回 store 作为下次默认值，并重放一次绿框吸附反馈。 */
  private selectMode(index: number, category: DocCategory): void {
    this.modeIndex = index;
    this.store.lastScanCategoryHint = category;
    this.replayPreview();
  }

  /** 重放「绿框弹簧吸附 + 白光扫过」的物理动效（纯 UI 反馈，不代表真实取景）。 */
  private replayPreview(): void {
    this.snapped = false;
    this.beamOn = false;
    setTimeout(() => {
      this.snapped = true;
    }, 120);
    setTimeout(() => {
      this.beamOn = true;
    }, 240);
  }

  /** 读取 URI → staging → 跳处理页。任何失败都清理临时目录，避免沙箱留垃圾。 */
  private async ingest(uris: string[]): Promise<void> {
    const sessionId: string = Date.now().toString();
    const pages: DocPageMeta[] = [];
    // 系统控件场景：先把所有 URI 读完再卸载控件，避免卸载后临时 URI 失效；
    // 自绘降级画布没有系统控件，可以立刻显示加载层。
    if (!this.scannerMode) {
      this.busy = true;
      this.busyText = '正在准备扫描页';
    }
    try {
      for (let i = 0; i < uris.length; i++) {
        if (!this.scannerMode) {
          this.busyText = `正在导入第 ${i + 1} / ${uris.length} 页`;
        }
        const bytes: Uint8Array = await this.store.files.readUriBytes(uris[i]);
        const rel: string = await this.store.files.saveStaging(sessionId, i, bytes);
        const size: ScanImageSize = await this.measure(bytes);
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
    } catch (_e) {
      this.store.files.clearStaging(sessionId);
      this.resetAfterFailure();
      promptAction.showToast({ message: '读取扫描页失败，请重试' });
      return;
    }
    // 图片已全部落进沙箱：这时才卸载系统控件并显示自绘加载层（不遮挡系统 UI）
    this.useScanner = false;
    this.busy = true;
    this.busyText = '正在打开处理页';
    if (pages.length === 0) {
      this.store.files.clearStaging(sessionId);
      this.resetAfterFailure();
      promptAction.showToast({ message: '没有可处理的扫描页，请重试' });
      return;
    }
    const hint: DocCategory | '' = this.categoryHintForPipeline();
    if (hint !== '') {
      this.store.lastScanCategoryHint = hint;
    }
    router.pushUrl({
      url: 'pages/ScanProcessPage',
      params: {
        pages: JSON.stringify(pages),
        categoryHint: hint,
        sessionId: sessionId
      }
    }).catch((_e: Error) => {
      this.store.files.clearStaging(sessionId);
      this.resetAfterFailure();
      promptAction.showToast({ message: '页面跳转失败，请重试' });
    });
  }

  /** 失败后恢复成可重试的取景状态。 */
  private resetAfterFailure(): void {
    this.busy = false;
    this.busyText = '正在准备扫描页';
    this.scannerMode = this.supportDocScan();
    this.useScanner = this.scannerMode;
    if (!this.useScanner) {
      this.replayPreview();
    }
  }

  /** 从图片字节读取宽高（失败时给 A4 比例的默认值，不阻塞流程）。 */
  private async measure(bytes: Uint8Array): Promise<ScanImageSize> {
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

  // ---------------- 系统扫描控件之外的三种输入 ----------------

  /** 快门：系统相机选择器拍照（相机由系统界面代持，本应用不申请 CAMERA 权限）。 */
  private onShutter(): void {
    this.takePhoto().catch((_e: Error) => {
      this.choosing = false;
      promptAction.showToast({ message: '相机不可用，请改用相册导入' });
    });
  }

  private async takePhoto(): Promise<void> {
    if (this.choosing || this.busy) return;
    this.choosing = true;
    try {
      const profile: picker.PickerProfile = {
        cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK
      };
      const result: picker.PickerResult = await picker.pick(
        this.store.getContext(),
        [picker.PickerMediaType.PHOTO],
        profile
      );
      this.choosing = false;
      if (result.resultCode !== 0 || result.resultUri.length === 0) {
        return;
      }
      await this.ingest([result.resultUri]);
    } catch (_e) {
      this.choosing = false;
      promptAction.showToast({ message: '相机不可用，请改用相册导入' });
    }
  }

  /** 相册导入：系统安全选择器，最多 10 张（受单次会话额度约束）。 */
  private onGallery(): void {
    this.importFromGallery().catch((_e: Error) => {
      this.choosing = false;
      promptAction.showToast({ message: '相册导入失败，请重试' });
    });
  }

  private async importFromGallery(): Promise<void> {
    if (this.choosing || this.busy) return;
    this.choosing = true;
    try {
      const photoPicker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const options: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
      options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      options.maxSelectNumber = Math.min(10, this.pageLimit);
      const result: photoAccessHelper.PhotoSelectResult = await photoPicker.select(options);
      this.choosing = false;
      if (result.photoUris.length === 0) return;
      const count = Math.min(result.photoUris.length, Math.min(10, this.pageLimit));
      const uris: string[] = [];
      for (let i = 0; i < count; i++) {
        uris.push(result.photoUris[i]);
      }
      await this.ingest(uris);
    } catch (_e) {
      this.choosing = false;
      promptAction.showToast({ message: '相册导入失败，请重试' });
    }
  }

  /** 导入 PDF：选一个 .pdf 后交给 PdfImportPage（PDF 逐页渲染 + 识别都在那边完成）。 */
  private onPickPdf(): void {
    this.pickPdf().catch((_e: Error) => {
      this.choosing = false;
      promptAction.showToast({ message: '未找到可用的文件选择器' });
    });
  }

  private async pickPdf(): Promise<void> {
    if (this.choosing || this.busy) return;
    this.choosing = true;
    try {
      const documentPicker: filePicker.DocumentViewPicker = new filePicker.DocumentViewPicker(this.store.getContext());
      const options: filePicker.DocumentSelectOptions = new filePicker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.fileSuffixFilters = ['PDF 文档|.pdf'];
      const uris: string[] = await documentPicker.select(options);
      this.choosing = false;
      if (uris.length === 0) return;
      router.pushUrl({
        url: 'pages/PdfImportPage',
        params: { uri: uris[0] }
      }).catch((_e: Error) => {
        promptAction.showToast({ message: '页面跳转失败，请重试' });
      });
    } catch (_e) {
      this.choosing = false;
      promptAction.showToast({ message: '未找到可用的文件选择器' });
    }
  }

  /** 返回上一页；路由栈只有本页时回主页（避免空白栈）。 */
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

  // ---------------- 降级画布：顶部 ----------------

  @Builder
  circleIcon(symbol: Resource, onTap: () => void) {
    Stack() {
      Column()
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor($r('app.color.paper_bg'))
        .opacity(0.14)
      SymbolGlyph(symbol)
        .fontSize(16)
        .fontColor([$r('app.color.paper_bg')])
    }
    .width(34)
    .height(34)
    .onClick(() => onTap())
  }

  @Builder
  modeCapsule() {
    Row({ space: 2 }) {
      ForEach(this.modes, (mode: ScanModePill, index: number) => {
        Stack() {
          Column()
            .width('100%')
            .height('100%')
            .borderRadius(13)
            .backgroundColor(this.modeIndex === index
              ? $r('app.color.paper_bg') : Color.Transparent)
          Text(mode.label)
            .fontSize(12)
            .fontWeight(this.modeIndex === index ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.modeIndex === index
              ? $r('app.color.scan_ink') : $r('app.color.paper_muted'))
        }
        .height(26)
        .padding({ left: 11, right: 11 })
        .borderRadius(13)
        .onClick(() => this.selectMode(index, mode.category))
      }, (mode: ScanModePill, index: number) => `${index}_${mode.category}`)
    }
    .padding(2)
    .borderRadius(15)
    .backgroundColor($r('app.color.scan_edge_tint'))
  }

  @Builder
  topBar() {
    Row() {
      this.circleIcon($r('sys.symbol.xmark'), () => this.leavePage())

      Blank()
      this.modeCapsule()
      Blank()

      Row() {
        Text('重拍')
          .fontSize(12)
          .fontColor($r('app.color.paper_bg'))
      }
      .height(30)
      .padding({ left: 12, right: 12 })
      .borderRadius(15)
      .backgroundColor($r('app.color.scan_edge_tint'))
      .onClick(() => this.onShutter())
    }
    .width('100%')
    .height(48)
    .padding({ left: 16, right: 16 })
    .alignItems(VerticalAlign.Center)
  }

  // ---------------- 降级画布：纸张取景区 ----------------

  /** 纸张示意宽度：手机放得下、横屏/小窗也不溢出。 */
  private paperWidth(): number {
    const width: number = this.store.windowWidthVp > 0 ? this.store.windowWidthVp : 360;
    const height: number = this.store.windowHeightVp > 0 ? this.store.windowHeightVp : 780;
    const byWidth = Math.min(268, width - 104);
    const byHeight = (height - 300) / 1.33;
    return Math.round(Math.max(148, Math.min(byWidth, byHeight)));
  }

  private paperHeight(): number {
    return Math.round(this.paperWidth() * 1.33);
  }

  @Builder
  paperSheet() {
    Column() {
      Row() {
        Text('票据纸张示意')
          .fontSize(10.5)
          .fontColor($r('app.color.paper_muted'))
        Blank()
        Text('端侧校正')
          .fontSize(8.5)
          .fontColor($r('app.color.paper_line'))
      }
      .width('100%')

      Column({ space: 7 }) {
        Row() {
          Column().width('86%').height(5).borderRadius(2.5).backgroundColor($r('app.color.paper_line'))
        }.width('100%')
        Row() {
          Column().width('74%').height(5).borderRadius(2.5).backgroundColor($r('app.color.paper_line'))
        }.width('100%')
        Row() {
          Column().width('90%').height(5).borderRadius(2.5).backgroundColor($r('app.color.paper_line'))
        }.width('100%')
        Row() {
          Column().width('58%').height(5).borderRadius(2.5).backgroundColor($r('app.color.paper_line'))
        }.width('100%')
        Row() {
          Column().width('80%').height(5).borderRadius(2.5).backgroundColor($r('app.color.paper_line'))
        }.width('100%')
      }
      .width('100%')
      .margin({ top: 14 })

      Blank()

      Row() {
        Text('¥ 0.00')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.paper_ink_soft'))
        Blank()
        Text('待扫描')
          .fontSize(9)
          .fontColor($r('app.color.paper_muted'))
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  snapFrame() {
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
        .position({ x: this.paperWidth() - 15, y: -3 })
      Column()
        .width(18)
        .height(18)
        .border({ width: { bottom: 3, left: 3 }, color: $r('app.color.scan_edge') })
        .borderRadius({ bottomLeft: 5 })
        .position({ x: -3, y: this.paperHeight() - 15 })
      Column()
        .width(18)
        .height(18)
        .border({ width: { bottom: 3, right: 3 }, color: $r('app.color.scan_edge') })
        .borderRadius({ bottomRight: 5 })
        .position({ x: this.paperWidth() - 15, y: this.paperHeight() - 15 })
    }
    .width(this.paperWidth())
    .height(this.paperHeight())
    .scale({ x: this.snapped ? 1 : 1.06, y: this.snapped ? 1 : 1.06 })
    .opacity(this.snapped ? 1 : 0)
    .animation({ duration: 480, curve: curves.springCurve(0, 1, 328, 34) })
  }

  @Builder
  paperStage() {
    Stack() {
      // 纸面白底 + 阴影（阴影挂在独立底层，避免被裁剪）
      Column()
        .width(this.paperWidth())
        .height(this.paperHeight())
        .borderRadius(6)
        .backgroundColor($r('app.color.paper_bg'))
        .shadow({ radius: 26, color: 'rgba(0, 0, 0, 0.55)', offsetX: 10, offsetY: 16 })

      // 纸张内容 + 白光扫过（裁剪在纸面内）
      Stack() {
        this.paperSheet()

        Column()
          .width(this.paperWidth())
          .height(Math.max(24, this.paperHeight() * 0.3))
          .backgroundColor($r('app.color.scan_beam'))
          .opacity(this.beamOn ? 0.5 : 0)
          .blur(16)
          .position({ x: 0, y: 0 })
          .translate({ y: this.beamOn ? this.paperHeight() * 0.7 : -this.paperHeight() * 0.3 })
          .animation({
            duration: 680,
            curve: Curve.EaseInOut,
            iterations: -1,
            playMode: PlayMode.Alternate
          })
      }
      .width(this.paperWidth())
      .height(this.paperHeight())
      .borderRadius(6)
      .clip(true)

      // 四角绿色取景框（弹簧吸附）
      this.snapFrame()
    }
    .width(this.paperWidth())
    .height(this.paperHeight())
  }

  @Builder
  canvasStage() {
    Column({ space: 18 }) {
      this.paperStage()

      Text('将票据平铺，四角对准取景框')
        .fontSize(11.5)
        .fontColor($r('app.color.paper_muted'))
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  // ---------------- 降级画布：底部快门 / 相册 / PDF ----------------

  @Builder
  sideAction(icon: Resource, label: string, onTap: () => void) {
    Column({ space: 4 }) {
      Stack() {
        Column()
          .width(40)
          .height(40)
          .borderRadius(20)
          .backgroundColor($r('app.color.paper_bg'))
          .opacity(0.1)
        Image(icon)
          .width(19)
          .height(19)
          .fillColor($r('app.color.paper_bg'))
      }
      .width(40)
      .height(40)

      Text(label)
        .fontSize(10.5)
        .fontColor($r('app.color.paper_muted'))
    }
    .onClick(() => onTap())
  }

  @Builder
  shutter() {
    Stack() {
      Column()
        .width(64)
        .height(64)
        .borderRadius(32)
        .border({ width: 2.5, color: $r('app.color.scan_beam') })
        .backgroundColor(Color.Transparent)
      Column()
        .width(50)
        .height(50)
        .borderRadius(25)
        .backgroundColor($r('app.color.paper_bg'))
    }
    .width(64)
    .height(64)
    .onClick(() => this.onShutter())
  }

  @Builder
  bottomBar() {
    Column({ space: 12 }) {
      Row() {
        this.sideAction($r('app.media.ic_tool_import'), '相册', () => this.onGallery())
        Blank()
        this.shutter()
        Blank()
        this.sideAction($r('app.media.ic_cat_invoice'), '导入 PDF', () => this.onPickPdf())
      }
      .width('100%')
      .padding({ left: 40, right: 40 })
      .alignItems(VerticalAlign.Center)

      Text(this.supportDocScan()
        ? '系统文档扫描控件就绪 · 识别与归档全程端侧完成'
        : '当前设备无系统扫描控件 · 已切换系统相机 / 相册选择器')
        .fontSize(10.5)
        .fontColor($r('app.color.paper_muted'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .padding({ top: 18, bottom: 20 + this.store.safeBottomVp })
  }

  @Builder
  degradedScannerLayer() {
    Column() {
      // 安全区占位：窗口全屏时避开状态栏；非全屏时 safeTopVp 为 0，不产生额外留白
      Row()
        .width('100%')
        .height(this.store.safeTopVp)
      this.topBar()
      this.canvasStage()
      this.bottomBar()
    }
    .width('100%')
    .height('100%')
  }

  // ---------------- 系统控件 / 加载遮罩 ----------------

  @Builder
  systemScannerLayer() {
    DocumentScanner({ scannerConfig: this.config, onResult: this.resultCallback })
      .size({ width: '100%', height: '100%' })
  }

  @Builder
  busyLayer() {
    Column({ space: 14 }) {
      LoadingProgress()
        .width(34)
        .height(34)
        .color($r('app.color.scan_edge'))

      Text(this.busyText)
        .fontSize(13)
        .fontColor($r('app.color.paper_bg'))

      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.lock'))
          .fontSize(12)
          .fontColor([$r('app.color.paper_muted')])
        Text('页图只写入本机沙箱')
          .fontSize(11)
          .fontColor($r('app.color.paper_muted'))
      }
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor($r('app.color.scan_ink'))
  }

  build() {
    Stack() {
      // 深色画布铺满（含系统栏区域），保证扫描界面不出现浅色底
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.scan_ink'))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      if (this.useScanner) {
        this.systemScannerLayer()
      } else {
        this.degradedScannerLayer()
      }

      if (this.busy) {
        this.busyLayer()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.scan_ink'))
  }
}
