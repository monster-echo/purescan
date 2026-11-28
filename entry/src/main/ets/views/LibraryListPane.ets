import { promptAction } from '@kit.ArkUI';
import { AppStore, DocMonthGroup } from '../services/AppStore';
import { LibraryCategory } from '../common/Constants';
import { HdsSearch } from '../components/HdsSearch';
import { HdsSegment } from '../components/HdsSegment';
import { SubHeader } from '../components/SubHeader';
import { DocRow } from '../components/DocRow';
import { VaultGate } from '../components/VaultGate';
import { EmptyState } from '../components/EmptyState';
import { ArchiveDoc } from '../logic/Model';

/**
 * 文档库列表（手机整页 / PC 中栏共用）。
 *
 * - 手机：搜索框 + 4 段分段器（全部/发票/合同/保险箱）+ 按月分组列表；
 * - PC：由三栏工作台的左栏承担分类导航，这里只保留搜索 + 列表；
 * - 保险箱：原地生物解锁（不跳页），解锁后同一列表展示加密证件并支持一键重锁。
 */
@ComponentV2
export struct LibraryListPane {
  @Param compact: boolean = true;
  @Param showSegment: boolean = true;
  @Param onOpenDoc: (doc: ArchiveDoc) => void = () => {};
  @Param onRequestScan: () => void = () => {};
  /** 回车/搜索动作 → 独立搜索页（P07）。 */
  @Param onOpenSearch: () => void = () => {};

  @Local store: AppStore = AppStore.getInstance();
  @Local unlocking: boolean = false;
  @Local vaultMessage: string = '';

  private segmentItems(): string[] {
    return ['全部', '发票', '合同', '保险箱'];
  }

  private segmentIndex(): number {
    if (this.store.libraryCategory === 'invoice') return 1;
    if (this.store.libraryCategory === 'contract') return 2;
    if (this.store.libraryCategory === 'vault') return 3;
    return 0;
  }

  private categoryOf(index: number): LibraryCategory {
    if (index === 1) return 'invoice';
    if (index === 2) return 'contract';
    if (index === 3) return 'vault';
    return 'all';
  }

  private async unlockVault(): Promise<void> {
    this.unlocking = true;
    this.vaultMessage = '';
    const result = await this.store.unlockVault();
    this.unlocking = false;
    if (!result.ok) {
      this.vaultMessage = result.message;
      promptAction.showToast({ message: result.message });
    }
  }

  private async relockVault(): Promise<void> {
    await this.store.lockVault();
    promptAction.showToast({ message: '保险箱已锁定' });
  }

  @Builder
  groupBlock(group: DocMonthGroup) {
    Column() {
      SubHeader({
        title: this.store.libraryCategory === 'vault'
          ? (this.store.vaultUnlocked ? '加密证件' : '加密证件')
          : group.title,
        actionText: this.store.libraryCategory === 'vault' && this.store.vaultUnlocked ? '锁定' : '',
        onAction: () => {
          this.relockVault();
        },
        valueText: this.store.libraryCategory === 'vault'
          ? `${group.count} 份` : `${group.count} 份`
      })
      Column() {
        ForEach(group.docs, (doc: ArchiveDoc, index: number) => {
          DocRow({
            doc: doc,
            showDivider: index < group.docs.length - 1,
            selected: !this.compact && this.store.selectedDocId === doc.id,
            onTap: () => this.onOpenDoc(doc)
          })
        }, (doc: ArchiveDoc, index: number) => `${doc.id}_${doc.updatedAt}`)
      }
      .width('100%')
      .borderRadius(16)
      .backgroundColor($r('app.color.bg_card'))
      .border({ width: 0.5, color: $r('app.color.divider') })
      .clip(true)
    }
    .width('100%')
    .margin({ bottom: 6 })
  }

  build() {
    Column() {
      if (this.compact) {
        Column() {
          HdsSearch({
            text: this.store.libraryQuery,
            onTextChange: (value: string) => this.store.setLibraryQuery(value),
            onSubmit: () => {
              if (this.store.libraryQuery.trim().length > 0) this.onOpenSearch();
            }
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 2, bottom: 10 })

        if (this.showSegment) {
          Column() {
            HdsSegment({
              items: this.segmentItems(),
              selectedIndex: this.segmentIndex(),
              onSelect: (index: number) => {
                this.store.setLibraryCategory(this.categoryOf(index));
                this.vaultMessage = '';
                if (this.categoryOf(index) !== 'vault') {
                  // 离开保险箱 Tab 时不做隐式上锁：用户仍可切回来继续看（应用退后台才锁）
                }
              }
            })
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 10 })
        }
      } else {
        Column() {
          HdsSearch({
            text: this.store.libraryQuery,
            onTextChange: (value: string) => this.store.setLibraryQuery(value),
            onSubmit: () => {
              if (this.store.libraryQuery.trim().length > 0) this.onOpenSearch();
            }
          })
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 12, bottom: 8 })
      }

      Scroll() {
        Column() {
          if (this.store.libraryCategory === 'vault' && !this.store.vaultUnlocked) {
            VaultGate({
              unlocking: this.unlocking,
              message: this.vaultMessage,
              onUnlock: () => {
                this.unlockVault();
              }
            })
          } else if (this.store.docs.length === 0) {
            EmptyState({
              title: '本地文档库已清空',
              subtitle: '扫描或用系统扫描控件导入第一份文档；也可以先恢复内置演示数据。',
              actionText: '恢复演示',
              onAction: () => {
                this.store.restoreDemoData().then(() => {
                  promptAction.showToast({ message: '已恢复演示数据' });
                });
              }
            })
          } else if (this.store.filteredLibraryDocs().length === 0) {
            EmptyState({
              title: '无匹配文档',
              subtitle: '换个关键词或切换分类试试',
              actionText: this.store.libraryQuery.length > 0 ? '清空搜索' : '',
              onAction: () => this.store.setLibraryQuery('')
            })
          } else {
            ForEach(this.store.monthGroupsForLibrary(), (group: DocMonthGroup) => {
              this.groupBlock(group)
            }, (group: DocMonthGroup) => `${group.monthKey}_${group.count}_${group.docs.length}`)

            Row({ space: 6 }) {
              Image($r('app.media.ic_shield_offline'))
                .width(12)
                .height(12)
                .fillColor($r('app.color.text_muted'))
              Text('全部文档仅存本机沙箱 · 应用未申请网络权限')
                .fontSize(10.5)
                .fontColor($r('app.color.text_muted'))
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: 16, bottom: 24 })
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 8 })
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
