import { promptAction } from '@kit.ArkUI';
import { AppStore } from '../services/AppStore';
import { Layout } from '../common/Layout';
import { ArchiveDoc, categoryIcon, categoryLabel } from '../logic/Model';
import { searchDocuments } from '../logic/SearchIndex';
import { PageShell } from '../components/PageShell';
import { HdsSearch } from '../components/HdsSearch';
import { HdsSegment } from '../components/HdsSegment';
import { HdsGroup } from '../components/HdsGroup';
import { DocRow } from '../components/DocRow';
import { EmptyState } from '../components/EmptyState';
import { SubHeader } from '../components/SubHeader';

type SearchCategory = 'all' | 'invoice' | 'contract' | 'vault';

/** 一条命中：doc + 内存打分 + OCR 命中摘要。 */
interface SearchHitView {
  doc: ArchiveDoc;
  score: number;
  snippet: string;
}

const MAX_RENDER_HITS: number = 300;
const SEARCH_DEBOUNCE_MS: number = 200;

/**
 * 全文搜索页（P07 · 设计文档 F07）。
 *
 * 检索链路（与 AppStore.filteredLibraryDocs 一致，但面向万级数据）：
 *  输入 → store.searchViaRepository(query)（RDB 词元候选，1 万份仍在百毫秒级）
 *       → searchDocuments(candidates, query)（内存按标题/字段/标签/OCR 权重重新排序）
 *       → buildSnippet 生成命中摘要。
 *
 * 交互：
 *  - 输入即搜（200ms 防抖 + 请求序号防竞态）；分类胶囊（全部/发票/合同/保险箱）在前端过滤；
 *  - 空输入展示「搜索建议」（电费/住宿/税号，点击直接检索）+「最近归档」（store.docs 前 8 条）；
 *  - 命中 ≤300 条一次性渲染，超过只渲染前 300 条并提示；点击结果进入 pages/DocumentDetailPage。
 *
 * 降级：
 *  - RDB 未就绪 / 查询异常 → 退回 store.docs 内存检索；
 *  - 保险箱锁定时不返回加密证件，空态提供原地解锁入口；
 *  - 详情页打开失败 toast 提示，页面不崩。
 */
@Entry
@ComponentV2
struct SearchPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local query: string = '';
  @Local category: SearchCategory = 'all';
  @Local hits: SearchHitView[] = [];
  @Local loading: boolean = false;

  private debounceTimer: number = -1;
  private searchSeq: number = 0;

  aboutToAppear(): void {
    // 从文档库搜索框进入时带上已有关键词，避免用户重复输入
    this.query = this.store.libraryQuery;
    if (this.query.trim().length > 0) {
      this.searchNow();
    }
  }

  aboutToDisappear(): void {
    if (this.debounceTimer >= 0) {
      clearTimeout(this.debounceTimer);
      this.debounceTimer = -1;
    }
    this.searchSeq++; // 让在途请求结果失效
  }

  private goBack(): void {
    try {
      this.getUIContext().getRouter().back();
    } catch (_e) {
      // 路由栈异常时保持当前页
    }
  }

  private openDoc(docId: string): void {
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/DocumentDetailPage',
      params: { docId: docId }
    }).catch(() => {
      promptAction.showToast({ message: '文档详情打开失败，请重试' });
    });
  }

  // ---------------- 检索 ----------------
  private onQueryChange(value: string): void {
    this.query = value;
    if (value.trim().length === 0) {
      if (this.debounceTimer >= 0) {
        clearTimeout(this.debounceTimer);
        this.debounceTimer = -1;
      }
      this.searchSeq++;
      this.hits = [];
      this.loading = false;
      return;
    }
    this.scheduleSearch();
  }

  private scheduleSearch(): void {
    if (this.debounceTimer >= 0) {
      clearTimeout(this.debounceTimer);
    }
    this.debounceTimer = setTimeout(() => {
      this.debounceTimer = -1;
      this.searchNow();
    }, SEARCH_DEBOUNCE_MS);
  }

  /** 立即检索（防抖到期 / 点击建议词 / 回车时调用）。 */
  private searchNow(): void {
    if (this.debounceTimer >= 0) {
      clearTimeout(this.debounceTimer);
      this.debounceTimer = -1;
    }
    const query = this.query.trim();
    if (query.length === 0) {
      this.hits = [];
      this.loading = false;
      this.searchSeq++;
      return;
    }
    this.loading = true;
    const seq = ++this.searchSeq;
    this.executeSearch(query, seq).catch(() => {
      if (seq === this.searchSeq) {
        this.hits = [];
        this.loading = false;
      }
    });
  }

  private async executeSearch(query: string, seq: number): Promise<void> {
    let candidates: ArchiveDoc[] = [];
    try {
      candidates = await this.store.searchViaRepository(query);
    } catch (_e) {
      // RDB 未就绪 / 查询异常：退回内存检索，保证小数据量下仍可搜
      candidates = this.store.docs;
    }
    // RDB 词元索引可能缺失（老数据 / 演示环境）：小数据量时用全量内存兜底
    if (candidates.length === 0 && this.store.docs.length <= 300) {
      candidates = this.store.docs;
    }
    if (seq !== this.searchSeq) {
      return; // 已有更新的输入，丢弃本次结果
    }
    // searchDocuments 返回的是匿名对象，ArkTS 不允许匿名对象类型 → 显式装入 SearchHitView
    const raw = searchDocuments(candidates, query);
    const list: SearchHitView[] = [];
    for (let i = 0; i < raw.length; i++) {
      const hit: SearchHitView = {
        doc: raw[i].doc,
        score: raw[i].score,
        snippet: raw[i].snippet
      };
      list.push(hit);
    }
    this.hits = list;
    this.loading = false;
  }

  private applySuggestion(word: string): void {
    this.query = word;
    if (this.debounceTimer >= 0) {
      clearTimeout(this.debounceTimer);
      this.debounceTimer = -1;
    }
    this.searchNow();
  }

  // ---------------- 分类过滤 ----------------
  private categoryIndex(): number {
    if (this.category === 'invoice') return 1;
    if (this.category === 'contract') return 2;
    if (this.category === 'vault') return 3;
    return 0;
  }

  private categoryOf(index: number): SearchCategory {
    if (index === 1) return 'invoice';
    if (index === 2) return 'contract';
    if (index === 3) return 'vault';
    return 'all';
  }

  private matchesCategory(doc: ArchiveDoc): boolean {
    if (this.category === 'invoice') return doc.category === 'invoice' && !doc.inVault;
    if (this.category === 'contract') return doc.category === 'contract' && !doc.inVault;
    if (this.category === 'vault') return doc.inVault;
    return true;
  }

  private filteredHits(): SearchHitView[] {
    if (this.category === 'all') {
      return this.hits;
    }
    return this.hits.filter((hit) => this.matchesCategory(hit.doc));
  }

  private visibleHits(): SearchHitView[] {
    const list = this.filteredHits();
    return list.length > MAX_RENDER_HITS ? list.slice(0, MAX_RENDER_HITS) : list;
  }

  private recentDocs(): ArchiveDoc[] {
    const list = this.store.docs.filter((doc) => {
      if (!this.store.vaultUnlocked && doc.inVault) return false;
      return this.matchesCategory(doc);
    });
    return list.slice(0, 8);
  }

  private vaultLockedEmpty(): boolean {
    return this.category === 'vault' && !this.store.vaultUnlocked;
  }

  private emptyActionText(): string {
    if (this.vaultLockedEmpty()) return '解锁保险箱';
    return '清空关键词';
  }

  private onEmptyAction(): void {
    if (this.vaultLockedEmpty()) {
      this.unlockVault();
      return;
    }
    this.query = '';
    this.hits = [];
    this.loading = false;
  }

  private async unlockVault(): Promise<void> {
    const result = await this.store.unlockVault();
    if (!result.ok) {
      promptAction.showToast({ message: result.message });
      return;
    }
    promptAction.showToast({ message: '保险箱已解锁' });
    this.searchNow();
  }

  // ---------------- UI ----------------
  @Builder
  topBar() {
    Row({ space: 6 }) {
      Column() {
        Image($r('app.media.ic_chevron_left'))
          .width(18)
          .height(18)
          .fillColor($r('app.color.text_primary'))
      }
      .width(36)
      .height(36)
      .borderRadius(18)
      .backgroundColor($r('app.color.ctrl_fill'))
      .justifyContent(FlexAlign.Center)
      .accessibilityText('返回')
      .onClick(() => this.goBack())

      Column() {
        HdsSearch({
          placeholder: '搜索票据、税号、全文',
          text: this.query,
          onTextChange: (value: string) => this.onQueryChange(value),
          onSubmit: () => this.searchNow()
        })
      }
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 12, right: 16, top: 6, bottom: 8 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  segmentRow() {
    Row() {
      HdsSegment({
        items: ['全部', '发票', '合同', '保险箱'],
        selectedIndex: this.categoryIndex(),
        onSelect: (index: number) => {
          this.category = this.categoryOf(index);
        }
      })
    }
    .width('100%')
    .padding({ left: 16, right: 16, bottom: 8 })
  }

  @Builder
  loadingRow() {
    Row({ space: 8 }) {
      LoadingProgress()
        .width(15)
        .height(15)
        .color($r('app.color.brand_primary'))
      Text('端侧检索中…')
        .fontSize(11.5)
        .fontColor($r('app.color.text_secondary'))
      Blank()
    }
    .width('100%')
    .padding({ left: 20, right: 20, bottom: 4 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  suggestionChips() {
    Row({ space: 8 }) {
      ForEach(['电费', '住宿', '税号'], (word: string, index: number) => {
        Text(word)
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .borderRadius(14)
          .backgroundColor($r('app.color.fill_subtle'))
          .onClick(() => this.applySuggestion(word))
      }, (word: string, index: number) => `${index}_${word}`)
    }
    .width('100%')
  }

  @Builder
  resultRow(hit: SearchHitView, showDivider: boolean) {
    Column() {
      Row({ space: 12 }) {
        Column() {
          Image($r(`app.media.${categoryIcon(hit.doc.category)}`))
            .width(16)
            .height(16)
            .fillColor($r('app.color.text_secondary'))
        }
        .width(28)
        .height(34)
        .borderRadius(7)
        .backgroundColor($r('app.color.fill_subtle'))
        .border({ width: 0.5, color: $r('app.color.border_hairline') })
        .justifyContent(FlexAlign.Center)

        Column({ space: 3 }) {
          Text(hit.doc.title)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(`${hit.doc.date} · ${hit.doc.inVault ? '保险箱' : categoryLabel(hit.doc.category)}`)
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          if (hit.snippet.length > 0) {
            Text(hit.snippet)
              .fontSize(11.5)
              .lineHeight(17)
              .fontColor($r('app.color.text_secondary'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Image($r('app.media.ic_chevron_right'))
          .width(16)
          .height(16)
          .fillColor($r('app.color.text_muted'))
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      if (showDivider) {
        Divider()
          .color($r('app.color.divider'))
          .margin({ left: 56 })
      }
    }
    .width('100%')
    .onClick(() => this.openDoc(hit.doc.id))
  }

  @Builder
  resultsView() {
    Column({ space: 6 }) {
      SubHeader({
        title: '搜索结果',
        valueText: `${this.filteredHits().length} 条`
      })

      if (this.visibleHits().length === 0) {
        EmptyState({
          icon: $r('app.media.ic_empty_scan'),
          title: this.vaultLockedEmpty() ? '保险箱已锁定' : '没有找到相关文档',
          subtitle: this.vaultLockedEmpty()
            ? '加密证件与合同仅在保险箱解锁后可被检索，解锁后会自动重新搜索。'
            : '换个关键词，或清空分类筛选再试；也可以试试更短的关键词。',
          actionText: this.emptyActionText(),
          onAction: () => this.onEmptyAction()
        })
      } else {
        Column() {
          ForEach(this.visibleHits(), (hit: SearchHitView, index: number) => {
            this.resultRow(hit, index < this.visibleHits().length - 1)
          }, (hit: SearchHitView, index: number) =>
          `${hit.doc.id}_${hit.doc.updatedAt}_${index}_${this.query}`)
        }
        .width('100%')
        .borderRadius(16)
        .backgroundColor($r('app.color.bg_card'))
        .border({ width: 0.5, color: $r('app.color.divider') })
        .clip(true)

        if (this.filteredHits().length > MAX_RENDER_HITS) {
          Text(`结果较多，仅显示前 ${MAX_RENDER_HITS} 条，请输入更精确的关键词。`)
            .fontSize(11)
            .fontColor($r('app.color.text_muted'))
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 12 })
        }
      }
    }
    .width('100%')
  }

  @Builder
  idleView() {
    Column({ space: 6 }) {
      SubHeader({ title: '搜索建议' })
      this.suggestionChips()

      SubHeader({ title: '最近归档', valueText: `${this.recentDocs().length} 份` })
      if (this.recentDocs().length === 0) {
        EmptyState({
          icon: $r('app.media.ic_empty_scan'),
          title: '还没有归档文档',
          subtitle: '扫描或用系统文件选择器导入第一份文档后，就能在这里按标题、税号与 OCR 全文检索。'
        })
      } else {
        HdsGroup() {
          ForEach(this.recentDocs(), (doc: ArchiveDoc, index: number) => {
            DocRow({
              doc: doc,
              showDivider: index < this.recentDocs().length - 1,
              onTap: () => this.openDoc(doc.id)
            })
          }, (doc: ArchiveDoc, index: number) => `${doc.id}_${doc.updatedAt}`)
        }
      }

      Row({ space: 6 }) {
        Image($r('app.media.ic_shield_offline'))
          .width(12)
          .height(12)
          .fillColor($r('app.color.text_muted'))
        Text('检索在端侧完成，OCR 全文与字段不会离开本机')
          .fontSize(10.5)
          .fontColor($r('app.color.text_muted'))
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ top: 16, bottom: 8 })
    }
    .width('100%')
  }

  build() {
    Stack() {
      PageShell({
        breakpoint: this.store.currentBreakpoint,
        maxWidth: Layout.listMax(this.store.currentBreakpoint)
      }) {
        Column() {
          this.topBar()
          this.segmentRow()

          if (this.loading) {
            this.loadingRow()
          }

          Scroll() {
            Column() {
              if (this.query.trim().length === 0) {
                this.idleView()
              } else {
                this.resultsView()
              }
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 2, bottom: 24 })
          }
        .align(Alignment.Top)
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
  }
}
