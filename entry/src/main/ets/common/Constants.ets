import { APP_INFO, FREE_LIMITS, PRIVACY } from '../logic/Model';

/** 断点类型（与 Layout 保持一致）。 */
export type BreakpointType = 'sm' | 'md' | 'lg' | 'xl';

/**
 * 应用常量。
 *
 * 与《需求与设计文档》6.7 保持一致：V1.0 **不申请网络权限**，
 * 也不直接申请相机权限（拍摄由系统文档扫描控件 / 系统相机选择器代持）。
 */
export class AppConstants {
  static readonly BUNDLE_NAME: string = APP_INFO.bundleName;
  static readonly DB_NAME: string = APP_INFO.dbName;
  static readonly PREFS_NAME: string = APP_INFO.prefsName;
  static readonly APP_VERSION: string = PRIVACY.version;
  static readonly APP_BUILD: string = PRIVACY.build;
  static readonly POLICY_UPDATED_DATE: string = PRIVACY.policyUpdateDate;
  static readonly SUPPORT_EMAIL: string = PRIVACY.supportEmail;
  static readonly ICP: string = PRIVACY.icp;

  /** 免费版额度。 */
  static readonly FREE = FREE_LIMITS;

  /** Pro 商品 ID（上线前在 AGC 配置同名商品；未配置时只展示本地占位价）。 */
  static readonly IAP_LIFETIME: string = 'purescan_pro_lifetime';
  static readonly IAP_ANNUAL: string = 'purescan_pro_annual';

  /** 年卡有效期（毫秒），不自动续费。 */
  static readonly ANNUAL_DURATION_MS: number = 365 * 24 * 3600 * 1000;

  /** 云侧不存在的“网络访问记录”：用于设置页透明展示。 */
  static readonly NETWORK_REQUESTS: number = 0;

  /** 应用市场详情页（评分引导）。 */
  static readonly STORE_URI: string = `store://appgallery.huawei.com/app/detail?id=${APP_INFO.bundleName}`;

  /** 备份包扩展名。 */
  static readonly BACKUP_EXT: string = '.psbak';

  /** 扫描页最多保留的临时页（防内存爆掉）。 */
  static readonly MAX_STAGING_PAGES: number = 50;

  /** 缩略图长边。 */
  static readonly THUMB_MAX_EDGE: number = 400;
  /** 归档大图长边。 */
  static readonly PAGE_MAX_EDGE: number = 3000;
  /** 归档 JPEG 质量。 */
  static readonly PAGE_JPEG_QUALITY: number = 85;
}

/** 分类筛选 Tab（文档库顶部 SegmentButton）。 */
export type LibraryCategory = 'all' | 'invoice' | 'contract' | 'vault';

/** 断点阈值（ArkTS 要求对象字面量有显式类型）。 */
export interface BreakpointThresholds {
  md: number;
  lg: number;
  xl: number;
  hysteresis: number;
}

export const BREAKPOINTS: BreakpointThresholds = {
  md: 600,
  lg: 840,
  xl: 1440,
  hysteresis: 16
};

/** 权限说明行。 */
export interface PermissionRow {
  title: string;
  desc: string;
  value: string;
}

/** 隐私政策与权限说明里的固定文案（设置页 bindSheet 复用）。 */
export const PERMISSION_ROWS: PermissionRow[] = [
  { title: '相机', desc: '由系统文档扫描控件 / 系统相机选择器代持，本应用不直接申请相机权限', value: '系统代持' },
  { title: '相册与文件', desc: '通过系统安全选择器临时读取，导入后立即复制进应用沙箱', value: '临时授权' },
  { title: '生物特征识别', desc: '解锁加密保险箱中的证件与合同', value: '仅使用时调用' },
  { title: '代理提醒', desc: '合同与证件到期前的本地通知', value: '仅使用时调用' },
  { title: '网络访问', desc: '不声明 ohos.permission.INTERNET，扫描、OCR、导出全部在端侧完成', value: '未申请' }
];

/** 隐私承诺（首启弹窗正文）。 */
export const PRIVACY_POINTS: string[] = [
  '扫描件、OCR 文本与抽取字段只存放在本机沙箱，不上传任何服务器。',
  '不集成第三方广告、统计或追踪 SDK；导出 PDF/CSV 不加任何水印。',
  '相机由系统扫描控件 / 相机选择器代持，相册与文件通过系统安全选择器临时授权。',
  '加密保险箱的证件由 HUKS 硬件密钥以 AES-256-GCM 加密，仅生物识别通过后解密。'
];

/** Pro 权益对照行。 */
export interface BenefitRow {
  title: string;
  free: string;
  pro: string;
}

/** Pro 权益对照（Pro 页 / 设置页复用）。 */
export const PRO_BENEFITS: BenefitRow[] = [
  { title: '单次连续扫描页数', free: '最多 10 页', pro: '无限制（50 页批量）' },
  { title: '本地归档数量', free: '100 份', pro: '无限' },
  { title: '一键报销包（PDF + CSV + 查重）', free: '免费体验 1 次', pro: '无限制' },
  { title: '加密保险箱证件', free: '3 份', pro: '无限' },
  { title: '合同/证件到期提醒', free: '3 条', pro: '无限' },
  { title: '表格识别转 Excel', free: '仅预览', pro: '无限导出' },
  { title: '零广告 / 无水印 / 不上云', free: '支持', pro: '支持' }
];
