import { iap } from '@kit.IAPKit';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { ProTier } from '../logic/Model';

const TAG = 'PureScanIap';
const UNSUPPORTED_MSG = '当前设备不支持应用内购买';

export interface IapProduct {
  productId: string;
  tier: ProTier;
  title: string;
  priceText: string;
  originalPriceText: string;
  badge: string;
  description: string;
  /** 商品类型：终身买断 NONCONSUMABLE；年卡（不自动续费）NONRENEWABLE。 */
  nonRenewable: boolean;
}

export interface IapCatalog {
  items: IapProduct[];
  /** 价格是否来自应用市场（false 时只是本地占位价，不能当真实售价展示）。 */
  fromStore: boolean;
}

export interface IapActionResult {
  success: boolean;
  tier: ProTier;
  message: string;
}

interface RawOrderData {
  jwsPurchaseOrder?: string;
  productId?: string;
  purchaseToken?: string;
  orderId?: string;
  purchaseState?: number;
}

interface PurchaseOrderPayload {
  productId?: string;
  purchaseToken?: string;
  purchaseOrderId?: string;
  purchaseOrderRevocationReasonCode?: string;
}

interface OrderView {
  productId: string;
  purchaseToken: string;
  orderId: string;
  paid: boolean;
}

export const DEFAULT_IAP_PRODUCTS: IapProduct[] = [
  {
    productId: AppConstants.IAP_LIFETIME,
    tier: 'pro_lifetime',
    title: '终身买断',
    priceText: '¥58',
    originalPriceText: '',
    badge: '主推 · 一次买断',
    description: '端侧扫描、报销包、加密保险箱、到期提醒全部永久解锁；同华为账号手机/平板/PC 通用',
    nonRenewable: false
  },
  {
    productId: AppConstants.IAP_ANNUAL,
    tier: 'pro_annual',
    title: '年度会员',
    priceText: '¥28',
    originalPriceText: '',
    badge: '不自动续费',
    description: '一年期 Pro 权益，到期前 7 天温和提醒，绝不自动扣费',
    nonRenewable: true
  }
];

/**
 * 华为应用内支付（IAP Kit）。
 *
 * 设计要点：
 *  - 终身买断为 NONCONSUMABLE；年卡为 NONRENEWABLE（非续期订阅），不做自动续费；
 *  - 价格必须来自应用市场（queryProducts），未同步时只展示本地占位价并标注「以收银台为准」；
 *  - 恢复购买按两种商品类型分别查询并补确认未 finish 的订单；
 *  - 模拟器 / 无 GMS 环境下 iap 模块不可用，所有入口先走 isSupported() 守护。
 */
export class IapService {
  static isSupported(): boolean {
    try {
      return canIUse('SystemCapability.Payment.IAP') && iap.ProductType.NONCONSUMABLE !== undefined;
    } catch (_e) {
      return false;
    }
  }

  private static productTypeOf(product: IapProduct): iap.ProductType {
    return product.nonRenewable ? iap.ProductType.NONRENEWABLE : iap.ProductType.NONCONSUMABLE;
  }

  static async queryProducts(context: common.UIAbilityContext): Promise<IapCatalog> {
    if (!IapService.isSupported()) {
      return { items: DEFAULT_IAP_PRODUCTS, fromStore: false };
    }
    try {
      const merged: iap.Product[] = [];
      for (const type of [iap.ProductType.NONCONSUMABLE, iap.ProductType.NONRENEWABLE]) {
        const ids = DEFAULT_IAP_PRODUCTS.filter((p) => IapService.productTypeOf(p) === type)
          .map((p) => p.productId);
        if (ids.length === 0) continue;
        const param: iap.QueryProductsParameter = { productType: type, productIds: ids };
        const products = await iap.queryProducts(context, param);
        if (products) {
          for (const product of products) merged.push(product);
        }
      }
      if (merged.length === 0) {
        return { items: DEFAULT_IAP_PRODUCTS, fromStore: false };
      }
      const items = DEFAULT_IAP_PRODUCTS.map((def) => {
        const matched = merged.find((p) => p.id === def.productId);
        if (!matched) return def;
        const hasPromo = matched.originalMicroPrice > 0 && matched.microPrice > 0 &&
          matched.originalMicroPrice > matched.microPrice;
        return {
          productId: def.productId,
          tier: def.tier,
          title: matched.name || def.title,
          priceText: matched.localPrice || def.priceText,
          originalPriceText: hasPromo && matched.originalLocalPrice ? matched.originalLocalPrice : '',
          badge: def.badge,
          description: matched.description || def.description,
          nonRenewable: def.nonRenewable
        };
      });
      const fromStore = DEFAULT_IAP_PRODUCTS.every((def) => merged.some((p) => p.id === def.productId));
      return { items: items, fromStore: fromStore };
    } catch (e) {
      hilog.warn(0x0001, TAG, 'queryProducts failed: %{public}s', IapService.errText(e));
      return { items: DEFAULT_IAP_PRODUCTS, fromStore: false };
    }
  }

  static async purchase(context: common.UIAbilityContext, product: IapProduct): Promise<IapActionResult> {
    if (!IapService.isSupported()) {
      return { success: false, tier: 'free', message: UNSUPPORTED_MSG };
    }
    try {
      const param: iap.PurchaseParameter = {
        productId: product.productId,
        productType: IapService.productTypeOf(product)
      };
      const result = await iap.createPurchase(context, param);
      const payload = IapService.decodeJwsOrder(result.purchaseData);
      if (!payload || !payload.purchaseToken || !payload.purchaseOrderId) {
        return { success: false, tier: 'free', message: '支付结果解析失败，请点「恢复购买」重试' };
      }
      if (payload.purchaseOrderRevocationReasonCode) {
        return { success: false, tier: 'free', message: '支付未完成或已撤销' };
      }
      await IapService.finishOrder(context, payload.purchaseToken, payload.purchaseOrderId,
        IapService.productTypeOf(product));
      return {
        success: true,
        tier: IapService.tierOf(payload.productId || product.productId, product.tier),
        message: `已解锁「${product.title}」`
      };
    } catch (e) {
      hilog.error(0x0001, TAG, 'purchase failed: %{public}s', IapService.errText(e));
      return { success: false, tier: 'free', message: `支付未完成：${IapService.friendlyError(e)}` };
    }
  }

  /**
   * 恢复历史购买。终身买断与年卡分别查询；年卡按本地记录判断是否仍在有效期，
   * 过期则回落免费版（不自动续费）。
   */
  static async restorePurchases(context: common.UIAbilityContext,
    currentTier: ProTier, proExpireAt: number): Promise<IapActionResult> {
    if (!IapService.isSupported()) {
      return { success: false, tier: currentTier, message: UNSUPPORTED_MSG };
    }
    try {
      let best: ProTier = currentTier;
      let sawPaid = false;
      for (const type of [iap.ProductType.NONCONSUMABLE, iap.ProductType.NONRENEWABLE]) {
        let token: string | undefined = undefined;
        for (let page = 1; page <= 5; page++) {
          const param: iap.QueryPurchasesParameter = {
            productType: type,
            queryType: iap.PurchaseQueryType.ALL
          };
          if (token) param.continuationToken = token;
          const res = await iap.queryPurchases(context, param);
          const list: string[] = res.purchaseDataList || [];
          for (const raw of list) {
            const order = IapService.parseOrder(raw);
            if (!order || !order.paid) continue;
            sawPaid = true;
            if (order.purchaseToken && order.orderId) {
              await IapService.finishOrder(context, order.purchaseToken, order.orderId, type);
            }
            const tier = IapService.tierOf(order.productId, 'free');
            if (IapService.rank(tier) > IapService.rank(best)) best = tier;
          }
          token = res.continuationToken;
          if (!token) break;
        }
      }
      if (best === 'pro_annual' && proExpireAt > 0 && proExpireAt < Date.now()) {
        return { success: false, tier: 'free', message: '年度会员已到期，续费后即可继续使用 Pro 功能' };
      }
      if (best === 'free') {
        return { success: false, tier: 'free', message: sawPaid ? '订单未完成发货，请稍后重试' : '当前华为账号无购买记录' };
      }
      return { success: true, tier: best, message: '已恢复购买权益' };
    } catch (e) {
      hilog.warn(0x0001, TAG, 'restore failed: %{public}s', IapService.errText(e));
      return { success: false, tier: currentTier, message: IapService.friendlyError(e) };
    }
  }

  private static parsePayload(raw: string): Object | null {
    if (!raw) return null;
    try {
      return JSON.parse(raw) as Object;
    } catch (_e) {
      return null;
    }
  }

  private static decodeJwsPayload(jws: string): PurchaseOrderPayload | null {
    try {
      const parts = jws.split('.');
      if (parts.length < 2) return null;
      let b64 = parts[1].replace(/-/g, '+').replace(/_/g, '/');
      const pad = b64.length % 4;
      if (pad === 2) b64 += '==';
      else if (pad === 3) b64 += '=';
      const bytes = new util.Base64Helper().decodeSync(b64);
      const text = util.TextDecoder.create('utf-8').decodeToString(bytes);
      return JSON.parse(text) as PurchaseOrderPayload;
    } catch (_e) {
      return null;
    }
  }

  private static decodeJwsOrder(purchaseData: string): PurchaseOrderPayload | null {
    const envelope = IapService.parsePayload(purchaseData) as RawOrderData | null;
    return envelope?.jwsPurchaseOrder ? IapService.decodeJwsPayload(envelope.jwsPurchaseOrder) : null;
  }

  private static parseOrder(raw: string): OrderView | null {
    const data = IapService.parsePayload(raw) as RawOrderData | null;
    if (!data) return null;
    if (data.jwsPurchaseOrder) {
      const payload = IapService.decodeJwsPayload(data.jwsPurchaseOrder);
      if (!payload) return null;
      return {
        productId: payload.productId || '',
        purchaseToken: payload.purchaseToken || '',
        orderId: payload.purchaseOrderId || '',
        paid: !payload.purchaseOrderRevocationReasonCode
      };
    }
    return {
      productId: data.productId || '',
      purchaseToken: data.purchaseToken || '',
      orderId: data.orderId || '',
      paid: data.purchaseState === 0
    };
  }

  private static async finishOrder(context: common.UIAbilityContext, purchaseToken: string,
    purchaseOrderId: string, productType: iap.ProductType): Promise<void> {
    try {
      await iap.finishPurchase(context, {
        productType: productType,
        purchaseToken: purchaseToken,
        purchaseOrderId: purchaseOrderId
      });
    } catch (e) {
      hilog.warn(0x0001, TAG, 'finishPurchase failed: %{public}s', IapService.errText(e));
    }
  }

  private static tierOf(productId: string, fallback: ProTier): ProTier {
    const matched = DEFAULT_IAP_PRODUCTS.find((p) => p.productId === productId);
    return matched ? matched.tier : fallback;
  }

  private static rank(tier: ProTier): number {
    if (tier === 'pro_lifetime') return 3;
    if (tier === 'pro_annual') return 2;
    return 0;
  }

  private static friendlyError(e: Object): string {
    const code: number | undefined = (e as BusinessError)?.code;
    switch (code) {
      case 801: return UNSUPPORTED_MSG;
      case 1001860000: return '已取消支付';
      case 1001860002: return '应用未授权，请通过华为应用市场安装后重试';
      case 1001860003: return '商品信息无效，请稍后重试';
      case 1001860004: return '操作过于频繁，请稍后重试';
      case 1001860005: return '网络异常，请检查网络后重试';
      case 1001860007: return '当前地区暂未上架该商品';
      case 1001860050: return '请先登录华为账号';
      case 1001860054: return '当前账号所在国家或地区不支持应用内购买';
      default: break;
    }
    return code !== undefined ? `内购服务暂不可用（${code}）` : '内购服务不可用，请更新系统后重试';
  }

  private static errText(e: Object): string {
    if (e instanceof Error) return e.message;
    const bizErr = e as BusinessError;
    if (bizErr && bizErr.code !== undefined) return `${bizErr.code}: ${bizErr.message ?? ''}`;
    return JSON.stringify(e);
  }
}
