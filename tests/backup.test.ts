import { suite, ok, eq, contains } from './harness';
import { DEMO_DOCS, seedToArchiveDoc } from '../entry/src/main/ets/logic/DemoData';
import { AppSettings, ArchiveDoc } from '../entry/src/main/ets/logic/Model';
import {
  BACKUP_FORMAT, backupFileName, backupImagePath, buildManifest, MANIFEST_PATH,
  parseManifest, serializeManifest
} from '../entry/src/main/ets/logic/BackupFormat';

function demoDocs(): ArchiveDoc[] {
  const now = Date.now();
  return DEMO_DOCS.map((seed) => seedToArchiveDoc(seed, `docs/${seed.id}/page_0.jpg`,
    `thumbs/${seed.id}/thumb_0.jpg`, 1240, 1754, now));
}

const SETTINGS: AppSettings = {
  themeMode: 'system',
  proTier: 'free',
  proExpireAt: 0,
  privacyAccepted: true,
  seniorMode: false,
  appLockEnabled: false,
  autoSnapEnabled: true,
  liveViewEnabled: true,
  vaultEnabled: true,
  lastBackupAt: 0,
  demoSeeded: true
};

suite('备份清单构造', () => {
  const docs = demoDocs();
  const now = Date.now();
  const manifest = buildManifest(docs, [], SETTINGS, '1.0.0', 'phone', now);
  eq(manifest.format, BACKUP_FORMAT, '格式标记');
  eq(manifest.version, 1, '版本');
  eq(manifest.docCount, 9, '保险箱 2 份不进入备份');
  ok(manifest.documents.every((doc) => !doc.inVault), '不含保险箱文档');
  eq(manifest.exportedAt, now, '导出时间');
  eq(manifest.settings.proTier, undefined, '不迁移 Pro 权益');
  eq(manifest.settings.themeMode, 'system', '迁移主题偏好');
});

suite('备份序列化与解析', () => {
  const manifest = buildManifest(demoDocs(), [], SETTINGS, '1.0.0', 'tablet', 1700000000000);
  const json = serializeManifest(manifest);
  ok(json.indexOf('\n  ') > 0, '格式化缩进');
  const parsed = parseManifest(json);
  ok(parsed !== null, '可解析');
  eq(parsed ? parsed.docCount : -1, 9, '解析文档数');
  eq(parsed ? parsed.appVersion : '', '1.0.0', '解析版本号');
});

suite('备份格式校验', () => {
  eq(parseManifest(''), null, '空串');
  eq(parseManifest('not json'), null, '非法 JSON');
  eq(parseManifest('{"format":"other"}'), null, '格式标记不符');
  eq(parseManifest('{"format":"purescan.psbak","version":99,"documents":[]}'), null, '未来版本拒绝');
  eq(parseManifest('{"format":"purescan.psbak","version":1,"documents":[]}') !== null, true, '最小合法清单');
});

suite('备份命名与路径', () => {
  const now = new Date(2026, 10, 28, 9, 30);
  eq(backupFileName(now), '净扫备份_20261128_0930.psbak', '文件名');
  eq(backupImagePath('doc-1', 0), 'docs/doc-1/page_0.jpg', '图片路径');
  eq(MANIFEST_PATH, 'manifest.json', '清单路径');
  contains(BACKUP_FORMAT, 'purescan', '容器后缀可读');
});
