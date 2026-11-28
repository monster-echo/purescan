import { describe, it, expect } from '@ohos/hypium';
import { formatCents, formatMoney } from '../../../main/ets/logic/Format';
import { findUSCCOrTaxId, isValidUSCC } from '../../../main/ets/logic/Validators';
import { buildCsvLine, buildExpenseCsv, csvFileName } from '../../../main/ets/logic/CsvExport';
import { ExpenseRow } from '../../../main/ets/logic/ExpenseCalc';

export default function pureScanTest() {
  describe('PureScanUnit', () => {
    it('formatsCurrency', 0, () => {
      expect(formatCents(142000)).assertEqual('1,420.00');
      expect(formatMoney(142000)).assertEqual('¥ 1,420.00');
      expect(formatCents(0)).assertEqual('0.00');
    });

    it('validatesAndFindsUSCC', 0, () => {
      expect(isValidUSCC('not-a-code')).assertFalse();
      const text = '统一社会信用代码 91350211M000100Y43';
      expect(findUSCCOrTaxId(text).length).assertEqual(18);
    });

    it('buildsCsvRows', 0, () => {
      expect(buildCsvLine(['a', 'b', 'c'])).assertEqual('a,b,c');
      expect(buildCsvLine(['a,b', 'c']).indexOf('"a,b"') >= 0).assertTrue();
      expect(csvFileName('2026-11')).assertEqual('报销汇总_2026-11.csv');
    });
  });
}

export function pureScanIntegrationTest() {
  describe('PureScanIntegration', () => {
    it('buildsExpenseCsv', 0, () => {
      const row: ExpenseRow = {
        index: 1, docId: 'doc_1', title: '高铁票', date: '2026-11-01',
        amountCents: 12000, sellerName: '铁路', invoiceNumber: 'INV-1',
        buyerTaxId: '', expenseType: '交通', reimbursed: false, duplicate: false
      };
      const csv = buildExpenseCsv([row], 12000, '2026-11');
      expect(csv.indexOf('\uFEFF') === 0).assertTrue();
      expect(csv.indexOf('序号') >= 0).assertTrue();
      expect(csv.indexOf('120.00') >= 0).assertTrue();
    });
  });
}
