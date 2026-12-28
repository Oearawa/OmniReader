export interface ReplaceRuleRecord {
  id: string;
  name: string;
  groupName: string;
  pattern: string;
  replacement: string;
  isRegex: boolean;
  enabled: boolean;
  scope: string;
  excludeScope: string;
  applyToTitle: boolean;
  applyToContent: boolean;
  sortOrder: number;
  createdAt: number;
  updatedAt: number;
  deleted: boolean;
}

export type ReplaceRuleTarget = 'content' | 'title';

export interface ReplaceRuleContext {
  bookTitle: string;
  bookId: string;
  sourceId: string;
  target: ReplaceRuleTarget;
}

export interface ReplaceRuleApplyResult {
  text: string;
  appliedRuleIds: string[];
  invalidRuleIds: string[];
}

interface InlineFlagResult {
  cleanedPattern: string;
  flags: string;
}

export interface ReplaceImportReport {
  imported: ReplaceRuleRecord[];
  rejectedCount: number;
}

export interface ReplaceRuleDao {
  listAll(): Promise<ReplaceRuleRecord[]>;
  listActive(): Promise<ReplaceRuleRecord[]>;
  upsert(rule: ReplaceRuleRecord): Promise<void>;
  upsertAll(rules: ReplaceRuleRecord[]): Promise<void>;
  setEnabled(id: string, enabled: boolean, updatedAt: number): Promise<void>;
  softDelete(id: string, updatedAt: number): Promise<void>;
  isBookReplaceEnabled(bookId: string): Promise<boolean>;
  setBookReplaceEnabled(bookId: string, enabled: boolean): Promise<void>;
  deleteBookReplacePref?(bookId: string): Promise<void>;
}

interface RawReplaceRuleObj {
  id?: string | number;
  name?: string;
  groupName?: string;
  group?: string;
  pattern?: string;
  replacement?: string;
  isRegex?: boolean;
  enabled?: boolean;
  isEnabled?: boolean;
  scope?: string;
  excludeScope?: string;
  applyToTitle?: boolean;
  scopeTitle?: boolean;
  applyToContent?: boolean;
  scopeContent?: boolean;
  sortOrder?: number;
  order?: number;
  createdAt?: number;
  updatedAt?: number;
  deleted?: boolean;
}

const OMNI_IMG_TOKEN_REGEX: RegExp = /\[\[OMNI_IMG:[^\]]*\]\]/g;
const SCOPE_SPLIT_REGEX: RegExp = /[,，;；\n]+/;

export class ReplaceRuleEngine {
  private static lastCacheRevision: number = -999999999;
  private static compiledRegexCache: Map<string, RegExp> = new Map<string, RegExp>();
  private static invalidPatternCache: Set<string> = new Set<string>();

  static clearCompiledCache(): void {
    ReplaceRuleEngine.compiledRegexCache.clear();
    ReplaceRuleEngine.invalidPatternCache.clear();
    ReplaceRuleEngine.lastCacheRevision = -999999999;
  }

  static compiledCacheSize(): number {
    return ReplaceRuleEngine.compiledRegexCache.size;
  }

  static defaultPresetRules(nowMs: number = Date.now()): ReplaceRuleRecord[] {
    return [
      {
        id: 'preset-trim-blank-lines',
        name: '去除多余空行',
        groupName: '内置模板',
        pattern: '\\n{3,}',
        replacement: '\n\n',
        isRegex: true,
        enabled: false,
        scope: '',
        excludeScope: '',
        applyToTitle: false,
        applyToContent: true,
        sortOrder: 10,
        createdAt: nowMs,
        updatedAt: nowMs,
        deleted: false,
      },
      {
        id: 'preset-strip-chapter-ads',
        name: '清除常见章节广告行',
        groupName: '内置模板',
        pattern: '^.*(请记住本站域名|手机版阅读网址|笔趣阁|求月票|求推荐票|本章未完，请点击下一页继续阅读).*$',
        replacement: '',
        isRegex: true,
        enabled: false,
        scope: '',
        excludeScope: '',
        applyToTitle: false,
        applyToContent: true,
        sortOrder: 20,
        createdAt: nowMs,
        updatedAt: nowMs,
        deleted: false,
      },
      {
        id: 'preset-normalize-fullwidth-spaces',
        name: '规范全角多余空格',
        groupName: '内置模板',
        pattern: '　{3,}',
        replacement: '　　',
        isRegex: true,
        enabled: false,
        scope: '',
        excludeScope: '',
        applyToTitle: false,
        applyToContent: true,
        sortOrder: 30,
        createdAt: nowMs,
        updatedAt: nowMs,
        deleted: false,
      },
    ];
  }

  static validateRegex(pattern: string): string | null {
    if (pattern.length === 0) {
      return '匹配内容不能为空';
    }
    try {
      if (ReplaceRuleEngine.isPotentiallyUnsafeRegex(pattern)) {
        return '正则表达式存在回溯风险或过长，已安全拦截';
      }
      const parsed = ReplaceRuleEngine.extractInlineFlags(pattern);
      new RegExp(parsed.cleanedPattern, parsed.flags);
      return null;
    } catch (err) {
      return err instanceof Error ? err.message : '正则表达式语法错误';
    }
  }

  static isPotentiallyUnsafeRegex(pattern: string): boolean {
    if (pattern.length > 512) {
      return true;
    }
    const nestedQuantifier = /\([^()]*[+*][^()]*\)[+*]|\([^()]*[+*][^()]*\)\{[0-9]+,[0-9]*\}/;
    return nestedQuantifier.test(pattern);
  }

  private static extractInlineFlags(pattern: string): InlineFlagResult {
    const match = /^\(\?([ims]+)\)/.exec(pattern);
    if (match === null) {
      return { cleanedPattern: pattern, flags: 'gm' };
    }
    const rawFlags = match[1];
    let flags = 'gm';
    if (rawFlags.indexOf('i') >= 0) {
      flags += 'i';
    }
    if (rawFlags.indexOf('s') >= 0) {
      flags += 's';
    }
    return {
      cleanedPattern: pattern.substring(match[0].length),
      flags: flags,
    };
  }

  private static splitScopeTokens(raw: string): string[] {
    if (raw.trim().length === 0) {
      return [];
    }
    const parts = raw.split(SCOPE_SPLIT_REGEX);
    const out: string[] = [];
    for (let i = 0; i < parts.length; i++) {
      const t = parts[i].trim();
      if (t.length > 0) {
        out.push(t);
      }
    }
    return out;
  }

  private static matchesScopeList(tokens: string[], context: ReplaceRuleContext): boolean {
    if (tokens.length === 0) {
      return false;
    }
    const haystacks: string[] = [];
    const bt = context.bookTitle.trim().toLowerCase();
    const bi = context.bookId.trim().toLowerCase();
    const si = context.sourceId.trim().toLowerCase();
    if (bt.length > 0) haystacks.push(bt);
    if (bi.length > 0) haystacks.push(bi);
    if (si.length > 0) haystacks.push(si);
    if (haystacks.length === 0) {
      return false;
    }
    for (let i = 0; i < tokens.length; i++) {
      const needle = tokens[i].toLowerCase();
      for (let j = 0; j < haystacks.length; j++) {
        if (haystacks[j].indexOf(needle) >= 0) {
          return true;
        }
      }
    }
    return false;
  }

  private static getOrCompileRegex(revision: number, ruleId: string, pattern: string): RegExp | null {
    if (ReplaceRuleEngine.isPotentiallyUnsafeRegex(pattern)) {
      return null;
    }
    // Sandbox preview calls pass revision < 0: compile transiently without thrashing main cache.
    if (revision < 0) {
      try {
        const parsed = ReplaceRuleEngine.extractInlineFlags(pattern);
        return new RegExp(parsed.cleanedPattern, parsed.flags);
      } catch (_err) {
        return null;
      }
    }
    if (revision !== ReplaceRuleEngine.lastCacheRevision) {
      ReplaceRuleEngine.compiledRegexCache.clear();
      ReplaceRuleEngine.invalidPatternCache.clear();
      ReplaceRuleEngine.lastCacheRevision = revision;
    }
    const key = `${revision}::${ruleId}::${pattern}`;
    if (ReplaceRuleEngine.invalidPatternCache.has(key)) {
      return null;
    }
    const cached = ReplaceRuleEngine.compiledRegexCache.get(key);
    if (cached !== undefined) {
      cached.lastIndex = 0;
      return cached;
    }
    try {
      const parsed = ReplaceRuleEngine.extractInlineFlags(pattern);
      const compiled = new RegExp(parsed.cleanedPattern, parsed.flags);
      ReplaceRuleEngine.compiledRegexCache.set(key, compiled);
      return compiled;
    } catch (_err) {
      ReplaceRuleEngine.invalidPatternCache.add(key);
      return null;
    }
  }

  static applyToText(
    text: string,
    rules: ReplaceRuleRecord[],
    context: ReplaceRuleContext = { bookTitle: '', bookId: '', sourceId: '', target: 'content' },
    revision: number = 0,
  ): ReplaceRuleApplyResult {
    if (text.length === 0 || rules.length === 0) {
      return { text, appliedRuleIds: [], invalidRuleIds: [] };
    }
    const activeRules: ReplaceRuleRecord[] = [];
    for (let i = 0; i < rules.length; i++) {
      const r = rules[i];
      if (!r.deleted && r.enabled && r.pattern.length > 0) {
        activeRules.push(r);
      }
    }
    if (activeRules.length === 0) {
      return { text, appliedRuleIds: [], invalidRuleIds: [] };
    }
    activeRules.sort((a: ReplaceRuleRecord, b: ReplaceRuleRecord): number => {
      if (a.sortOrder !== b.sortOrder) {
        return a.sortOrder - b.sortOrder;
      }
      return a.id < b.id ? -1 : (a.id > b.id ? 1 : 0);
    });

    const protectedTokens: string[] = [];
    let working = text.replace(OMNI_IMG_TOKEN_REGEX, (match: string): string => {
      const idx = protectedTokens.length;
      protectedTokens.push(match);
      return `\uE000OMNI_IMG_${idx}\uE001`;
    });

    const appliedRuleIds: string[] = [];
    const invalidRuleIds: string[] = [];

    for (let i = 0; i < activeRules.length; i++) {
      const rule = activeRules[i];
      const targetOk = context.target === 'title' ? rule.applyToTitle : rule.applyToContent;
      if (!targetOk) {
        continue;
      }
      const includeTokens = ReplaceRuleEngine.splitScopeTokens(rule.scope);
      if (includeTokens.length > 0 && !ReplaceRuleEngine.matchesScopeList(includeTokens, context)) {
        continue;
      }
      const excludeTokens = ReplaceRuleEngine.splitScopeTokens(rule.excludeScope);
      if (excludeTokens.length > 0 && ReplaceRuleEngine.matchesScopeList(excludeTokens, context)) {
        continue;
      }

      if (rule.isRegex) {
        const regex = ReplaceRuleEngine.getOrCompileRegex(revision, rule.id, rule.pattern);
        if (regex === null) {
          invalidRuleIds.push(rule.id);
          continue;
        }
        const before = working;
        regex.lastIndex = 0;
        working = working.replace(regex, rule.replacement);
        if (working !== before) {
          appliedRuleIds.push(rule.id);
        }
      } else {
        const before = working;
        working = working.split(rule.pattern).join(rule.replacement);
        if (working !== before) {
          appliedRuleIds.push(rule.id);
        }
      }
    }

    if (protectedTokens.length > 0) {
      for (let i = 0; i < protectedTokens.length; i++) {
        working = working.split(`\uE000OMNI_IMG_${i}\uE001`).join(protectedTokens[i]);
      }
    }

    return { text: working, appliedRuleIds, invalidRuleIds };
  }

  static stripImageAnchorsForTts(text: string): string {
    return text.replace(OMNI_IMG_TOKEN_REGEX, '');
  }

  static parseReplaceRulesJson(rawJson: string, nowMs: number = Date.now()): ReplaceImportReport {
    const trimmed = rawJson.trim();
    if (trimmed.length === 0) {
      return { imported: [], rejectedCount: 1 };
    }
    let items: RawReplaceRuleObj[] = [];
    try {
      const parsed = JSON.parse(trimmed) as RawReplaceRuleObj | RawReplaceRuleObj[];
      if (Array.isArray(parsed)) {
        items = parsed;
      } else if (parsed !== null && typeof parsed === 'object') {
        items = [parsed];
      } else {
        return { imported: [], rejectedCount: 1 };
      }
    } catch (_err) {
      return { imported: [], rejectedCount: 1 };
    }

    const imported: ReplaceRuleRecord[] = [];
    let rejectedCount = 0;
    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      if (item === null || typeof item !== 'object') {
        rejectedCount += 1;
        continue;
      }
      const pattern = typeof item.pattern === 'string' ? item.pattern : '';
      if (pattern.length === 0) {
        rejectedCount += 1;
        continue;
      }
      const rawId = item.id !== undefined && item.id !== null ? String(item.id).trim() : '';
      const id = rawId.length > 0 ? rawId : `rr-${nowMs}-${i}`;
      const rawName = typeof item.name === 'string' ? item.name.trim() : '';
      const name = rawName.length > 0 ? rawName : `规则 ${i + 1}`;
      const groupName = typeof item.groupName === 'string'
        ? item.groupName.trim()
        : (typeof item.group === 'string' ? item.group.trim() : '');
      const replacement = typeof item.replacement === 'string' ? item.replacement : '';
      const isRegex = item.isRegex !== undefined ? item.isRegex === true : true;
      const enabled = item.enabled !== undefined
        ? item.enabled === true
        : (item.isEnabled !== undefined ? item.isEnabled === true : true);
      const scope = typeof item.scope === 'string' ? item.scope.trim() : '';
      const excludeScope = typeof item.excludeScope === 'string' ? item.excludeScope.trim() : '';
      const applyToTitle = item.applyToTitle !== undefined
        ? item.applyToTitle === true
        : (item.scopeTitle !== undefined ? item.scopeTitle === true : false);
      const applyToContent = item.applyToContent !== undefined
        ? item.applyToContent === true
        : (item.scopeContent !== undefined ? item.scopeContent === true : true);
      const sortOrder = typeof item.sortOrder === 'number'
        ? Math.floor(item.sortOrder)
        : (typeof item.order === 'number' ? Math.floor(item.order) : i);
      const createdAt = typeof item.createdAt === 'number' ? item.createdAt : nowMs;
      const updatedAt = typeof item.updatedAt === 'number' ? item.updatedAt : nowMs;
      const deleted = item.deleted === true;

      imported.push({
        id,
        name,
        groupName,
        pattern,
        replacement,
        isRegex,
        enabled,
        scope,
        excludeScope,
        applyToTitle,
        applyToContent,
        sortOrder,
        createdAt,
        updatedAt,
        deleted,
      });
    }
    return { imported, rejectedCount };
  }

  static exportReplaceRulesJson(rules: ReplaceRuleRecord[]): string {
    const active: ReplaceRuleRecord[] = [];
    for (let i = 0; i < rules.length; i++) {
      if (!rules[i].deleted) {
        active.push(rules[i]);
      }
    }
    return JSON.stringify(active, null, 2);
  }

  static mergeReplaceRules(local: ReplaceRuleRecord[], remote: ReplaceRuleRecord[]): ReplaceRuleRecord[] {
    const byId = new Map<string, ReplaceRuleRecord>();
    const upsert = (item: ReplaceRuleRecord): void => {
      if (item.id.length === 0) return;
      const existing = byId.get(item.id);
      if (existing === undefined) {
        byId.set(item.id, item);
      } else if (item.updatedAt > existing.updatedAt) {
        byId.set(item.id, item);
      } else if (item.updatedAt === existing.updatedAt && item.deleted && !existing.deleted) {
        byId.set(item.id, item);
      }
    };
    for (let i = 0; i < local.length; i++) upsert(local[i]);
    for (let i = 0; i < remote.length; i++) upsert(remote[i]);
    const out = Array.from(byId.values());
    out.sort((a: ReplaceRuleRecord, b: ReplaceRuleRecord): number => {
      if (a.sortOrder !== b.sortOrder) return a.sortOrder - b.sortOrder;
      return a.id < b.id ? -1 : (a.id > b.id ? 1 : 0);
    });
    return out;
  }
}
