/**
 * 本地检索（纯逻辑，宿主单测覆盖）。
 *
 * 方案：中英文混合的「词元索引」而不是把整篇 OCR 塞进 LIKE：
 *  - 中文按连续汉字切 bigram（「电费」→「电费」；「北京市朝阳区」→「北京/京市/市朝/朝阳/阳区」），
 *    对口语化查询命中率远高于单字；
 *  - 英文/数字按词切分并小写；金额、税号、发票号这类数字串额外保留整串；
 *  - 每份文档只保留最多 400 个去重词元（标题/字段/标签权重高，OCR 取前 600 字），
 *    1 万份文档的词元表仍在几十 MB 以内，符合「≤300ms 检索」的目标。
 *
 * 落库时把词元拼成 `" token1 token2 "` 存 RDB 的 search_tokens 列，
 * 查询按 token 做 LIKE 全命中过滤，再在内存里按权重重新打分并生成摘要。
 */
import { ArchiveDoc } from './Model';
import { fullWidthToHalf } from './Format';

const CJK_RE = /[\u4e00-\u9fff]/;
const MAX_TOKENS = 400;
const OCR_TOKEN_CHARS = 600;

function isCjk(code: number): boolean {
  return code >= 0x4e00 && code <= 0x9fff;
}

/** 词元化：中文 bigram + 英文/数字词 + 长数字整串。 */
export function tokenize(text: string): string[] {
  if (!text) return [];
  const normalized = fullWidthToHalf(text).toLowerCase();
  const tokens: Set<string> = new Set();

  // 1) 英文 / 数字 / 混合词
  const latin = normalized.match(/[a-z0-9][a-z0-9._/-]{1,}/g);
  if (latin) {
    for (const word of latin) {
      if (word.length >= 2) tokens.add(word);
    }
  }

  // 2) 中文 bigram
  let run = '';
  for (let i = 0; i <= normalized.length; i++) {
    const ch = i < normalized.length ? normalized.charAt(i) : ' ';
    if (ch && isCjk(ch.charCodeAt(0))) {
      run += ch;
    } else {
      if (run.length === 1) {
        tokens.add(run);
      } else if (run.length >= 2) {
        for (let j = 0; j < run.length - 1; j++) {
          tokens.add(run.substring(j, j + 2));
        }
        if (run.length <= 6) tokens.add(run);
      }
      run = '';
    }
  }

  // 3) 长数字（发票号 / 税号 / 日期）保留整串
  const digits = normalized.match(/\d{6,}/g);
  if (digits) {
    for (const d of digits) tokens.add(d);
  }

  return Array.from(tokens).slice(0, MAX_TOKENS);
}

/** 生成落库的检索词元串（前后带空格，便于 LIKE '% token %'）。 */
export function buildSearchTokens(doc: ArchiveDoc): string {
  const fieldText = doc.fields.map((f) => `${f.label} ${f.value}`).join(' ');
  const primary = `${doc.title} ${doc.tags.join(' ')} ${fieldText}`;
  const ocr = (doc.ocrText || '').slice(0, OCR_TOKEN_CHARS);
  const tokens = new Set<string>();
  for (const t of tokenize(primary)) tokens.add(t);
  for (const t of tokenize(ocr)) {
    if (tokens.size >= MAX_TOKENS) break;
    tokens.add(t);
  }
  return ` ${Array.from(tokens).join(' ')} `;
}

/** 查询词元（用户输入 "电费 2025" → ["电费","2025"]）。 */
export function tokenizeQuery(query: string): string[] {
  const normalized = fullWidthToHalf(query || '').trim();
  if (!normalized) return [];
  const parts = normalized.split(/\s+/).filter((p) => p.length > 0);
  const tokens: Set<string> = new Set();
  for (const part of parts) {
    const pieceTokens = tokenize(part);
    // 单字查询也允许（用户可能只输一个字），但优先级低
    if (pieceTokens.length === 0 && part.length === 1) tokens.add(part.toLowerCase());
    for (const t of pieceTokens) tokens.add(t);
    if (/^\d{2,}$/.test(part)) tokens.add(part);
  }
  return Array.from(tokens);
}

/** 判断文档是否命中全部查询词元（落库 LIKE 之后的二次校验，也用于内存搜索）。 */
export function matchesAll(doc: ArchiveDoc, queryTokens: string[]): boolean {
  if (queryTokens.length === 0) return true;
  const tokens = buildSearchTokens(doc);
  for (const token of queryTokens) {
    if (tokens.indexOf(` ${token} `) < 0) return false;
  }
  return true;
}

/** 权重打分：标题 6、字段 3、标签 2、OCR 1；命中越靠前分越高。 */
export function scoreDoc(doc: ArchiveDoc, queryTokens: string[]): number {
  if (queryTokens.length === 0) return 0;
  const title = fullWidthToHalf(doc.title).toLowerCase();
  const fields = fullWidthToHalf(doc.fields.map((f) => f.value).join(' ')).toLowerCase();
  const tags = doc.tags.join(' ').toLowerCase();
  const ocr = fullWidthToHalf(doc.ocrText || '').toLowerCase();
  let score = 0;
  for (const token of queryTokens) {
    if (title.indexOf(token) >= 0) score += 6;
    if (fields.indexOf(token) >= 0) score += 3;
    if (tags.indexOf(token) >= 0) score += 2;
    const at = ocr.indexOf(token);
    if (at >= 0) score += 1 + Math.max(0, 1 - at / 2000);
  }
  return score;
}

/** 命中摘要：截取 OCR 中第一个命中词附近的片段。 */
export function buildSnippet(doc: ArchiveDoc, queryTokens: string[], radius: number = 18): string {
  const text = (doc.ocrText || '').replace(/\s+/g, ' ').trim();
  if (text.length === 0) {
    return doc.fields.length > 0 ? `${doc.fields[0].label} ${doc.fields[0].value}` : '';
  }
  let hitAt = -1;
  // 按用户输入顺序找第一个命中的词，摘要优先展示「电费」而不是另一个也命中的「2025」
  for (const token of queryTokens) {
    const at = text.toLowerCase().indexOf(token);
    if (at >= 0) {
      hitAt = at;
      break;
    }
  }
  if (hitAt < 0) return text.slice(0, radius * 2);
  const start = Math.max(0, hitAt - radius);
  const end = Math.min(text.length, hitAt + radius);
  const prefix = start > 0 ? '…' : '';
  const suffix = end < text.length ? '…' : '';
  return `${prefix}${text.substring(start, end)}${suffix}`;
}

/** 内存搜索（演示数据 / 小规模数据；大规模走 RDB 候选集后仍复用 scoreDoc）。 */
export function searchDocuments(docs: ArchiveDoc[], query: string): { doc: ArchiveDoc; score: number; snippet: string }[] {
  const tokens = tokenizeQuery(query);
  if (tokens.length === 0) return [];
  const hits: { doc: ArchiveDoc; score: number; snippet: string }[] = [];
  for (const doc of docs) {
    if (!matchesAll(doc, tokens)) continue;
    const score = scoreDoc(doc, tokens);
    hits.push({ doc, score, snippet: buildSnippet(doc, tokens) });
  }
  hits.sort((a, b) => b.score - a.score);
  return hits;
}

export const _cjkRe = CJK_RE;
