import { hilog } from '@kit.PerformanceAnalysisKit';
import { ArchiveDoc } from '../logic/Model';
import { DEMO_DOCS, seedToArchiveDoc } from '../logic/DemoData';
import { DocumentRepository } from './DocumentRepository';
import { FileStore } from './FileStore';

const LOG_TAG = 'PureScanDemo';

/**
 * 演示数据种子。
 *
 * 首次启动（或用户「抹除数据」后点「恢复演示」）时：
 *  1. 把 rawfile/demo/*.jpg 复制进沙箱 docs/ 与 thumbs/；
 *  2. 用同一份 structured 种子写入 RDB（字段、OCR 全文、到期日都齐全）；
 *  3. 让新用户第一时间看到归档库、报销统计、到期提醒的完整形态。
 */
export class DemoSeeder {
  static async seed(repo: DocumentRepository, files: FileStore): Promise<ArchiveDoc[]> {
    const docs: ArchiveDoc[] = [];
    const now = Date.now();
    for (const seed of DEMO_DOCS) {
      try {
        const page = await files.saveDemoPage(seed.id, 0, seed.imageFile);
        const doc = seedToArchiveDoc(seed, page.imagePath, page.thumbPath, page.width, page.height, now);
        await repo.upsertDoc(doc);
        docs.push(doc);
      } catch (e) {
        hilog.warn(0x0001, LOG_TAG, 'seed failed id=%{public}s msg=%{public}s', seed.id,
          e instanceof Error ? e.message : JSON.stringify(e));
      }
    }
    hilog.info(0x0001, LOG_TAG, 'demo seeded docs=%{public}d', docs.length);
    return docs;
  }

  static count(): number {
    return DEMO_DOCS.length;
  }
}
