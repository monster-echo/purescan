/**
 * PureScan 净扫 · 纯逻辑数据模型（宿主 Node 单测可直接引用）。
 *
 * 这里只放「不依赖 HarmonyOS Kit」的类型与常量：
 *  - UI / services / RDB 层共用同一份实体定义，避免字段在各层各写一遍；
 *  - 金额统一用「分」存整数，展示层再做格式化，杜绝浮点误差；
 *  - 日期统一 `YYYY-MM-DD` 字符串，便于按字符串排序与建索引。
 */

/** 文档大类。vault 是「加密保险箱」这一独立归档域，不是文件类型。 */
export type DocCategory = 'invoice' | 'contract' | 'vault' | 'receipt' | 'table' | 'other';

/** 页面滤镜：原图 / 增强 / 黑白 / 灰度。 */
export type PageFilter = 'original' | 'enhance' | 'bw' | 'gray';

/** 用户套餐。free 之外的两种均为一次性买断语义（年卡不自动续费）。 */
export type ProTier = 'free' | 'pro_lifetime' | 'pro_annual';

/** 主题偏好。 */
export type ThemeMode = 'system' | 'light' | 'dark';

/** 文档来源，用于「最近扫描 / 导入」统计与图标。 */
export type DocSource = 'scan' | 'gallery' | 'file' | 'pdf' | 'demo';

/** 带置信度的抽取字段。置信度 < 0.85 时结果页标黄提示人工核对。 */
export interface ExtractedField {
  key: string;
  label: string;
  value: string;
  /** 0.0 ~ 1.0；纯规则命中给 0.9+，模糊命中给 0.6~0.8。 */
  confidence: number;
  /** 用户是否手工校对过。校对后置信度视为 1.0。 */
  edited: boolean;
}

/** 发票结构化字段（数值统一转成字符串存 fields，金额另存 cents）。 */
export interface InvoiceExtract {
  invoiceNumber: string;
  invoiceCode: string;
  amountCents: number;
  issueDate: string;
  sellerName: string;
  buyerTaxId: string;
  expenseType: string;
}

/** 合同/证件结构化字段。 */
export interface ExpiryExtract {
  partyA: string;
  partyB: string;
  signDate: string;
  expiryDate: string;
  holderName: string;
  idNumber: string;
  issuingAuthority: string;
}

/** 单页扫描件元数据（图片本体在沙箱文件里）。 */
export interface DocPageMeta {
  index: number;
  /** 相对 filesDir 的路径，例如 docs/{docId}/page_0.jpg */
  imagePath: string;
  /** 相对 filesDir 的缩略图路径。 */
  thumbPath: string;
  filter: PageFilter;
  width: number;
  height: number;
}

/** 归档文档主实体。 */
export interface ArchiveDoc {
  id: string;
  title: string;
  category: DocCategory;
  tags: string[];
  /** 业务日期（开票日 / 签署日 / 导入日），YYYY-MM-DD。 */
  date: string;
  createdAt: number;
  updatedAt: number;
  /** 纸面类型文案，如「增值税电子专用发票」，用于预览页眉。 */
  paperType: string;
  /** 章戳文案，如「发票专用章」。 */
  sealText: string;
  /** 结构化字段（有序，直接渲染键值列表）。 */
  fields: ExtractedField[];
  /** OCR 合并全文，参与本地检索。 */
  ocrText: string;
  /** 金额（分）。0 表示该文档无金额语义。 */
  amountCents: number;
  /** 到期日 YYYY-MM-DD，'' 表示无到期语义。 */
  expiryDate: string;
  inVault: boolean;
  /** 发票号码与既有记录重复（生成报销包时默认排除）。 */
  duplicate: boolean;
  /** 低置信度字段 key（'' 表示全部可信）。 */
  lowConfidenceKey: string;
  pages: DocPageMeta[];
  /** 报销单是否勾选。 */
  checked: boolean;
  /** 是否已报销。 */
  reimbursed: boolean;
  source: DocSource;
}

/** 到期提醒配置与系统侧 reminderId 的映射。 */
export interface ReminderRecord {
  docId: string;
  docTitle: string;
  expiryDate: string;
  /** 提前天数，例如 30 / 7 / 1。 */
  advanceDays: number;
  /** reminderAgentManager 返回的 id，-1 表示发布失败仅应用内展示。 */
  reminderId: number;
  createdAt: number;
}

/** 报销包生成结果。 */
export interface ExpensePackResult {
  pdfPath: string;
  csvPath: string;
  count: number;
  totalCents: number;
  duplicateCount: number;
  createdAt: number;
}

/** 扫描管线输出的草稿（保存前）。 */
export interface ScanDraft {
  category: DocCategory;
  title: string;
  paperType: string;
  sealText: string;
  date: string;
  amountCents: number;
  expiryDate: string;
  fields: ExtractedField[];
  ocrText: string;
  /** 本次导入/拍摄的页图（过滤后的临时文件路径，相对 filesDir）。 */
  pages: DocPageMeta[];
  duplicate: boolean;
  lowConfidenceKey: string;
  source: DocSource;
}

/** 分类结果。 */
export interface ClassificationResult {
  category: DocCategory;
  confidence: number;
  /** 命中的关键词，用于「为什么被分到发票」的可解释性。 */
  reasons: string[];
}

/** 检索命中的文档 + 命中位置（用于列表副标题高亮摘要）。 */
export interface SearchHit {
  docId: string;
  score: number;
  snippet: string;
}

/** 应用设置。 */
export interface AppSettings {
  themeMode: ThemeMode;
  proTier: ProTier;
  proExpireAt: number;
  privacyAccepted: boolean;
  seniorMode: boolean;
  appLockEnabled: boolean;
  autoSnapEnabled: boolean;
  liveViewEnabled: boolean;
  vaultEnabled: boolean;
  /** 上次成功导出的时间，用于「导出备份」行副标题。 */
  lastBackupAt: number;
  /** 一键恢复演示数据的开关：首次启动写入 true。 */
  demoSeeded: boolean;
}

/** 分类展示文案与排序权重。 */
export interface CategoryMeta {
  key: DocCategory;
  label: string;
  /** 列表 lead 图标（entry 模块 media 资源名，非 Resource 对象，逻辑层保持纯净）。 */
  icon: string;
}

export const CATEGORY_META: CategoryMeta[] = [
  { key: 'invoice', label: '发票', icon: 'ic_cat_invoice' },
  { key: 'contract', label: '合同', icon: 'ic_cat_contract' },
  { key: 'vault', label: '保险箱', icon: 'ic_cat_vault' },
  { key: 'receipt', label: '收据', icon: 'ic_cat_receipt' },
  { key: 'table', label: '表格', icon: 'ic_cat_table' },
  { key: 'other', label: '其他', icon: 'ic_cat_other' }
];

export function categoryLabel(category: DocCategory): string {
  const found = CATEGORY_META.find((m) => m.key === category);
  return found ? found.label : '其他';
}

export function categoryIcon(category: DocCategory): string {
  const found = CATEGORY_META.find((m) => m.key === category);
  return found ? found.icon : 'ic_cat_other';
}

/** 报销分类（发票的细分类），用于报销包封面统计。 */
export type ExpenseType = '餐饮' | '交通' | '住宿' | '办公' | '其他';

export const EXPENSE_TYPES: ExpenseType[] = ['餐饮', '交通', '住宿', '办公', '其他'];

/** 免费版额度边界（与《需求与设计文档》7.2 一致）。 */
export const FREE_LIMITS = {
  /** 单次连续扫描页数。 */
  scanPagesPerSession: 10,
  /** 归档库文档数。 */
  archiveDocs: 100,
  /** 保险箱证件数。 */
  vaultDocs: 3,
  /** 同时生效的到期提醒数。 */
  activeReminders: 3,
  /** 免费体验导出报销包的次数。 */
  expenseExports: 1
};

/** 隐私承诺相关常量。 */
export const PRIVACY = {
  policyUpdateDate: '2026年11月28日',
  supportEmail: 'hello@purescan.app',
  icp: '粤ICP备2026058800号-1A',
  version: '1.0.0',
  build: '100'
};

/** 应用信息。 */
export const APP_INFO = {
  bundleName: 'com.purescan.app',
  name: '净扫',
  nameEn: 'PureScan',
  dbName: 'purescan.db',
  prefsName: 'purescan_prefs'
};


/**
 * 显式拷贝文档对象。
 *
 * ArkTS 不支持对象展开运算符（arkts-no-spread），更新不可变状态时统一走这里：
 * 先整体拷贝（对象布局固定），再对副本的已有字段赋值。
 */
export function cloneDoc(doc: ArchiveDoc): ArchiveDoc {
  return {
    id: doc.id,
    title: doc.title,
    category: doc.category,
    tags: doc.tags.slice(),
    date: doc.date,
    createdAt: doc.createdAt,
    updatedAt: doc.updatedAt,
    paperType: doc.paperType,
    sealText: doc.sealText,
    fields: doc.fields.slice(),
    ocrText: doc.ocrText,
    amountCents: doc.amountCents,
    expiryDate: doc.expiryDate,
    inVault: doc.inVault,
    duplicate: doc.duplicate,
    lowConfidenceKey: doc.lowConfidenceKey,
    pages: doc.pages.slice(),
    checked: doc.checked,
    reimbursed: doc.reimbursed,
    source: doc.source
  };
}

/** 显式拷贝单页元数据。 */
export function clonePageMeta(page: DocPageMeta): DocPageMeta {
  return {
    index: page.index,
    imagePath: page.imagePath,
    thumbPath: page.thumbPath,
    filter: page.filter,
    width: page.width,
    height: page.height
  };
}

/** 显式拷贝抽取字段。 */
export function cloneField(field: ExtractedField): ExtractedField {
  return {
    key: field.key,
    label: field.label,
    value: field.value,
    confidence: field.confidence,
    edited: field.edited
  };
}
