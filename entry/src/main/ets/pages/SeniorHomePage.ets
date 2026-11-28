import { promptAction } from '@kit.ArkUI';
import { textToSpeech } from '@kit.CoreSpeechKit';
import { AppStore } from '../services/AppStore';
import { ArchiveDoc } from '../logic/Model';

/**
 * 长辈模式首页（设计文档 P18 / 适老化：仅保留 扫描 / 找文件 / 朗读 三大按钮）。
 *
 * 合规与无障碍要点：
 *  - 全部字号使用 fp，跟随系统字体缩放；正文对比度满足 ≥4.5:1；
 *  - 每个按钮都有 accessibilityText，屏幕朗读可完整读出用途；
 *  - 朗读使用 Core Speech Kit 离线 TTS（online=1 才是离线模式），能力不支持时明确提示；
 *  - 朗读不读取保险箱内文档，避免未解锁的证件内容被外放。
 */
@Entry
@ComponentV2
struct SeniorHomePage {
  @Local store: AppStore = AppStore.getInstance();
  @Local speaking: boolean = false;
  @Local lastDocTitle: string = '';

  private ttsEngine: textToSpeech.TextToSpeechEngine | null = null;
  /** 用估算时长兜底复位「正在朗读」状态（Core Speech Kit 的回调接口在不同版本间签名有差异）。 */
  private speakTimer: number = -1;
  /** 引擎创建中的互斥标记，避免连续点击创建出多个 TTS 实例。 */
  private creatingEngine: boolean = false;

  aboutToAppear(): void {
    this.refreshLastDoc();
  }

  onPageShow(): void {
    this.refreshLastDoc();
  }

  onPageHide(): void {
    this.stopSpeak();
  }

  /** 长辈模式下屏蔽系统返回手势，避免误退出到普通界面；退出只走底部大按钮。 */
  onBackPress(): boolean {
    promptAction.showToast({ message: '如需退出长辈模式，请点击底部「退出长辈模式」' });
    return true;
  }

  aboutToDisappear(): void {
    this.stopSpeak();
    if (this.ttsEngine) {
      try {
        this.ttsEngine.shutdown();
      } catch (_e) {
        // 引擎已释放或系统不支持时忽略
      }
      this.ttsEngine = null;
    }
  }

  /** 最近一份可朗读文档：跳过保险箱密文，只读普通归档的 OCR 全文。 */
  private findReadableDoc(): ArchiveDoc | null {
    const found = this.store.docs.find((doc: ArchiveDoc) =>
      !doc.inVault && doc.ocrText.trim().length > 0);
    return found ? found : null;
  }

  private refreshLastDoc(): void {
    const doc = this.findReadableDoc();
    this.lastDocTitle = doc ? doc.title : '';
    if (this.speaking && !doc) {
      this.speaking = false;
    }
  }

  private clearSpeakTimer(): void {
    if (this.speakTimer >= 0) {
      clearTimeout(this.speakTimer);
      this.speakTimer = -1;
    }
  }

  private stopSpeak(): void {
    this.clearSpeakTimer();
    if (this.ttsEngine) {
      try {
        this.ttsEngine.stop();
      } catch (_e) {
        // stop 失败不影响退出
      }
    }
    this.speaking = false;
  }

  /** 兼容不同系统版本的离线参数约定：优先按设计参数创建，失败后回落到官方推荐音色。 */
  private async createEngineCompat(): Promise<textToSpeech.TextToSpeechEngine> {
    const first: textToSpeech.CreateEngineParams = {
      language: 'zh-CN',
      person: 1,
      online: 0
    };
    try {
      return await textToSpeech.createEngine(first);
    } catch (_e) {
      // 官方 API 参考：online = 1 表示离线，中文推荐音色为 13（聆小珊）
      const fallback: textToSpeech.CreateEngineParams = {
        language: 'zh-CN',
        person: 13,
        online: 1
      };
      return await textToSpeech.createEngine(fallback);
    }
  }

  private async ensureEngine(): Promise<textToSpeech.TextToSpeechEngine> {
    const cached: textToSpeech.TextToSpeechEngine | null = this.ttsEngine;
    if (cached) return cached;
    const engine: textToSpeech.TextToSpeechEngine = await this.createEngineCompat();
    this.ttsEngine = engine;
    return engine;
  }

  /**
   * 朗读最近一份文档；再次点击则停止朗读。
   * 说明：只依赖 createEngine / speak / stop 三个稳定接口，不注册 SpeakListener，
   * 避免不同系统版本的回调签名差异导致编译或运行问题；播报状态用估算时长兜底复位。
   */
  private async speakLatest(): Promise<void> {
    if (this.speaking) {
      this.stopSpeak();
      promptAction.showToast({ message: '已停止朗读' });
      return;
    }
    if (!canIUse('SystemCapability.AI.TextToSpeech')) {
      promptAction.showToast({ message: '当前设备不支持离线朗读' });
      return;
    }
    const doc = this.findReadableDoc();
    if (!doc) {
      promptAction.showToast({ message: '还没有可朗读的文档，请先扫描一份' });
      return;
    }
    const rawText: string = doc.ocrText.trim().length > 0 ? doc.ocrText.trim() : doc.title;
    // speak 单次文本上限 10000 字；长辈朗读截取前 1500 字，避免一开口停不下来
    const content: string = rawText.length > 1500 ? rawText.substring(0, 1500) : rawText;
    if (this.creatingEngine) return;
    this.creatingEngine = true;
    try {
      const engine = await this.ensureEngine();
      this.creatingEngine = false;
      if (engine.isBusy()) {
        engine.stop();
      }
      const speakParams: textToSpeech.SpeakParams = {
        requestId: `purescan_read_${Date.now()}`,
        extraParams: {
          'speed': 0.9,
          'volume': 1.5,
          'pitch': 1.0,
          'languageContext': 'zh-CN',
          'audioType': 'pcm',
          'playType': 1,
          'queueMode': 1
        }
      };
      engine.speak(content, speakParams);
      this.speaking = true;
      this.lastDocTitle = doc.title;
      this.clearSpeakTimer();
      const estimate: number = Math.min(600000, Math.max(8000, content.length * 260));
      this.speakTimer = setTimeout(() => {
        this.speakTimer = -1;
        this.speaking = false;
      }, estimate);
      promptAction.showToast({ message: `正在朗读《${doc.title}》` });
    } catch (_e) {
      this.creatingEngine = false;
      this.speaking = false;
      promptAction.showToast({ message: '朗读失败，当前设备可能未安装离线语音包' });
    }
  }

  private openScan(): void {
    this.stopSpeak();
    this.getUIContext().getRouter().pushUrl({ url: 'pages/ScanPage' }).catch(() => {
      promptAction.showToast({ message: '页面暂时无法打开，请稍后重试' });
    });
  }

  private openLibrary(): void {
    this.stopSpeak();
    // 回到上一层的文档库（Index）并提示如何关闭长辈模式，避免 push 出重复的 Index 页面
    promptAction.showToast({ message: '已回到文件列表，可在「设置 - 通用」关闭长辈模式' });
    this.getUIContext().getRouter().back();
  }

  private exitSeniorMode(): void {
    this.stopSpeak();
    if (this.ttsEngine) {
      try {
        this.ttsEngine.shutdown();
      } catch (_e) {
        // ignore
      }
      this.ttsEngine = null;
    }
    this.store.updateSettings({ seniorMode: false }).then(() => {
      promptAction.showToast({ message: '已退出长辈模式' });
      this.getUIContext().getRouter().back();
    }).catch(() => {
      promptAction.showToast({ message: '退出长辈模式失败，请重试' });
    });
  }

  @Builder
  bigButton(label: string, hint: string, onTap: () => void) {
    Column({ space: 4 }) {
      Text(label)
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .textAlign(TextAlign.Center)
      Text(hint)
        .fontSize(13)
        .fontColor($r('app.color.text_secondary'))
        .textAlign(TextAlign.Center)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(72)
    .justifyContent(FlexAlign.Center)
    .borderRadius(18)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 0.5, color: $r('app.color.divider') })
    .accessibilityText(`${label}，${hint}`)
    .onClick(() => onTap())
  }

  build() {
    Row() {
      Column() {
        Scroll() {
          Column({ space: 16 }) {
            Column({ space: 4 }) {
              Text('净扫')
                .fontSize(44)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.text_primary'))
              Text('长辈模式 · 三个按钮就够用')
                .fontSize(15)
                .fontColor($r('app.color.text_secondary'))
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding({ top: 28, bottom: 8 })

            this.bigButton('扫描文档', '拍纸质文件，自动裁边变清晰', () => {
              this.openScan();
            })
            this.bigButton('找文件', '打开全部文件列表', () => {
              this.openLibrary();
            })
            this.bigButton(this.speaking ? '停止朗读' : '朗读文档',
              this.lastDocTitle.length > 0 ? `最近一份：${this.lastDocTitle}` : '先扫描一份文档再来朗读',
              () => {
                this.speakLatest();
              })

            Text('提示：朗读功能需要设备支持离线语音合成，不支持时会给出提示。')
              .fontSize(12)
              .lineHeight(18)
              .fontColor($r('app.color.text_muted'))
              .width('100%')
              .padding({ top: 4 })
          }
          .width('100%')
          .padding({ left: 24, right: 24, bottom: 12 })
          .alignItems(HorizontalAlign.Start)
        }
      .align(Alignment.Top)
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        Column() {
          Button('退出长辈模式')
            .width('100%')
            .height(52)
            .fontSize(16)
            .fontColor($r('app.color.text_primary'))
            .backgroundColor($r('app.color.ctrl_fill'))
            .borderRadius(26)
            .accessibilityText('退出长辈模式，回到普通界面')
            .onClick(() => {
              this.exitSeniorMode();
            })
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: 8, bottom: 20 })
      }
      .width('100%')
      .height('100%')
      .constraintSize({ maxWidth: 560 })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor($r('app.color.bg_primary'))
  }
}
