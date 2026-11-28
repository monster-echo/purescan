/**
 * 金额与日期格式化（纯逻辑，宿主单测覆盖）。
 *
 * 约定：
 *  - 金额一律以「分」为整数单位传入，输出 `¥ 1,420.00`；
 *  - 日期统一 `YYYY-MM-DD`，只做字符串解析，不做时区换算。
 */

/** 分 → "1,420.00"（不含货币符号）。 */
export function formatCents(cents: number): string {
  if (!Number.isFinite(cents)) return '0.00';
  const negative = cents < 0;
  const abs = Math.abs(Math.trunc(cents));
  const yuan = Math.floor(abs / 100);
  const fen = abs % 100;
  const grouped = `${yuan}`.replace(/\B(?=(\d{3})+(?!\d))/g, ',');
  return `${negative ? '-' : ''}${grouped}.${fen.toString().padStart(2, '0')}`;
}

/** 分 → "¥ 1,420.00"。 */
export function formatMoney(cents: number): string {
  return `¥ ${formatCents(cents)}`;
}

/** 分 → 中文大写金额（报销包封面 / 审计用）。 */
export function formatMoneyChinese(cents: number): string {
  const abs = Math.abs(Math.trunc(cents));
  if (abs === 0) return '零元整';
  const digits = ['零', '壹', '贰', '叁', '肆', '伍', '陆', '柒', '捌', '玖'];
  const units = ['', '拾', '佰', '仟'];
  const bigUnits = ['', '万', '亿'];
  const integer = Math.floor(abs / 100);
  const fen = abs % 100;
  let result = '';
  if (integer > 0) {
    const groups: number[] = [];
    let rest = integer;
    while (rest > 0) {
      groups.push(rest % 10000);
      rest = Math.floor(rest / 10000);
    }
    for (let g = groups.length - 1; g >= 0; g--) {
      const group = groups[g];
      if (group === 0) {
        if (result && !result.endsWith('零')) result += '零';
        continue;
      }
      let groupText = '';
      let zero = false;
      for (let p = 3; p >= 0; p--) {
        const d = Math.floor(group / Math.pow(10, p)) % 10;
        if (d === 0) {
          zero = true;
        } else {
          if (zero && groupText) groupText += '零';
          zero = false;
          groupText += digits[d] + units[p];
        }
      }
      result += groupText + bigUnits[g];
    }
    while (result.endsWith('零')) result = result.slice(0, -1);
    result += '元';
  }
  if (fen === 0) {
    result += '整';
  } else {
    const jiao = Math.floor(fen / 10);
    const f = fen % 10;
    if (jiao > 0) result += `${digits[jiao]}角`;
    else if (result) result += '零';
    if (f > 0) result += `${digits[f]}分`;
  }
  return (cents < 0 ? '负' : '') + result;
}

/**
 * 从一段文本解析金额（元）为分。
 * 兼容 `¥680.00`、`680.00元`、`680`、`1,420.00`、`680.5`。
 * 无法解析返回 0。
 */
export function parseAmountToCents(raw: string): number {
  if (!raw) return 0;
  const cleaned = raw.replace(/[,，\s]/g, '').replace(/[¥￥元]/g, '');
  const matched = cleaned.match(/-?\d+(?:\.\d{1,2})?/);
  if (!matched) return 0;
  const value = Number(matched[0]);
  if (!Number.isFinite(value)) return 0;
  return Math.round(value * 100);
}

/** 分 → 元（浮点，仅用于需要小数的展示场合）。 */
export function centsToYuan(cents: number): number {
  return Math.round(cents) / 100;
}

/** `2026-11-26` / `2026/11/26` / `2026年11月26日` → `2026-11-26`；失败返回 ''。 */
export function normalizeDate(raw: string): string {
  if (!raw) return '';
  const text = fullWidthToHalf(raw).trim();
  const m = text.match(/(20\d{2})\s*[年\-/.]\s*(\d{1,2})\s*[月\-/.]\s*(\d{1,2})/);
  if (!m) {
    // 兼容 20261126
    const compact = text.match(/(20\d{2})(\d{2})(\d{2})/);
    if (compact) return buildDate(Number(compact[1]), Number(compact[2]), Number(compact[3]));
    return '';
  }
  return buildDate(Number(m[1]), Number(m[2]), Number(m[3]));
}

function buildDate(year: number, month: number, day: number): string {
  if (year < 1900 || year > 2200 || month < 1 || month > 12 || day < 1 || day > 31) return '';
  return `${year.toString().padStart(4, '0')}-${month.toString().padStart(2, '0')}-${day.toString().padStart(2, '0')}`;
}

/** 全角字符 → 半角（OCR 常返回全角数字与标点）。 */
export function fullWidthToHalf(input: string): string {
  let out = '';
  for (let i = 0; i < input.length; i++) {
    const code = input.charCodeAt(i);
    if (code === 0x3000) {
      out += ' ';
    } else if (code >= 0xff01 && code <= 0xff5e) {
      out += String.fromCharCode(code - 0xfee0);
    } else {
      out += input.charAt(i);
    }
  }
  return out;
}

/** 今天（本地时区）`YYYY-MM-DD`。 */
export function todayString(now: Date = new Date()): string {
  const y = now.getFullYear();
  const m = (now.getMonth() + 1).toString().padStart(2, '0');
  const d = now.getDate().toString().padStart(2, '0');
  return `${y}-${m}-${d}`;
}

/** `YYYY-MM-DD` → 当天 00:00 的本地时间戳；失败返回 NaN。 */
export function dateToTimestamp(date: string): number {
  const m = date.match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!m) return NaN;
  return new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]), 0, 0, 0, 0).getTime();
}

/** 距今天还有多少天（负数表示已过期）。 */
export function daysUntil(date: string, now: Date = new Date()): number {
  const target = dateToTimestamp(date);
  if (!Number.isFinite(target)) return Number.MAX_SAFE_INTEGER;
  const today = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
  return Math.round((target - today) / 86400000);
}

/** `2026-11` → `2026 年 11 月`；无命中返回 ''。 */
export function monthLabel(monthKey: string): string {
  const m = monthKey.match(/^(\d{4})-(\d{2})$/);
  return m ? `${Number(m[1])} 年 ${Number(m[2])} 月` : '';
}

/** 时间戳 → `MM-DD HH:mm`（列表里显示的更新时间）。 */
export function shortDateTime(timestamp: number): string {
  const d = new Date(timestamp);
  return `${(d.getMonth() + 1).toString().padStart(2, '0')}-${d.getDate().toString().padStart(2, '0')} ` +
    `${d.getHours().toString().padStart(2, '0')}:${d.getMinutes().toString().padStart(2, '0')}`;
}

/** 文件大小可读化（导出包 / 备份行）。 */
export function formatBytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB'];
  let value = bytes;
  let unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value = value / 1024;
    unit++;
  }
  const decimals = unit === 0 ? 0 : (value >= 100 ? 0 : 1);
  return `${value.toFixed(decimals)} ${units[unit]}`;
}
