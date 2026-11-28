# PureScan 净扫 · 工程记忆

适用 `PureScan/`（`com.purescan.app`）。只记「代码里看不出来、或者踩过一次还会再踩」的经验。
新人/新 Agent 接手前先读本文件，再读 `README.md` 与 `需求与设计文档.md`。

## 构建 / 装机 / 截图

```bash
# 命令行构建 debug HAP（DevEco Studio 自带工具链）
scripts/build.sh debug
# → entry/build/default/outputs/default/entry-default-unsigned.hap

export PATH="/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains:$PATH"
# 未签名 HAP 直装必失败（sign info inconsistent）；先用 hap-sign-tool 本地签名再 hdc install
# hdc -t 127.0.0.1:5561 install -r <signed>.hap
# hdc shell "aa start -a EntryAbility -b com.purescan.app"
# hdc shell "snapshot_display -f /data/local/tmp/x.jpeg"   # 后缀必须 .jpeg
```

- **文档扫描控件（Vision Kit `DocumentScanner`）不支持模拟器**，只支持 phone / tablet；PC/2in1 也没有。
  因此必须有降级路径：`ScanPage` 用 `canIUse('SystemCapability.AI.Component.DocScan')` 判定，
  不支持时走系统相机选择器 + 相册导入 + 本工程自建取景页。
- `DocumentScanner` **不允许被其它组件或窗口遮挡**：不要在它上面盖自己的导航/标题栏，退出靠控件自身
  的返回或 `onResult(-1)` 回调。
- 系统相机选择器 `cameraPicker.pick` 返回的 URI 是公共媒体路径：**读进内存后立刻复制进应用沙箱**，
  不持久化授权，也不长期持有外部 URI（否则重启后死链）。
- 本机开发环境若没有 DevEco SDK（沙箱/CI），**HAP 无法构建**，但 `tests/run.sh` 与
  `scripts/check-project.py` 仍然可跑，先把这两关跑绿再交给有 DevEco 的机器。

## 测试与静态验收

```bash
# 1) 纯逻辑宿主单测（258 条断言，几秒）
TSC=/path/to/typescript/lib/tsc.js tests/run.sh
#   本机没装 tsc 时可 npm i -D typescript 后从 node_modules 指过去；
#   DevEco 自带的在 /Applications/DevEco-Studio.app/Contents/tools/ohpm/node_modules/typescript/lib/tsc.js

# 2) 工程静态检查（路由/资源/import/括号/sys.symbol/占位）
python3 scripts/check-project.py        # 必须输出「结论：PASS」
python3 scripts/check-api.py            # 共享 API 成员一致性

# 3) 一键
scripts/verify.sh
```

- **能放进 `logic/*.ts` 就绝不放 `services/*.ets`**：`.ts` 纯逻辑才能被 Node 单测覆盖。
  金额、日期、分类、抽取、检索、CSV、PDF 字节、备份清单全部在 `logic/`，改这些规则必须同步补测试。
- PDF 只靠单测不够，实际验证过一个真实样例：用 `logic/PdfWriter.buildPdf` 把两张演示 JPEG 封成 3 页 PDF，
  再用 `pypdf` 打开校验（3 页 / A4 MediaBox 595.28×841.89 / 每页 1 个 DCTDecode 图像 / xref 偏移可定位）。
  改了 writer 之后请重复这一步。

## 设计规范（评审硬指标）

- **颜色只许用 Token**：所有 UI 颜色走 `$r('app.color.*')`，禁止组件里写死 `#0A59F7` 之类（卡片/表单 UI 例外，
  卡片跑在独立进程且不跟随应用资源限定词）。`resources/base/element/color.json` 与 `dark/` 必须同名同步。
- **唯一品牌色** `#0A59F7`（深色 `#3B82F6`），占比 ≤ 8%；语义色只允许 6px 圆点或破坏性文字，
  禁止大块彩底、禁止彩色径向渐变/流光。
- **chevron / 返回箭头必须用 16×16 SVG**（`ic_chevron_right.svg` / `ic_chevron_left.svg`）+ `.fillColor()`。
  `SymbolGlyph(sys.symbol.chevron_right)` 的实测占位只有约 7.5×14vp，宽击穿华为评审「图标 ≥8vp」强制线。
- `sys.symbol` 只用 `scripts/sys_symbols.txt` 白名单里的名字（来自已上架工程的真实使用）；
  白名单外的图标自己画 fill 型 SVG 放 `resources/base/media/`，因为 `Image.fillColor` 只给 **fill** 着色，描边不生效。
- 关键组件尺寸（与原型/设计文档一致，改之前先对照 prototype.html）：
  导航标题 26fp SemiBold、图标圆钮 36×36、搜索框 36 高 / 18 圆角、分段器 34 高 / 999 圆角、
  ListItemGroup 16 圆角 / 行高 ≥52、Toggle 44×24、bindSheet 28 顶部圆角、CustomDialog 24 圆角双按钮十字细线。
- 金额/日期/百分比需要 `font-variant-numeric: tabular-nums` 的视觉等价物：用等宽数字排版（当前用固定字号 + 右对齐）。

## 权限与隐私（产品底线，改代码前先想清楚）

- `module.json5` **不要**声明 `ohos.permission.INTERNET`。这是「不上云」的架构级证明；
  如果某个 Kit（如 IAP）在目标系统版本上确实要求联网权限，先确认官方文档，再单独评估并在 README/隐私政策同步说明，
  不要为了让某个功能「先跑起来」偷偷加。
- 也**不要**声明 `ohos.permission.CAMERA`：拍摄由系统文档扫描控件 / 系统相机选择器代持，本应用拿不到相机流。
  相册/文件读取只用 `PhotoViewPicker` / `DocumentViewPicker` 系统安全选择器，不用 `READ_IMAGEVIDEO`。
- 已声明权限只有：`ACCESS_BIOMETRIC`（保险箱）、`PUBLISH_AGENT_REMINDER`（到期提醒）、`VIBRATE`（扫描反馈）。
- 保险箱密钥：HUKS 生成不可导出 AES-256 根密钥，别名 `purescan_vault_aes256_v1`；
  文件格式 `vault/{docId}/page_n.enc = [12B nonce][cipher||16B tag]`，AAD 固定 `PureScanVaultV1`。
  **不要**降级成明文兜底或固定 IV；改格式必须兼容旧密文（或提供迁移），否则用户证件会打不开。
- 生物识别失败/设备未设置锁屏密码时**不允许假解锁**；消息要能指导用户去系统设置。模拟器上保险箱保持锁定是预期行为。
- 打开保险箱期间调用 `ThemeManager.setPrivacyMode(true)`（防截屏/多任务明文），锁定后必须释放已解密 PixelMap。

## PDF / 报表

- 主路径不依赖 PDF Kit：`logic/PdfWriter.ts` 自研 PDF 1.4（JPEG 直嵌 DCTDecode）。
  封面由 UI `componentSnapshot.createFromBuilder` 渲染 A4 排版成图（中文排版随 UI），再作为 PDF 首页。
  这样任何设备都能导出且没有字体缺失问题；PDF Kit 只用于「导入 PDF」「合并 PDF」，且用 `canIUse` 守护。
- 报销包 = 封面 + 勾选发票的首页图（每张 A4）+ CSV 汇总；重复票号在 CSV/PDF 里标注但不阻塞导出。
- 导出文件名：`报销包_YYYY-MM.pdf` / `报销汇总_YYYY-MM.csv`；一律无水印、无推广。
- **免费额度唯一来源** `logic/Model.ts` 的 `FREE_LIMITS`（扫描 10 页/次、归档 100 份、保险箱 3 份、
  提醒 3 条、报销包免费 1 次）。`AppStore` 的 `canXxx()` 只是读取它，不要在页面里再写死数字。
- 报销包免费次数记在 preferences `expense_export_count`；重置数据不清这个计数（防止刷免费额度）。

## 本地存储 / 检索

- 沙箱目录：`docs/{docId}/page_n.jpg`、`thumbs/{docId}/thumb_n.jpg`、`vault/{docId}/page_n.enc`、
  `staging/{sessionId}/*`、`exports/`。数据库里只存**相对路径**（`FileStore.abs/rel` 负责转换），换机路径变化不炸。
- RDB 三张表：`documents` / `document_pages` / `reminders`；`documents.search_tokens` 存空格包裹的词元串
  （中文 bigram + 英文/数字词，`logic/SearchIndex.tokenize`）。查询用多个 `LIKE '% token %'` AND 过滤，
  再在内存按权重排序。**不要**把整篇 OCR 直接 LIKE，也不要把 `search_tokens` 写成无首尾空格的拼接（子串误命中）。
- 扫描/导入的临时页必须清：保存/取消/重拍都要 `FileStore.clearStaging(sessionId)`，
  否则 `staging/` 会越积越大；进程被杀留下的孤儿目录由 `AppStore.init` 里的
  `FileStore.clearAllStaging()` 在下次启动统一回收。
- 「抹除全部数据」要同时：取消代理提醒、清 RDB、清沙箱、退出保险箱、刷新卡片；Pro 权益与隐私同意状态不清。

## 卡片 / 外部唤起

- 三张卡片共用一个 `EntryFormAbility`，`form_config.json` 里 3 个 form 各自指向 `widget/pages/*.ets`。
  卡片数据只读 preferences 里的 `home_card_snapshot`（`HomeCards` 负责写入/推送），**卡片进程不要打开 RDB / 不要调 OCR**。
- 卡片点按统一 `postCardAction({action:'router', abilityName:'EntryAbility', params:{menuCode:'scan'|'expense'|'library'}})`；
  `EntryAbility.intake()` 暂存到 `AppStore.pendingMenuCode`，`Index` 在 store 初始化后统一消费
  （Index 与 `AppStore.init` 并行，不能假设 `initialized` 已为 true）。
- 外部文件「用净扫打开」：`want.uri` → PDF 进 `PdfImportPage`；图片进 staging 后直接进 `ScanProcessPage`。

## 素材 / 演示数据

- 图标与演示扫描件都是脚本生成，改脚本后重跑，不要把生成物手工改回去：
  - `scripts/gen-icons.py`：应用分层图标 / 启动图标 / 应用内品牌标；
  - `scripts/gen-ui-icons.py`：18 个 fill 型 UI SVG（chevron / tab / 分类 / 工具 / 品牌）；
  - `scripts/gen-demo-papers.py`：11 张 A4 演示扫描件（发票 / 合同 / 身份证 / 护照 / 表格），
    与 `logic/DemoData.ts` 里的 OCR 文本、结构化字段保持一一对应 —— **改演示件文字必须同步改 DemoData 与单测**。
- 演示数据里的重复票号（住宿与通行费同号）是故意留的，用来演示报销单查重；不要「修好」。
- 演示件金额/日期是 2026-11 的固定值，单测断言直接依赖这些数字（`tests/expense.test.ts` 的 ¥2,460.00 等）。

## 已知限制 / 后续

- V1.0 未接：OFD 发票解析、`.psbak` 导入恢复、表格识别合并单元格优化、HMAF 小艺智能体、分布式同步、签名批注、
  离线 TTS 增强（长辈模式朗读走 Core Speech Kit，能力不支持时给明确提示）。
- 代理提醒在手机/平板/PC 受华为侧管控，未申请权益时 `publishReminder` 失败 → 记录 `reminderId=-1`，
  首页/设置页显示「应用内倒计时」；不要为了这点把整个归档流程拦住。
- PC 三栏里的 UDMF 拖拽导出是 V1.1 项；当前详情页只提供导出 + 系统分享。
- 设计 5.6 的触感反馈（绿框吸附 / 保存轻震）尚未接 SensorServiceKit vibrator；扫描页全屏沉浸
  目前靠 `expandSafeArea` + safeTop/safeBottom 占位，未在 EntryAbility 统一 `setWindowLayoutFullScreen`。
- 本仓库交付时**未在真机/模拟器上跑过**（执行环境没有可用的 DevEco SDK 与模拟器）；
  `README` 第 6 节与 `docs/verification.md` 列了已完成的离线验收项与需要在真机补跑的项目。

## 本轮实测坑（2026-11-28）

- `@Entry` 页面的根节点必须是系统容器，不能直接是 `PageShell` 这种自定义组件；统一用 `Stack(){ PageShell(...){...} }.width('100%').height('100%')`。
- `form_config.json` 的 `supportDimensions` 不能用 `4*2`，合法值只有 `1*2/2*2/2*4/4*4/1*1/6*4/2*3/3*3`。
- 自定义组件 `@Param` 不能叫 `size`，会和 `CustomComponent.size` 冲突；`ProgressRing` 已改 `diameter`，`CheckCircle` 已改 `boxSize`。
- 主页面内容会被底部 Dock 侵入时，给 Dock 增加底部安全区 padding，并给内容容器 `.clip(true)`。
