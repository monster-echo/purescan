/**
 * 票据 / 合同 / 证件字段抽取（纯逻辑，宿主单测覆盖）。
 *
 * 管线：OCR 全文 → 文本归一化 → 分类专属规则 → 字段 + 置信度 → 标题 / 纸面类型 / 到期日。
 *
 * 几条硬约束（与《需求与设计文档》3.2 F05 对应）：
 *  1. 金额存「分」，不允许浮点进入数据层；
 *  2. 税号 15/18/20 位、身份证 18 位都做校验位检查，但校验失败只降置信度，不丢字段；
 *  3. 每个字段带 confidence，低于 0.85 由结果页标黄引导人工校对；
 *  4. 抽取必须可解释：title / paperType / expenseType 都能从原文关键词回推。
 */
import { DocCategory, EXPENSE_TYPES, ExpenseType, ExtractedField } from './Model';
import { fullWidthToHalf, normalizeDate, parseAmountToCents, todayString } from './Format';
import { findIdCardNumber, findUSCCOrTaxId, isValidIdCard18, isValidUSCC } from './Validators';
import { fallbackTitle } from './DocumentClassifier';

/** Natural Language Kit 的实体抽取结果，作为规则之外的兜底提示。 */
export interface NlpHints {
  /** ID_NO 实体：身份证号 / 护照号。 */
  idNumbers: string[];
  /** DATETIME 实体归一化后的日期串。 */
  dates: string[];
  /** NAME 实体。 */
  names: string[];
  /** LOCATION 实体。 */
  locations: string[];
}

export interface ExtractOutcome {
  title: string;
  paperType: string;
  sealText: string;
  /** 业务日期（开票 / 签署 / 到期 / 导入日），YYYY-MM-DD。 */
  date: string;
  amountCents: number;
  /** 到期日，'' 表示无。 */
  expiryDate: string;
  fields: ExtractedField[];
  /** 第一个低置信度字段 key；'' 表示全部可信。 */
  lowConfidenceKey: string;
  /** 发票号码（用于报销包查重），无则 ''。 */
  invoiceNumber: string;
}

const LOW_CONFIDENCE = 0.85;

const EN_MONTHS: Record<string, number> = {
  JAN: 1, FEB: 2, MAR: 3, APR: 4, MAY: 5, JUN: 6,
  JUL: 7, AUG: 8, SEP: 9, OCT: 10, NOV: 11, DEC: 12
};

function makeField(key: string, label: string, value: string, confidence: number): ExtractedField {
  return { key, label, value, confidence, edited: false };
}

function normalizeText(raw: string): string {
  const half = fullWidthToHalf(raw || '');
  return half.replace(/\r/g, '').replace(/[ \t]+/g, ' ').replace(/\n{2,}/g, '\n').trim();
}

function cleanValue(raw: string): string {
  let value = raw.replace(/^[：:\s]+/, '').replace(/[\s,，;；。]+$/, '').trim();
  // 同一行里紧跟的「下一个标签」不能算进本字段值：
  // OCR 常把「姓名 陈明远 性别 男」压成一行，这里按已知标签截断。
  const cutLabels = /(性别|民族|出生|住址|签发机关|有效期限|公民身份号码|签发日期|准驾车型|档案编号|姓名|费用类型|价税合计|开票日期|发票号码|销售方|购买方|销方税号|统一社会信用代码|金额|税率|Passport No\.|Passport|Sex|Date of [A-Za-z]+|Date|Authority|Nationality|Type|Country|Name)/;
  let cutAt = -1;
  for (let i = 1; i < value.length; i++) {
    if (value.charAt(i - 1) !== ' ' && value.charAt(i - 1) !== '\u3000') continue;
    const rest = value.slice(i);
    const m = rest.match(cutLabels);
    if (m && m.index === 0) {
      cutAt = i;
      break;
    }
  }
  if (cutAt > 0) value = value.slice(0, cutAt).trim();
  // 航班承运人后面常跟两位航司代码（CA / MU），不是名称的一部分
  value = value.replace(/\s+[A-Z]{2}$/, '');
  return value.trim();
}

/** 取「标签 + 值」的同一行值（标签后到行尾或分号）。 */
function valueAfterLabel(text: string, labels: string[]): string {
  for (const label of labels) {
    const escaped = label.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    const re = new RegExp(escaped + '\\s*[：:]?\\s*([^\\n，,；;]{1,60})');
    const m = text.match(re);
    if (m) {
      const value = cleanValue(m[1]);
      if (value.length >= 1 && value.length <= 40) return value;
    }
  }
  return '';
}

/** 从英文月份格式解析日期：`26 DEC 2026` / `12 JUN 1984`。 */
export function parseEnglishDate(raw: string): string {
  const m = raw.toUpperCase().match(/(\d{1,2})\s*([A-Z]{3})[A-Z]*\s*(\d{4})/);
  if (!m) return '';
  const day = Number(m[1]);
  const month = EN_MONTHS[m[2]];
  const year = Number(m[3]);
  if (!month || day < 1 || day > 31) return '';
  return `${year}-${month.toString().padStart(2, '0')}-${day.toString().padStart(2, '0')}`;
}

/** 文本里所有 `YYYY-MM-DD` 形态的日期，按出现顺序返回。 */
function allDates(text: string): string[] {
  const out: string[] = [];
  const re = /(20\d{2})\s*[年\-/.]\s*(\d{1,2})\s*[月\-/.]\s*(\d{1,2})/g;
  let m = re.exec(text);
  while (m) {
    const date = normalizeDate(`${m[1]}-${m[2]}-${m[3]}`);
    if (date) out.push(date);
    m = re.exec(text);
  }
  // 英文日期（护照资料页）
  if (out.length === 0) {
    const en = text.match(/\d{1,2}\s*[A-Za-z]{3}\s*\d{4}/g);
    if (en) {
      for (const item of en) {
        const date = parseEnglishDate(item);
        if (date) out.push(date);
      }
    }
  }
  return out;
}

/** 销方名称的常见写法。 */
function extractSeller(text: string): string {
  const direct = valueAfterLabel(text, ['销售方名称', '销方名称', '销售方', '销方', '收款单位', '承运人']);
  if (direct) return direct;
  const airline = valueAfterLabel(text, ['航空公司']);
  if (airline) return airline;
  // 「销售方：xxx」不一定与标签同行，做一次跨行兜底
  const m = text.match(/(?:销售方|销方|收款单位)\s*[：:]?\s*\n?\s*([^\n，,；;]{2,30})/);
  if (m) return cleanValue(m[1]);
  return '';
}

/** 购方税号：优先取标签后的 18 位，其次全文搜。 */
function extractBuyerTaxId(text: string): string {
  const afterLabel = valueAfterLabel(text, ['购方税号', '购买方税号', '购方纳税人识别号', '纳税人识别号', '统一社会信用代码']);
  const candidate = afterLabel.replace(/\s/g, '');
  if (/^[0-9A-HJ-NPQRTUWXY]{15,20}$/.test(candidate)) return candidate;
  return findUSCCOrTaxId(text.replace(/\s/g, ''));
}

/** 发票号码：标签优先，其次全文找 20 位。 */
function extractInvoiceNumber(text: string): string {
  const labeled = text.match(/(?:发票号码|发票号|票据号码|电子客票号)\s*[：:]?\s*([\d\-\s]{8,26})/);
  if (labeled) {
    const digits = labeled[1].replace(/\D/g, '');
    if (digits.length >= 8) return digits;
  }
  const digits = text.replace(/[\s-]/g, '').match(/(?<!\d)(\d{20})(?!\d)/);
  if (digits) return digits[1];
  return '';
}

/** 发票代码（老版电票）。 */
function extractInvoiceCode(text: string): string {
  const m = text.match(/发票代码\s*[：:]?\s*(\d{10,12})/);
  return m ? m[1] : '';
}

/** 价税合计金额：按「小写 → 价税合计 → 合计 → 全文最大金额」优先级。 */
function extractInvoiceAmountCents(text: string): number {
  const patterns = [
    /价税合计\s*[（(]?小写[)）]?\s*[：:]?\s*[¥￥]?\s*([\d,]+(?:\.\d{1,2})?)/,
    /价税合计\s*[：:]?\s*[¥￥]?\s*([\d,]+(?:\.\d{1,2})?)/,
    /(?:合计|总计|票价合计)\s*[：:]?\s*[¥￥]?\s*([\d,]+(?:\.\d{1,2})?)/,
    /小写\s*[：:]?\s*[¥￥]?\s*([\d,]+(?:\.\d{1,2})?)/
  ];
  for (const re of patterns) {
    const m = text.match(re);
    if (m) {
      const cents = parseAmountToCents(m[1]);
      if (cents > 0) return cents;
    }
  }
  // 兜底：全文所有 ¥ 金额里取最大值（票面通常是合计金额最大）
  const all = text.match(/[¥￥]\s*([\d,]+(?:\.\d{1,2})?)/g);
  if (all) {
    let best = 0;
    for (const item of all) {
      const cents = parseAmountToCents(item);
      if (cents > best) best = cents;
    }
    if (best > 0) return best;
  }
  return 0;
}

/** 发票纸面类型。 */
function detectInvoicePaperType(text: string): string {
  if (text.indexOf('航空运输电子客票行程单') >= 0 || (text.indexOf('行程单') >= 0 && text.indexOf('客票') >= 0)) {
    return '航空运输电子客票行程单';
  }
  if (text.indexOf('铁路电子客票') >= 0 || text.indexOf('火车票') >= 0) return '铁路电子客票';
  if (text.indexOf('通行费') >= 0) return '通行费电子发票';
  if (text.indexOf('增值税电子专用发票') >= 0 || text.indexOf('增值税专用发票') >= 0) return '增值税电子专用发票';
  if (text.indexOf('增值税电子普通发票') >= 0) return '增值税电子普通发票';
  if (text.indexOf('电子发票') >= 0) return '电子发票（普通发票）';
  if (text.indexOf('机动车销售统一发票') >= 0) return '机动车销售统一发票';
  return '发票';
}

function detectSealText(paperType: string, text: string): string {
  if (text.indexOf('客票专用章') >= 0) return '客票专用章';
  if (text.indexOf('通行费专用章') >= 0) return '通行费专用章';
  if (text.indexOf('财务专用章') >= 0) return '财务专用章';
  if (paperType.indexOf('发票') >= 0) return '发票专用章';
  return '已签章';
}

/** 费用类型（餐饮 / 交通 / 住宿 / 办公 / 其他）。 */
export function inferExpenseType(text: string): ExpenseType {
  if (/住宿|酒店|客房|房费|宾馆|民宿/.test(text)) return '住宿';
  if (/餐饮|餐费|食品|饭店|餐厅|咖啡/.test(text)) return '餐饮';
  if (/交通|客票|行程单|航班|机票|车费|打车|网约车|滴滴|出租|通行费|高速|加油|停车|火车|铁路/.test(text)) return '交通';
  if (/办公|打印|耗材|文具|会议|快递|物流|通讯/.test(text)) return '办公';
  return '其他';
}

/** 公司名去除法律后缀，生成 14 字以内的标题词。 */
function shortOrgName(name: string): string {
  const cleaned = name
    .replace(/^(中国)?(北京|上海|深圳|广州|杭州|成都|南京|武汉|西安|苏州|天津|重庆)/, '')
    .replace(/(股份)?有限(责任)?公司$/, '')
    .replace(/(集团|控股|分公司|支公司|管理|科技|技术|服务|公司)$/, '')
    .trim();
  const result = cleaned.length > 0 ? cleaned : name;
  return result.length > 14 ? result.slice(0, 14) : result;
}

/** 合同第一条有效标题行。 */
function extractContractTitle(text: string): string {
  const lines = text.split('\n').map((line) => line.trim()).filter((line) => line.length > 0);
  for (const line of lines.slice(0, 6)) {
    // 标题中英混排（「…协议 DESIGN CONSULTING AGREEMENT」）时取空格前的中文段
    const segments = line.split(/\s+/);
    for (const segment of segments) {
      if (segment.length >= 4 && segment.length <= 30 && /合同|协议|契约|意向书/.test(segment)) {
        return segment;
      }
    }
  }
  return '';
}

function extractContractParties(text: string): { partyA: string; partyB: string } {
  const partyA = valueAfterLabel(text, ['出租方（甲方）', '出租方(甲方)', '委托方（甲方）', '委托方(甲方)', '甲方']);
  const partyB = valueAfterLabel(text, ['承租方（乙方）', '承租方(乙方)', '顾问方（乙方）', '顾问方(乙方)', '乙方']);
  return { partyA, partyB };
}

/** 合同/证件的到期日：优先「至 … 止」句式，其次「到期 / 截止 / 有效期至」。 */
function extractExpiryDate(text: string): string {
  const sentences = text.split(/[。\n]/);
  for (const sentence of sentences) {
    if (!/(到期|截止|有效期|期限|服务期|租赁期|至\s*20)/.test(sentence)) continue;
    const dates = allDates(sentence);
    if (dates.length > 0) {
      return dates[dates.length - 1];
    }
  }
  const labeled = valueAfterLabel(text, ['到期日期', '到期日', '有效期至', '截止日期']);
  const normalized = normalizeDate(labeled);
  if (normalized) return normalized;
  return '';
}

function buildInvoice(text: string, hints?: NlpHints): ExtractOutcome {
  const fields: ExtractedField[] = [];
  const invoiceNumber = extractInvoiceNumber(text);
  const invoiceCode = extractInvoiceCode(text);
  const issueDate = normalizeDate(valueAfterLabel(text, ['开票日期', '填开日期'])) || (hints && hints.dates.length > 0 ? hints.dates[0] : allDates(text)[0] || '');
  const amountCents = extractInvoiceAmountCents(text);
  const sellerName = extractSeller(text);
  const buyerTaxId = extractBuyerTaxId(text);
  const paperType = detectInvoicePaperType(text);
  const expenseType = inferExpenseType(text);

  if (invoiceNumber) {
    fields.push(makeField('invoiceNumber', '发票号码', invoiceNumber, 0.96));
  }
  if (invoiceCode) {
    fields.push(makeField('invoiceCode', '发票代码', invoiceCode, 0.94));
  }
  if (amountCents > 0) {
    fields.push(makeField('totalAmount', '价税合计', `¥ ${(amountCents / 100).toFixed(2)}`, 0.95));
  }
  if (issueDate) {
    fields.push(makeField('issueDate', '开票日期', issueDate, 0.95));
  }
  if (sellerName) {
    fields.push(makeField('sellerName', '销方名称', sellerName, 0.9));
  }
  if (buyerTaxId) {
    const confidence = isValidUSCC(buyerTaxId) ? 0.93 : 0.8;
    fields.push(makeField('buyerTaxId', '购方税号', buyerTaxId, confidence));
  }
  fields.push(makeField('expenseType', '费用类型', expenseType, 0.88));

  let title = '';
  const shortSeller = sellerName ? shortOrgName(sellerName) : '';
  if (paperType === '航空运输电子客票行程单') {
    title = shortSeller ? `${shortSeller}电子客票行程单` : '电子客票行程单';
  } else if (paperType === '通行费电子发票') {
    title = shortSeller ? `${shortSeller}通行费发票` : '通行费电子发票';
  } else if (paperType === '铁路电子客票') {
    title = '铁路电子客票';
  } else if (expenseType === '其他') {
    title = shortSeller ? `${shortSeller}发票` : '发票扫描件';
  } else {
    const kind = paperType.indexOf('专用发票') >= 0 ? '专票' : '发票';
    const dupWord = shortSeller && (shortSeller.endsWith(expenseType) || shortSeller.indexOf(expenseType) >= 0);
    title = shortSeller ? `${shortSeller}${dupWord ? '' : expenseType}${kind}` : `${expenseType}发票`;
  }
  if (title.length > 28) title = title.slice(0, 28);

  return {
    title,
    paperType,
    sealText: detectSealText(paperType, text),
    date: issueDate || todayString(),
    amountCents,
    expiryDate: '',
    fields,
    lowConfidenceKey: firstLowConfidence(fields),
    invoiceNumber
  };
}

function buildContract(text: string, hints?: NlpHints): ExtractOutcome {
  const fields: ExtractedField[] = [];
  const title = extractContractTitle(text);
  const parties = extractContractParties(text);
  const signDate = normalizeDate(valueAfterLabel(text, ['签署日期', '签订日期', '签约日期']))
    || (hints && hints.dates.length > 0 ? hints.dates[0] : allDates(text)[0] || '');
  const expiryDate = extractExpiryDate(text);

  if (parties.partyA) fields.push(makeField('partyA', '甲方', parties.partyA, 0.92));
  if (parties.partyB) fields.push(makeField('partyB', '乙方', parties.partyB, 0.92));
  if (signDate) fields.push(makeField('signDate', '签署日期', signDate, 0.94));
  if (expiryDate) fields.push(makeField('expiryDate', '到期日期', expiryDate, 0.9));

  const fallback = title || (parties.partyA ? `${shortOrgName(parties.partyA)}合同` : '合同扫描件');
  return {
    title: fallback.length > 30 ? fallback.slice(0, 30) : fallback,
    paperType: title || '合同扫描件',
    sealText: '合同专用章',
    date: signDate || expiryDate || todayString(),
    amountCents: extractContractAmountCents(text),
    expiryDate,
    fields,
    lowConfidenceKey: firstLowConfidence(fields),
    invoiceNumber: ''
  };
}

/** 合同金额（可选字段，用于合同详情展示，不参与报销）。 */
function extractContractAmountCents(text: string): number {
  const m = text.match(/(?:合同总额|合同金额|总价|总金额)[^\d¥￥]{0,24}[¥￥]?\s*([\d,]+(?:\.\d{2})?)/);
  if (m) return parseAmountToCents(m[1]);
  const upper = text.match(/[¥￥]\s*([\d,]+(?:\.\d{2})?)/);
  return upper ? parseAmountToCents(upper[1]) : 0;
}

function isPassport(text: string): boolean {
  return /PASSPORT|护照|P<CHN|持照人/i.test(text);
}

function isIdCard(text: string): boolean {
  return /居民身份证|公民身份号码/.test(text);
}

function buildVault(text: string, hints?: NlpHints): ExtractOutcome {
  const fields: ExtractedField[] = [];
  if (isPassport(text) && !isIdCard(text)) {
    const holder = valueAfterLabel(text, ['Name', '姓名', '持照人'])
      || (hints && hints.names.length > 0 ? hints.names[0] : '');
    const passportNoLabeled = valueAfterLabel(text, ['Passport No.', 'Passport No', '护照号码', '护照号']);
    const passportMatch = (passportNoLabeled || text).match(/[A-Z]{1,2}\d{7,8}/);
    const passportNo = passportMatch ? passportMatch[0] : '';
    const expiryLabeled = valueAfterLabel(text, ['Date of expiry', '有效期至']);
    const expiryDate = normalizeDate(expiryLabeled) || parseEnglishDate(expiryLabeled)
      || lastOf(allDates(text).filter((d) => /^\d{4}/.test(d)));
    const authority = valueAfterLabel(text, ['Authority', '签发机关', '签发地']);

    if (holder) fields.push(makeField('holder', '持照人', holder, 0.9));
    if (passportNo) fields.push(makeField('idNumber', '护照号码', passportNo, 0.9));
    if (authority) fields.push(makeField('authority', '签发地', authority, 0.85));
    if (expiryDate) fields.push(makeField('expiryDate', '有效期至', expiryDate, 0.92));

    return {
      title: '电子普通护照',
      paperType: '中华人民共和国电子普通护照',
      sealText: 'AES-256',
      date: expiryDate || todayString(),
      amountCents: 0,
      expiryDate,
      fields,
      lowConfidenceKey: firstLowConfidence(fields),
      invoiceNumber: ''
    };
  }

  const holder = valueAfterLabel(text, ['姓名', '持照人', '姓 名'])
    || (hints && hints.names.length > 0 ? hints.names[0] : '');
  const idNumber = findIdCardNumber(text.replace(/\s/g, ''))
    || (hints && hints.idNumbers.length > 0 ? hints.idNumbers[0].replace(/\s/g, '') : '');
  const authority = valueAfterLabel(text, ['签发机关']);
  const expiryLabeled = valueAfterLabel(text, ['有效期限', '有效期至']);
  const expiryDates = allDates(expiryLabeled);
  const expiryDate = expiryDates.length > 0 ? expiryDates[expiryDates.length - 1] : '';

  if (holder) fields.push(makeField('holder', '姓名', holder, 0.92));
  if (idNumber) {
    fields.push(makeField('idNumber', '公民身份号码', maskIdNumber(idNumber), isValidIdCard18(idNumber) ? 0.94 : 0.8));
  }
  if (authority) fields.push(makeField('authority', '签发机关', authority, 0.88));
  if (expiryDate) fields.push(makeField('expiryDate', '有效期限', expiryDate, 0.9));

  let title = '证件扫描件';
  let paperType = '加密证件归档件';
  if (isIdCard(text)) {
    title = '居民身份证 · 正反合页';
    paperType = '中华人民共和国居民身份证';
  } else if (/驾驶证/.test(text)) {
    title = '机动车驾驶证 · 正副页';
    paperType = '中华人民共和国机动车驾驶证';
  } else if (/行驶证/.test(text)) {
    title = '机动车行驶证';
    paperType = '中华人民共和国机动车行驶证';
  } else if (/社会保障卡|社保卡/.test(text)) {
    title = '社会保障卡';
    paperType = '中华人民共和国社会保障卡';
  }

  return {
    title,
    paperType,
    sealText: '加密保险箱',
    date: expiryDate || todayString(),
    amountCents: 0,
    expiryDate,
    fields,
    lowConfidenceKey: firstLowConfidence(fields),
    invoiceNumber: ''
  };
}

function maskIdNumber(id: string): string {
  if (id.length < 8) return id;
  return `${id.slice(0, 6)}${'*'.repeat(Math.max(0, id.length - 10))}${id.slice(-4)}`;
}

function lastOf(values: string[]): string {
  return values.length > 0 ? values[values.length - 1] : '';
}

function buildGeneric(text: string, category: DocCategory, hints?: NlpHints): ExtractOutcome {
  const fields: ExtractedField[] = [];
  const dates = allDates(text);
  const date = dates.length > 0 ? dates[0] : (hints && hints.dates.length > 0 ? hints.dates[0] : todayString());
  const amountMatch = text.match(/(?:金额|合计|总计|小计)\s*[：:]?\s*[¥￥]?\s*([\d,]+(?:\.\d{2})?)/);
  const amountCents = amountMatch ? parseAmountToCents(amountMatch[1]) : 0;

  fields.push(makeField('docType', '文档类型', category === 'table' ? '表格' : (category === 'receipt' ? '收据' : '普通文档'), 0.8));
  if (date) fields.push(makeField('date', '日期', date, 0.85));
  if (amountCents > 0) fields.push(makeField('totalAmount', '合计金额', `¥ ${(amountCents / 100).toFixed(2)}`, 0.86));

  const firstLine = text.split('\n').map((l) => l.trim()).find((l) => l.length >= 2) || '';
  const title = firstLine.length > 0 && firstLine.length <= 26 ? firstLine : fallbackTitle(category, date);
  return {
    title,
    paperType: category === 'table' ? '表格扫描件' : (category === 'receipt' ? '收据 / 小票' : '文档扫描件'),
    sealText: '端侧校正无水印',
    date,
    amountCents,
    expiryDate: '',
    fields,
    lowConfidenceKey: firstLowConfidence(fields),
    invoiceNumber: ''
  };
}

function firstLowConfidence(fields: ExtractedField[]): string {
  for (const field of fields) {
    if (field.confidence < LOW_CONFIDENCE) return field.key;
  }
  return '';
}

/**
 * 主入口：按分类抽取字段。
 * @param rawOcr Core Vision Kit 返回的 OCR 全文
 * @param category 分类结果
 * @param hints Natural Language Kit 的实体兜底（可选）
 */
export function extractFields(rawOcr: string, category: DocCategory, hints?: NlpHints): ExtractOutcome {
  const text = normalizeText(rawOcr);
  if (category === 'invoice') return buildInvoice(text, hints);
  if (category === 'contract') return buildContract(text, hints);
  if (category === 'vault') return buildVault(text, hints);
  return buildGeneric(text, category, hints);
}

/** 从任意文本里抽费用类型（分类后可用于筛选）。 */
export function expenseTypeOf(text: string): ExpenseType {
  return inferExpenseType(normalizeText(text));
}

/** 供 UI 下拉框使用的费用分类全集。 */
export const ALL_EXPENSE_TYPES = EXPENSE_TYPES;
