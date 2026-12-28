export interface EpubManifestItem {
  id: string;
  href: string;
  mediaType: string;
  properties: string | null;
}

export interface EpubSpineItem {
  index: number;
  idref: string;
  href: string;
  mediaType: string;
}

export interface EpubTocItem {
  title: string;
  href: string;
  spineIndex: number;
  fragment: string | null;
}

export interface ResolvedEpubHref {
  path: string;
  fragment: string | null;
}

export interface EpubPackage {
  opfPath: string;
  title: string;
  author: string;
  coverHref: string | null;
  manifest: Map<string, EpubManifestItem>;
  spine: EpubSpineItem[];
  toc: EpubTocItem[];
}

const DEFAULT_VIRTUAL_ORIGIN: string = 'https://epub.omnireader.local';

export function safeDecodeEpubUri(raw: string): string {
  if (!raw.includes('%')) {
    return raw;
  }
  try {
    return decodeURIComponent(raw);
  } catch {
    // Per-segment fallback so a stray literal '%' in one segment does not break UTF-8 decoding in others
    const segments = raw.split('/');
    const decoded: string[] = [];
    for (let i = 0; i < segments.length; i++) {
      const seg = segments[i];
      if (!seg.includes('%')) {
        decoded.push(seg);
        continue;
      }
      try {
        decoded.push(decodeURIComponent(seg));
      } catch {
        decoded.push(seg);
      }
    }
    return decoded.join('/');
  }
}

export function normalizeEpubResourcePath(
  rawUrlOrPath: string,
  virtualOrigin: string = DEFAULT_VIRTUAL_ORIGIN
): string {
  let value = rawUrlOrPath.trim();
  if (value.startsWith(virtualOrigin)) {
    value = value.slice(virtualOrigin.length);
  }
  const hashIdx = value.indexOf('#');
  if (hashIdx >= 0) {
    value = value.slice(0, hashIdx);
  }
  const queryIdx = value.indexOf('?');
  if (queryIdx >= 0) {
    value = value.slice(0, queryIdx);
  }
  value = safeDecodeEpubUri(value).replace(/\\/g, '/');

  const rawParts = value.split('/');
  const parts: string[] = [];
  for (let i = 0; i < rawParts.length; i++) {
    const seg = rawParts[i];
    if (seg === '' || seg === '.') {
      continue;
    }
    if (seg === '..') {
      if (parts.length > 0) {
        parts.pop();
      }
    } else {
      parts.push(seg);
    }
  }
  return parts.join('/');
}

export function resolveEpubTocHref(baseFilePath: string, rawHref: string): ResolvedEpubHref {
  const trimmed = rawHref.trim();
  const hashIdx = trimmed.indexOf('#');
  const withoutHash = hashIdx >= 0 ? trimmed.slice(0, hashIdx) : trimmed;
  const rawFrag = hashIdx >= 0 ? trimmed.slice(hashIdx + 1) : '';
  const fragment: string | null = rawFrag.length > 0 ? safeDecodeEpubUri(rawFrag) : null;

  const queryIdx = withoutHash.indexOf('?');
  const pathPart = queryIdx >= 0 ? withoutHash.slice(0, queryIdx) : withoutHash;
  const decodedBase = safeDecodeEpubUri(baseFilePath).replace(/\\/g, '/');
  const cleanRel = safeDecodeEpubUri(pathPart).replace(/\\/g, '/');
  let combined: string;
  if (cleanRel.length === 0) {
    combined = decodedBase;
  } else {
    const slashIdx = decodedBase.lastIndexOf('/');
    const baseDir = slashIdx >= 0 ? decodedBase.slice(0, slashIdx) : '';
    combined = cleanRel.startsWith('/') || baseDir.length === 0 ? cleanRel : `${baseDir}/${cleanRel}`;
  }
  return {
    path: normalizeEpubResourcePath(combined),
    fragment: fragment,
  };
}

export function matchEpubSpineIndex(spineHrefs: string[], targetPath: string): number {
  const normalizedTarget = normalizeEpubResourcePath(targetPath);
  const normalizedSpines: string[] = [];
  for (let i = 0; i < spineHrefs.length; i++) {
    normalizedSpines.push(normalizeEpubResourcePath(spineHrefs[i]));
  }

  for (let i = 0; i < normalizedSpines.length; i++) {
    if (normalizedSpines[i] === normalizedTarget) {
      return i;
    }
  }
  const lowerTarget = normalizedTarget.toLowerCase();
  for (let i = 0; i < normalizedSpines.length; i++) {
    if (normalizedSpines[i].toLowerCase() === lowerTarget) {
      return i;
    }
  }
  const lastSlash = lowerTarget.lastIndexOf('/');
  const targetFile = lastSlash >= 0 ? lowerTarget.slice(lastSlash + 1) : lowerTarget;
  if (targetFile.length > 0) {
    let matchedIdx = -1;
    let count = 0;
    for (let i = 0; i < normalizedSpines.length; i++) {
      const s = normalizedSpines[i].toLowerCase();
      const sSlash = s.lastIndexOf('/');
      const sFile = sSlash >= 0 ? s.slice(sSlash + 1) : s;
      if (sFile === targetFile) {
        matchedIdx = i;
        count += 1;
      }
    }
    if (count === 1) {
      return matchedIdx;
    }
  }
  return -1;
}

export function parseContainerXml(containerXml: string): string {
  const match = /full-path\s*=\s*["']([^"']+)["']/i.exec(containerXml);
  if (match === null) {
    throw new Error('META-INF/container.xml missing rootfile full-path');
  }
  return normalizeEpubResourcePath(match[1].trim());
}

export function resolveEpubRelativePath(baseFilePath: string, relativeHref: string): string {
  return resolveEpubTocHref(baseFilePath, relativeHref).path;
}

function parseTagAttributes(attrText: string): Map<string, string> {
  const attrs: Map<string, string> = new Map<string, string>();
  const regex = /([A-Za-z0-9:_-]+)\s*=\s*["']([^"']*)["']/g;
  let m = regex.exec(attrText);
  while (m !== null) {
    attrs.set(m[1].toLowerCase(), m[2]);
    m = regex.exec(attrText);
  }
  return attrs;
}

function extractSpineHrefs(spine: EpubSpineItem[]): string[] {
  const out: string[] = [];
  for (let i = 0; i < spine.length; i++) {
    out.push(spine[i].href);
  }
  return out;
}

function unescapeXmlEntities(raw: string): string {
  if (!raw.includes('&')) {
    return raw;
  }
  return raw
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'")
    .replace(/&#39;/g, "'")
    .replace(/&nbsp;/g, ' ');
}

function parseNavXhtml(navXml: string, navPath: string, spine: EpubSpineItem[]): EpubTocItem[] {
  const spineHrefs = extractSpineHrefs(spine);
  const items: EpubTocItem[] = [];
  const tocNavMatch = /<nav\b[^>]*(?:(?:[a-zA-Z0-9_-]+:)?type\s*=\s*["'][^"']*\btoc\b[^"']*["']|role\s*=\s*["'][^"']*\bdoc-toc\b[^"']*["'])[^>]*>([\s\S]*?)<\/nav>/i.exec(navXml);
  const scanScope = tocNavMatch !== null ? tocNavMatch[1] : navXml;
  const regex = /<a\s+[^>]*href\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi;
  let m = regex.exec(scanScope);
  while (m !== null) {
    const rawHref = unescapeXmlEntities(m[1].trim());
    const label = unescapeXmlEntities(m[2].replace(/<[^>]+>/g, '').trim());
    const lowerHref = rawHref.toLowerCase();
    const isExternal = lowerHref.startsWith('http://') || lowerHref.startsWith('https://') || lowerHref.startsWith('mailto:');
    if (label.length > 0 && rawHref.length > 0 && !isExternal) {
      const resolved = resolveEpubTocHref(navPath, rawHref);
      const matched = matchEpubSpineIndex(spineHrefs, resolved.path);
      if (matched >= 0) {
        items.push({
          title: label,
          href: resolved.path,
          spineIndex: matched,
          fragment: resolved.fragment,
        });
      }
    }
    m = regex.exec(scanScope);
  }
  return items;
}

function parseNcxXml(ncxXml: string, ncxPath: string, spine: EpubSpineItem[]): EpubTocItem[] {
  const spineHrefs = extractSpineHrefs(spine);
  const items: EpubTocItem[] = [];
  const openRegex = /<navPoint\b[^>]*>/gi;
  let m = openRegex.exec(ncxXml);
  while (m !== null) {
    const startIdx = m.index + m[0].length;
    const rest = ncxXml.slice(startIdx);
    const nextMatch = /<navPoint\b[^>]*>|<\/navPoint>/i.exec(rest);
    const ownSlice = nextMatch !== null ? rest.slice(0, nextMatch.index) : rest;
    const titleMatch = /<text(?:\s+[^>]*)?>([\s\S]*?)<\/text>/i.exec(ownSlice);
    const contentMatch = /<content\s+[^>]*src\s*=\s*["']([^"']+)["']/i.exec(ownSlice);
    if (titleMatch !== null && contentMatch !== null) {
      const strippedCdata = titleMatch[1].replace(/<!\[CDATA\[([\s\S]*?)]]>/g, '$1');
      const title = unescapeXmlEntities(strippedCdata.replace(/<[^>]+>/g, '').trim());
      const src = unescapeXmlEntities(contentMatch[1].trim());
      if (title.length > 0 && src.length > 0) {
        const resolved = resolveEpubTocHref(ncxPath, src);
        const matched = matchEpubSpineIndex(spineHrefs, resolved.path);
        if (matched >= 0) {
          items.push({
            title: title,
            href: resolved.path,
            spineIndex: matched,
            fragment: resolved.fragment,
          });
        }
      }
    }
    m = openRegex.exec(ncxXml);
  }
  return items;
}

/**
 * Pure ArkTS EPUB 2/3 container parser (container.xml -> OPF -> nav.xhtml / toc.ncx).
 */
export function parseEpubPackage(
  containerXml: string,
  opfXml: string,
  tocXml: string | null = null,
  fallbackNcxXml: string | null = null,
): EpubPackage {
  const opfPath = parseContainerXml(containerXml);
  const titleMatch = /<dc:title(?:\s+[^>]*)?>([^<]+)<\/dc:title>/i.exec(opfXml);
  const authorMatch = /<dc:creator(?:\s+[^>]*)?>([^<]+)<\/dc:creator>/i.exec(opfXml);
  const title = titleMatch !== null && titleMatch[1].trim().length > 0 ? titleMatch[1].trim() : '未命名 EPUB';
  const author = authorMatch !== null ? authorMatch[1].trim() : '';

  const manifest: Map<string, EpubManifestItem> = new Map<string, EpubManifestItem>();
  let navItem: EpubManifestItem | null = null;
  let coverItem: EpubManifestItem | null = null;
  let ncxByMedia: EpubManifestItem | null = null;

  const itemRegex = /<item\s+([^>]+)\/?>/gi;
  let itemMatch = itemRegex.exec(opfXml);
  while (itemMatch !== null) {
    const attrs = parseTagAttributes(itemMatch[1]);
    const id = attrs.get('id');
    const href = attrs.get('href');
    if (id !== undefined && href !== undefined) {
      const mediaType = attrs.get('media-type') ?? 'application/octet-stream';
      const props = attrs.get('properties') ?? null;
      const resolvedHref = resolveEpubRelativePath(opfPath, href);
      const entry: EpubManifestItem = {
        id: id,
        href: resolvedHref,
        mediaType: mediaType,
        properties: props,
      };
      manifest.set(id, entry);
      if (props !== null) {
        const tokens = props.split(' ');
        if (tokens.includes('nav')) {
          navItem = entry;
        }
        if (tokens.includes('cover-image')) {
          coverItem = entry;
        }
      }
      if (
        ncxByMedia === null &&
        (mediaType.toLowerCase().includes('dtbncx') || resolvedHref.toLowerCase().endsWith('.ncx'))
      ) {
        ncxByMedia = entry;
      }
    }
    itemMatch = itemRegex.exec(opfXml);
  }

  if (coverItem === null) {
    let metaCoverId: string | null = null;
    const metaRegex = /<meta\s+([^>]+)\/?>/gi;
    let metaMatch = metaRegex.exec(opfXml);
    while (metaMatch !== null) {
      const attrs = parseTagAttributes(metaMatch[1]);
      const nameAttr = attrs.get('name');
      const contentAttr = attrs.get('content');
      if (nameAttr !== undefined && nameAttr.toLowerCase() === 'cover' && contentAttr !== undefined && contentAttr.trim().length > 0) {
        metaCoverId = contentAttr.trim();
        break;
      }
      metaMatch = metaRegex.exec(opfXml);
    }
    if (metaCoverId !== null) {
      coverItem = manifest.get(metaCoverId) ?? null;
      if (coverItem === null) {
        const lowerId = metaCoverId.toLowerCase();
        manifest.forEach((entry) => {
          if (coverItem === null && entry.id.toLowerCase() === lowerId) {
            coverItem = entry;
          }
        });
      }
    }
  }
  if (coverItem === null) {
    manifest.forEach((entry) => {
      if (coverItem !== null) {
        return;
      }
      const mt = entry.mediaType.toLowerCase();
      const isImage = mt.startsWith('image/') && !mt.includes('svg');
      if (isImage && (entry.id.toLowerCase().includes('cover') || entry.href.toLowerCase().includes('cover'))) {
        coverItem = entry;
      }
    });
  }
  if (coverItem === null) {
    manifest.forEach((entry) => {
      if (coverItem !== null) {
        return;
      }
      const mt = entry.mediaType.toLowerCase();
      if (mt === 'image/jpeg' || mt === 'image/jpg' || mt === 'image/png' || mt === 'image/webp') {
        coverItem = entry;
      }
    });
  }

  const spine: EpubSpineItem[] = [];
  const itemrefRegex = /<itemref\s+[^>]*idref\s*=\s*["']([^"']+)["'][^>]*>/gi;
  let refMatch = itemrefRegex.exec(opfXml);
  while (refMatch !== null) {
    const idref = refMatch[1].trim();
    const manifestItem = manifest.get(idref);
    if (manifestItem !== undefined) {
      spine.push({
        index: spine.length,
        idref: idref,
        href: manifestItem.href,
        mediaType: manifestItem.mediaType,
      });
    }
    refMatch = itemrefRegex.exec(opfXml);
  }

  const spineTocMatch = /<spine[^>]*toc\s*=\s*["']([^"']+)["']/i.exec(opfXml);
  const ncxItem = (spineTocMatch !== null ? manifest.get(spineTocMatch[1].trim()) ?? null : null) ?? ncxByMedia;
  const isNcx = tocXml !== null && /<navMap/i.test(tocXml);
  const tocBasePath = isNcx
    ? (ncxItem !== null ? ncxItem.href : (navItem !== null ? navItem.href : opfPath))
    : (navItem !== null ? navItem.href : (ncxItem !== null ? ncxItem.href : opfPath));

  let toc: EpubTocItem[] = [];
  if (tocXml !== null && tocXml.trim().length > 0) {
    toc = isNcx ? parseNcxXml(tocXml, tocBasePath, spine) : parseNavXhtml(tocXml, tocBasePath, spine);
  }
  if (toc.length === 0 && fallbackNcxXml !== null && fallbackNcxXml.trim().length > 0) {
    const ncxPath = ncxItem !== null ? ncxItem.href : opfPath;
    toc = parseNcxXml(fallbackNcxXml, ncxPath, spine);
  }
  if (toc.length === 0) {
    for (let i = 0; i < spine.length; i++) {
      toc.push({
        title: `第 ${i + 1} 章`,
        href: spine[i].href,
        spineIndex: i,
        fragment: null,
      });
    }
  }

  return {
    opfPath: opfPath,
    title: title,
    author: author,
    coverHref: coverItem !== null ? coverItem.href : null,
    manifest: manifest,
    spine: spine,
    toc: toc,
  };
}

export function guessEpubMimeType(filePath: string): string {
  let clean = filePath;
  const hashIdx = clean.indexOf('#');
  if (hashIdx >= 0) {
    clean = clean.slice(0, hashIdx);
  }
  const queryIdx = clean.indexOf('?');
  if (queryIdx >= 0) {
    clean = clean.slice(0, queryIdx);
  }
  const lower = clean.toLowerCase();
  if (lower.endsWith('.xhtml') || lower.endsWith('.html') || lower.endsWith('.htm')) {
    return 'application/xhtml+xml';
  }
  if (lower.endsWith('.css')) {
    return 'text/css';
  }
  if (lower.endsWith('.js')) {
    return 'application/javascript';
  }
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
    return 'image/jpeg';
  }
  if (lower.endsWith('.png')) {
    return 'image/png';
  }
  if (lower.endsWith('.gif')) {
    return 'image/gif';
  }
  if (lower.endsWith('.webp')) {
    return 'image/webp';
  }
  if (lower.endsWith('.svg')) {
    return 'image/svg+xml';
  }
  if (lower.endsWith('.woff2')) {
    return 'font/woff2';
  }
  if (lower.endsWith('.woff')) {
    return 'font/woff';
  }
  if (lower.endsWith('.ttf')) {
    return 'font/ttf';
  }
  if (lower.endsWith('.otf')) {
    return 'font/otf';
  }
  if (lower.endsWith('.xml') || lower.endsWith('.opf') || lower.endsWith('.ncx')) {
    return 'application/xml';
  }
  return 'application/octet-stream';
}
