import { hilog } from '@kit.PerformanceAnalysisKit';
import { ArchiveDoc, DocCategory, DocPageMeta, ExtractedField, ScanDraft } from '../logic/Model';
import { classifyDocument, fallbackTitle } from '../logic/DocumentClassifier';
import { extractFields } from '../logic/FieldExtractor';
import { todayString } from '../logic/Format';
import { invoiceNumberOf } from '../logic/ExpenseCalc';
import { FileStore } from './FileStore';
import { OcrEngine } from './OcrEngine';
import { NlpService } from './NlpService';

const LOG_TAG = 'PureScanPipeline';

export interface PipelineInput {
  /** staging 中的页图（按顺序）。 */
  pages: DocPageMeta[];
  /** 已归档文档，用于发票号查重。 */
  existingDocs: ArchiveDoc[];
  /** 扫描入口的模式胶囊（发票/合同/证件）；仅在自动分类不可靠时作为提示。 */
  categoryHint?: DocCategory;
}

/** 处理进度回调（ArkTS 不允许带调用签名的 interface，用函数类型别名）。 */
export type PipelineProgress = (percent: number, label: string) => void;

export interface PipelineResult {
  draft: ScanDraft;
  /** OCR 是否真正执行成功（模拟器/低端设备可能不支持）。 */
  ocrOk: boolean;
  /** 给用户看的提示（OCR 不可用时引导手动填写）。 */
  notice: string;
}

/**
 * 端侧处理管道：图像 → OCR → 分类 → 字段抽取 → 查重 → 草稿。
 *
 * 性能目标（设计文档 3.3）：NPU 机型单页 ≤1.2s。为此：
 *  - 只对前 3 页做 OCR（多页合同的关键信息通常在首页）；
 *  - OCR 引擎进程内单例复用；
 *  - NLP 实体只在 OCR 成功且文本 ≥ 8 字时调用；
 *  - 全部失败也不阻塞用户：返回可手动编辑的草稿。
 */
export class ScanPipeline {
  private ocr: OcrEngine = new OcrEngine();
  private nlp: NlpService = new NlpService();
  private ocrSupported: boolean = OcrEngine.isSupported();

  static isOcrSupported(): boolean {
    return OcrEngine.isSupported();
  }

  async process(files: FileStore, input: PipelineInput, onProgress?: PipelineProgress): Promise<PipelineResult> {
    const pages = input.pages;
    const report = (percent: number, label: string): void => {
      if (onProgress) onProgress(percent, label);
    };

    if (pages.length === 0) {
      return ScanPipeline.emptyResult(input, '没有可处理的扫描页');
    }

    report(12, '正在校正页面');
    const texts: string[] = [];
    let ocrOk = false;
    const ocrLimit = Math.min(pages.length, 3);
    for (let i = 0; i < pages.length; i++) {
      if (i >= ocrLimit) break;
      const percent = 20 + Math.round((i / ocrLimit) * 45);
      report(percent, `正在端侧识别第 ${i + 1} / ${ocrLimit} 页`);
      try {
        const pixelMap = await files.decode(pages[i].imagePath);
        try {
          const outcome = await this.ocr.recognize(pixelMap);
          if (outcome.ok) {
            texts.push(outcome.text);
            ocrOk = true;
          }
        } finally {
          await pixelMap.release();
        }
      } catch (e) {
        hilog.warn(0x0001, LOG_TAG, 'page %{public}d decode failed: %{public}s', i,
          e instanceof Error ? e.message : JSON.stringify(e));
      }
    }

    report(72, '正在分类与抽取字段');
    const joinedText = texts.join('\n');
    const classification = classifyDocument(joinedText);
    let category: DocCategory = classification.category;
    // 用户已在扫描入口选了模式：自动分类置信度不高时尊重用户选择
    if (input.categoryHint && classification.confidence < 0.8) {
      category = input.categoryHint;
    }

    const hints = joinedText.length >= 8 ? await this.nlp.extractHints(joinedText) : undefined;
    const extracted = extractFields(joinedText, category, hints);
    report(90, '正在查重与归档准备');

    const duplicate = ScanPipeline.isDuplicate(extracted.invoiceNumber, input.existingDocs);
    const title = extracted.title || fallbackTitle(category, extracted.date);
    const draft: ScanDraft = {
      category: category,
      title: title,
      paperType: extracted.paperType,
      sealText: extracted.sealText,
      date: extracted.date || todayString(),
      amountCents: extracted.amountCents,
      expiryDate: extracted.expiryDate,
      fields: extracted.fields,
      ocrText: joinedText,
      pages: pages,
      duplicate: duplicate,
      lowConfidenceKey: extracted.lowConfidenceKey,
      source: 'scan'
    };
    report(100, '处理完成');
    return {
      draft: draft,
      ocrOk: ocrOk,
      notice: ocrOk ? '' : '当前设备未返回可识别的文字，可手动填写关键字段后保存'
    };
  }

  private static isDuplicate(invoiceNumber: string, existingDocs: ArchiveDoc[]): boolean {
    if (!invoiceNumber) return false;
    for (const doc of existingDocs) {
      if (doc.category !== 'invoice') continue;
      if (invoiceNumberOf(doc) === invoiceNumber) return true;
    }
    return false;
  }

  private static emptyResult(input: PipelineInput, notice: string): PipelineResult {
    const category: DocCategory = input.categoryHint ? input.categoryHint : 'other';
    const date = todayString();
    const draft: ScanDraft = {
      category: category,
      title: fallbackTitle(category, date),
      paperType: '扫描件',
      sealText: '端侧校正无水印',
      date: date,
      amountCents: 0,
      expiryDate: '',
      fields: [] as ExtractedField[],
      ocrText: '',
      pages: input.pages,
      duplicate: false,
      lowConfidenceKey: '',
      source: 'scan'
    };
    return { draft: draft, ocrOk: false, notice: notice };
  }

  async release(): Promise<void> {
    await this.ocr.release();
    await this.nlp.release();
  }
}
