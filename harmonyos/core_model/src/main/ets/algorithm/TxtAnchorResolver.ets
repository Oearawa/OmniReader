export type AnchorMatchType =
  | 'exact'
  | 'window'
  | 'global'
  | 'fallback_offset'
  | 'clamped_offset';

export interface AnchorResolutionResult {
  resolvedOffset: number;
  matchType: AnchorMatchType;
}

export const DEFAULT_ANCHOR_WINDOW_RADIUS: number = 2048;

function findNearestInRange(
  chapterText: string,
  anchorText: string,
  targetOffset: number,
  start: number,
  end: number
): number {
  let bestPos = -1;
  let bestDist = Number.MAX_SAFE_INTEGER;
  let searchFrom = start;

  while (searchFrom <= end) {
    const idx = chapterText.indexOf(anchorText, searchFrom);
    if (idx === -1 || idx > end) {
      break;
    }
    const dist = Math.abs(idx - targetOffset);
    if (dist < bestDist || (dist === bestDist && idx < bestPos)) {
      bestDist = dist;
      bestPos = idx;
    }
    searchFrom = idx + 1;
  }
  return bestPos;
}

/**
 * Deterministic TXT anchor fallback search (`omni_reader_txt_anchor_fallback_v1`).
 */
export function resolveTxtAnchor(
  chapterText: string,
  expectedCharOffset: number,
  anchorText: string | null | undefined,
  windowRadius: number = DEFAULT_ANCHOR_WINDOW_RADIUS
): AnchorResolutionResult {
  const textLen = chapterText.length;
  const clampedOffset = Math.min(Math.max(0, expectedCharOffset), textLen);

  if (!anchorText || anchorText.length === 0) {
    return {
      resolvedOffset: clampedOffset,
      matchType: 'clamped_offset',
    };
  }

  if (chapterText.startsWith(anchorText, clampedOffset)) {
    return {
      resolvedOffset: clampedOffset,
      matchType: 'exact',
    };
  }

  const winStart = Math.max(0, clampedOffset - windowRadius);
  const winEnd = Math.min(textLen, clampedOffset + windowRadius);
  const windowMatch = findNearestInRange(chapterText, anchorText, clampedOffset, winStart, winEnd);
  if (windowMatch !== -1) {
    return {
      resolvedOffset: windowMatch,
      matchType: 'window',
    };
  }

  const globalMatch = findNearestInRange(chapterText, anchorText, clampedOffset, 0, textLen);
  if (globalMatch !== -1) {
    return {
      resolvedOffset: globalMatch,
      matchType: 'global',
    };
  }

  return {
    resolvedOffset: clampedOffset,
    matchType: 'fallback_offset',
  };
}
