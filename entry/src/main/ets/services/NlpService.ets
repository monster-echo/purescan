import { textProcessing, EntityType } from '@kit.NaturalLanguageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { NlpHints } from '../logic/FieldExtractor';

const LOG_TAG = 'PureScanNlp';

/**
 * 端侧自然语言实体抽取（Natural Language Kit），作为正则规则之外的补充：
 *  - DATETIME → 合同/证件的到期日期兜底；
 *  - ID_NO    → 身份证 / 护照号兜底；
 *  - NAME     → 持证人/签署人姓名兜底；
 *  - LOCATION → 签发地 / 项目所在地。
 *
 * 这套能力在部分设备/模拟器上不可用，必须优雅降级为空提示（规则抽取照常工作）。
 */
export class NlpService {
  private inited: boolean = false;
  private initFailed: boolean = false;

  static isSupported(): boolean {
    try {
      return canIUse('SystemCapability.AI.NaturalLanguage.TextProcessing');
    } catch (_e) {
      return false;
    }
  }

  private async ensureInit(): Promise<boolean> {
    if (this.inited) return true;
    if (this.initFailed) return false;
    try {
      const result = await textProcessing.init();
      this.inited = result;
      if (!result) this.initFailed = true;
      return result;
    } catch (e) {
      this.initFailed = true;
      hilog.warn(0x0001, LOG_TAG, 'init failed: %{public}s',
        e instanceof Error ? e.message : JSON.stringify(e));
      return false;
    }
  }

  async extractHints(text: string): Promise<NlpHints> {
    const hints: NlpHints = { idNumbers: [], dates: [], names: [], locations: [] };
    if (!text || text.length < 4 || !NlpService.isSupported()) return hints;
    const ready = await this.ensureInit();
    if (!ready) return hints;
    try {
      const entities = await textProcessing.getEntity(text, {
        entityTypes: [EntityType.DATETIME, EntityType.ID_NO, EntityType.NAME, EntityType.LOCATION]
      });
      for (const entity of entities) {
        const value = (entity.text || '').trim();
        if (!value) continue;
        if (entity.type === EntityType.DATETIME) {
          hints.dates.push(value);
        } else if (entity.type === EntityType.ID_NO) {
          hints.idNumbers.push(value);
        } else if (entity.type === EntityType.NAME) {
          hints.names.push(value);
        } else if (entity.type === EntityType.LOCATION) {
          hints.locations.push(value);
        }
      }
    } catch (e) {
      hilog.warn(0x0001, LOG_TAG, 'getEntity failed: %{public}s',
        e instanceof Error ? e.message : JSON.stringify(e));
    }
    return hints;
  }

  async release(): Promise<void> {
    if (!this.inited) return;
    try {
      await textProcessing.release();
    } catch (_e) {
      // ignore
    }
    this.inited = false;
  }
}
