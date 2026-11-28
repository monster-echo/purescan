import { huks } from '@kit.UniversalKeystoreKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { userAuth } from '@kit.UserAuthenticationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { util } from '@kit.ArkTS';

const LOG_TAG = 'PureScanVault';
const KEY_ALIAS = 'purescan_vault_aes256_v1';
const NONCE_BYTES = 12;
const GCM_TAG_BYTES = 16;
const AAD_TEXT = 'PureScanVaultV1';

export interface VaultAuthResult {
  ok: boolean;
  /** 失败原因（给 UI 展示可操作的中文提示）。 */
  message: string;
}

/**
 * 加密保险箱。
 *
 * 密钥：HUKS 生成不可导出的 AES-256 根密钥（不落盘、不出 TEE）；
 * 算法：AES-256-GCM，每份文件独立 12 字节随机 nonce，GCM tag 附在密文尾部；
 * 落盘格式：vault/{docId}/page_{n}.enc = [12B nonce][ciphertext || 16B tag]。
 *
 * 进入保险箱必须通过系统统一身份认证（人脸/指纹/锁屏口令），
 * 认证失败或不支持时**不会**绕过：宁可锁着，也不做假解锁。
 */
export class VaultService {
  private keyReady: boolean = false;
  private authBusy: boolean = false;

  private static stringToBytes(text: string): Uint8Array {
    return new util.TextEncoder().encodeInto(text);
  }

  private static toBase64(bytes: Uint8Array): string {
    return new util.Base64Helper().encodeToStringSync(bytes);
  }

  private static randomNonce(): Uint8Array {
    const random = cryptoFramework.createRandom();
    const data = random.generateRandomSync(NONCE_BYTES);
    return data.data;
  }

  private async ensureKey(): Promise<void> {
    if (this.keyReady) return;
    const checkOptions: huks.HuksOptions = { properties: [] };
    const exists = await huks.isKeyItemExist(KEY_ALIAS, checkOptions).catch(() => false);
    if (!exists) {
      const properties: huks.HuksParam[] = [
        { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
        { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
        {
          tag: huks.HuksTag.HUKS_TAG_PURPOSE,
          value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT | huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT
        },
        { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
        { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE }
      ];
      await huks.generateKeyItem(KEY_ALIAS, { properties });
      hilog.info(0x0001, LOG_TAG, 'HUKS AES-256-GCM key generated');
    }
    this.keyReady = true;
  }

  /** 加密一段字节；返回 [nonce||cipher||tag]。 */
  async encryptBytes(plain: Uint8Array): Promise<Uint8Array> {
    await this.ensureKey();
    const nonce = VaultService.randomNonce();
    const aad = VaultService.stringToBytes(AAD_TEXT);
    const properties: huks.HuksParam[] = [
      { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
      { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT },
      { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
      { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
      { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
      { tag: huks.HuksTag.HUKS_TAG_NONCE, value: nonce },
      { tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: aad }
    ];
    const session = await huks.initSession(KEY_ALIAS, { properties: properties });
    const result = await huks.finishSession(session.handle, { properties: properties, inData: plain });
    const cipher = result.outData ? new Uint8Array(result.outData) : new Uint8Array(0);
    const output = new Uint8Array(NONCE_BYTES + cipher.length);
    output.set(nonce, 0);
    output.set(cipher, NONCE_BYTES);
    return output;
  }

  /** 解密 [nonce||cipher||tag]；失败返回空数组（调用方按「损坏/密钥不匹配」处理）。 */
  async decryptBytes(packed: Uint8Array): Promise<Uint8Array> {
    if (packed.length <= NONCE_BYTES + GCM_TAG_BYTES) return new Uint8Array(0);
    await this.ensureKey();
    const nonce = packed.slice(0, NONCE_BYTES);
    const cipherAll = packed.slice(NONCE_BYTES);
    const encData = cipherAll.slice(0, cipherAll.length - GCM_TAG_BYTES);
    const aeTag = cipherAll.slice(cipherAll.length - GCM_TAG_BYTES);
    const aad = VaultService.stringToBytes(AAD_TEXT);
    const properties: huks.HuksParam[] = [
      { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
      { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT },
      { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
      { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
      { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
      { tag: huks.HuksTag.HUKS_TAG_NONCE, value: nonce },
      { tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: aad },
      { tag: huks.HuksTag.HUKS_TAG_AE_TAG, value: aeTag }
    ];
    try {
      const session = await huks.initSession(KEY_ALIAS, { properties: properties });
      const result = await huks.finishSession(session.handle, { properties: properties, inData: encData });
      return result.outData ? new Uint8Array(result.outData) : new Uint8Array(0);
    } catch (e) {
      hilog.warn(0x0001, LOG_TAG, 'decrypt failed: %{public}s',
        e instanceof Error ? e.message : JSON.stringify(e));
      return new Uint8Array(0);
    }
  }

  /**
   * 拉起系统统一身份认证（人脸 / 指纹 / 锁屏口令，可信等级 ATL3）。
   * 认证失败、设备未设置锁屏密码、被取消都会返回 false，绝不静默放行。
   */
  async authenticate(title: string): Promise<VaultAuthResult> {
    if (this.authBusy) {
      return { ok: false, message: '正在认证中，请稍候' };
    }
    this.authBusy = true;
    try {
      const random = cryptoFramework.createRandom();
      const challenge = random.generateRandomSync(16).data;
      const authParam: userAuth.AuthParam = {
        challenge: challenge,
        authType: [userAuth.UserAuthType.FACE, userAuth.UserAuthType.FINGERPRINT, userAuth.UserAuthType.PIN],
        authTrustLevel: userAuth.AuthTrustLevel.ATL3
      };
      const widgetParam: userAuth.WidgetParam = { title: title };
      const instance = userAuth.getUserAuthInstance(authParam, widgetParam);
      return await new Promise<VaultAuthResult>((resolve: (value: VaultAuthResult) => void) => {
        instance.on('result', {
          onResult: (result: userAuth.UserAuthResult) => {
            instance.off('result');
            if (result.result === userAuth.UserAuthResultCode.SUCCESS) {
              resolve({ ok: true, message: '' });
            } else {
              resolve({ ok: false, message: VaultService.authMessage(result.result) });
            }
          }
        });
        instance.start();
      });
    } catch (e) {
      hilog.warn(0x0001, LOG_TAG, 'authenticate failed: %{public}s',
        e instanceof Error ? e.message : JSON.stringify(e));
      return { ok: false, message: '当前设备未设置锁屏密码或生物识别，无法解锁保险箱' };
    } finally {
      this.authBusy = false;
    }
  }

  private static authMessage(code: number): string {
    if (code === userAuth.UserAuthResultCode.CANCELED) return '已取消认证';
    if (code === userAuth.UserAuthResultCode.TIMEOUT) return '认证超时，请重试';
    if (code === userAuth.UserAuthResultCode.FAIL) return '认证失败，请重试';
    if (code === userAuth.UserAuthResultCode.BUSY) return '认证服务繁忙，请稍后重试';
    if (code === userAuth.UserAuthResultCode.LOCKED) return '认证次数过多，已临时锁定';
    return `认证未通过（${code}）`;
  }

  /** 密文路径约定。 */
  static vaultPageRel(docId: string, pageIndex: number): string {
    return `vault/${docId}/page_${pageIndex}.enc`;
  }

  static base64(bytes: Uint8Array): string {
    return VaultService.toBase64(bytes);
  }
}
