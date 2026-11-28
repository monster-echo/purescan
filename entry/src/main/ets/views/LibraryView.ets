import { AppStore } from '../services/AppStore';
import { NavHeader } from '../components/NavHeader';
import { HdsGroup } from '../components/HdsGroup';
import { HdsRow } from '../components/HdsRow';
import { DocumentDetail } from '../components/DocumentDetail';
import { LibraryListPane } from '../views/LibraryListPane';
import { ArchiveDoc } from '../logic/Model';

/**
 * 文档库 Tab（手机整页形态）。
 *
 * 设计文档 5.3 · 1：合并原「首页 + 归档库」，全局只保留一个扫描入口（标题右侧相机圆钮），
 * 点击标题旁的端侧锁展开 bindSheet 说明「不联网 / 不上云 / HUKS 加密」的端侧技术架构。
 */
@ComponentV2
export struct LibraryView {
  @Param onOpenScan: () => void = () => {};

  @Local store: AppStore = AppStore.getInstance();
  @Local showTrust: boolean = false;
  @Local showDetail: boolean = false;

  private openDoc(doc: ArchiveDoc): void {
    this.store.setSelectedDoc(doc.id);
    this.showDetail = true;
  }

  private openTools(): void {
    this.getUIContext().getRouter().pushUrl({ url: 'pages/ToolsPage' });
  }

  @Builder
  trustSheet() {
    Column({ space: 12 }) {
      Text('端侧处理架构')
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
      Text('净扫没有服务器：扫描、识别、抽取、归档、导出全部在本机完成。')
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))

      HdsGroup() {
        HdsRow({
          title: '网络访问权限',
          subtitle: 'module.json5 未声明 ohos.permission.INTERNET',
          valueText: '0 B',
          showSymbol: true,
          symbol: $r('sys.symbol.checkmark_circle_fill'),
          iconTint: $r('app.color.semantic_ok')
        })
        HdsRow({
          title: '端侧视觉与抽取',
          subtitle: 'Core Vision Kit 文字识别 · Natural Language Kit 实体抽取',
          valueText: '端侧',
          showSymbol: true,
          symbol: $r('sys.symbol.checkmark_circle_fill'),
          iconTint: $r('app.color.semantic_ok')
        })
        HdsRow({
          title: '硬件密钥保险箱',
          subtitle: 'HUKS 不可导出 AES-256 根密钥 + AES-GCM 认证加密',
          valueText: '已启用',
          showSymbol: true,
          symbol: $r('sys.symbol.checkmark_circle_fill'),
          iconTint: $r('app.color.semantic_ok')
        })
        HdsRow({
          title: '数据存放位置',
          subtitle: '应用私有沙箱 filesDir，其它应用不可直接访问',
          valueText: '本机',
          showDivider: false,
          showSymbol: true,
          symbol: $r('sys.symbol.folder_fill'),
          iconTint: $r('app.color.text_secondary')
        })
      }

      Text('系统权限只包含：生物特征识别（解锁保险箱）、代理提醒（到期通知）、振动（扫描反馈）。相机由系统扫描控件与系统相机选择器代持，相册与文件通过系统安全选择器临时授权。')
        .fontSize(11.5)
        .lineHeight(18)
        .fontColor($r('app.color.text_muted'))
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 28 })
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      NavHeader({
        title: '文档库',
        showLock: true,
        showScan: true,
        showTools: true,
        onLockClick: () => {
          this.showTrust = true;
        },
        onScanClick: () => this.onOpenScan(),
        onToolsClick: () => this.openTools()
      })

      LibraryListPane({
        compact: true,
        showSegment: true,
        onOpenDoc: (doc: ArchiveDoc) => this.openDoc(doc),
        onRequestScan: () => this.onOpenScan(),
        onOpenSearch: () => {
          this.getUIContext().getRouter().pushUrl({ url: 'pages/SearchPage' }).catch(() => {});
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
    .bindSheet(this.showDetail, this.detailSheet(), {
      height: SheetSize.LARGE,
      dragBar: true,
      showClose: true,
      title: { title: '文档详情' },
      backgroundColor: $r('app.color.bg_elevated'),
      onDisappear: () => {
        this.showDetail = false;
      }
    })
    .bindSheet(this.showTrust, this.trustSheet(), {
      height: 460,
      dragBar: true,
      showClose: true,
      title: { title: '端侧离线' },
      backgroundColor: $r('app.color.bg_elevated'),
      onDisappear: () => {
        this.showTrust = false;
      }
    })
  }

  @Builder
  detailSheet() {
    if (this.store.selectedDoc() !== null) {
      DocumentDetail({
        doc: this.store.selectedDoc() as ArchiveDoc,
        wide: false,
        onChanged: () => {},
        onClose: () => {
          this.showDetail = false;
        }
      })
    }
  }
}
