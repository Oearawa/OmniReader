/**
 * Pure deterministic EPUB CFI parser, builder, and comparator.
 * Spine step convention: spineStep = (spineIndex + 1) * 2 (even integer >= 2).
 */

const CFI_REGEX = /^epubcfi\(\/6\/(\d+)(?:\[([^\]]+)\])?!(\/[^:]+)(?::(\d+))?\)$/;

export function buildEpubCfi(spineIndex, elementSteps = [4, 2], charOffset = 0, idAssertion = null) {
  if (!Number.isInteger(spineIndex) || spineIndex < 0) {
    throw new Error(`Invalid spineIndex: ${spineIndex}`);
  }
  const spineStep = (spineIndex + 1) * 2;
  const assertion = idAssertion && idAssertion.length > 0 ? `[${idAssertion}]` : '';
  const steps = Array.isArray(elementSteps) && elementSteps.length > 0 ? elementSteps : [4, 2];
  const pathPart = '/' + steps.join('/');
  const safeOffset = Number.isInteger(charOffset) && charOffset >= 0 ? charOffset : 0;
  return `epubcfi(/6/${spineStep}${assertion}!${pathPart}/1:${safeOffset})`;
}

export function parseEpubCfi(cfi) {
  if (typeof cfi !== 'string') {
    return { valid: false, error: 'not_a_string' };
  }
  const match = CFI_REGEX.exec(cfi.trim());
  if (!match) {
    return { valid: false, error: 'invalid_syntax' };
  }
  const spineStep = Number.parseInt(match[1], 10);
  if (!Number.isInteger(spineStep) || spineStep < 2 || spineStep % 2 !== 0) {
    return { valid: false, error: 'invalid_spine_step' };
  }
  const spineIndex = spineStep / 2 - 1;
  const idAssertion = match[2] ?? null;
  const rawPath = match[3];
  const charOffset = match[4] !== undefined ? Number.parseInt(match[4], 10) : 0;

  const segments = rawPath.split('/').filter((s) => s.length > 0);
  const steps = [];
  for (const seg of segments) {
    const cleanSeg = seg.replace(/\[[^\]]*\]$/, '');
    if (!/^\d+$/.test(cleanSeg)) {
      return { valid: false, error: 'invalid_path_step' };
    }
    steps.push(Number.parseInt(cleanSeg, 10));
  }
  if (steps.length === 0) {
    return { valid: false, error: 'empty_path' };
  }

  return {
    valid: true,
    spineIndex,
    spineStep,
    idAssertion,
    steps,
    charOffset,
  };
}

export function extractSpineIndexFromCfi(cfi) {
  const parsed = parseEpubCfi(cfi);
  return parsed.valid ? parsed.spineIndex : -1;
}

export function compareEpubCfi(cfiA, cfiB) {
  const a = parseEpubCfi(cfiA);
  const b = parseEpubCfi(cfiB);
  if (!a.valid || !b.valid) {
    return String(cfiA).localeCompare(String(cfiB));
  }
  if (a.spineIndex !== b.spineIndex) {
    return a.spineIndex < b.spineIndex ? -1 : 1;
  }
  const minLen = Math.min(a.steps.length, b.steps.length);
  for (let i = 0; i < minLen; i++) {
    if (a.steps[i] !== b.steps[i]) {
      return a.steps[i] < b.steps[i] ? -1 : 1;
    }
  }
  if (a.steps.length !== b.steps.length) {
    return a.steps.length < b.steps.length ? -1 : 1;
  }
  if (a.charOffset !== b.charOffset) {
    return a.charOffset < b.charOffset ? -1 : 1;
  }
  return 0;
}

export function safeDecodeUriComponent(raw) {
  if (typeof raw !== 'string') return '';
  try {
    return decodeURIComponent(raw);
  } catch {
    return raw;
  }
}

export function normalizeEpubResourcePath(rawUrlOrPath, virtualOrigin = 'https://epub.omnireader.local') {
  if (typeof rawUrlOrPath !== 'string') return '';
  let value = rawUrlOrPath.trim();
  if (value.startsWith(virtualOrigin)) {
    value = value.slice(virtualOrigin.length);
  }
  const hashIdx = value.indexOf('#');
  if (hashIdx >= 0) value = value.slice(0, hashIdx);
  const queryIdx = value.indexOf('?');
  if (queryIdx >= 0) value = value.slice(0, queryIdx);
  value = safeDecodeUriComponent(value).replace(/\\/g, '/');
  const parts = [];
  for (const seg of value.split('/')) {
    if (!seg || seg === '.') continue;
    if (seg === '..') {
      if (parts.length > 0) parts.pop();
    } else {
      parts.push(seg);
    }
  }
  return parts.join('/');
}

export function resolveEpubTocHref(baseFilePath, rawHref) {
  const trimmed = String(rawHref ?? '').trim();
  const hashIdx = trimmed.indexOf('#');
  const hrefWithoutHash = hashIdx >= 0 ? trimmed.slice(0, hashIdx) : trimmed;
  const rawFragment = hashIdx >= 0 ? trimmed.slice(hashIdx + 1) : '';
  const fragment = rawFragment.length > 0 ? safeDecodeUriComponent(rawFragment) : null;

  const queryIdx = hrefWithoutHash.indexOf('?');
  const pathPart = queryIdx >= 0 ? hrefWithoutHash.slice(0, queryIdx) : hrefWithoutHash;
  const decodedBase = safeDecodeUriComponent(String(baseFilePath ?? '')).replace(/\\/g, '/');
  const slashIdx = decodedBase.lastIndexOf('/');
  const baseDir = slashIdx >= 0 ? decodedBase.slice(0, slashIdx) : '';
  const cleanRel = safeDecodeUriComponent(pathPart).replace(/\\/g, '/');
  const combined = cleanRel.startsWith('/') || baseDir.length === 0 ? cleanRel : `${baseDir}/${cleanRel}`;
  const path = normalizeEpubResourcePath(combined);
  return { path, fragment };
}

export function matchEpubSpineIndex(spineHrefs, targetPath) {
  const normalizedTarget = normalizeEpubResourcePath(targetPath);
  const normalizedSpines = spineHrefs.map((h) => normalizeEpubResourcePath(h));

  for (let i = 0; i < normalizedSpines.length; i++) {
    if (normalizedSpines[i] === normalizedTarget) return i;
  }
  const lowerTarget = normalizedTarget.toLowerCase();
  for (let i = 0; i < normalizedSpines.length; i++) {
    if (normalizedSpines[i].toLowerCase() === lowerTarget) return i;
  }
  const targetFile = lowerTarget.includes('/') ? lowerTarget.slice(lowerTarget.lastIndexOf('/') + 1) : lowerTarget;
  if (targetFile.length > 0) {
    let matchedIdx = -1;
    let matchCount = 0;
    for (let i = 0; i < normalizedSpines.length; i++) {
      const s = normalizedSpines[i].toLowerCase();
      const sFile = s.includes('/') ? s.slice(s.lastIndexOf('/') + 1) : s;
      if (sFile === targetFile) {
        matchedIdx = i;
        matchCount += 1;
      }
    }
    if (matchCount === 1) return matchedIdx;
  }
  return -1;
}
