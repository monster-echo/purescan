import { reminderAgentManager } from '@kit.BackgroundTasksKit';
import { notificationManager } from '@kit.NotificationKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ArchiveDoc, ReminderRecord } from '../logic/Model';
import { AppConstants } from '../common/Constants';
import { daysUntil } from '../logic/Format';

const LOG_TAG = 'PureScanReminder';

/**
 * 到期提醒（后台代理提醒）。
 *
 * 合同 / 证件归档时抽取到到期日，注册提前 30 / 7 / 1 天的本地提醒；
 * 代理提醒由系统在应用退出后继续代理，不需要常驻后台。
 *
 * 注意：代理提醒在手机/平板/PC 上受华为侧管控，需向 hwpush@huawei.com 申请权益；
 * 未开通时 publishReminder 会失败，此时降级为「应用内倒计时卡片」，不阻塞归档。
 */
export class ReminderService {
  /** 默认提前提醒天数（与设计文档 F14 一致）。 */
  static readonly ADVANCES: number[] = [30, 7, 1];

  static isSupported(): boolean {
    try {
      return canIUse('SystemCapability.Notification.ReminderAgent');
    } catch (_e) {
      return false;
    }
  }

  /** 首次发布提醒前请求通知授权；用户拒绝时提醒无法展示。 */
  static async requestNotificationPermission(context: common.UIAbilityContext): Promise<boolean> {
    try {
      const enabled = await notificationManager.isNotificationEnabled();
      if (enabled) return true;
      // requestEnableNotification 只负责弹授权框（Promise<void>），是否放行要看回读结果。
      await notificationManager.requestEnableNotification(context);
      return await notificationManager.isNotificationEnabled();
    } catch (e) {
      hilog.info(0x0001, LOG_TAG, 'notification permission: %{public}s',
        e instanceof Error ? e.message : JSON.stringify(e));
      return false;
    }
  }

  /** 为一份文档注册全部提前天数的提醒；返回成功发布的记录。 */
  static async publishForDoc(context: common.UIAbilityContext, doc: ArchiveDoc,
    advances: number[] = ReminderService.ADVANCES): Promise<ReminderRecord[]> {
    const records: ReminderRecord[] = [];
    if (!doc.expiryDate) return records;
    const remaining = daysUntil(doc.expiryDate);
    for (const advance of advances) {
      if (remaining < advance) continue;
      const record = await ReminderService.publishOne(context, doc, advance);
      if (record) records.push(record);
    }
    return records;
  }

  private static async publishOne(context: common.UIAbilityContext, doc: ArchiveDoc,
    advanceDays: number): Promise<ReminderRecord | null> {
    const record: ReminderRecord = {
      docId: doc.id,
      docTitle: doc.title,
      expiryDate: doc.expiryDate,
      advanceDays: advanceDays,
      reminderId: -1,
      createdAt: Date.now()
    };
    if (!ReminderService.isSupported()) return record;
    const target = new Date(`${doc.expiryDate}T09:00:00`);
    target.setDate(target.getDate() - advanceDays);
    if (target.getTime() <= Date.now()) return null;
    const notificationId = ReminderService.notificationId(doc.id, advanceDays);
    const request: reminderAgentManager.ReminderRequestCalendar = {
      reminderType: reminderAgentManager.ReminderType.REMINDER_TYPE_CALENDAR,
      dateTime: {
        year: target.getFullYear(),
        month: target.getMonth() + 1,
        day: target.getDate(),
        hour: target.getHours(),
        minute: target.getMinutes(),
        second: 0
      },
      actionButton: [
        {
          title: '知道了',
          type: reminderAgentManager.ActionButtonType.ACTION_BUTTON_TYPE_CLOSE
        }
      ],
      wantAgent: {
        pkgName: AppConstants.BUNDLE_NAME,
        abilityName: 'EntryAbility'
      },
      title: `《${doc.title}》${advanceDays} 天后到期`,
      content: `到期日 ${doc.expiryDate}，点击查看并处理续期/换证`,
      expiredContent: `《${doc.title}》已到期`,
      notificationId: notificationId,
      slotType: notificationManager.SlotType.SOCIAL_COMMUNICATION
    };
    try {
      const reminderId = await reminderAgentManager.publishReminder(request);
      record.reminderId = reminderId;
      hilog.info(0x0001, LOG_TAG, 'reminder published id=%{public}d advance=%{public}d', reminderId, advanceDays);
      return record;
    } catch (e) {
      hilog.warn(0x0001, LOG_TAG, 'publish failed: %{public}s',
        e instanceof Error ? e.message : JSON.stringify(e));
      // 管控未开通/无权限时仍返回记录（reminderId=-1），首页会显示应用内倒计时
      return record;
    }
  }

  static async cancel(reminderId: number): Promise<void> {
    if (reminderId < 0 || !ReminderService.isSupported()) return;
    try {
      await reminderAgentManager.cancelReminder(reminderId);
    } catch (e) {
      hilog.info(0x0001, LOG_TAG, 'cancel failed: %{public}s',
        e instanceof Error ? e.message : JSON.stringify(e));
    }
  }

  static async cancelAll(): Promise<void> {
    if (!ReminderService.isSupported()) return;
    try {
      await reminderAgentManager.cancelAllReminders();
    } catch (_e) {
      // ignore
    }
  }

  private static notificationId(docId: string, advanceDays: number): number {
    let hash = 0;
    const key = `${docId}_${advanceDays}`;
    for (let i = 0; i < key.length; i++) {
      hash = (hash * 31 + key.charCodeAt(i)) & 0x7fffffff;
    }
    return 10000 + (hash % 100000);
  }
}
