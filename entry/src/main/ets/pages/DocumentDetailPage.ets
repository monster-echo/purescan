import { promptAction } from '@kit.ArkUI';
import { AppStore } from '../services/AppStore';
import { ArchiveDoc } from '../logic/Model';
import { Layout } from '../common/Layout';
import { PageShell } from '../components/PageShell';
import { NavHeader } from '../components/NavHeader';
import { DocumentDetail } from '../components/DocumentDetail';
import { EmptyState } from '../components/EmptyState';

/** 路由参数：pages/DocumentDetailPage?docId=xxx（router.pushUrl 传 params.docId）。 */
interface DocumentDetailRouteParams {
  docId?: string;
}

/**
 * 文档详情（P08 路由版，手机 / 平板 / PC 通用）。
 *
 * 复用共享组件 DocumentDetail：本页只负责「路由参数 → 文档数据 → 页面骨架」三件事，
 *  - 从 router params.docId 取文档；缺失时退回 store.selectedDocId；
 *  - 找不到文档 → EmptyState + 返回；
 *  - 保险箱文档未解锁 → 顶部锁定提示条 + 原地调用 store.unlockVault()，解锁后从
 *    store.getDoc 重新取数据并 @Local doc 刷新（同时借 if 分支切换让 DocumentDetail 重挂载，
 *    重新解密并加载真实扫描件）；
 *  - 桌面三栏断点 wide=true，手机 wide=false；深色/浅色全部走颜色 Token。
 *
 * 降级：
 *  - 文档被删除 / 参数丢失 → 空态返回，不白屏；
 *  - 生物识别失败 → toast 系统返回的原因，保持锁定态（不假解锁）。
 */
@Entry
@ComponentV2
struct DocumentDetailPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local doc: ArchiveDoc = DetailPagePlaceholder.build();
  @Local docId: string = '';
  @Local missing: boolean = false;
  @Local unlocking: boolean = false;

  aboutToAppear(): void {
    let id = '';
    try {
      const params = this.getUIContext().getRouter().getParams() as DocumentDetailRouteParams | undefined;
      if (params && params.docId && params.docId.length > 0) {
        id = params.docId;
      }
    } catch (_e) {
      // 无路由参数时退回工作台当前选中文档
    }
    if (id.length === 0) {
      id = this.store.selectedDocId;
    }
    this.docId = id;
    this.refresh();
  }

  onPageShow(): void {
    // 从其它页面返回（校对字段 / 分享 / 解锁）后同步一次最新数据
    if (this.docId.length > 0) {
      this.refresh();
    }
  }

  private refresh(): void {
    const found = this.store.getDoc(this.docId);
    if (found !== null) {
      this.doc = found;
      this.missing = false;
    } else {
      this.missing = true;
    }
  }

  private goBack(): void {
    try {
      this.getUIContext().getRouter().back();
    } catch (_e) {
      // 路由栈异常时保持当前页
    }
  }

  private isVaultLocked(): boolean {
    return this.doc.inVault && !this.store.vaultUnlocked;
  }

  private async unlockVault(): Promise<void> {
    if (this.unlocking) {
      return;
    }
    this.unlocking = true;
    try {
      const result = await this.store.unlockVault();
      if (!result.ok) {
        promptAction.showToast({ message: result.message });
        return;
      }
      // 解锁后重新取文档：@Local doc 更新 + 分支切换让详情重新解密页图
      this.refresh();
      promptAction.showToast({ message: '保险箱已解锁' });
    } catch (_e) {
      promptAction.showToast({ message: '解锁失败，请稍后重试' });
    } finally {
      this.unlocking = false;
    }
  }

  private navTitle(): string {
    if (this.missing || this.doc.title.length === 0) {
      return '文档详情';
    }
    return this.doc.title;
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
        NavHeader({ title: this.navTitle() })
      }
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 12, right: 0, top: 4 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  lockedBanner() {
    Row({ space: 10 }) {
      Column() {
        SymbolGlyph($r('sys.symbol.lock_fill'))
          .fontSize(16)
          .fontColor([$r('app.color.brand_primary')])
      }
      .width(30)
      .height(30)
      .borderRadius(9)
      .backgroundColor($r('app.color.brand_tint'))
      .justifyContent(FlexAlign.Center)

      Column({ space: 2 }) {
        Text('保险箱内容已加密')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text('通过人脸 / 指纹解锁后可查看原始扫描件与完整字段')
          .fontSize(11)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Button(this.unlocking ? '核验中' : '解锁')
        .height(30)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor($r('app.color.brand_primary'))
        .borderRadius(15)
        .enabled(!this.unlocking)
        .opacity(this.unlocking ? 0.6 : 1)
        .onClick(() => {
          this.unlockVault();
        })
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(14)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 0.5, color: $r('app.color.border_hairline') })
    .margin({ left: 16, right: 16, top: 6, bottom: 4 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  detailBody() {
    Column() {
      DocumentDetail({
        doc: this.doc,
        wide: this.store.isWorkbench(),
        onChanged: () => {
          this.refresh();
        },
        onClose: () => {
          this.refresh();
          this.goBack();
        }
      })
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  missingBody() {
    Column() {
      EmptyState({
        title: '文档不存在',
        subtitle: '它可能已被删除，或当前设备上还没有这份文档。返回文档库重新选择即可。',
        actionText: '返回',
        onAction: () => this.goBack()
      })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  build() {
    Stack() {
      PageShell({
        breakpoint: this.store.currentBreakpoint,
        maxWidth: Layout.detailMax(this.store.currentBreakpoint)
      }) {
        Column() {
          this.navBar()

          if (this.missing) {
            this.missingBody()
          } else if (this.isVaultLocked()) {
            this.lockedBanner()
            this.detailBody()
          } else {
            this.detailBody()
          }
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
  }
}

/** @Param doc 不能为 null，给路由页一个安全的空文档占位。 */
class DetailPagePlaceholder {
  static build(): ArchiveDoc {
    return {
      id: '',
      title: '',
      category: 'other',
      tags: [],
      date: '',
      createdAt: 0,
      updatedAt: 0,
      paperType: '',
      sealText: '',
      fields: [],
      ocrText: '',
      amountCents: 0,
      expiryDate: '',
      inVault: false,
      duplicate: false,
      lowConfidenceKey: '',
      pages: [],
      checked: false,
      reimbursed: false,
      source: 'demo'
    };
  }
}
