import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { promptAction } from '@kit.ArkUI';
import { AppStore } from '../services/AppStore';
import { ShareService } from '../services/ShareService';
import { buildPdf } from '../logic/PdfWriter';
import { Layout } from '../common/Layout';
import { NavHeader } from '../components/NavHeader';
import { PageShell } from '../components/PageShell';
import { SubHeader } from '../components/SubHeader';
import { HdsGroup } from '../components/HdsGroup';
import { HdsToggleRow } from '../components/HdsToggleRow';

const EXPORT_WIDTH_PX: number = 1240;
const EXPORT_HEIGHT_PX: number = 1754;
const A4_RATIO: number = 1.414;

/**
 * 证件正反面 A4 拼版页（P13 · 设计文档 F19）。
 *
 * 交互：
 *  1. 两个「+ 添加正面 / + 添加反面」占位卡片，点击走 PhotoViewPicker（IMAGE_TYPE 单张），
 *     图片读进内存后解码为 PixelMap（长边缩到 1400 内），只在本页预览与快照使用，不落库；
 *  2. 中间 A4 竖版预览（宽高比 1:1.414，白纸 + 阴影），正反面上下居中等分排布，
 *     可选「仅供办理业务使用」水印行（@Local watermarkEnabled）；
 *  3. 生成 A4 PDF：componentSnapshot.createFromBuilder 把 620×877vp 的 A4 排版渲染成像素图，
 *     ImagePacker 编码 JPEG(85) 后交给 PdfWriter.buildPdf 封装成标准 PDF，写入 exports/ 并系统分享。
 *
 * 降级（全部 toast，不崩溃）：
 *  - 相册选择器打不开 / 图片解码失败 → 提示重新选图；
 *  - 快照为空、JPEG 编码失败、PDF 字节为空 → 提示重试；内存不足时建议减少图片或重启应用；
 *  - 「存入保险箱」只做说明：本页不写文档库，证件需先在文档库归档后再加密入库。
 * 组件销毁时释放两张 PixelMap，避免明文图像常驻内存。
 */
@Entry
@ComponentV2
struct IdCardPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local frontPixel: image.PixelMap | null = null;
  @Local backPixel: image.PixelMap | null = null;
  @Local watermarkEnabled: boolean = true;
  @Local busy: boolean = false;

  aboutToDisappear(): void {
    // 组件销毁：释放解码后的证件 PixelMap（快照用的临时 PixelMap 在导出方法内已释放）
    if (this.frontPixel !== null) {
      this.frontPixel.release().catch(() => {});
    }
    if (this.backPixel !== null) {
      this.backPixel.release().catch(() => {});
    }
  }

  private goBack(): void {
    try {
      this.getUIContext().getRouter().back();
    } catch (_e) {
      // 路由栈异常时保持当前页
    }
  }

  private previewWidth(): number {
    const available = Math.min(this.store.windowWidthVp - 64, 320);
    return Math.max(200, available);
  }

  private pixelOf(side: string): image.PixelMap | null {
    return side === 'front' ? this.frontPixel : this.backPixel;
  }

  private hasImage(side: string): boolean {
    return this.pixelOf(side) !== null;
  }

  private sideName(side: string): string {
    return side === 'front' ? '证件正面' : '证件反面';
  }

  private addLabel(side: string): string {
    return side === 'front' ? '+ 添加正面' : '+ 添加反面';
  }

  private replacePixel(side: string, pixelMap: image.PixelMap): void {
    // 先替换状态，再延迟释放旧图：避免 Image 组件在重绘前仍引用已释放的 PixelMap
    const previous: image.PixelMap | null = side === 'front' ? this.frontPixel : this.backPixel;
    if (side === 'front') {
      this.frontPixel = pixelMap;
    } else {
      this.backPixel = pixelMap;
    }
    if (previous !== null) {
      const target: image.PixelMap = previous;
      setTimeout(() => {
        target.release().catch(() => {});
      }, 300);
    }
  }

  private async pickImage(side: string): Promise<void> {
    if (this.busy) {
      return;
    }
    const photoPicker = new photoAccessHelper.PhotoViewPicker();
    const options = new photoAccessHelper.PhotoSelectOptions();
    options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
    options.maxSelectNumber = 1;
    let uris: string[] = [];
    try {
      const result = await photoPicker.select(options);
      uris = result.photoUris;
    } catch (_e) {
      promptAction.showToast({ message: '无法打开相册选择器，请稍后重试' });
      return;
    }
    if (uris.length === 0) {
      return; // 用户取消
    }
    await this.loadImage(side, uris[0]);
  }

  private async loadImage(side: string, uri: string): Promise<void> {
    try {
      const bytes = await this.store.files.readUriBytes(uri);
      if (bytes.length === 0) {
        promptAction.showToast({ message: '图片读取失败，请重新选择' });
        return;
      }
      const source = image.createImageSource(bytes.buffer);
      try {
        const info = await source.getImageInfo();
        const longEdge = Math.max(info.size.width, info.size.height);
        const scale = longEdge > 1400 ? 1400 / longEdge : 1;
        const decodeOptions: image.DecodingOptions = {
          desiredSize: {
            width: Math.max(1, Math.round(info.size.width * scale)),
            height: Math.max(1, Math.round(info.size.height * scale))
          }
        };
        const pixelMap = await source.createPixelMap(decodeOptions);
        this.replacePixel(side, pixelMap);
      } finally {
        source.release().catch(() => {});
      }
    } catch (_e) {
      promptAction.showToast({ message: '图片解码失败，请换一张图片重试' });
    }
  }

  private hintVault(): void {
    this.getUIContext().showAlertDialog({
      title: '存入保险箱',
      message: '本页只做证件正反面的 A4 拼版导出，不会写入文档库。请先在文档库用相机扫描并归档证件，再在文档详情里点「入保险箱」完成加密保存。',
      primaryButton: { value: '知道了', action: () => {} }
    });
  }

  private async generatePdf(): Promise<void> {
    if (this.busy) {
      return;
    }
    if (this.frontPixel === null && this.backPixel === null) {
      promptAction.showToast({ message: '请先添加证件正面或反面' });
      return;
    }
    this.busy = true;
    try {
      // 1) 离屏快照：把 620×877vp 的 A4 排版渲染成像素图（正反面等分 + 可选水印）
      const snap = this.getUIContext().getComponentSnapshot();
      const pixelMap = await snap.createFromBuilder(() => {
        this.a4Preview(true);
      }, 200, true);

      try {
        // 快照按屏幕密度渲染：PDF 图像字典必须写真实像素尺寸（与 JPEG 的 SOF 保持一致），
        // 兜底才用 A4 基准像素 1240×1754；页面本身始终是 A4 MediaBox。
        const info = await pixelMap.getImageInfo();
        const exportWidth = info.size.width > 0 ? info.size.width : EXPORT_WIDTH_PX;
        const exportHeight = info.size.height > 0 ? info.size.height : EXPORT_HEIGHT_PX;

        // 2) JPEG 编码（quality 85）
        const packer = image.createImagePacker();
        try {
          const buffer = await packer.packing(pixelMap, { format: 'image/jpeg', quality: 85 });
          const jpeg = new Uint8Array(buffer);
          if (jpeg.length === 0) {
            promptAction.showToast({ message: '生成失败：封面图像为空，请重试' });
            return;
          }
          // 3) 自研 PDF 写入器封装成单页 A4（不依赖 PDF Kit，任何设备可导出）
          const pdf = buildPdf([{ jpeg: jpeg, width: exportWidth, height: exportHeight }]);
          if (pdf.bytes.length === 0) {
            promptAction.showToast({ message: '生成失败：PDF 内容为空，请重试' });
            return;
          }
          const rel = this.store.files.newExportRel(`证件拼版_${Date.now()}.pdf`);
          this.store.files.writeBytes(rel, pdf.bytes);
          const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
          const shared = await ShareService.shareFile(context, this.store.files.abs(rel), '证件拼版',
            '净扫 · 端侧拼版 · 无水印');
          this.store.pulseLiveCapsule('证件拼版已就绪', 100, 'done');
          if (!shared) {
            promptAction.showToast({ message: '拼版完成，已保存到本地导出目录' });
          }
        } finally {
          await packer.release().catch(() => {});
        }
      } finally {
        await pixelMap.release().catch(() => {});
      }
    } catch (_e) {
      // 快照/编码/写文件任一环节失败：统一降级提示（内存不足时可换成更小的图片）
      promptAction.showToast({ message: '生成 PDF 失败，请重试；内存不足时请减少图片或重启应用' });
    } finally {
      this.busy = false;
    }
  }

  // ---------------- UI ----------------
  @Builder
  navBar() {
    Row({ space: 2 }) {
      Column() {
        Image($r('app.media.ic_chevron_left'))
          .width(18)
          .height(18)
          .fillColor($r('app.color.text_primary'))
      }
      .width(36)
      .height(36)
      .borderRadius(18)
      .backgroundColor($r('app.color.ctrl_fill'))
      .justifyContent(FlexAlign.Center)
      .accessibilityText('返回')
      .onClick(() => this.goBack())

      Column() {
        NavHeader({ title: '证件拼版' })
      }
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 12, right: 0, top: 4 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  pickerCard(side: string) {
    Column({ space: 6 }) {
      if (this.hasImage(side)) {
        Image(this.pixelOf(side) as image.PixelMap)
          .width('100%')
          .height(64)
          .objectFit(ImageFit.Cover)
          .borderRadius(8)
          .clip(true)
      } else {
        Column({ space: 2 }) {
          Text('+')
            .fontSize(20)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_muted'))
          Text(this.addLabel(side))
            .fontSize(11.5)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')
        .height(64)
        .justifyContent(FlexAlign.Center)
        .borderRadius(8)
        .backgroundColor($r('app.color.fill_subtle'))
      }

      Row() {
        Text(this.hasImage(side) ? this.sideName(side) : '从相册选择')
          .fontSize(11)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Blank()
        Text(this.hasImage(side) ? '重选' : '选择')
          .fontSize(11)
          .fontColor($r('app.color.brand_primary'))
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .layoutWeight(1)
    .padding(10)
    .borderRadius(14)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 0.5, color: $r('app.color.divider') })
    .alignItems(HorizontalAlign.Start)
    .onClick(() => {
      this.pickImage(side);
    })
  }

  @Builder
  paperSlot(label: string, side: string, exporting: boolean) {
    Column({ space: exporting ? 10 : 4 }) {
      Text(label)
        .fontSize(exporting ? 15 : 8)
        .fontColor($r('app.color.paper_muted'))

      if (this.hasImage(side)) {
        Image(this.pixelOf(side) as image.PixelMap)
          .width('100%')
          .layoutWeight(1)
          .objectFit(ImageFit.Contain)
          .borderRadius(exporting ? 10 : 4)
          .backgroundColor($r('app.color.paper_bg'))
          .border({ width: 0.5, color: $r('app.color.paper_line') })
      } else {
        Column() {
          Text('未添加')
            .fontSize(exporting ? 15 : 9)
            .fontColor($r('app.color.paper_muted'))
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .borderRadius(exporting ? 10 : 4)
        .border({ width: 0.6, color: $r('app.color.paper_line'), style: BorderStyle.Dashed })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  /**
   * A4 竖版纸张（exporting=true 时按 620×877vp 离屏渲染，用于快照导出）。
   * 正反面在纸面上下等分居中，底部依次是水印行与端侧脚注。
   */
  @Builder
  a4Preview(exporting: boolean) {
    Column() {
      Column() {
        this.paperSlot('证件正面', 'front', exporting)
        this.paperSlot('证件反面', 'back', exporting)
      }
      .width('100%')
      .layoutWeight(1)
      .padding({
        left: exporting ? 72 : 20,
        right: exporting ? 72 : 20,
        top: exporting ? 64 : 14,
        bottom: exporting ? 36 : 10
      })
      .justifyContent(FlexAlign.Center)

      if (this.watermarkEnabled) {
        Text('仅供办理业务使用')
          .fontSize(exporting ? 22 : 9)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.paper_ink_soft'))
          .opacity(0.55)
          .width('100%')
          .textAlign(TextAlign.Center)
      }

      Text('净扫 · 端侧拼版 · 无水印')
        .fontSize(exporting ? 13 : 7)
        .fontColor($r('app.color.paper_muted'))
        .width('100%')
        .textAlign(TextAlign.Center)
        .margin({ top: exporting ? 18 : 6, bottom: exporting ? 30 : 8 })
    }
    .width(exporting ? 620 : this.previewWidth())
    .height(exporting ? 877 : this.previewWidth() * A4_RATIO)
    .padding({ top: exporting ? 26 : 6 })
    .backgroundColor($r('app.color.paper_bg'))
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  actionArea() {
    Column({ space: 10 }) {
      Button(this.busy ? '正在生成 A4 PDF…' : '生成 A4 PDF')
        .width('100%')
        .height(44)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor($r('app.color.brand_primary'))
        .borderRadius(22)
        .enabled(!this.busy)
        .opacity(this.busy ? 0.6 : 1)
        .onClick(() => {
          this.generatePdf();
        })

      Button('存入保险箱')
        .width('100%')
        .height(40)
        .fontSize(14)
        .fontColor($r('app.color.text_primary'))
        .backgroundColor($r('app.color.ctrl_fill'))
        .borderRadius(20)
        .onClick(() => this.hintVault())
    }
    .width('100%')
  }

  @Builder
  footNote() {
    Row({ space: 8 }) {
      Image($r('app.media.ic_shield_offline'))
        .width(13)
        .height(13)
        .fillColor($r('app.color.text_muted'))
      Text('拼版、快照与 PDF 封装全部在端侧完成，证件图片不会上传，也不会写入文档库。')
        .fontSize(10.5)
        .lineHeight(16)
        .fontColor($r('app.color.text_muted'))
        .layoutWeight(1)
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ top: 6, bottom: 8, left: 4, right: 4 })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Stack() {
      PageShell({
        breakpoint: this.store.currentBreakpoint,
        maxWidth: Layout.contentMax(this.store.currentBreakpoint)
      }) {
        Column() {
          this.navBar()

          Scroll() {
            Column({ space: 14 }) {
              SubHeader({ title: '证件正反面', valueText: 'A4 竖版 · 1:1.414' })

              Row({ space: 10 }) {
                this.pickerCard('front')
                this.pickerCard('back')
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)

              Column() {
                this.a4Preview(false)
              }
              .borderRadius(4)
              .shadow({ radius: 22, color: 'rgba(0, 0, 0, 0.16)', offsetX: 0, offsetY: 8 })
              .margin({ top: 6, bottom: 6 })

              HdsGroup() {
                HdsToggleRow({
                  title: '拼版水印',
                  subtitle: '在 A4 页面底部加一行「仅供办理业务使用」',
                  checked: this.watermarkEnabled,
                  showDivider: false,
                  onToggle: (checked: boolean) => {
                    this.watermarkEnabled = checked;
                  }
                })
              }

              this.actionArea()
              this.footNote()
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 4, bottom: 28 })
          }
        .align(Alignment.Top)
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
  }
}
