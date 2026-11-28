/**
 * 财务/证件校验位规则（纯逻辑，宿主单测覆盖）。
 *
 * 设计取舍：校验位只用来「提高置信度」，不用来「否决识别结果」。
 * 端侧 OCR 在褶皱、反光票据上不可避免会有 1~2 个字符错误，
 * 直接丢掉整条字段会让用户失去人工校对的机会；标黄提示更符合真实工作流。
 */

/** 统一社会信用代码字符集（不含 I O S V Z）。 */
const USCC_CHARSET = '0123456789ABCDEFGHJKLMNPQRTUWXY';
const USCC_WEIGHTS = [1, 3, 9, 27, 19, 26, 16, 17, 20, 29, 25, 13, 8, 24, 10, 30, 28];

/** 18 位统一社会信用代码校验位是否通过。 */
export function isValidUSCC(code: string): boolean {
  if (!/^[0-9A-HJ-NPQRTUWXY]{18}$/.test(code)) return false;
  let sum = 0;
  for (let i = 0; i < 17; i++) {
    const idx = USCC_CHARSET.indexOf(code.charAt(i));
    if (idx < 0) return false;
    sum += idx * USCC_WEIGHTS[i];
  }
  const remainder = sum % 31;
  const checkIdx = remainder === 0 ? 0 : 31 - remainder;
  return USCC_CHARSET.charAt(checkIdx) === code.charAt(17);
}

/** 提取文本中看起来像统一社会信用代码的候选（18 位，含字母）。 */
export function findUSCCOrTaxId(text: string): string {
  const matched = text.match(/[0-9A-HJ-NPQRTUWXY]{18}/g);
  if (!matched) return '';
  // 优先返回校验位通过的；都不过时返回第一个（交给置信度机制）
  const valid = matched.find((code) => isValidUSCC(code));
  return valid ? valid : matched[0];
}

const ID_WEIGHTS = [7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2];
const ID_CHECK = ['1', '0', 'X', '9', '8', '7', '6', '5', '4', '3', '2'];

/** 18 位居民身份证号校验位是否通过。 */
export function isValidIdCard18(id: string): boolean {
  if (!/^\d{17}[\dX]$/i.test(id)) return false;
  let sum = 0;
  for (let i = 0; i < 17; i++) {
    sum += Number(id.charAt(i)) * ID_WEIGHTS[i];
  }
  const check = ID_CHECK[sum % 11];
  return check === id.charAt(17).toUpperCase();
}

/** 提取居民身份证号（18 位）；优先校验通过的。 */
export function findIdCardNumber(text: string): string {
  const matched = text.match(/\d{17}[\dXx]/g);
  if (!matched) return '';
  const valid = matched.find((id) => isValidIdCard18(id));
  return valid ? valid : matched[0];
}

/** 发票号码：数电票 20 位、传统电票 8 位、老版发票代码 10/12 位。 */
export function looksLikeInvoiceNumber(candidate: string): boolean {
  return /^\d{8}$/.test(candidate) || /^\d{20}$/.test(candidate) || /^\d{10,12}$/.test(candidate);
}

/** 手机号（用于「身份证 / 合同里挑出联系电话」这类弱字段，可选）。 */
export function findPhoneNumber(text: string): string {
  const m = text.match(/1[3-9]\d{9}/);
  return m ? m[0] : '';
}

/** 金额是否像正常票面金额（>0 且 < 1 亿）。 */
export function isPlausibleAmount(cents: number): boolean {
  return Number.isFinite(cents) && cents > 0 && cents < 100000000000;
}
