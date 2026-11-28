import { promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { AppStore } from '../services/AppStore';
import { NavHeader } from '../components/NavHeader';
import { HdsGroup } from '../components/HdsGroup';
import { HdsRow } from '../components/HdsRow';
import { HdsToggleRow } from '../components/HdsToggleRow';
import { SubHeader } from '../components/SubHeader';
import { PrivacyConsentDialog } from '../components/PrivacyConsentDialog';
import { ShareService } from '../services/ShareService';
import { AppConstants, PRIVACY_POINTS } from '../common/Constants';
import { formatBytes } from '../logic/Format';
import { StorageUsage } from '../services/FileStore';

/**
 * 设置 Tab（设计文档 5.4）。
 *
 * 严格按 4 组 ListItemGroup 构建：
 *   1. 会员与服务（净扫 Pro）
 *   2. 通用（深色模式 / 实况窗通知 / 自动边缘抓拍 / 长辈模式 / 到期提醒）
 *   3. 隐私与数据安全（权限管理 / 合规弹窗预览 / 导出本地备份 / 抹除数据）
 *   4. 关于与法律信息（用户协议 / 隐私政策 / 个人清单 / 第三方清单 / 意见反馈 / 关于）
 *
 * 所有东西都止于「本地」：没有账号、没有云同步、没有广告 SDK 开关。
 */
@ComponentV2
export struct SettingsView {
  @Param compact: boolean = true;
  @Param onOpenPro: () => void = () => {};
  @Param onOpenPrivacy: () => void = () => {};
  @Param onOpenReminder: () => void = () => {};
  @Param onOpenLegal: (docType: string) => void = () => {};
  @Param onOpenSenior: () => void = () => {};

  @Local store: AppStore = AppStore.getInstance();
  @Local showCompliance: boolean = false;
  @Local showFeedback: boolean = false;
  @Local feedbackText: string = '';
  @Local showAbout: boolean = false;
  @Local showTrust: boolean = false;
  @Local usage: StorageUsage = {
    docsBytes: 0, thumbsBytes: 0, vaultBytes: 0, exportsBytes: 0, cacheBytes: 0, totalBytes: 0
  };

  aboutToAppear(): void {
    this.refreshUsage();
  }

  private refreshUsage(): void {
    try {
      this.usage = this.store.files.storageUsage();
    } catch (_e) {
      // 首次启动 files 尚未 init 时忽略
    }
  }

  private async exportBackup(): Promise<void> {
    promptAction.showToast({ message: '正在打包本地加密备份…' });
    const result = await this.store.exportBackup();
    if (!result.ok) {
      promptAction.showToast({ message: result.error });
      return;
    }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    await ShareService.shareFile(context, result.absPath, result.fileName,
      '净扫本地加密备份 · 仅在本机生成');
    promptAction.showToast({ message: '本地备份已生成' });
    this.refreshUsage();
  }

  private confirmWipe(): void {
    this.getUIContext().showAlertDialog({
      title: '抹除全部本地数据',
      message: '将永久删除本机全部归档文档、报销记录与保险箱密钥，且不可撤销。建议先导出本地备份。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '确认抹除',
        fontColor: $r('app.color.semantic_danger'),
        action: () => {
          this.store.wipeAllData().then(() => {
            promptAction.showToast({ message: '已抹除全部本地数据' });
            this.refreshUsage();
          });
        }
      }
    });
  }

  @Builder
  proRow() {
    HdsRow({
      title: '净扫 Pro',
      subtitle: '零广告 · 无水印 · 全部功能端侧可用',
      valueText: this.store.proLabel(),
      valueMuted: false,
      showChevron: true,
      showDivider: false,
      showSymbol: true,
      symbol: $r('sys.symbol.crown'),
      iconTint: $r('app.color.accent_gold'),
      onTap: () => this.onOpenPro()
    })
  }

  @Builder
  generalGroup() {
    Column({ space: 6 }) {
      SubHeader({ title: '通用' })
      HdsGroup() {
        HdsToggleRow({
          title: '深色模式',
          subtitle: '跟随系统或手动固定深色纸张/画布',
          checked: this.store.settings.themeMode === 'dark',
          onToggle: (isOn: boolean) => {
            this.store.updateSettings({ themeMode: isOn ? 'dark' : 'light' });
          }
        })
        HdsToggleRow({
          title: '实况窗通知',
          subtitle: '导出与归档时在顶部展示进度胶囊',
          checked: this.store.settings.liveViewEnabled,
          onToggle: (isOn: boolean) => {
            this.store.updateSettings({ liveViewEnabled: isOn });
            this.store.liveCapsuleVisible = isOn;
          }
        })
        HdsToggleRow({
          title: '自动边缘抓拍',
          subtitle: '扫描取景框锁定纸张四角后自动拍摄',
          checked: this.store.settings.autoSnapEnabled,
          onToggle: (isOn: boolean) => {
            this.store.updateSettings({ autoSnapEnabled: isOn });
          }
        })
        HdsToggleRow({
          title: '长辈模式',
          subtitle: '首页仅保留 扫描 / 找文件 / 朗读 三大按钮',
          checked: this.store.settings.seniorMode,
          showDivider: true,
          onToggle: (isOn: boolean) => {
            this.store.updateSettings({ seniorMode: isOn });
            if (isOn) this.onOpenSenior();
          }
        })
        HdsRow({
          title: '到期提醒',
          subtitle: `合同/证件到期前 30 / 7 / 1 天提醒 · 已生效 ${this.store.reminders.length} 条`,
          valueText: this.store.reminders.length > 0 ? `${this.store.reminders.length} 条` : '未设置',
          showChevron: true,
          showDivider: false,
          showSymbol: true,
          symbol: $r('sys.symbol.timer'),
          onTap: () => this.onOpenReminder()
        })
      }
    }
    .width('100%')
  }

  @Builder
  privacyGroup() {
    Column({ space: 6 }) {
      SubHeader({ title: '隐私与数据安全' })
      HdsGroup() {
        HdsRow({
          title: '系统权限管理',
          subtitle: '相机由系统代持 · 生物识别仅使用时调用 · 未申请网络权限',
          valueText: '最小必要',
          showChevron: true,
          showSymbol: true,
          symbol: $r('sys.symbol.lock_fill'),
          onTap: () => this.onOpenPrivacy()
        })
        HdsRow({
          title: '隐私合规弹窗预览',
          subtitle: '首启弹窗 · 100% 端侧处理机制与最小权限说明',
          showChevron: true,
          showDivider: true,
          showSymbol: true,
          symbol: $r('sys.symbol.checkmark_circle'),
          onTap: () => {
            this.showCompliance = true;
          }
        })
        HdsRow({
          title: '导出本地备份',
          subtitle: this.store.settings.lastBackupAt > 0
            ? `上次导出 ${shortDateText(this.store.settings.lastBackupAt)}`
            : '生成 .psbak（manifest + 扫描件），不含保险箱',
          valueText: '.psbak',
          showChevron: true,
          showSymbol: true,
          symbol: $r('sys.symbol.folder_fill'),
          onTap: () => {
            this.exportBackup();
          }
        })
        HdsRow({
          title: '抹除全部本地数据',
          subtitle: '归档、报销记录与保险箱密钥一并擦除',
          danger: true,
          showChevron: true,
          showDivider: false,
          showSymbol: true,
          symbol: $r('sys.symbol.trash'),
          iconTint: $r('app.color.semantic_danger'),
          onTap: () => this.confirmWipe()
        })
      }

      // 存储占用（只读统计，帮助用户理解「数据都在本机」的体积）
      HdsGroup() {
        HdsRow({
          title: '本机数据占用',
          subtitle: `扫描件 ${formatBytes(this.usage.docsBytes)} · 缩略图 ${formatBytes(this.usage.thumbsBytes)} · 保险箱 ${formatBytes(this.usage.vaultBytes)}`,
          valueText: formatBytes(this.usage.totalBytes),
          showDivider: false,
          showSymbol: true,
          symbol: $r('sys.symbol.externaldrive'),
          onTap: () => this.refreshUsage()
        })
      }
    }
    .width('100%')
  }

  @Builder
  aboutGroup() {
    Column({ space: 6 }) {
      SubHeader({ title: '关于与法律信息' })
      HdsGroup() {
        HdsRow({
          title: '用户协议',
          showChevron: true,
          onTap: () => this.onOpenLegal('terms')
        })
        HdsRow({
          title: '隐私政策',
          showChevron: true,
          onTap: () => this.onOpenLegal('privacy')
        })
        HdsRow({
          title: '个人信息收集清单',
          subtitle: '仅本机处理，不收集、不上传',
          showChevron: true,
          onTap: () => this.onOpenLegal('privacy')
        })
        HdsRow({
          title: '第三方信息共享清单',
          valueText: '0 项',
          showChevron: true,
          onTap: () => this.showTrust = true
        })
        HdsRow({
          title: '意见反馈',
          valueText: AppConstants.SUPPORT_EMAIL,
          showChevron: true,
          onTap: () => {
            this.showFeedback = true;
          }
        })
        HdsRow({
          title: '关于净扫',
          subtitle: `Version ${AppConstants.APP_VERSION} (${AppConstants.APP_BUILD}) · ${AppConstants.ICP}`,
          showChevron: true,
          showDivider: false,
          onTap: () => {
            this.showAbout = true;
          }
        })
      }

      Text(`Version ${AppConstants.APP_VERSION} (${AppConstants.APP_BUILD}) · ${AppConstants.ICP}`)
        .fontSize(11)
        .fontColor($r('app.color.text_muted'))
        .width('100%')
        .textAlign(TextAlign.Center)
        .padding({ top: 12, bottom: 8 })
    }
    .width('100%')
  }

  @Builder
  feedbackSheet() {
    Column({ space: 14 }) {
      TextArea({ text: this.feedbackText, placeholder: '请描述你遇到的问题或功能建议…' })
        .height(120)
        .fontSize(14)
        .backgroundColor($r('app.color.bg_input'))
        .borderRadius(12)
        .padding(12)
        .onChange((value: string) => {
          this.feedbackText = value;
        })
      Text('反馈只在本机生成诊断信息；发送前你可以先导出本地备份自行留存。')
        .fontSize(11)
        .fontColor($r('app.color.text_secondary'))
      Button('复制反馈邮箱')
        .width('100%')
        .height(40)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor($r('app.color.brand_primary'))
        .borderRadius(20)
        .onClick(() => {
          ShareService.copyText(AppConstants.SUPPORT_EMAIL);
          this.showFeedback = false;
        })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 24 })
  }

  @Builder
  aboutSheet() {
    Column({ space: 12 }) {
      Image($r('app.media.ic_brand_purescan'))
        .width(64)
        .height(64)
        .borderRadius(16)
      Text('净扫 PureScan')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
      Text('零广告 · 不上云 · 100% 端侧处理的票据合同证件管家')
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
        .textAlign(TextAlign.Center)
      ForEach(PRIVACY_POINTS, (point: string) => {
        Row({ space: 6 }) {
          Text('·')
            .fontSize(13)
            .fontColor($r('app.color.text_muted'))
          Text(point)
            .fontSize(12)
            .lineHeight(18)
            .fontColor($r('app.color.text_secondary'))
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      }, (point: string) => point)
      Text(`Version ${AppConstants.APP_VERSION} (${AppConstants.APP_BUILD})\n${AppConstants.ICP}`)
        .fontSize(11)
        .fontColor($r('app.color.text_muted'))
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 12, bottom: 28 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  trustSheet() {
    Column({ space: 12 }) {
      Text('第三方信息共享清单')
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
      Text('净扫未集成任何第三方商业广告、埋点统计或追踪 SDK，也不向任何第三方共享数据。')
        .fontSize(13)
        .lineHeight(20)
        .fontColor($r('app.color.text_secondary'))
      HdsGroup() {
        HdsRow({ title: '广告 / 统计 SDK', valueText: '0 项', showDivider: true, showSymbol: true, symbol: $r('sys.symbol.checkmark_circle_fill'), iconTint: $r('app.color.semantic_ok') })
        HdsRow({ title: '网络请求', valueText: '0 次', showDivider: true, showSymbol: true, symbol: $r('sys.symbol.checkmark_circle_fill'), iconTint: $r('app.color.semantic_ok') })
        HdsRow({ title: '数据共享', valueText: '无', showDivider: false, showSymbol: true, symbol: $r('sys.symbol.checkmark_circle_fill'), iconTint: $r('app.color.semantic_ok') })
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 28 })
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      if (this.compact) {
        NavHeader({ title: '设置' })
      }

      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 6 }) {
            SubHeader({ title: '会员与服务' })
            HdsGroup() {
              this.proRow()
            }
          }
          .width('100%')

          this.generalGroup()
          this.privacyGroup()
          this.aboutGroup()
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: this.compact ? 0 : 16, bottom: 18 })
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
    .bindContentCover(this.showCompliance, this.complianceSheet(), {
      modalTransition: ModalTransition.DEFAULT,
      onDisappear: () => {
        this.showCompliance = false;
      }
    })
    .bindSheet(this.showFeedback, this.feedbackSheet(), {
      height: 360,
      dragBar: true,
      showClose: true,
      title: { title: '意见反馈' },
      backgroundColor: $r('app.color.bg_elevated'),
      onDisappear: () => {
        this.showFeedback = false;
      }
    })
    .bindSheet(this.showAbout, this.aboutSheet(), {
      height: 520,
      dragBar: true,
      showClose: true,
      title: { title: '关于净扫' },
      backgroundColor: $r('app.color.bg_elevated'),
      onDisappear: () => {
        this.showAbout = false;
      }
    })
    .bindSheet(this.showTrust, this.trustSheet(), {
      height: 380,
      dragBar: true,
      showClose: true,
      backgroundColor: $r('app.color.bg_elevated'),
      onDisappear: () => {
        this.showTrust = false;
      }
    })
  }

  @Builder
  complianceSheet() {
    PrivacyConsentDialog({
      onAgree: () => {
        this.showCompliance = false;
      },
      onDecline: () => {
        this.showCompliance = false;
      },
      onOpenTerms: () => {
        this.showCompliance = false;
        this.onOpenLegal('terms');
      },
      onOpenPrivacy: () => {
        this.showCompliance = false;
        this.onOpenLegal('privacy');
      }
    })
  }
}


/** 时间戳 → YYYY-MM-DD（备份行副标题用，避免依赖 toLocaleDateString）。 */
function shortDateText(timestamp: number): string {
  const date = new Date(timestamp);
  const y = date.getFullYear();
  const m = (date.getMonth() + 1).toString().padStart(2, '0');
  const d = date.getDate().toString().padStart(2, '0');
  return `${y}-${m}-${d}`;
}
