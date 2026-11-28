/**
 * 极简 PDF 生成器（纯 TS，宿主单测覆盖）。
 *
 * 用途：
 *  1. 系统 PDF Kit 不可用时的兜底：把多页 JPEG 直接封装成标准 PDF 1.4（每页一图），
 *     不依赖任何 Kit，任何设备都能导出「无水印扫描件」；
 *  2. 单页/多页文档导出、报销包 PDF 的图像页部分都复用这里的字节写入器；
 *  3. 封面页只使用 PDF 标准字体 Helvetica，因此**仅支持 ASCII 文本**——
 *     中文封面由 PDF Kit 主路径负责（可注册 HarmonyOS Sans 字体），兜底路径降级为英文封面。
 *
 * 结构：Catalog → Pages → [Cover Page] + N × (Page → Content → Image XObject)，
 * 标准 xref 表 + trailer，可被任意 PDF 阅读器打开。
 */

export interface PdfImagePage {
  /** JPEG 原始字节（ImagePacker 或沙箱文件读入）。 */
  jpeg: Uint8Array;
  /** 像素宽。 */
  width: number;
  /** 像素高。 */
  height: number;
}

export interface PdfCover {
  title: string;
  /** 仅 ASCII；中文会被替换为 '?'。 */
  lines: string[];
}

export interface PdfBuildResult {
  bytes: Uint8Array;
  pageCount: number;
}

const A4_WIDTH = 595.28;
const A4_HEIGHT = 841.89;
const MARGIN = 24;

/** 把 JS 字符串按 latin1 写进字节数组（PDF 标准字体只认 ASCII）。 */
function latin1(text: string): Uint8Array {
  const bytes = new Uint8Array(text.length);
  for (let i = 0; i < text.length; i++) {
    const code = text.charCodeAt(i);
    bytes[i] = code < 256 ? code : 63; // '?'
  }
  return bytes;
}

/** 只保留可打印 ASCII，防止非嵌入字体渲染成乱码。 */
export function toAscii(text: string): string {
  let out = '';
  for (let i = 0; i < text.length; i++) {
    const code = text.charCodeAt(i);
    if (code >= 32 && code <= 126) {
      out += text.charAt(i);
    } else if (code === 10) {
      out += ' ';
    } else {
      out += '?';
    }
  }
  return out;
}

function pdfLiteral(text: string): string {
  return toAscii(text).replace(/\\/g, '\\\\').replace(/\(/g, '\\(').replace(/\)/g, '\\)');
}

function num(value: number): string {
  return (Math.round(value * 100) / 100).toString();
}

function concat(chunks: Uint8Array[]): Uint8Array {
  let total = 0;
  for (const chunk of chunks) total += chunk.length;
  const out = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    out.set(chunk, offset);
    offset += chunk.length;
  }
  return out;
}

interface PdfObject {
  number: number;
  head: string;
  stream?: Uint8Array;
  tail: string;
}

function serializeObject(obj: PdfObject): Uint8Array {
  const head = latin1(`${obj.number} 0 obj\n${obj.head}`);
  if (!obj.stream) {
    return concat([head, latin1(`\n${obj.tail}endobj\n`)]);
  }
  return concat([
    head,
    latin1(`\nstream\n`),
    obj.stream,
    latin1(`\nendstream\n${obj.tail}endobj\n`)
  ]);
}

/** 生成封面页内容流（ASCII）。 */
function buildCoverStream(cover: PdfCover): string {
  const commands: string[] = [];
  commands.push('BT');
  commands.push('/F2 22 Tf');
  commands.push(`${num(MARGIN + 12)} ${num(A4_HEIGHT - 92)} Td`);
  commands.push(`(${pdfLiteral(cover.title)}) Tj`);
  commands.push('ET');
  let y = A4_HEIGHT - 150;
  for (const line of cover.lines) {
    commands.push('BT');
    commands.push('/F1 11 Tf');
    commands.push(`0.16 g`);
    commands.push(`${num(MARGIN + 12)} ${num(y)} Td`);
    commands.push(`(${pdfLiteral(line)}) Tj`);
    commands.push('ET');
    y -= 18;
  }
  commands.push('0.55 g');
  commands.push('BT /F1 9 Tf');
  commands.push(`${num(MARGIN + 12)} ${num(MARGIN)} Td`);
  commands.push(`(${pdfLiteral('Generated offline by PureScan - 100% on-device, no watermark.')}) Tj`);
  commands.push('ET');
  return commands.join('\n');
}

function buildImageStream(index: number, page: PdfImagePage): string {
  const scale = Math.min(
    (A4_WIDTH - MARGIN * 2) / Math.max(1, page.width),
    (A4_HEIGHT - MARGIN * 2) / Math.max(1, page.height)
  );
  const drawW = page.width * scale;
  const drawH = page.height * scale;
  const x = (A4_WIDTH - drawW) / 2;
  const y = (A4_HEIGHT - drawH) / 2;
  const footerY = Math.max(10, y - 16);
  return [
    'q',
    `${num(drawW)} 0 0 ${num(drawH)} ${num(x)} ${num(y)} cm`,
    '/Im0 Do',
    'Q',
    '0.6 g',
    'BT /F1 8 Tf',
    `${num(A4_WIDTH - MARGIN - 40)} ${num(footerY)} Td`,
    `(P${index + 1}) Tj`,
    'ET'
  ].join('\n');
}

/**
 * 构建 PDF。
 * @param images 扫描页（JPEG）
 * @param cover 可选封面（PDF Kit 不可用时的英文降级封面）
 */
export function buildPdf(images: PdfImagePage[], cover?: PdfCover): PdfBuildResult {
  const hasCover = cover !== undefined && cover !== null;
  const pageCount = images.length + (hasCover ? 1 : 0);
  if (pageCount === 0) {
    return { bytes: new Uint8Array(0), pageCount: 0 };
  }

  const objects: PdfObject[] = [];
  const push = (obj: PdfObject): void => {
    objects.push(obj);
  };

  // 1 Catalog / 2 Pages
  const firstPageObj = 3;
  const pageNumbers: number[] = [];
  let next = firstPageObj;

  // 封面 3 个对象：page / content / 另外两个字体对象单独编号
  let coverPageObj = 0;
  let coverContentObj = 0;
  if (hasCover) {
    coverPageObj = next++;
    coverContentObj = next++;
  }
  const fontRegularObj = next++;
  const fontBoldObj = next++;

  const imagePageBase: number[] = [];
  for (let i = 0; i < images.length; i++) {
    imagePageBase.push(next);
    next += 3;
  }

  if (hasCover) {
    pageNumbers.push(coverPageObj);
  }
  for (const base of imagePageBase) pageNumbers.push(base);

  const kids = pageNumbers.map((n) => `${n} 0 R`).join(' ');
  push({ number: 1, head: '<< /Type /Catalog /Pages 2 0 R >>', tail: '' });
  push({ number: 2, head: `<< /Type /Pages /Kids [${kids}] /Count ${pageNumbers.length} >>`, tail: '' });

  if (hasCover) {
    push({
      number: coverPageObj,
      head: `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${num(A4_WIDTH)} ${num(A4_HEIGHT)}] ` +
        `/Resources << /Font << /F1 ${fontRegularObj} 0 R /F2 ${fontBoldObj} 0 R >> >> ` +
        `/Contents ${coverContentObj} 0 R >>`,
      tail: ''
    });
    const coverStream = latin1(buildCoverStream(cover as PdfCover));
    push({
      number: coverContentObj,
      head: `<< /Length ${coverStream.length} >>`,
      stream: coverStream,
      tail: ''
    });
  }

  push({
    number: fontRegularObj,
    head: '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>',
    tail: ''
  });
  push({
    number: fontBoldObj,
    head: '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>',
    tail: ''
  });

  for (let i = 0; i < images.length; i++) {
    const page = images[i];
    const pageObj = imagePageBase[i];
    const contentObj = pageObj + 1;
    const imageObj = pageObj + 2;
    const content = latin1(buildImageStream(i, page));
    push({
      number: pageObj,
      head: `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${num(A4_WIDTH)} ${num(A4_HEIGHT)}] ` +
        `/Resources << /XObject << /Im0 ${imageObj} 0 R >> /Font << /F1 ${fontRegularObj} 0 R >> >> ` +
        `/Contents ${contentObj} 0 R >>`,
      tail: ''
    });
    push({
      number: contentObj,
      head: `<< /Length ${content.length} >>`,
      stream: content,
      tail: ''
    });
    push({
      number: imageObj,
      head: `<< /Type /XObject /Subtype /Image /Width ${page.width} /Height ${page.height} ` +
        `/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${page.jpeg.length} >>`,
      stream: page.jpeg,
      tail: ''
    });
  }

  // 按对象号排序后顺序写入并记录偏移
  objects.sort((a, b) => a.number - b.number);
  const chunks: Uint8Array[] = [];
  const header = latin1('%PDF-1.4\n%\u00E2\u00E3\u00CF\u00D3\n');
  chunks.push(header);
  let offset = header.length;
  const offsets: number[] = new Array(objects.length + 1).fill(0);
  for (const obj of objects) {
    offsets[obj.number] = offset;
    const bytes = serializeObject(obj);
    chunks.push(bytes);
    offset += bytes.length;
  }
  const xrefStart = offset;
  let xref = `xref\n0 ${objects.length + 1}\n`;
  xref += '0000000000 65535 f \n';
  for (let i = 1; i <= objects.length; i++) {
    xref += `${offsets[i].toString().padStart(10, '0')} 00000 n \n`;
  }
  xref += `trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${xrefStart}\n%%EOF\n`;
  chunks.push(latin1(xref));

  return { bytes: concat(chunks), pageCount: pageCount };
}

/** 估算一页 PDF 的体积（JPEG + 1KB 结构开销），用于导出前提示。 */
export function estimatePdfBytes(images: PdfImagePage[]): number {
  let total = 1024;
  for (const page of images) total += page.jpeg.length + 512;
  return total;
}
