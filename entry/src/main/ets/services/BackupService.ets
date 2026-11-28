import { zlib } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppSettings, ArchiveDoc, ReminderRecord } from '../logic/Model';
import {
  backupFileName, buildManifest, MANIFEST_PATH, serializeManifest
} from '../logic/BackupFormat';
import { AppConstants } from '../common/Constants';
import { FileStore } from './FileStore';

const LOG_TAG = 'PureScanBackup';

export interface BackupResult {
  ok: boolean;
  relPath: string;
  absPath: string;
  fileName: string;
  manifestBytes: number;
  error: string;
}

/**
 * 本地加密备份（.psbak）。
 *
 * 容器：ZIP（manifest.json + docs/{docId}/page_n.jpg）。
 *  - manifest 里保存结构化元数据（标题、字段、OCR 文本、到期日等），图片按路径引用；
 *  - 保险箱文档不进入普通备份（设计文档 8.2 风险应对：保险箱单独迁移）；
 *  - V1.0 先支持「导出 + 系统分享」，导入恢复在 V1.1 随 .psbak 解析一起上线。
 */
export class BackupService {
  static async exportBackup(context: common.UIAbilityContext, files: FileStore, docs: ArchiveDoc[],
    reminders: ReminderRecord[], settings: AppSettings): Promise<BackupResult> {
    const now = new Date();
    const fileName = backupFileName(now);
    const staging = files.newTempDir(`psbak_${Date.now()}`);
    const zipPath = `${context.cacheDir}/purescan_backup_${Date.now()}.zip`;
    try {
      const manifest = buildManifest(docs, reminders, settings, AppConstants.APP_VERSION, 'HarmonyOS', now.getTime());
      const manifestJson = serializeManifest(manifest);
      BackupService.writeText(`${staging}/${MANIFEST_PATH}`, manifestJson);

      // 复制普通归档图片（docs/… 与 thumbs/…，保险箱密文不备份）
      let copied = 0;
      for (const doc of docs) {
        if (doc.inVault) continue;
        for (const page of doc.pages) {
          if (!page.imagePath) continue;
          try {
            const sourceAbs = files.abs(page.imagePath);
            if (!fs.accessSync(sourceAbs)) continue;
            const dest = `${staging}/${page.imagePath}`;
            BackupService.ensureParent(dest);
            fs.copyFileSync(sourceAbs, dest);
            copied++;
          } catch (e) {
            hilog.warn(0x0001, LOG_TAG, 'copy page failed doc=%{public}s', doc.id);
          }
        }
      }

      await zlib.compressFile(staging, zipPath, { level: 6, memLevel: 8, strategy: 0 });
      const relPath = files.newExportRel(fileName);
      fs.copyFileSync(zipPath, files.abs(relPath));
      const size = fs.statSync(files.abs(relPath)).size;
      hilog.info(0x0001, LOG_TAG, 'backup done docs=%{public}d pages=%{public}d bytes=%{public}d',
        manifest.docCount, copied, size);
      return {
        ok: true,
        relPath: relPath,
        absPath: files.abs(relPath),
        fileName: fileName,
        manifestBytes: manifestJson.length,
        error: ''
      };
    } catch (e) {
      const message = e instanceof Error ? e.message : JSON.stringify(e);
      hilog.warn(0x0001, LOG_TAG, 'backup failed: %{public}s', message);
      return {
        ok: false, relPath: '', absPath: '', fileName: fileName, manifestBytes: 0,
        error: '备份导出失败，请检查存储空间后重试'
      };
    } finally {
      try {
        files.deleteDirRecursive(staging);
      } catch (_e) {
        // ignore
      }
      try {
        if (fs.accessSync(zipPath)) fs.unlinkSync(zipPath);
      } catch (_e) {
        // ignore
      }
    }
  }

  private static writeText(path: string, text: string): void {
    const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
    try {
      const bytes = new util.TextEncoder().encodeInto(text);
      fs.writeSync(file.fd, bytes.buffer);
    } finally {
      fs.closeSync(file);
    }
  }

  private static ensureParent(path: string): void {
    const slash = path.lastIndexOf('/');
    if (slash <= 0) return;
    const dir = path.substring(0, slash);
    try {
      if (!fs.accessSync(dir)) fs.mkdirSync(dir, true);
    } catch (_e) {
      // ignore
    }
  }
}
