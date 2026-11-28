/**
 * 报销单计算（纯逻辑，宿主单测覆盖）。
 *
 * 对应《需求与设计文档》F12：
 *  - 勾选发票 → 合计金额（分，整数）；
 *  - 发票号码去重：重复项默认不勾选，生成前再次校验；
 *  - 缺字段检查（缺税号 / 缺开票日期）只提示，不阻塞导出。
 */
import { ArchiveDoc, cloneDoc } from './Model';
import { monthLabel, todayString } from './Format';

export interface ExpenseSummary {
  count: number;
  totalCents: number;
  /** 被勾选但发票号重复的张数。 */
  duplicateCount: number;
  missingTaxId: number;
  missingDate: number;
}

export interface ExpenseRow {
  index: number;
  docId: string;
  title: string;
  date: string;
  amountCents: number;
  sellerName: string;
  invoiceNumber: string;
  buyerTaxId: string;
  expenseType: string;
  reimbursed: boolean;
  duplicate: boolean;
}

export interface PackValidation {
  ok: boolean;
  warnings: string[];
  duplicates: ArchiveDoc[];
  missingTaxId: ArchiveDoc[];
}

export function isInvoice(doc: ArchiveDoc): boolean {
  return doc.category === 'invoice';
}

/** 发票号非空才算可去重（很多小票没有号码）。 */
export function invoiceNumberOf(doc: ArchiveDoc): string {
  const field = doc.fields.find((f) => f.key === 'invoiceNumber');
  return field ? field.value.trim() : '';
}

/** 找出所有发票号重复的文档（保留第一条，其余标记重复）。 */
export function findDuplicateDocs(docs: ArchiveDoc[]): ArchiveDoc[] {
  const seen: Set<string> = new Set();
  const duplicates: ArchiveDoc[] = [];
  for (const doc of docs) {
    if (!isInvoice(doc)) continue;
    const number = invoiceNumberOf(doc);
    if (!number) continue;
    if (seen.has(number)) {
      duplicates.push(doc);
    } else {
      seen.add(number);
    }
  }
  return duplicates;
}

/** 给文档列表打上 duplicate 标记（不修改金额，仅影响勾选与提示）。 */
export function markDuplicates(docs: ArchiveDoc[]): ArchiveDoc[] {
  const duplicateIds = new Set(findDuplicateDocs(docs).map((d) => d.id));
  return docs.map((doc) => {
    const copy: ArchiveDoc = cloneDoc(doc);
    copy.duplicate = duplicateIds.has(doc.id);
    return copy;
  });
}

export function checkedInvoices(docs: ArchiveDoc[]): ArchiveDoc[] {
  return docs.filter((doc) => isInvoice(doc) && doc.checked);
}

/** 汇总当前勾选的发票。 */
export function summarize(docs: ArchiveDoc[]): ExpenseSummary {
  const checked = checkedInvoices(docs);
  let totalCents = 0;
  let duplicateCount = 0;
  let missingTaxId = 0;
  let missingDate = 0;
  for (const doc of checked) {
    totalCents += doc.amountCents > 0 ? doc.amountCents : 0;
    if (doc.duplicate) duplicateCount++;
    if (!doc.fields.some((f) => f.key === 'buyerTaxId' && f.value.length >= 15)) missingTaxId++;
    const date = doc.fields.find((f) => f.key === 'issueDate');
    if (!date || !date.value) missingDate++;
  }
  return { count: checked.length, totalCents, duplicateCount, missingTaxId, missingDate };
}

/** 报销包行数据（顺序与 PDF 页序一致）。 */
export function buildExpenseRows(docs: ArchiveDoc[]): ExpenseRow[] {
  const rows: ExpenseRow[] = [];
  let index = 1;
  for (const doc of checkedInvoices(docs)) {
    const seller = doc.fields.find((f) => f.key === 'sellerName');
    const invoiceNumber = doc.fields.find((f) => f.key === 'invoiceNumber');
    const taxId = doc.fields.find((f) => f.key === 'buyerTaxId');
    const expense = doc.fields.find((f) => f.key === 'expenseType');
    const issue = doc.fields.find((f) => f.key === 'issueDate');
    rows.push({
      index: index,
      docId: doc.id,
      title: doc.title,
      date: issue && issue.value ? issue.value : doc.date,
      amountCents: doc.amountCents,
      sellerName: seller ? seller.value : '',
      invoiceNumber: invoiceNumber ? invoiceNumber.value : '',
      buyerTaxId: taxId ? taxId.value : '',
      expenseType: expense ? expense.value : '',
      reimbursed: doc.reimbursed,
      duplicate: doc.duplicate
    });
    index++;
  }
  return rows;
}

/** 生成前的校验：是否为空、是否有重复、是否缺关键字段。 */
export function validatePack(docs: ArchiveDoc[]): PackValidation {
  const warnings: string[] = [];
  const selected = checkedInvoices(docs);
  const duplicates = selected.filter((doc) => doc.duplicate);
  const missingTaxId = selected.filter(
    (doc) => !doc.fields.some((f) => f.key === 'buyerTaxId' && f.value.length >= 15));
  if (selected.length === 0) {
    warnings.push('请至少勾选一张发票');
  }
  if (duplicates.length > 0) {
    warnings.push(`${duplicates.length} 张发票号码重复，已在导出中标注`);
  }
  if (missingTaxId.length > 0) {
    warnings.push(`${missingTaxId.length} 张发票缺少购方税号`);
  }
  return { ok: selected.length > 0, warnings, duplicates, missingTaxId };
}

/** 按月份过滤（monthKey 形如 `2026-11`；空串表示全部）。 */
export function filterByMonth(docs: ArchiveDoc[], monthKey: string): ArchiveDoc[] {
  if (!monthKey) return docs;
  return docs.filter((doc) => doc.date.startsWith(monthKey));
}

/** 当前月 key。 */
export function currentMonthKey(now: Date = new Date()): string {
  return `${now.getFullYear()}-${(now.getMonth() + 1).toString().padStart(2, '0')}`;
}

/** 月份标题（`2026-11` → `2026 年 11 月`），供 SubHeader 使用。 */
export function monthTitle(monthKey: string): string {
  return monthLabel(monthKey);
}

/** 勾选全部 / 清空全部（返回新的文档数组，便于 @Trace 感知）。 */
export function setAllChecked(docs: ArchiveDoc[], checked: boolean): ArchiveDoc[] {
  return docs.map((doc) => {
    if (!isInvoice(doc)) return doc;
    const copy: ArchiveDoc = cloneDoc(doc);
    copy.checked = checked;
    return copy;
  });
}

/** 报销包文件名：`报销包_2026-11.pdf` / `报销汇总_2026-11.csv`。 */
export function packFileNames(monthKey: string): { pdf: string; csv: string } {
  const key = monthKey || todayString().slice(0, 7);
  return { pdf: `报销包_${key}.pdf`, csv: `报销汇总_${key}.csv` };
}
