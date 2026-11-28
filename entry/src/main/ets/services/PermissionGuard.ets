import { abilityAccessCtrl, bundleManager, common, Permissions } from '@kit.AbilityKit';
import { AppConstants } from '../common/Constants';

export interface PermissionStatusRow {
  permission: string;
  label: string;
  desc: string;
  value: string;
  granted: boolean;
}

/**
 * 权限与隐私状态查询（设置页「系统权限管理」）。
 *
 * 只读查询，不申请；申请时机由具体功能（保险箱/提醒）在使用前触发。
 * 网络权限固定显示「未申请」——module.json5 从架构上就没有声明 INTERNET。
 */
export class PermissionGuard {
  static isGranted(permission: Permissions): boolean {
    try {
      const manager = abilityAccessCtrl.createAtManager();
      const bundleInfo = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
      const tokenId = bundleInfo.appInfo.accessTokenId;
      const status = manager.checkAccessTokenSync(tokenId, permission);
      return status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
    } catch (_e) {
      return false;
    }
  }

  static rows(): PermissionStatusRow[] {
    const biometric = PermissionGuard.isGranted('ohos.permission.ACCESS_BIOMETRIC');
    const reminder = PermissionGuard.isGranted('ohos.permission.PUBLISH_AGENT_REMINDER');
    return [
      {
        permission: 'camera',
        label: '相机',
        desc: '由系统文档扫描控件 / 系统相机选择器代持，本应用不直接申请',
        value: '系统代持',
        granted: true
      },
      {
        permission: 'biometric',
        label: '生物特征识别',
        desc: '解锁加密保险箱中的证件与合同',
        value: biometric ? '已授权' : '使用时申请',
        granted: biometric
      },
      {
        permission: 'reminder',
        label: '代理提醒',
        desc: '合同与证件到期前的本地通知',
        value: reminder ? '已授权' : '使用时申请',
        granted: reminder
      },
      {
        permission: 'network',
        label: '网络访问',
        desc: '不声明 ohos.permission.INTERNET，扫描/OCR/导出全部端侧完成',
        value: `未申请 · ${AppConstants.NETWORK_REQUESTS} 次`,
        granted: false
      }
    ];
  }

  /** 打开系统设置中本应用的权限页（部分设备可能不支持，失败静默）。 */
  static openAppSettings(context: common.UIAbilityContext): void {
    try {
      context.startAbility({
        bundleName: 'com.huawei.hmos.settings',
        abilityName: 'com.huawei.hmos.settings.MainAbility',
        uri: 'application_info_entry',
        parameters: { pushParams: AppConstants.BUNDLE_NAME }
      }).catch(() => {});
    } catch (_e) {
      // Non-fatal
    }
  }
}
