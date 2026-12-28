import { PageSpreadSnapshot, RenderedImageBlock, TypographyConfig, resolvePagedColumnMetrics } from 'engine_reader';

/**
 * Strict finite state machine states for the unified single-RenderNode paged reader host.
 * Eliminates overlapping animations, 32ms hide timers, and multi-layer declarative Stack desync.
 */
export type PagedHostFsmState = 'IDLE' | 'DRAGGING' | 'SETTLING_COMMIT' | 'SETTLING_CANCEL';

export type PagedTurnDirection = 'NEXT' | 'PREV';

export interface PagedActiveSession {
  readonly sessionId: number;
  readonly direction: PagedTurnDirection;
  readonly fromKey: string;
  readonly toKey: string;
  readonly fromChapterIndex: number;
  readonly fromPageIndex: number;
  readonly toChapterIndex: number;
  readonly toPageIndex: number;
  progress: number;
  startMs: number;
  durationMs: number;
  fromProgress: number;
  toProgress: number;
  isReleasedCurl: boolean;
}

export interface TwoPageSlideRects {
  readonly fromX: number;
  readonly toX: number;
}

export interface PagedIllustrationHit {
  readonly relPath: string;
  readonly altText: string;
}

export interface PagedFsmTelemetryCounters {
  selfFlipCount: number;
  monotonicViolationCount: number;
  droppedAnimCount: number;
  staleSessionCallbackCount: number;
}

/**
 * Computes exact edge-to-edge coordinates for strictly TWO pages (`from`, `to`) in `SLIDE` mode.
 * Zero third-page overlap and zero seam gap across the entire `progress ∈ [0, 1]` range.
 */
export function computeRasterFooterTitleMaxWidthPx(
  usableWidthPx: number,
  rightIndicatorWidthPx: number,
  safeGapPx: number,
  columnCount: number,
): number {
  const safeUsable = Math.max(1, Number.isFinite(usableWidthPx) ? usableWidthPx : 1);
  const safeRight = Math.max(0, Number.isFinite(rightIndicatorWidthPx) ? rightIndicatorWidthPx : 0);
  const safeGap = Math.max(0, Number.isFinite(safeGapPx) ? safeGapPx : 0);
  const ratioCap = safeUsable * (columnCount === 2 ? 0.48 : 0.55);
  return Math.max(1, Math.min(ratioCap, safeUsable - safeRight - safeGap));
}

/**
 * Pure guard for `DualColumnRenderNode.updateState` IDLE deduplication:
 * requires identical `renderSeq` in addition to key/PixelMap/bgHex so re-rendering into a
 * recycled buffer never skips `RenderNode.invalidate()`.
 */
export function shouldSkipIdleRenderNodeInvalidate(
  prevKey: string,
  prevSamePm: boolean,
  prevBgHex: string,
  prevRenderSeq: number,
  nextKey: string,
  nextBgHex: string,
  nextRenderSeq: number,
): boolean {
  return (
    nextKey.length > 0 &&
    nextKey === prevKey &&
    prevSamePm &&
    nextBgHex === prevBgHex &&
    nextRenderSeq === prevRenderSeq
  );
}

export function computeTwoPageSlideRects(
  widthPx: number,
  direction: PagedTurnDirection,
  progress: number,
): TwoPageSlideRects {
  const w = Math.max(1, Number.isFinite(widthPx) ? widthPx : 1);
  const p = Math.max(0, Math.min(1, Number.isFinite(progress) ? progress : 0));
  if (direction === 'NEXT') {
    return {
      fromX: -p * w,
      toX: (1 - p) * w,
    };
  }
  return {
    toX: -(1 - p) * w,
    fromX: p * w,
  };
}

/**
 * Pure hit-test against `RenderedPage.images` using exact `TxtPaginator` column bounds,
 * replacing declarative `Image(...).onClick(...)` bindings inside the single `RenderNode` host.
 */
export function hitTestSpreadIllustration(
  spread: PageSpreadSnapshot | null,
  typography: TypographyConfig,
  localXVp: number,
  localYVp: number,
  viewportWidthVp: number,
  _viewportHeightVp: number,
): PagedIllustrationHit | null {
  if (spread === null || spread.pages.length === 0 || viewportWidthVp <= 0) {
    return null;
  }
  const safeTop = typography.safeTopVp ?? 0;
  const padV = typography.paddingVerticalVp;
  const metrics = resolvePagedColumnMetrics(viewportWidthVp, typography.columnCount, typography.paddingHorizontalVp);
  const originY = safeTop + padV;
  const maxCols = Math.min(metrics.columnCount, spread.pages.length);

  for (let colIdx = 0; colIdx < maxCols; colIdx++) {
    const page = spread.pages[colIdx];
    const imgs: RenderedImageBlock[] | undefined = page.images;
    if (imgs === undefined || imgs.length === 0) {
      continue;
    }
    const originX = metrics.columnCount === 2 && colIdx === 1 ? metrics.rightColX : metrics.leftColX;
    for (let i = 0; i < imgs.length; i++) {
      const img = imgs[i];
      const left = originX + img.x;
      const top = originY + img.y;
      if (
        img.relPath.length > 0 &&
        localXVp >= left &&
        localXVp <= left + img.width &&
        localYVp >= top &&
        localYVp <= top + img.height
      ) {
        return {
          relPath: img.relPath,
          altText: img.altText,
        };
      }
    }
  }
  return null;
}

/**
 * Pure, deterministic finite state machine managing single-RenderNode paged transitions:
 * - States: `IDLE | DRAGGING | SETTLING_COMMIT | SETTLING_CANCEL`
 * - Hard invariant: refuses to start any session where `fromKey === toKey` or keys are empty
 * - Monotonic `sessionId`: rejects any stale tick/callback from a superseded session
 * - Consecutive same-direction monotonicity check for page/chapter commit tracking
 */
export class HarmonyPagedFsm {
  private currentState: PagedHostFsmState = 'IDLE';
  private nextSessionId: number = 1;
  private activeSession: PagedActiveSession | null = null;
  private lastCommittedDirection: PagedTurnDirection | null = null;
  private lastCommittedChapter: number = -1;
  private lastCommittedPage: number = -1;
  private counters: PagedFsmTelemetryCounters = {
    selfFlipCount: 0,
    monotonicViolationCount: 0,
    droppedAnimCount: 0,
    staleSessionCallbackCount: 0,
  };

  getState(): PagedHostFsmState {
    return this.currentState;
  }

  getActiveSession(): PagedActiveSession | null {
    return this.activeSession;
  }

  getCurrentSessionId(): number {
    return this.activeSession !== null ? this.activeSession.sessionId : 0;
  }

  getCounters(): PagedFsmTelemetryCounters {
    return {
      selfFlipCount: this.counters.selfFlipCount,
      monotonicViolationCount: this.counters.monotonicViolationCount,
      droppedAnimCount: this.counters.droppedAnimCount,
      staleSessionCallbackCount: this.counters.staleSessionCallbackCount,
    };
  }

  resetCounters(): void {
    this.counters.selfFlipCount = 0;
    this.counters.monotonicViolationCount = 0;
    this.counters.droppedAnimCount = 0;
    this.counters.staleSessionCallbackCount = 0;
    this.lastCommittedDirection = null;
    this.lastCommittedChapter = -1;
    this.lastCommittedPage = -1;
  }

  recordDroppedAnim(): void {
    this.counters.droppedAnimCount += 1;
  }

  recordSelfFlip(): void {
    this.counters.selfFlipCount += 1;
  }

  recordStaleSessionCallback(): void {
    this.counters.staleSessionCallbackCount += 1;
  }

  syncCommittedAnchor(chapterIndex: number, pageIndex: number): void {
    this.lastCommittedChapter = chapterIndex;
    this.lastCommittedPage = pageIndex;
    this.lastCommittedDirection = null;
  }

  /**
   * Starts a drag session strictly when `fromKey !== toKey` and both keys are non-empty.
   * Returns the new session, or `null` if blocked by invariant.
   */
  beginDrag(
    direction: PagedTurnDirection,
    fromKey: string,
    toKey: string,
    fromChapterIndex: number,
    fromPageIndex: number,
    toChapterIndex: number,
    toPageIndex: number,
  ): PagedActiveSession | null {
    if (fromKey.length === 0 || toKey.length === 0 || fromKey === toKey) {
      this.counters.selfFlipCount += 1;
      return null;
    }
    const id = this.nextSessionId;
    this.nextSessionId += 1;
    const session: PagedActiveSession = {
      sessionId: id,
      direction,
      fromKey,
      toKey,
      fromChapterIndex,
      fromPageIndex,
      toChapterIndex,
      toPageIndex,
      progress: 0,
      startMs: 0,
      durationMs: 0,
      fromProgress: 0,
      toProgress: 0,
      isReleasedCurl: false,
    };
    this.activeSession = session;
    this.currentState = 'DRAGGING';
    return session;
  }

  updateDragProgress(sessionId: number, progress: number): boolean {
    if (this.activeSession === null || this.activeSession.sessionId !== sessionId) {
      this.counters.staleSessionCallbackCount += 1;
      return false;
    }
    if (this.currentState !== 'DRAGGING') {
      return false;
    }
    this.activeSession.progress = Math.max(0, Math.min(1, Number.isFinite(progress) ? progress : 0));
    return true;
  }

  /**
   * Transitions directly into `SETTLING_COMMIT` (tap flip or drag release commit).
   * Enforces `fromKey !== toKey` hard invariant.
   */
  beginSettleCommit(
    direction: PagedTurnDirection,
    fromKey: string,
    toKey: string,
    fromChapterIndex: number,
    fromPageIndex: number,
    toChapterIndex: number,
    toPageIndex: number,
    fromProgress: number,
    startMs: number,
    durationMs: number,
    isReleasedCurl: boolean,
  ): PagedActiveSession | null {
    if (fromKey.length === 0 || toKey.length === 0 || fromKey === toKey) {
      this.counters.selfFlipCount += 1;
      return null;
    }
    const id = this.nextSessionId;
    this.nextSessionId += 1;
    const clampedFrom = Math.max(0, Math.min(1, Number.isFinite(fromProgress) ? fromProgress : 0));
    const session: PagedActiveSession = {
      sessionId: id,
      direction,
      fromKey,
      toKey,
      fromChapterIndex,
      fromPageIndex,
      toChapterIndex,
      toPageIndex,
      progress: clampedFrom,
      startMs,
      durationMs: Math.max(16, Math.round(durationMs)),
      fromProgress: clampedFrom,
      toProgress: 1,
      isReleasedCurl,
    };
    this.activeSession = session;
    this.currentState = 'SETTLING_COMMIT';
    return session;
  }

  /**
   * Transitions active drag/session into `SETTLING_CANCEL` back to `progress = 0`.
   */
  beginSettleCancel(startMs: number, durationMs: number, isReleasedCurl: boolean): PagedActiveSession | null {
    if (this.activeSession === null) {
      this.currentState = 'IDLE';
      return null;
    }
    const prev = this.activeSession;
    const id = this.nextSessionId;
    this.nextSessionId += 1;
    const session: PagedActiveSession = {
      sessionId: id,
      direction: prev.direction,
      fromKey: prev.fromKey,
      toKey: prev.toKey,
      fromChapterIndex: prev.fromChapterIndex,
      fromPageIndex: prev.fromPageIndex,
      toChapterIndex: prev.toChapterIndex,
      toPageIndex: prev.toPageIndex,
      progress: prev.progress,
      startMs,
      durationMs: Math.max(16, Math.round(durationMs)),
      fromProgress: prev.progress,
      toProgress: 0,
      isReleasedCurl,
    };
    this.activeSession = session;
    this.currentState = 'SETTLING_CANCEL';
    return session;
  }

  /**
   * Interrupts any active session before accepting new input.
   * Returns the `PagedTurnDirection` that MUST be synchronously committed when interrupting
   * `SETTLING_COMMIT`, or `null` when interrupting `IDLE` / `DRAGGING` / `SETTLING_CANCEL`.
   */
  interruptForNewInput(): PagedTurnDirection | null {
    const prevState = this.currentState;
    const prevSession = this.activeSession;
    // Always bump sessionId so any in-flight tick from the old session is rejected as stale.
    this.nextSessionId += 1;
    this.activeSession = null;
    this.currentState = 'IDLE';
    if (prevState === 'SETTLING_COMMIT' && prevSession !== null) {
      this.recordCommitMonotonicity(prevSession);
      return prevSession.direction;
    }
    return null;
  }

  /**
   * Updates progress for a running settling session guarded by `sessionId`.
   */
  advanceSession(sessionId: number, progress: number): boolean {
    if (this.activeSession === null || this.activeSession.sessionId !== sessionId) {
      this.counters.staleSessionCallbackCount += 1;
      return false;
    }
    if (this.currentState !== 'SETTLING_COMMIT' && this.currentState !== 'SETTLING_CANCEL') {
      return false;
    }
    this.activeSession.progress = Math.max(0, Math.min(1, Number.isFinite(progress) ? progress : 0));
    return true;
  }

  /**
   * Completes a settling session guarded by `sessionId`.
   * Returns `'COMMIT_NEXT' | 'COMMIT_PREV' | 'CANCELLED' | 'STALE'`.
   */
  completeSession(sessionId: number): 'COMMIT_NEXT' | 'COMMIT_PREV' | 'CANCELLED' | 'STALE' {
    if (this.activeSession === null || this.activeSession.sessionId !== sessionId) {
      this.counters.staleSessionCallbackCount += 1;
      return 'STALE';
    }
    const done = this.activeSession;
    const wasCommit = this.currentState === 'SETTLING_COMMIT';
    this.nextSessionId += 1;
    this.activeSession = null;
    this.currentState = 'IDLE';
    if (wasCommit) {
      this.recordCommitMonotonicity(done);
      return done.direction === 'NEXT' ? 'COMMIT_NEXT' : 'COMMIT_PREV';
    }
    return 'CANCELLED';
  }

  forceIdle(): void {
    this.nextSessionId += 1;
    this.activeSession = null;
    this.currentState = 'IDLE';
  }

  private recordCommitMonotonicity(session: PagedActiveSession): void {
    const newCh = session.toChapterIndex;
    const newPg = session.toPageIndex;
    if (
      this.lastCommittedDirection === session.direction &&
      this.lastCommittedChapter >= 0 &&
      this.lastCommittedPage >= 0
    ) {
      const movedBack =
        newCh < this.lastCommittedChapter ||
        (newCh === this.lastCommittedChapter && newPg < this.lastCommittedPage);
      const movedForward =
        newCh > this.lastCommittedChapter ||
        (newCh === this.lastCommittedChapter && newPg > this.lastCommittedPage);
      if (session.direction === 'NEXT' && movedBack) {
        this.counters.monotonicViolationCount += 1;
      } else if (session.direction === 'PREV' && movedForward) {
        this.counters.monotonicViolationCount += 1;
      }
    }
    this.lastCommittedDirection = session.direction;
    this.lastCommittedChapter = newCh;
    this.lastCommittedPage = newPg;
  }
}

export interface TextBlobEligibilityInput {
  readonly blockKind: string;
  readonly hasInlineSpans: boolean;
  readonly isBold: boolean;
  readonly isMetaColor: boolean;
  readonly hasCustomFont: boolean;
  readonly hasHighlights: boolean;
  readonly hasEllipsis: boolean;
  readonly hasImages: boolean;
  readonly fontScale: number;
  readonly align: string;
}

/**
 * Pure routing check deciding whether a `RenderedLine` / `RenderedPage` can use the
 * zero-layout `drawing.TextBlob` fast path instead of `text.ParagraphBuilder`.
 */
export function shouldUseTextBlobFastPath(input: TextBlobEligibilityInput): boolean {
  if (
    input.hasInlineSpans ||
    input.isBold ||
    input.isMetaColor ||
    input.hasCustomFont ||
    input.hasHighlights ||
    input.hasEllipsis ||
    input.hasImages
  ) {
    return false;
  }
  const kind = input.blockKind.trim().toUpperCase();
  if (kind.length > 0 && kind !== 'BODY' && kind !== 'PARAGRAPH') {
    return false;
  }
  const align = input.align.trim().toUpperCase();
  if (align.length > 0 && align !== 'LEFT' && align !== 'JUSTIFY') {
    return false;
  }
  if (!Number.isFinite(input.fontScale) || Math.abs(input.fontScale - 1) > 0.01) {
    return false;
  }
  return true;
}

/**
 * Pure 5-slot (`prev2 / prev / curr / next / next2`) LRU cache key tracker.
 * Returns evicted key when capacity is exceeded so callers can recycle `PixelMap` buffers in place.
 */
export class FiveSlotSpreadLru {
  readonly capacity: number;
  private readonly order: string[] = [];

  constructor(capacity: number = 5) {
    this.capacity = Math.max(3, Math.min(8, Math.round(capacity)));
  }

  size(): number {
    return this.order.length;
  }

  has(key: string): boolean {
    return key.length > 0 && this.order.indexOf(key) >= 0;
  }

  touch(key: string): void {
    if (key.length === 0) {
      return;
    }
    const idx = this.order.indexOf(key);
    if (idx >= 0) {
      this.order.splice(idx, 1);
      this.order.push(key);
    }
  }

  put(key: string, pinnedKeys: string[] = []): string[] {
    if (key.length === 0) {
      return [];
    }
    const existing = this.order.indexOf(key);
    if (existing >= 0) {
      this.order.splice(existing, 1);
      this.order.push(key);
      return [];
    }
    this.order.push(key);
    const evicted: string[] = [];
    while (this.order.length > this.capacity) {
      let removeIdx = -1;
      for (let i = 0; i < this.order.length; i++) {
        const cand = this.order[i];
        if (cand !== key && pinnedKeys.indexOf(cand) < 0) {
          removeIdx = i;
          break;
        }
      }
      if (removeIdx < 0) {
        removeIdx = 0;
      }
      const removed = this.order.splice(removeIdx, 1);
      if (removed.length > 0) {
        evicted.push(removed[0]);
      }
    }
    return evicted;
  }

  getOrderedKeys(): string[] {
    return this.order.slice();
  }

  clear(): void {
    this.order.length = 0;
  }
}
