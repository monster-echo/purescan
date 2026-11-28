import { suite, ok, eq, contains } from './harness';
import { buildPdf, estimatePdfBytes, toAscii } from '../entry/src/main/ets/logic/PdfWriter';

function latin1(bytes: Uint8Array): string {
  let out = '';
  for (let i = 0; i < bytes.length; i++) {
    out += String.fromCharCode(bytes[i]);
  }
  return out;
}

function fakeJpeg(size: number, seed: number): Uint8Array {
  const bytes = new Uint8Array(size);
  for (let i = 0; i < size; i++) {
    bytes[i] = (i * 31 + seed * 17) % 256;
  }
  // 头尾保持 JPEG 标记（写入器不解码，仅保证语义正确）
  bytes[0] = 0xFF;
  bytes[1] = 0xD8;
  bytes[size - 2] = 0xFF;
  bytes[size - 1] = 0xD9;
  return bytes;
}

suite('PDF 结构', () => {
  const images = [
    { jpeg: fakeJpeg(512, 1), width: 1240, height: 1754 },
    { jpeg: fakeJpeg(256, 2), width: 1000, height: 1400 }
  ];
  const result = buildPdf(images);
  eq(result.pageCount, 2, '页数');
  const text = latin1(result.bytes);
  ok(text.startsWith('%PDF-1.4'), 'PDF 文件头');
  contains(text, '/Type /Catalog', 'Catalog');
  contains(text, '/Type /Pages', 'Pages 树');
  contains(text, '/Type /Page ', '页面对象');
  contains(text, '/Filter /DCTDecode', 'JPEG 直嵌');
  contains(text, '/MediaBox [0 0 595.28 841.89]', 'A4 MediaBox');
  contains(text, 'xref', '交叉引用表');
  contains(text, 'trailer', 'trailer');
  ok(text.trimEnd().endsWith('%%EOF'), 'EOF 结尾');
  // 两页图 + 母版 + 字体
  eq((text.match(/\/Subtype \/Image/g) || []).length, 2, '两张图片对象');
  eq((text.match(/\/Type \/Page /g) || []).length, 2, '两个页面对象');
});

suite('PDF xref 偏移可定位', () => {
  const result = buildPdf([{ jpeg: fakeJpeg(128, 3), width: 800, height: 1100 }]);
  const text = latin1(result.bytes);
  const startxrefAt = text.lastIndexOf('startxref');
  ok(startxrefAt > 0, '存在 startxref');
  const xrefOffset = Number(text.slice(startxrefAt + 'startxref'.length).trim().split('\n')[0]);
  ok(xrefOffset > 0 && xrefOffset < result.bytes.length, 'xref 偏移在文件内');
  eq(text.slice(xrefOffset, xrefOffset + 4), 'xref', 'xref 偏移正确');
  const lines = text.slice(xrefOffset).split('\n');
  eq(lines[0], 'xref', 'xref 行首');
  eq(lines[1], '0 8', '对象总数（7 个对象 + 空闲项）');
  // 第 1 个对象偏移应指向 "1 0 obj"
  const firstEntry = lines[3];
  const offset1 = Number(firstEntry.slice(0, 10));
  eq(text.slice(offset1, offset1 + 7), '1 0 obj', '对象 1 偏移');
});

suite('PDF 封面（ASCII）', () => {
  const images = [{ jpeg: fakeJpeg(64, 4), width: 600, height: 800 }];
  const result = buildPdf(images, {
    title: 'PureScan Expense Report 2026-11',
    lines: ['Invoices: 4', 'Total: CNY 2460.00', 'Duplicate invoices: 1']
  });
  eq(result.pageCount, 2, '封面 + 1 页');
  const text = latin1(result.bytes);
  contains(text, 'PureScan Expense Report 2026-11', '封面标题');
  contains(text, 'CNY 2460.00', '封面合计');
  contains(text, '/BaseFont /Helvetica-Bold', '粗体字体');
});

suite('PDF 边界', () => {
  const empty = buildPdf([]);
  eq(empty.pageCount, 0, '无内容返回空');
  eq(empty.bytes.length, 0, '空字节');
  ok(estimatePdfBytes([]) > 0, '体积估算');
  eq(toAscii('ASCII 中文'), 'ASCII ??', '非 ASCII 降级');
  eq(toAscii('a\\b(c)'), 'a\\b(c)', 'toAscii 不转义');
});
