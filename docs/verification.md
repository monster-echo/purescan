# PureScan 离线验收记录（V1.0）

> 交付环境说明：本仓库在**没有可用 DevEco Studio SDK / 模拟器**的沙箱中完成代码实现。
> 因此验收分两层：
>  - **A. 已完成（本环境可复现）**：纯逻辑宿主单测、工程静态检查、PDF 产物真实解析、素材/资源一致性；
>  - **B. 需在真机/模拟器补跑**：HAP 构建、UI 走查、系统 Kit 能力（文档扫描 / OCR / 生物识别 / IAP / 卡片 / 提醒）。
>
> B 类检查项与命令一并列在下面，方便在有 DevEco 的机器上一次性过一遍。

## A. 已完成（离线可复现）

### A1. 纯逻辑宿主单测（`tests/run.sh`）

覆盖 9 组、258 条断言（`all host tests passed`）：

| 测试文件 | 覆盖内容 |
|---|---|
| `tests/format.test.ts` | 金额分↔元、千分位、中文大写、全角/半角、日期归一化、到期天数、字节格式化 |
| `tests/validators.test.ts` | 统一社会信用代码校验位（含 3 个真实有效样例）、18 位身份证校验位、发票号码规则 |
| `tests/extract.test.ts` | 11 份演示扫描件分类全对；发票/合同/证件/表格字段抽取；低置信度机制；英文日期；费用类型 |
| `tests/search.test.ts` | 中文 bigram 分词、词元落库格式、全命中过滤、权重排序、命中摘要、税号检索 |
| `tests/expense.test.ts` | 勾选合计 ¥2,460.00、重复票号检测、全选/清空、报销包行数据、月份过滤、文件名 |
| `tests/csv.test.ts` | RFC4180 转义、UTF-8 BOM、表头/合计行、空报销单 |
| `tests/pdf.test.ts` | PDF 头/xref 偏移可定位/页数/A4 MediaBox/DCTDecode 图像/ASCII 封面/边界 |
| `tests/backup.test.ts` | 备份清单排除保险箱、序列化/解析、版本校验、命名规则 |
| `tests/validators.test.ts` 之外的规则兜底 | 见上（共 258 条断言） |

命令与结果：

```bash
$ TSC=/tmp/oh-ts/node_modules/typescript/lib/tsc.js tests/run.sh
== compiled ==
...
✅ all host tests passed
```

### A2. 工程静态验收（`scripts/check-project.py`）

检查：main_pages 路由存在性、module.json5 / form_config / shortcuts 资源引用、
`$r('app.color|media.xxx')` 资源存在性、相对 import 可解析、括号配平（含正则字面量处理）、
`sys.symbol` 白名单、TODO/占位残留。

```bash
$ python3 scripts/check-project.py
扫描源码 76 个文件
✅ 结论：PASS（路由 / 资源 / import / 括号 / 占位 全部通过）

$ python3 scripts/check-api.py
✅ 共享 API 一致：store / files / services 的调用点全部命中定义
```

### A3. PDF 产物真实解析（pypdf）

用 `logic/PdfWriter.buildPdf` 把两张真实演示扫描件（1280×1794 JPG）封成 3 页 PDF
（ASCII 封面 + 2 张 A4 图页），再用 `pypdf` 解析：

```
pages: 3
0 size 595.28 841.89 resources ['/Font']
1 size 595.28 841.89 resources ['/XObject', '/Font']
2 size 595.28 841.89 resources ['/XObject', '/Font']
page1 images: 1 first: (1280, 1794)
page2 images: 1 first: (1280, 1794)
```

即：页数、A4 页面尺寸、JPEG 图像对象、字体资源均正确；`sips` 渲染封面页截图确认排版正常。

### A4. 素材与设计资源

- `scripts/gen-ui-icons.py` 生成 18 个 fill 型 SVG（chevron / 3 个 Tab / 6 个分类 lead / 工具 / 空态 / 品牌）；
- `scripts/gen-icons.py` 生成 1024 分层图标（background / foreground）、256 启动图标、128 应用内品牌标；
- `scripts/gen-demo-papers.py` 生成 11 张 A4 演示扫描件（住宿/机票/餐饮/网约车/通行费/电费发票、
  租赁合同、顾问协议、身份证、护照、差旅明细表），与 `logic/DemoData.ts` 的 OCR 文本一一对应；
- 演示数据里的重复票号、低置信字段是**故意保留**的演示状态，单测依赖这些数值。

## B. 需在真机/模拟器补跑（有 DevEco 的机器）

### B1. 构建与安装

```bash
scripts/build.sh debug
# 预期产物：entry/build/default/outputs/default/entry-default-unsigned.hap
# 用 hap-sign-tool 本地签名 → hdc install → aa start -a EntryAbility -b com.purescan.app
```

需确认：
- [ ] `hvigorw assembleHap` 零错误（ArkTS 类型检查通过）
- [ ] 安装后能正常启动，首启隐私弹窗可同意/退出
- [ ] 二级页面路由（`main_pages.json` 14 个页面）均可 push/back，无白屏

### B2. 端侧能力

| 能力 | 验证方式 | 预期 |
|---|---|---|
| 文档扫描控件 | 手机点文档库右上相机 | 拉起系统扫描界面，支持自动裁边/多页，完成后进入处理页 |
| 端侧 OCR | 扫描一张真实发票 | ≤2.5s 出结果；字段大部分正确；低置信字段标琥珀点可校对 |
| 分类/抽取 | 扫描/导入发票、合同、证件各 1 份 | 分类正确；金额/税号/日期/到期日可校对保存 |
| 报销包 | 勾选 2-3 张发票 → 导出 | 生成 PDF（封面+每张 A4）与 CSV；分享面板可发送；PDF 无中文乱码 |
| 保险箱 | 文档详情 → 入保险箱 | 提示生物识别；解锁后可见；杀进程/退后台后重新锁定；截图被拦截 |
| 到期提醒 | 归档合同（有到期日） | 系统通知在设定日期前出现；未申请代理提醒权益时首页显示应用内倒计时 |
| 服务卡片 | 桌面添加三张卡片 | 快捷扫描可拉起；待报销金额随勾选变化；到期提醒显示天数 |
| IAP | 配置 AGC 商品后点 Pro 购买 | 拉起收银台；成功后设置页显示「终身买断」；恢复购买可用 |
| 深色模式 | 设置切换 | 全局 Token 即时切换，无白闪/错色 |
| 三栏工作台 | 平板横屏 / PC 2in1 | 侧栏 + 列表 + 详情三栏；宽度拖拽不破版 |
| 长辈模式 | 设置开启 | 进入三大按钮页；朗读按钮在支持的设备上发声 |

### B3. 上架前合规检查

- [ ] 应用图标/启动图替换为最终品牌稿
- [ ] AGC 商品 ID 与 `common/Constants.ets` 一致（`purescan_pro_lifetime` / `purescan_pro_annual`）
- [ ] 隐私政策/用户协议在线 URL 可访问，正文与 `rawfile/legal/` 一致
- [ ] 权限说明文案与 `module.json5` 实际权限一致（无 INTERNET / 无 CAMERA）
- [ ] 备案号、联系方式替换为真实主体信息
- [ ] 代理提醒权益申请邮件已发（hwpush@huawei.com），回执留档
- [ ] Intents Kit 调试白名单 / 小艺开放平台意图注册（若要上 F15）

## 已知无法在本环境验证的项（诚实清单）

1. **HAP 能否编译通过**：本环境 `/Applications/DevEco-Studio.app` 无读取权限、无 SDK 与 hvigor；
   已用 TypeScript 对纯逻辑层做严格编译（`strict: true`），但 `.ets` 的 ArkTS 类型检查未跑。
   建议首次构建时优先关注：`@ComponentV2` 装饰器用法、`bindSheet` 参数、`DocumentScanner` 组件签名。
2. **UI 视觉走查 / 截图**：无模拟器，未产出真机截图；视觉规范以 `prototype.html` 与 Design Tokens 为准。
3. **系统 Kit 行为**：文档扫描、OCR、NL 实体、生物识别、IAP、卡片、代理提醒都依赖真机系统服务，
   模拟器上多数不可用或降级，需按 B2 表逐项验收。
