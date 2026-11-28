import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { formBindingData, formInfo, formProvider } from '@kit.FormKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ArchiveDoc } from '../logic/Model';
import { daysUntil, formatCents } from '../logic/Format';
import { AppConstants } from '../common/Constants';

const LOG_TAG = 'PureScanCards';
export const HOME_CARD_KEY = 'home_card_snapshot';

/** 卡片 formBindingData 的扁平载荷（ArkTS 要求对象字面量有显式类型）。 */
export interface HomeCardPayload {
  hasData: boolean;
  docCount: number;
  invoiceCount: number;
  vaultCount: number;
  expenseCount: number;
  expenseTotalText: string;
  expiryTitle: string;
  expiryDays: number;
  expiryText: string;
  secondTitle: string;
  secondDays: number;
  secondText: string;
}

export interface HomeCardData {
  hasData: boolean;
  docCount: number;
  invoiceCount: number;
  vaultCount: number;
  expenseCount: number;
  expenseTotalText: string;
  expiryTitle: string;
  expiryDays: number;
  expiryText: string;
  secondTitle: string;
  secondDays: number;
  secondText: string;
  updatedAt: number;
}

/** 到期排序用的中间项：文档 + 剩余天数。 */
interface ExpiringDoc {
  doc: ArchiveDoc;
  days: number;
}

/**
 * 桌面服务卡片数据。
 *
 * 卡片运行在独立进程：只读 preferences 里的快照，不碰 RDB、不发起端侧引擎调用，
 * 避免 onAddForm 卡顿导致桌面留白。主进程每次归档/勾选/删除后调用 push()。
 */
export class HomeCards {
  static empty(): HomeCardData {
    return {
      hasData: false,
      docCount: 0,
      invoiceCount: 0,
      vaultCount: 0,
      expenseCount: 0,
      expenseTotalText: '0.00',
      expiryTitle: '暂无到期提醒',
      expiryDays: -1,
      expiryText: '',
      secondTitle: '',
      secondDays: -1,
      secondText: '',
      updatedAt: 0
    };
  }

  /** 从文档列表算出卡片快照。 */
  static build(docs: ArchiveDoc[]): HomeCardData {
    const invoices = docs.filter((doc) => doc.category === 'invoice');
    const checked = invoices.filter((doc) => doc.checked);
    let totalCents = 0;
    for (const doc of checked) totalCents += doc.amountCents;
    const expiring = docs
      .filter((doc) => doc.expiryDate.length > 0)
      .map((doc: ArchiveDoc): ExpiringDoc => ({ doc: doc, days: daysUntil(doc.expiryDate) }))
      .filter((item) => item.days >= 0 && item.days <= 60)
      .sort((a, b) => a.days - b.days);
    const first = expiring.length > 0 ? expiring[0] : null;
    const second = expiring.length > 1 ? expiring[1] : null;
    return {
      hasData: docs.length > 0,
      docCount: docs.length,
      invoiceCount: invoices.length,
      vaultCount: docs.filter((doc) => doc.inVault).length,
      expenseCount: checked.length,
      expenseTotalText: formatCents(totalCents),
      expiryTitle: first ? first.doc.title : '暂无到期提醒',
      expiryDays: first ? first.days : -1,
      expiryText: first ? `${first.days} 天` : '',
      secondTitle: second ? second.doc.title : '',
      secondDays: second ? second.days : -1,
      secondText: second ? `${second.days} 天` : '',
      updatedAt: Date.now()
    };
  }

  static save(context: common.Context, data: HomeCardData): void {
    try {
      const store = preferences.getPreferencesSync(context, { name: AppConstants.PREFS_NAME });
      store.putSync(HOME_CARD_KEY, JSON.stringify(data));
      store.flush().catch(() => {});
    } catch (e) {
      hilog.warn(0x0001, LOG_TAG, 'save snapshot failed: %{public}s', JSON.stringify(e));
    }
  }

  static load(context: common.Context): HomeCardData {
    try {
      const store = preferences.getPreferencesSync(context, { name: AppConstants.PREFS_NAME });
      const raw = store.getSync(HOME_CARD_KEY, '') as string;
      if (!raw) return HomeCards.empty();
      const parsed = JSON.parse(raw) as HomeCardData;
      return parsed && typeof parsed.docCount === 'number' ? parsed : HomeCards.empty();
    } catch (_e) {
      return HomeCards.empty();
    }
  }

  /** 把快照转成 formBindingData 需要的扁平结构。 */
  static toBindingData(data: HomeCardData): formBindingData.FormBindingData {
    const payload: HomeCardPayload = {
      hasData: data.hasData,
      docCount: data.docCount,
      invoiceCount: data.invoiceCount,
      vaultCount: data.vaultCount,
      expenseCount: data.expenseCount,
      expenseTotalText: data.expenseTotalText,
      expiryTitle: data.expiryTitle,
      expiryDays: data.expiryDays,
      expiryText: data.expiryText,
      secondTitle: data.secondTitle,
      secondDays: data.secondDays,
      secondText: data.secondText
    };
    return formBindingData.createFormBindingData(payload);
  }

  /** 主进程主动刷新桌面上已添加的卡片。 */
  static async push(context: common.Context): Promise<number> {
    const data = HomeCards.load(context);
    const binding = HomeCards.toBindingData(data);
    let forms: formInfo.RunningFormInfo[] = [];
    try {
      forms = await formProvider.getPublishedRunningFormInfos();
    } catch (_e) {
      return 0;
    }
    let updated = 0;
    for (const form of forms) {
      try {
        await formProvider.updateForm(form.formId, binding);
        updated++;
      } catch (e) {
        hilog.warn(0x0001, LOG_TAG, 'update form %{public}s failed', form.formId);
      }
    }
    return updated;
  }
}
