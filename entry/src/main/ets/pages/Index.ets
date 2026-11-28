import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { AppStore } from '../services/AppStore';
import { LibraryCategory } from '../common/Constants';
import { Layout } from '../common/Layout';
import { ArchiveDoc, DocPageMeta } from '../logic/Model';
import { LibraryView } from '../views/LibraryView';
import { LibraryListPane } from '../views/LibraryListPane';
import { ExpenseView } from '../views/ExpenseView';
import { SettingsView } from '../views/SettingsView';
import { DocumentDetail } from '../components/DocumentDetail';
import { PrivacyConsentDialog } from '../components/PrivacyConsentDialog';
import { LiveCapsule } from '../components/LiveCapsule';
import { BrandLoading } from '../components/BrandLoading';
import { EmptyState } from '../components/EmptyState';
import { SubHeader } from '../components/SubHeader';

/**
 * 应用主容器。
 *
 * 一套代码三种形态（设计文档 5.5 / 3.3）：
 *  - sm：底部 3 Tab（文档库 / 报销单 / 设置）+ 真实鸿蒙 Home 指示条（点击呼出小艺意图 Sheet）；
 *  - md：底部 3 Tab，内容居中限宽；
 *  - lg/xl：鸿蒙 PC 三栏工作台 —— 200vp 侧栏（新建扫描 + 分类计数 + 报销/设置）
 *            + 300vp 列表 + 自适应详情（白底票据预览 + 结构化键值表 + UDMF 拖拽区）。
 *
 * 这里同时负责：首屏隐私合规弹窗、外部唤起（快捷方式 / 服务卡片 / 用净扫打开 PDF 与图片）、
 * 长辈模式跳转、全局扫描入口。
 */
/** 路由参数：pages/LegalDocPage?docType=terms|privacy|membership。 */
interface LegalDocRouteParams {
  docType: string;
}

@Entry
@ComponentV2
struct Index {
  @Local store: AppStore = AppStore.getInstance();
  @Local bootHandled: boolean = false;
  @Local showXiaoyi: boolean = false;

  aboutToAppear(): void {
    this.store = AppStore.getInstance();
    this.waitForStore(0);
  }

  onPageShow(): void {
    this.consumePendingMenuCode();
  }

  /** 等 AppStore.init 完成后再消费外部唤起（Index 与 init 并行启动，不能假设已就绪）。 */
  private waitForStore(attempt: number): void {
    if (this.store.initialized) {
      this.handleBoot();
      return;
    }
    if (attempt > 50) return;
    setTimeout(() => {
      this.waitForStore(attempt + 1);
    }, 120);
  }

  private handleBoot(): void {
    if (this.bootHandled) return;
    this.bootHandled = true;
    this.consumeExternalUri();
    this.consumePendingMenuCode();
    if (this.store.settings.seniorMode) {
      setTimeout(() => {
        this.getUIContext().getRouter().pushUrl({ url: 'pages/SeniorHomePage' });
      }, 60);
    }
  }

  private consumePendingMenuCode(): void {
    const code = this.store.consumePendingMenuCode();
    if (!code) return;
    if (code === 'scan') {
      this.openScan();
    } else if (code === 'expense') {
      this.setTab(1);
    } else if (code === 'library') {
      this.setTab(0);
    }
  }

  private async consumeExternalUri(): Promise<void> {
    const uri = this.store.consumePendingExternalUri();
    if (!uri) return;
    const lower = uri.toLowerCase();
    if (lower.indexOf('.pdf') >= 0) {
      this.getUIContext().getRouter().pushUrl({
        url: 'pages/PdfImportPage',
        params: { uri: uri }
      });
      return;
    }
    // 图片：读进 staging 后直接进扫描处理页
    try {
      const sessionId = `ext_${Date.now()}`;
      const bytes = await this.store.files.readUriBytes(uri);
      const source = image.createImageSource(bytes.buffer);
      let width = 1240;
      let height = 1754;
      try {
        const info = await source.getImageInfo();
        width = info.size.width;
        height = info.size.height;
      } finally {
        source.release().catch(() => {});
      }
      const rel = await this.store.files.saveStaging(sessionId, 0, bytes);
      const page: DocPageMeta = {
        index: 0, imagePath: rel, thumbPath: rel, filter: 'enhance', width: width, height: height
      };
      this.getUIContext().getRouter().pushUrl({
        url: 'pages/ScanProcessPage',
        params: { pages: JSON.stringify([page]), categoryHint: '', sessionId: sessionId }
      });
    } catch (e) {
      promptAction.showToast({ message: '无法打开该文件，请从相册或文件重新导入' });
    }
  }

  private setTab(index: number): void {
    this.store.setActiveTab(index);
  }

  private openScan(): void {
    if (!this.store.canArchiveMore()) {
      promptAction.showToast({ message: '免费版最多归档 100 份，升级 Pro 可无限归档' });
      this.getUIContext().getRouter().pushUrl({ url: 'pages/ProStorePage' });
      return;
    }
    this.getUIContext().getRouter().pushUrl({ url: 'pages/ScanPage' });
  }

  private openRoute(url: string, params?: Object): void {
    this.getUIContext().getRouter().pushUrl({ url: url, params: params });
  }

  /** 法律文档页需要显式路由参数（ArkTS 不允许直接用对象字面量当实参）。 */
  private openLegal(docType: string): void {
    const params: LegalDocRouteParams = { docType: docType };
    this.openRoute('pages/LegalDocPage', params);
  }

  private terminateApp(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    context.terminateSelf();
  }

  // ---------------- 手机底部 Tab ----------------
  @Builder
  tabButton(index: number, label: string) {
    Column({ space: 3 }) {
      Image(index === 0 ? $r('app.media.ic_tab_library')
        : (index === 1 ? $r('app.media.ic_tab_expense') : $r('app.media.ic_tab_settings')))
        .width(24)
        .height(24)
        .fillColor(this.store.activeTab === index
          ? $r('app.color.brand_primary') : $r('app.color.text_muted'))
      Text(label)
        .fontSize(11)
        .fontWeight(this.store.activeTab === index ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.store.activeTab === index
          ? $r('app.color.brand_primary') : $r('app.color.text_muted'))
    }
    .layoutWeight(1)
    .height(56)
    .justifyContent(FlexAlign.Center)
    .onClick(() => this.setTab(index))
  }

  @Builder
  bottomDock() {
    Column() {
      Row() {
        this.tabButton(0, '文档库')
        this.tabButton(1, '报销单')
        this.tabButton(2, '设置')
      }
      .width('100%')
      .height(56)

      Row() {
        Row()
          .width(134)
          .height(5)
          .borderRadius(2.5)
          .backgroundColor($r('app.color.home_bar'))
      }
      .width('100%')
      .height(20)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        this.showXiaoyi = true;
      })
    }
    .width('100%')
    .padding({ bottom: 20 })
    .backgroundColor($r('app.color.bar_glass'))
    .backdropBlur(20)
    .border({ width: { top: 0.5 }, color: $r('app.color.divider') })
  }

  @Builder
  compactContent() {
    Column() {
      if (this.store.settings.liveViewEnabled && this.store.activeTab === 1) {
        Row() {
          LiveCapsule({
            text: this.store.liveCapsuleText,
            percent: this.store.liveCapsulePercent,
            visible: this.store.liveCapsuleVisible,
            tone: this.store.liveCapsuleTone,
            onTap: () => this.setTab(1)
          })
        }
        .width('100%')
        .height(26)
        .justifyContent(FlexAlign.Center)
      }

      if (this.store.activeTab === 0) {
        LibraryView({ onOpenScan: () => this.openScan() })
      } else if (this.store.activeTab === 1) {
        ExpenseView({
          onOpenPro: () => this.openRoute('pages/ProStorePage')
        })
      } else {
        SettingsView({
          onOpenPro: () => this.openRoute('pages/ProStorePage'),
          onOpenPrivacy: () => this.openRoute('pages/PrivacyPage'),
          onOpenReminder: () => this.openRoute('pages/ReminderSettingPage'),
          onOpenLegal: (docType: string) => this.openLegal(docType),
          onOpenSenior: () => this.openRoute('pages/SeniorHomePage')
        })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .clip(true)
  }

  // ---------------- PC / 平板三栏工作台 ----------------
  @Builder
  sidebarItem(label: string, count: number, category: LibraryCategory, selected: boolean) {
    Row() {
      Text(label)
        .fontSize(13)
        .fontWeight(selected ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(selected ? $r('app.color.text_primary') : $r('app.color.text_secondary'))
      Blank()
      Text(`${count}`)
        .fontSize(11.5)
        .fontColor($r('app.color.text_muted'))
    }
    .width('100%')
    .height(34)
    .padding({ left: 10, right: 10 })
    .borderRadius(9)
    .backgroundColor(selected ? $r('app.color.bg_card') : Color.Transparent)
    .onClick(() => {
      this.setTab(0);
      this.store.setLibraryCategory(category);
      if (category === 'vault' && !this.store.vaultUnlocked) {
        this.store.unlockVault().then((result) => {
          if (!result.ok) promptAction.showToast({ message: result.message });
        });
      }
    })
  }

  @Builder
  sidebar() {
    Column() {
      Row({ space: 9 }) {
        Image($r('app.media.ic_brand_purescan'))
          .width(30)
          .height(30)
          .borderRadius(8)
        Column({ space: 1 }) {
          Text('净扫')
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text('PureScan')
            .fontSize(10)
            .fontColor($r('app.color.text_muted'))
        }
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding({ left: 8, right: 8, top: 4, bottom: 14 })

      Button('新建扫描')
        .width('100%')
        .height(38)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor($r('app.color.brand_primary'))
        .borderRadius(10)
        .onClick(() => this.openScan())

      Column({ space: 2 }) {
        SubHeader({ title: '分类' })
        this.sidebarItem('全部文档', this.store.countByCategory('all'), 'all',
          this.store.activeTab === 0 && this.store.libraryCategory === 'all')
        this.sidebarItem('发票', this.store.countByCategory('invoice'), 'invoice',
          this.store.activeTab === 0 && this.store.libraryCategory === 'invoice')
        this.sidebarItem('合同', this.store.countByCategory('contract'), 'contract',
          this.store.activeTab === 0 && this.store.libraryCategory === 'contract')
        this.sidebarItem('保险箱', this.store.countByCategory('vault'), 'vault',
          this.store.activeTab === 0 && this.store.libraryCategory === 'vault')
      }
      .width('100%')
      .padding({ top: 14 })

      Divider()
        .color($r('app.color.divider'))
        .margin({ top: 10, bottom: 8 })

      Column({ space: 2 }) {
        Row() {
          Text('报销单')
            .fontSize(13)
            .fontWeight(this.store.activeTab === 1 ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.store.activeTab === 1
              ? $r('app.color.text_primary') : $r('app.color.text_secondary'))
          Blank()
          Text(`${this.store.checkedDocs().length} 张`)
            .fontSize(11.5)
            .fontColor($r('app.color.text_muted'))
        }
        .width('100%')
        .height(34)
        .padding({ left: 10, right: 10 })
        .borderRadius(9)
        .backgroundColor(this.store.activeTab === 1 ? $r('app.color.bg_card') : Color.Transparent)
        .onClick(() => this.setTab(1))

        Row() {
          Text('设置')
            .fontSize(13)
            .fontWeight(this.store.activeTab === 2 ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.store.activeTab === 2
              ? $r('app.color.text_primary') : $r('app.color.text_secondary'))
        }
        .width('100%')
        .height(34)
        .padding({ left: 10, right: 10 })
        .borderRadius(9)
        .backgroundColor(this.store.activeTab === 2 ? $r('app.color.bg_card') : Color.Transparent)
        .onClick(() => this.setTab(2))
      }
      .width('100%')

      Blank()

      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.lock'))
          .fontSize(13)
          .fontColor([$r('app.color.text_secondary')])
        Text('端侧离线')
          .fontSize(11.5)
          .fontColor($r('app.color.text_secondary'))
      }
      .width('100%')
      .padding({ left: 10, bottom: 6 })
    }
    .width(Layout.sidebarWidth(this.store.currentBreakpoint))
    .height('100%')
    .padding(12)
    .backgroundColor($r('app.color.bg_secondary'))
    .border({ width: { right: 0.5 }, color: $r('app.color.divider') })
  }

  @Builder
  workbenchDetail() {
    Column() {
      if (this.store.selectedDoc() !== null) {
        DocumentDetail({
          doc: this.store.selectedDoc() as ArchiveDoc,
          wide: true,
          onChanged: () => {},
          onClose: () => {}
        })
      } else {
        Column() {
          EmptyState({
            title: '选择一份文档',
            subtitle: '左侧列表中点选任意文档，这里会显示白底票据预览与结构化键值表。',
            actionText: '新建扫描',
            onAction: () => this.openScan()
          })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
      }
    }
    .layoutWeight(1)
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
  }

  @Builder
  workbench() {
    Row() {
      this.sidebar()

      if (this.store.activeTab === 0) {
        Column() {
          LibraryListPane({
            compact: false,
            showSegment: false,
            onOpenDoc: (doc: ArchiveDoc) => {
              this.store.setSelectedDoc(doc.id);
            },
            onOpenSearch: () => {
              this.openRoute('pages/SearchPage');
            }
          })
        }
        .width(Layout.listWidth(this.store.currentBreakpoint))
        .height('100%')
        .backgroundColor($r('app.color.bg_primary'))
        .border({ width: { right: 0.5 }, color: $r('app.color.divider') })

        this.workbenchDetail()
      } else if (this.store.activeTab === 1) {
        ExpenseView({
          compact: false,
          onOpenPro: () => this.openRoute('pages/ProStorePage')
        })
      } else {
        SettingsView({
          compact: false,
          onOpenPro: () => this.openRoute('pages/ProStorePage'),
          onOpenPrivacy: () => this.openRoute('pages/PrivacyPage'),
          onOpenReminder: () => this.openRoute('pages/ReminderSettingPage'),
          onOpenLegal: (docType: string) => this.openLegal(docType),
          onOpenSenior: () => this.openRoute('pages/SeniorHomePage')
        })
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  xiaoyiSheet() {
    Column({ space: 12 }) {
      Text('对小艺说：')
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
      this.xiaoyiRow('扫一张发票', '打开端侧文档扫描', () => {
        this.showXiaoyi = false;
        this.openScan();
      })
      this.xiaoyiRow('看看本月报销单', '跳转报销单并汇总勾选金额', () => {
        this.showXiaoyi = false;
        this.setTab(1);
      })
      this.xiaoyiRow('找一下去年的电费发票', '按 OCR 全文 + 字段检索', () => {
        this.showXiaoyi = false;
        this.setTab(0);
        this.store.setLibraryQuery('电费');
      })
      this.xiaoyiRow('设置合同到期提醒', '打开到期提醒设置', () => {
        this.showXiaoyi = false;
        this.openRoute('pages/ReminderSettingPage');
      })
      Text('当前为应用内入口演示。正式版通过 Intents Kit 注册「搜索/打开」意图，由小艺直接拉起对应页面。')
        .fontSize(11)
        .lineHeight(17)
        .fontColor($r('app.color.text_muted'))
        .padding({ top: 4 })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 26 })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  xiaoyiRow(title: string, subtitle: string, onTap: () => void) {
    Row({ space: 12 }) {
      Column() {
        SymbolGlyph($r('sys.symbol.wand_and_stars_fill'))
          .fontSize(18)
          .fontColor([$r('app.color.brand_primary')])
      }
      .width(32)
      .height(32)
      .borderRadius(9)
      .backgroundColor($r('app.color.brand_tint'))
      .justifyContent(FlexAlign.Center)

      Column({ space: 2 }) {
        Text(title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text(subtitle)
          .fontSize(11.5)
          .fontColor($r('app.color.text_secondary'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Image($r('app.media.ic_chevron_right'))
        .width(16)
        .height(16)
        .fillColor($r('app.color.text_muted'))
    }
    .width('100%')
    .padding({ top: 8, bottom: 8 })
    .onClick(() => onTap())
  }

  @Builder
  privacySheet() {
    PrivacyConsentDialog({
      onAgree: () => this.store.acceptPrivacyPolicy(),
      onDecline: () => this.terminateApp(),
      onOpenTerms: () => {
        this.store.showPrivacyDialog = false;
        this.openLegal('terms');
      },
      onOpenPrivacy: () => {
        this.store.showPrivacyDialog = false;
        this.openLegal('privacy');
      }
    })
  }

  build() {
    Stack() {
      if (!this.store.initialized) {
        BrandLoading({ text: '正在准备' })
      } else if (this.store.isWorkbench()) {
        this.workbench()
      } else {
        Column() {
          this.compactContent()
          this.bottomDock()
        }
        .width('100%')
        .height('100%')
      }

      Stack()
        .width(1)
        .height(1)
        .opacity(0)
        .bindSheet(this.store.showPrivacyDialog, this.privacySheet(), {
          height: '86%',
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          backgroundColor: $r('app.color.bg_elevated')
        })

    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
    .bindSheet(this.showXiaoyi, this.xiaoyiSheet(), {
      height: 420,
      dragBar: true,
      showClose: false,
      backgroundColor: $r('app.color.bg_elevated'),
      onDisappear: () => {
        this.showXiaoyi = false;
      }
    })

  }
}
