import { PageFilter } from '../logic/Model';

/**
 * 预览滤镜（纯显示层）。
 *
 * 归档文件本身保存的是系统文档扫描控件输出的增强图（去阴影 + 透视校正），
 * 这里的「增强 / 黑白 / 灰度 / 原图」只是详情预览时的 4×5 颜色矩阵，
 * 不重新编码文件，所以切换零 IO、即时生效。
 */
export class ImageColorFilters {
  private static identity(): number[] {
    return [
      1, 0, 0, 0, 0,
      0, 1, 0, 0, 0,
      0, 0, 1, 0, 0,
      0, 0, 0, 1, 0
    ];
  }

  /** 灰度（Rec.709 亮度权重）。 */
  private static grayscale(contrast: number, brightness: number): number[] {
    const r = 0.2126;
    const g = 0.7152;
    const b = 0.0722;
    return [
      r * contrast, g * contrast, b * contrast, 0, brightness,
      r * contrast, g * contrast, b * contrast, 0, brightness,
      r * contrast, g * contrast, b * contrast, 0, brightness,
      0, 0, 0, 1, 0
    ];
  }

  static forFilter(filter: PageFilter): number[] {
    if (filter === 'bw') {
      return ImageColorFilters.grayscale(1.55, -0.08);
    }
    if (filter === 'gray') {
      return ImageColorFilters.grayscale(1.1, 0);
    }
    if (filter === 'original') {
      return ImageColorFilters.identity();
    }
    // enhance：轻微提对比 + 提饱和，更接近「票据白底清晰」的观感
    return [
      1.06, 0, 0, 0, -0.03,
      0, 1.06, 0, 0, -0.03,
      0, 0, 1.06, 0, -0.03,
      0, 0, 0, 1, 0
    ];
  }

  static labelOf(filter: PageFilter): string {
    if (filter === 'bw') return '黑白';
    if (filter === 'gray') return '灰度';
    if (filter === 'original') return '原图';
    return '增强';
  }

  static all(): PageFilter[] {
    return ['enhance', 'bw', 'gray', 'original'];
  }
}
