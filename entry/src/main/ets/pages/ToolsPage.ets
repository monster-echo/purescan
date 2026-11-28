import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { promptAction } from '@kit.ArkUI';
import { AppStore } from '../services/AppStore';
import { PdfImportService } from '../services/PdfImportService';
import { ShareService } from '../services/ShareService';
import { Layout } from '../common/Layout';
import { NavHeader } from '../components/NavHeader';
import { PageShell } from '../components/PageShell';
import { SubHeader } from '../components/SubHeader';

/** 工具卡片描述：图标 + 标题 + 一行说明 + 可选 Beta 徽标 + 点击动作。 */
interface ToolCardSpec {
  key: string;
  title: string;
  subtitle: string;
  icon: Resource;
  badge: string;
  action: () => void;
}

/**
 * 工具页（P11 · 设计文档 4.3 / F13 / F18 / F19）。
 *
 * 2 列工具宫格（16vp 圆角、浅色卡片）：
 *  1. 表格识别（Beta）→ pages/TableOcrPage；
 *  2. PDF 合并 → DocumentViewPicker 多选 PDF（最多 10 个）+ PdfImportService.mergePdfs
 *     → 导出到沙箱 exports/ 后直接拉起系统分享；
 *  3. 导入电子发票 → pages/PdfImportPage；
 *  4. 证件拼版 → pages/IdCardPage。
 *
 * 降级：
 *  - 设备无 PDF Kit（canIUse 不通过）时合并入口只提示、不崩溃；
 *  - 文件选择器取消/异常 → toast 提示，不阻塞其它工具；
 *  - 系统分享不可用时合并结果仍保存在 exports/，toast 告知用户。
 */
@Entry
@ComponentV2
struct ToolsPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local busy: boolean = false;
  @Local busyLabel: string = '';

  private goBack(): void {
    try {
      this.getUIContext().getRouter().back();
    } catch (_e) {
      // 路由栈异常时保持当前页，不额外提示
    }
  }

  private openRoute(url: string): void {
    this.getUIContext().getRouter().pushUrl({ url: url }).catch(() => {
      promptAction.showToast({ message: '页面打开失败，请稍后重试' });
    });
  }

  // ---------------- PDF 合并 ----------------
  private async mergePdfs(): Promise<void> {
    if (this.busy) {
      promptAction.showToast({ message: '正在合并，请稍候' });
      return;
    }
    if (!PdfImportService.isSupported()) {
      promptAction.showToast({ message: '当前设备不支持 PDF 合并（PDF Kit 不可用）' });
      return;
    }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    let uris: string[] = [];
    try {
      const documentPicker = new picker.DocumentViewPicker(context);
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 10;
      options.fileSuffixFilters = ['PDF 文档|.pdf'];
      uris = await documentPicker.select(options);
    } catch (_e) {
      promptAction.showToast({ message: '未能打开文件选择器，请稍后重试' });
      return;
    }
    if (uris.length === 0) {
      return; // 用户取消，不打扰
    }
    if (uris.length < 2) {
      promptAction.showToast({ message: '请至少选择 2 个 PDF 才能合并' });
      return;
    }

    this.busy = true;
    this.busyLabel = `正在合并 ${uris.length} 个 PDF…`;
    try {
      const outName = `合并文档_${Date.now()}.pdf`;
      const rel = await PdfImportService.mergePdfs(context, this.store.files, uris, outName);
      const abs = this.store.files.abs(rel);
      this.store.pulseLiveCapsule('PDF 合并完成', 100, 'done');
      const shared = await ShareService.shareFile(context, abs, '合并文档', '净扫 · 端侧合并 · 无水印');
      if (!shared) {
        promptAction.showToast({ message: '合并完成，已保存到本地导出目录' });
      }
    } catch (e) {
      const message = e instanceof Error ? e.message : 'PDF 合并失败，请检查文件后重试';
      promptAction.showToast({ message: message });
    } finally {
      this.busy = false;
      this.busyLabel = '';
    }
  }

  private toolSpecs(): ToolCardSpec[] {
    return [
      {
        key: 'table',
        title: '表格识别',
        subtitle: '系统表格控件 · 导出 xlsx',
        icon: $r('app.media.ic_cat_table'),
        badge: 'Beta',
        action: () => {
          this.openRoute('pages/TableOcrPage');
        }
      },
      {
        key: 'merge',
        title: 'PDF 合并',
        subtitle: '多选 PDF · 端侧原生拼接',
        icon: $r('app.media.ic_tool_merge'),
        badge: '',
        action: () => {
          this.mergePdfs();
        }
      },
      {
        key: 'import',
        title: '导入电子发票',
        subtitle: '解析 PDF 文本层 · 自动归档',
        icon: $r('app.media.ic_tool_import'),
        badge: '',
        action: () => {
          this.openRoute('pages/PdfImportPage');
        }
      },
      {
        key: 'idcard',
        title: '证件拼版',
        subtitle: '正反面合一 A4 · 无水印',
        icon: $r('app.media.ic_tool_idcard'),
        badge: '',
        action: () => {
          this.openRoute('pages/IdCardPage');
        }
      }
    ];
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
        NavHeader({ title: '工具' })
      }
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 12, right: 0, top: 4 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  toolCard(spec: ToolCardSpec) {
    Column({ space: 5 }) {
      Row() {
        Column() {
          Image(spec.icon)
            .width(18)
            .height(18)
            .fillColor($r('app.color.text_secondary'))
        }
        .width(34)
        .height(34)
        .borderRadius(10)
        .backgroundColor($r('app.color.fill_subtle'))
        .justifyContent(FlexAlign.Center)

        Blank()

        if (spec.badge.length > 0) {
          Text(spec.badge)
            .fontSize(9)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.brand_primary'))
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(6)
            .backgroundColor($r('app.color.brand_tint'))
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(spec.title)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
        .margin({ top: 4 })

      Text(spec.subtitle)
        .fontSize(11.5)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .constraintSize({ minHeight: 118 })
    .padding(14)
    .borderRadius(16)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 0.5, color: $r('app.color.divider') })
    .alignItems(HorizontalAlign.Start)
    .onClick(() => spec.action())
  }

  @Builder
  busyRow() {
    Row({ space: 10 }) {
      LoadingProgress()
        .width(18)
        .height(18)
        .color($r('app.color.brand_primary'))
      Text(this.busyLabel)
        .fontSize(12.5)
        .fontColor($r('app.color.text_secondary'))
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .borderRadius(12)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 0.5, color: $r('app.color.divider') })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  privacyNote() {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Image($r('app.media.ic_shield_offline'))
          .width(14)
          .height(14)
          .fillColor($r('app.color.text_muted'))
        Text('所有工具均为端侧处理、无水印、不上云。')
          .fontSize(11)
          .fontColor($r('app.color.text_muted'))
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)

      Text('PDF 合并使用系统 PDF Kit 在本地拼接页面；表格识别由系统 Vision Kit 表格控件在端侧完成，均不依赖网络。')
        .fontSize(10)
        .lineHeight(16)
        .fontColor($r('app.color.text_muted'))
        .textAlign(TextAlign.Center)
        .width('100%')
    }
    .width('100%')
    .padding({ top: 18, bottom: 12, left: 12, right: 12 })
    .alignItems(HorizontalAlign.Center)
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
              SubHeader({ title: '端侧工具箱', valueText: '4 个工具' })

              Row({ space: 10 }) {
                this.toolCard(this.toolSpecs()[0])
                this.toolCard(this.toolSpecs()[1])
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)

              Row({ space: 10 }) {
                this.toolCard(this.toolSpecs()[2])
                this.toolCard(this.toolSpecs()[3])
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)

              if (this.busy) {
                this.busyRow()
              }

              this.privacyNote()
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
