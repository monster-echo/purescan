import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { AppStore } from '../services/AppStore';
import { PageShell } from '../components/PageShell';
import { NavHeader } from '../components/NavHeader';
import { HdsGroup } from '../components/HdsGroup';
import { HdsRow } from '../components/HdsRow';
import { SubHeader } from '../components/SubHeader';
import { ReminderService } from '../services/ReminderService';
import { ArchiveDoc, ReminderRecord } from '../logic/Model';
import { daysUntil } from '../logic/Format';

/**
 * 到期提醒设置（设计文档 F14、5.4 通用分组）。
 *
 * 合规要点：
 *  - 提醒走 HarmonyOS 系统代理提醒（reminderAgent），不需要应用常驻后台，也不做任何后台轮询；
 *  - 首次进入页面才请求通知授权，用户拒绝时明确告知降级为「应用内倒计时」，不反复弹权限；
 *  - 代理提醒受华为侧能力管控，未开通时记录 reminderId = -1，页面标注「应用内倒计时」，不阻塞归档；
 *  - 免费版最多同时生效 3 条提醒，额度统一读 AppStore.reminderLimit()，不在页面写死数字。
 */
@Entry
@ComponentV2
struct ReminderSettingPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local notificationEnabled: boolean = false;
  @Local permissionChecked: boolean = false;
  @Local busy: boolean = false;

  aboutToAppear(): void {
    this.checkNotification();
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private abilityContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  /** 首次进入请求通知授权，并展示当前状态。 */
  private async checkNotification(): Promise<void> {
    this.permissionChecked = false;
    try {
      const granted: boolean = await ReminderService.requestNotificationPermission(this.abilityContext());
      this.notificationEnabled = granted;
    } catch (_e) {
      this.notificationEnabled = false;
    } finally {
      this.permissionChecked = true;
    }
  }

  /** 通知权限的说明文案：未开启时明确告知降级方式与开启位置。 */
  private notificationSubtitle(): string {
    if (this.permissionChecked && !this.notificationEnabled) {
      return '未开启：到期提醒降级为应用内倒计时，可在系统设置开启';
    }
    return '代理提醒提前 30/7/1 天发送，不需常驻后台';
  }

  private async removeReminder(record: ReminderRecord): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    try {
      await this.store.removeReminder(record);
      promptAction.showToast({ message: '已删除该条到期提醒' });
    } catch (_e) {
      promptAction.showToast({ message: '删除失败，请稍后重试' });
    } finally {
      this.busy = false;
    }
  }

  private remainingText(expiryDate: string): string {
    const days = daysUntil(expiryDate);
    if (!Number.isFinite(days)) return '';
    if (days < 0) return '已过期';
    if (days === 0) return '今天到期';
    return `剩 ${days} 天`;
  }

  private backToLibrary(): void {
    // 提醒页通常由设置页或首页进入，返回即回到上一层的文档库 / 设置
    this.getUIContext().getRouter().back();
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
  intro() {
    Row({ space: 10 }) {
      SymbolGlyph($r('sys.symbol.timer'))
        .fontSize(18)
        .fontColor([$r('app.color.text_secondary')])
      Text('合同 / 证件抽取出到期日后，系统代理提醒会在提前 30 / 7 / 1 天通知你；'
        + '提醒由系统在应用退出后继续代理，不需要常驻后台。')
        .fontSize(12)
        .lineHeight(18)
        .fontColor($r('app.color.text_secondary'))
        .layoutWeight(1)
    }
    .width('100%')
    .padding(14)
    .borderRadius(14)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 0.5, color: $r('app.color.divider') })
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  notificationGroup() {
    Column({ space: 6 }) {
      SubHeader({ title: '通知权限' })
      HdsGroup() {
        HdsRow({
          title: '通知权限',
          subtitle: this.notificationSubtitle(),
          valueText: this.permissionChecked
            ? (this.notificationEnabled ? '已开启' : '未开启') : '检测中…',
          showDivider: false,
          showChevron: true,
          showSymbol: true,
          symbol: this.notificationEnabled
            ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.exclamationmark_circle'),
          iconTint: this.notificationEnabled
            ? $r('app.color.semantic_ok') : $r('app.color.dot_warn'),
          onTap: () => {
            this.checkNotification();
          }
        })
      }
    }
    .width('100%')
  }

  @Builder
  reminderRow(record: ReminderRecord, showDivider: boolean) {
    Column() {
      Row({ space: 10 }) {
        Column({ space: 4 }) {
          Text(record.docTitle)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Row({ space: 6 }) {
            Text(`到期日 ${record.expiryDate}`)
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
            Text(`提前 ${record.advanceDays} 天`)
              .fontSize(10)
              .fontColor($r('app.color.text_secondary'))
              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
              .borderRadius(4)
              .backgroundColor($r('app.color.fill_subtle'))
            if (record.reminderId < 0) {
              Text('应用内倒计时')
                .fontSize(10)
                .fontColor($r('app.color.dot_warn'))
                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                .borderRadius(4)
                .backgroundColor($r('app.color.fill_subtle'))
            }
          }
          .alignItems(VerticalAlign.Center)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Text('删除')
          .fontSize(13)
          .fontColor($r('app.color.semantic_danger'))
          .padding({ left: 8, right: 8, top: 6, bottom: 6 })
          .accessibilityText(`删除《${record.docTitle}》的到期提醒`)
          .onClick(() => {
            this.removeReminder(record);
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 12 })
      .alignItems(VerticalAlign.Center)

      if (showDivider) {
        Divider()
          .color($r('app.color.divider'))
          .margin({ left: 16 })
      }
    }
    .width('100%')
  }

  @Builder
  activeGroup() {
    Column({ space: 6 }) {
      SubHeader({
        title: '当前生效的提醒',
        valueText: `${this.store.reminders.length} 条`
      })
      HdsGroup() {
        if (this.store.reminders.length === 0) {
          HdsRow({
            title: '暂无生效提醒',
            subtitle: '归档合同或证件时填写到期日，系统会自动创建提前 30 / 7 / 1 天的提醒',
            showDivider: false
          })
        } else {
          ForEach(this.store.reminders, (record: ReminderRecord, index: number) => {
            this.reminderRow(record, index < this.store.reminders.length - 1)
          }, (record: ReminderRecord) => `${record.docId}_${record.advanceDays}`)
        }
      }

      if (!this.store.isPro()) {
        Text(`免费版最多同时生效 ${this.store.reminderLimit()} 条提醒，升级 Pro 可无限添加。`)
          .fontSize(11)
          .fontColor($r('app.color.text_muted'))
          .width('100%')
          .padding({ left: 4 })
      }
    }
    .width('100%')
  }

  @Builder
  upcomingRow(doc: ArchiveDoc, showDivider: boolean) {
    Column() {
      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text(doc.title)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(`到期日 ${doc.expiryDate}`)
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Text(this.remainingText(doc.expiryDate))
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(daysUntil(doc.expiryDate) <= 7
            ? $r('app.color.dot_warn') : $r('app.color.text_secondary'))
        Image($r('app.media.ic_chevron_right'))
          .width(16)
          .height(16)
          .fillColor($r('app.color.text_muted'))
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
    .accessibilityText(`《${doc.title}》${this.remainingText(doc.expiryDate)}，点击回到文档库`)
    .onClick(() => {
      this.backToLibrary();
    })
  }

  @Builder
  upcomingGroup() {
    Column({ space: 6 }) {
      SubHeader({
        title: '即将到期',
        valueText: `${this.store.upcomingExpiries(60).length} 份`
      })
      HdsGroup() {
        if (this.store.upcomingExpiries(60).length === 0) {
          HdsRow({
            title: '近 60 天没有即将到期的文档',
            subtitle: '在文档详情里补填到期日，即可自动生成提醒',
            showDivider: false
          })
        } else {
          ForEach(this.store.upcomingExpiries(60), (doc: ArchiveDoc, index: number) => {
            this.upcomingRow(doc, index < this.store.upcomingExpiries(60).length - 1)
          }, (doc: ArchiveDoc) => `${doc.id}_${doc.expiryDate}`)
        }
      }
    }
    .width('100%')
  }

  build() {
    Stack() {
      PageShell({ breakpoint: this.store.currentBreakpoint }) {
        Column() {
          this.backRow()
          NavHeader({ title: '到期提醒' })

          Scroll() {
            Column({ space: 12 }) {
              this.intro()
              this.notificationGroup()
              this.activeGroup()
              this.upcomingGroup()
            }
            .width('100%')
            .padding({ left: 16, right: 16, bottom: 20 })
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
