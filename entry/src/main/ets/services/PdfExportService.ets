import { hilog } from '@kit.PerformanceAnalysisKit';
import { ArchiveDoc, DocPageMeta, ExpensePackResult } from '../logic/Model';
import { buildPdf, PdfCover, PdfImagePage } from '../logic/PdfWriter';
import { buildExpenseCsv } from '../logic/CsvExport';
import { buildExpenseRows, checkedInvoices, packFileNames, summarize } from '../logic/ExpenseCalc';
import { FileStore } from './FileStore';

const LOG_TAG = 'PureScanPdf';

/** 图像页输入：JPEG 字节 + 像素尺寸。 */
export interface PdfImageInput {
  jpeg: Uint8Array;
  width: number;
  height: number;
}

export interface ExpensePackFiles {
  result: ExpensePackResult;
  pdfAbs: string;
  csvAbs: string;
  pdfRel: string;
  csvRel: string;
}

/** 导出进度回调（ArkTS 不允许带调用签名的 interface，用函数类型别名）。 */
export type ProgressCallback = (percent: number, label: string) => void;

/**
 * PDF / CSV 导出。
 *
 * 采用「自研 PDF 1.4 写入器 + PDF Kit 可选增强」的双路径：
 *  - 主路径：logic/PdfWriter 直接把 JPEG 页封装为标准 PDF（无任何 Kit 依赖，
 *    所有设备都能导出，且宿主单测已用 pypdf 校验结构）；
 *  - 封面页由 UI 用 componentSnapshot 渲染成 A4 JPEG 后传入（中文排版随 UI 走，
 *    不依赖 PDF 字体，也不会有字体缺失问题）；
 *  - PDF Kit 仅在「导入 PDF / 合并 PDF」时使用，可用性用 canIUse 守护。
 */
export class PdfExportService {
  static isPdfKitAvailable(): boolean {
    try {
      return canIUse('SystemCapability.OfficeService.PDFService.Core');
    } catch (_e) {
      return false;
    }
  }

  /** 读取归档页的 JPEG 与尺寸。 */
  static readPageImage(files: FileStore, page: DocPageMeta): PdfImageInput {
    const bytes = files.readBytes(page.imagePath);
    const width = page.width > 0 ? page.width : 1240;
    const height = page.height > 0 ? page.height : 1754;
    return { jpeg: bytes, width: width, height: height };
  }

  /**
   * 生成 PDF 字节：可选封面（A4 JPEG）+ 若干页面。
   * 封面也作为第 1 页，因此不需要在 PDF 里排版中文。
   */
  static buildPdfBytes(images: PdfImageInput[], coverJpeg?: Uint8Array, fallbackCover?: PdfCover,
    coverWidth: number = 1240, coverHeight: number = 1754): Uint8Array {
    const pages: PdfImagePage[] = [];
    if (coverJpeg && coverJpeg.length > 0) {
      pages.push({ jpeg: coverJpeg, width: coverWidth, height: coverHeight });
    }
    for (const image of images) {
      pages.push({ jpeg: image.jpeg, width: image.width, height: image.height });
    }
    if (pages.length === 0) return new Uint8Array(0);
    const cover = pages.length === images.length && fallbackCover ? fallbackCover : undefined;
    return buildPdf(pages, cover).bytes;
  }

  /**
   * 单份文档导出为 PDF（报销/分享用）。
   * 普通文档直接读归档 JPEG；保险箱文档由调用方先解密成 images 再传 else 分支。
   */
  static exportDocument(files: FileStore, doc: ArchiveDoc, onProgress?: ProgressCallback): string {
    const images: PdfImageInput[] = [];
    for (let i = 0; i < doc.pages.length; i++) {
      if (onProgress) {
        onProgress(Math.round(((i + 1) / Math.max(1, doc.pages.length)) * 100), `正在拼版第 ${i + 1} 页`);
      }
      try {
        images.push(PdfExportService.readPageImage(files, doc.pages[i]));
      } catch (e) {
        hilog.warn(0x0001, LOG_TAG, 'read page failed: %{public}s',
          e instanceof Error ? e.message : JSON.stringify(e));
      }
    }
    return PdfExportService.writeDocumentPdf(files, doc, images);
  }

  /**
   * 保险箱文档导出：页面是密文，必须先解密成 PixelMap → JPEG 再交给 PDF 写入器。
   * @param encode 由调用方提供（依赖 UIContext/AppStore 的解密能力），返回 JPEG 字节。
   */
  static exportDecryptedDocument(files: FileStore, doc: ArchiveDoc,
    encode: (pageIndex: number) => Promise<PdfImageInput | null>, onProgress?: ProgressCallback): Promise<string> {
    return PdfExportService.writeDocumentPdfAsync(files, doc, encode, onProgress);
  }

  private static writeDocumentPdf(files: FileStore, doc: ArchiveDoc, images: PdfImageInput[]): string {
    const safeTitle = PdfExportService.safeName(doc.title);
    const rel = files.newExportRel(`${safeTitle}.pdf`);
    const cover: PdfCover = {
      title: 'PureScan Document',
      lines: [`Title: ${doc.title}`, `Date: ${doc.date}`, `Category: ${doc.category}`]
    };
    const bytes = PdfExportService.buildPdfBytes(images, undefined, cover);
    files.writeBytes(rel, bytes);
    return rel;
  }

  private static async writeDocumentPdfAsync(files: FileStore, doc: ArchiveDoc,
    encode: (pageIndex: number) => Promise<PdfImageInput | null>, onProgress?: ProgressCallback): Promise<string> {
    const images: PdfImageInput[] = [];
    for (let i = 0; i < doc.pages.length; i++) {
      if (onProgress) {
        onProgress(Math.round(((i + 1) / Math.max(1, doc.pages.length)) * 100), `正在解密并拼版第 ${i + 1} 页`);
      }
      try {
        const image = await encode(i);
        if (image !== null) images.push(image);
      } catch (_e) {
        hilog.warn(0x0001, LOG_TAG, 'decrypt page failed index=%{public}d', i);
      }
    }
    return PdfExportService.writeDocumentPdf(files, doc, images);
  }

  /**
   * 生成报销包：PDF（封面 + 逐张发票 A4 页）+ CSV 汇总。
   * @param coverJpeg UI 用 componentSnapshot 渲染的 A4 封面 JPEG；为空时降级为英文封面页。
   */
  static async exportExpensePack(files: FileStore, docs: ArchiveDoc[], monthKey: string,
    coverJpeg: Uint8Array | undefined, onProgress?: ProgressCallback,
    coverWidth: number = 1240, coverHeight: number = 1754): Promise<ExpensePackFiles> {
    const selected = checkedInvoices(docs);
    const summary = summarize(docs);
    const rows = buildExpenseRows(docs);
    const names = packFileNames(monthKey);
    const totalSteps = selected.length + 2;
    let step = 0;
    const report = (label: string): void => {
      step++;
      if (onProgress) onProgress(Math.min(100, Math.round((step / totalSteps) * 100)), label);
    };

    const images: PdfImageInput[] = [];
    for (let i = 0; i < selected.length; i++) {
      const doc = selected[i];
      if (doc.pages.length > 0) {
        try {
          images.push(PdfExportService.readPageImage(files, doc.pages[0]));
        } catch (e) {
          hilog.warn(0x0001, LOG_TAG, 'pack read page failed doc=%{public}s', doc.id);
        }
      }
      report(`正在拼版 ${i + 1} / ${selected.length} 张发票`);
    }

    const fallbackCover: PdfCover = {
      title: `PureScan Expense Report ${monthKey}`,
      lines: [
        `Invoices: ${summary.count}`,
        `Total: CNY ${(summary.totalCents / 100).toFixed(2)}`,
        `Duplicates: ${summary.duplicateCount}`,
        `Period: ${monthKey}`
      ]
    };
    const pdfBytes = PdfExportService.buildPdfBytes(images, coverJpeg, fallbackCover, coverWidth, coverHeight);
    const pdfRel = files.newExportRel(names.pdf);
    files.writeBytes(pdfRel, pdfBytes);
    report('正在生成汇总表');

    const csv = buildExpenseCsv(rows, summary.totalCents, monthKey);
    const csvRel = files.newExportRel(names.csv);
    files.writeText(csvRel, csv);
    report('报销包已就绪');

    const result: ExpensePackResult = {
      pdfPath: files.abs(pdfRel),
      csvPath: files.abs(csvRel),
      count: summary.count,
      totalCents: summary.totalCents,
      duplicateCount: summary.duplicateCount,
      createdAt: Date.now()
    };
    return {
      result: result,
      pdfAbs: files.abs(pdfRel),
      csvAbs: files.abs(csvRel),
      pdfRel: pdfRel,
      csvRel: csvRel
    };
  }

  /** 文件名安全化（去掉路径分隔符与非法字符）。 */
  static safeName(name: string): string {
    const cleaned = name.replace(/[\\/:*?"<>|\n\r]/g, '_').trim();
    const trimmed = cleaned.length > 40 ? cleaned.slice(0, 40) : cleaned;
    return trimmed.length > 0 ? trimmed : 'PureScan';
  }
}
