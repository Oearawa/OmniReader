import { relationalStore } from '@kit.ArkData';
import { AnnotationColor, BookBookmarkRecord, BookGroupDao, BookGroupRecord, BookmarkDao, HighlightNoteDao, HighlightNoteRecord, HighlightStyle, ReadingSessionRecord, ReadingStatsDao, normalizeAnnotationColor, normalizeHighlightStyle, normalizeHighlightTags } from 'core_model';
import { RdbHolder } from './HarmonyRdbHolder';

export class ArkDataBookmarkDao implements BookmarkDao {
  private readonly holder: RdbHolder;

  constructor(holder: RdbHolder) {
    this.holder = holder;
  }

  async upsert(record: BookBookmarkRecord): Promise<void> {
    const db = await this.holder.getStore();
    const bucket: relationalStore.ValuesBucket = {
      'id': record.id,
      'book_id': record.bookId,
      'book_fingerprint': record.bookFingerprint,
      'chapter_index': record.chapterIndex,
      'chapter_title': record.chapterTitle,
      'char_offset': record.charOffset,
      'cfi': record.cfi ?? null,
      'excerpt': record.excerpt,
      'created_at': record.createdAt,
      'updated_at': record.updatedAt,
      'deleted': record.deleted ? 1 : 0,
    };
    await db.insert('bookmarks', bucket, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  private async queryByPredicates(predicates: relationalStore.RdbPredicates): Promise<BookBookmarkRecord[]> {
    const db = await this.holder.getStore();
    const rs = await db.query(predicates);
    const out: BookBookmarkRecord[] = [];
    try {
      while (rs.goToNextRow()) {
        const cfiIdx = rs.getColumnIndex('cfi');
        out.push({
          id: rs.getString(rs.getColumnIndex('id')),
          bookId: rs.getString(rs.getColumnIndex('book_id')),
          bookFingerprint: rs.getString(rs.getColumnIndex('book_fingerprint')),
          chapterIndex: rs.getLong(rs.getColumnIndex('chapter_index')),
          chapterTitle: rs.getString(rs.getColumnIndex('chapter_title')),
          charOffset: rs.getLong(rs.getColumnIndex('char_offset')),
          cfi: rs.isColumnNull(cfiIdx) ? null : rs.getString(cfiIdx),
          excerpt: rs.getString(rs.getColumnIndex('excerpt')),
          createdAt: rs.getLong(rs.getColumnIndex('created_at')),
          updatedAt: rs.getLong(rs.getColumnIndex('updated_at')),
          deleted: rs.getLong(rs.getColumnIndex('deleted')) !== 0,
        });
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async listActiveByBookId(bookId: string): Promise<BookBookmarkRecord[]> {
    const predicates = new relationalStore.RdbPredicates('bookmarks');
    predicates.equalTo('book_id', bookId);
    predicates.equalTo('deleted', 0);
    predicates.orderByAsc('chapter_index');
    predicates.orderByAsc('char_offset');
    return this.queryByPredicates(predicates);
  }

  async listAllByBookId(bookId: string): Promise<BookBookmarkRecord[]> {
    const predicates = new relationalStore.RdbPredicates('bookmarks');
    predicates.equalTo('book_id', bookId);
    predicates.orderByAsc('chapter_index');
    predicates.orderByAsc('char_offset');
    return this.queryByPredicates(predicates);
  }

  async softDelete(id: string, updatedAt: number): Promise<void> {
    const db = await this.holder.getStore();
    const predicates = new relationalStore.RdbPredicates('bookmarks');
    predicates.equalTo('id', id);
    const bucket: relationalStore.ValuesBucket = {
      'deleted': 1,
      'updated_at': updatedAt,
    };
    await db.update(bucket, predicates);
  }

  async deleteByBookId(bookId: string): Promise<void> {
    const db = await this.holder.getStore();
    const predicates = new relationalStore.RdbPredicates('bookmarks');
    predicates.equalTo('book_id', bookId);
    await db.delete(predicates);
  }
}

export class ArkDataHighlightNoteDao implements HighlightNoteDao {
  private readonly holder: RdbHolder;

  constructor(holder: RdbHolder) {
    this.holder = holder;
  }

  private decodeTagsJson(raw: string): string[] {
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed: Object = JSON.parse(raw) as Object;
      if (Array.isArray(parsed)) {
        const arr = parsed as string[];
        const items: string[] = [];
        for (let i = 0; i < arr.length; i++) {
          if (typeof arr[i] === 'string') {
            items.push(arr[i]);
          }
        }
        return normalizeHighlightTags(items);
      }
    } catch {
      // Ignore malformed legacy tags JSON
    }
    return [];
  }

  async upsert(record: HighlightNoteRecord): Promise<void> {
    const db = await this.holder.getStore();
    const bucket: relationalStore.ValuesBucket = {
      'id': record.id,
      'book_id': record.bookId,
      'book_fingerprint': record.bookFingerprint,
      'chapter_index': record.chapterIndex,
      'chapter_title': record.chapterTitle,
      'start_char_offset': record.startCharOffset,
      'end_char_offset': record.endCharOffset,
      'cfi_range': record.cfiRange ?? null,
      'quote_text': record.quoteText,
      'note_text': record.noteText,
      'color': normalizeAnnotationColor(record.color),
      'style': normalizeHighlightStyle(record.style),
      'tags_json': JSON.stringify(normalizeHighlightTags(record.tags)),
      'context_prefix': record.contextPrefix ?? '',
      'context_suffix': record.contextSuffix ?? '',
      'created_at': record.createdAt,
      'updated_at': record.updatedAt,
      'deleted': record.deleted ? 1 : 0,
    };
    await db.insert('highlight_notes', bucket, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  private async queryByPredicates(predicates: relationalStore.RdbPredicates): Promise<HighlightNoteRecord[]> {
    const db = await this.holder.getStore();
    const rs = await db.query(predicates);
    const out: HighlightNoteRecord[] = [];
    try {
      const styleIdx = rs.getColumnIndex('style');
      const tagsIdx = rs.getColumnIndex('tags_json');
      const prefixIdx = rs.getColumnIndex('context_prefix');
      const suffixIdx = rs.getColumnIndex('context_suffix');
      while (rs.goToNextRow()) {
        const cfiIdx = rs.getColumnIndex('cfi_range');
        out.push({
          id: rs.getString(rs.getColumnIndex('id')),
          bookId: rs.getString(rs.getColumnIndex('book_id')),
          bookFingerprint: rs.getString(rs.getColumnIndex('book_fingerprint')),
          chapterIndex: rs.getLong(rs.getColumnIndex('chapter_index')),
          chapterTitle: rs.getString(rs.getColumnIndex('chapter_title')),
          startCharOffset: rs.getLong(rs.getColumnIndex('start_char_offset')),
          endCharOffset: rs.getLong(rs.getColumnIndex('end_char_offset')),
          cfiRange: rs.isColumnNull(cfiIdx) ? null : rs.getString(cfiIdx),
          quoteText: rs.getString(rs.getColumnIndex('quote_text')),
          noteText: rs.getString(rs.getColumnIndex('note_text')),
          color: normalizeAnnotationColor(rs.getString(rs.getColumnIndex('color'))),
          style: styleIdx >= 0 && !rs.isColumnNull(styleIdx) ? normalizeHighlightStyle(rs.getString(styleIdx)) : 'marker',
          tags: tagsIdx >= 0 && !rs.isColumnNull(tagsIdx) ? this.decodeTagsJson(rs.getString(tagsIdx)) : [],
          contextPrefix: prefixIdx >= 0 && !rs.isColumnNull(prefixIdx) ? rs.getString(prefixIdx) : '',
          contextSuffix: suffixIdx >= 0 && !rs.isColumnNull(suffixIdx) ? rs.getString(suffixIdx) : '',
          createdAt: rs.getLong(rs.getColumnIndex('created_at')),
          updatedAt: rs.getLong(rs.getColumnIndex('updated_at')),
          deleted: rs.getLong(rs.getColumnIndex('deleted')) !== 0,
        });
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async listActiveByBookId(bookId: string): Promise<HighlightNoteRecord[]> {
    const predicates = new relationalStore.RdbPredicates('highlight_notes');
    predicates.equalTo('book_id', bookId);
    predicates.equalTo('deleted', 0);
    predicates.orderByAsc('chapter_index');
    predicates.orderByAsc('start_char_offset');
    return this.queryByPredicates(predicates);
  }

  async listAllByBookId(bookId: string): Promise<HighlightNoteRecord[]> {
    const predicates = new relationalStore.RdbPredicates('highlight_notes');
    predicates.equalTo('book_id', bookId);
    predicates.orderByAsc('chapter_index');
    predicates.orderByAsc('start_char_offset');
    return this.queryByPredicates(predicates);
  }

  async updateNoteAndColor(
    id: string,
    noteText: string,
    color: AnnotationColor,
    updatedAt: number,
    style?: HighlightStyle,
    tags?: string[],
  ): Promise<void> {
    const db = await this.holder.getStore();
    const predicates = new relationalStore.RdbPredicates('highlight_notes');
    predicates.equalTo('id', id);
    const bucket: relationalStore.ValuesBucket = {
      'note_text': noteText,
      'color': normalizeAnnotationColor(color),
      'updated_at': updatedAt,
    };
    if (style !== undefined) {
      bucket['style'] = normalizeHighlightStyle(style);
    }
    if (tags !== undefined) {
      bucket['tags_json'] = JSON.stringify(normalizeHighlightTags(tags));
    }
    await db.update(bucket, predicates);
  }

  async softDelete(id: string, updatedAt: number): Promise<void> {
    const db = await this.holder.getStore();
    const predicates = new relationalStore.RdbPredicates('highlight_notes');
    predicates.equalTo('id', id);
    const bucket: relationalStore.ValuesBucket = {
      'deleted': 1,
      'updated_at': updatedAt,
    };
    await db.update(bucket, predicates);
  }

  async deleteByBookId(bookId: string): Promise<void> {
    const db = await this.holder.getStore();
    const predicates = new relationalStore.RdbPredicates('highlight_notes');
    predicates.equalTo('book_id', bookId);
    await db.delete(predicates);
  }
}

export class ArkDataReadingStatsDao implements ReadingStatsDao {
  private readonly holder: RdbHolder;

  constructor(holder: RdbHolder) {
    this.holder = holder;
  }

  async upsertSession(record: ReadingSessionRecord): Promise<void> {
    const db = await this.holder.getStore();
    const predicates = new relationalStore.RdbPredicates('reading_sessions');
    predicates.equalTo('session_id', record.sessionId);
    const existingList = await this.queryByPredicates(predicates);
    let merged: ReadingSessionRecord = record;
    if (existingList.length > 0) {
      const prev = existingList[0];
      merged = {
        sessionId: prev.sessionId,
        bookId: prev.bookId,
        bookFingerprint: record.bookFingerprint.length > 0 ? record.bookFingerprint : prev.bookFingerprint,
        bookTitle: record.bookTitle.length > 0 ? record.bookTitle : prev.bookTitle,
        dateKey: prev.dateKey,
        durationSec: Math.max(prev.durationSec, record.durationSec),
        startedAt: Math.min(prev.startedAt, record.startedAt),
        endedAt: Math.max(prev.endedAt, record.endedAt),
        deviceId: prev.deviceId,
      };
    }
    const bucket: relationalStore.ValuesBucket = {
      'session_id': merged.sessionId,
      'book_id': merged.bookId,
      'book_fingerprint': merged.bookFingerprint,
      'book_title': merged.bookTitle,
      'date_key': merged.dateKey,
      'duration_sec': merged.durationSec,
      'started_at': merged.startedAt,
      'ended_at': merged.endedAt,
      'device_id': merged.deviceId,
    };
    await db.insert('reading_sessions', bucket, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  private async queryByPredicates(predicates: relationalStore.RdbPredicates): Promise<ReadingSessionRecord[]> {
    const db = await this.holder.getStore();
    const rs = await db.query(predicates);
    const out: ReadingSessionRecord[] = [];
    try {
      while (rs.goToNextRow()) {
        out.push({
          sessionId: rs.getString(rs.getColumnIndex('session_id')),
          bookId: rs.getString(rs.getColumnIndex('book_id')),
          bookFingerprint: rs.getString(rs.getColumnIndex('book_fingerprint')),
          bookTitle: rs.getString(rs.getColumnIndex('book_title')),
          dateKey: rs.getString(rs.getColumnIndex('date_key')),
          durationSec: rs.getLong(rs.getColumnIndex('duration_sec')),
          startedAt: rs.getLong(rs.getColumnIndex('started_at')),
          endedAt: rs.getLong(rs.getColumnIndex('ended_at')),
          deviceId: rs.getString(rs.getColumnIndex('device_id')),
        });
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async listAllSessions(): Promise<ReadingSessionRecord[]> {
    const predicates = new relationalStore.RdbPredicates('reading_sessions');
    predicates.orderByAsc('started_at');
    predicates.orderByAsc('session_id');
    return this.queryByPredicates(predicates);
  }

  async listSessionsByDateRange(startDateKey: string, endDateKey: string): Promise<ReadingSessionRecord[]> {
    const predicates = new relationalStore.RdbPredicates('reading_sessions');
    predicates.greaterThanOrEqualTo('date_key', startDateKey);
    predicates.lessThanOrEqualTo('date_key', endDateKey);
    predicates.orderByAsc('started_at');
    return this.queryByPredicates(predicates);
  }

  async getBookTotalDurationSec(bookId: string, bookFingerprint: string = ''): Promise<number> {
    const all = await this.listAllSessions();
    let total = 0;
    for (let i = 0; i < all.length; i++) {
      const s = all[i];
      if (s.bookId === bookId || (bookFingerprint.length > 0 && s.bookFingerprint === bookFingerprint)) {
        total += s.durationSec;
      }
    }
    return total;
  }

  async deleteByBookId(bookId: string): Promise<void> {
    const db = await this.holder.getStore();
    const predicates = new relationalStore.RdbPredicates('reading_sessions');
    predicates.equalTo('book_id', bookId);
    await db.delete(predicates);
  }
}

export class ArkDataBookGroupDao implements BookGroupDao {
  private readonly holder: RdbHolder;

  constructor(holder: RdbHolder) {
    this.holder = holder;
  }

  async listAllGroups(): Promise<BookGroupRecord[]> {
    const db = await this.holder.getStore();
    const predicates = new relationalStore.RdbPredicates('book_groups');
    predicates.orderByAsc('sort_order');
    const rs = await db.query(predicates);
    const out: BookGroupRecord[] = [];
    try {
      while (rs.goToNextRow()) {
        out.push({
          groupId: rs.getString(rs.getColumnIndex('group_id')),
          name: rs.getString(rs.getColumnIndex('name')),
          sortOrder: rs.getLong(rs.getColumnIndex('sort_order')),
          createdAt: rs.getLong(rs.getColumnIndex('created_at')),
          updatedAt: rs.getLong(rs.getColumnIndex('updated_at')),
          deleted: rs.getLong(rs.getColumnIndex('deleted')) !== 0,
        });
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async listActiveGroups(): Promise<BookGroupRecord[]> {
    const all = await this.listAllGroups();
    return all.filter((g: BookGroupRecord) => !g.deleted);
  }

  async upsertGroup(group: BookGroupRecord): Promise<void> {
    const db = await this.holder.getStore();
    const bucket: relationalStore.ValuesBucket = {
      group_id: group.groupId,
      name: group.name,
      sort_order: group.sortOrder,
      created_at: group.createdAt,
      updated_at: group.updatedAt,
      deleted: group.deleted ? 1 : 0,
    };
    await db.insert('book_groups', bucket, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async softDeleteGroup(groupId: string, updatedAt: number): Promise<void> {
    const db = await this.holder.getStore();
    const preds = new relationalStore.RdbPredicates('book_groups');
    preds.equalTo('group_id', groupId);
    await db.update({ deleted: 1, updated_at: updatedAt }, preds);
    const memPreds = new relationalStore.RdbPredicates('book_group_memberships');
    memPreds.equalTo('group_id', groupId);
    await db.delete(memPreds);
  }

  async listBookGroupIds(bookId: string): Promise<string[]> {
    const db = await this.holder.getStore();
    const preds = new relationalStore.RdbPredicates('book_group_memberships');
    preds.equalTo('book_id', bookId);
    const rs = await db.query(preds);
    const out: string[] = [];
    try {
      while (rs.goToNextRow()) {
        out.push(rs.getString(rs.getColumnIndex('group_id')));
      }
    } finally {
      rs.close();
    }
    return out.sort();
  }

  async listAllBookGroupMemberships(): Promise<Record<string, string[]>> {
    const db = await this.holder.getStore();
    const preds = new relationalStore.RdbPredicates('book_group_memberships');
    const rs = await db.query(preds);
    const out: Record<string, string[]> = {};
    try {
      while (rs.goToNextRow()) {
        const bid = rs.getString(rs.getColumnIndex('book_id'));
        const gid = rs.getString(rs.getColumnIndex('group_id'));
        const arr = out[bid] ?? [];
        arr.push(gid);
        out[bid] = arr;
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async setBookGroups(bookId: string, groupIds: string[]): Promise<void> {
    const db = await this.holder.getStore();
    const preds = new relationalStore.RdbPredicates('book_group_memberships');
    preds.equalTo('book_id', bookId);
    await db.delete(preds);
    const seen = new Set<string>();
    for (let i = 0; i < groupIds.length; i++) {
      const gid = groupIds[i];
      if (gid.length === 0 || seen.has(gid)) continue;
      seen.add(gid);
      await db.insert(
        'book_group_memberships',
        { book_id: bookId, group_id: gid },
        relationalStore.ConflictResolution.ON_CONFLICT_IGNORE,
      );
    }
  }

  async addBooksToGroup(bookIds: string[], groupId: string): Promise<void> {
    if (groupId.length === 0 || bookIds.length === 0) return;
    const db = await this.holder.getStore();
    for (let i = 0; i < bookIds.length; i++) {
      const bid = bookIds[i];
      if (bid.length === 0) continue;
      await db.insert(
        'book_group_memberships',
        { book_id: bid, group_id: groupId },
        relationalStore.ConflictResolution.ON_CONFLICT_IGNORE,
      );
    }
  }

  async removeBookMemberships(bookId: string): Promise<void> {
    const db = await this.holder.getStore();
    const preds = new relationalStore.RdbPredicates('book_group_memberships');
    preds.equalTo('book_id', bookId);
    await db.delete(preds);
  }
}
