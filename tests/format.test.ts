import { suite, ok, eq, contains } from './harness';
import {
  formatBytes, formatCents, formatMoney, formatMoneyChinese, normalizeDate, parseAmountToCents,
  daysUntil, monthLabel, shortDateTime, fullWidthToHalf, todayString
} from '../entry/src/main/ets/logic/Format';

suite('金额格式化', () => {
  eq(formatCents(0), '0.00', '0 分');
  eq(formatCents(5), '0.05', '5 分');
  eq(formatCents(68000), '680.00', '680 元');
  eq(formatCents(142000), '1,420.00', '千分位');
  eq(formatCents(123456789), '1,234,567.89', '百万级千分位');
  eq(formatCents(-2500), '-25.00', '负数');
  eq(formatMoney(68000), '¥ 680.00', '货币符号');
});

suite('中文大写金额', () => {
  eq(formatMoneyChinese(0), '零元整', '零');
  eq(formatMoneyChinese(68000), '陆佰捌拾元整', '680');
  eq(formatMoneyChinese(100000), '壹仟元整', '1000');
  eq(formatMoneyChinese(142050), '壹仟肆佰贰拾元伍角', '1420.50');
  eq(formatMoneyChinese(100200), '壹仟零贰元整', '1002 零');
  eq(formatMoneyChinese(12345), '壹佰贰拾叁元肆角伍分', '123.45');
  eq(formatMoneyChinese(100000000), '壹佰万元整', '100 万元');
  eq(formatMoneyChinese(10000000000), '壹亿元整', '1 亿元');
  eq(formatMoneyChinese(8803), '捌拾捌元零叁分', '88.03 零分');
});

suite('金额解析', () => {
  eq(parseAmountToCents('¥680.00'), 68000, '¥680.00');
  eq(parseAmountToCents('1,420.00'), 142000, '千分位');
  eq(parseAmountToCents('¥ 25'), 2500, '整数元');
  eq(parseAmountToCents('680.5元'), 68050, '一位小数');
  eq(parseAmountToCents(''), 0, '空串');
  eq(parseAmountToCents('无金额'), 0, '无数字');
});

suite('日期归一化', () => {
  eq(normalizeDate('2026-11-26'), '2026-11-26', 'ISO');
  eq(normalizeDate('2026/11/6'), '2026-11-06', '斜杠补零');
  eq(normalizeDate('2026年11月26日'), '2026-11-26', '中文日期');
  eq(normalizeDate('26 DEC 2026'), '', '英文日期不在此函数');
  eq(normalizeDate('2026-13-01'), '', '非法月份');
  eq(normalizeDate('20261126'), '2026-11-26', '紧凑格式');
  eq(normalizeDate('乱写'), '', '非法文本');
  ok(/^\d{4}-\d{2}-\d{2}$/.test(todayString()), 'today 格式');
});

suite('到期天数', () => {
  const now = new Date(2026, 10, 28); // 2026-11-28
  eq(daysUntil('2026-11-28', now), 0, '今天');
  eq(daysUntil('2026-12-05', now), 7, '7 天后');
  eq(daysUntil('2026-11-27', now), -1, '已过期');
  ok(daysUntil('', now) > 1000000, '空日期视为极远');
});

suite('其他格式化', () => {
  eq(monthLabel('2026-11'), '2026 年 11 月', '月份标题');
  eq(monthLabel('bad'), '', '非法月份');
  eq(formatBytes(0), '0 B', '0 字节');
  eq(formatBytes(900), '900 B', '字节');
  eq(formatBytes(2048), '2.0 KB', 'KB');
  eq(formatBytes(1536 * 1024), '1.5 MB', 'MB');
  ok(shortDateTime(Date.now()).length === 11, '短时间格式');
  eq(fullWidthToHalf('１２３ＡＢ，'), '123AB,', '全角转半角');
  eq(fullWidthToHalf('。'), '。', '中文句号原样保留');
});
