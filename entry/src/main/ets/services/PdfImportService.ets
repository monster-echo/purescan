import { hilog } from '@kit.PerformanceAnalysisKit';
import { pdfService } from '@kit.PDFKit';
import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { DocPageMeta } from '../logic/Model';
import { FileStore } from './FileStore';

const LOG_TAG = 'PureScanPdfImport';

export interface PdfImportResult {
  pages: DocPageMeta[];
  pageCount: number;
  error: string;
}

/** PDF 页渲染后的像素尺寸。 */
interface ImageSize {
  width: number;
  height: number;
}

/**
 * 电子发票 / 合同 PDF 导入。
 *
 * 实现：PDF Kit 把 PDF 每页渲染成 PNG（convertToImage），再逐页读回沙箱作为扫描页，
 * 后续复用同一条 OCR + 分类 + 抽取管线 —— 电子发票文本层虽然可以直接读，
 * 但端侧「渲染成图再 OCR」的链路与拍照扫描完全一致，准确率与维护成本都更可控。
 *
 * PDF Kit 在部分设备/模拟器不可用：此时返回明确错误，由 UI 引导用户改用相册/拍照导入。
 */
export class PdfImportService {
  static isSupported(): boolean {
    try {
      return canIUse('SystemCapability.OfficeService.PDFService.Core');
    } catch (_e) {
      return false;
    }
  }

  static async importPdf(context: common.UIAbilityContext, files: FileStore, uri: string,
    sessionId: string, onProgress?: (percent: number, label: string) => void): Promise<PdfImportResult> {
    const empty: PdfImportResult = { pages: [], pageCount: 0, error: '' };
    if (!PdfImportService.isSupported()) {
      return { pages: [], pageCount: 0, error: '当前设备不支持 PDF 解析，请改用拍照或相册图片导入' };
    }
    let tempPdf = '';
    let outDir = '';
    try {
      if (onProgress) onProgress(10, '正在读取 PDF');
      const bytes = await files.readUriBytes(uri);
      tempPdf = `${context.tempDir}/purescan_import_${Date.now()}.pdf`;
      const file = fs.openSync(tempPdf, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, bytes.buffer);
      } finally {
        fs.closeSync(file);
      }

      const document = new pdfService.PdfDocument();
      const loaded = document.loadDocument(tempPdf, '');
      if (loaded !== pdfService.ParseResult.PARSE_SUCCESS) {
        return { pages: [], pageCount: 0, error: 'PDF 无法解析（可能加密或已损坏）' };
      }
      if (onProgress) onProgress(30, '正在转换 PDF 页面');
      outDir = `${context.tempDir}/purescan_pdf_${Date.now()}`;
      try {
        fs.mkdirSync(outDir, true);
      } catch (_e) {
        // 已存在
      }
      const converted = document.convertToImage(outDir, pdfService.ImageFormat.PNG);
      document.releaseDocument();
      if (!converted) {
        return { pages: [], pageCount: 0, error: 'PDF 页面转换失败，请重试' };
      }

      const names = fs.listFileSync(outDir).filter((name: string) =>
        name.toLowerCase().endsWith('.png') || name.toLowerCase().endsWith('.jpg') ||
        name.toLowerCase().endsWith('.jpeg'));
      // 按文件名里的数字排序（page_2 要排在 page_10 前面）；不用 Intl / localeCompare
      names.sort((a: string, b: string) => PdfImportService.numericCompare(a, b));
      if (names.length === 0) {
        return { pages: [], pageCount: 0, error: 'PDF 中没有可导入的页面' };
      }

      const pages: DocPageMeta[] = [];
      for (let i = 0; i < names.length; i++) {
        if (onProgress) {
          onProgress(30 + Math.round(((i + 1) / names.length) * 65), `正在导入第 ${i + 1} / ${names.length} 页`);
        }
        const pagePath = `${outDir}/${names[i]}`;
        const pageBytes = new Uint8Array(PdfImportService.readFile(pagePath));
        const size = await PdfImportService.imageSize(pageBytes);
        const stagingRel = await files.saveStaging(sessionId, i, pageBytes);
        pages.push({
          index: i,
          imagePath: stagingRel,
          thumbPath: stagingRel,
          filter: 'original',
          width: size.width,
          height: size.height
        });
      }
      if (onProgress) onProgress(100, 'PDF 导入完成');
      return { pages: pages, pageCount: pages.length, error: '' };
    } catch (e) {
      hilog.warn(0x0001, LOG_TAG, 'import failed: %{public}s',
        e instanceof Error ? e.message : JSON.stringify(e));
      return { pages: [], pageCount: 0, error: 'PDF 导入失败，请改用图片或拍照导入' };
    } finally {
      try {
        if (tempPdf && fs.accessSync(tempPdf)) fs.unlinkSync(tempPdf);
      } catch (_e) {
        // ignore
      }
      PdfImportService.deleteDir(outDir);
    }
  }

  /** 文件名自然排序（提取首段数字比较，取不到数字则按字典序）。 */
  private static numericCompare(a: string, b: string): number {
    const na = PdfImportService.firstNumber(a);
    const nb = PdfImportService.firstNumber(b);
    if (na !== nb) return na - nb;
    return a < b ? -1 : (a > b ? 1 : 0);
  }

  private static firstNumber(name: string): number {
    const matched = name.match(/\d+/);
    return matched ? Number(matched[0]) : 0;
  }

  private static readFile(path: string): ArrayBuffer {
    const stat = fs.statSync(path);
    const file = fs.openSync(path, fs.OpenMode.READ_ONLY);
    try {
      const buffer = new ArrayBuffer(stat.size);
      fs.readSync(file.fd, buffer);
      return buffer;
    } finally {
      fs.closeSync(file);
    }
  }

  private static async imageSize(bytes: Uint8Array): Promise<ImageSize> {
    try {
      const source = image.createImageSource(bytes.buffer);
      try {
        const info = await source.getImageInfo();
        return { width: info.size.width, height: info.size.height };
      } finally {
        source.release().catch(() => {});
      }
    } catch (_e) {
      return { width: 1240, height: 1754 };
    }
  }

  private static deleteDir(dir: string): void {
    if (!dir) return;
    try {
      if (!fs.accessSync(dir)) return;
      const entries = fs.listFileSync(dir);
      for (const name of entries) {
        fs.unlinkSync(`${dir}/${name}`);
      }
      fs.rmdirSync(dir);
    } catch (_e) {
      // ignore
    }
  }

  /**
   * PDF 合并（工具页使用，PDF Kit 可用时走原生页拷贝）。
   * @returns 合并后的 PDF 沙箱相对路径；失败抛错由 UI 提示。
   */
  static async mergePdfs(context: common.UIAbilityContext, files: FileStore, uris: string[],
    outName: string): Promise<string> {
    if (!PdfImportService.isSupported()) {
      throw new Error('当前设备不支持 PDF 合并');
    }
    if (uris.length < 2) {
      throw new Error('请至少选择 2 个 PDF');
    }
    const tempPaths: string[] = [];
    try {
      for (let i = 0; i < uris.length; i++) {
        const bytes = await files.readUriBytes(uris[i]);
        const path = `${context.tempDir}/purescan_merge_${Date.now()}_${i}.pdf`;
        const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
        try {
          fs.writeSync(file.fd, bytes.buffer);
        } finally {
          fs.closeSync(file);
        }
        tempPaths.push(path);
      }
      const target = new pdfService.PdfDocument();
      const firstLoaded = target.loadDocument(tempPaths[0], '');
      if (firstLoaded !== pdfService.ParseResult.PARSE_SUCCESS) {
        throw new Error('第一个 PDF 无法解析');
      }
      for (let i = 1; i < tempPaths.length; i++) {
        const source = new pdfService.PdfDocument();
        const loaded = source.loadDocument(tempPaths[i], '');
        if (loaded !== pdfService.ParseResult.PARSE_SUCCESS) {
          source.releaseDocument();
          continue;
        }
        const count = source.getPageCount();
        const targetCount = target.getPageCount();
        target.insertPageFromDocument(source, 0, count, Math.max(0, targetCount - 1));
        source.releaseDocument();
      }
      const rel = files.newExportRel(outName);
      const saved = target.saveDocument(files.abs(rel));
      target.releaseDocument();
      if (!saved) {
        throw new Error('合并结果保存失败');
      }
      return rel;
    } finally {
      for (const path of tempPaths) {
        try {
          if (fs.accessSync(path)) fs.unlinkSync(path);
        } catch (_e) {
          // ignore
        }
      }
    }
  }
}
