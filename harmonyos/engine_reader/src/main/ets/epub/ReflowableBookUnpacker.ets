import { util } from '@kit.ArkTS';
import { decodeUtf16Bytes, decodeUtf8Bytes } from '../txt/TxtCharsetDetector';

export interface UnpackedEbookChapter {
  fileName: string;
  title: string;
  xhtml: string;
}

export interface UnpackedEbookImage {
  fileName: string;
  mediaType: string;
  bytes: Uint8Array;
}

export interface UnpackedEbookArchive {
  title: string;
  author: string;
  coverImageFileName: string | null;
  chapters: UnpackedEbookChapter[];
  images: UnpackedEbookImage[];
}

interface ParsedMobiHeader {
  compression: number;
  textRecordCount: number;
  encryptionType: number;
  textEncoding: number;
  title: string;
  author: string;
  firstImageIndex: number | null;
  coverOffset: number | null;
  kf8BoundaryIndex: number | null;
  extraDataFlags: number;
  fdstIndex: number | null;
}

interface NestedFb2Section {
  title: string;
  xml: string;
}

interface ImageTypeInfo {
  ext: string;
  mime: string;
}

const MAX_CHAPTER_CHARS: number = 24000;
const COMPRESSION_NONE: number = 1;
const COMPRESSION_PALMDOC: number = 2;
const COMPRESSION_HUFFCDIC: number = 17480;

function readU16BE(bytes: Uint8Array, offset: number): number {
  return ((bytes[offset] & 0xFF) << 8) | (bytes[offset + 1] & 0xFF);
}

function readU32BE(bytes: Uint8Array, offset: number): number {
  return (
    ((bytes[offset] & 0xFF) * 16777216) +
    (((bytes[offset + 1] & 0xFF) << 16) |
      ((bytes[offset + 2] & 0xFF) << 8) |
      (bytes[offset + 3] & 0xFF))
  );
}

function decodeAscii(bytes: Uint8Array, offset: number, length: number): string {
  let out = '';
  const end = Math.min(bytes.length, offset + length);
  for (let i = offset; i < end; i++) {
    out += String.fromCharCode(bytes[i] & 0x7F);
  }
  return out;
}

function decodeTextBytes(bytes: Uint8Array, encoding: string): string {
  const lower = encoding.trim().toLowerCase();
  if (lower === 'utf-8' || lower === 'utf8') {
    return decodeUtf8Bytes(bytes);
  }
  if (lower === 'utf-16le' || lower === 'utf16le') {
    return decodeUtf16Bytes(bytes, true);
  }
  if (lower === 'utf-16be' || lower === 'utf16be') {
    return decodeUtf16Bytes(bytes, false);
  }
  try {
    const decoder = util.TextDecoder.create(encoding, { ignoreBOM: true });
    const decoded = decoder.decodeToString(bytes);
    if (decoded.length > 0 || bytes.length === 0) {
      return decoded;
    }
  } catch {
    // Fall through to byte-level Latin-1 decoding.
  }
  let fallback = '';
  for (let i = 0; i < bytes.length; i++) {
    fallback += String.fromCharCode(bytes[i]);
  }
  return fallback;
}

export function decodeFb2XmlBytes(bytes: Uint8Array): string {
  if (bytes.length >= 2) {
    if (bytes[0] === 0xFF && bytes[1] === 0xFE) {
      return decodeTextBytes(bytes.subarray(2), 'utf-16le');
    }
    if (bytes[0] === 0xFE && bytes[1] === 0xFF) {
      return decodeTextBytes(bytes.subarray(2), 'utf-16be');
    }
  }
  const head = decodeAscii(bytes, 0, Math.min(256, bytes.length));
  const encMatch = /encoding\s*=\s*["']([^"']+)["']/i.exec(head);
  const encName = encMatch !== null ? encMatch[1].trim().toLowerCase() : 'utf-8';
  return decodeTextBytes(bytes, encName.length > 0 ? encName : 'utf-8');
}

function escapeXml(text: string): string {
  return text
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;');
}

function stripXmlTags(text: string): string {
  return text
    .replace(/<[^>]+>/g, ' ')
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'")
    .replace(/&#160;/g, ' ');
}

function extractFirstTagBody(xml: string, tagName: string): string | null {
  const regex = new RegExp(`<${tagName}\\b[^>]*>([\\s\\S]*?)<\\/${tagName}>`, 'i');
  const m = regex.exec(xml);
  return m !== null ? m[1] : null;
}

function extractXmlAttr(attrs: string, attrName: string): string | null {
  const regex = new RegExp(`\\b${attrName}\\s*=\\s*["']([^"']+)["']`, 'i');
  const m = regex.exec(attrs);
  return m !== null ? m[1] : null;
}

function extractImageHref(xmlFragment: string): string | null {
  const m = /(?:[a-zA-Z0-9_-]+:)?href\s*=\s*["']([^"']+)["']/i.exec(xmlFragment);
  return m !== null ? m[1].trim() : null;
}

function sniffImageMagic(bytes: Uint8Array): ImageTypeInfo | null {
  if (bytes.length < 12) {
    return null;
  }
  if (bytes[0] === 0xFF && bytes[1] === 0xD8 && bytes[2] === 0xFF) {
    return { ext: 'jpg', mime: 'image/jpeg' };
  }
  if (bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4E && bytes[3] === 0x47) {
    return { ext: 'png', mime: 'image/png' };
  }
  if (bytes[0] === 0x47 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x38) {
    return { ext: 'gif', mime: 'image/gif' };
  }
  if (
    bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46 &&
    bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50
  ) {
    return { ext: 'webp', mime: 'image/webp' };
  }
  if (bytes[0] === 0x42 && bytes[1] === 0x4D) {
    return { ext: 'bmp', mime: 'image/bmp' };
  }
  return null;
}

function resolveImageType(contentType: string, bytes: Uint8Array): ImageTypeInfo {
  const sniffed = sniffImageMagic(bytes);
  if (sniffed !== null) {
    return sniffed;
  }
  if (contentType.indexOf('png') >= 0) return { ext: 'png', mime: 'image/png' };
  if (contentType.indexOf('gif') >= 0) return { ext: 'gif', mime: 'image/gif' };
  if (contentType.indexOf('webp') >= 0) return { ext: 'webp', mime: 'image/webp' };
  return { ext: 'jpg', mime: 'image/jpeg' };
}

export function decodeBase64ToBytes(raw: string): Uint8Array {
  const out: number[] = [];
  let acc = 0;
  let bits = 0;
  for (let i = 0; i < raw.length; i++) {
    const code = raw.charCodeAt(i);
    let v = -1;
    if (code >= 65 && code <= 90) v = code - 65;
    else if (code >= 97 && code <= 122) v = code - 97 + 26;
    else if (code >= 48 && code <= 57) v = code - 48 + 52;
    else if (code === 43) v = 62;
    else if (code === 47) v = 63;
    else if (code === 61) break;
    if (v < 0) continue;
    acc = (acc << 6) | v;
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      out.push((acc >> bits) & 0xFF);
    }
  }
  return new Uint8Array(out);
}

function pad4(n: number): string {
  return String(n).padStart(4, '0');
}

function wrapChapterXhtml(title: string, bodyHtml: string): string {
  return `<?xml version="1.0" encoding="UTF-8"?>\n<html xmlns="http://www.w3.org/1999/xhtml">\n<head><meta charset="utf-8"/><title>${escapeXml(title)}</title></head>\n<body>\n${bodyHtml}\n</body>\n</html>`;
}

function extractTopLevelSections(bodyXml: string): string[] {
  const result: string[] = [];
  const tokenRegex = /<(\/?)section\b[^>]*>/gi;
  let depth = 0;
  let startIdx = -1;
  let match: RegExpExecArray | null = tokenRegex.exec(bodyXml);
  while (match !== null) {
    const isClosing = match[1] === '/';
    if (!isClosing) {
      if (depth === 0) {
        startIdx = match.index;
      }
      depth += 1;
    } else {
      depth -= 1;
      if (depth === 0 && startIdx >= 0) {
        result.push(bodyXml.slice(startIdx, match.index + match[0].length));
        startIdx = -1;
      } else if (depth < 0) {
        depth = 0;
      }
    }
    match = tokenRegex.exec(bodyXml);
  }
  return result;
}

function safeDecodeFb2Uri(raw: string): string {
  if (raw.indexOf('%') < 0) {
    return raw;
  }
  try {
    return decodeURIComponent(raw);
  } catch {
    return raw;
  }
}

function resolveFb2ImageFile(rawHref: string, imageIdToFile: Map<string, string>): string | undefined {
  const clean = rawHref.trim().replace(/^#/, '');
  if (clean.length === 0) {
    return undefined;
  }
  const direct = imageIdToFile.get(clean);
  if (direct !== undefined) {
    return direct;
  }
  const lowerHit = imageIdToFile.get(clean.toLowerCase());
  if (lowerHit !== undefined) {
    return lowerHit;
  }
  const decoded = safeDecodeFb2Uri(clean);
  const decodedHit = imageIdToFile.get(decoded);
  if (decodedHit !== undefined) {
    return decodedHit;
  }
  return imageIdToFile.get(decoded.toLowerCase());
}

function extractNestedFb2Sections(containerXml: string, parentPrefix: string = ''): NestedFb2Section[] {
  const topLevel = extractTopLevelSections(containerXml);
  if (topLevel.length === 0) {
    return [];
  }
  const result: NestedFb2Section[] = [];
  for (let i = 0; i < topLevel.length; i++) {
    const secXml = topLevel[i];
    const inner = secXml.replace(/^<section\b[^>]*>/i, '').replace(/<\/section>\s*$/i, '');
    const children = extractTopLevelSections(inner);
    if (children.length < 2) {
      const ownTitle = stripXmlTags(extractFirstTagBody(inner, 'title') ?? '').replace(/\s+/g, ' ').trim();
      let fullTitle = parentPrefix;
      if (parentPrefix.length > 0 && ownTitle.length > 0) {
        fullTitle = `${parentPrefix} · ${ownTitle}`;
      } else if (ownTitle.length > 0) {
        fullTitle = ownTitle;
      }
      result.push({ title: fullTitle, xml: secXml });
    } else {
      const firstChildIdx = inner.indexOf(children[0]);
      const prefixXml = firstChildIdx > 0 ? inner.slice(0, firstChildIdx) : '';
      const containerTitle = stripXmlTags(extractFirstTagBody(prefixXml, 'title') ?? '').replace(/\s+/g, ' ').trim();
      let nextPrefix = parentPrefix;
      if (parentPrefix.length > 0 && containerTitle.length > 0) {
        nextPrefix = `${parentPrefix} · ${containerTitle}`;
      } else if (containerTitle.length > 0) {
        nextPrefix = containerTitle;
      }
      const prefixWithoutTitle = prefixXml.replace(/<title\b[^>]*>[\s\S]*?<\/title>/gi, '');
      if (stripXmlTags(prefixWithoutTitle).trim().length > 0 || prefixWithoutTitle.toLowerCase().indexOf('<image') >= 0) {
        result.push({ title: nextPrefix, xml: prefixXml });
      }
      const nested = extractNestedFb2Sections(inner, nextPrefix);
      for (let j = 0; j < nested.length; j++) {
        result.push(nested[j]);
      }
    }
  }
  return result;
}

function convertFb2FragmentToHtml(xml: string, imageIdToFile: Map<string, string>): string {
  let out = xml.replace(/<image\b([^>]*?)(?:\/>|>\s*<\/image>)/gi, (_full: string, attrs: string): string => {
    const href = extractImageHref(`<image ${attrs}/>`);
    const fileName = href !== null ? resolveFb2ImageFile(href, imageIdToFile) : undefined;
    return fileName !== undefined ? `<img src="../Images/${fileName}" alt=""/>` : '';
  });
  let titleCount = 0;
  out = out.replace(/<title\b[^>]*>([\s\S]*?)<\/title>/gi, (_full: string, inner: string): string => {
    const text = stripXmlTags(inner).replace(/\s+/g, ' ').trim();
    if (text.length === 0) {
      return '';
    }
    titleCount += 1;
    const tag = titleCount === 1 ? 'h1' : 'h2';
    return `<${tag}>${escapeXml(text)}</${tag}>`;
  });
  out = out.replace(/<subtitle\b[^>]*>([\s\S]*?)<\/subtitle>/gi, (_full: string, inner: string): string => {
    const text = stripXmlTags(inner).replace(/\s+/g, ' ').trim();
    return text.length > 0 ? `<h3>${escapeXml(text)}</h3>` : '';
  });
  out = out
    .replace(/(?:<empty-line\s*\/?>\s*)+/gi, '<hr class="omni-scene-break"/>')
    .replace(/<text-author\b[^>]*>([\s\S]*?)<\/text-author>/gi, (_full: string, inner: string): string => {
      const text = stripXmlTags(inner).replace(/\s+/g, ' ').trim();
      return text.length > 0 ? `<p class="signature" align="right">${escapeXml(text)}</p>` : '';
    })
    .replace(/<date\b[^>]*>([\s\S]*?)<\/date>/gi, (_full: string, inner: string): string => {
      const text = stripXmlTags(inner).replace(/\s+/g, ' ').trim();
      return text.length > 0 ? `<p class="signature" align="right">${escapeXml(text)}</p>` : '';
    })
    .replace(/<v\b[^>]*>/gi, '<p class="verse">')
    .replace(/<\/v>/gi, '</p>')
    .replace(/<(poem|stanza)\b[^>]*>/gi, '<div class="poem">')
    .replace(/<\/(poem|stanza)>/gi, '</div>')
    .replace(/<(epigraph|cite|annotation)\b[^>]*>/gi, '<blockquote>')
    .replace(/<\/(epigraph|cite|annotation)>/gi, '</blockquote>')
    .replace(/<emphasis\b[^>]*>/gi, '<em>')
    .replace(/<\/emphasis>/gi, '</em>')
    .replace(/<\/?section\b[^>]*>/gi, '')
    .replace(/<\/?body\b[^>]*>/gi, '');
  return sanitizeHtmlToXhtmlFragment(out);
}

export function parseFb2Xml(xmlText: string, fallbackTitle: string = '未命名 FB2'): UnpackedEbookArchive {
  const normalized = xmlText.replace(/\r\n/g, '\n').replace(/\r/g, '\n');
  const titleInfo = extractFirstTagBody(normalized, 'title-info') ?? '';
  const parsedTitle = stripXmlTags(extractFirstTagBody(titleInfo, 'book-title') ?? '').trim();
  const title = parsedTitle.length > 0 ? parsedTitle : (fallbackTitle.trim().length > 0 ? fallbackTitle.trim() : '未命名 FB2');

  const authorBlock = extractFirstTagBody(titleInfo, 'author') ?? '';
  const authorParts: string[] = [];
  const tags: string[] = ['first-name', 'middle-name', 'last-name'];
  for (let i = 0; i < tags.length; i++) {
    const part = stripXmlTags(extractFirstTagBody(authorBlock, tags[i]) ?? '').trim();
    if (part.length > 0) {
      authorParts.push(part);
    }
  }
  const nickname = stripXmlTags(extractFirstTagBody(authorBlock, 'nickname') ?? '').trim();
  const author = authorParts.length > 0 ? authorParts.join(' ') : (nickname.length > 0 ? nickname : '本地 FB2');

  const images: UnpackedEbookImage[] = [];
  const imageIdToFile: Map<string, string> = new Map<string, string>();
  const binaryRegex = /<binary\b([^>]*)>([\s\S]*?)<\/binary>/gi;
  let imgSeq = 0;
  let bMatch: RegExpExecArray | null = binaryRegex.exec(normalized);
  while (bMatch !== null) {
    const attrs = bMatch[1];
    const id = (extractXmlAttr(attrs, 'id') ?? '').trim();
    if (id.length > 0) {
      const contentType = (extractXmlAttr(attrs, 'content-type') ?? '').trim().toLowerCase();
      const decoded = decodeBase64ToBytes(bMatch[2]);
      if (decoded.length > 0) {
        imgSeq += 1;
        const info = resolveImageType(contentType, decoded);
        const fileName = `img_${pad4(imgSeq)}.${info.ext}`;
        images.push({ fileName, mediaType: info.mime, bytes: decoded });
        imageIdToFile.set(id, fileName);
        imageIdToFile.set(`#${id}`, fileName);
        imageIdToFile.set(id.toLowerCase(), fileName);
        const decodedId = safeDecodeFb2Uri(id);
        if (decodedId !== id) {
          imageIdToFile.set(decodedId, fileName);
          imageIdToFile.set(decodedId.toLowerCase(), fileName);
        }
      }
    }
    bMatch = binaryRegex.exec(normalized);
  }

  const coverBlock = extractFirstTagBody(titleInfo, 'coverpage') ?? '';
  const coverHref = extractImageHref(coverBlock);
  const coverResolved = coverHref !== null ? resolveFb2ImageFile(coverHref, imageIdToFile) : undefined;
  const coverImageFileName: string | null =
    (coverResolved !== undefined ? coverResolved : null) ??
    (images.length > 0 ? images[0].fileName : null);

  const bodyBlock = extractFirstTagBody(normalized, 'body');
  if (bodyBlock === null) {
    throw new Error('FB2 文件缺少 <body> 正文内容');
  }
  const sections = extractNestedFb2Sections(bodyBlock);
  const chapters: UnpackedEbookChapter[] = [];
  if (sections.length === 0) {
    const htmlBody = convertFb2FragmentToHtml(bodyBlock, imageIdToFile);
    chapters.push({
      fileName: 'ch_0001.xhtml',
      title,
      xhtml: wrapChapterXhtml(title, htmlBody.length > 0 ? htmlBody : '<p>（空章节）</p>'),
    });
  } else {
    for (let i = 0; i < sections.length; i++) {
      const sec = sections[i];
      const chTitle = sec.title.length > 0 ? sec.title : `第 ${i + 1} 章`;
      const htmlBody = convertFb2FragmentToHtml(sec.xml, imageIdToFile);
      chapters.push({
        fileName: `ch_${pad4(i + 1)}.xhtml`,
        title: chTitle,
        xhtml: wrapChapterXhtml(chTitle, htmlBody.length > 0 ? htmlBody : '<p>（空章节）</p>'),
      });
    }
  }

  return {
    title,
    author,
    coverImageFileName,
    chapters,
    images,
  };
}

function readBackwardVarInt(data: Uint8Array, endExclusive: number): number {
  let result = 0;
  let shift = 0;
  let pos = endExclusive - 1;
  let count = 0;
  while (pos >= 0 && count < 4) {
    const b = data[pos] & 0xFF;
    result = result | ((b & 0x7F) << shift);
    shift += 7;
    pos -= 1;
    count += 1;
    if ((b & 0x80) !== 0) {
      break;
    }
  }
  return Math.max(0, Math.min(endExclusive, result));
}

export function stripMobiTrailingData(record: Uint8Array, extraDataFlags: number): Uint8Array {
  if (extraDataFlags === 0 || record.length === 0) {
    return record;
  }
  let end = record.length;
  let flags = extraDataFlags >> 1;
  while (flags > 0 && end > 0) {
    if ((flags & 1) !== 0) {
      const trailLen = readBackwardVarInt(record, end);
      end = Math.max(0, end - trailLen);
    }
    flags = flags >> 1;
  }
  if ((extraDataFlags & 1) !== 0 && end > 0) {
    const multibyteCount = (record[end - 1] & 0x03) + 1;
    end = Math.max(0, end - multibyteCount);
  }
  return end === record.length ? record : record.subarray(0, end);
}

export function decompressPalmDoc(input: Uint8Array): Uint8Array {
  const out: number[] = [];
  let i = 0;
  while (i < input.length) {
    const c = input[i] & 0xFF;
    i += 1;
    if (c === 0) {
      out.push(0);
    } else if (c >= 1 && c <= 8) {
      const count = Math.min(c, input.length - i);
      for (let k = 0; k < count; k++) {
        out.push(input[i + k] & 0xFF);
      }
      i += count;
    } else if (c >= 9 && c <= 0x7F) {
      out.push(c);
    } else if (c >= 0x80 && c <= 0xBF) {
      if (i >= input.length) {
        break;
      }
      const next = input[i] & 0xFF;
      i += 1;
      const pair = ((c << 8) | next) & 0x3FFF;
      const distance = pair >> 3;
      const length = (pair & 0x07) + 3;
      if (distance > 0 && out.length >= distance) {
        for (let k = 0; k < length; k++) {
          const srcIdx = out.length - distance;
          out.push(srcIdx >= 0 && srcIdx < out.length ? out[srcIdx] : 0x20);
        }
      }
    } else {
      out.push(0x20);
      out.push(c ^ 0x80);
    }
  }
  return new Uint8Array(out);
}

function parseMobiHeaderRecord(rec0: Uint8Array, fallbackTitle: string): ParsedMobiHeader {
  const compression = readU16BE(rec0, 0);
  const textRecordCount = readU16BE(rec0, 8);
  const encryptionType = readU16BE(rec0, 12);
  const hasMobiMagic = rec0.length >= 24 && decodeAscii(rec0, 16, 4) === 'MOBI';
  if (!hasMobiMagic) {
    return {
      compression,
      textRecordCount,
      encryptionType,
      textEncoding: 65001,
      title: fallbackTitle,
      author: '',
      firstImageIndex: null,
      coverOffset: null,
      kf8BoundaryIndex: null,
      extraDataFlags: 0,
      fdstIndex: null,
    };
  }
  const headerLength = readU32BE(rec0, 20);
  const textEncoding = rec0.length >= 32 ? readU32BE(rec0, 28) : 65001;
  const encName = textEncoding === 65001 ? 'utf-8' : 'windows-1252';

  let title = fallbackTitle;
  if (rec0.length >= 92) {
    const fullNameOff = readU32BE(rec0, 84);
    const fullNameLen = readU32BE(rec0, 88);
    if (fullNameOff > 0 && fullNameLen > 0 && fullNameOff + fullNameLen <= rec0.length) {
      const parsed = decodeTextBytes(rec0.subarray(fullNameOff, fullNameOff + fullNameLen), encName)
        .replace(/\0/g, '')
        .trim();
      if (parsed.length > 0) {
        title = parsed;
      }
    }
  }

  let firstImageIndex: number | null = null;
  if (rec0.length >= 112) {
    const idx = readU32BE(rec0, 108);
    if (idx > 0 && idx < 0xFFFFFF) {
      firstImageIndex = idx;
    }
  }

  let fdstIndex: number | null = null;
  if (headerLength >= 196 && rec0.length >= 196) {
    const idx = readU32BE(rec0, 192);
    if (idx > 0 && idx < 0xFFFFFF) {
      fdstIndex = idx;
    }
  }

  const extraDataFlags = (headerLength >= 228 && rec0.length >= 244) ? readU16BE(rec0, 242) : 0;

  let author = '';
  let coverOffset: number | null = null;
  let kf8BoundaryIndex: number | null = null;

  const exthFlags = rec0.length >= 132 ? readU32BE(rec0, 128) : 0;
  const exthOffset = 16 + headerLength;
  if ((exthFlags & 0x40) !== 0 && exthOffset + 12 <= rec0.length && decodeAscii(rec0, exthOffset, 4) === 'EXTH') {
    const exthCount = Math.min(512, Math.max(0, readU32BE(rec0, exthOffset + 8)));
    let cursor = exthOffset + 12;
    for (let i = 0; i < exthCount; i++) {
      if (cursor + 8 > rec0.length) break;
      const recType = readU32BE(rec0, cursor);
      const recLen = readU32BE(rec0, cursor + 4);
      if (recLen < 8 || cursor + recLen > rec0.length) break;
      const dataStart = cursor + 8;
      const dataLen = recLen - 8;
      if (recType === 100) {
        const a = decodeTextBytes(rec0.subarray(dataStart, dataStart + dataLen), encName).replace(/\0/g, '').trim();
        if (a.length > 0) author = author.length === 0 ? a : `${author}、${a}`;
      } else if (recType === 503) {
        const t = decodeTextBytes(rec0.subarray(dataStart, dataStart + dataLen), encName).replace(/\0/g, '').trim();
        if (t.length > 0) title = t;
      } else if (recType === 201 && dataLen >= 4) {
        const off = readU32BE(rec0, dataStart);
        if (off >= 0 && off < 0xFFFFFF) coverOffset = off;
      } else if (recType === 121 && dataLen >= 4) {
        const idx = readU32BE(rec0, dataStart);
        if (idx > 0 && idx < 0xFFFFFF) kf8BoundaryIndex = idx;
      }
      cursor += recLen;
    }
  }

  return {
    compression,
    textRecordCount,
    encryptionType,
    textEncoding,
    title,
    author,
    firstImageIndex,
    coverOffset,
    kf8BoundaryIndex,
    extraDataFlags,
    fdstIndex,
  };
}

function resolveKf8PrimaryFlowEnd(
  totalBytes: number,
  activeBaseRecord: number,
  fdstIndex: number | null,
  numRecords: number,
  getRecord: (index: number) => Uint8Array,
): number {
  if (totalBytes <= 0 || fdstIndex === null) {
    return totalBytes;
  }
  const candidates: number[] = [activeBaseRecord + fdstIndex];
  if (activeBaseRecord > 0) {
    candidates.push(fdstIndex);
  }
  let fdstRec: Uint8Array | null = null;
  for (let i = 0; i < candidates.length; i++) {
    const idx = candidates[i];
    if (idx >= 1 && idx < numRecords) {
      const r = getRecord(idx);
      if (r.length >= 20 && decodeAscii(r, 0, 4) === 'FDST') {
        fdstRec = r;
        break;
      }
    }
  }
  if (fdstRec === null) {
    return totalBytes;
  }
  const flowCount = readU32BE(fdstRec, 8);
  if (flowCount < 2 || fdstRec.length < 20) {
    return totalBytes;
  }
  const flow0Start = readU32BE(fdstRec, 12);
  const flow0End = readU32BE(fdstRec, 16);
  if (flow0Start === 0 && flow0End >= 64 && flow0End <= totalBytes) {
    return flow0End;
  }
  return totalBytes;
}

function resolveMobiEmbedFile(rawToken: string, recIndexToFile: Map<number, string>): string | undefined {
  const trimmed = rawToken.trim();
  if (trimmed.length === 0) {
    return undefined;
  }
  const base32 = Number.parseInt(trimmed, 32);
  if (!Number.isNaN(base32)) {
    const hit = recIndexToFile.get(base32) ?? recIndexToFile.get(base32 + 1);
    if (hit !== undefined) {
      return hit;
    }
  }
  const base10 = Number.parseInt(trimmed, 10);
  if (!Number.isNaN(base10)) {
    return recIndexToFile.get(base10) ?? recIndexToFile.get(base10 + 1);
  }
  return undefined;
}

function rewriteMobiHtmlImages(rawHtml: string, recIndexToFile: Map<number, string>): string {
  // Always strip document wrappers instead of slicing only <body>...</body> so KF8 FRAG
  // chapters and images emitted after </html> are never dropped.
  const bodyContent = rawHtml
    .replace(/<\?xml[\s\S]*?\?>/gi, '')
    .replace(/<!DOCTYPE[\s\S]*?>/gi, '')
    .replace(/<head\b[^>]*>[\s\S]*?<\/head>/gi, '')
    .replace(/<\/?(?:html|body)\b[^>]*>/gi, '');
  const noScripts = bodyContent
    .replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, '')
    .replace(/<style\b[^>]*>[\s\S]*?<\/style>/gi, '')
    .replace(/<idx:[^>]*>[\s\S]*?<\/idx:[^>]*>/gi, '')
    .replace(/<mbp:nu\b[^>]*>[\s\S]*?<\/mbp:nu>/gi, '');
  if (recIndexToFile.size === 0) {
    return noScripts;
  }
  const afterRecIndex = noScripts.replace(
    /<img\b[^>]*?(?:media)?recindex\s*=\s*["']?(\d+)["']?[^>]*?\/?>/gi,
    (_full: string, idxStr: string): string => {
      const idx = Number.parseInt(idxStr, 10);
      const fileName = Number.isNaN(idx) ? undefined : recIndexToFile.get(idx);
      return fileName !== undefined ? `<img src="../Images/${fileName}" alt=""/>` : '';
    },
  );
  const afterEmbedImg = afterRecIndex.replace(
    /<img\b[^>]*?src\s*=\s*["']kindle:embed:([0-9A-Za-z]+)(?:\?[^"']*)?["'][^>]*?\/?>/gi,
    (_full: string, idxStr: string): string => {
      const fileName = resolveMobiEmbedFile(idxStr, recIndexToFile);
      return fileName !== undefined ? `<img src="../Images/${fileName}" alt=""/>` : '';
    },
  );
  return afterEmbedImg.replace(
    /<image\b[^>]*?(?:xlink:)?href\s*=\s*["']kindle:embed:([0-9A-Za-z]+)(?:\?[^"']*)?["'][^>]*?(?:\/>|>\s*<\/image>)/gi,
    (_full: string, idxStr: string): string => {
      const fileName = resolveMobiEmbedFile(idxStr, recIndexToFile);
      return fileName !== undefined ? `<img src="../Images/${fileName}" alt=""/>` : '';
    },
  );
}

export function sanitizeHtmlToXhtmlFragment(fragment: string): string {
  const cleaned = fragment
    .replace(/<\/?(?:mbp|idx):[^>]+>/gi, '')
    .replace(/<\/?font\b[^>]*>/gi, '')
    .replace(/\s+(?:filepos|aid|bgcolor|color)\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, '')
    .replace(/\s+(?:width|height)\s*=\s*["']?0(?:px|pt|em|%)?["']?/gi, '')
    .replace(/<br\b[^>]*\/?>/gi, '<br/>')
    .replace(/<hr\b([^>]*?)\/?>/gi, (_full: string, rawAttrs: string): string => {
      const attrs = rawAttrs.trim().replace(/\/+$/, '').trim();
      return attrs.length === 0 ? '<hr/>' : `<hr ${attrs}/>`;
    })
    .replace(/<img\b([^>]*?)>/gi, (full: string, rawAttrs: string): string => {
      const trimmedAttrs = rawAttrs.trim();
      if (trimmedAttrs.endsWith('/')) {
        return full;
      }
      return `<img ${trimmedAttrs}/>`;
    })
    .replace(/&nbsp;/gi, '&#160;')
    .replace(/&(?!(?:#\d+|#x[0-9a-fA-F]+|[a-zA-Z][a-zA-Z0-9]*);)/g, '&amp;')
    .replace(/<p\b[^>]*>(?:\s|&#160;|<br\/>)*<\/p>/gi, '')
    .replace(/<div\b[^>]*>(?:\s|&#160;|<br\/>)*<\/div>/gi, '')
    .trim();
  return cleaned.length > 0 ? cleaned : '<p>&#160;</p>';
}

interface ChapterSplitChunk {
  html: string;
  inheritedTitle: string | null;
}

function findSafeHtmlSplitIndex(segment: string, start: number, tentativeEnd: number): number {
  const minSplit = start + Math.floor(MAX_CHAPTER_CHARS / 3);
  const lowerSeg = segment.toLowerCase();
  const closeTags: string[] = ['</p>', '</div>', '</blockquote>', '</h1>', '</h2>', '</h3>', '</section>', '</ul>', '</ol>'];
  let bestSplit = -1;
  for (let i = 0; i < closeTags.length; i++) {
    const tag = closeTags[i];
    const idx = lowerSeg.lastIndexOf(tag, tentativeEnd);
    if (idx > minSplit) {
      const candidate = idx + tag.length;
      if (candidate <= tentativeEnd && candidate > bestSplit) {
        bestSplit = candidate;
      }
    }
  }
  return bestSplit > minSplit ? bestSplit : tentativeEnd;
}

function splitHtmlIntoChapters(html: string, fallbackTitle: string): UnpackedEbookChapter[] {
  const splitParts = html.split(/<mbp:pagebreak\s*\/?>/i);
  let rawSegments: string[] = [];
  for (let i = 0; i < splitParts.length; i++) {
    const trimmed = splitParts[i].trim();
    if (stripXmlTags(trimmed).trim().length > 0 || trimmed.toLowerCase().indexOf('<img') >= 0) {
      rawSegments.push(trimmed);
    }
  }
  if (rawSegments.length <= 1) {
    const h1Starts: number[] = [];
    const h1Regex = /<h1\b/gi;
    let hm: RegExpExecArray | null = h1Regex.exec(html);
    while (hm !== null) {
      h1Starts.push(hm.index);
      hm = h1Regex.exec(html);
    }
    const h2Starts: number[] = [];
    const h2Regex = /<h2\b/gi;
    let h2m: RegExpExecArray | null = h2Regex.exec(html);
    while (h2m !== null) {
      h2Starts.push(h2m.index);
      h2m = h2Regex.exec(html);
    }
    let headingStarts: number[] = [];
    if (h2Starts.length >= 3 && h2Starts.length > h1Starts.length) {
      const h12Regex = /<h[12]\b/gi;
      let m12: RegExpExecArray | null = h12Regex.exec(html);
      while (m12 !== null) {
        headingStarts.push(m12.index);
        m12 = h12Regex.exec(html);
      }
    } else if (h1Starts.length >= 2) {
      headingStarts = h1Starts;
    } else if (h2Starts.length >= 2) {
      headingStarts = h2Starts;
    }
    if (headingStarts.length >= 2) {
      const parts: string[] = [];
      for (let i = 0; i < headingStarts.length; i++) {
        const start = headingStarts[i];
        const end = i + 1 < headingStarts.length ? headingStarts[i + 1] : html.length;
        const slice = html.slice(start, end).trim();
        if (stripXmlTags(slice).trim().length > 0 || slice.toLowerCase().indexOf('<img') >= 0) {
          parts.push(slice);
        }
      }
      if (parts.length >= 2) {
        const prefix = html.slice(0, headingStarts[0]).trim();
        if (stripXmlTags(prefix).trim().length > 0 || prefix.toLowerCase().indexOf('<img') >= 0) {
          rawSegments = [prefix].concat(parts);
        } else {
          rawSegments = parts;
        }
      }
    }
  }
  const sourceList = rawSegments.length > 0 ? rawSegments : [html];
  const expanded: ChapterSplitChunk[] = [];
  for (let i = 0; i < sourceList.length; i++) {
    const seg = sourceList[i];
    const segHMatch = /<h[1-3]\b[^>]*>([\s\S]*?)<\/h[1-3]>/i.exec(seg);
    const rawSegTitle = segHMatch !== null ? stripXmlTags(segHMatch[1]).replace(/\s+/g, ' ').trim().slice(0, 64) : '';
    const segHeading: string | null = rawSegTitle.length > 0 ? rawSegTitle : null;
    if (seg.length <= MAX_CHAPTER_CHARS) {
      expanded.push({ html: seg, inheritedTitle: segHeading });
    } else {
      let start = 0;
      let partIndex = 0;
      while (start < seg.length) {
        const tentativeEnd = Math.min(seg.length, start + MAX_CHAPTER_CHARS);
        const splitAt = tentativeEnd < seg.length ? findSafeHtmlSplitIndex(seg, start, tentativeEnd) : tentativeEnd;
        let partTitle: string | null = null;
        if (partIndex === 0) {
          partTitle = segHeading;
        } else if (segHeading !== null) {
          partTitle = `${segHeading}（续 ${partIndex + 1}）`;
        }
        expanded.push({ html: seg.slice(start, splitAt), inheritedTitle: partTitle });
        start = splitAt;
        partIndex += 1;
      }
    }
  }

  if (expanded.length === 0) {
    return [{
      fileName: 'ch_0001.xhtml',
      title: fallbackTitle,
      xhtml: wrapChapterXhtml(fallbackTitle, '<p>（空内容）</p>'),
    }];
  }

  const chapters: UnpackedEbookChapter[] = [];
  for (let i = 0; i < expanded.length; i++) {
    const item = expanded[i];
    const chunk = item.html;
    const hMatch = /<h[1-3]\b[^>]*>([\s\S]*?)<\/h[1-3]>/i.exec(chunk);
    const headingText = hMatch !== null ? stripXmlTags(hMatch[1]).replace(/\s+/g, ' ').trim() : '';
    let chTitle = `第 ${i + 1} 章`;
    if (headingText.length > 0) {
      chTitle = headingText.slice(0, 64);
    } else if (item.inheritedTitle !== null && item.inheritedTitle.length > 0) {
      chTitle = item.inheritedTitle;
    } else if (expanded.length === 1) {
      chTitle = fallbackTitle;
    }
    chapters.push({
      fileName: `ch_${pad4(i + 1)}.xhtml`,
      title: chTitle,
      xhtml: wrapChapterXhtml(chTitle, sanitizeHtmlToXhtmlFragment(chunk)),
    });
  }
  return chapters;
}

export function parseMobiBytes(rawBytes: Uint8Array, fallbackTitle: string = '未命名 MOBI'): UnpackedEbookArchive {
  if (rawBytes.length < 78) {
    throw new Error('MOBI/AZW3 文件头不完整');
  }
  const numRecords = readU16BE(rawBytes, 76);
  if (numRecords <= 1 || 78 + numRecords * 8 > rawBytes.length) {
    throw new Error('MOBI/AZW3 记录表损坏');
  }
  const offsets: number[] = [];
  for (let i = 0; i < numRecords; i++) {
    const off = readU32BE(rawBytes, 78 + i * 8);
    if (off < 0 || off > rawBytes.length) {
      throw new Error('MOBI/AZW3 记录偏移越界');
    }
    offsets.push(off);
  }

  const getRecord = (index: number): Uint8Array => {
    if (index < 0 || index >= numRecords) return new Uint8Array(0);
    const start = offsets[index];
    const end = index + 1 < numRecords ? offsets[index + 1] : rawBytes.length;
    return end > start ? rawBytes.subarray(start, end) : new Uint8Array(0);
  };

  const primaryHeaderRec = getRecord(0);
  if (primaryHeaderRec.length < 16) {
    throw new Error('MOBI/AZW3 PalmDOC 头部损坏');
  }
  const primaryMeta = parseMobiHeaderRecord(primaryHeaderRec, fallbackTitle);
  if (primaryMeta.encryptionType !== 0) {
    throw new Error('此书籍受 DRM 保护，暂无法打开');
  }

  let activeBaseRecord = 0;
  let activeMeta = primaryMeta;
  const kf8Idx = primaryMeta.kf8BoundaryIndex;
  if (kf8Idx !== null && kf8Idx > 0 && kf8Idx + 1 < numRecords) {
    const boundaryRec = getRecord(kf8Idx);
    if (boundaryRec.length >= 8 && decodeAscii(boundaryRec, 0, 8) === 'BOUNDARY') {
      const kf8HeaderRec = getRecord(kf8Idx + 1);
      if (kf8HeaderRec.length >= 16) {
        const kf8Meta = parseMobiHeaderRecord(kf8HeaderRec, primaryMeta.title);
        if (kf8Meta.encryptionType === 0 && kf8Meta.compression !== COMPRESSION_HUFFCDIC) {
          activeBaseRecord = kf8Idx + 1;
          activeMeta = kf8Meta;
        }
      }
    }
  }

  if (activeMeta.encryptionType !== 0) {
    throw new Error('此书籍受 DRM 保护，暂无法打开');
  }
  if (activeMeta.compression === COMPRESSION_HUFFCDIC) {
    throw new Error('暂不支持 HUFF/CDIC 压缩格式的 MOBI 书籍');
  }
  if (activeMeta.compression !== COMPRESSION_NONE && activeMeta.compression !== COMPRESSION_PALMDOC) {
    throw new Error(`不支持的 MOBI 压缩类型 (${activeMeta.compression})`);
  }

  const chunks: Uint8Array[] = [];
  let totalDecodedBytes = 0;
  const firstTextRec = activeBaseRecord + 1;
  const lastTextRec = Math.min(numRecords - 1, activeBaseRecord + activeMeta.textRecordCount);
  for (let recIdx = firstTextRec; recIdx <= lastTextRec; recIdx++) {
    const rec = getRecord(recIdx);
    if (rec.length === 0) continue;
    const trimmed = stripMobiTrailingData(rec, activeMeta.extraDataFlags);
    const decoded = activeMeta.compression === COMPRESSION_PALMDOC ? decompressPalmDoc(trimmed) : trimmed;
    chunks.push(decoded);
    totalDecodedBytes += decoded.length;
  }

  const merged = new Uint8Array(totalDecodedBytes);
  let writeOff = 0;
  for (let i = 0; i < chunks.length; i++) {
    merged.set(chunks[i], writeOff);
    writeOff += chunks[i].length;
  }

  const encName = activeMeta.textEncoding === 65001 ? 'utf-8' : 'windows-1252';
  const htmlByteEnd = resolveKf8PrimaryFlowEnd(
    merged.length,
    activeBaseRecord,
    activeMeta.fdstIndex,
    numRecords,
    getRecord,
  );
  const rawHtml = decodeTextBytes(htmlByteEnd < merged.length ? merged.subarray(0, htmlByteEnd) : merged, encName);

  const images: UnpackedEbookImage[] = [];
  const recIndexToFile: Map<number, string> = new Map<number, string>();
  let coverImageFileName: string | null = null;
  const firstImgIdx = activeMeta.firstImageIndex ?? primaryMeta.firstImageIndex;
  const coverOff = activeMeta.coverOffset ?? primaryMeta.coverOffset;
  if (firstImgIdx !== null && firstImgIdx >= 1 && firstImgIdx < numRecords) {
    let imgOrdinal = 0;
    for (let recIdx = firstImgIdx; recIdx < numRecords; recIdx++) {
      const rec = getRecord(recIdx);
      const sniffed = sniffImageMagic(rec);
      if (sniffed === null) continue;
      imgOrdinal += 1;
      const fileName = `img_${pad4(imgOrdinal)}.${sniffed.ext}`;
      images.push({ fileName, mediaType: sniffed.mime, bytes: rec });
      recIndexToFile.set((recIdx - firstImgIdx) + 1, fileName);
      if (coverOff !== null && recIdx === firstImgIdx + coverOff) {
        coverImageFileName = fileName;
      }
    }
    if (coverImageFileName === null && images.length > 0) {
      coverImageFileName = images[0].fileName;
    }
  }

  const cleanedHtml = rewriteMobiHtmlImages(rawHtml, recIndexToFile);
  const title = primaryMeta.title.trim().length > 0
    ? primaryMeta.title.trim()
    : (fallbackTitle.trim().length > 0 ? fallbackTitle.trim() : '未命名 MOBI');
  const author = primaryMeta.author.trim().length > 0 ? primaryMeta.author.trim() : '本地 MOBI';
  const chapters = splitHtmlIntoChapters(cleanedHtml, title);

  return {
    title,
    author,
    coverImageFileName,
    chapters,
    images,
  };
}

export function buildStandardEpubContainerXml(): string {
  return '<?xml version="1.0" encoding="UTF-8"?>\n' +
    '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">\n' +
    '  <rootfiles>\n' +
    '    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>\n' +
    '  </rootfiles>\n' +
    '</container>\n';
}

export function buildStandardEpubContentOpf(archive: UnpackedEbookArchive): string {
  const lines: string[] = [];
  lines.push('<?xml version="1.0" encoding="UTF-8"?>');
  lines.push('<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="bookid">');
  lines.push('  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">');
  lines.push(`    <dc:title>${escapeXml(archive.title)}</dc:title>`);
  lines.push(`    <dc:creator>${escapeXml(archive.author)}</dc:creator>`);
  if (archive.coverImageFileName !== null) {
    lines.push('    <meta name="cover" content="cover-image"/>');
  }
  lines.push('  </metadata>');
  lines.push('  <manifest>');
  lines.push('    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>');
  for (let i = 0; i < archive.chapters.length; i++) {
    lines.push(`    <item id="ch_${i + 1}" href="Text/${archive.chapters[i].fileName}" media-type="application/xhtml+xml"/>`);
  }
  for (let i = 0; i < archive.images.length; i++) {
    const img = archive.images[i];
    const id = img.fileName === archive.coverImageFileName ? 'cover-image' : `img_${i + 1}`;
    lines.push(`    <item id="${id}" href="Images/${img.fileName}" media-type="${img.mediaType}"/>`);
  }
  lines.push('  </manifest>');
  lines.push('  <spine toc="ncx">');
  for (let i = 0; i < archive.chapters.length; i++) {
    lines.push(`    <itemref idref="ch_${i + 1}"/>`);
  }
  lines.push('  </spine>');
  lines.push('</package>');
  return lines.join('\n');
}

export function buildStandardEpubTocNcx(archive: UnpackedEbookArchive): string {
  const lines: string[] = [];
  lines.push('<?xml version="1.0" encoding="UTF-8"?>');
  lines.push('<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">');
  lines.push(`  <docTitle><text>${escapeXml(archive.title)}</text></docTitle>`);
  lines.push('  <navMap>');
  for (let i = 0; i < archive.chapters.length; i++) {
    const ch = archive.chapters[i];
    lines.push(`    <navPoint id="np_${i + 1}" playOrder="${i + 1}">`);
    lines.push(`      <navLabel><text>${escapeXml(ch.title)}</text></navLabel>`);
    lines.push(`      <content src="Text/${ch.fileName}"/>`);
    lines.push('    </navPoint>');
  }
  lines.push('  </navMap>');
  lines.push('</ncx>');
  return lines.join('\n');
}
