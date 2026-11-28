# PureScan 功能实现对照表（V1.0）

对照 [`需求与设计文档.md`](../需求与设计文档.md) 的 3.2 功能清单逐条落地情况。
「状态」：✅ 已实现并离线可验证 · 🟡 已实现但依赖真机能力（模拟器/无 SDK 环境不可验） · ⏳ 计划 V1.1+。

## P0（MVP 必做）

| ID | 功能 | 状态 | 实现位置 | 说明 |
|---|---|---|---|---|
| F01 | 文档扫描（单页/多页） | 🟡 | `pages/ScanPage.ets` | 优先系统文档扫描控件（Vision Kit `DocumentScanner`，自动裁边/透视/去阴影，最多 50 页）；不支持设备降级相机选择器 + 相册导入 |
| F02 | 图像增强（原图/增强/黑白/灰度/去阴影） | ✅ | `services/ImageEnhancer.ets` + `components/PaperPreview.ets` | 4×5 颜色矩阵零 IO 秒切；归档本身保存系统扫描控件输出的增强图 |
| F03 | 端侧 OCR | 🟡 | `services/OcrEngine.ets` | Core Vision Kit 文字识别，行级还原换行；引擎进程内复用，页面退出 release |
| F04 | 智能分类 | ✅ | `logic/DocumentClassifier.ts` | 强/中/负关键词规则 + 置信度 + 可解释原因；演示件 11 类全量单测通过 |
| F05 | 字段抽取 | ✅ | `logic/FieldExtractor.ts` + `services/NlpService.ets` | 发票/合同/证件/表格规则 + NL Kit 实体兜底；税号/身份证校验位只降置信度不丢字段 |
| F06 | 本地归档库 | ✅ | `services/DocumentRepository.ets`、`views/LibraryView.ets` | RDB + 按月分组列表 / 分类筛选 / 搜索；PC 三栏 |
| F07 | 全文搜索 | ✅ | `logic/SearchIndex.ts`、`pages/SearchPage.ets` | 中文 bigram + 英文/数字词元，LIKE 全命中 + 权重排序 + 命中摘要 |
| F08 | 导出 PDF / 图片 | ✅ | `logic/PdfWriter.ts`、`services/PdfExportService.ets` | 自研 PDF 1.4 无水印；单文档 / 多页；系统分享 |
| F09 | 零广告 & 隐私声明 | ✅ | `module.json5`、`components/PrivacyConsentDialog.ets`、`views/SettingsView.ets` | 未声明 INTERNET；首启隐私弹窗；设置页网络记录 0 次 / 第三方 SDK 0 项 |
| F10 | 应用锁 | 🟡 | `services/VaultService.ets`、`views/SettingsView.ets`、`entryability/EntryAbility.ets` | 系统统一身份认证（人脸/指纹/锁屏口令 ATL3）；退后台自动锁定保险箱；不支持设备明确提示不假解锁 |

## P1（V1.0 / V1.1）

| ID | 功能 | 状态 | 实现位置 | 说明 |
|---|---|---|---|---|
| F11 | 加密保险箱 | ✅ | `services/VaultService.ets`、`views/LibraryListPane.ets` | HUKS AES-256-GCM 逐文件加密；原地生物解锁；防截屏（窗口隐私模式）；解锁前字段脱敏 |
| F12 | 报销包生成 | ✅ | `services/PdfExportService.ets`、`logic/CsvExport.ts`、`logic/ExpenseCalc.ts`、`views/ExpenseView.ets` | 封面 + 逐张 A4 + CSV；重复发票号检测；总金额校验；进度圆环 + 系统分享 |
| F13 | 表格识别 | 🟡 Beta | `pages/TableOcrPage.ets` | 系统表格识别控件（`DocType.SHEET`）直接导出 `.xlsx`（免费版仅预览、导出走 Pro 门槛）；MindSpore Lite 自研模型留待 V1.1 |
| F14 | 到期提醒 | 🟡 | `services/ReminderService.ets`、`pages/ReminderSettingPage.ets` | 代理提醒提前 30/7/1 天；受华为管控未开通权益时降级应用内倒计时 |
| F15 | 小艺搜索/对话直达 | 🟡 | `pages/Index.ets`（小艺意图 Sheet） | V1.0 为应用内入口 + 意图路由骨架；Intents Kit 正式注册需调试白名单与小艺开放平台配置 |
| F16 | 服务卡片 | ✅ | `entryformability/EntryFormAbility.ets`、`widget/pages/*.ets` | 2×2 快捷扫描 / 2×4 待报销 / 4×4 到期提醒；快照推送 |
| F17 | 跨端拖拽导出 | ⏳ | — | V1.1：ArkData UDMF 拖拽数据 + 跨设备流转 |
| F18 | 电子发票导入（PDF） | 🟡 | `services/PdfImportService.ets`、`pages/PdfImportPage.ets` | PDF Kit 渲染每页 → 同一 OCR/抽取管线；OFD 留待 V1.1 |
| F19 | 证件模式（正反面 A4 拼版） | ✅ | `pages/IdCardPage.ets`、`components/ReportCover.ets` | 正反面等分 A4 + 防盗用提示；快照成 PDF；证件加密入保险箱 |

## P2（V2.0）

| ID | 功能 | 状态 |
|---|---|---|
| F20 | HMAF 智能体技能 | ⏳ |
| F21 | 局域网分布式加密同步 | ⏳ |
| F22 | 加密备份导入恢复（`.psbak`） | ⏳ 导出已完成；导入恢复 V1.1 |
| F23 | 签名与批注 | ⏳ |
| F24 | TTS 朗读 | 🟡 长辈模式已接 Core Speech Kit，完整朗读页 V1.1 |
| F25 | 手表提醒 | ⏳ |
| F26 | 手写体/多语种增强 | ⏳ |

## 非功能需求落地

| 类别 | 要求 | 落地方式 |
|---|---|---|
| 性能 | 冷启动 ≤1s | 首帧前同步读主题；`AppStore.init` 与首屏并行（`BrandLoading`） |
| 性能 | 缩略图按需解码 | `FileStore` 生成 400px 缩略图，列表只加载缩略图 |
| 隐私 | 数据不出端 | module.json5 无 INTERNET；无广告/统计 SDK 依赖 |
| 隐私 | 敏感数据加密 | HUKS AES-256-GCM；窗口隐私模式防截屏；解锁前字段脱敏 |
| 隐私 | 最小权限 | 仅 ACCESS_BIOMETRIC / PUBLISH_AGENT_REMINDER / VIBRATE；相机由系统代持 |
| 无障碍 | 对比度 / 朗读 | 文本 Token 对比度 ≥4.8:1；关键操作有 accessibilityText（按钮文字本身即语义） |
| 适老化 | 大字 / 长辈模式 | 长辈模式三大按钮页（`pages/SeniorHomePage.ets`）；字号随系统 fp 缩放 |
| 一多 | 手机/折叠/平板/PC | `common/Layout.ets` 断点 + `Index` 三形态（底部 Tab / 居中 / 三栏） |
| 稳定性 | 多页扫描内存 | 页面图长边 ≤3000px、JPEG q85；OCR 后立即释放 PixelMap；staging 及时清理 |

## 与需求文档的偏差（有意为之）

1. **不申请 CAMERA 权限**：文档扫描控件与系统相机选择器由系统 UI 代持相机，应用拿不到相机流 ——
   比文档要求的「首次点击扫描时申请相机权限」更克制，隐私卖点更强。设置页按真实情况展示「系统代持」。
2. **PDF 生成不依赖 PDF Kit**：改用自研 PDF 1.4 写入器 + UI 快照封面，避免 PDF 字体/系统版本差异，
   且保证所有设备（含模拟器、PC）都能导出；PDF Kit 仅用于导入/合并。
3. **小艺意图**：V1.0 提供应用内入口与路由骨架，正式 Intents Kit 注册需华为调试白名单，
   上架前按 `需求与设计文档.md` 3.4 的 F15 要求补齐声明文件与平台配置。
4. **报销包 Excel**：V1.0 用 UTF-8 CSV（财务导入通用、无第三方库依赖）；`.xlsx` 由系统表格识别控件直接产出，
   自研 xlsx 写入留待 V1.1 评估。
