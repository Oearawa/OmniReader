import {
  DetectedCharset,
  HarmonyTxtByteDecoder,
  TxtByteDecoder,
} from './TxtCharsetDetector';

export interface ChapterIndex {
  chapterIndex: number;
  title: string;
  startByteOffset: number;
  endByteOffset: number;
}

export interface TextChapterSlice {
  index: number;
  title: string;
  startOffset: number;
  endOffset: number;
  content: string;
}

export interface TxtChapterRules {
  version: number;
  name: string;
  maxTitleLength: number;
  preambleTitle: string;
  singleChunkTitle: string;
  fallbackChunkTitleTemplate: string;
  fallbackChunkChars: number;
  fallbackChunkBytes: number;
  maxChapterChars?: number;
  maxChapterBytes?: number;
  patterns: string[];
}

interface HeadingMatch {
  offset: number;
  title: string;
}

export const STREAM_SCAN_CHUNK_BYTES: number = 65536;

export const DEFAULT_TXT_CHAPTER_RULES: TxtChapterRules = {
  version: 1,
  name: 'omni_reader_txt_chapter_rules_v1',
  maxTitleLength: 45,
  preambleTitle: '序言',
  singleChunkTitle: '正文',
  fallbackChunkTitleTemplate: '第 {index} 部分',
  fallbackChunkChars: 4000,
  fallbackChunkBytes: 12288,
  maxChapterChars: 120000,
  maxChapterBytes: 360000,
  patterns: [
    '^第[零一二三四五六七八九十百千万两0-9]{1,9}[章节卷回集部篇](?:[\\s　:：\\-—·、.].*)?$',
    '^【第[零一二三四五六七八九十百千万两0-9]{1,9}[章节卷回集部篇][^】]{0,30}】$',
    '^(?:序章|楔子|引子|前言|序言|尾声|后记|番外)(?:[\\s　:：\\-—·、.0-9零一二三四五六七八九十].*)?$',
    '^(?:Chapter|CHAPTER|chapter|Prologue|PROLOGUE|prologue|Epilogue|EPILOGUE|epilogue)(?:\\s+[0-9IVXLCDMivxlcdm]+)?(?:[\\s:：\\-—.].*)?$',
    '^[0-9]{1,4}[\\s　、.．:：\\-—]+\\S.*$',
  ],
};

export function parseTxtChapterRules(rawJson: string): TxtChapterRules {
  return JSON.parse(rawJson) as TxtChapterRules;
}

export function buildTxtChapterRulesWithCustomPattern(
  customPattern: string | null | undefined,
  base: TxtChapterRules = DEFAULT_TXT_CHAPTER_RULES,
): TxtChapterRules {
  const trimmed = (customPattern ?? '').trim();
  if (
    trimmed.length === 0 ||
    trimmed.length > 160 ||
    /\([^)]*(?:[+*]|\{\d*,\d*\})[^)]*\)(?:[+*]|\{\d*,\d*\})/.test(trimmed) ||
    /\(\([^)]*(?:[+*]|\{\d*,\d*\})[^)]*\)\)(?:[+*]|\{\d*,\d*\})/.test(trimmed)
  ) {
    return base;
  }
  try {
    new RegExp(trimmed);
  } catch (_e) {
    return base;
  }
  return {
    version: base.version,
    name: base.name,
    maxTitleLength: base.maxTitleLength,
    preambleTitle: base.preambleTitle,
    singleChunkTitle: base.singleChunkTitle,
    fallbackChunkTitleTemplate: base.fallbackChunkTitleTemplate,
    fallbackChunkChars: base.fallbackChunkChars,
    fallbackChunkBytes: base.fallbackChunkBytes,
    maxChapterChars: base.maxChapterChars,
    maxChapterBytes: base.maxChapterBytes,
    patterns: [trimmed, ...base.patterns],
  };
}

/**
 * Canonical TXT newline normalization: \r\n and \r -> \n.
 */
export function normalizeTxtNewlines(rawText: string): string {
  return rawText.replace(/\r\n/g, '\n').replace(/\r/g, '\n');
}

function compileRuleRegexes(rules: TxtChapterRules): RegExp[] {
  const regexes: RegExp[] = [];
  for (let i = 0; i < rules.patterns.length; i++) {
    regexes.push(new RegExp(rules.patterns[i]));
  }
  return regexes;
}

function matchesAnyPattern(trimmed: string, regexes: RegExp[]): boolean {
  for (let i = 0; i < regexes.length; i++) {
    if (regexes[i].test(trimmed)) {
      return true;
    }
  }
  return false;
}

/**
 * Deterministic in-memory TXT chapter splitting matching `shared/contracts/txt_chapter_rules.json`.
 */
export function splitTxtText(
  rawText: string,
  rules: TxtChapterRules = DEFAULT_TXT_CHAPTER_RULES,
  fallbackChunkCharsOverride: number | null = null
): TextChapterSlice[] {
  const normalized = normalizeTxtNewlines(rawText);
  const regexes = compileRuleRegexes(rules);
  const chunkChars = fallbackChunkCharsOverride ?? rules.fallbackChunkChars;

  if (normalized.length === 0) {
    return [
      {
        index: 0,
        title: rules.singleChunkTitle,
        startOffset: 0,
        endOffset: 0,
        content: '',
      },
    ];
  }

  const headings: HeadingMatch[] = [];
  let cursor = 0;
  while (cursor <= normalized.length) {
    const nlIdx = normalized.indexOf('\n', cursor);
    const lineEnd = nlIdx === -1 ? normalized.length : nlIdx;
    const trimmed = normalized.slice(cursor, lineEnd).trim();
    if (trimmed.length > 0 && trimmed.length <= rules.maxTitleLength) {
      if (matchesAnyPattern(trimmed, regexes)) {
        headings.push({ offset: cursor, title: trimmed });
      }
    }
    if (nlIdx === -1) {
      break;
    }
    cursor = nlIdx + 1;
  }

  if (headings.length === 0) {
    if (normalized.length <= chunkChars) {
      return [
        {
          index: 0,
          title: rules.singleChunkTitle,
          startOffset: 0,
          endOffset: normalized.length,
          content: normalized,
        },
      ];
    }
    const chunks: TextChapterSlice[] = [];
    let start = 0;
    let part = 1;
    while (start < normalized.length) {
      const end = Math.min(normalized.length, start + chunkChars);
      const title = rules.fallbackChunkTitleTemplate.replace('{index}', `${part}`);
      chunks.push({
        index: chunks.length,
        title: title,
        startOffset: start,
        endOffset: end,
        content: normalized.slice(start, end),
      });
      start = end;
      part += 1;
    }
    return chunks;
  }

  const chapters: TextChapterSlice[] = [];
  const firstOffset = headings[0].offset;
  if (firstOffset > 0 && normalized.slice(0, firstOffset).trim().length > 0) {
    chapters.push({
      index: chapters.length,
      title: rules.preambleTitle,
      startOffset: 0,
      endOffset: firstOffset,
      content: normalized.slice(0, firstOffset),
    });
  }

  const maxChapterChars = Math.max(chunkChars, rules.maxChapterChars ?? 120000);
  const subChunkChars = Math.max(256, chunkChars);
  for (let i = 0; i < headings.length; i++) {
    const start = headings[i].offset;
    const end = i + 1 < headings.length ? headings[i + 1].offset : normalized.length;
    if (end - start <= maxChapterChars) {
      chapters.push({
        index: chapters.length,
        title: headings[i].title,
        startOffset: start,
        endOffset: end,
        content: normalized.slice(start, end),
      });
    } else {
      let subCursor = start;
      let part = 1;
      while (subCursor < end) {
        let sliceEnd = Math.min(end, subCursor + subChunkChars);
        if (sliceEnd < end) {
          const searchStart = Math.max(subCursor + 1, sliceEnd - 256);
          const nlIdx = normalized.lastIndexOf('\n', sliceEnd - 1);
          if (nlIdx >= searchStart) {
            sliceEnd = nlIdx + 1;
          }
        }
        chapters.push({
          index: chapters.length,
          title: `${headings[i].title} (${part})`,
          startOffset: subCursor,
          endOffset: sliceEnd,
          content: normalized.slice(subCursor, sliceEnd),
        });
        subCursor = sliceEnd;
        part += 1;
      }
    }
  }
  return chapters;
}

function alignTxtByteBoundary(
  bytes: Uint8Array,
  start: number,
  proposedEnd: number,
  limitEnd: number,
  contentStart: number,
  detected: DetectedCharset
): number {
  if (proposedEnd >= limitEnd) {
    return limitEnd;
  }
  const isUtf16 = detected.encoding === 'UTF-16LE' || detected.encoding === 'UTF-16BE';
  if (isUtf16) {
    return (proposedEnd - contentStart) % 2 !== 0 && proposedEnd < limitEnd ? proposedEnd + 1 : proposedEnd;
  }
  const windowStart = Math.max(start + 1, proposedEnd - 512);
  for (let idx = proposedEnd - 1; idx >= windowStart; idx--) {
    if (bytes[idx] === 0x0a) {
      return idx + 1;
    }
  }
  if (detected.encoding === 'UTF-8') {
    let adjusted = proposedEnd;
    let back = 0;
    while (adjusted > start + 1 && back < 4 && (bytes[adjusted] & 0xc0) === 0x80) {
      adjusted -= 1;
      back += 1;
    }
    return adjusted;
  }
  return proposedEnd;
}

/**
 * 64 KiB chunked streaming scanner that builds exact byte-offset ChapterIndex entries.
 */
export function indexTxtBytes(
  bytes: Uint8Array,
  detected: DetectedCharset,
  decoder: TxtByteDecoder = new HarmonyTxtByteDecoder(),
  rules: TxtChapterRules = DEFAULT_TXT_CHAPTER_RULES
): ChapterIndex[] {
  const fileLength = bytes.length;
  const contentStart = Math.min(detected.bomLength, fileLength);
  if (fileLength <= contentStart) {
    return [
      {
        chapterIndex: 0,
        title: rules.singleChunkTitle,
        startByteOffset: contentStart,
        endByteOffset: fileLength,
      },
    ];
  }

  const regexes = compileRuleRegexes(rules);
  const isUtf16 = detected.encoding === 'UTF-16LE' || detected.encoding === 'UTF-16BE';
  const headings: HeadingMatch[] = isUtf16
    ? scanUtf16Headings(bytes, contentStart, detected, rules, regexes)
    : scanSingleByteNewlineHeadings(bytes, contentStart, detected, decoder, rules, regexes);

  if (headings.length === 0) {
    const totalContentBytes = fileLength - contentStart;
    const chunkBytes = Math.max(1024, rules.fallbackChunkBytes);
    if (totalContentBytes <= chunkBytes) {
      return [
        {
          chapterIndex: 0,
          title: rules.singleChunkTitle,
          startByteOffset: contentStart,
          endByteOffset: fileLength,
        },
      ];
    }
    const chunks: ChapterIndex[] = [];
    let start = contentStart;
    let part = 1;
    while (start < fileLength) {
      let end = alignTxtByteBoundary(
        bytes,
        start,
        Math.min(fileLength, start + chunkBytes),
        fileLength,
        contentStart,
        detected
      );
      if (end <= start) {
        end = Math.min(fileLength, start + chunkBytes);
      }
      const title = rules.fallbackChunkTitleTemplate.replace('{index}', `${part}`);
      chunks.push({
        chapterIndex: chunks.length,
        title: title,
        startByteOffset: start,
        endByteOffset: end,
      });
      start = end;
      part += 1;
    }
    return chunks;
  }

  const result: ChapterIndex[] = [];
  const firstHeadingOffset = headings[0].offset;
  if (firstHeadingOffset > contentStart) {
    const preambleText = decoder.decode(
      bytes.subarray(contentStart, firstHeadingOffset),
      detected.encoding
    );
    if (preambleText.trim().length > 0) {
      result.push({
        chapterIndex: result.length,
        title: rules.preambleTitle,
        startByteOffset: contentStart,
        endByteOffset: firstHeadingOffset,
      });
    }
  }

  const maxChapterBytes = Math.max(rules.fallbackChunkBytes, rules.maxChapterBytes ?? 360000);
  const subChunkBytes = Math.max(1024, rules.fallbackChunkBytes);
  for (let i = 0; i < headings.length; i++) {
    const start = headings[i].offset;
    const end = i + 1 < headings.length ? headings[i + 1].offset : fileLength;
    if (end - start <= maxChapterBytes) {
      result.push({
        chapterIndex: result.length,
        title: headings[i].title,
        startByteOffset: start,
        endByteOffset: end,
      });
    } else {
      let subCursor = start;
      let part = 1;
      while (subCursor < end) {
        let sliceEnd = alignTxtByteBoundary(
          bytes,
          subCursor,
          Math.min(end, subCursor + subChunkBytes),
          end,
          contentStart,
          detected
        );
        if (sliceEnd <= subCursor) {
          sliceEnd = Math.min(end, subCursor + subChunkBytes);
        }
        result.push({
          chapterIndex: result.length,
          title: `${headings[i].title} (${part})`,
          startByteOffset: subCursor,
          endByteOffset: sliceEnd,
        });
        subCursor = sliceEnd;
        part += 1;
      }
    }
  }
  return result;
}

function scanSingleByteNewlineHeadings(
  bytes: Uint8Array,
  contentStart: number,
  detected: DetectedCharset,
  decoder: TxtByteDecoder,
  rules: TxtChapterRules,
  regexes: RegExp[]
): HeadingMatch[] {
  const headings: HeadingMatch[] = [];
  const maxLineBytes = rules.maxTitleLength * 4 + 32;
  const lineBytes: number[] = [];
  let lineTooLong = false;
  let lineStartOffset = contentStart;
  let prevWasCr = false;

  const flushLine = (): void => {
    if (!lineTooLong && lineBytes.length > 0) {
      const trimmed = decoder.decode(new Uint8Array(lineBytes), detected.encoding).trim();
      if (trimmed.length > 0 && trimmed.length <= rules.maxTitleLength) {
        if (matchesAnyPattern(trimmed, regexes)) {
          headings.push({ offset: lineStartOffset, title: trimmed });
        }
      }
    }
    lineBytes.length = 0;
    lineTooLong = false;
  };

  for (let chunkStart = contentStart; chunkStart < bytes.length; chunkStart += STREAM_SCAN_CHUNK_BYTES) {
    const chunkEnd = Math.min(bytes.length, chunkStart + STREAM_SCAN_CHUNK_BYTES);
    for (let offset = chunkStart; offset < chunkEnd; offset++) {
      const b = bytes[offset];
      if (b === 0x0a) {
        if (prevWasCr) {
          lineStartOffset = offset + 1;
          prevWasCr = false;
        } else {
          flushLine();
          lineStartOffset = offset + 1;
        }
      } else if (b === 0x0d) {
        flushLine();
        lineStartOffset = offset + 1;
        prevWasCr = true;
      } else {
        prevWasCr = false;
        if (!lineTooLong) {
          if (lineBytes.length < maxLineBytes) {
            lineBytes.push(b);
          } else {
            lineTooLong = true;
          }
        }
      }
    }
  }
  flushLine();
  return headings;
}

function scanUtf16Headings(
  bytes: Uint8Array,
  contentStart: number,
  detected: DetectedCharset,
  rules: TxtChapterRules,
  regexes: RegExp[]
): HeadingMatch[] {
  const headings: HeadingMatch[] = [];
  const isLe = detected.encoding === 'UTF-16LE';
  let lineStr = '';
  let lineTooLong = false;
  let lineStartOffset = contentStart;
  let prevWasCr = false;

  const flushLine = (): void => {
    if (!lineTooLong && lineStr.length > 0) {
      const trimmed = lineStr.trim();
      if (trimmed.length > 0 && trimmed.length <= rules.maxTitleLength) {
        if (matchesAnyPattern(trimmed, regexes)) {
          headings.push({ offset: lineStartOffset, title: trimmed });
        }
      }
    }
    lineStr = '';
    lineTooLong = false;
  };

  for (let offset = contentStart; offset + 1 < bytes.length; offset += 2) {
    const b0 = bytes[offset];
    const b1 = bytes[offset + 1];
    const codeUnit = isLe ? (b0 | (b1 << 8)) : ((b0 << 8) | b1);
    const ch = String.fromCharCode(codeUnit);
    if (ch === '\n') {
      if (prevWasCr) {
        lineStartOffset = offset + 2;
        prevWasCr = false;
      } else {
        flushLine();
        lineStartOffset = offset + 2;
      }
    } else if (ch === '\r') {
      flushLine();
      lineStartOffset = offset + 2;
      prevWasCr = true;
    } else {
      prevWasCr = false;
      if (!lineTooLong) {
        if (lineStr.length <= rules.maxTitleLength + 8) {
          lineStr += ch;
        } else {
          lineTooLong = true;
        }
      }
    }
  }
  flushLine();
  return headings;
}
