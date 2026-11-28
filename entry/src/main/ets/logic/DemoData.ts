/**
 * 演示数据种子（纯逻辑数据，宿主单测与应用首次启动共用）。
 *
 * - `imageFile` 指向 rawfile/demo/ 下的内置扫描件（scripts/gen-demo-papers.py 生成）；
 * - `fields` 是「已经过端侧 OCR + 抽取」的结构化结果，模拟真实扫描完成后的状态；
 * - `ocrText` 与扫描件上的文字一致，用于本地检索、以及单测里反向验证分类器/抽取器；
 * - 金额单位为分；日期统一 YYYY-MM-DD。
 *
 * 首次启动写入演示数据，用户「抹除全部数据」后可在空状态一键恢复。
 */
import { ArchiveDoc, DocCategory, DocSource, ExtractedField, cloneField } from './Model';

export interface DemoDocSeed {
  id: string;
  /** rawfile 下的文件名（不含目录）。 */
  imageFile: string;
  category: DocCategory;
  title: string;
  date: string;
  amountCents: number;
  expiryDate: string;
  paperType: string;
  sealText: string;
  tags: string[];
  ocrText: string;
  fields: ExtractedField[];
  inVault: boolean;
  checked: boolean;
  duplicate: boolean;
  lowConfidenceKey: string;
  source: DocSource;
}

function f(key: string, label: string, value: string, confidence: number = 0.95): ExtractedField {
  return { key, label, value, confidence, edited: false };
}

const HOTEL_OCR =
  '增值税电子专用发票\n' +
  '发票号码：26112000001849200001 开票日期：2026年11月26日\n' +
  '购买方名称：净扫数字科技（北京）有限公司 统一社会信用代码：91110105MA01882911\n' +
  '销售方名称：北京全季酒店管理有限公司 销方税号：91110108MA01776624\n' +
  '项目名称：*住宿服务*房费 数量 1 单价 641.51 金额 641.51 税率 6%\n' +
  '价税合计（小写）：¥680.00 价税合计（大写）：陆佰捌拾元整\n' +
  '备注：住宿日期 2026-11-25 至 2026-11-26 单间含早';

const FLIGHT_OCR =
  '航空运输电子客票行程单 ITINERARY / RECEIPT\n' +
  '填开日期 2026-11-24 电子客票号 999-2489103821\n' +
  '旅客姓名 陈明远 CHEN MINGYUAN 身份证件号 110105198406******\n' +
  '承运人 中国国际航空股份有限公司 CA\n' +
  '航程 北京首都 T3 PEK 至 上海虹桥 T2 SHA\n' +
  '航班号 CA1501 经济舱 Y 出行日期 2026-11-24\n' +
  '票价 CNY 1310.00 民航发展基金 CNY 50.00 燃油附加费 CNY 60.00\n' +
  '合计 ¥1,420.00';

const MEAL_OCR =
  '电子发票（普通发票）\n' +
  '发票号码：26312000009931040002 开票日期：2026年11月25日\n' +
  '购买方 净扫数字科技（北京）有限公司 统一社会信用代码 91110105MA01882911\n' +
  '销售方 上海新荣记餐饮管理有限公司\n' +
  '项目名称 *餐饮服务*餐费 数量 1 金额 240.00 税率 6%\n' +
  '价税合计（小写） ¥240.00 价税合计（大写）贰佰肆拾元整';

const TAXI_OCR =
  '电子发票（普通发票）\n' +
  '发票号码：26119000004120880003 开票日期：2026年11月27日\n' +
  '购买方 净扫数字科技（北京）有限公司 统一社会信用代码 91110105MA01882911\n' +
  '销售方 滴滴出行科技有限公司\n' +
  '项目名称 *运输服务*客运服务费 数量 1 金额 120.00 税率 3%\n' +
  '价税合计（小写） ¥120.00 行程 3 笔合并开票';

const TOLL_OCR =
  '通行费电子发票\n' +
  '发票号码：26112000001849200001 开票日期：2026-11-27\n' +
  '购买方 净扫数字科技（北京）有限公司 销售方 北京首都高速公路发展有限公司\n' +
  '通行区间 首都机场高速 天竺收费站 至 五元桥 通行时间 2026-11-27 19:42\n' +
  '价税合计（小写） ¥25.00\n' +
  '备注：该发票号码与已归档的住宿发票重复，报销包生成时会自动排除。';

const POWER_OCR =
  '电子发票（普通发票）\n' +
  '发票号码：25112000003366120004 开票日期：2025年08月12日\n' +
  '购买方 净扫数字科技（北京）有限公司 统一社会信用代码 91110105MA01882911\n' +
  '销售方 国网北京市电力公司\n' +
  '项目名称 *供电*电费 数量 1 金额 175.85 税率 13%\n' +
  '价税合计（小写） ¥186.40\n' +
  '备注：北京市朝阳区建国门外大街甲4号 2025年7月电费';

const LEASE_OCR =
  '房屋租赁合同\n' +
  '（2026年度 张江科学城 B座 902室）\n' +
  '出租方（甲方）：上海张江高科园区置业有限公司\n' +
  '承租方（乙方）：净扫数字工作室\n' +
  '签署日期：2026 年 01 月 05 日\n' +
  '第一条 租赁标的 甲方将坐落于上海市浦东新区张江科学城 B 座 902 室的房屋出租给乙方办公使用\n' +
  '第二条 租赁期限 租赁期限自 2026 年 01 月 06 日起至 2026 年 12 月 05 日止，共计 11 个月\n' +
  '期满前 30 日，乙方享有同等条件优先续租权\n' +
  '第三条 租金及支付 月租金人民币 18,600 元（含税）\n' +
  '第四条 违约与争议解决 争议提交上海仲裁委员会解决\n' +
  '合同编号 ZJGK-2026-0105-B902 合同专用章';

const CONSULTING_OCR =
  '年度设计顾问技术服务协议 DESIGN CONSULTING AGREEMENT\n' +
  '委托方（甲方）：杭州云栖智能科技有限公司\n' +
  '顾问方（乙方）：林立设计事务所\n' +
  '签署日期：2026 年 09 月 12 日\n' +
  '一、服务内容 乙方为甲方提供品牌视觉体系与产品界面顾问与交付服务\n' +
  '二、服务期限 自 2026 年 09 月 12 日起至 2027 年 09 月 11 日止，服务期为 12 个月\n' +
  '三、合同金额与结算 合同总额人民币壹拾贰万元整（¥120,000.00）分两期结算\n' +
  '四、知识产权 交付成果著作权归甲方所有 合同专用章';

const IDCARD_OCR =
  '中华人民共和国居民身份证\n' +
  '姓名 陈明远 性别 男 民族 汉\n' +
  '出生 1984 年 06 月 12 日\n' +
  '住址 北京市朝阳区建国门外大街甲 4 号\n' +
  '公民身份号码 110105198406128813\n' +
  '签发机关 北京市公安局朝阳分局\n' +
  '有效期限 2010.08.19 — 2030.08.19\n' +
  '证件扫描件已由 HUKS 硬件密钥 AES-256-GCM 加密后存入保险箱 仅供本人办理业务使用 禁止外传';

const PASSPORT_OCR =
  '中华人民共和国 PASSPORT 护照 P CHN\n' +
  'Name CHEN MINGYUAN\n' +
  'Passport No. EJ8293308\n' +
  'Sex M Date of birth 12 JUN 1984\n' +
  'Date of issue 27 DEC 2016 Date of expiry 26 DEC 2026\n' +
  'Authority BEIJING\n' +
  'P<CHNCHEN<<MINGYUAN<<<<<<<<<<<<<<<<<<<<<<<<<<\n' +
  '本页为电子普通护照资料页扫描件 剩余有效期 28 天';

const TABLE_OCR =
  '差旅费用明细表\n' +
  '2026 年 11 月 北京 上海\n' +
  '序号 费用项目 发生日期 金额(元) 发票张数 备注\n' +
  '1 交通 飞机 2026-11-24 1420.00 1 CA1501 经济舱\n' +
  '2 住宿 酒店 2026-11-26 680.00 1 2 晚含早\n' +
  '3 餐饮 商务 2026-11-25 240.00 1 客户招待\n' +
  '4 交通 市内 2026-11-27 120.00 1 网约车\n' +
  '5 交通 高速 2026-11-27 25.00 1 重复票号 待核\n' +
  '6 办公 打印 2026-11-25 36.00 1 会议材料\n' +
  '合计 2521.00 6\n' +
  '制表 陈明远 审核 王姐 日期 2026-11-28';

export const DEMO_DOCS: DemoDocSeed[] = [
  {
    id: 'demo-hotel',
    imageFile: 'demo_invoice_hotel.jpg',
    category: 'invoice',
    title: '北京全季酒店住宿专票',
    date: '2026-11-26',
    amountCents: 68000,
    expiryDate: '',
    paperType: '增值税电子专用发票',
    sealText: '发票专用章',
    tags: ['差旅', '北京', '住宿'],
    ocrText: HOTEL_OCR,
    // 故意保留一个低置信字段：演示结果页/列表的「琥珀点待核对」状态
    fields: [
      f('totalAmount', '价税合计', '¥ 680.00'),
      f('issueDate', '开票日期', '2026-11-26'),
      f('sellerName', '销方名称', '北京全季酒店管理有限公司'),
      f('buyerTaxId', '购方税号', '91110105MA01882911', 0.8),
      f('invoiceNumber', '发票号码', '26112000001849200001'),
      f('expenseType', '费用类型', '住宿', 0.9)
    ],
    inVault: false,
    checked: true,
    duplicate: false,
    lowConfidenceKey: 'buyerTaxId',
    source: 'demo'
  },
  {
    id: 'demo-flight',
    imageFile: 'demo_invoice_flight.jpg',
    category: 'invoice',
    title: '国航京沪电子客票行程单',
    date: '2026-11-24',
    amountCents: 142000,
    expiryDate: '',
    paperType: '航空运输电子客票行程单',
    sealText: '客票专用章',
    tags: ['差旅', '交通', '北京', '上海'],
    ocrText: FLIGHT_OCR,
    fields: [
      f('totalAmount', '票价合计', '¥ 1,420.00'),
      f('issueDate', '填开日期', '2026-11-24'),
      f('sellerName', '承运航司', '中国国际航空股份有限公司'),
      f('buyerTaxId', '购方税号', '91110105MA01882911'),
      f('invoiceNumber', '电子客票号', '9992489103821'),
      f('expenseType', '费用类型', '交通', 0.9)
    ],
    inVault: false,
    checked: true,
    duplicate: false,
    lowConfidenceKey: '',
    source: 'demo'
  },
  {
    id: 'demo-meal',
    imageFile: 'demo_invoice_meal.jpg',
    category: 'invoice',
    title: '虹桥商务餐饮数电普票',
    date: '2026-11-25',
    amountCents: 24000,
    expiryDate: '',
    paperType: '电子发票（普通发票）',
    sealText: '发票专用章',
    tags: ['餐饮', '上海'],
    ocrText: MEAL_OCR,
    fields: [
      f('totalAmount', '价税合计', '¥ 240.00'),
      f('issueDate', '开票日期', '2026-11-25'),
      f('sellerName', '销方名称', '上海新荣记餐饮管理有限公司'),
      f('buyerTaxId', '购方税号', '91110105MA01882911'),
      f('invoiceNumber', '发票号码', '26312000009931040002'),
      f('expenseType', '费用类型', '餐饮', 0.9)
    ],
    inVault: false,
    checked: true,
    duplicate: false,
    lowConfidenceKey: '',
    source: 'demo'
  },
  {
    id: 'demo-taxi',
    imageFile: 'demo_invoice_taxi.jpg',
    category: 'invoice',
    title: '滴滴出行电子客票发票',
    date: '2026-11-27',
    amountCents: 12000,
    expiryDate: '',
    paperType: '电子发票（普通发票）',
    sealText: '发票专用章',
    tags: ['交通', '上海'],
    ocrText: TAXI_OCR,
    fields: [
      f('totalAmount', '价税合计', '¥ 120.00'),
      f('issueDate', '开票日期', '2026-11-27'),
      f('sellerName', '销方名称', '滴滴出行科技有限公司'),
      f('buyerTaxId', '购方税号', '91110105MA01882911'),
      f('invoiceNumber', '发票号码', '26119000004120880003'),
      f('expenseType', '费用类型', '交通', 0.9)
    ],
    inVault: false,
    checked: true,
    duplicate: false,
    lowConfidenceKey: '',
    source: 'demo'
  },
  {
    id: 'demo-toll',
    imageFile: 'demo_invoice_toll.jpg',
    category: 'invoice',
    title: '首都机场高速通行电子票',
    date: '2026-11-27',
    amountCents: 2500,
    expiryDate: '',
    paperType: '通行费电子发票',
    sealText: '通行费专用章',
    tags: ['交通', '北京', '重复票号'],
    ocrText: TOLL_OCR,
    fields: [
      f('totalAmount', '价税合计', '¥ 25.00'),
      f('issueDate', '开票日期', '2026-11-27'),
      f('sellerName', '销方名称', '北京首都高速公路发展有限公司'),
      f('buyerTaxId', '购方税号', '91110105MA01882911'),
      f('invoiceNumber', '发票号码', '26112000001849200001'),
      f('expenseType', '费用类型', '交通', 0.9)
    ],
    inVault: false,
    checked: false,
    duplicate: true,
    lowConfidenceKey: '',
    source: 'demo'
  },
  {
    id: 'demo-power',
    imageFile: 'demo_invoice_power.jpg',
    category: 'invoice',
    title: '国网北京电力 2025 年 7 月电费',
    date: '2025-08-12',
    amountCents: 18640,
    expiryDate: '',
    paperType: '电子发票（普通发票）',
    sealText: '发票专用章',
    tags: ['生活', '电费', '北京'],
    ocrText: POWER_OCR,
    fields: [
      f('totalAmount', '价税合计', '¥ 186.40'),
      f('issueDate', '开票日期', '2025-08-12'),
      f('sellerName', '销方名称', '国网北京市电力公司'),
      f('buyerTaxId', '购方税号', '91110105MA01882911'),
      f('invoiceNumber', '发票号码', '25112000003366120004'),
      f('expenseType', '费用类型', '其他', 0.85)
    ],
    inVault: false,
    checked: false,
    duplicate: false,
    lowConfidenceKey: '',
    source: 'demo'
  },
  {
    id: 'demo-lease',
    imageFile: 'demo_contract_lease.jpg',
    category: 'contract',
    title: '办公场地租赁合同（2026）',
    date: '2026-01-05',
    amountCents: 0,
    expiryDate: '2026-12-05',
    paperType: '房屋租赁合同',
    sealText: '合同专用章',
    tags: ['合同', '租赁', '上海'],
    ocrText: LEASE_OCR,
    fields: [
      f('partyA', '出租方', '上海张江高科园区置业有限公司'),
      f('partyB', '承租方', '净扫数字工作室'),
      f('signDate', '签署日期', '2026-01-05'),
      f('expiryDate', '到期日期', '2026-12-05')
    ],
    inVault: false,
    checked: false,
    duplicate: false,
    lowConfidenceKey: '',
    source: 'demo'
  },
  {
    id: 'demo-consulting',
    imageFile: 'demo_contract_consulting.jpg',
    category: 'contract',
    title: '年度设计顾问技术服务协议',
    date: '2026-09-12',
    amountCents: 12000000,
    expiryDate: '2027-09-11',
    paperType: '技术服务协议',
    sealText: '合同专用章',
    tags: ['合同', '顾问', '杭州'],
    ocrText: CONSULTING_OCR,
    fields: [
      f('partyA', '委托方', '杭州云栖智能科技有限公司'),
      f('partyB', '顾问方', '林立设计事务所'),
      f('signDate', '签署日期', '2026-09-12'),
      f('expiryDate', '到期日期', '2027-09-11')
    ],
    inVault: false,
    checked: false,
    duplicate: false,
    lowConfidenceKey: '',
    source: 'demo'
  },
  {
    id: 'demo-idcard',
    imageFile: 'demo_idcard.jpg',
    category: 'vault',
    title: '居民身份证 · 正反合页',
    date: '2026-08-19',
    amountCents: 0,
    expiryDate: '2030-08-19',
    paperType: '中华人民共和国居民身份证',
    sealText: '加密保险箱',
    tags: ['证件', '本人', '加密'],
    ocrText: IDCARD_OCR,
    fields: [
      f('holder', '姓名', '陈明远'),
      f('idNumber', '公民身份号码', '110105********8813'),
      f('authority', '签发机关', '北京市公安局朝阳分局'),
      f('expiryDate', '有效期限', '2030-08-19')
    ],
    inVault: true,
    checked: false,
    duplicate: false,
    lowConfidenceKey: '',
    source: 'demo'
  },
  {
    id: 'demo-passport',
    imageFile: 'demo_passport.jpg',
    category: 'vault',
    title: '中华人民共和国电子普通护照',
    date: '2026-06-10',
    amountCents: 0,
    expiryDate: '2026-12-26',
    paperType: '中华人民共和国电子普通护照',
    sealText: '加密保险箱',
    tags: ['证件', '护照', '加密'],
    ocrText: PASSPORT_OCR,
    fields: [
      f('holder', '持照人', 'CHEN MINGYUAN'),
      f('idNumber', '护照号码', 'EJ8293308'),
      f('authority', '签发地', 'BEIJING'),
      f('expiryDate', '有效期至', '2026-12-26')
    ],
    inVault: true,
    checked: false,
    duplicate: false,
    lowConfidenceKey: '',
    source: 'demo'
  },
  {
    id: 'demo-table',
    imageFile: 'demo_table_travel.jpg',
    category: 'table',
    title: '差旅费用明细表（2026-11）',
    date: '2026-11-28',
    amountCents: 252100,
    expiryDate: '',
    paperType: '差旅费用明细表',
    sealText: '财务专用章',
    tags: ['表格', '差旅', '汇总'],
    ocrText: TABLE_OCR,
    fields: [
      f('docType', '文档类型', '表格', 0.9),
      f('date', '制表日期', '2026-11-28'),
      f('totalAmount', '合计金额', '¥ 2,521.00', 0.9),
      f('rows', '明细行数', '6 行', 0.85)
    ],
    inVault: false,
    checked: false,
    duplicate: false,
    lowConfidenceKey: '',
    source: 'demo'
  }
];

/** 由种子构造 ArchiveDoc（AppStore 写入 RDB 前使用）。 */
export function seedToArchiveDoc(seed: DemoDocSeed, imagePath: string, thumbPath: string,
  width: number, height: number, now: number): ArchiveDoc {
  return {
    id: seed.id,
    title: seed.title,
    category: seed.category,
    tags: seed.tags,
    date: seed.date,
    createdAt: now,
    updatedAt: now,
    paperType: seed.paperType,
    sealText: seed.sealText,
    fields: seed.fields.map((item: ExtractedField) => cloneField(item)),
    ocrText: seed.ocrText,
    amountCents: seed.amountCents,
    expiryDate: seed.expiryDate,
    inVault: seed.inVault,
    duplicate: seed.duplicate,
    lowConfidenceKey: seed.lowConfidenceKey,
    pages: [{
      index: 0,
      imagePath: imagePath,
      thumbPath: thumbPath,
      filter: 'enhance',
      width: width,
      height: height
    }],
    checked: seed.checked,
    reimbursed: false,
    source: seed.source
  };
}
