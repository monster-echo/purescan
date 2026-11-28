# PureScan「净扫」

> 零广告 · 不上云 · 100% 端侧处理的 AI 扫描 + 发票 / 合同 / 证件归档管家
> HarmonyOS NEXT · ArkTS / ArkUI 声明式 · 手机 / 折叠屏 / 平板 / 鸿蒙 PC 一套代码

纯本地扫描 App：拍一下（系统文档扫描控件）→ 端侧 OCR + 自动分类 + 字段抽取 → 按发票/合同/证件归档 →
月底勾选发票一键生成**无水印 PDF 报销包 + CSV 汇总**（自动查重）→ 合同/证件到期由系统代理提醒。

- **设计依据**：本仓库根目录的 [`需求与设计文档.md`](需求与设计文档.md)（市场/PRD/UI/技术方案）与 [`prototype.html`](prototype.html)（可交互高保真原型）。
- **参考工程**：同工作区已上架的 `harmony-webdav-player`（工程结构、HUKS 加密、IAP、服务卡片、宿主单测等实践）。

> 本机验证（2026-11-28）：DevEco Studio 6.1.1 + HarmonyOS 6.1.1 SDK / API 24 构建通过；`build-profile.json5` 的 target/compile SDK 为 `6.1.1(24)`，`modelVersion` 为 `5.0.0`。

---

## 1. 核心卖点（可被验证）

| 卖点 | 实现方式（可查代码） |
|---|---|
| **不联网** | `entry/src/main/module.json5` 未声明 `ohos.permission.INTERNET`，从系统沙箱层面杜绝外发；设置页「系统权限管理」实测展示网络访问 0 次 |
| **零广告 / 零第三方 SDK** | 无任何广告、统计、推送 SDK 依赖（`oh-package.json5` 依赖为空） |
| **连相机权限都不申请** | 拍摄走系统文档扫描控件（Vision Kit `DocumentScanner`）与系统相机选择器（Camera Kit `cameraPicker`），相机由系统界面代持；相册/文件走系统安全选择器临时授权 |
| **不上传票据/证件** | 扫描件、OCR 文本、抽取字段全部落在应用私有沙箱 `filesDir` + RDB；导出的 PDF/CSV 不加任何水印或推广 |
| **保险箱真加密** | HUKS 生成不可导出 AES-256 根密钥，逐文件 AES-256-GCM 认证加密（12B nonce + 16B tag），生物识别通过后才解密；开启窗口隐私模式防截屏 |
| **可解释的端侧 AI** | Core Vision Kit 文字识别 → 规则 + Natural Language Kit 实体 → 分类/字段/置信度；低置信字段结果页标黄，可一键校对 |
| **不自动续费** | 终身买断 + 年卡（不自动续费，到期前提醒）；IAP Kit 托管支付与恢复购买 |

---

## 2. 功能与页面

### 三个 Tab（严格收敛）
1. **文档库**：全局唯一扫描入口（标题右侧相机圆钮）、搜索胶囊、分段器（全部 / 发票 / 合同 / 保险箱）、
   按月分组列表、6px 语义状态点（重复票号红点 / 低置信或 30 天内到期琥珀点）、保险箱原地生物解锁。
2. **报销单**：圆形勾选、底部等宽金额平滑滚动合计、重复票号自动排除、导出报销包（PDF 拼版 + CSV 汇总，
   进度圆环 + 三步呼吸圆点 + 系统分享）。
3. **设置**：会员与服务 / 通用 / 隐私与数据安全 / 关于与法律信息 四组；深色模式、实况窗、自动边缘抓拍、
   长辈模式、到期提醒、权限清单、隐私合规弹窗预览、本地加密备份（`.psbak`）、抹除数据、法律文档。

### 扩展页面
扫描入口 `ScanPage`、端侧处理画布 `ScanProcessPage`（绿框吸附 / 白光扫过 / 抽取结果编辑）、
文档详情 `DocumentDetailPage`、全文搜索 `SearchPage`、工具 `ToolsPage`（表格识别 Beta / PDF 合并 /
电子发票导入 / 证件拼版）、证件拼版 `IdCardPage`、表格识别 `TableOcrPage`、PDF 导入 `PdfImportPage`、
Pro 购买 `ProStorePage`、隐私与安全 `PrivacyPage`、提醒设置 `ReminderSettingPage`、法律文档 `LegalDocPage`、
长辈模式 `SeniorHomePage`。

### 桌面服务卡片（Form Kit）
- `2×2` 快捷扫描卡、`2×4` 待报销统计卡（与报销单勾选金额实时同步）、`4×4` 到期提醒卡。
- 卡片跑在独立进程：只读 preferences 快照，主进程归档/勾选/删除后主动 `updateForm`。

### 一多适配
- `sm` 手机竖屏 → 底部 3 Tab；
- `md` 平板竖屏 / 手机横屏 → 3 Tab + 居中限宽；
- `lg/xl` 平板横屏 / 鸿蒙 PC → 三栏工作台（200vp 侧栏 + 300vp 列表 + 自适应详情，详情含白底票据预览与结构化键值表）。

---

## 3. 技术架构

```
pages / views / components      ArkUI 声明式 UI（@ComponentV2 + @Local/@Param，一多断点）
        │
services（设备能力编排）         AppStore / DocumentRepository(RDB) / FileStore / ScanPipeline /
        │                        OcrEngine / NlpService / PdfExportService / PdfImportService /
        │                        VaultService(HUKS) / IapService / ReminderService / BackupService /
        │                        HomeCards / DemoSeeder
        │
logic（纯 TypeScript，可宿主单测） Model / Format / Validators / DocumentClassifier / FieldExtractor /
        │                         SearchIndex / ExpenseCalc / CsvExport / PdfWriter / BackupFormat / DemoData
        │
HarmonyOS Kit（100% 端侧）       Vision Kit(DocumentScanner) / Core Vision Kit(OCR) /
                                 Natural Language Kit(实体) / PDF Kit(导入/合并) / ArkData(RDB) /
                                 Universal Keystore Kit(HUKS) / User Authentication Kit / MediaLibrary(KIT
                                 仅系统选择器) / Form Kit / Background Tasks Kit(代理提醒) / IAP Kit
```

### 关键实现
- **PDF 生成**：自研 PDF 1.4 写入器（`logic/PdfWriter.ts`）把 JPEG 页直接封装成标准 PDF，
  封面用 `componentSnapshot` 把 A4 排版渲染成图后作为首页 —— 不依赖 PDF 字体、不联网、所有设备可用；
  已用 pypdf 校验结构（页数 / A4 MediaBox / 图像对象 / xref 偏移）。
- **全文检索**：中文 bigram + 英文/数字词元落库 `search_tokens`，查询逐 token `LIKE` 全命中，
  内存按标题/字段/标签/全文权重排序并生成命中摘要；不依赖 RDB FTS 扩展。
- **字段抽取**：发票（号码/代码/金额/日期/销方/税号/费用类型）、合同（甲乙方/签署日/到期日）、
  证件（姓名/证件号/签发机关/有效期）；USCC 与 18 位身份证做校验位检查，**校验失败只降置信度不丢字段**。
- **加密保险箱**：HUKS AES-256 根密钥 + AES-GCM 逐文件密文；进入必须通过系统统一身份认证
  （人脸/指纹/锁屏口令，ATL3），认证不支持或失败时**不假解锁**。
- **到期提醒**：`reminderAgentManager` 日历类提醒提前 30/7/1 天；代理提醒在手机/平板/PC 需向
  `hwpush@huawei.com` 申请权益（纯工具类可申请），未开通时自动降级为首页倒计时卡片。

---

## 4. 目录结构

```
PureScan/
├── 需求与设计文档.md              # 产品/UI/技术设计（源文档）
├── prototype.html                 # 可交互高保真原型（工作台内含手机 / PC / 卡片三视图）
├── AppScope/                      # 应用级配置与分层图标
├── entry/                         # 唯一 HAP 模块
│   ├── src/main/
│   │   ├── module.json5           # 权限最小集（无 INTERNET、无 CAMERA）
│   │   ├── ets/
│   │   │   ├── entryability/      # 窗口断点 / 主题 / 外部唤起 / 应用锁
│   │   │   ├── entryformability/  # 三张桌面卡片的数据提供者
│   │   │   ├── entrybackupability/
│   │   │   ├── pages/             # Index + 14 个路由页
│   │   │   ├── views/             # 文档库 / 报销单 / 设置
│   │   │   ├── components/        # HDS 原生组件封装 + 业务组件
│   │   │   ├── services/          # 设备能力编排
│   │   │   ├── logic/             # 纯 TS 逻辑（宿主单测覆盖）
│   │   │   ├── common/            # 常量 / 断点尺规 / 主题
│   │   │   └── widget/pages/      # 2×2 / 2×4 / 4×4 卡片 UI
│   │   └── resources/
│   │       ├── base/ dark/        # Design Tokens（shadcn Zinc Paper + Harmony Cobalt）
│   │       └── rawfile/           # 演示扫描件、法律文档
├── scripts/                       # 构建 / 生成图标 / 生成演示件 / 静态检查 / 一键验收
├── tests/                         # Node 宿主单测（不依赖模拟器）
├── docs/                          # 功能对照表、验收记录
└── AGENTS.md                      # 工程记忆（下一位维护者必读的坑与约定）
```

---

## 5. 构建与运行

前置：DevEco Studio（HarmonyOS 6.0 SDK，工程 `targetSdkVersion 26.0.0` / `compatibleSdkVersion 6.0.0(20)`）。

```bash
# 1) 命令行构建 debug HAP（不打开 IDE）
scripts/build.sh debug
# → entry/build/default/outputs/default/entry-default-unsigned.hap

# 2) 签名后安装（签名材料只放本地，绝不入库）
#    hap-sign-tool 的用法见 AGENTS.md「构建 / 装机 / 截图」一节

# 3) 打开工程
#    DevEco Studio → Open → 选择本目录 PureScan/
```

也可以直接在 DevEco Studio 里点 Run；首次运行会自动写入演示数据（发票 / 合同 / 证件 / 表格各一份形态），
「设置 → 抹除全部本地数据」后可在空状态点「恢复演示」。

---

## 6. 测试与验收（不依赖模拟器）

```bash
# 纯逻辑宿主单测：Format / Validators / 分类 / 字段抽取 / 检索 / 报销计算 / CSV / PDF 字节 / 备份格式
tests/run.sh
#   自动查找 DevEco 自带 tsc；也可 TSC=/path/to/typescript/lib/tsc.js tests/run.sh

# 工程静态验收：路由注册 / 资源引用 / 相对 import / 括号配平 / sys.symbol 白名单 / 占位残留
python3 scripts/check-project.py

# 一键：素材生成 + 单测 + 静态验收
scripts/verify.sh
```

验收记录（包括「哪些在本环境无法验证」）见 [`docs/verification.md`](docs/verification.md)。

---

## 7. 上架前需要配置的外部项

| 项 | 位置 | 说明 |
|---|---|---|
| 包名 | `AppScope/app.json5` → `com.purescan.app` | 需与 AGC 应用一致；按实际主体调整 |
| 应用图标 / 启动图 | `AppScope/resources` + `entry/.../media` | 由 `scripts/gen-icons.py` 生成，可替换为品牌设计稿 |
| IAP 商品 | AGC 配置 `purescan_pro_lifetime`（NONCONSUMABLE）/ `purescan_pro_annual`（NONRENEWABLE） | 未配置时只显示本地占位价并标注「以收银台为准」 |
| 代理提醒权益 | 邮件 `hwpush@huawei.com` 申请（纯工具类应用可申请） | 未开通时到期提醒降级为应用内倒计时，不影响上架 |
| 隐私政策 / 用户协议 URL | AGC 上架信息 | 正文已内置 `entry/src/main/resources/rawfile/legal/`，需要在线可访问地址 |
| 法律主体 / 备案号 | `logic/Model.ts` → `PRIVACY` | `粤ICP备2026058800号-1A` 为原型占位，按主体替换 |

---

## 8. 版本路线

- **V1.0（本仓库）**：扫描 / OCR / 分类抽取 / 归档检索 / 报销包 / 保险箱 / 到期提醒 / 服务卡片 / Pro 买断 / 一多适配。
- **V1.1**：OFD 电子发票解析、表格识别正式版、`.psbak` 导入恢复、手表提醒、批量打印排版。
- **V2.0**：HMAF 小艺智能体技能、局域网端到端加密同步（仍不上云）、手写签名批注、离线 TTS 朗读增强。

---

## 9. 联系

- 反馈邮箱：`hello@purescan.app`（模板占位，随主体调整）
- 工程约定与坑位：[`AGENTS.md`](AGENTS.md)；功能与设计对照：[`docs/features.md`](docs/features.md)
