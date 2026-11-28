/**
 * 本地加密备份包格式（纯逻辑，宿主单测覆盖）。
 *
 * `.psbak` 容器 = ZIP（manifest.json + docs/… + vault/…）：
 *  - manifest.json 记录格式版本、导出时间、文档元数据与到期提醒；
 *  - 图片本体与数据库分离，换机时只需导入 manifest + 文件即可重建归档库；
 *  - V1.0 由 HUKS 主密钥加密 manifest 中的敏感字段（保险箱文档不进入普通备份）。
 *
 * 这里只负责清单的构造 / 解析 / 版本校验，真正的 zip 与文件拷贝在 services/BackupService 里做。
 */
import { ArchiveDoc, AppSettings, ReminderRecord } from './Model';

export const BACKUP_FORMAT = 'purescan.psbak';
export const BACKUP_FORMAT_VERSION = 1;

export interface BackupManifest {
  format: string;
  version: number;
  exportedAt: number;
  appVersion: string;
  deviceType: string;
  docCount: number;
  /** 普通归档（不含保险箱）。 */
  documents: ArchiveDoc[];
  reminders: ReminderRecord[];
  /** 仅备份可迁移的偏好，不包含 Pro 权益与隐私同意状态。 */
  settings: Partial<AppSettings>;
}

export interface BackupFileEntry {
  /** 容器内相对路径。 */
  path: string;
  /** 字节数。 */
  size: number;
}

/** 构造 manifest。 */
export function buildManifest(documents: ArchiveDoc[], reminders: ReminderRecord[],
  settings: AppSettings, appVersion: string, deviceType: string, now: number = Date.now()): BackupManifest {
  const portable: Partial<AppSettings> = {
    themeMode: settings.themeMode,
    seniorMode: settings.seniorMode,
    autoSnapEnabled: settings.autoSnapEnabled,
    liveViewEnabled: settings.liveViewEnabled,
    appLockEnabled: settings.appLockEnabled
  };
  const portableDocs = documents.filter((doc) => !doc.inVault);
  const portableDocIds = new Set(portableDocs.map((doc) => doc.id));
  return {
    format: BACKUP_FORMAT,
    version: BACKUP_FORMAT_VERSION,
    exportedAt: now,
    appVersion: appVersion,
    deviceType: deviceType,
    docCount: portableDocs.length,
    documents: portableDocs,
    reminders: reminders.filter((item) => portableDocIds.has(item.docId)),
    settings: portable
  };
}

/** 序列化（2 空格缩进，方便用户/支持同学排查）。 */
export function serializeManifest(manifest: BackupManifest): string {
  return JSON.stringify(manifest, null, 2);
}

/** 解析并校验格式；不合法返回 null。 */
export function parseManifest(json: string): BackupManifest | null {
  if (!json) return null;
  try {
    const parsed = JSON.parse(json) as BackupManifest;
    if (!parsed || parsed.format !== BACKUP_FORMAT) return null;
    if (typeof parsed.version !== 'number' || parsed.version > BACKUP_FORMAT_VERSION) return null;
    if (!Array.isArray(parsed.documents)) return null;
    return parsed;
  } catch (_e) {
    return null;
  }
}

/** 备份包文件名：`净扫备份_20261128_0930.psbak`。 */
export function backupFileName(now: Date = new Date()): string {
  const y = now.getFullYear();
  const m = (now.getMonth() + 1).toString().padStart(2, '0');
  const d = now.getDate().toString().padStart(2, '0');
  const hh = now.getHours().toString().padStart(2, '0');
  const mm = now.getMinutes().toString().padStart(2, '0');
  return `净扫备份_${y}${m}${d}_${hh}${mm}.psbak`;
}

/** 文档图片在备份容器内的路径。 */
export function backupImagePath(docId: string, pageIndex: number): string {
  return `docs/${docId}/page_${pageIndex}.jpg`;
}

/** 备份清单在容器内的路径。 */
export const MANIFEST_PATH = 'manifest.json';
