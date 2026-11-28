/**
 * 报销汇总 CSV 导出（纯逻辑，宿主单测覆盖）。
 *
 * 兼容 Excel / WPS / 财务系统导入：
 *  - 带 UTF-8 BOM，Excel 直接双击不乱码；
 *  - 字段做 RFC 4180 转义（含逗号/引号/换行）；
 *  - 金额保留两位小数，日期统一 YYYY-MM-DD。
 */
import { ExpenseRow } from './ExpenseCalc';

export const CSV_HEADER: string[] = [
  '序号',
  '文档标题',
  '开票日期',
  '金额(元)',
  '销方名称',
  '发票号码',
  '购方税号',
  '费用类型',
  '报销状态',
  '备注'
];

function escapeCell(value: string): string {
  const text = value === null || value === undefined ? '' : `${value}`;
  if (/[",\n\r]/.test(text)) {
    return `"${text.replace(/"/g, '""')}"`;
  }
  return text;
}

function centsToFixed(cents: number): string {
  const abs = Math.abs(Math.trunc(cents));
  return `${Math.floor(abs / 100)}.${(abs % 100).toString().padStart(2, '0')}`;
}

/** 单行 CSV（不含换行）。 */
export function buildCsvLine(cells: string[]): string {
  return cells.map(escapeCell).join(',');
}

/** 完整报销汇总 CSV 文本（含 BOM）。 */
export function buildExpenseCsv(rows: ExpenseRow[], totalCents: number, monthKey: string): string {
  const lines: string[] = [];
  lines.push(buildCsvLine([`PureScan 净扫 · 报销汇总（${monthKey || '全部'}）`]));
  lines.push(buildCsvLine([`导出时间`, `${new Date().toISOString().slice(0, 10)}`, '零广告 / 100% 端侧处理']));
  lines.push('');
  lines.push(buildCsvLine(CSV_HEADER));
  for (const row of rows) {
    lines.push(buildCsvLine([
      `${row.index}`,
      row.title,
      row.date,
      centsToFixed(row.amountCents),
      row.sellerName,
      row.invoiceNumber,
      row.buyerTaxId,
      row.expenseType,
      row.reimbursed ? '已报销' : '待报销',
      row.duplicate ? '发票号码重复' : ''
    ]));
  }
  lines.push('');
  lines.push(buildCsvLine(['合计', `${rows.length} 张`, '', centsToFixed(totalCents)]));
  return '\uFEFF' + lines.join('\r\n') + '\r\n';
}

/** 报销包文件名（CSV）。 */
export function csvFileName(monthKey: string): string {
  return `报销汇总_${monthKey || 'all'}.csv`;
}
