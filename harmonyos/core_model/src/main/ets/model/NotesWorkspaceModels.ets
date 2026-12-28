import { Book } from './BookModels';
import {
  AnnotationColor,
  BookBookmarkRecord,
  HighlightNoteRecord,
  HighlightStyle,
  normalizeAnnotationColor,
  normalizeHighlightStyle,
  normalizeHighlightTags,
} from './PersistenceModels';
import { epochMsToLocalDateKey, shiftDateKey } from './ReadingStatsAndSyncMerge';

export type NotesKindFilter = 'all' | 'thoughts' | 'highlights';
export type NotesSortOrder = 'recent' | 'chapter' | 'book_count';

export interface NotesBookWorkspaceGroup {
  bookId: string;
  bookTitle: string;
  bookAuthor: string;
  latestUpdatedAt: number;
  totalCount: number;
  thoughtCount: number;
  highlightOnlyCount: number;
  yellowCount: number;
  blueCount: number;
  greenCount: number;
  pinkCount: number;
  purpleCount?: number;
  notes: HighlightNoteRecord[];
}

export interface DailyNoteBar {
  dateKey: string;
  label: string;
  count: number;
}

export interface NoteColorDistributionItem {
  color: AnnotationColor;
  label: string;
  count: number;
  ratio: number;
}

export interface BookNotesRank {
  bookId: string;
  bookTitle: string;
  bookAuthor: string;
  totalCount: number;
  thoughtCount: number;
  latestUpdatedAt: number;
}

export interface NotesStatsSnapshot {
  totalNotesCount: number;
  thoughtsCount: number;
  highlightOnlyCount: number;
  annotatedBooksCount: number;
  todayNotesCount: number;
  weekNotesCount: number;
  last7Days: DailyNoteBar[];
  colorDistribution: NoteColorDistributionItem[];
  topBooks: BookNotesRank[];
}

export function annotationColorLabel(color: AnnotationColor | string): string {
  const c = normalizeAnnotationColor(color);
  if (c === 'blue') {
    return '海蓝';
  }
  if (c === 'green') {
    return '青绿';
  }
  if (c === 'pink') {
    return '樱粉';
  }
  if (c === 'purple') {
    return '紫罗兰';
  }
  return '鹅黄';
}

export function createEmptyNotesStatsSnapshot(
  todayDateKey: string = epochMsToLocalDateKey(Date.now()),
): NotesStatsSnapshot {
  const emptyDays: DailyNoteBar[] = [];
  for (let offset = -6; offset <= 0; offset++) {
    const dk = shiftDateKey(todayDateKey, offset);
    const label = dk.length >= 10 ? dk.substring(5) : dk;
    emptyDays.push({ dateKey: dk, label: label, count: 0 });
  }
  const emptyColors: NoteColorDistributionItem[] = [
    { color: 'yellow', label: '鹅黄', count: 0, ratio: 0 },
    { color: 'blue', label: '海蓝', count: 0, ratio: 0 },
    { color: 'green', label: '青绿', count: 0, ratio: 0 },
    { color: 'pink', label: '樱粉', count: 0, ratio: 0 },
    { color: 'purple', label: '紫罗兰', count: 0, ratio: 0 },
  ];
  return {
    totalNotesCount: 0,
    thoughtsCount: 0,
    highlightOnlyCount: 0,
    annotatedBooksCount: 0,
    todayNotesCount: 0,
    weekNotesCount: 0,
    last7Days: emptyDays,
    colorDistribution: emptyColors,
    topBooks: [],
  };
}

export interface NoteTagSummary {
  tag: string;
  count: number;
}

export interface DailyReviewCandidate {
  note: HighlightNoteRecord;
  bookTitle: string;
  bookAuthor: string;
}

export function highlightStyleLabel(style?: HighlightStyle | string): string {
  const s = normalizeHighlightStyle(style);
  if (s === 'underline') { return '直线'; }
  if (s === 'wave') { return '波浪线'; }
  return '马克笔';
}

export function collectAvailableNoteTags(notes: HighlightNoteRecord[]): NoteTagSummary[] {
  const counts: Map<string, number> = new Map<string, number>();
  for (let i = 0; i < notes.length; i++) {
    const n = notes[i];
    if (n.deleted) { continue; }
    const normTags = normalizeHighlightTags(n.tags);
    for (let j = 0; j < normTags.length; j++) {
      const t = normTags[j];
      counts.set(t, (counts.get(t) ?? 0) + 1);
    }
  }
  const out: NoteTagSummary[] = [];
  counts.forEach((count: number, tag: string) => {
    out.push({ tag, count });
  });
  out.sort((a: NoteTagSummary, b: NoteTagSummary): number => {
    if (a.count !== b.count) { return b.count - a.count; }
    return a.tag.localeCompare(b.tag);
  });
  return out;
}

export function pickDailyReviewCandidates(
  notes: HighlightNoteRecord[],
  books: Book[],
  todayDateKey: string = epochMsToLocalDateKey(Date.now()),
): DailyReviewCandidate[] {
  const active: HighlightNoteRecord[] = [];
  for (let i = 0; i < notes.length; i++) {
    const n = notes[i];
    if (!n.deleted && n.quoteText.trim().length > 0) {
      active.push(n);
    }
  }
  if (active.length === 0) { return []; }
  const bookMap: Map<string, Book> = new Map<string, Book>();
  for (let i = 0; i < books.length; i++) {
    bookMap.set(books[i].bookId, books[i]);
  }
  const prioritized = active.slice().sort((a: HighlightNoteRecord, b: HighlightNoteRecord): number => {
    const aThought = a.noteText.trim().length > 0 ? 1 : 0;
    const bThought = b.noteText.trim().length > 0 ? 1 : 0;
    if (aThought !== bThought) { return bThought - aThought; }
    const aTag = (a.tags !== undefined && a.tags.length > 0) ? 1 : 0;
    const bTag = (b.tags !== undefined && b.tags.length > 0) ? 1 : 0;
    if (aTag !== bTag) { return bTag - aTag; }
    if (a.updatedAt !== b.updatedAt) { return b.updatedAt - a.updatedAt; }
    return a.id.localeCompare(b.id);
  });
  let hash = 17;
  for (let i = 0; i < todayDateKey.length; i++) {
    hash = ((hash * 31) + todayDateKey.charCodeAt(i)) & 0x7fffffff;
  }
  const shift = hash % prioritized.length;
  const rotated: DailyReviewCandidate[] = [];
  for (let i = 0; i < prioritized.length; i++) {
    const n = prioritized[(i + shift) % prioritized.length];
    const b = bookMap.get(n.bookId);
    rotated.push({
      note: n,
      bookTitle: b !== undefined && b.title.trim().length > 0 ? b.title : '已移除书籍',
      bookAuthor: b !== undefined ? b.author : '',
    });
  }
  return rotated;
}

export function filterAndGroupNotesForWorkspace(
  notes: HighlightNoteRecord[],
  books: Book[],
  filterColor: string = 'all',
  kindFilter: NotesKindFilter = 'all',
  sortOrder: NotesSortOrder = 'recent',
  keyword: string = '',
  bookIdFilter: string = '',
  tagFilter: string = '',
): NotesBookWorkspaceGroup[] {
  const bookMap: Map<string, Book> = new Map<string, Book>();
  for (let i = 0; i < books.length; i++) {
    bookMap.set(books[i].bookId, books[i]);
  }
  const rawColor = filterColor.trim().toLowerCase();
  const normalizedColor = rawColor.length > 0 && rawColor !== 'all' ? rawColor : '';
  const kw = keyword.trim().toLowerCase();
  const scopedBookId = bookIdFilter.trim();
  const rawTag = tagFilter.trim();
  const normalizedTag = rawTag.startsWith('#') ? rawTag.substring(1).trim() : rawTag;

  const grouped: Map<string, HighlightNoteRecord[]> = new Map<string, HighlightNoteRecord[]>();
  for (let i = 0; i < notes.length; i++) {
    const note = notes[i];
    if (note.deleted) {
      continue;
    }
    if (scopedBookId.length > 0 && note.bookId !== scopedBookId) {
      continue;
    }
    const hasThought = note.noteText.trim().length > 0;
    if (kindFilter === 'thoughts' && !hasThought) {
      continue;
    }
    if (kindFilter === 'highlights' && hasThought) {
      continue;
    }
    const noteColor = normalizeAnnotationColor(note.color);
    if (normalizedColor.length > 0 && noteColor !== normalizedColor) {
      continue;
    }
    const noteTags = normalizeHighlightTags(note.tags);
    if (normalizedTag.length > 0 && !noteTags.includes(normalizedTag)) {
      continue;
    }
    const book = bookMap.get(note.bookId);
    const bookTitle = book !== undefined && book.title.trim().length > 0 ? book.title : '已移除书籍';
    const bookAuthor = book !== undefined ? book.author : '';
    if (kw.length > 0) {
      let tagHit = false;
      for (let t = 0; t < noteTags.length; t++) {
        if (noteTags[t].toLowerCase().indexOf(kw) >= 0) { tagHit = true; break; }
      }
      const matched =
        note.quoteText.toLowerCase().indexOf(kw) >= 0 ||
        note.noteText.toLowerCase().indexOf(kw) >= 0 ||
        note.chapterTitle.toLowerCase().indexOf(kw) >= 0 ||
        bookTitle.toLowerCase().indexOf(kw) >= 0 ||
        bookAuthor.toLowerCase().indexOf(kw) >= 0 ||
        tagHit;
      if (!matched) {
        continue;
      }
    }
    const existing = grouped.get(note.bookId);
    if (existing !== undefined) {
      existing.push(note);
    } else {
      grouped.set(note.bookId, [note]);
    }
  }

  const result: NotesBookWorkspaceGroup[] = [];
  grouped.forEach((list: HighlightNoteRecord[], bid: string) => {
    const sortedNotes = list.slice().sort((a: HighlightNoteRecord, b: HighlightNoteRecord): number => {
      if (sortOrder === 'chapter') {
        if (a.chapterIndex !== b.chapterIndex) {
          return a.chapterIndex - b.chapterIndex;
        }
        if (a.startCharOffset !== b.startCharOffset) {
          return a.startCharOffset - b.startCharOffset;
        }
        return a.createdAt - b.createdAt;
      }
      if (a.updatedAt !== b.updatedAt) {
        return b.updatedAt - a.updatedAt;
      }
      if (a.chapterIndex !== b.chapterIndex) {
        return a.chapterIndex - b.chapterIndex;
      }
      return a.startCharOffset - b.startCharOffset;
    });

    let thoughtCount = 0;
    let yellowCount = 0;
    let blueCount = 0;
    let greenCount = 0;
    let pinkCount = 0;
    let purpleCount = 0;
    let latestAt = 0;
    for (let j = 0; j < sortedNotes.length; j++) {
      const n = sortedNotes[j];
      if (n.noteText.trim().length > 0) {
        thoughtCount += 1;
      }
      const nc = normalizeAnnotationColor(n.color);
      if (nc === 'blue') {
        blueCount += 1;
      } else if (nc === 'green') {
        greenCount += 1;
      } else if (nc === 'pink') {
        pinkCount += 1;
      } else if (nc === 'purple') {
        purpleCount += 1;
      } else {
        yellowCount += 1;
      }
      if (n.updatedAt > latestAt) {
        latestAt = n.updatedAt;
      }
    }
    const book = bookMap.get(bid);
    result.push({
      bookId: bid,
      bookTitle: book !== undefined && book.title.trim().length > 0 ? book.title : '已移除书籍',
      bookAuthor: book !== undefined ? book.author : '',
      latestUpdatedAt: latestAt,
      totalCount: sortedNotes.length,
      thoughtCount: thoughtCount,
      highlightOnlyCount: sortedNotes.length - thoughtCount,
      yellowCount: yellowCount,
      blueCount: blueCount,
      greenCount: greenCount,
      pinkCount: pinkCount,
      purpleCount: purpleCount,
      notes: sortedNotes,
    });
  });

  result.sort((a: NotesBookWorkspaceGroup, b: NotesBookWorkspaceGroup): number => {
    if (sortOrder === 'book_count') {
      if (a.totalCount !== b.totalCount) {
        return b.totalCount - a.totalCount;
      }
      if (a.latestUpdatedAt !== b.latestUpdatedAt) {
        return b.latestUpdatedAt - a.latestUpdatedAt;
      }
      return a.bookTitle.localeCompare(b.bookTitle);
    }
    if (sortOrder === 'chapter') {
      const cmp = a.bookTitle.localeCompare(b.bookTitle);
      if (cmp !== 0) {
        return cmp;
      }
      return b.latestUpdatedAt - a.latestUpdatedAt;
    }
    if (a.latestUpdatedAt !== b.latestUpdatedAt) {
      return b.latestUpdatedAt - a.latestUpdatedAt;
    }
    return a.bookTitle.localeCompare(b.bookTitle);
  });

  return result;
}

export function computeNotesStatsSnapshot(
  notes: HighlightNoteRecord[],
  books: Book[],
  todayDateKey: string = epochMsToLocalDateKey(Date.now()),
): NotesStatsSnapshot {
  const active: HighlightNoteRecord[] = [];
  for (let i = 0; i < notes.length; i++) {
    if (!notes[i].deleted) {
      active.push(notes[i]);
    }
  }
  if (active.length === 0) {
    return createEmptyNotesStatsSnapshot(todayDateKey);
  }

  const bookMap: Map<string, Book> = new Map<string, Book>();
  for (let i = 0; i < books.length; i++) {
    bookMap.set(books[i].bookId, books[i]);
  }

  let thoughtsCount = 0;
  let yellowCount = 0;
  let blueCount = 0;
  let greenCount = 0;
  let pinkCount = 0;
  let purpleCount = 0;
  const dailyMap: Map<string, number> = new Map<string, number>();
  const bookAgg: Map<string, HighlightNoteRecord[]> = new Map<string, HighlightNoteRecord[]>();

  for (let i = 0; i < active.length; i++) {
    const n = active[i];
    if (n.noteText.trim().length > 0) {
      thoughtsCount += 1;
    }
    const nc = normalizeAnnotationColor(n.color);
    if (nc === 'blue') {
      blueCount += 1;
    } else if (nc === 'green') {
      greenCount += 1;
    } else if (nc === 'pink') {
      pinkCount += 1;
    } else if (nc === 'purple') {
      purpleCount += 1;
    } else {
      yellowCount += 1;
    }
    const ts = n.updatedAt > 0 ? n.updatedAt : n.createdAt;
    if (ts > 0) {
      const dk = epochMsToLocalDateKey(ts);
      dailyMap.set(dk, (dailyMap.get(dk) ?? 0) + 1);
    }
    const list = bookAgg.get(n.bookId);
    if (list !== undefined) {
      list.push(n);
    } else {
      bookAgg.set(n.bookId, [n]);
    }
  }

  const total = active.length;
  const todayNotesCount = dailyMap.get(todayDateKey) ?? 0;
  let weekNotesCount = 0;
  const last7Days: DailyNoteBar[] = [];
  for (let offset = -6; offset <= 0; offset++) {
    const dk = shiftDateKey(todayDateKey, offset);
    const c = dailyMap.get(dk) ?? 0;
    weekNotesCount += c;
    const label = dk.length >= 10 ? dk.substring(5) : dk;
    last7Days.push({ dateKey: dk, label: label, count: c });
  }

  const colorDistribution: NoteColorDistributionItem[] = [
    { color: 'yellow', label: '鹅黄', count: yellowCount, ratio: yellowCount / total },
    { color: 'blue', label: '海蓝', count: blueCount, ratio: blueCount / total },
    { color: 'green', label: '青绿', count: greenCount, ratio: greenCount / total },
    { color: 'pink', label: '樱粉', count: pinkCount, ratio: pinkCount / total },
    { color: 'purple', label: '紫罗兰', count: purpleCount, ratio: purpleCount / total },
  ];

  const topBooks: BookNotesRank[] = [];
  bookAgg.forEach((list: HighlightNoteRecord[], bid: string) => {
    const book = bookMap.get(bid);
    let thoughts = 0;
    let latestAt = 0;
    for (let j = 0; j < list.length; j++) {
      const item = list[j];
      if (item.noteText.trim().length > 0) {
        thoughts += 1;
      }
      const ts = item.updatedAt > 0 ? item.updatedAt : item.createdAt;
      if (ts > latestAt) {
        latestAt = ts;
      }
    }
    topBooks.push({
      bookId: bid,
      bookTitle: book !== undefined && book.title.trim().length > 0 ? book.title : '已移除书籍',
      bookAuthor: book !== undefined ? book.author : '',
      totalCount: list.length,
      thoughtCount: thoughts,
      latestUpdatedAt: latestAt,
    });
  });

  topBooks.sort((a: BookNotesRank, b: BookNotesRank): number => {
    if (a.totalCount !== b.totalCount) {
      return b.totalCount - a.totalCount;
    }
    if (a.latestUpdatedAt !== b.latestUpdatedAt) {
      return b.latestUpdatedAt - a.latestUpdatedAt;
    }
    return a.bookTitle.localeCompare(b.bookTitle);
  });

  return {
    totalNotesCount: total,
    thoughtsCount: thoughtsCount,
    highlightOnlyCount: total - thoughtsCount,
    annotatedBooksCount: bookAgg.size,
    todayNotesCount: todayNotesCount,
    weekNotesCount: weekNotesCount,
    last7Days: last7Days,
    colorDistribution: colorDistribution,
    topBooks: topBooks,
  };
}

export function formatBookNotesExportMarkdown(
  bookTitle: string,
  bookAuthor: string,
  highlights: HighlightNoteRecord[],
  bookmarks: BookBookmarkRecord[] = [],
  exportedDateLabel: string = epochMsToLocalDateKey(Date.now()),
  includeFrontmatter: boolean = true,
): string {
  const safeTitle = bookTitle.trim().length > 0 ? bookTitle.trim() : '未命名书籍';
  const safeAuthor = bookAuthor.trim();
  const activeHighlights = highlights
    .filter((h: HighlightNoteRecord) => !h.deleted && h.quoteText.trim().length > 0)
    .sort((a: HighlightNoteRecord, b: HighlightNoteRecord): number => {
      if (a.chapterIndex !== b.chapterIndex) {
        return a.chapterIndex - b.chapterIndex;
      }
      if (a.startCharOffset !== b.startCharOffset) {
        return a.startCharOffset - b.startCharOffset;
      }
      return a.createdAt - b.createdAt;
    });
  const activeBookmarks = bookmarks
    .filter((b: BookBookmarkRecord) => !b.deleted)
    .sort((a: BookBookmarkRecord, b: BookBookmarkRecord): number => {
      if (a.chapterIndex !== b.chapterIndex) {
        return a.chapterIndex - b.chapterIndex;
      }
      if (a.charOffset !== b.charOffset) {
        return a.charOffset - b.charOffset;
      }
      return a.createdAt - b.createdAt;
    });
  let thoughtCount = 0;
  for (let i = 0; i < activeHighlights.length; i++) {
    if (activeHighlights[i].noteText.trim().length > 0) {
      thoughtCount += 1;
    }
  }

  const exportTagSummaries = collectAvailableNoteTags(activeHighlights);
  const lines: string[] = [];
  if (includeFrontmatter) {
    const escTitle = safeTitle.replace(/"/g, '\\"');
    const escAuthor = safeAuthor.replace(/"/g, '\\"');
    lines.push('---');
    lines.push(`title: "${escTitle}"`);
    if (safeAuthor.length > 0) {
      lines.push(`author: "${escAuthor}"`);
    }
    lines.push(`exported: ${exportedDateLabel}`);
    lines.push(`highlights: ${activeHighlights.length}`);
    lines.push(`thoughts: ${thoughtCount}`);
    lines.push(`bookmarks: ${activeBookmarks.length}`);
    if (exportTagSummaries.length > 0) {
      const tagNames: string[] = [];
      for (let ti = 0; ti < exportTagSummaries.length; ti++) {
        tagNames.push(exportTagSummaries[ti].tag);
      }
      lines.push(`tags: [${tagNames.join(', ')}]`);
    }
    lines.push('---');
    lines.push('');
  }

  lines.push(safeAuthor.length > 0 ? `# 《${safeTitle}》 · ${safeAuthor}` : `# 《${safeTitle}》`);

  if (activeHighlights.length === 0 && activeBookmarks.length === 0) {
    lines.push('');
    lines.push('暂无划线或笔记。');
    return `${lines.join('\n')}\n`;
  }

  let lastChapterKey = '';
  for (let i = 0; i < activeHighlights.length; i++) {
    const hl = activeHighlights[i];
    const chTitle = hl.chapterTitle.trim().length > 0 ? hl.chapterTitle.trim() : `第 ${hl.chapterIndex + 1} 章`;
    const chKey = `${hl.chapterIndex}::${chTitle}`;
    if (chKey !== lastChapterKey) {
      lines.push('');
      lines.push(`## ${chTitle}`);
      lastChapterKey = chKey;
    }
    const colorLabel = annotationColorLabel(hl.color);
    const styleNorm = normalizeHighlightStyle(hl.style);
    const hlTags = normalizeHighlightTags(hl.tags);
    const quoteClean = hl.quoteText.trim().replace(/\r\n/g, '\n').replace(/\n/g, '\n> ');
    lines.push('');
    lines.push(`> ${quoteClean}`);
    const noteClean = hl.noteText.trim();
    if (noteClean.length > 0) {
      lines.push('>');
      lines.push(`> **想法**：${noteClean.replace(/\r\n/g, '\n').replace(/\n/g, ' ')}`);
    }
    const metaLabel = styleNorm === 'marker' ? colorLabel : `${colorLabel} · ${highlightStyleLabel(styleNorm)}`;
    const tagSuffix = hlTags.length === 0 ? '' : ` ${hlTags.map((t: string) => `#${t}`).join(' ')}`;
    lines.push('');
    lines.push(`_${metaLabel}_${tagSuffix}`);
  }

  if (activeBookmarks.length > 0) {
    lines.push('');
    lines.push('## 书签');
    for (let i = 0; i < activeBookmarks.length; i++) {
      const bm = activeBookmarks[i];
      const chTitle = bm.chapterTitle.trim().length > 0 ? bm.chapterTitle.trim() : `第 ${bm.chapterIndex + 1} 章`;
      const excerptRaw = bm.excerpt.trim().replace(/[\r\n]+/g, ' ');
      const excerpt = excerptRaw.length > 0 ? excerptRaw : '（书签位置）';
      lines.push('');
      lines.push(`- **[${chTitle}]** ${excerpt}`);
    }
  }
  return `${lines.join('\n').trimEnd()}\n`;
}
