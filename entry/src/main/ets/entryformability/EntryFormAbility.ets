import { formBindingData, FormExtensionAbility, formInfo, formProvider } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { HomeCards } from '../services/HomeCards';

const LOG_TAG = 'PureScanFormAbility';

/**
 * 三张桌面卡片的数据提供者：2×2 快捷扫描 / 2×4 待报销 / 4×4 到期提醒。
 *
 * 卡片运行在独立进程，只读 preferences 快照，不启动 OCR / 不打开 RDB；
 * 数据由主进程在归档、勾选、删除后通过 HomeCards.push() 主动刷新。
 */
export default class EntryFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const data = HomeCards.load(this.context);
    hilog.info(0x0001, LOG_TAG, 'onAddForm docs=%{public}d', data.docCount);
    return HomeCards.toBindingData(data);
  }

  onUpdateForm(formId: string): void {
    const data = HomeCards.load(this.context);
    formProvider.updateForm(formId, HomeCards.toBindingData(data)).catch((e: Error) => {
      hilog.warn(0x0001, LOG_TAG, 'updateForm failed: %{public}s', e.message);
    });
  }

  onFormEvent(formId: string, message: string): void {
    if (message === 'refresh') {
      this.onUpdateForm(formId);
    }
  }

  onRemoveForm(formId: string): void {
    hilog.info(0x0001, LOG_TAG, 'form removed: %{public}s', formId);
  }

  onAcquireFormState(want: Want): formInfo.FormState {
    return formInfo.FormState.READY;
  }
}
