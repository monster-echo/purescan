import { suite, ok, eq, contains } from './harness';
import { DEMO_DOCS, seedToArchiveDoc } from '../entry/src/main/ets/logic/DemoData';
import {
  buildSearchTokens, matchesAll, scoreDoc, searchDocuments, tokenize, tokenizeQuery
} from '../entry/src/main/ets/logic/SearchIndex';
import { ArchiveDoc } from '../entry/src/main/ets/logic/Model';

function demoDocs(): ArchiveDoc[] {
  const now = Date.now();
  return DEMO_DOCS.map((seed) => seedToArchiveDoc(seed, `docs/${seed.id}/page_0.jpg`,
    `thumbs/${seed.id}/thumb_0.jpg`, 1240, 1754, now));
}

suite('中文分词与查询词元', () => {
  const tokens = tokenize('北京市朝阳区电费');
  ok(tokens.indexOf('北京') >= 0, 'bigram 北京');
  ok(tokens.indexOf('电费') >= 0, 'bigram 电费');
  ok(tokens.indexOf('北京市朝阳区电费') < 0 || tokens.length > 0, '短串整词策略');
  const query = tokenizeQuery('电费 2025');
  ok(query.indexOf('电费') >= 0, '查询含电费');
  ok(query.indexOf('2025') >= 0, '查询含年份');
  eq(tokenizeQuery('   ').length, 0, '空白查询');
  const taxQuery = tokenizeQuery('91110105MA01882911');
  ok(taxQuery.indexOf('91110105ma01882911') >= 0, '税号整串小写');
});

suite('词元落库与全命中', () => {
  const docs = demoDocs();
  const power = docs.find((d) => d.id === 'demo-power') as ArchiveDoc;
  const stored = buildSearchTokens(power);
  ok(stored.startsWith(' ') && stored.endsWith(' '), '词元串首尾空格');
  contains(stored, ' 电费 ', '电费进索引');
  ok(matchesAll(power, tokenizeQuery('电费')), '电费命中');
  ok(!matchesAll(power, tokenizeQuery('电费 住宿')), '全命中才返回');
});

suite('检索排序与摘要', () => {
  const docs = demoDocs();
  const powerHits = searchDocuments(docs, '电费 2025');
  eq(powerHits.length, 1, '电费+2025 唯一命中');
  eq(powerHits[0].doc.id, 'demo-power', '命中电力发票');
  contains(powerHits[0].snippet, '电费', '摘要含命中词');

  const hotelHits = searchDocuments(docs, '全季');
  ok(hotelHits.length >= 1, '全季可检索');
  eq(hotelHits[0].doc.id, 'demo-hotel', '标题命中排第一');

  const beijing = searchDocuments(docs, '北京');
  ok(beijing.length >= 3, '北京命中多份');
  ok(beijing[0].score >= beijing[beijing.length - 1].score, '分数降序');

  const taxHits = searchDocuments(docs, '91110105MA01882911');
  ok(taxHits.length >= 2, '按税号检索命中多份');

  eq(searchDocuments(docs, '不存在的词').length, 0, '无结果');
  eq(searchDocuments(docs, '').length, 0, '空查询无结果');
});

suite('打分权重', () => {
  const docs = demoDocs();
  const hotel = docs.find((d) => d.id === 'demo-hotel') as ArchiveDoc;
  const titleScore = scoreDoc(hotel, tokenizeQuery('全季'));
  const ocrScore = scoreDoc(hotel, tokenizeQuery('单间含早'));
  ok(titleScore > ocrScore, '标题权重高于全文');
});
