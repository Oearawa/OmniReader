export interface EpubInlineImage {
  relPath: string;
  altText: string;
}

export type RichBlockKind = 'BODY' | 'H1' | 'H2' | 'H3' | 'BLOCKQUOTE' | 'CAPTION' | 'HR' | 'IMAGE';
export type RichTextAlign = 'LEFT' | 'CENTER' | 'RIGHT';

export interface InlineTextSpan {
  start: number;
  end: number;
  bold: boolean;
  italic: boolean;
}

export interface ParsedInlineText {
  plainText: string;
  spans: InlineTextSpan[];
}

export interface ParsedStructuredLine {
  kind: RichBlockKind;
  align: RichTextAlign;
  plainText: string;
  inlineSpans: InlineTextSpan[];
  image: EpubInlineImage | null;
  noIndent?: boolean;
}

export const IMAGE_MARKER_PREFIX: string = '[[OMNI_IMG:';
export const IMAGE_MARKER_SUFFIX: string = ']]';
export const H1_MARKER: string = '[[OMNI_H1]]';
export const H2_MARKER: string = '[[OMNI_H2]]';
export const H3_MARKER: string = '[[OMNI_H3]]';
export const BQ_MARKER: string = '[[OMNI_BQ]]';
export const CAPTION_MARKER: string = '[[OMNI_CAPTION]]';
export const CENTER_MARKER: string = '[[OMNI_CENTER]]';
export const RIGHT_MARKER: string = '[[OMNI_RIGHT]]';
export const NOINDENT_MARKER: string = '[[OMNI_NOINDENT]]';
export const HR_MARKER: string = '[[OMNI_HR]]';

export interface EpubStructuredExtraction {
  text: string;
  anchorOffsets: Map<string, number>;
}

export const BOLD_START: string = '\uE001';
export const BOLD_END: string = '\uE002';
export const ITALIC_START: string = '\uE003';
export const ITALIC_END: string = '\uE004';
const ANCHOR_START: string = '\uE005';
const ANCHOR_END: string = '\uE006';

const BODY_REGEX: RegExp = /<body[^>]*>([\s\S]*?)<\/body>/i;
const COMMENT_REGEX: RegExp = /<!--[\s\S]*?-->/g;
const STRIP_BLOCK_REGEX: RegExp = /<(script|style|head|svg|title|rt|rp|noscript)\b[^>]*>[\s\S]*?<\/\1>/gi;
const STRIP_NON_SVG_BLOCK_REGEX: RegExp = /<(script|style|head|title|rt|rp|noscript)\b[^>]*>[\s\S]*?<\/\1>/gi;
const SVG_BLOCK_REGEX: RegExp = /<svg\b[^>]*>([\s\S]*?)<\/svg>/gi;
const IMAGE_TAG_REGEX: RegExp = /<(?:img|image)\b[^>]*?\/?>/gi;
const SRC_ATTR_ONLY_REGEX: RegExp = /(?:^|[\s])src\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>/]+))/i;
const XLINK_HREF_ATTR_REGEX: RegExp = /(?:^|[\s])xlink:href\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>/]+))/i;
const HREF_ATTR_ONLY_REGEX: RegExp = /(?:^|[\s])href\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>/]+))/i;
const ANCHOR_TAG_REGEX: RegExp = /<[a-zA-Z][a-zA-Z0-9:_-]*\b[^>]*?(?:^|[\s])(?:id|name)\s*=\s*(?:"([^"]+)"|'([^']+)')[^>]*>/gi;
const ANCHOR_SENTINEL_REGEX: RegExp = /\uE005([^\uE006]+)\uE006/g;
const ALT_ATTR_REGEX: RegExp = /(?:^|[\s])alt\s*=\s*(?:"([^"]*)"|'([^']*)')/i;
const BLOCKQUOTE_REGEX: RegExp = /<blockquote\b[^>]*>([\s\S]*?)<\/blockquote>/gi;
const HEADING_REGEX: RegExp = /<(h[1-6])\b([^>]*)>([\s\S]*?)<\/\1>/gi;
const FIGCAPTION_REGEX: RegExp = /<figcaption\b[^>]*>([\s\S]*?)<\/figcaption>/gi;
const LIST_ITEM_REGEX: RegExp = /<li\b[^>]*>([\s\S]*?)<\/li>/gi;
const TABLE_ROW_REGEX: RegExp = /<tr\b[^>]*>([\s\S]*?)<\/tr>/gi;
const TABLE_CELL_SEP_REGEX: RegExp = /<\/t[dh]>\s*<t[dh]\b[^>]*>/gi;
const ALIGNED_P_REGEX: RegExp = /<p\b([^>]*)>((?:(?!<\/?p\b)[\s\S])*?)<\/p>/gi;
const ALIGNED_DIV_REGEX: RegExp = /<div\b([^>]*)>((?:(?!<\/?div\b)[\s\S])*?)<\/div>/gi;
const HR_TAG_REGEX: RegExp = /<hr\b[^>]*\/?>/gi;
const STRONG_OPEN_REGEX: RegExp = /<(?:strong|b)(?:\s[^>]*)?>/gi;
const STRONG_CLOSE_REGEX: RegExp = /<\/(?:strong|b)>/gi;
const EM_OPEN_REGEX: RegExp = /<(?:em|i)(?:\s[^>]*)?>/gi;
const EM_CLOSE_REGEX: RegExp = /<\/(?:em|i)>/gi;
const BR_TAG_REGEX: RegExp = /<br\s*\/?>/gi;
const BLOCK_TAG_REGEX: RegExp = /<\/?(?:p|div|h[1-6]|li|ul|ol|dl|dt|dd|tr|table|caption|section|article|aside|header|footer|main|pre|hr|figure|figcaption)\b[^>]*>/gi;
const ANY_TAG_REGEX: RegExp = /<[^>]+>/g;
const ENTITY_REGEX: RegExp = /&(#x?[0-9a-fA-F]+|[a-zA-Z]+);/g;
const MULTI_BLANK_LINE_REGEX: RegExp = /[\t\x0B\f\r ]*\n[\t\x0B\f\r ]*/g;
const COLLAPSE_SPACES_REGEX: RegExp = /[ \t]+/g;
const INVISIBLE_CHAR_REGEX: RegExp = /[\u200B\u200C\u200D\uFEFF\u00AD]/g;
const SCENE_BREAK_LINE_REGEX: RegExp = /^(?:[*＊·•▪◆◇★☆~～\-=—─━_]{3,}|(?:[*＊·•—─\-]\s+){2,}[*＊·•—─\-])$/;
const LIST_ALREADY_PREFIXED_REGEX: RegExp = /^(?:[•·▪▫◦\-—]|\d{1,3}[.、)）]|\(\d{1,3}\)|[①-⑳])/;
const INTERNAL_MARKER_REGEX: RegExp = /\[\[OMNI_(?:H[1-3]|BQ|CAPTION|CENTER|RIGHT|NOINDENT|HR)\]\]/g;
const OPEN_STYLE_SPACE_REGEX: RegExp = /([\uE001\uE003])\s+/g;
const CLOSE_STYLE_SPACE_REGEX: RegExp = /\s+([\uE002\uE004])/g;

function decodeNamedEntity(name: string): string | null {
  switch (name.toLowerCase()) {
    case 'nbsp':
    case 'ensp':
    case 'thinsp':
      return ' ';
    case 'emsp':
      return '　';
    case 'amp':
      return '&';
    case 'lt':
      return '<';
    case 'gt':
      return '>';
    case 'quot':
      return '"';
    case 'apos':
      return "'";
    case 'mdash':
      return '—';
    case 'ndash':
      return '–';
    case 'hellip':
      return '…';
    case 'ldquo':
      return '“';
    case 'rdquo':
      return '”';
    case 'lsquo':
      return '‘';
    case 'rsquo':
      return '’';
    case 'sbquo':
      return '‚';
    case 'bdquo':
      return '„';
    case 'middot':
      return '·';
    case 'bull':
      return '•';
    case 'copy':
      return '©';
    case 'reg':
      return '®';
    case 'trade':
      return '™';
    case 'times':
      return '×';
    case 'divide':
      return '÷';
    case 'laquo':
      return '«';
    case 'raquo':
      return '»';
    case 'lsaquo':
      return '‹';
    case 'rsaquo':
      return '›';
    case 'prime':
      return '′';
    case 'deg':
      return '°';
    case 'plusmn':
      return '±';
    case 'sect':
      return '§';
    case 'para':
      return '¶';
    case 'dagger':
      return '†';
    case 'permil':
      return '‰';
    case 'euro':
      return '€';
    case 'pound':
      return '£';
    case 'yen':
      return '¥';
    case 'larr':
      return '←';
    case 'rarr':
      return '→';
    case 'uarr':
      return '↑';
    case 'darr':
      return '↓';
    default:
      if (name === 'Prime') return '″';
      if (name === 'Dagger') return '‡';
      return null;
  }
}

function decodeHtmlEntities(input: string): string {
  return input.replace(ENTITY_REGEX, (full: string, token: string): string => {
    if (token.startsWith('#')) {
      const raw = token.slice(1);
      const isHex = raw.startsWith('x') || raw.startsWith('X');
      const code = Number.parseInt(isHex ? raw.slice(1) : raw, isHex ? 16 : 10);
      if (Number.isInteger(code) && code >= 1 && code <= 0x10FFFF) {
        if (code === 0xA0) {
          return ' ';
        }
        return String.fromCodePoint(code);
      }
      return full;
    }
    const mapped = decodeNamedEntity(token);
    return mapped !== null ? mapped : full;
  });
}

function safeDecodeUriStr(input: string): string {
  if (input.indexOf('%') < 0) {
    return input;
  }
  try {
    return decodeURIComponent(input);
  } catch {
    return input;
  }
}

export function resolveEpubRelativeResourcePath(chapterHref: string, rawSrc: string): string | null {
  const trimmed = rawSrc.trim();
  if (trimmed.length === 0) {
    return null;
  }
  const lower = trimmed.toLowerCase();
  if (lower.startsWith('data:image/') && lower.indexOf(';base64,') >= 0) {
    return trimmed.replace(/[\r\n ]+/g, '');
  }
  if (
    lower.startsWith('http://') ||
    lower.startsWith('https://') ||
    lower.startsWith('data:') ||
    lower.startsWith('blob:') ||
    lower.startsWith('file://') ||
    lower.startsWith('javascript:')
  ) {
    return null;
  }
  const cleanSrc = trimmed.split('#')[0].split('?')[0].replace(/\\/g, '/').trim();
  if (cleanSrc.length === 0) {
    return null;
  }

  let combined = '';
  if (cleanSrc.startsWith('/')) {
    combined = cleanSrc.replace(/^\/+/, '');
  } else {
    const cleanBase = chapterHref.split('#')[0].split('?')[0].replace(/\\/g, '/').replace(/^\/+/, '');
    const slashIdx = cleanBase.lastIndexOf('/');
    const baseDir = slashIdx >= 0 ? cleanBase.substring(0, slashIdx) : '';
    combined = baseDir.length === 0 ? cleanSrc : `${baseDir}/${cleanSrc}`;
  }

  const stack: string[] = [];
  const segs = combined.split('/');
  for (let i = 0; i < segs.length; i++) {
    const seg = safeDecodeUriStr(segs[i]);
    if (seg.length === 0 || seg === '.') {
      continue;
    }
    if (seg === '..') {
      if (stack.length === 0) {
        return null;
      }
      stack.pop();
    } else {
      stack.push(seg);
    }
  }
  return stack.length === 0 ? null : stack.join('/');
}

export function parseImageMarkerLine(line: string): EpubInlineImage | null {
  const trimmed = line.trim();
  if (!trimmed.startsWith(IMAGE_MARKER_PREFIX) || !trimmed.endsWith(IMAGE_MARKER_SUFFIX)) {
    return null;
  }
  const payload = trimmed.substring(
    IMAGE_MARKER_PREFIX.length,
    trimmed.length - IMAGE_MARKER_SUFFIX.length,
  );
  const sepIdx = payload.indexOf('|');
  const relPath = (sepIdx >= 0 ? payload.substring(0, sepIdx) : payload).trim();
  const isDataImage = relPath.toLowerCase().startsWith('data:image/');
  if (relPath.length === 0 || (!isDataImage && (relPath.startsWith('/') || relPath.indexOf('..') >= 0))) {
    return null;
  }
  const altText = sepIdx >= 0 ? payload.substring(sepIdx + 1).trim() : '';
  return { relPath, altText };
}

function extractImageSrcAttr(tagHtml: string): string {
  const m = SRC_ATTR_ONLY_REGEX.exec(tagHtml) ?? XLINK_HREF_ATTR_REGEX.exec(tagHtml) ?? HREF_ATTR_ONLY_REGEX.exec(tagHtml);
  return m !== null ? (m[1] ?? m[2] ?? m[3] ?? '') : '';
}

function formatImageTagToken(tagHtml: string, chapterHref: string): string {
  const rawSrc = extractImageSrcAttr(tagHtml);
  const relPath = resolveEpubRelativeResourcePath(chapterHref, decodeHtmlEntities(rawSrc));
  if (relPath === null) {
    return '\n[插图]\n';
  }
  const altMatch = ALT_ATTR_REGEX.exec(tagHtml);
  const rawAlt = altMatch !== null ? (altMatch[1] ?? altMatch[2] ?? '') : '';
  const safeAlt = decodeHtmlEntities(rawAlt)
    .replace(/\|/g, ' ')
    .replace(/\]\]/g, ']')
    .replace(/[\r\n]+/g, ' ')
    .trim();
  return `\n${IMAGE_MARKER_PREFIX}${relPath}|${safeAlt}${IMAGE_MARKER_SUFFIX}\n`;
}

export function parseInlineStyledText(raw: string): ParsedInlineText {
  if (
    raw.indexOf(BOLD_START) < 0 &&
    raw.indexOf(ITALIC_START) < 0 &&
    raw.indexOf(BOLD_END) < 0 &&
    raw.indexOf(ITALIC_END) < 0
  ) {
    return { plainText: raw, spans: [] };
  }
  let out = '';
  const spans: InlineTextSpan[] = [];
  let boldDepth = 0;
  let italicDepth = 0;
  let runStart = 0;
  let runBold = false;
  let runItalic = false;

  const flushRun = (): void => {
    const end = out.length;
    if (end > runStart && (runBold || runItalic)) {
      spans.push({ start: runStart, end, bold: runBold, italic: runItalic });
    }
    runStart = end;
    runBold = boldDepth > 0;
    runItalic = italicDepth > 0;
  };

  for (let i = 0; i < raw.length; i++) {
    const ch = raw.charAt(i);
    if (ch === BOLD_START) {
      flushRun();
      boldDepth += 1;
      runBold = boldDepth > 0;
    } else if (ch === BOLD_END) {
      flushRun();
      if (boldDepth > 0) {
        boldDepth -= 1;
      }
      runBold = boldDepth > 0;
    } else if (ch === ITALIC_START) {
      flushRun();
      italicDepth += 1;
      runItalic = italicDepth > 0;
    } else if (ch === ITALIC_END) {
      flushRun();
      if (italicDepth > 0) {
        italicDepth -= 1;
      }
      runItalic = italicDepth > 0;
    } else {
      out += ch;
    }
  }
  flushRun();
  return { plainText: out, spans };
}

export function parseStructuredBlockLine(rawLine: string): ParsedStructuredLine {
  const trimmed = rawLine.trim();
  if (trimmed === HR_MARKER) {
    return { kind: 'HR', align: 'CENTER', plainText: '', inlineSpans: [], image: null };
  }
  if (trimmed.startsWith(IMAGE_MARKER_PREFIX)) {
    const img = parseImageMarkerLine(trimmed);
    if (img !== null) {
      return { kind: 'IMAGE', align: 'CENTER', plainText: img.altText, inlineSpans: [], image: img };
    }
  }

  let kind: RichBlockKind = 'BODY';
  let align: RichTextAlign = 'LEFT';
  let noIndent = false;
  let body = trimmed;

  let matched = true;
  while (matched) {
    matched = false;
    if (body.startsWith(H1_MARKER)) {
      kind = 'H1';
      body = body.substring(H1_MARKER.length).trimStart();
      matched = true;
    } else if (body.startsWith(H2_MARKER)) {
      kind = 'H2';
      body = body.substring(H2_MARKER.length).trimStart();
      matched = true;
    } else if (body.startsWith(H3_MARKER)) {
      kind = 'H3';
      body = body.substring(H3_MARKER.length).trimStart();
      matched = true;
    } else if (body.startsWith(BQ_MARKER)) {
      kind = 'BLOCKQUOTE';
      body = body.substring(BQ_MARKER.length).trimStart();
      matched = true;
    } else if (body.startsWith(CAPTION_MARKER)) {
      kind = 'CAPTION';
      align = 'CENTER';
      body = body.substring(CAPTION_MARKER.length).trimStart();
      matched = true;
    } else if (body.startsWith(CENTER_MARKER)) {
      align = 'CENTER';
      body = body.substring(CENTER_MARKER.length).trimStart();
      matched = true;
    } else if (body.startsWith(RIGHT_MARKER)) {
      align = 'RIGHT';
      body = body.substring(RIGHT_MARKER.length).trimStart();
      matched = true;
    } else if (body.startsWith(NOINDENT_MARKER)) {
      noIndent = true;
      body = body.substring(NOINDENT_MARKER.length).trimStart();
      matched = true;
    }
  }

  const cleanedBody = body.indexOf('[[OMNI_') >= 0
    ? body.replace(INTERNAL_MARKER_REGEX, '').trimStart()
    : body;
  const parsed = parseInlineStyledText(cleanedBody);
  return { kind, align, plainText: parsed.plainText, inlineSpans: parsed.spans, image: null, noIndent };
}

function detectAlignMarker(attrs: string): string {
  const lower = attrs.toLowerCase();
  if (
    lower.includes('caption') ||
    lower.includes('figcaption') ||
    lower.includes('img-desc') ||
    lower.includes('图注')
  ) {
    return CAPTION_MARKER;
  }
  if (
    /text-align\s*:\s*center/.test(lower) ||
    /\balign\s*=\s*["']?center\b/.test(lower) ||
    /\bclass\s*=\s*["'][^"']*\b(?:center|centered|poem|poetry|verse|epigraph|dedication|title)\b/.test(lower)
  ) {
    return CENTER_MARKER;
  }
  if (
    /text-align\s*:\s*right/.test(lower) ||
    /\balign\s*=\s*["']?right\b/.test(lower) ||
    /\bclass\s*=\s*["'][^"']*\b(?:right|signature|sign|author-sign|date-right)\b/.test(lower)
  ) {
    return RIGHT_MARKER;
  }
  if (
    /text-indent\s*:\s*0(?:px|em|rem|pt|%)?(?:\s|;|$)/.test(lower) ||
    /\bclass\s*=\s*["'][^"']*\b(?:no-indent|noindent)\b/.test(lower)
  ) {
    return NOINDENT_MARKER;
  }
  return '';
}

function stripLeadingSpacesAfterMarkers(line: string): string {
  if (line.startsWith(IMAGE_MARKER_PREFIX) || line === HR_MARKER) {
    return line;
  }
  let idx = 0;
  while (line.startsWith('[[OMNI_', idx)) {
    const close = line.indexOf(']]', idx);
    if (close < 0) break;
    idx = close + 2;
  }
  const prefix = line.slice(0, idx);
  const rest = line.slice(idx).replace(/^[ \t\u3000]+/, '');
  return rest.length === 0 ? '' : `${prefix}${rest}`;
}

function extractHtmlFragment(html: string, chapterHref: string, structuredImages: boolean): string {
  const noComments = html.replace(COMMENT_REGEX, '');
  let noNonContent = '';
  if (!structuredImages) {
    noNonContent = noComments.replace(STRIP_BLOCK_REGEX, '');
  } else {
    const noScripts = noComments.replace(STRIP_NON_SVG_BLOCK_REGEX, '');
    noNonContent = noScripts.replace(SVG_BLOCK_REGEX, (_full: string, svgInner: string): string => {
      const tokens: string[] = [];
      let m: RegExpExecArray | null = IMAGE_TAG_REGEX.exec(svgInner);
      while (m !== null) {
        tokens.push(formatImageTagToken(m[0], chapterHref));
        m = IMAGE_TAG_REGEX.exec(svgInner);
      }
      IMAGE_TAG_REGEX.lastIndex = 0;
      return tokens.join('');
    });
  }

  const withBlockquotes = noNonContent.replace(
    BLOCKQUOTE_REGEX,
    (_full: string, innerHtml: string): string => {
      const inner = extractHtmlFragment(innerHtml, chapterHref, structuredImages);
      if (inner.length === 0) {
        return '\n';
      }
      const prefix = structuredImages ? BQ_MARKER : '> ';
      const lines = inner.split('\n');
      const prefixed: string[] = [];
      for (let i = 0; i < lines.length; i++) {
        const t = lines[i].trim();
        if (t.length === 0) {
          prefixed.push('');
        } else {
          prefixed.push(t.startsWith(prefix) ? t : `${prefix}${t}`);
        }
      }
      return `\n${prefixed.join('\n')}\n`;
    }
  );

  let withHeadingsAndMeta = withBlockquotes;
  if (structuredImages) {
    const withHr = withBlockquotes.replace(HR_TAG_REGEX, `\n${HR_MARKER}\n`);
    const withCaptions = withHr.replace(
      FIGCAPTION_REGEX,
      (_full: string, innerHtml: string): string => {
        const inner = extractHtmlFragment(innerHtml, chapterHref, true);
        if (inner.length === 0) {
          return '\n';
        }
        const lines = inner.split('\n').filter((l: string) => l.trim().length > 0);
        const marked: string[] = [];
        for (let i = 0; i < lines.length; i++) {
          marked.push(`${CAPTION_MARKER}${lines[i]}`);
        }
        return `\n${marked.join('\n')}\n`;
      }
    );
    const withHeadings = withCaptions.replace(
      HEADING_REGEX,
      (_full: string, tag: string, attrs: string, innerHtml: string): string => {
        const inner = extractHtmlFragment(innerHtml, chapterHref, true);
        if (inner.length === 0) {
          return '\n';
        }
        const tagLower = tag.toLowerCase();
        const hMarker = tagLower === 'h1' ? H1_MARKER : (tagLower === 'h2' ? H2_MARKER : H3_MARKER);
        const detectedAlign = detectAlignMarker(attrs);
        const alignMarker = detectedAlign === CENTER_MARKER || detectedAlign === RIGHT_MARKER
          ? detectedAlign
          : (inner.indexOf(CENTER_MARKER) >= 0
            ? CENTER_MARKER
            : (inner.indexOf(RIGHT_MARKER) >= 0 ? RIGHT_MARKER : ''));
        const prefix = alignMarker === CENTER_MARKER || alignMarker === RIGHT_MARKER ? `${hMarker}${alignMarker}` : hMarker;
        const mergedHeading = inner
          .split('\n')
          .map((l: string) => l.replace(INTERNAL_MARKER_REGEX, '').trim())
          .filter((l: string) => l.length > 0)
          .join(' ')
          .replace(OPEN_STYLE_SPACE_REGEX, '$1')
          .replace(CLOSE_STYLE_SPACE_REGEX, '$1');
        return mergedHeading.length === 0 ? '\n' : `\n${prefix}${mergedHeading}\n`;
      }
    );
    const withListItems = withHeadings.replace(
      LIST_ITEM_REGEX,
      (full: string, innerHtml: string): string => {
        const lowerInner = innerHtml.toLowerCase();
        if (lowerInner.includes('<ul') || lowerInner.includes('<ol')) {
          return full;
        }
        const inner = extractHtmlFragment(innerHtml, chapterHref, true);
        if (inner.length === 0) {
          return '\n';
        }
        const lines = inner.split('\n').filter((l: string) => l.trim().length > 0);
        const marked: string[] = [];
        for (let i = 0; i < lines.length; i++) {
          const t = lines[i].trim();
          if (t.startsWith('[[OMNI_')) {
            marked.push(t);
          } else if (i === 0 && !LIST_ALREADY_PREFIXED_REGEX.test(t)) {
            marked.push(`${NOINDENT_MARKER}• ${t}`);
          } else {
            marked.push(`${NOINDENT_MARKER}${t}`);
          }
        }
        return `\n${marked.join('\n')}\n`;
      }
    );
    const withTableRows = withListItems.replace(
      TABLE_ROW_REGEX,
      (_full: string, innerHtml: string): string => {
        const separated = innerHtml.replace(TABLE_CELL_SEP_REGEX, ' · ');
        const inner = extractHtmlFragment(separated, chapterHref, true);
        if (inner.length === 0) {
          return '\n';
        }
        const joined = inner.split('\n').map((l: string) => l.trim()).filter((l: string) => l.length > 0).join(' · ');
        return joined.length === 0 ? '\n' : `\n${NOINDENT_MARKER}${joined}\n`;
      }
    );
    const replaceAligned = (full: string, attrs: string, innerHtml: string): string => {
      const alignMarker = detectAlignMarker(attrs);
      const lowerInner = innerHtml.toLowerCase();
      if (
        alignMarker.length === 0 ||
        lowerInner.includes('<p') ||
        lowerInner.includes('<div') ||
        lowerInner.includes('<img')
      ) {
        return full;
      }
      const inner = extractHtmlFragment(innerHtml, chapterHref, true);
      if (inner.length === 0) {
        return '\n';
      }
      const lines = inner.split('\n').filter((l: string) => l.trim().length > 0);
      const marked: string[] = [];
      for (let i = 0; i < lines.length; i++) {
        marked.push(lines[i].startsWith('[[OMNI_') ? lines[i] : `${alignMarker}${lines[i]}`);
      }
      return `\n${marked.join('\n')}\n`;
    };
    withHeadingsAndMeta = withTableRows
      .replace(ALIGNED_P_REGEX, replaceAligned)
      .replace(ALIGNED_DIV_REGEX, replaceAligned);
  }

  const withTableCells = withHeadingsAndMeta.replace(TABLE_CELL_SEP_REGEX, ' · ');
  const withImages = !structuredImages
    ? withTableCells.replace(IMAGE_TAG_REGEX, '\n[插图]\n')
    : withTableCells.replace(IMAGE_TAG_REGEX, (tagHtml: string): string => formatImageTagToken(tagHtml, chapterHref));

  let withInlineStyles = withImages;
  if (structuredImages) {
    withInlineStyles = withImages
      .replace(STRONG_OPEN_REGEX, BOLD_START)
      .replace(STRONG_CLOSE_REGEX, BOLD_END)
      .replace(EM_OPEN_REGEX, ITALIC_START)
      .replace(EM_CLOSE_REGEX, ITALIC_END);
  }
  const withBr = withInlineStyles.replace(BR_TAG_REGEX, '\n');
  const withBreaks = withBr.replace(BLOCK_TAG_REGEX, '\n');
  const stripped = withBreaks.replace(ANY_TAG_REGEX, '');
  const decoded = decodeHtmlEntities(stripped);
  const cleanedInvisible = decoded.replace(INVISIBLE_CHAR_REGEX, '');
  const normalized = cleanedInvisible
    .replace(/\r\n/g, '\n')
    .replace(/\r/g, '\n')
    .replace(MULTI_BLANK_LINE_REGEX, '\n')
    .replace(COLLAPSE_SPACES_REGEX, ' ')
    .replace(/\n{2,}/g, '\n')
    .trim();
  if (!structuredImages || normalized.length === 0) {
    return normalized;
  }
  const rawSplit = normalized.split('\n');
  const cleanedLines: string[] = [];
  let prevHeadingNorm: string | null = null;
  for (let i = 0; i < rawSplit.length; i++) {
    const trimmedLine = rawSplit[i].trim();
    if (trimmedLine.length === 0) continue;
    const cleanedLine = stripLeadingSpacesAfterMarkers(trimmedLine);
    if (cleanedLine.length === 0) continue;
    const parsedCur = parseStructuredBlockLine(cleanedLine);
    if (parsedCur.kind === 'BODY' && SCENE_BREAK_LINE_REGEX.test(parsedCur.plainText.trim())) {
      if (cleanedLines.length === 0 || cleanedLines[cleanedLines.length - 1] !== HR_MARKER) {
        cleanedLines.push(HR_MARKER);
      }
      prevHeadingNorm = null;
      continue;
    }
    if (parsedCur.kind === 'HR') {
      if (cleanedLines.length === 0 || cleanedLines[cleanedLines.length - 1] !== HR_MARKER) {
        cleanedLines.push(HR_MARKER);
      }
      prevHeadingNorm = null;
      continue;
    }
    if (parsedCur.kind === 'H1' || parsedCur.kind === 'H2' || parsedCur.kind === 'H3') {
      prevHeadingNorm = parsedCur.plainText.replace(/\s+/g, '').trim();
      cleanedLines.push(cleanedLine);
      continue;
    }
    if (parsedCur.kind === 'BODY' && prevHeadingNorm !== null) {
      const curNorm = parsedCur.plainText.replace(/\s+/g, '').trim();
      const headingMatch = prevHeadingNorm;
      prevHeadingNorm = null;
      if (curNorm.length > 0 && curNorm === headingMatch) {
        continue;
      }
    } else {
      prevHeadingNorm = null;
    }
    cleanedLines.push(cleanedLine);
  }
  for (let i = 1; i < cleanedLines.length; i++) {
    const prev = cleanedLines[i - 1].trim();
    const cur = cleanedLines[i].trim();
    if (prev.startsWith(IMAGE_MARKER_PREFIX) && cur.startsWith(CENTER_MARKER)) {
      const content = cur.substring(CENTER_MARKER.length).trim();
      const plainLen = parseInlineStyledText(content).plainText.length;
      if (plainLen >= 1 && plainLen <= 42) {
        cleanedLines[i] = `${CAPTION_MARKER}${content}`;
      }
    }
  }
  return cleanedLines.join('\n');
}

/**
 * Extracts clean plain text from an EPUB XHTML/HTML chapter document for purified native reading and TTS.
 */
export function extractEpubPlainText(xhtml: string): string {
  if (xhtml.trim().length === 0) {
    return '';
  }
  const bodyMatch = BODY_REGEX.exec(xhtml);
  const target = bodyMatch !== null ? bodyMatch[1] : xhtml;
  return extractHtmlFragment(target, '', false);
}

/**
 * Extracts readable text while preserving `<img>` / `<svg><image>` illustration markers in order.
 */
export function extractEpubStructuredText(xhtml: string, chapterHref: string = ''): string {
  if (xhtml.trim().length === 0) {
    return '';
  }
  const bodyMatch = BODY_REGEX.exec(xhtml);
  const target = bodyMatch !== null ? bodyMatch[1] : xhtml;
  return extractHtmlFragment(target, chapterHref, true);
}

/**
 * Extracts structured text AND a map from HTML element `id`/`name` attributes to their exact
 * character offset in the extracted text, enabling accurate `#fragment` TOC & footnote jumps.
 */
export function extractEpubStructuredTextWithAnchors(
  xhtml: string,
  chapterHref: string = '',
): EpubStructuredExtraction {
  const emptyAnchors: Map<string, number> = new Map<string, number>();
  if (xhtml.trim().length === 0) {
    return { text: '', anchorOffsets: emptyAnchors };
  }
  const bodyMatch = BODY_REGEX.exec(xhtml);
  const target = bodyMatch !== null ? bodyMatch[1] : xhtml;
  const tagged = target.replace(
    ANCHOR_TAG_REGEX,
    (full: string, id1: string, id2: string): string => {
      const rawId = (id1 !== undefined && id1.length > 0 ? id1 : (id2 ?? '')).trim();
      if (rawId.length === 0 || rawId.indexOf(ANCHOR_START) >= 0 || rawId.indexOf(ANCHOR_END) >= 0) {
        return full;
      }
      return `${full}${ANCHOR_START}${rawId}${ANCHOR_END}`;
    },
  );
  const rawWithSentinels = extractHtmlFragment(tagged, chapterHref, true);
  if (rawWithSentinels.indexOf(ANCHOR_START) < 0) {
    return { text: rawWithSentinels, anchorOffsets: emptyAnchors };
  }
  const anchors: Map<string, number> = new Map<string, number>();
  let cleanText = '';
  let cursor = 0;
  ANCHOR_SENTINEL_REGEX.lastIndex = 0;
  let m: RegExpExecArray | null = ANCHOR_SENTINEL_REGEX.exec(rawWithSentinels);
  while (m !== null) {
    if (m.index > cursor) {
      cleanText += rawWithSentinels.slice(cursor, m.index);
    }
    const offset = cleanText.length;
    const rawId = m[1].trim();
    if (rawId.length > 0) {
      if (!anchors.has(rawId)) anchors.set(rawId, offset);
      const lower = rawId.toLowerCase();
      if (!anchors.has(lower)) anchors.set(lower, offset);
      const decoded = safeDecodeUriStr(rawId);
      if (decoded !== rawId) {
        if (!anchors.has(decoded)) anchors.set(decoded, offset);
        const decodedLower = decoded.toLowerCase();
        if (!anchors.has(decodedLower)) anchors.set(decodedLower, offset);
      }
    }
    cursor = m.index + m[0].length;
    m = ANCHOR_SENTINEL_REGEX.exec(rawWithSentinels);
  }
  if (cursor < rawWithSentinels.length) {
    cleanText += rawWithSentinels.slice(cursor);
  }
  const maxOff = cleanText.length;
  const clamped: Map<string, number> = new Map<string, number>();
  anchors.forEach((v: number, k: string) => {
    clamped.set(k, Math.max(0, Math.min(maxOff, v)));
  });
  return { text: cleanText, anchorOffsets: clamped };
}

export function resolveEpubAnchorOffset(anchorOffsets: Map<string, number>, fragment: string | null): number | null {
  if (fragment === null || fragment.trim().length === 0 || anchorOffsets.size === 0) {
    return null;
  }
  const clean = fragment.trim().replace(/^#/, '');
  if (clean.length === 0) {
    return null;
  }
  const direct = anchorOffsets.get(clean);
  if (direct !== undefined) return direct;
  const lowerHit = anchorOffsets.get(clean.toLowerCase());
  if (lowerHit !== undefined) return lowerHit;
  const decoded = safeDecodeUriStr(clean);
  const decodedHit = anchorOffsets.get(decoded);
  if (decodedHit !== undefined) return decodedHit;
  const decodedLowerHit = anchorOffsets.get(decoded.toLowerCase());
  return decodedLowerHit !== undefined ? decodedLowerHit : null;
}
