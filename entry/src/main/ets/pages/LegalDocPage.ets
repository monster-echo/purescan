import { util } from '@kit.ArkTS';
import { AppStore } from '../services/AppStore';
import { PageShell } from '../components/PageShell';
import { NavHeader } from '../components/NavHeader';
import { AppConstants } from '../common/Constants';

/**
 * 法律文档阅读页：用户协议 / 隐私政策 / 会员服务协议。
 *
 * 合规要点：
 *  - 正文从 resources/rawfile/legal/{docType}.md 读取，与应用内其它法律文案同源，便于随版本更新；
 *  - 文档完全离线读取（rawfile 打包进 HAP），不发起任何网络请求，不埋点、不统计阅读行为；
 *  - 底部固定展示更新日期与应用名，满足应用市场对隐私政策可追溯版本的要求。
 */

/** Markdown 渲染块（只支持 # / ## / - / 空行 / 普通段落，法律文档刻意不用复杂语法）。 */
interface MdBlock {
  kind: string;
  text: string;
}

/** 路由参数：docType 决定读取哪一份法律文档。 */
interface LegalDocParams {
  docType: string;
}

@Entry
@ComponentV2
struct LegalDocPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local title: string = '隐私政策';
  @Local blocks: MdBlock[] = [];
  @Local loading: boolean = true;
  @Local errorText: string = '';

  private docType: string = 'privacy';

  aboutToAppear(): void {
    this.docType = this.resolveDocType();
    this.title = this.titleOf(this.docType);
    this.loadDoc();
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private resolveDocType(): string {
    try {
      const params = this.getUIContext().getRouter().getParams() as LegalDocParams | undefined;
      if (params && (params.docType === 'terms' || params.docType === 'membership' ||
        params.docType === 'privacy')) {
        return params.docType;
      }
    } catch (_e) {
      // 无路由参数（外部直达）时回落到隐私政策
    }
    return 'privacy';
  }

  private titleOf(docType: string): string {
    if (docType === 'terms') return '用户协议';
    if (docType === 'membership') return '会员服务协议';
    return '隐私政策';
  }

  /** 从 rawfile 同步读取文档并用 UTF-8 解码；失败时给出可重试的错误态。 */
  private loadDoc(): void {
    this.loading = true;
    this.errorText = '';
    try {
      const context = getContext(this);
      const bytes: Uint8Array = context.resourceManager.getRawFileContentSync(`legal/${this.docType}.md`);
      const markdown: string = util.TextDecoder.create('utf-8').decodeToString(bytes);
      this.blocks = this.parseMarkdown(markdown);
    } catch (_e) {
      this.blocks = [];
      this.errorText = '文档读取失败，请返回后重新进入本页';
    } finally {
      this.loading = false;
    }
  }

  /** 极简 Markdown 解析：一级标题 / 二级标题 / 列表项 / 空行 / 普通段落。 */
  private parseMarkdown(markdown: string): MdBlock[] {
    const blocks: MdBlock[] = [];
    let text: string = markdown;
    if (text.length > 0 && text.charCodeAt(0) === 0xFEFF) {
      text = text.substring(1);
    }
    const lines: string[] = text.split('\n');
    for (const rawLine of lines) {
      const line: string = rawLine.trim();
      if (line.length === 0) {
        blocks.push({ kind: 'blank', text: '' });
      } else if (line.startsWith('## ')) {
        blocks.push({ kind: 'h2', text: line.substring(3).trim() });
      } else if (line.startsWith('# ')) {
        blocks.push({ kind: 'h1', text: line.substring(2).trim() });
      } else if (line.startsWith('- ')) {
        blocks.push({ kind: 'li', text: line.substring(2).trim() });
      } else {
        blocks.push({ kind: 'p', text: line });
      }
    }
    return blocks;
  }

  @Builder
  backRow() {
    Row({ space: 2 }) {
      Image($r('app.media.ic_chevron_left'))
        .width(16)
        .height(16)
        .fillColor($r('app.color.text_primary'))
      Text('返回')
        .fontSize(14)
        .fontColor($r('app.color.text_primary'))
    }
    .width('100%')
    .height(44)
    .padding({ left: 12 })
    .alignItems(VerticalAlign.Center)
    .accessibilityText('返回上一页')
    .onClick(() => {
      this.getUIContext().getRouter().back();
    })
  }

  @Builder
  loadingView() {
    Column({ space: 8 }) {
      LoadingProgress()
        .width(28)
        .height(28)
        .color($r('app.color.text_muted'))
      Text('文档加载中…')
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  errorView() {
    Column({ space: 12 }) {
      SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
        .fontSize(28)
        .fontColor([$r('app.color.text_muted')])
      Text(this.errorText)
        .fontSize(13)
        .fontColor($r('app.color.text_secondary'))
        .textAlign(TextAlign.Center)
      Button('重新加载')
        .height(34)
        .fontSize(13)
        .fontColor($r('app.color.text_primary'))
        .backgroundColor($r('app.color.ctrl_fill'))
        .borderRadius(17)
        .padding({ left: 18, right: 18 })
        .onClick(() => {
          this.loadDoc();
        })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  docFooter() {
    Column() {
      Divider()
        .color($r('app.color.divider'))
      Text(`更新日期 ${AppConstants.POLICY_UPDATED_DATE} · 净扫 PureScan`)
        .fontSize(11)
        .fontColor($r('app.color.text_muted'))
        .width('100%')
        .textAlign(TextAlign.Center)
        .padding({ top: 10, bottom: 12 })
    }
    .width('100%')
  }

  build() {
    Stack() {
      PageShell({ breakpoint: this.store.currentBreakpoint }) {
        Column() {
          this.backRow()
          NavHeader({ title: this.title })

          if (this.loading) {
            this.loadingView()
          } else if (this.errorText.length > 0) {
            this.errorView()
          } else {
            Scroll() {
              Column() {
                ForEach(this.blocks, (block: MdBlock, index: number) => {
                  if (block.kind === 'h1') {
                    Text(block.text)
                      .fontSize(20)
                      .fontWeight(FontWeight.Bold)
                      .fontColor($r('app.color.text_primary'))
                      .width('100%')
                      .margin({ top: 4, bottom: 10 })
                  } else if (block.kind === 'h2') {
                    Text(block.text)
                      .fontSize(15)
                      .fontWeight(FontWeight.Bold)
                      .fontColor($r('app.color.text_primary'))
                      .width('100%')
                      .margin({ top: 18, bottom: 6 })
                  } else if (block.kind === 'li') {
                    Row({ space: 7 }) {
                      Text('·')
                        .fontSize(13)
                        .fontColor($r('app.color.text_muted'))
                      Text(block.text)
                        .fontSize(13)
                        .lineHeight(21)
                        .fontColor($r('app.color.text_secondary'))
                        .layoutWeight(1)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Top)
                    .margin({ top: 2 })
                  } else if (block.kind === 'blank') {
                    Row()
                      .width('100%')
                      .height(5)
                  } else {
                    Text(block.text)
                      .fontSize(13)
                      .lineHeight(21)
                      .fontColor($r('app.color.text_secondary'))
                      .width('100%')
                      .margin({ top: 2, bottom: 2 })
                  }
                }, (block: MdBlock, index: number) => `${index}_${block.kind}_${block.text}`)
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding({ left: 20, right: 20, top: 2, bottom: 16 })
            }
        .align(Alignment.Top)
            .width('100%')
            .layoutWeight(1)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
          }

          this.docFooter()
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
  }
}
