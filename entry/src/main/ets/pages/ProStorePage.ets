import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { AppStore } from '../services/AppStore';
import { DEFAULT_IAP_PRODUCTS, IapCatalog, IapProduct, IapService } from '../services/IapService';
import { PageShell } from '../components/PageShell';
import { NavHeader } from '../components/NavHeader';
import { HdsGroup } from '../components/HdsGroup';
import { SubHeader } from '../components/SubHeader';
import { PRO_BENEFITS, BenefitRow } from '../common/Constants';
import { ProTier } from '../logic/Model';

/**
 * 净扫 Pro 购买页（设计文档 5.4 分组 1、7.1 定价方案、7.2 免费/付费边界）。
 *
 * 合规要点：
 *  - 价格文案必须来自 IapService.queryProducts 的 priceText；未同步应用市场时只展示本地占位价，
 *    并明确标注「价格以收银台为准」，不虚构折扣；
 *  - 年度会员是 NONRENEWABLE（一次性年付），页面明确「不自动续费」，不做连续包月/自动扣费；
 *  - 恢复购买统一走 IapService.restorePurchases，由华为应用市场查询当前华为账号的订单；
 *  - 模拟器 / PC 等无 IAP Kit 环境提供演示解锁回退（仅本机生效、不扣费），方便 UI 验收，
 *    正式设备上 IapService.isSupported() 为 true，永远走华为收银台。
 */

@Entry
@ComponentV2
struct ProStorePage {
  @Local store: AppStore = AppStore.getInstance();
  @Local selectedPlan: number = 0;
  @Local priceLifetime: string = DEFAULT_IAP_PRODUCTS[0].priceText;
  @Local priceAnnual: string = DEFAULT_IAP_PRODUCTS[1].priceText;
  @Local fromStore: boolean = false;
  @Local purchasing: boolean = false;

  private lifetimeProduct: IapProduct = DEFAULT_IAP_PRODUCTS[0];
  private annualProduct: IapProduct = DEFAULT_IAP_PRODUCTS[1];

  aboutToAppear(): void {
    this.loadCatalog();
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private abilityContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  /** 同步应用市场商品与真实价格；失败时保留本地占位价并标注以收银台为准。 */
  private async loadCatalog(): Promise<void> {
    try {
      const catalog: IapCatalog = await IapService.queryProducts(this.abilityContext());
      this.fromStore = catalog.fromStore;
      const lifetime = catalog.items.find((item: IapProduct) => item.tier === 'pro_lifetime');
      if (lifetime) {
        this.lifetimeProduct = lifetime;
        this.priceLifetime = lifetime.priceText;
      }
      const annual = catalog.items.find((item: IapProduct) => item.tier === 'pro_annual');
      if (annual) {
        this.annualProduct = annual;
        this.priceAnnual = annual.priceText;
      }
    } catch (_e) {
      // 查询失败：保持本地占位价，下方会显示「价格以收银台为准」
    }
  }

  /**
   * 写入 Pro 权益并强制一次设置整体替换：
   * AppSettings 是普通 interface，applyProTier 里的字段级修改不会被 @Trace 观察，
   * 额外走一次 updateSettings 让设置页 / 首页读取 store.settings 的组件即时刷新。
   */
  private async applyTierAndRefresh(tier: ProTier): Promise<void> {
    await this.store.applyProTier(tier);
    await this.store.updateSettings({ proTier: tier });
  }

  private selectedProduct(): IapProduct {
    return this.selectedPlan === 0 ? this.lifetimeProduct : this.annualProduct;
  }

  private isPro(): boolean {
    return this.store.isPro();
  }

  private unlockButtonText(): string {
    if (this.isPro()) return `已解锁 · ${this.store.proLabel()}`;
    return this.purchasing ? '正在拉起收银台…' : '立即解锁';
  }

  /** 立即解锁：正式环境走华为 IAP；无 IAP 环境走演示回退，仅在本机写入 Pro 权益。 */
  private async unlock(): Promise<void> {
    if (this.purchasing) return;
    if (this.isPro()) {
      promptAction.showToast({ message: `已解锁「${this.store.proLabel()}」，无需重复购买` });
      return;
    }
    const product: IapProduct = this.selectedProduct();
    this.purchasing = true;
    try {
      if (!IapService.isSupported()) {
        // 演示回退：仅用于模拟器 / PC 等无 IAP Kit 的验收环境，不扣费、只改本机偏好。
        await this.applyTierAndRefresh(product.tier);
        promptAction.showToast({ message: '当前设备不支持应用内购买，已按演示模式解锁（模拟器/PC 环境，不扣费、仅本机生效）' });
        this.getUIContext().getRouter().back();
        return;
      }
      const result = await IapService.purchase(this.abilityContext(), product);
      if (result.success) {
        await this.applyTierAndRefresh(result.tier);
        promptAction.showToast({ message: result.message });
        this.getUIContext().getRouter().back();
      } else {
        promptAction.showToast({ message: result.message });
      }
    } catch (_e) {
      promptAction.showToast({ message: '支付流程异常，请稍后重试' });
    } finally {
      this.purchasing = false;
    }
  }

  /** 恢复购买：按终身 / 年卡两类商品分别查询当前华为账号的历史订单。 */
  private async restore(): Promise<void> {
    if (this.purchasing) return;
    this.purchasing = true;
    try {
      const result = await IapService.restorePurchases(this.abilityContext(),
        this.store.settings.proTier, this.store.settings.proExpireAt);
      if (result.success) {
        await this.applyTierAndRefresh(result.tier);
        promptAction.showToast({ message: result.message });
        this.getUIContext().getRouter().back();
      } else {
        promptAction.showToast({ message: result.message });
      }
    } catch (_e) {
      promptAction.showToast({ message: '恢复购买失败，请稍后重试' });
    } finally {
      this.purchasing = false;
    }
  }

  private openMembershipDoc(): void {
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/LegalDocPage',
      params: { docType: 'membership' }
    });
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
  hero() {
    Column({ space: 8 }) {
      Column() {
        SymbolGlyph($r('sys.symbol.crown_fill'))
          .fontSize(34)
          .fontColor([$r('app.color.accent_gold')])
      }
      .width(72)
      .height(72)
      .borderRadius(22)
      .backgroundColor($r('app.color.bg_card'))
      .border({ width: 0.5, color: $r('app.color.divider') })
      .justifyContent(FlexAlign.Center)

      Text('净扫 Pro')
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))

      Text('零广告 · 无水印 · 100% 端侧处理，数据不上云')
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
        .textAlign(TextAlign.Center)

      if (this.isPro()) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
            .fontSize(14)
            .fontColor([$r('app.color.semantic_ok')])
          Text(`已解锁 · ${this.store.proLabel()}`)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
        }
        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        .borderRadius(12)
        .backgroundColor($r('app.color.fill_subtle'))
      }
    }
    .width('100%')
    .padding({ top: 12, bottom: 4 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  benefitHeader() {
    Row() {
      Text('功能权益')
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
        .layoutWeight(1)
      Text('免费版')
        .fontSize(11)
        .fontColor($r('app.color.text_muted'))
        .width(108)
        .textAlign(TextAlign.Center)
      Text('Pro')
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.brand_primary'))
        .width(80)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  benefitRow(item: BenefitRow, showDivider: boolean) {
    Column() {
      Row() {
        Text(item.title)
          .fontSize(13)
          .fontColor($r('app.color.text_primary'))
          .layoutWeight(1)
          .maxLines(3)
        Text(item.free)
          .fontSize(11)
          .fontColor($r('app.color.text_secondary'))
          .width(108)
          .textAlign(TextAlign.Center)
          .maxLines(3)
        Text(item.pro)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .width(80)
          .textAlign(TextAlign.Center)
          .maxLines(3)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      if (showDivider) {
        Divider()
          .color($r('app.color.divider'))
          .margin({ left: 16, right: 16 })
      }
    }
    .width('100%')
  }

  @Builder
  planCard(index: number, title: string, price: string, badge: string, desc: string) {
    Column({ space: 5 }) {
      Row() {
        Text(title)
          .fontSize(13)
          .fontColor($r('app.color.text_secondary'))
        Blank()
        Text(badge)
          .fontSize(9)
          .fontColor($r('app.color.brand_primary'))
          .padding({ left: 5, right: 5, top: 2, bottom: 2 })
          .borderRadius(5)
          .backgroundColor($r('app.color.brand_tint'))
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(price)
        .fontSize(26)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .width('100%')

      Text(desc)
        .fontSize(10)
        .lineHeight(15)
        .fontColor($r('app.color.text_muted'))
        .maxLines(2)
        .width('100%')
    }
    .layoutWeight(1)
    .padding(14)
    .borderRadius(16)
    .backgroundColor($r('app.color.bg_card'))
    .border({
      width: this.selectedPlan === index ? 1.5 : 0.5,
      color: this.selectedPlan === index
        ? $r('app.color.brand_primary') : $r('app.color.divider')
    })
    .onClick(() => {
      this.selectedPlan = index;
    })
    .accessibilityText(`选择${title}，价格${price}`)
  }

  @Builder
  bottomBar() {
    Column({ space: 10 }) {
      Divider()
        .color($r('app.color.divider'))

      Button(this.unlockButtonText())
        .width('100%')
        .height(48)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.isPro() ? $r('app.color.text_muted') : $r('app.color.brand_on'))
        .backgroundColor(this.isPro() ? $r('app.color.fill_strong') : $r('app.color.brand_primary'))
        .borderRadius(24)
        .enabled(!this.isPro() && !this.purchasing)
        .accessibilityText('立即解锁净扫 Pro')
        .onClick(() => {
          this.unlock();
        })

      Row({ space: 10 }) {
        Text('恢复购买')
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
          .padding({ left: 6, right: 6, top: 4, bottom: 4 })
          .onClick(() => {
            this.restore();
          })
        Text('·')
          .fontSize(12)
          .fontColor($r('app.color.text_muted'))
        Text('《会员服务协议》')
          .fontSize(12)
          .fontColor($r('app.color.brand_primary'))
          .padding({ left: 6, right: 6, top: 4, bottom: 4 })
          .onClick(() => {
            this.openMembershipDoc();
          })
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)

      if (!IapService.isSupported()) {
        Text('演示模式（模拟器 / PC 环境）下不扣费、仅本机生效')
          .fontSize(10)
          .fontColor($r('app.color.text_muted'))
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, bottom: 12 })
    .backgroundColor($r('app.color.bg_primary'))
  }

  build() {
    Stack() {
      PageShell({ breakpoint: this.store.currentBreakpoint }) {
        Column() {
          this.backRow()
          NavHeader({ title: '净扫 Pro', showLock: false })

          Scroll() {
            Column({ space: 10 }) {
              this.hero()

              Column({ space: 6 }) {
                SubHeader({ title: '权益对照' })
                HdsGroup() {
                  this.benefitHeader()
                  ForEach(PRO_BENEFITS, (item: BenefitRow, index: number) => {
                    this.benefitRow(item, index < PRO_BENEFITS.length - 1)
                  }, (item: BenefitRow) => item.title)
                }
              }
              .width('100%')

              Column({ space: 6 }) {
                SubHeader({ title: '选择方案', valueText: '均为一次性付费' })
                Row({ space: 10 }) {
                  this.planCard(0, '终身买断', this.priceLifetime, '主推 · 一次买断',
                    '永久解锁全部 Pro 权益，同华为账号多设备通用')
                  this.planCard(1, '年度会员', this.priceAnnual, '不自动续费',
                    '一年期 Pro 权益，到期前 7 天温和提醒，绝不自动扣费')
                }
                .width('100%')

                if (!this.fromStore) {
                  Text('价格以收银台为准 · 当前展示本地占位价')
                    .fontSize(10)
                    .fontColor($r('app.color.text_muted'))
                    .width('100%')
                    .padding({ left: 4, top: 2 })
                }
              }
              .width('100%')

              Text('同一华为账号在手机、平板、PC 上通用；已购用户可在下方「恢复购买」找回权益。')
                .fontSize(11)
                .lineHeight(17)
                .fontColor($r('app.color.text_muted'))
                .width('100%')
                .padding({ left: 4, top: 4, bottom: 8 })
            }
            .width('100%')
            .padding({ left: 16, right: 16, bottom: 16 })
          }
        .align(Alignment.Top)
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)

          this.bottomBar()
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
  }
}
