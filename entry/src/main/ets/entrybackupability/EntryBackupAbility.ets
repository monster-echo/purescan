import { hilog } from '@kit.PerformanceAnalysisKit';
import { BackupExtensionAbility, BundleVersion } from '@kit.CoreFileKit';

const DOMAIN = 0x0001;

/**
 * 系统备份/恢复扩展。
 *
 * 净扫的数据以「沙箱文件 + RDB」组成，系统级备份会把 filesDir 与数据库一起打包；
 * 这里只登记生命周期，不在备份过程中做额外的加解密转换（保险箱文件本身就是密文）。
 */
export default class EntryBackupAbility extends BackupExtensionAbility {
  async onBackup(): Promise<void> {
    hilog.info(DOMAIN, 'PureScanBackup', 'onBackup');
    await Promise.resolve();
  }

  async onRestore(bundleVersion: BundleVersion): Promise<void> {
    hilog.info(DOMAIN, 'PureScanBackup', 'onRestore %{public}s', JSON.stringify(bundleVersion));
    await Promise.resolve();
  }
}
