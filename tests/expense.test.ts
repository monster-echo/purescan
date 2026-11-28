import { suite, ok, eq } from './harness';
import { DEMO_DOCS, seedToArchiveDoc } from '../entry/src/main/ets/logic/DemoData';
import {
  buildExpenseRows, checkedInvoices, findDuplicateDocs, markDuplicates, packFileNames,
  setAllChecked, summarize, validatePack, filterByMonth, invoiceNumberOf
} from '../entry/src/main/ets/logic/ExpenseCalc';
import { ArchiveDoc } from '../entry/src/main/ets/logic/Model';

function demoDocs(): ArchiveDoc[] {
  const now = Date.now();
  return DEMO_DOCS.map((seed) => seedToArchiveDoc(seed, `docs/${seed.id}/page_0.jpg`,
    `thumbs/${seed.id}/thumb_0.jpg`, 1240, 1754, now));
}

suite('报销勾选与合计', () => {
  const docs = markDuplicates(demoDocs());
  const checked = checkedInvoices(docs);
  eq(checked.length, 4, '默认勾选 4 张');
  const summary = summarize(docs);
  eq(summary.count, 4, '汇总张数');
  eq(summary.totalCents, 246000, '合计 ¥2,460.00');
  eq(summary.duplicateCount, 0, '勾选项无重复');
  eq(summary.missingTaxId, 0, '税号齐全');
  eq(summary.missingDate, 0, '日期齐全');
});

suite('重复发票检测', () => {
  const docs = markDuplicates(demoDocs());
  const duplicates = findDuplicateDocs(docs);
  eq(duplicates.length, 1, '1 张重复');
  eq(duplicates[0].id, 'demo-toll', '重复的是通行费');
  eq(invoiceNumberOf(duplicates[0]), '26112000001849200001', '重复票号');
  const toll = docs.find((d) => d.id === 'demo-toll');
  eq(toll ? toll.duplicate : false, true, '标记 duplicate');
  eq(toll ? toll.checked : true, false, '重复项默认不勾选');
});

suite('全选 / 清空与校验', () => {
  let docs = markDuplicates(demoDocs());
  docs = setAllChecked(docs, true);
  const summary = summarize(docs);
  eq(summary.count, 6, '全选 6 张发票');
  eq(summary.totalCents, 267140, '合计 ¥2,671.40');
  eq(summary.duplicateCount, 1, '含 1 张重复');
  const validation = validatePack(docs);
  eq(validation.ok, true, '可导出');
  eq(validation.duplicates.length, 1, '校验发现重复');
  ok(validation.warnings.length >= 1, '有提示文案');

  docs = setAllChecked(docs, false);
  const empty = validatePack(docs);
  eq(empty.ok, false, '空勾选不可导出');
});

suite('报销包行数据', () => {
  const docs = markDuplicates(demoDocs());
  const rows = buildExpenseRows(docs);
  eq(rows.length, 4, '4 行');
  eq(rows[0].index, 1, '序号从 1 开始');
  const hotel = rows.find((r) => r.docId === 'demo-hotel');
  ok(hotel !== undefined, '含住宿发票');
  eq(hotel ? hotel.amountCents : 0, 68000, '行金额');
  eq(rows[3].index, 4, '连续序号');
});

suite('月份过滤与文件名', () => {
  const docs = demoDocs();
  eq(filterByMonth(docs, '2026-11').length, 6, '2026-11 共 6 份');
  eq(filterByMonth(docs, '2025-08').length, 1, '2025-08 电费');
  eq(filterByMonth(docs, '').length, 11, '空过滤 11 份');
  const names = packFileNames('2026-11');
  eq(names.pdf, '报销包_2026-11.pdf', 'PDF 文件名');
  eq(names.csv, '报销汇总_2026-11.csv', 'CSV 文件名');
});
