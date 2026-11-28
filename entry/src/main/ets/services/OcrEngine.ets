import { image } from '@kit.ImageKit';
import { textRecognition } from '@kit.CoreVisionKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

export interface OcrOutcome {
  /** 识别全文（按 OCR 行拼接，保留换行，供字段抽取按行解析）。 */
  text: string;
  /** 行数，用于结果页展示「识别到 N 行」。 */
  lineCount: number;
  ok: boolean;
  /** 失败原因（用于 UI 提示），成功时为空。 */
  error: string;
}

/**
 * 端侧 OCR 封装（Core Vision Kit）。
 *
 * 约束：
 *  - 只接受 RGBA_8888 的 PixelMap（ImageSource.createPixelMap 默认即 RGBA_8888）；
 *  - 引擎初始化成本高，进程内复用；页面销毁时调用 release()；
 *  - 识别完不保留 PixelMap 引用，多页连拍不会 OOM。
 */
export class OcrEngine {
  private inited: boolean = false;
  private initFailed: boolean = false;
  private static readonly LOG_TAG: string = 'PureScanOcr';

  /** 设备是否具备端侧文字识别能力。 */
  static isSupported(): boolean {
    try {
      return canIUse('SystemCapability.AI.OCR.TextRecognition');
    } catch (_e) {
      return false;
    }
  }

  private async ensureInit(): Promise<boolean> {
    if (this.inited) return true;
    if (this.initFailed) return false;
    try {
      const result = await textRecognition.init();
      this.inited = result;
      if (!result) this.initFailed = true;
      return result;
    } catch (e) {
      this.initFailed = true;
      hilog.warn(0x0001, OcrEngine.LOG_TAG, 'init failed: %{public}s',
        e instanceof Error ? e.message : JSON.stringify(e));
      return false;
    }
  }

  async recognize(pixelMap: image.PixelMap): Promise<OcrOutcome> {
    if (!OcrEngine.isSupported()) {
      return { text: '', lineCount: 0, ok: false, error: '当前设备不支持端侧文字识别' };
    }
    const ready = await this.ensureInit();
    if (!ready) {
      return { text: '', lineCount: 0, ok: false, error: '端侧文字识别引擎初始化失败' };
    }
    try {
      const visionInfo: textRecognition.VisionInfo = { pixelMap: pixelMap };
      const result = await textRecognition.recognizeText(visionInfo);
      const text = OcrEngine.flatten(result);
      return {
        text: text,
        lineCount: text.length > 0 ? text.split('\n').length : 0,
        ok: text.length > 0,
        error: text.length > 0 ? '' : '未识别到文字，请重拍或手动填写'
      };
    } catch (e) {
      hilog.warn(0x0001, OcrEngine.LOG_TAG, 'recognize failed: %{public}s',
        e instanceof Error ? e.message : JSON.stringify(e));
      return { text: '', lineCount: 0, ok: false, error: '文字识别失败，请重试' };
    }
  }

  /** 优先用行级结构还原换行；老版本没有 blocks 时退回 value。 */
  private static flatten(result: textRecognition.TextRecognitionResult): string {
    if (!result) return '';
    if (result.blocks && result.blocks.length > 0) {
      const lines: string[] = [];
      for (const block of result.blocks) {
        if (block.lines && block.lines.length > 0) {
          for (const line of block.lines) {
            const value = (line.value || '').trim();
            if (value.length > 0) lines.push(value);
          }
        } else if (block.value) {
          lines.push(block.value.trim());
        }
      }
      if (lines.length > 0) return lines.join('\n');
    }
    return (result.value || '').trim();
  }

  async release(): Promise<void> {
    if (!this.inited) return;
    try {
      await textRecognition.release();
    } catch (_e) {
      // ignore
    }
    this.inited = false;
  }
}
