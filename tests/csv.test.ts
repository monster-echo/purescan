import { suite, ok, eq, contains } from './harness';
import { DEMO_DOCS, seedToArchiveDoc } from '../entry/src/main/ets/logic/DemoData';
import { buildExpenseRows, markDuplicates, summarize } from '../entry/src/main/ets/logic/ExpenseCalc';
import { buildExpenseCsv, buildCsvLine, CSV_HEADER, csvFileName } from '../entry/src/main/ets/logic/CsvExport';
import { ArchiveDoc } from '../entry/src/main/ets/logic/Model';

function demoDocs(): ArchiveDoc[] {
  const now = Date.now();
  return DEMO_DOCS.map((seed) => seedToArchiveDoc(seed, `docs/${seed.id}/page_0.jpg`,
    `thumbs/${seed.id}/thumb_0.jpg`, 1240, 1754, now));
}

suite('CSV 转义', () => {
  eq(buildCsvLine(['a', 'b']), 'a,b', '普通字段');
  eq(buildCsvLine(['a,b']), '"a,b"', '含逗号');
  eq(buildCsvLine(['a"b']), '"a""b"', '含引号');
  eq(buildCsvLine(['a\nb']), '"a\nb"', '含换行');
  eq(buildCsvLine(['']), '', '空字段');
});

suite('报销汇总 CSV', () => {
  const docs = markDuplicates(demoDocs());
  const rows = buildExpenseRows(docs);
  const summary = summarize(docs);
  const csv = buildExpenseCsv(rows, summary.totalCents, '2026-11');
  ok(csv.charCodeAt(0) === 0xFEFF, '带 UTF-8 BOM');
  contains(csv, 'PureScan 净扫 · 报销汇总（2026-11）', '标题行');
  contains(csv, CSV_HEADER.join(','), '表头');
  contains(csv, '北京全季酒店住宿专票', '含住宿发票');
  contains(csv, '680.00', '金额两位小数');
  contains(csv, '2460.00', '合计金额');
  contains(csv, '合计,4 张,,2460.00', '合计行');
  eq(csvFileName('2026-11'), '报销汇总_2026-11.csv', '文件名');
  // 4 行数据 = 表头前 3 行 + 表头 + 4 + 空行 + 合计 + 行尾
  const lines = csv.split('\r\n').filter((line) => line.length > 0);
  eq(lines.length, 8, '标题+导出+表头+4 行+合计');
});

suite('CSV 空报销单', () => {
  const csv = buildExpenseCsv([], 0, '');
  contains(csv, '合计,0 张,,0.00', '空合计行');
  contains(csv, '（全部）', '空月份标题');
});
