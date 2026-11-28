import { suite, ok, eq, contains } from './harness';
import { classifyDocument } from '../entry/src/main/ets/logic/DocumentClassifier';
import { extractFields, inferExpenseType, parseEnglishDate } from '../entry/src/main/ets/logic/FieldExtractor';
import { DEMO_DOCS } from '../entry/src/main/ets/logic/DemoData';
import { ExtractedField } from '../entry/src/main/ets/logic/Model';

function fieldValue(fields: ExtractedField[], key: string): string {
  const found = fields.find((f) => f.key === key);
  return found ? found.value : '';
}

function fieldConfidence(fields: ExtractedField[], key: string): number {
  const found = fields.find((f) => f.key === key);
  return found ? found.confidence : -1;
}

suite('文档分类 · 内置演示件全量', () => {
  for (const seed of DEMO_DOCS) {
    eq(classifyDocument(seed.ocrText).category, seed.category, `分类 ${seed.id}`);
  }
});

suite('文档分类 · 边界样本', () => {
  eq(classifyDocument('').category, 'other', '空文本');
  eq(classifyDocument('随便一段没有特征的话').category, 'other', '无特征');
  eq(classifyDocument('增值税电子专用发票 发票号码 2611200000184920 价税合计 ¥680.00').category, 'invoice', '发票');
  eq(classifyDocument('房屋租赁合同 出租方（甲方）某某公司 承租方（乙方）某某工作室 租赁期限至 2026-12-05').category, 'contract', '合同');
  eq(classifyDocument('中华人民共和国居民身份证 公民身份号码 110105198406128813 签发机关 北京市公安局').category, 'vault', '身份证');
  eq(classifyDocument('中华人民共和国 PASSPORT 护照 Passport No. EJ8293308').category, 'vault', '护照');
  eq(classifyDocument('差旅费用明细表 序号 费用项目 金额 合计 制表人 审核').category, 'table', '表格');
  eq(classifyDocument('收据 今收到 人民币 100 元 收款单位 某某店').category, 'receipt', '收据');
  ok(classifyDocument(DEMO_DOCS[0].ocrText).confidence > 0.85, '发票置信度');
  ok(classifyDocument(DEMO_DOCS[0].ocrText).reasons.length > 0, '分类可解释');
});

suite('发票字段抽取', () => {
  const hotel = extractFields(DEMO_DOCS[0].ocrText, 'invoice');
  eq(hotel.amountCents, 68000, '住宿票价税合计');
  eq(hotel.invoiceNumber, '26112000001849200001', '发票号码');
  eq(hotel.date, '2026-11-26', '开票日期');
  eq(hotel.paperType, '增值税电子专用发票', '纸面类型');
  contains(fieldValue(hotel.fields, 'sellerName'), '全季酒店', '销方名称');
  eq(fieldValue(hotel.fields, 'buyerTaxId'), '91110105MA01882911', '购方税号');
  eq(fieldValue(hotel.fields, 'expenseType'), '住宿', '费用类型');
  eq(hotel.lowConfidenceKey, '', '有效税号无低置信字段');
  contains(hotel.title, '全季酒店', '标题含商户');

  const flight = extractFields(DEMO_DOCS[1].ocrText, 'invoice');
  eq(flight.amountCents, 142000, '机票合计');
  eq(flight.invoiceNumber, '9992489103821', '电子客票号去分隔符');
  eq(flight.date, '2026-11-24', '填开日期');
  eq(flight.paperType, '航空运输电子客票行程单', '行程单类型');
  contains(fieldValue(flight.fields, 'sellerName'), '中国国际航空', '承运人');
  contains(flight.title, '行程单', '行程单标题');

  const meal = extractFields(DEMO_DOCS[2].ocrText, 'invoice');
  eq(meal.amountCents, 24000, '餐费');
  eq(fieldValue(meal.fields, 'expenseType'), '餐饮', '餐饮类型');
  contains(fieldValue(meal.fields, 'sellerName'), '新荣记', '餐厅名称');

  const toll = extractFields(DEMO_DOCS[4].ocrText, 'invoice');
  eq(toll.amountCents, 2500, '通行费');
  eq(toll.invoiceNumber, '26112000001849200001', '重复票号可被抽到');
  eq(toll.paperType, '通行费电子发票', '通行费类型');

  const power = extractFields(DEMO_DOCS[5].ocrText, 'invoice');
  eq(power.amountCents, 18640, '电费金额');
  eq(power.date, '2025-08-12', '电费开票日期');
  eq(fieldValue(power.fields, 'sellerName'), '国网北京市电力公司', '电力公司');
});

suite('合同字段抽取', () => {
  const lease = extractFields(DEMO_DOCS[6].ocrText, 'contract');
  eq(lease.expiryDate, '2026-12-05', '租赁到期日');
  eq(lease.date, '2026-01-05', '签署日期');
  eq(lease.title, '房屋租赁合同', '合同标题');
  contains(fieldValue(lease.fields, 'partyA'), '张江高科', '甲方');
  eq(fieldValue(lease.fields, 'partyB'), '净扫数字工作室', '乙方');
  eq(lease.lowConfidenceKey, '', '合同字段均高置信');

  const consulting = extractFields(DEMO_DOCS[7].ocrText, 'contract');
  eq(consulting.expiryDate, '2027-09-11', '服务期到期日');
  eq(consulting.amountCents, 12000000, '合同总额');
  contains(consulting.title, '协议', '协议标题');
});

suite('证件字段抽取', () => {
  const idcard = extractFields(DEMO_DOCS[8].ocrText, 'vault');
  eq(fieldValue(idcard.fields, 'holder'), '陈明远', '姓名');
  eq(fieldValue(idcard.fields, 'idNumber'), '110105********8813', '身份证脱敏');
  eq(fieldValue(idcard.fields, 'authority'), '北京市公安局朝阳分局', '签发机关');
  eq(idcard.expiryDate, '2030-08-19', '有效期');
  eq(idcard.paperType, '中华人民共和国居民身份证', '证件类型');
  ok(fieldConfidence(idcard.fields, 'idNumber') > 0.9, '有效身份证号高置信');

  const passport = extractFields(DEMO_DOCS[9].ocrText, 'vault');
  eq(passport.expiryDate, '2026-12-26', '英文有效期解析');
  eq(fieldValue(passport.fields, 'holder'), 'CHEN MINGYUAN', '持照人');
  eq(fieldValue(passport.fields, 'idNumber'), 'EJ8293308', '护照号');
  eq(passport.title, '电子普通护照', '护照标题');
});

suite('表格与兜底文档', () => {
  const table = extractFields(DEMO_DOCS[10].ocrText, 'table');
  eq(table.amountCents, 252100, '明细合计');
  eq(table.title, '差旅费用明细表', '表格标题');
  eq(fieldValue(table.fields, 'docType'), '表格', '文档类型字段');

  const generic = extractFields('随便一份普通文档 2026-11-28', 'other');
  ok(generic.fields.length >= 1, '兜底至少一个字段');
  eq(generic.paperType, '文档扫描件', '兜底纸面类型');
});

suite('辅助规则', () => {
  eq(parseEnglishDate('26 DEC 2026'), '2026-12-26', '英文月份');
  eq(parseEnglishDate('12 JUN 1984'), '1984-06-12', '英文出生日期');
  eq(parseEnglishDate('bad'), '', '非法英文日期');
  eq(inferExpenseType('酒店住宿'), '住宿', '费用类型-住宿');
  eq(inferExpenseType('滴滴网约车'), '交通', '费用类型-交通');
  eq(inferExpenseType('商务餐费'), '餐饮', '费用类型-餐饮');
  eq(inferExpenseType('打印耗材'), '办公', '费用类型-办公');
  eq(inferExpenseType('电费'), '其他', '费用类型-其他');
});

suite('低置信度提示', () => {
  const broken = '增值税电子专用发票 发票号码：26112000001849200001 开票日期：2026年11月26日 ' +
    '销售方：某某酒店管理有限公司 购方税号：91110105MA0188291X 价税合计（小写）：¥680.00';
  const outcome = extractFields(broken, 'invoice');
  eq(fieldConfidence(outcome.fields, 'buyerTaxId') < 0.85, true, '校验位不对 → 低置信');
  eq(outcome.lowConfidenceKey, 'buyerTaxId', '低置信字段 key');
});
