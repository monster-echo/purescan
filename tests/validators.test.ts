import { suite, ok, eq } from './harness';
import {
  findIdCardNumber, findPhoneNumber, findUSCCOrTaxId, isPlausibleAmount,
  isValidIdCard18, isValidUSCC, looksLikeInvoiceNumber
} from '../entry/src/main/ets/logic/Validators';

suite('统一社会信用代码校验', () => {
  // 由 17 位主体 + 校验位算法生成的有效样例
  eq(isValidUSCC('91110105MA01882911'), true, '有效 USCC（北京）');
  eq(isValidUSCC('91110108MA01776624'), true, '有效 USCC（海淀）');
  eq(isValidUSCC('91310115MA1K3Q8D9E'), true, '有效 USCC（上海）');
  eq(isValidUSCC('91110105MA0188291X'), false, '错误校验位');
  eq(isValidUSCC('91110105MA0188291'), false, '长度不足');
  eq(isValidUSCC('91110105MA0188291O'), false, '禁用字母 O');
  eq(findUSCCOrTaxId('购方税号 91110105MA01882911 销方税号 91110108MA01776624'), '91110105MA01882911', '优先首个有效');
  eq(findUSCCOrTaxId('没有税号'), '', '无税号');
});

suite('身份证校验', () => {
  eq(isValidIdCard18('110105198406128813'), true, '有效身份证');
  eq(isValidIdCard18('110105198406128821'), true, '另一有效样例');
  eq(isValidIdCard18('110105198406128810'), false, '错误校验位');
  eq(isValidIdCard18('11010519840612881'), false, '长度不足');
  eq(findIdCardNumber('姓名 陈明远 公民身份号码 110105198406128813 签发机关'), '110105198406128813', '提取身份证');
  eq(findIdCardNumber('110105198406128813'), '110105198406128813', '纯号码');
});

suite('发票号码与弱字段', () => {
  eq(looksLikeInvoiceNumber('26112000001849200001'), true, '20 位数电票');
  eq(looksLikeInvoiceNumber('12345678'), true, '8 位老票');
  eq(looksLikeInvoiceNumber('26112000001849201'), false, '非法长度');
  eq(findPhoneNumber('联系电话 13800138000 谢谢'), '13800138000', '手机号');
  eq(findPhoneNumber('无'), '', '无手机号');
  eq(isPlausibleAmount(68000), true, '正常金额');
  eq(isPlausibleAmount(0), false, '零金额');
  eq(isPlausibleAmount(-100), false, '负金额');
  ok(!isPlausibleAmount(Number.NaN), 'NaN');
});
