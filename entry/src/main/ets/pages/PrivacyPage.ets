import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { AppStore } from '../services/AppStore';
import { PageShell } from '../components/PageShell';
import { NavHeader } from '../components/NavHeader';
import { HdsGroup } from '../components/HdsGroup';
import { HdsRow } from '../components/HdsRow';
import { HdsToggleRow } from '../components/HdsToggleRow';
import { SubHeader } from '../components/SubHeader';
import { PermissionGuard, PermissionStatusRow } from '../services/PermissionGuard';
import { ShareService } from '../services/ShareService';
import { AppConstants } from '../common/Constants';
import { formatBytes, shortDateTime } from '../logic/Format';

/**
 * 隐私与安全（设计文档 5.4 分组 3、F09/F10、6.5/6.7）。
 *
 * 合规要点：
 *  - 应用锁只保存布尔开关，真正的生物识别在退后台锁定保险箱时由系统认证完成；
 *  - 权限清单只读展示「是否已授权」，不主动申请、不诱导开启，跳转系统设置由用户自行决定；
 *  - 网络访问行固定展示「0 次 · 未申请 INTERNET」，这是 module.json5 未声明网络权限的透明证明；
 *  - 抹除全部本地数据是破坏性操作，必须二次确认；导出本地备份是本机唯一的留存方式。
 */
@Entry
@ComponentV2
struct PrivacyPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local cacheBytes: number = 0;
  @Local busy: boolean = false;
  @Local permissionRows: PermissionStatusRow[] = [];

  aboutToAppear(): void {
    this.refreshUsage();
    this.refreshPermissions();
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  /** 从系统设置返回时刷新一次授权状态（用户在设置里可能刚改过权限）。 */
  onPageShow(): void {
    this.refreshPermissions();
  }

  private refreshPermissions(): void {
    try {
      this.permissionRows = PermissionGuard.rows();
    } catch (_e) {
      this.permissionRows = [];
    }
  }

  private abilityContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private refreshUsage(): void {
    try {
      this.cacheBytes = this.store.files.storageUsage().cacheBytes;
    } catch (_e) {
      // files 尚未 init（极端情况下直接深链进入页面）时保持 0
    }
  }

  private onAppLockToggle(enabled: boolean): void {
    this.store.updateSettings({ appLockEnabled: enabled }).catch(() => {});
    promptAction.showToast({ message: enabled ? '应用锁已开启，退到后台自动锁定' : '应用锁已关闭' });
  }

  /** 导出本地加密备份：生成 .psbak 后立刻拉起系统分享，由用户决定存到哪里。 */
  private async exportBackup(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    promptAction.showToast({ message: '正在打包本地加密备份…' });
    try {
      const result = await this.store.exportBackup();
      if (!result.ok) {
        promptAction.showToast({ message: result.error });
        return;
      }
      await ShareService.shareFile(this.abilityContext(), result.absPath, result.fileName,
        '净扫本地加密备份');
      promptAction.showToast({ message: '本地备份已生成' });
      this.refreshUsage();
    } catch (_e) {
      promptAction.showToast({ message: '备份导出失败，请检查存储空间后重试' });
    } finally {
      this.busy = false;
    }
  }

  private clearCache(): void {
    try {
      this.store.files.clearCache();
      this.refreshUsage();
      promptAction.showToast({ message: '缓存已清空，归档与保险箱不受影响' });
    } catch (_e) {
      promptAction.showToast({ message: '清空缓存失败，请稍后重试' });
    }
  }

  /** 二次确认后真正执行抹除：await store.wipeAllData()，失败给出可重试提示。 */
  private async doWipe(): Promise<void> {
    try {
      await this.store.wipeAllData();
      this.refreshUsage();
      promptAction.showToast({ message: '已抹除全部本地数据' });
    } catch (_e) {
      promptAction.showToast({ message: '抹除失败，请稍后重试' });
    }
  }

  private confirmWipe(): void {
    this.getUIContext().showAlertDialog({
      title: '抹除全部本地数据',
      message: '将永久删除本机全部归档文档、报销记录、到期提醒与保险箱密钥，且不可撤销。建议先导出本地备份。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '确认抹除',
        fontColor: $r('app.color.semantic_danger'),
        action: () => {
          this.doWipe();
        }
      }
    });
  }

  private openLegal(docType: string): void {
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/LegalDocPage',
      params: { docType: docType }
    });
  }

  @Builder
  backRow() {
    Row({ space: 2 }) {
      Image($r('app.media.ic_chevron_left'))
        .width(16)
        .height(16)
        .fillColor($r('app.color.text_primary'))
      Text('返回')
        .fontSize(14)
        .fontColor($r('app.color.text_primary'))
    }
    .width('100%')
    .height(44)
    .padding({ left: 12 })
    .alignItems(VerticalAlign.Center)
    .accessibilityText('返回上一页')
    .onClick(() => {
      this.getUIContext().getRouter().back();
    })
  }

  @Builder
  appLockGroup() {
    Column({ space: 6 }) {
      SubHeader({ title: '应用锁' })
      HdsGroup() {
        HdsToggleRow({
          title: '应用锁',
          subtitle: '退到后台自动锁定保险箱，回到前台需生物识别解锁',
          checked: this.store.settings.appLockEnabled,
          showDivider: false,
          onToggle: (isOn: boolean) => {
            this.onAppLockToggle(isOn);
          }
        })
      }
    }
    .width('100%')
  }

  @Builder
  permissionRow(row: PermissionStatusRow, showDivider: boolean) {
    Column() {
      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text(row.label)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
          Text(row.desc)
            .fontSize(12)
            .lineHeight(17)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Row({ space: 6 }) {
          Column()
            .width(6)
            .height(6)
            .borderRadius(3)
            .backgroundColor(row.granted
              ? $r('app.color.semantic_ok') : $r('app.color.text_muted'))
          Text(row.value)
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
          Image($r('app.media.ic_chevron_right'))
            .width(16)
            .height(16)
            .fillColor($r('app.color.text_muted'))
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      if (showDivider) {
        Divider()
          .color($r('app.color.divider'))
          .margin({ left: 16 })
      }
    }
    .width('100%')
    .accessibilityText(`${row.label}，${row.value}，点击打开系统设置`)
    .onClick(() => {
      PermissionGuard.openAppSettings(this.abilityContext());
    })
  }

  @Builder
  permissionGroup() {
    Column({ space: 6 }) {
      SubHeader({ title: '系统权限管理' })
      HdsGroup() {
        HdsRow({
          title: '网络访问记录',
          subtitle: '未声明 ohos.permission.INTERNET，扫描/OCR/导出全部端侧完成',
          valueText: `${AppConstants.NETWORK_REQUESTS} 次 · 未申请 INTERNET`,
          showDivider: true,
          showSymbol: true,
          symbol: $r('sys.symbol.lock_fill'),
          iconTint: $r('app.color.semantic_ok'),
          onTap: () => {}
        })
        ForEach(this.permissionRows, (row: PermissionStatusRow, index: number) => {
          this.permissionRow(row, index < this.permissionRows.length - 1)
        }, (row: PermissionStatusRow) => `${row.permission}_${row.granted ? 'on' : 'off'}_${row.value}`)
      }
    }
    .width('100%')
  }

  @Builder
  dataGroup() {
    Column({ space: 6 }) {
      SubHeader({ title: '数据与备份' })
      HdsGroup() {
        HdsRow({
          title: '导出本地加密备份',
          subtitle: this.store.settings.lastBackupAt > 0
            ? `上次备份 ${shortDateTime(this.store.settings.lastBackupAt)}`
            : '生成 .psbak（manifest + 扫描件，不含保险箱）',
          valueText: this.busy ? '打包中…' : '.psbak',
          showChevron: true,
          showSymbol: true,
          symbol: $r('sys.symbol.folder_fill'),
          onTap: () => {
            this.exportBackup();
          }
        })
        HdsRow({
          title: '清空缓存',
          subtitle: `当前缓存占用 ${formatBytes(this.cacheBytes)} · 不影响归档与保险箱`,
          showChevron: true,
          showSymbol: true,
          symbol: $r('sys.symbol.arrow_clockwise'),
          onTap: () => {
            this.clearCache();
          }
        })
        HdsRow({
          title: '抹除全部本地数据',
          subtitle: '归档、报销记录、提醒与保险箱密钥一并擦除，不可撤销',
          danger: true,
          showChevron: true,
          showDivider: false,
          showSymbol: true,
          symbol: $r('sys.symbol.trash'),
          iconTint: $r('app.color.semantic_danger'),
          onTap: () => {
            this.confirmWipe();
          }
        })
      }
    }
    .width('100%')
  }

  @Builder
  legalFooter() {
    Column({ space: 8 }) {
      Text('净扫不设账号体系，不集成第三方 SDK，不申请网络权限；以上数据全部只保存在本机。')
        .fontSize(11)
        .lineHeight(17)
        .fontColor($r('app.color.text_muted'))
        .textAlign(TextAlign.Center)
        .width('100%')

      Row({ space: 6 }) {
        Text('《隐私政策》')
          .fontSize(12)
          .fontColor($r('app.color.brand_primary'))
          .padding({ left: 6, right: 6, top: 4, bottom: 4 })
          .onClick(() => {
            this.openLegal('privacy');
          })
        Text('·')
          .fontSize(12)
          .fontColor($r('app.color.text_muted'))
        Text('《用户协议》')
          .fontSize(12)
          .fontColor($r('app.color.brand_primary'))
          .padding({ left: 6, right: 6, top: 4, bottom: 4 })
          .onClick(() => {
            this.openLegal('terms');
          })
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
    }
    .width('100%')
    .padding({ top: 4, bottom: 14 })
  }

  build() {
    Stack() {
      PageShell({ breakpoint: this.store.currentBreakpoint }) {
        Column() {
          this.backRow()
          NavHeader({ title: '隐私与安全' })

          Scroll() {
            Column({ space: 12 }) {
              this.appLockGroup()
              this.permissionGroup()
              this.dataGroup()
              this.legalFooter()
            }
            .width('100%')
            .padding({ left: 16, right: 16, bottom: 12 })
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
