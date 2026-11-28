import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { util } from '@kit.ArkTS';
import { AppConstants } from '../common/Constants';
import { DocPageMeta, PageFilter } from '../logic/Model';

const LOG_TAG = 'PureScanFiles';

export interface StorageUsage {
  docsBytes: number;
  thumbsBytes: number;
  vaultBytes: number;
  exportsBytes: number;
  cacheBytes: number;
  totalBytes: number;
}

/**
 * 沙箱文件管理。
 *
 * 目录规划（与《需求与设计文档》6.5 一致）：
 *   docs/{docId}/page_{n}.jpg      归档扫描件（JPEG q85，长边 ≤ 3000px）
 *   thumbs/{docId}/thumb_{n}.jpg   列表缩略图（长边 400px）
 *   vault/{docId}/page_{n}.enc     保险箱密文（不落明文缩略图）
 *   staging/{sessionId}/*.jpg      扫描/导入中的临时页，保存或放弃后清理
 *   exports/                       导出的 PDF / CSV / 备份包
 *
 * 外部 URI（相册 / 文件选择器）一律「读进内存后立即写入沙箱」，
 * 不持久化外部授权，也不保留任何外部引用。
 */
export class FileStore {
  private ctx: common.UIAbilityContext | null = null;

  init(context: common.UIAbilityContext): void {
    this.ctx = context;
    for (const dir of ['docs', 'thumbs', 'vault', 'exports', 'staging']) {
      this.ensureDir(this.abs(dir));
    }
  }

  private requireCtx(): common.UIAbilityContext {
    if (!this.ctx) throw new Error('FileStore 尚未 init');
    return this.ctx;
  }

  /** 相对沙箱路径 → 绝对路径。 */
  abs(rel: string): string {
    return `${this.requireCtx().filesDir}/${rel.replace(/^\/+/, '')}`;
  }

  /** 绝对路径 → 相对沙箱路径（落库统一存相对路径，换机/容器路径变化不影响）。 */
  rel(absPath: string): string {
    const root = this.requireCtx().filesDir;
    return absPath.startsWith(root) ? absPath.substring(root.length).replace(/^\/+/, '') : absPath;
  }

  ensureDir(absPath: string): void {
    try {
      if (!fs.accessSync(absPath)) {
        fs.mkdirSync(absPath, true);
      }
    } catch (_e) {
      try {
        fs.mkdirSync(absPath, true);
      } catch (e) {
        hilog.warn(0x0001, LOG_TAG, 'mkdir failed %{public}s', JSON.stringify(e));
      }
    }
  }

  exists(relPath: string): boolean {
    try {
      return fs.accessSync(this.abs(relPath));
    } catch (_e) {
      return false;
    }
  }

  writeBytes(relPath: string, bytes: Uint8Array): void {
    const path = this.abs(relPath);
    const slash = path.lastIndexOf('/');
    if (slash > 0) this.ensureDir(path.substring(0, slash));
    const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
    try {
      fs.writeSync(file.fd, bytes.buffer);
    } finally {
      fs.closeSync(file);
    }
  }

  writeText(relPath: string, text: string): void {
    this.writeBytes(relPath, new util.TextEncoder().encodeInto(text));
  }

  readBytes(relPath: string): Uint8Array {
    const stat = fs.statSync(this.abs(relPath));
    const file = fs.openSync(this.abs(relPath), fs.OpenMode.READ_ONLY);
    try {
      const buffer = new ArrayBuffer(stat.size);
      fs.readSync(file.fd, buffer);
      return new Uint8Array(buffer);
    } finally {
      fs.closeSync(file);
    }
  }

  readText(relPath: string): string {
    return util.TextDecoder.create('utf-8').decodeToString(this.readBytes(relPath));
  }

  deleteFile(relPath: string): void {
    try {
      const path = this.abs(relPath);
      if (fs.accessSync(path)) fs.unlinkSync(path);
    } catch (_e) {
      // ignore
    }
  }

  deleteDirRecursive(absPath: string): void {
    try {
      if (!fs.accessSync(absPath)) return;
      const entries = fs.listFileSync(absPath);
      for (const name of entries) {
        const child = `${absPath}/${name}`;
        if (fs.statSync(child).isDirectory()) {
          this.deleteDirRecursive(child);
        } else {
          fs.unlinkSync(child);
        }
      }
      fs.rmdirSync(absPath);
    } catch (_e) {
      // ignore
    }
  }

  /** 读取外部 URI（相册 / 文件选择器 / 相机结果）到内存。 */
  async readUriBytes(uri: string): Promise<Uint8Array> {
    const file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
    try {
      const stat = fs.statSync(file.fd);
      const buffer = new ArrayBuffer(stat.size);
      let read = 0;
      while (read < stat.size) {
        const chunk = fs.readSync(file.fd, buffer, { offset: read, length: stat.size - read });
        if (chunk <= 0) break;
        read += chunk;
      }
      return new Uint8Array(buffer.slice(0, read));
    } finally {
      fs.closeSync(file);
    }
  }

  /** 从 rawfile 读取内置演示扫描件。 */
  readRawfile(name: string): Uint8Array {
    const ctx = this.requireCtx();
    return ctx.resourceManager.getRawFileContentSync(name);
  }

  /** 解码为 PixelMap。 */
  async decode(relPath: string): Promise<image.PixelMap> {
    const bytes = this.readBytes(relPath);
    const source = image.createImageSource(bytes.buffer);
    try {
      return await source.createPixelMap();
    } finally {
      source.release().catch(() => {});
    }
  }

  /** PixelMap → JPEG 字节（长边限制 + 质量）。 */
  async encodeJpeg(pixelMap: image.PixelMap, maxEdge: number, quality: number): Promise<Uint8Array> {
    const info = await pixelMap.getImageInfo();
    let target: image.PixelMap = pixelMap;
    const longEdge = Math.max(info.size.width, info.size.height);
    if (longEdge > maxEdge) {
      // SDK 的 PixelMap.scale 是原地缩放（返回 Promise<void>），先克隆再缩放，
      // 避免改到调用方持有的页图（保险箱解密后的 PixelMap 会被缓存复用）。
      target = await pixelMap.clone();
      const scale = maxEdge / longEdge;
      await target.scale(scale, scale);
    }
    const packer = image.createImagePacker();
    try {
      const buffer = await packer.packing(target, { format: 'image/jpeg', quality: quality });
      return new Uint8Array(buffer);
    } finally {
      await packer.release();
      if (target !== pixelMap) await target.release();
    }
  }

  /** 由图片字节生成归档页 + 缩略图，返回可直接入库的元数据。 */
  async savePageFromBytes(docId: string, pageIndex: number, bytes: Uint8Array,
    filter: PageFilter = 'enhance'): Promise<DocPageMeta> {
    const source = image.createImageSource(bytes.buffer);
    let width = 0;
    let height = 0;
    let pixelMap: image.PixelMap | null = null;
    try {
      const info = await source.getImageInfo();
      width = info.size.width;
      height = info.size.height;
      pixelMap = await source.createPixelMap();
    } finally {
      source.release().catch(() => {});
    }
    try {
      const pageBytes = await this.encodeJpeg(pixelMap, AppConstants.PAGE_MAX_EDGE, AppConstants.PAGE_JPEG_QUALITY);
      const thumbBytes = await this.encodeJpeg(pixelMap, AppConstants.THUMB_MAX_EDGE, 78);
      const imagePath = `docs/${docId}/page_${pageIndex}.jpg`;
      const thumbPath = `thumbs/${docId}/thumb_${pageIndex}.jpg`;
      this.writeBytes(imagePath, pageBytes);
      this.writeBytes(thumbPath, thumbBytes);
      return { index: pageIndex, imagePath: imagePath, thumbPath: thumbPath, filter: filter, width: width, height: height };
    } finally {
      if (pixelMap) await pixelMap.release();
    }
  }

  /** 外部 URI → 直接复制字节生成归档页（DocumentScanner 返回的 jpg 走这条）。 */
  async savePageFromUri(docId: string, pageIndex: number, uri: string,
    filter: PageFilter = 'enhance'): Promise<DocPageMeta> {
    const bytes = await this.readUriBytes(uri);
    return this.savePageFromBytes(docId, pageIndex, bytes, filter);
  }

  /** 内置演示件 → 归档页。 */
  async saveDemoPage(docId: string, pageIndex: number, rawName: string): Promise<DocPageMeta> {
    const bytes = this.readRawfile(`demo/${rawName}`);
    return this.savePageFromBytes(docId, pageIndex, bytes, 'enhance');
  }

  /** 临时页（扫描结果先落 staging，保存时才转为正式归档）。 */
  async saveStaging(sessionId: string, pageIndex: number, bytes: Uint8Array): Promise<string> {
    const rel = `staging/${sessionId}/page_${pageIndex}.jpg`;
    const source = image.createImageSource(bytes.buffer);
    try {
      const pixelMap = await source.createPixelMap();
      try {
        const pageBytes = await this.encodeJpeg(pixelMap, AppConstants.PAGE_MAX_EDGE, AppConstants.PAGE_JPEG_QUALITY);
        this.writeBytes(rel, pageBytes);
        return rel;
      } finally {
        await pixelMap.release();
      }
    } finally {
      source.release().catch(() => {});
    }
  }

  clearStaging(sessionId: string): void {
    this.deleteDirRecursive(this.abs(`staging/${sessionId}`));
  }

  /**
   * 清理全部 staging 目录。
   * 扫描/导入中途进程被杀会留下孤儿 staging；下次启动时统一回收（这些页从未归档，删除无副作用）。
   */
  clearAllStaging(): void {
    const dir = this.abs('staging');
    try {
      if (!fs.accessSync(dir)) return;
      const entries = fs.listFileSync(dir);
      for (const name of entries) {
        this.deleteDirRecursive(`${dir}/${name}`);
      }
    } catch (_e) {
      // ignore
    }
  }

  /** 正式归档：把 staging 页转存到 docs/，并生成缩略图。 */
  async promoteStaging(docId: string, pageIndex: number, stagingRel: string,
    filter: PageFilter): Promise<DocPageMeta> {
    const bytes = this.readBytes(stagingRel);
    return this.savePageFromBytes(docId, pageIndex, bytes, filter);
  }

  /** 删除文档的全部图片（含缩略图与保险箱密文）。 */
  deleteDocImages(docId: string): void {
    this.deleteDirRecursive(this.abs(`docs/${docId}`));
    this.deleteDirRecursive(this.abs(`thumbs/${docId}`));
    this.deleteDirRecursive(this.abs(`vault/${docId}`));
  }

  exportsDirAbs(): string {
    return this.abs('exports');
  }

  newExportRel(fileName: string): string {
    return `exports/${fileName}`;
  }

  /** 备份/导入用的临时目录。 */
  newTempDir(name: string): string {
    const path = `${this.requireCtx().cacheDir}/${name}`;
    this.ensureDir(path);
    return path;
  }

  dirBytes(absDir: string): number {
    let total = 0;
    try {
      if (!fs.accessSync(absDir)) return 0;
      const entries = fs.listFileSync(absDir);
      for (const name of entries) {
        const child = `${absDir}/${name}`;
        const stat = fs.statSync(child);
        if (stat.isDirectory()) {
          total += this.dirBytes(child);
        } else {
          total += stat.size;
        }
      }
    } catch (_e) {
      // ignore
    }
    return total;
  }

  storageUsage(): StorageUsage {
    const docsBytes = this.dirBytes(this.abs('docs'));
    const thumbsBytes = this.dirBytes(this.abs('thumbs'));
    const vaultBytes = this.dirBytes(this.abs('vault'));
    const exportsBytes = this.dirBytes(this.abs('exports'));
    const cacheBytes = this.dirBytes(this.requireCtx().cacheDir);
    return {
      docsBytes, thumbsBytes, vaultBytes, exportsBytes, cacheBytes,
      totalBytes: docsBytes + thumbsBytes + vaultBytes + exportsBytes
    };
  }

  /** 清空缓存目录（不动归档与保险箱）。 */
  clearCache(): void {
    try {
      const cacheDir = this.requireCtx().cacheDir;
      const entries = fs.listFileSync(cacheDir);
      for (const name of entries) {
        this.deleteDirRecursive(`${cacheDir}/${name}`);
      }
    } catch (_e) {
      // ignore
    }
  }

  /** 「抹除全部本地数据」：文档、缩略图、保险箱、导出包全清，仅保留应用本体。 */
  wipeAll(): void {
    for (const dir of ['docs', 'thumbs', 'vault', 'exports', 'staging']) {
      this.deleteDirRecursive(this.abs(dir));
      this.ensureDir(this.abs(dir));
    }
    this.clearCache();
    hilog.info(0x0001, LOG_TAG, 'all local files wiped');
  }
}
