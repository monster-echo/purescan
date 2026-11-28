import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants, BreakpointType, LibraryCategory } from '../common/Constants';
import { Layout } from '../common/Layout';
import { ThemeManager } from '../common/ThemeManager';
import {
  AppSettings, ArchiveDoc, DocCategory, DocPageMeta, ExtractedField, ProTier, ReminderRecord,
  ScanDraft, ThemeMode, cloneDoc, cloneField
} from '../logic/Model';
import { daysUntil, monthLabel, todayString } from '../logic/Format';
import {
  ExpenseSummary, findDuplicateDocs, setAllChecked as computeAllChecked, summarize
} from '../logic/ExpenseCalc';
import { searchDocuments, tokenizeQuery } from '../logic/SearchIndex';
import { DocumentRepository } from './DocumentRepository';
import { FileStore } from './FileStore';
import { DemoSeeder } from './DemoSeeder';
import { HomeCards } from './HomeCards';
import { ReminderService } from './ReminderService';
import { VaultService } from './VaultService';
import { BackupService, BackupResult } from './BackupService';

const LOG_TAG = 'PureScanStore';

/** 保险箱操作结果（成功与否 + 给用户看的提示）。 */
export interface VaultOpResult {
  ok: boolean;
  message: string;
}

/** 设置增量补丁（ArkTS 用显式可选字段，避免 Partial 在跨文件时的兼容问题）。 */
export interface SettingsPatch {
  themeMode?: ThemeMode;
  seniorMode?: boolean;
  appLockEnabled?: boolean;
  autoSnapEnabled?: boolean;
  liveViewEnabled?: boolean;
  privacyAccepted?: boolean;
  proTier?: ProTier;
  proExpireAt?: number;
  lastBackupAt?: number;
  demoSeeded?: boolean;
  vaultEnabled?: boolean;
}

/** 文档库按月分组（列表 SubHeader）。 */
export interface DocMonthGroup {
  monthKey: string;
  title: string;
  count: number;
  docs: ArchiveDoc[];
}

/** 应用全局状态与服务入口。 */
@ObservedV2
export class AppStore {
  private static instance: AppStore | null = null;

  static getInstance(): AppStore {
    if (!AppStore.instance) {
      AppStore.instance = new AppStore();
    }
    return AppStore.instance;
  }

  private context: common.UIAbilityContext | null = null;
  private prefs: preferences.Preferences | null = null;
  private vaultService: VaultService = new VaultService();
  private vaultPixelMaps: Map<string, image.PixelMap> = new Map();

  readonly repo: DocumentRepository = new DocumentRepository();
  readonly files: FileStore = new FileStore();

  @Trace initialized: boolean = false;
  @Trace docs: ArchiveDoc[] = [];
  @Trace reminders: ReminderRecord[] = [];
  @Trace settings: AppSettings = {
    themeMode: 'system',
    proTier: 'free',
    proExpireAt: 0,
    privacyAccepted: false,
    seniorMode: false,
    appLockEnabled: false,
    autoSnapEnabled: true,
    liveViewEnabled: true,
    vaultEnabled: true,
    lastBackupAt: 0,
    demoSeeded: false
  };

  // ---------------- 界面状态 ----------------
  @Trace currentBreakpoint: BreakpointType = 'sm';
  @Trace windowWidthVp: number = 360;
  @Trace windowHeightVp: number = 780;
  @Trace safeTopVp: number = 0;
  @Trace safeBottomVp: number = 0;
  @Trace isLandscape: boolean = false;

  @Trace libraryCategory: LibraryCategory = 'all';
  @Trace libraryQuery: string = '';
  @Trace selectedDocId: string = '';
  @Trace vaultUnlocked: boolean = false;
  @Trace activeTab: number = 0;

  /** 扫描页/首页顶部状态栏的实况胶囊文案。 */
  @Trace liveCapsuleText: string = '端侧就绪';
  @Trace liveCapsulePercent: number = 100;
  @Trace liveCapsuleVisible: boolean = true;
  @Trace liveCapsuleTone: string = 'idle';

  /** 外部唤起：快捷方式 / 服务卡片 / 打开方式 / 应用接续。 */
  @Trace pendingMenuCode: string = '';
  @Trace pendingExternalUri: string = '';
  @Trace pendingOpenDocId: string = '';

  /** 首次启动引导与隐私弹窗。 */
  @Trace showPrivacyDialog: boolean = false;

  /** 最近一次扫描/导入的页（staging）与来源。 */
  @Trace lastScanCategoryHint: DocCategory | '' = '';

  private static readonly PREFS_SETTINGS_KEY: string = 'settings_json';
  private static readonly EXPORT_COUNT_KEY: string = 'expense_export_count';

  async init(context: common.UIAbilityContext): Promise<void> {
    if (this.initialized) return;
    this.context = context;
    this.files.init(context);
    // 上次异常退出遗留的扫描/导入临时页：一律回收，避免沙箱越积越大
    this.files.clearAllStaging();
    this.prefs = await preferences.getPreferences(context, { name: AppConstants.PREFS_NAME });
    await this.repo.init(context);
    this.loadSettings();
    ThemeManager.applyMode(this.settings.themeMode);

    this.docs = await this.repo.loadAll();
    // 首次启动：写入演示数据，确保用户打开就有完整归档形态
    if (this.docs.length === 0 && !this.settings.demoSeeded) {
      const seeded = await DemoSeeder.seed(this.repo, this.files);
      if (seeded.length > 0) {
        this.settings.demoSeeded = true;
        this.persistSettings();
        this.docs = await this.repo.loadAll();
      }
    }
    this.reminders = await this.repo.listReminders();
    await this.reconcileDuplicates();
    this.initialized = true;
    this.showPrivacyDialog = !this.settings.privacyAccepted;
    this.cacheCards();
    hilog.info(0x0001, LOG_TAG, 'store ready docs=%{public}d pro=%{public}s',
      this.docs.length, this.settings.proTier);
  }

  getContext(): common.UIAbilityContext {
    if (!this.context) throw new Error('AppStore 尚未 init');
    return this.context;
  }

  private loadSettings(): void {
    if (!this.prefs) return;
    try {
      const raw = this.prefs.getSync(AppStore.PREFS_SETTINGS_KEY, '') as string;
      if (raw && raw.length > 2) {
        const parsed = JSON.parse(raw) as AppSettings;
        this.settings = this.mergeSettings(this.settings, parsed);
      }
    } catch (e) {
      hilog.warn(0x0001, LOG_TAG, 'load settings failed: %{public}s', JSON.stringify(e));
    }
    // 年卡到期自动回落免费版（不自动续费）
    if (this.settings.proTier === 'pro_annual' && this.settings.proExpireAt > 0 &&
      this.settings.proExpireAt < Date.now()) {
      this.settings.proTier = 'free';
      this.settings.proExpireAt = 0;
      this.persistSettings();
    }
  }

  private mergeSettings(base: AppSettings, patch: AppSettings): AppSettings {
    const merged: AppSettings = {
      themeMode: patch.themeMode ?? base.themeMode,
      proTier: patch.proTier ?? base.proTier,
      proExpireAt: patch.proExpireAt ?? base.proExpireAt,
      privacyAccepted: patch.privacyAccepted ?? base.privacyAccepted,
      seniorMode: patch.seniorMode ?? base.seniorMode,
      appLockEnabled: patch.appLockEnabled ?? base.appLockEnabled,
      autoSnapEnabled: patch.autoSnapEnabled ?? base.autoSnapEnabled,
      liveViewEnabled: patch.liveViewEnabled ?? base.liveViewEnabled,
      vaultEnabled: patch.vaultEnabled ?? base.vaultEnabled,
      lastBackupAt: patch.lastBackupAt ?? base.lastBackupAt,
      demoSeeded: patch.demoSeeded ?? base.demoSeeded
    };
    return merged;
  }

  private persistSettings(): void {
    if (!this.prefs) return;
    try {
      this.prefs.putSync(AppStore.PREFS_SETTINGS_KEY, JSON.stringify(this.settings));
      this.prefs.flush().catch(() => {});
    } catch (e) {
      hilog.warn(0x0001, LOG_TAG, 'persist settings failed: %{public}s', JSON.stringify(e));
    }
  }

  async updateSettings(patch: SettingsPatch): Promise<void> {
    this.settings = {
      themeMode: patch.themeMode ?? this.settings.themeMode,
      proTier: patch.proTier ?? this.settings.proTier,
      proExpireAt: patch.proExpireAt ?? this.settings.proExpireAt,
      privacyAccepted: patch.privacyAccepted ?? this.settings.privacyAccepted,
      seniorMode: patch.seniorMode ?? this.settings.seniorMode,
      appLockEnabled: patch.appLockEnabled ?? this.settings.appLockEnabled,
      autoSnapEnabled: patch.autoSnapEnabled ?? this.settings.autoSnapEnabled,
      liveViewEnabled: patch.liveViewEnabled ?? this.settings.liveViewEnabled,
      vaultEnabled: patch.vaultEnabled ?? this.settings.vaultEnabled,
      lastBackupAt: patch.lastBackupAt ?? this.settings.lastBackupAt,
      demoSeeded: patch.demoSeeded ?? this.settings.demoSeeded
    };
    this.persistSettings();
    if (patch.themeMode) {
      ThemeManager.applyMode(this.settings.themeMode);
    }
    if (patch.seniorMode !== undefined) {
      this.activeTab = 0;
    }
    this.cacheCards();
  }

  // ---------------- 窗口 / 断点 ----------------
  updateWindowLayout(widthVp: number, heightVp: number, safeTop: number, safeBottom: number): void {
    this.windowWidthVp = Math.round(widthVp);
    this.windowHeightVp = Math.round(heightVp);
    this.safeTopVp = Math.round(safeTop);
    this.safeBottomVp = Math.round(safeBottom);
    this.isLandscape = widthVp > heightVp;
    this.currentBreakpoint = Layout.resolveBreakpoint(widthVp, this.currentBreakpoint);
  }

  isWorkbench(): boolean {
    return Layout.isWorkbench(this.currentBreakpoint);
  }

  // ---------------- 隐私与引导 ----------------
  acceptPrivacyPolicy(): void {
    // 整体替换 settings 才能触发 @ObservedV2 对嵌套字段变更的刷新
    this.updateSettings({ privacyAccepted: true }).catch(() => {});
    this.showPrivacyDialog = false;
  }

  // ---------------- Pro 权益 ----------------
  isPro(): boolean {
    return this.settings.proTier !== 'free';
  }

  proLabel(): string {
    if (this.settings.proTier === 'pro_lifetime') return '终身买断';
    if (this.settings.proTier === 'pro_annual') return '年度会员';
    return '免费版';
  }

  async applyProTier(tier: ProTier): Promise<void> {
    const expireAt = tier === 'pro_annual' ? Date.now() + AppConstants.ANNUAL_DURATION_MS : 0;
    await this.updateSettings({ proTier: tier, proExpireAt: expireAt });
  }

  scanPageLimit(): number {
    return this.isPro() ? AppConstants.MAX_STAGING_PAGES : AppConstants.FREE.scanPagesPerSession;
  }

  archiveCount(): number {
    return this.docs.length;
  }

  canArchiveMore(): boolean {
    return this.isPro() || this.docs.length < AppConstants.FREE.archiveDocs;
  }

  canExportExpensePack(): boolean {
    if (this.isPro()) return true;
    return this.exportCount() < AppConstants.FREE.expenseExports;
  }

  exportCount(): number {
    try {
      return this.prefs ? (this.prefs.getSync(AppStore.EXPORT_COUNT_KEY, 0) as number) : 0;
    } catch (_e) {
      return 0;
    }
  }

  async recordExpenseExport(): Promise<void> {
    if (!this.prefs) return;
    try {
      const next = this.exportCount() + 1;
      this.prefs.putSync(AppStore.EXPORT_COUNT_KEY, next);
      await this.prefs.flush();
    } catch (_e) {
      // ignore
    }
  }

  vaultLimit(): number {
    return this.isPro() ? 999 : AppConstants.FREE.vaultDocs;
  }

  vaultCount(): number {
    return this.docs.filter((doc) => doc.inVault).length;
  }

  canAddVaultDoc(): boolean {
    return this.vaultCount() < this.vaultLimit();
  }

  reminderLimit(): number {
    return this.isPro() ? 999 : AppConstants.FREE.activeReminders;
  }

  // ---------------- 文档库查询 ----------------
  setActiveTab(index: number): void {
    this.activeTab = index;
  }

  setLibraryCategory(category: LibraryCategory): void {
    this.libraryCategory = category;
  }

  setLibraryQuery(query: string): void {
    this.libraryQuery = query;
  }

  setSelectedDoc(id: string): void {
    this.selectedDocId = id;
  }

  /** 分类 + 关键字过滤后的文档列表（内存检索，实时输入无延迟）。 */
  filteredLibraryDocs(): ArchiveDoc[] {
    const category = this.libraryCategory;
    const query = this.libraryQuery.trim();
    let list = this.docs.filter((doc) => {
      if (category === 'all') {
        return this.vaultUnlocked || !doc.inVault;
      }
      if (category === 'vault') return doc.inVault;
      return doc.category === category && !doc.inVault;
    });
    if (query.length > 0) {
      const hits = searchDocuments(list, query);
      list = hits.map((hit) => hit.doc);
    }
    return list;
  }

  /** 按月分组（日期倒序，组内按创建时间倒序）。 */
  monthGroups(docs: ArchiveDoc[]): DocMonthGroup[] {
    const groups: DocMonthGroup[] = [];
    const map: Map<string, ArchiveDoc[]> = new Map();
    for (const doc of docs) {
      const monthKey = doc.date && doc.date.length >= 7 ? doc.date.slice(0, 7) : todayString().slice(0, 7);
      if (!map.has(monthKey)) map.set(monthKey, []);
      (map.get(monthKey) as ArchiveDoc[]).push(doc);
    }
    const keys: string[] = [];
    map.forEach((_value: ArchiveDoc[], key: string) => {
      keys.push(key);
    });
    keys.sort((a, b) => b.localeCompare(a));
    for (const key of keys) {
      const items = map.get(key) as ArchiveDoc[];
      groups.push({
        monthKey: key,
        title: monthLabel(key),
        count: items.length,
        docs: items
      });
    }
    return groups;
  }

  monthGroupsForLibrary(): DocMonthGroup[] {
    return this.monthGroups(this.filteredLibraryDocs());
  }

  countByCategory(category: LibraryCategory): number {
    if (category === 'all') return this.docs.filter((doc) => !doc.inVault).length;
    if (category === 'vault') return this.docs.filter((doc) => doc.inVault).length;
    return this.docs.filter((doc) => doc.category === category && !doc.inVault).length;
  }

  getDoc(id: string): ArchiveDoc | null {
    const found = this.docs.find((doc) => doc.id === id);
    return found ? found : null;
  }

  selectedDoc(): ArchiveDoc | null {
    if (this.selectedDocId) {
      const found = this.getDoc(this.selectedDocId);
      if (found) return found;
    }
    const list = this.filteredLibraryDocs();
    return list.length > 0 ? list[0] : null;
  }

  // ---------------- 报销统计 ----------------
  expenseSummary(): ExpenseSummary {
    return summarize(this.docs);
  }

  checkedDocs(): ArchiveDoc[] {
    return this.docs.filter((doc) => doc.category === 'invoice' && doc.checked);
  }

  invoices(): ArchiveDoc[] {
    return this.docs.filter((doc) => doc.category === 'invoice');
  }

  upcomingExpiries(withinDays: number = 60): ArchiveDoc[] {
    return this.docs
      .filter((doc) => doc.expiryDate.length > 0)
      .filter((doc) => {
        const days = daysUntil(doc.expiryDate);
        return days >= 0 && days <= withinDays;
      })
      .sort((a, b) => daysUntil(a.expiryDate) - daysUntil(b.expiryDate));
  }

  // ---------------- 勾选与编辑 ----------------
  async toggleChecked(docId: string): Promise<void> {
    const doc = this.getDoc(docId);
    if (!doc) return;
    const next = !doc.checked;
    this.docs = this.docs.map((item) => {
      if (item.id !== docId) return item;
      const copy: ArchiveDoc = cloneDoc(item);
      copy.checked = next;
      copy.updatedAt = Date.now();
      return copy;
    });
    await this.repo.updateChecked(docId, next);
    this.cacheCards();
  }

  async setAllInvoicesChecked(checked: boolean): Promise<void> {
    this.docs = computeAllChecked(this.docs, checked);
    await this.repo.updateCheckedAll(checked);
    this.cacheCards();
  }

  async updateFieldValue(docId: string, key: string, value: string): Promise<void> {
    const doc = this.getDoc(docId);
    if (!doc) return;
    const fields: ExtractedField[] = doc.fields.map((field) => {
      if (field.key !== key) return field;
      const updatedField: ExtractedField = cloneField(field);
      updatedField.value = value;
      updatedField.edited = true;
      updatedField.confidence = 1.0;
      return updatedField;
    });
    let amountCents = doc.amountCents;
    if (key === 'totalAmount') {
      const numeric = value.replace(/[^\d.]/g, '');
      const parsed = parseFloat(numeric);
      if (Number.isFinite(parsed)) amountCents = Math.round(parsed * 100);
    }
    let expiryDate = doc.expiryDate;
    if (key === 'expiryDate') expiryDate = value;
    const lowKey = doc.lowConfidenceKey === key ? '' : doc.lowConfidenceKey;
    const updated: ArchiveDoc = cloneDoc(doc);
    updated.fields = fields;
    updated.amountCents = amountCents;
    updated.expiryDate = expiryDate;
    updated.lowConfidenceKey = lowKey;
    updated.updatedAt = Date.now();
    this.replaceDoc(updated);
    await this.repo.updateDoc(updated);
    this.cacheCards();
  }

  async updateDocTitle(docId: string, title: string): Promise<void> {
    const doc = this.getDoc(docId);
    if (!doc || title.trim().length === 0) return;
    const updated: ArchiveDoc = cloneDoc(doc);
    updated.title = title.trim();
    updated.updatedAt = Date.now();
    this.replaceDoc(updated);
    await this.repo.updateDoc(updated);
    this.cacheCards();
  }

  async updateCategory(docId: string, category: DocCategory): Promise<void> {
    const doc = this.getDoc(docId);
    if (!doc) return;
    const updated: ArchiveDoc = cloneDoc(doc);
    updated.category = category;
    updated.updatedAt = Date.now();
    this.replaceDoc(updated);
    await this.repo.updateDoc(updated);
    this.cacheCards();
  }

  async toggleReimbursed(docId: string): Promise<void> {
    const doc = this.getDoc(docId);
    if (!doc) return;
    const updated: ArchiveDoc = cloneDoc(doc);
    updated.reimbursed = !doc.reimbursed;
    updated.updatedAt = Date.now();
    this.replaceDoc(updated);
    await this.repo.updateDoc(updated);
  }

  private replaceDoc(updated: ArchiveDoc): void {
    this.docs = this.docs.map((doc) => doc.id === updated.id ? updated : doc);
  }

  // ---------------- 归档写入 ----------------
  /** 保存扫描/导入草稿：staging 页转正 + 落库 + 刷新卡片。 */
  async saveDraft(draft: ScanDraft): Promise<ArchiveDoc> {
    const docId = `doc_${Date.now()}`;
    const pages: DocPageMeta[] = [];
    for (let i = 0; i < draft.pages.length; i++) {
      const staged = draft.pages[i];
      try {
        const promoted = await this.files.promoteStaging(docId, i, staged.imagePath, staged.filter);
        pages.push(promoted);
      } catch (e) {
        hilog.warn(0x0001, LOG_TAG, 'promote page failed: %{public}s', JSON.stringify(e));
      }
    }
    const now = Date.now();
    const doc: ArchiveDoc = {
      id: docId,
      title: draft.title,
      category: draft.category,
      tags: PureScanTags.forCategory(draft.category),
      date: draft.date || todayString(),
      createdAt: now,
      updatedAt: now,
      paperType: draft.paperType,
      sealText: draft.sealText,
      fields: draft.fields,
      ocrText: draft.ocrText,
      amountCents: draft.amountCents,
      expiryDate: draft.expiryDate,
      inVault: false,
      duplicate: draft.duplicate,
      lowConfidenceKey: draft.lowConfidenceKey,
      pages: pages,
      checked: draft.category === 'invoice' && !draft.duplicate,
      reimbursed: false,
      source: draft.source
    };
    await this.repo.upsertDoc(doc);
    this.docs = [doc, ...this.docs];
    this.selectedDocId = doc.id;
    await this.reconcileDuplicates();
    if (draft.expiryDate && draft.category !== 'invoice') {
      await this.addRemindersForDoc(doc);
    }
    this.pulseLiveCapsule('已归档 1 份', 100, 'done');
    this.cacheCards();
    return doc;
  }

  async deleteDoc(docId: string): Promise<void> {
    const doc = this.getDoc(docId);
    if (!doc) return;
    // 先取消该文档关联的代理提醒，避免通知点开后是空数据
    const targets = this.reminders.filter((item) => item.docId === docId);
    for (const record of targets) {
      await ReminderService.cancel(record.reminderId);
      await this.repo.deleteReminder(record.docId, record.advanceDays);
    }
    await this.repo.deleteDoc(docId);
    this.files.deleteDocImages(docId);
    this.docs = this.docs.filter((item) => item.id !== docId);
    this.reminders = await this.repo.listReminders();
    if (this.selectedDocId === docId) {
      this.selectedDocId = this.docs.length > 0 ? this.docs[0].id : '';
    }
    this.cacheCards();
  }

  /** 报销包生成后把选中发票标记为已报销（不影响后续导出）。 */
  async markSelectedReimbursed(): Promise<void> {
    for (const doc of this.checkedDocs()) {
      if (!doc.reimbursed) {
        const updated: ArchiveDoc = cloneDoc(doc);
        updated.reimbursed = true;
        updated.checked = false;
        updated.updatedAt = Date.now();
        this.replaceDoc(updated);
        await this.repo.updateDoc(updated);
      }
    }
    this.cacheCards();
  }

  // ---------------- 查重 ----------------
  async reconcileDuplicates(): Promise<void> {
    const duplicates = findDuplicateDocs(this.docs);
    const duplicateIds = new Set(duplicates.map((doc) => doc.id));
    let changed = false;
    const next = this.docs.map((doc) => {
      const shouldDuplicate = duplicateIds.has(doc.id);
      if (doc.duplicate === shouldDuplicate) return doc;
      changed = true;
      const copy: ArchiveDoc = cloneDoc(doc);
      copy.duplicate = shouldDuplicate;
      if (shouldDuplicate && copy.checked) copy.checked = false;
      return copy;
    });
    if (changed) {
      this.docs = next;
      for (const doc of next) {
        try {
          await this.repo.updateDoc(doc);
        } catch (_e) {
          // ignore
        }
      }
    }
  }

  // ---------------- 保险箱 ----------------
  async unlockVault(): Promise<VaultOpResult> {
    if (this.vaultUnlocked) return { ok: true, message: '' };
    const result = await this.vaultService.authenticate('解锁净扫加密保险箱');
    if (!result.ok) {
      return { ok: false, message: result.message };
    }
    this.vaultUnlocked = true;
    await ThemeManager.setPrivacyMode(true);
    this.pulseLiveCapsule('保险箱已解锁', 100, 'done');
    return { ok: true, message: '' };
  }

  async lockVault(): Promise<void> {
    this.vaultUnlocked = false;
    this.releaseVaultMaps();
    await ThemeManager.setPrivacyMode(false);
    if (this.libraryCategory === 'vault') {
      this.libraryCategory = 'all';
    }
  }

  private releaseVaultMaps(): void {
    this.vaultPixelMaps.forEach((pixelMap) => {
      pixelMap.release().catch(() => {});
    });
    this.vaultPixelMaps.clear();
  }

  /** 保险箱页图按需解密（仅在解锁后调用）。 */
  async loadVaultPage(docId: string, pageIndex: number, imageRel: string): Promise<image.PixelMap | null> {
    if (!this.vaultUnlocked) return null;
    const key = `${docId}_${pageIndex}`;
    const cached = this.vaultPixelMaps.get(key);
    if (cached) return cached;
    try {
      const packed = this.files.readBytes(imageRel);
      const plain = await this.vaultService.decryptBytes(packed);
      if (plain.length === 0) return null;
      const source = image.createImageSource(plain.buffer);
      try {
        const pixelMap = await source.createPixelMap();
        this.vaultPixelMaps.set(key, pixelMap);
        return pixelMap;
      } finally {
        source.release().catch(() => {});
      }
    } catch (e) {
      hilog.warn(0x0001, LOG_TAG, 'vault decrypt failed: %{public}s', JSON.stringify(e));
      return null;
    }
  }

  /** 文档移入/移出保险箱（逐页加密/解密，正文与缩略图都不留明文）。 */
  async toggleVault(docId: string): Promise<VaultOpResult> {
    const doc = this.getDoc(docId);
    if (!doc) return { ok: false, message: '文档不存在' };
    if (!doc.inVault) {
      if (!this.canAddVaultDoc()) {
        return { ok: false, message: `免费版保险箱最多存放 ${this.vaultLimit()} 份证件，升级 Pro 可无限存放` };
      }
      const pages: DocPageMeta[] = [];
      for (const page of doc.pages) {
        try {
          const plain = this.files.readBytes(page.imagePath);
          const cipher = await this.vaultService.encryptBytes(plain);
          const rel = VaultService.vaultPageRel(doc.id, page.index);
          this.files.writeBytes(rel, cipher);
          pages.push({
            index: page.index, imagePath: rel, thumbPath: '', filter: page.filter,
            width: page.width, height: page.height
          });
        } catch (e) {
          return { ok: false, message: '加密失败，请重试' };
        }
      }
      this.files.deleteDirRecursive(this.files.abs(`docs/${doc.id}`));
      this.files.deleteDirRecursive(this.files.abs(`thumbs/${doc.id}`));
      const updated: ArchiveDoc = cloneDoc(doc);
      updated.inVault = true;
      updated.pages = pages;
      updated.updatedAt = Date.now();
      this.replaceDoc(updated);
      await this.repo.upsertDoc(updated);
      await ThemeManager.setPrivacyMode(true);
      this.cacheCards();
      return { ok: true, message: '已加密移入保险箱' };
    }
    // 移出：解密回 docs/ 并重建缩略图
    const pages: DocPageMeta[] = [];
    for (const page of doc.pages) {
      try {
        const packed = this.files.readBytes(page.imagePath);
        const plain = await this.vaultService.decryptBytes(packed);
        if (plain.length === 0) return { ok: false, message: '解密失败，密钥不匹配或文件损坏' };
        const promoted = await this.files.savePageFromBytes(doc.id, page.index, plain, page.filter);
        pages.push(promoted);
      } catch (e) {
        return { ok: false, message: '解密失败，请重试' };
      }
    }
    this.files.deleteDirRecursive(this.files.abs(`vault/${doc.id}`));
    const updated: ArchiveDoc = cloneDoc(doc);
    updated.inVault = false;
    updated.pages = pages;
    updated.updatedAt = Date.now();
    this.replaceDoc(updated);
    await this.repo.upsertDoc(updated);
    await ThemeManager.setPrivacyMode(false);
    this.cacheCards();
    return { ok: true, message: '已移出保险箱' };
  }

  // ---------------- 提醒 ----------------
  async addRemindersForDoc(doc: ArchiveDoc): Promise<void> {
    const activeReminders = this.reminders.filter((item) => item.reminderId >= 0);
    let budget = this.reminderLimit() - activeReminders.length;
    if (budget <= 0) return;
    const advances = ReminderService.ADVANCES.filter((days) => daysUntil(doc.expiryDate) >= days);
    for (const days of advances) {
      if (budget <= 0) break;
      const records = await ReminderService.publishForDoc(this.getContext(), doc, [days]);
      for (const record of records) {
        await this.repo.saveReminder(record);
        budget--;
      }
    }
    this.reminders = await this.repo.listReminders();
    this.cacheCards();
  }

  async removeReminder(record: ReminderRecord): Promise<void> {
    await ReminderService.cancel(record.reminderId);
    await this.repo.deleteReminder(record.docId, record.advanceDays);
    this.reminders = await this.repo.listReminders();
  }

  remindersForDoc(docId: string): ReminderRecord[] {
    return this.reminders.filter((item) => item.docId === docId);
  }

  // ---------------- 实况胶囊 ----------------
  pulseLiveCapsule(text: string, percent: number, tone: string = 'idle'): void {
    this.liveCapsuleText = text;
    this.liveCapsulePercent = percent;
    this.liveCapsuleTone = tone;
    this.liveCapsuleVisible = this.settings.liveViewEnabled;
  }

  // ---------------- 备份 / 抹除 / 恢复演示 ----------------
  async exportBackup(): Promise<BackupResult> {
    const result = await BackupService.exportBackup(this.getContext(), this.files, this.docs,
      this.reminders, this.settings);
    if (result.ok) {
      await this.updateSettings({ lastBackupAt: Date.now() });
    }
    return result;
  }

  async wipeAllData(): Promise<void> {
    await ReminderService.cancelAll();
    await this.repo.clearAll();
    this.files.wipeAll();
    this.docs = [];
    this.reminders = [];
    this.selectedDocId = '';
    this.vaultUnlocked = false;
    await ThemeManager.setPrivacyMode(false);
    await this.updateSettings({ demoSeeded: true });
    this.cacheCards();
    this.pulseLiveCapsule('已清空', 0, 'idle');
  }

  async restoreDemoData(): Promise<void> {
    await this.repo.clearAll();
    const seeded = await DemoSeeder.seed(this.repo, this.files);
    this.docs = await this.repo.loadAll();
    this.selectedDocId = seeded.length > 0 ? seeded[0].id : '';
    await this.updateSettings({ demoSeeded: true });
    this.pulseLiveCapsule('演示数据已恢复', 100, 'done');
    this.cacheCards();
  }

  // ---------------- 卡片 ----------------
  private cacheCards(): void {
    if (!this.context) return;
    const data = HomeCards.build(this.docs);
    HomeCards.save(this.context, data);
    HomeCards.push(this.context).catch(() => {});
  }

  // ---------------- 外部唤起 ----------------
  setPendingMenuCode(code: string): void {
    this.pendingMenuCode = code;
  }

  consumePendingMenuCode(): string {
    const code = this.pendingMenuCode;
    this.pendingMenuCode = '';
    return code;
  }

  setPendingExternalUri(uri: string): void {
    this.pendingExternalUri = uri;
  }

  consumePendingExternalUri(): string {
    const uri = this.pendingExternalUri;
    this.pendingExternalUri = '';
    return uri;
  }

  /** 后台超时自动上锁（EntryAbility.onBackground 调用）。 */
  lockVaultOnBackground(): void {
    if (!this.settings.appLockEnabled) return;
    if (this.vaultUnlocked) {
      this.lockVault().catch(() => {});
    }
  }

  /** 复制/分享等需要的绝对路径。 */
  absPath(rel: string): string {
    return this.files.abs(rel);
  }

  /** 供搜索页使用的 RDB 候选检索（1 万份时仍走词元索引）。 */
  async searchViaRepository(query: string): Promise<ArchiveDoc[]> {
    const tokens = tokenizeQuery(query);
    if (tokens.length === 0) return [];
    const candidates = await this.repo.searchCandidates(tokens);
    return candidates.filter((doc) => this.vaultUnlocked || !doc.inVault);
  }
}

/** 新归档文档的默认标签。 */
class PureScanTags {
  static forCategory(category: DocCategory): string[] {
    if (category === 'invoice') return ['发票'];
    if (category === 'contract') return ['合同'];
    if (category === 'vault') return ['证件', '加密'];
    if (category === 'table') return ['表格'];
    if (category === 'receipt') return ['收据'];
    return ['扫描'];
  }
}
