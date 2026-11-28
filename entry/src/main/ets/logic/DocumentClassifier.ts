/**
 * 文档自动分类（纯逻辑，宿主单测覆盖）。
 *
 * 只用「端侧可解释的规则 + 关键词权重」：OCR 文本 → 分类分数。
 * 为什么不上轻量模型：V1.0 要求分类准确率 ≥ 90% 且必须可离线、可解释，
 * 票据/合同/证件三类的高频词非常集中，规则在这三类上比小模型更稳，
 * 误判时用户一键改分类的成本也很低。
 */
import { ClassificationResult, DocCategory } from './Model';
import { fullWidthToHalf } from './Format';

interface RuleGroup {
  category: DocCategory;
  /** 强特征：命中一次就基本确定。 */
  strong: string[];
  /** 中等特征：需要累积分数。 */
  medium: string[];
  /** 负特征：命中则其它类别加分。 */
  negative: string[];
}

const RULES: RuleGroup[] = [
  {
    category: 'invoice',
    strong: ['发票号码', '发票代码', '价税合计', '开票日期', '增值税专用发票', '电子发票', '监制章',
      '发票专用章', '行程单', '客票号', '通行费', '销售方', '购买方'],
    medium: ['税率', '税号', '合计', '住宿', '餐饮', '客运', '服务费', '金额', '销方', '购方'],
    negative: ['甲方', '乙方', '居民身份证', '护照']
  },
  {
    category: 'contract',
    strong: ['合同编号', '甲方', '乙方', '签署日期', '租赁期限', '违约责任', '合同专用章', '协议期限',
      '本合同', '出租方', '承租方', '委托方', '顾问方'],
    medium: ['合同', '协议', '签署', '盖章', '有效期限', '服务期', '条款', '终止', '续租'],
    negative: ['发票号码', '价税合计', '居民身份证']
  },
  {
    category: 'vault',
    strong: ['居民身份证', '公民身份号码', '签发机关', '护照', 'PASSPORT', '驾驶证', '行驶证',
      '往来港澳通行证', '社会保障卡', '有效期限'],
    medium: ['姓名', '性别', '民族', '出生', '住址', '持照人', '准驾车型', '签发日期'],
    negative: ['价税合计', '发票号码']
  },
  {
    category: 'table',
    strong: ['明细表', '费用清单', '序号', '合计', '制表人', '审核'],
    medium: ['项目', '数量', '单价', '小计', '备注'],
    negative: ['甲方', '乙方']
  },
  {
    category: 'receipt',
    strong: ['收据', '小票', '购物清单', '付款凭证', '收款单位'],
    medium: ['金额', '收款', '付款', '日期'],
    negative: ['发票号码', '发票代码']
  }
];

const STRONG_SCORE = 3;
const MEDIUM_SCORE = 1;

/** 对 OCR 全文分类。空文本返回 other。 */
export function classifyDocument(rawText: string): ClassificationResult {
  const text = fullWidthToHalf(rawText || '');
  if (text.trim().length === 0) {
    return { category: 'other', confidence: 0.4, reasons: ['无文本'] };
  }
  const scores: Map<DocCategory, number> = new Map();
  const reasons: Map<DocCategory, string[]> = new Map();
  for (const group of RULES) {
    let score = 0;
    const hits: string[] = [];
    for (const word of group.strong) {
      if (text.indexOf(word) >= 0) {
        score += STRONG_SCORE;
        hits.push(word);
      }
    }
    for (const word of group.medium) {
      if (text.indexOf(word) >= 0) {
        score += MEDIUM_SCORE;
        hits.push(word);
      }
    }
    for (const word of group.negative) {
      if (text.indexOf(word) >= 0) {
        score -= MEDIUM_SCORE;
      }
    }
    scores.set(group.category, score);
    reasons.set(group.category, hits.slice(0, 6));
  }

  let best: DocCategory = 'other';
  let bestScore = 0;
  const order: DocCategory[] = ['invoice', 'contract', 'vault', 'table', 'receipt'];
  for (const category of order) {
    const score = scores.get(category) || 0;
    // 同分时按优先级：发票 > 合同 > 证件 > 表格 > 收据
    if (score > bestScore) {
      bestScore = score;
      best = category;
    }
  }
  if (bestScore <= 0) {
    // 没有任何规则命中：有「金额 + 日期」的文本倾向收据，否则 other
    if (/[¥￥]\s*[\d,]+\.\d{2}/.test(text) && /\d{4}[-年/]\d{1,2}/.test(text)) {
      return { category: 'receipt', confidence: 0.55, reasons: ['金额+日期'] };
    }
    return { category: 'other', confidence: 0.5, reasons: [] };
  }
  const confidence = Math.min(0.99, 0.6 + bestScore * 0.04);
  return { category: best, confidence, reasons: reasons.get(best) || [] };
}

/** 根据分类推断默认标题（真正标题会由字段抽取进一步细化）。 */
export function fallbackTitle(category: DocCategory, date: string): string {
  const suffix = date ? date.slice(5).replace('-', '月') + '日' : '';
  if (category === 'invoice') return `发票扫描件 ${suffix}`.trim();
  if (category === 'contract') return `合同扫描件 ${suffix}`.trim();
  if (category === 'vault') return `证件扫描件 ${suffix}`.trim();
  if (category === 'table') return `表格扫描件 ${suffix}`.trim();
  if (category === 'receipt') return `收据扫描件 ${suffix}`.trim();
  return `扫描文档 ${suffix}`.trim();
}
