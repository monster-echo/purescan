import { common } from '@kit.AbilityKit';
import { systemShare } from '@kit.ShareKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { fileUri } from '@kit.CoreFileKit';
import { promptAction } from '@kit.ArkUI';
import { AppConstants } from '../common/Constants';

/**
 * 分享 / 评分 / 反馈等轻量系统能力封装。
 *
 * 设计原则（设计文档 7.3）：导出文件绝不加水印，分享面板一律用系统原生，
 * 不做任何诱导分享/强制关注。
 */
export class ShareService {
  /** 系统分享一个沙箱文件（PDF / CSV / psbak）。 */
  static async shareFile(context: common.UIAbilityContext, absPath: string, title: string,
    text: string): Promise<boolean> {
    try {
      const uri = fileUri.getUriFromPath(absPath);
      const data = new systemShare.SharedData({ utd: 'general.file', uri: uri, title: title });
      if (text) {
        data.addRecord({ utd: 'general.plain-text', content: text });
      }
      await new systemShare.ShareController(data).show(context, {});
      return true;
    } catch (e) {
      promptAction.showToast({ message: '当前设备不支持系统分享' });
      return false;
    }
  }

  /** 同时分享 PDF 与 CSV（报销包）。 */
  static async shareFiles(context: common.UIAbilityContext, absPaths: string[], title: string,
    text: string): Promise<boolean> {
    if (absPaths.length === 0) return false;
    if (absPaths.length === 1) return ShareService.shareFile(context, absPaths[0], title, text);
    try {
      const records: systemShare.SharedRecord[] = absPaths.map((path: string, index: number): systemShare.SharedRecord => ({
        utd: 'general.file',
        uri: fileUri.getUriFromPath(path),
        title: `${title}-${index + 1}`
      }));
      const data = new systemShare.SharedData(records[0]);
      for (let i = 1; i < records.length; i++) {
        data.addRecord(records[i]);
      }
      if (text) data.addRecord({ utd: 'general.plain-text', content: text });
      await new systemShare.ShareController(data).show(context, {});
      return true;
    } catch (e) {
      promptAction.showToast({ message: '当前设备不支持系统分享' });
      return false;
    }
  }

  /** 应用市场评分（用户主动点击才触发）。 */
  static openStorePage(context: common.UIAbilityContext): void {
    context.startAbility({
      action: 'ohos.want.action.viewData',
      uri: AppConstants.STORE_URI
    }).catch(() => {
      promptAction.showToast({ message: '未找到应用市场，请先通过应用市场安装本应用' });
    });
  }

  /** 分享应用文案（无外链追踪参数）。 */
  static async shareApp(context: common.UIAbilityContext): Promise<void> {
    try {
      const data = new systemShare.SharedData({
        utd: 'general.plain-text',
        content: '净扫 PureScan：零广告、不上云的鸿蒙扫描管家。拍一下自动识别归档，月底一键出报销包。'
      });
      await new systemShare.ShareController(data).show(context, {});
    } catch (_e) {
      promptAction.showToast({ message: '当前设备不支持系统分享' });
    }
  }

  /** 把文本放进剪贴板（复制 OCR 全文 / 结构化字段）。 */
  static async copyText(text: string): Promise<void> {
    try {
      const data = pasteboard.createData('text/plain', text);
      await pasteboard.getSystemPasteboard().setData(data);
      promptAction.showToast({ message: '已复制' });
    } catch (e) {
      // 个别设备粘贴板权限受限：退回提示，不阻塞
      promptAction.showToast({ message: '复制失败，请手动选择文本' });
    }
  }
}
