import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import {
  ArchiveDoc, DocCategory, DocPageMeta, DocSource, ExtractedField, PageFilter, ReminderRecord
} from '../logic/Model';
import { buildSearchTokens } from '../logic/SearchIndex';

const LOG_TAG = 'PureScanDb';

/**
 * 本地归档库（RDB）。
 *
 * 表结构：
 *  documents         文档主表（含 OCR 全文与 `search_tokens` 词元串）
 *  document_pages    页面/图片元数据（不含二进制，图片在沙箱文件里）
 *  reminders         到期提醒与系统 reminderId 的映射
 *
 * 全文检索方案：写入时把文档切成词元（中文 bigram + 英文/数字词）存 `search_tokens`，
 * 查询时逐 token `LIKE '% token %'` 做全命中过滤，再在内存里按权重打分排序；
 * 这样不依赖 RDB 的 FTS 扩展，1 万份文档的检索仍在百毫秒级。
 */
export class DocumentRepository {
  private rdb: relationalStore.RdbStore | null = null;

  async init(context: common.Context): Promise<void> {
    if (this.rdb) return;
    const config: relationalStore.StoreConfig = {
      name: AppConstants.DB_NAME,
      securityLevel: relationalStore.SecurityLevel.S1
    };
    this.rdb = await relationalStore.getRdbStore(context, config);
    await this.createTables();
  }

  private async createTables(): Promise<void> {
    const store = this.rdb;
    if (!store) return;
    await store.executeSql(`
      CREATE TABLE IF NOT EXISTS documents (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        category TEXT NOT NULL,
        tags TEXT NOT NULL DEFAULT '[]',
        date TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        paper_type TEXT NOT NULL DEFAULT '',
        seal_text TEXT NOT NULL DEFAULT '',
        fields TEXT NOT NULL DEFAULT '[]',
        ocr_text TEXT NOT NULL DEFAULT '',
        amount_cents INTEGER NOT NULL DEFAULT 0,
        expiry_date TEXT NOT NULL DEFAULT '',
        in_vault INTEGER NOT NULL DEFAULT 0,
        duplicate INTEGER NOT NULL DEFAULT 0,
        low_confidence_key TEXT NOT NULL DEFAULT '',
        checked INTEGER NOT NULL DEFAULT 0,
        reimbursed INTEGER NOT NULL DEFAULT 0,
        source TEXT NOT NULL DEFAULT 'scan',
        search_tokens TEXT NOT NULL DEFAULT ''
      )
    `);
    await store.executeSql(`
      CREATE TABLE IF NOT EXISTS document_pages (
        doc_id TEXT NOT NULL,
        page_index INTEGER NOT NULL,
        image_path TEXT NOT NULL,
        thumb_path TEXT NOT NULL,
        filter TEXT NOT NULL DEFAULT 'enhance',
        width INTEGER NOT NULL DEFAULT 0,
        height INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (doc_id, page_index)
      )
    `);
    await store.executeSql(`
      CREATE TABLE IF NOT EXISTS reminders (
        doc_id TEXT NOT NULL,
        doc_title TEXT NOT NULL,
        expiry_date TEXT NOT NULL,
        advance_days INTEGER NOT NULL,
        reminder_id INTEGER NOT NULL DEFAULT -1,
        created_at INTEGER NOT NULL,
        PRIMARY KEY (doc_id, advance_days)
      )
    `);
    // 常用排序/过滤字段的索引
    await store.executeSql('CREATE INDEX IF NOT EXISTS idx_documents_date ON documents(date DESC)');
    await store.executeSql('CREATE INDEX IF NOT EXISTS idx_documents_category ON documents(category)');
  }

  private requireStore(): relationalStore.RdbStore {
    if (!this.rdb) {
      throw new Error('DocumentRepository 尚未 init');
    }
    return this.rdb;
  }

  private docFromRow(rs: relationalStore.ResultSet): ArchiveDoc {
    const category = rs.getString(rs.getColumnIndex('category')) as DocCategory;
    return {
      id: rs.getString(rs.getColumnIndex('id')),
      title: rs.getString(rs.getColumnIndex('title')),
      category: category,
      tags: DocumentRepository.parseStringArray(rs.getString(rs.getColumnIndex('tags'))),
      date: rs.getString(rs.getColumnIndex('date')),
      createdAt: rs.getLong(rs.getColumnIndex('created_at')),
      updatedAt: rs.getLong(rs.getColumnIndex('updated_at')),
      paperType: rs.getString(rs.getColumnIndex('paper_type')),
      sealText: rs.getString(rs.getColumnIndex('seal_text')),
      fields: JSON.parse(rs.getString(rs.getColumnIndex('fields'))) as ExtractedField[],
      ocrText: rs.getString(rs.getColumnIndex('ocr_text')),
      amountCents: rs.getLong(rs.getColumnIndex('amount_cents')),
      expiryDate: rs.getString(rs.getColumnIndex('expiry_date')),
      inVault: rs.getLong(rs.getColumnIndex('in_vault')) === 1,
      duplicate: rs.getLong(rs.getColumnIndex('duplicate')) === 1,
      lowConfidenceKey: rs.getString(rs.getColumnIndex('low_confidence_key')),
      pages: [],
      checked: rs.getLong(rs.getColumnIndex('checked')) === 1,
      reimbursed: rs.getLong(rs.getColumnIndex('reimbursed')) === 1,
      source: rs.getString(rs.getColumnIndex('source')) as DocSource
    };
  }

  private static parseStringArray(raw: string): string[] {
    try {
      const parsed = JSON.parse(raw) as string[];
      return Array.isArray(parsed) ? parsed : [];
    } catch (_e) {
      return [];
    }
  }

  private pageFromRow(rs: relationalStore.ResultSet): DocPageMeta {
    return {
      index: rs.getLong(rs.getColumnIndex('page_index')),
      imagePath: rs.getString(rs.getColumnIndex('image_path')),
      thumbPath: rs.getString(rs.getColumnIndex('thumb_path')),
      filter: rs.getString(rs.getColumnIndex('filter')) as PageFilter,
      width: rs.getLong(rs.getColumnIndex('width')),
      height: rs.getLong(rs.getColumnIndex('height'))
    };
  }

  /** 读取全部文档（含页面元数据）。 */
  async loadAll(): Promise<ArchiveDoc[]> {
    const store = this.requireStore();
    const docs: ArchiveDoc[] = [];
    const rs = await store.querySql('SELECT * FROM documents ORDER BY date DESC, created_at DESC');
    try {
      while (rs.goToNextRow()) {
        docs.push(this.docFromRow(rs));
      }
    } finally {
      rs.close();
    }
    if (docs.length === 0) return docs;
    const byId: Map<string, ArchiveDoc> = new Map();
    for (const doc of docs) byId.set(doc.id, doc);
    const pageRs = await store.querySql('SELECT * FROM document_pages ORDER BY doc_id, page_index');
    try {
      while (pageRs.goToNextRow()) {
        const docId = pageRs.getString(pageRs.getColumnIndex('doc_id'));
        const doc = byId.get(docId);
        if (doc) doc.pages.push(this.pageFromRow(pageRs));
      }
    } finally {
      pageRs.close();
    }
    return docs;
  }

  async getDoc(id: string): Promise<ArchiveDoc | null> {
    const store = this.requireStore();
    const rs = await store.querySql('SELECT * FROM documents WHERE id = ?', [id]);
    try {
      if (!rs.goToNextRow()) return null;
      const doc = this.docFromRow(rs);
      doc.pages = await this.loadPages(id);
      return doc;
    } finally {
      rs.close();
    }
  }

  async loadPages(docId: string): Promise<DocPageMeta[]> {
    const store = this.requireStore();
    const pages: DocPageMeta[] = [];
    const rs = await store.querySql('SELECT * FROM document_pages WHERE doc_id = ? ORDER BY page_index', [docId]);
    try {
      while (rs.goToNextRow()) pages.push(this.pageFromRow(rs));
    } finally {
      rs.close();
    }
    return pages;
  }

  private toBucket(doc: ArchiveDoc): relationalStore.ValuesBucket {
    return {
      'id': doc.id,
      'title': doc.title,
      'category': doc.category,
      'tags': JSON.stringify(doc.tags),
      'date': doc.date,
      'created_at': doc.createdAt,
      'updated_at': doc.updatedAt,
      'paper_type': doc.paperType,
      'seal_text': doc.sealText,
      'fields': JSON.stringify(doc.fields),
      'ocr_text': doc.ocrText,
      'amount_cents': doc.amountCents,
      'expiry_date': doc.expiryDate,
      'in_vault': doc.inVault ? 1 : 0,
      'duplicate': doc.duplicate ? 1 : 0,
      'low_confidence_key': doc.lowConfidenceKey,
      'checked': doc.checked ? 1 : 0,
      'reimbursed': doc.reimbursed ? 1 : 0,
      'source': doc.source,
      'search_tokens': buildSearchTokens(doc)
    };
  }

  /** 新增或整条替换（页面表跟随重建）。 */
  async upsertDoc(doc: ArchiveDoc): Promise<void> {
    const store = this.requireStore();
    await store.insert('documents', this.toBucket(doc), relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
    const pagePred = new relationalStore.RdbPredicates('document_pages');
    pagePred.equalTo('doc_id', doc.id);
    await store.delete(pagePred);
    for (const page of doc.pages) {
      await store.insert('document_pages', {
        'doc_id': doc.id,
        'page_index': page.index,
        'image_path': page.imagePath,
        'thumb_path': page.thumbPath,
        'filter': page.filter,
        'width': page.width,
        'height': page.height
      }, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
    }
  }

  async updateDoc(doc: ArchiveDoc): Promise<void> {
    const store = this.requireStore();
    const pred = new relationalStore.RdbPredicates('documents');
    pred.equalTo('id', doc.id);
    await store.update(this.toBucket(doc), pred);
  }

  async updateChecked(id: string, checked: boolean): Promise<void> {
    const store = this.requireStore();
    const pred = new relationalStore.RdbPredicates('documents');
    pred.equalTo('id', id);
    await store.update({ 'checked': checked ? 1 : 0 }, pred);
  }

  async updateCheckedAll(checked: boolean): Promise<void> {
    const store = this.requireStore();
    await store.executeSql('UPDATE documents SET checked = ? WHERE category = \'invoice\'', [checked ? 1 : 0]);
  }

  async deleteDoc(id: string): Promise<void> {
    const store = this.requireStore();
    const docPred = new relationalStore.RdbPredicates('documents');
    docPred.equalTo('id', id);
    await store.delete(docPred);
    const pagePred = new relationalStore.RdbPredicates('document_pages');
    pagePred.equalTo('doc_id', id);
    await store.delete(pagePred);
    const reminderPred = new relationalStore.RdbPredicates('reminders');
    reminderPred.equalTo('doc_id', id);
    await store.delete(reminderPred);
  }

  /**
   * 词元过滤检索：所有 token 都必须命中（AND）。
   * rank 在内存层用 SearchIndex.scoreDoc 完成。
   */
  async searchCandidates(tokens: string[]): Promise<ArchiveDoc[]> {
    if (tokens.length === 0) return [];
    const store = this.requireStore();
    let sql = 'SELECT * FROM documents WHERE 1 = 1';
    const args: relationalStore.ValueType[] = [];
    const capped = tokens.slice(0, 8);
    for (const token of capped) {
      sql += ' AND search_tokens LIKE ?';
      args.push(`% ${token} %`);
    }
    const docs: ArchiveDoc[] = [];
    const rs = await store.querySql(sql, args);
    try {
      while (rs.goToNextRow()) docs.push(this.docFromRow(rs));
    } finally {
      rs.close();
    }
    if (docs.length === 0) return docs;
    // 页面元数据按需补全（检索结果列表只用第一页缩略图）
    for (const doc of docs) {
      doc.pages = await this.loadPages(doc.id);
    }
    return docs;
  }

  /** 按发票号码查重（报销包与扫描归档时调用）。 */
  async findByInvoiceNumber(invoiceNumber: string): Promise<ArchiveDoc | null> {
    if (!invoiceNumber) return null;
    const store = this.requireStore();
    const rs = await store.querySql(
      'SELECT * FROM documents WHERE category = \'invoice\' AND fields LIKE ? LIMIT 1',
      [`%${invoiceNumber}%`]
    );
    try {
      if (!rs.goToNextRow()) return null;
      const doc = this.docFromRow(rs);
      doc.pages = await this.loadPages(doc.id);
      return doc;
    } finally {
      rs.close();
    }
  }

  async countDocs(): Promise<number> {
    return this.scalarCount('SELECT COUNT(*) FROM documents');
  }

  async countInVault(): Promise<number> {
    return this.scalarCount('SELECT COUNT(*) FROM documents WHERE in_vault = 1');
  }

  async countInvoices(): Promise<number> {
    return this.scalarCount('SELECT COUNT(*) FROM documents WHERE category = \'invoice\'');
  }

  private async scalarCount(sql: string): Promise<number> {
    const store = this.requireStore();
    const rs = await store.querySql(sql);
    try {
      if (!rs.goToFirstRow()) return 0;
      return rs.getLong(0);
    } finally {
      rs.close();
    }
  }

  async listReminders(): Promise<ReminderRecord[]> {
    const store = this.requireStore();
    const records: ReminderRecord[] = [];
    const rs = await store.querySql('SELECT * FROM reminders ORDER BY expiry_date ASC');
    try {
      while (rs.goToNextRow()) {
        records.push({
          docId: rs.getString(rs.getColumnIndex('doc_id')),
          docTitle: rs.getString(rs.getColumnIndex('doc_title')),
          expiryDate: rs.getString(rs.getColumnIndex('expiry_date')),
          advanceDays: rs.getLong(rs.getColumnIndex('advance_days')),
          reminderId: rs.getLong(rs.getColumnIndex('reminder_id')),
          createdAt: rs.getLong(rs.getColumnIndex('created_at'))
        });
      }
    } finally {
      rs.close();
    }
    return records;
  }

  async saveReminder(record: ReminderRecord): Promise<void> {
    const store = this.requireStore();
    await store.insert('reminders', {
      'doc_id': record.docId,
      'doc_title': record.docTitle,
      'expiry_date': record.expiryDate,
      'advance_days': record.advanceDays,
      'reminder_id': record.reminderId,
      'created_at': record.createdAt
    }, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async deleteReminder(docId: string, advanceDays: number): Promise<void> {
    const store = this.requireStore();
    await store.executeSql('DELETE FROM reminders WHERE doc_id = ? AND advance_days = ?', [docId, advanceDays]);
  }

  async clearReminders(): Promise<void> {
    const store = this.requireStore();
    await store.executeSql('DELETE FROM reminders');
  }

  async clearAll(): Promise<void> {
    const store = this.requireStore();
    await store.executeSql('DELETE FROM documents');
    await store.executeSql('DELETE FROM document_pages');
    await store.executeSql('DELETE FROM reminders');
    hilog.info(0x0001, LOG_TAG, 'all archives cleared');
  }
}
