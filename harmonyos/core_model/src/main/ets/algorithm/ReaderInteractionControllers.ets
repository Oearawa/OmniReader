export type DragDirectionLock = 'NONE' | 'NEXT' | 'PREV';

export type PageTurnGestureOutcome =
  | 'IGNORE'
  | 'COMMIT_NEXT'
  | 'COMMIT_PREV'
  | 'CANCEL_SNAP_BACK'
  | 'BOUNDARY_FIRST_PAGE'
  | 'BOUNDARY_LAST_PAGE';

export type ReaderTapAction =
  | 'NONE'
  | 'DISMISS_OVERLAY'
  | 'PREV_PAGE'
  | 'TOGGLE_HUD'
  | 'NEXT_PAGE';

export interface PageTurnPhysicsConfig {
  touchSlop: number;
  commitDistanceRatio: number;
  commitVelocityThreshold: number;
  pullBackCancelDistance: number;
  lastMoveUpdateSlop: number;
  maxRubberBandRatio: number;
  rubberBandDampingRatio: number;
  minAnimDurationMs: number;
  maxAnimDurationMs: number;
  crossChapterCooldownMs: number;
}

export interface PageTurnGestureDecision {
  lockedDirection: DragDirectionLock;
  outcome: PageTurnGestureOutcome;
  clampedDragOffset: number;
  isRubberBand: boolean;
}

export interface AbortAnimSettlement {
  settledPage: number;
  committedPendingTurn: boolean;
  resetOffsetToZero: boolean;
}

export function createDefaultPageTurnPhysicsConfig(): PageTurnPhysicsConfig {
  return {
    touchSlop: 10,
    commitDistanceRatio: 0.08,
    commitVelocityThreshold: 320,
    pullBackCancelDistance: 12,
    lastMoveUpdateSlop: 3,
    maxRubberBandRatio: 0.16,
    rubberBandDampingRatio: 0.42,
    minAnimDurationMs: 120,
    maxAnimDurationMs: 260,
    crossChapterCooldownMs: 280,
  };
}

function round2(v: number): number {
  return Math.round(v * 100) / 100;
}

export function easeCubicOut(t: number): number {
  const clamped = Math.max(0, Math.min(1, t));
  const inv = 1 - clamped;
  return 1 - inv * inv * inv;
}

/**
 * Pure ArkTS deterministic final-intent page-turn gesture & physics controller aligned with
 * `shared/test-vectors/reader_interaction.vectors.json`.
 */
export class PageTurnPhysicsController {
  readonly config: PageTurnPhysicsConfig;
  private lockedDirection: DragDirectionLock = 'NONE';
  private currentDragOffset: number = 0;
  private rubberBandActive: boolean = false;
  private prevRawDx: number = 0;
  private lastMoveSign: number = 0;
  private peakSameDirDx: number = 0;

  constructor(config: PageTurnPhysicsConfig = createDefaultPageTurnPhysicsConfig()) {
    this.config = config;
  }

  reset(): void {
    this.lockedDirection = 'NONE';
    this.currentDragOffset = 0;
    this.rubberBandActive = false;
    this.prevRawDx = 0;
    this.lastMoveSign = 0;
    this.peakSameDirDx = 0;
  }

  getLockedDirection(): DragDirectionLock {
    return this.lockedDirection;
  }

  getCurrentDragOffset(): number {
    return this.currentDragOffset;
  }

  isBoundaryRubberBand(): boolean {
    return this.rubberBandActive;
  }

  getLastMoveSign(): number {
    return this.lastMoveSign;
  }

  tryLockDirection(dx: number, dy: number): DragDirectionLock {
    if (this.lockedDirection !== 'NONE') {
      return this.lockedDirection;
    }
    const absX = Math.abs(dx);
    const absY = Math.abs(dy);
    if (absX < this.config.touchSlop || absX <= absY) {
      return 'NONE';
    }
    this.lockedDirection = dx < 0 ? 'NEXT' : 'PREV';
    this.prevRawDx = dx;
    this.lastMoveSign = dx < 0 ? -1 : 1;
    const initSameDir = this.lockedDirection === 'NEXT' ? Math.min(0, dx) : Math.max(0, dx);
    this.peakSameDirDx = Math.abs(initSameDir);
    return this.lockedDirection;
  }

  updateDrag(
    rawDx: number,
    viewportWidth: number,
    hasPrev: boolean,
    hasNext: boolean
  ): number {
    if (this.lockedDirection === 'NONE') {
      this.currentDragOffset = 0;
      this.rubberBandActive = false;
      return 0;
    }
    const stepDelta = rawDx - this.prevRawDx;
    if (Math.abs(stepDelta) >= this.config.lastMoveUpdateSlop) {
      this.lastMoveSign = stepDelta > 0 ? 1 : -1;
      this.prevRawDx = rawDx;
    }
    const vw = Math.max(1, viewportWidth);
    const sameDirDx = this.lockedDirection === 'NEXT' ? Math.min(0, rawDx) : Math.max(0, rawDx);
    const absSameDir = Math.abs(sameDirDx);
    if (absSameDir > this.peakSameDirDx) {
      this.peakSameDirDx = absSameDir;
    }
    const targetExists = this.lockedDirection === 'NEXT' ? hasNext : hasPrev;
    if (!targetExists) {
      this.rubberBandActive = true;
      const maxPull = vw * this.config.maxRubberBandRatio;
      const damping = Math.max(1, vw * this.config.rubberBandDampingRatio);
      const dampedMag = absSameDir === 0 ? 0 : maxPull * (1 - Math.exp(-absSameDir / damping));
      const signed = this.lockedDirection === 'NEXT' ? -dampedMag : dampedMag;
      this.currentDragOffset = round2(signed);
      return this.currentDragOffset;
    }
    this.rubberBandActive = false;
    this.currentDragOffset = round2(Math.max(-vw, Math.min(vw, sameDirDx)));
    return this.currentDragOffset;
  }

  resolveRelease(
    finalDx: number,
    velocityPerSec: number,
    viewportWidth: number,
    hasPrev: boolean,
    hasNext: boolean
  ): PageTurnGestureDecision {
    if (this.lockedDirection === 'NONE') {
      return {
        lockedDirection: 'NONE',
        outcome: 'IGNORE',
        clampedDragOffset: 0,
        isRubberBand: false,
      };
    }
    const vw = Math.max(1, viewportWidth);
    const offset = this.updateDrag(finalDx, vw, hasPrev, hasNext);
    const targetExists = this.lockedDirection === 'NEXT' ? hasNext : hasPrev;
    if (!targetExists) {
      return {
        lockedDirection: this.lockedDirection,
        outcome: this.lockedDirection === 'NEXT' ? 'BOUNDARY_LAST_PAGE' : 'BOUNDARY_FIRST_PAGE',
        clampedDragOffset: offset,
        isRubberBand: true,
      };
    }
    const expectedSign = this.lockedDirection === 'NEXT' ? -1 : 1;
    const absOffset = Math.abs(offset);
    const pullBackAmount = Math.max(0, this.peakSameDirDx - absOffset);
    const sameDirVelocity = this.lockedDirection === 'NEXT' ? -velocityPerSec : velocityPerSec;
    const reverseVelocity = -sameDirVelocity;
    const reversedIntent =
      (this.lastMoveSign !== 0 &&
        this.lastMoveSign !== expectedSign &&
        pullBackAmount >= this.config.pullBackCancelDistance) ||
      reverseVelocity >= this.config.commitVelocityThreshold;

    const passDistance = absOffset >= vw * this.config.commitDistanceRatio;
    const passVelocity = absOffset > 0 && sameDirVelocity >= this.config.commitVelocityThreshold;
    let outcome: PageTurnGestureOutcome = 'CANCEL_SNAP_BACK';
    if (!reversedIntent && (passDistance || passVelocity)) {
      outcome = this.lockedDirection === 'NEXT' ? 'COMMIT_NEXT' : 'COMMIT_PREV';
    }
    return {
      lockedDirection: this.lockedDirection,
      outcome: outcome,
      clampedDragOffset: offset,
      isRubberBand: false,
    };
  }

  computeDurationMs(remainingDistance: number, viewportWidth: number): number {
    const vw = Math.max(1, viewportWidth);
    const ratio = Math.max(0, Math.min(1, Math.abs(remainingDistance) / vw));
    const raw = Math.round(this.config.maxAnimDurationMs * ratio);
    return Math.max(this.config.minAnimDurationMs, Math.min(this.config.maxAnimDurationMs, raw));
  }
}

export function evaluatePageTurnGestureStateless(
  viewportWidth: number,
  initialDx: number,
  initialDy: number,
  finalDx: number,
  velocityPerSec: number,
  hasPrev: boolean,
  hasNext: boolean,
  config: PageTurnPhysicsConfig = createDefaultPageTurnPhysicsConfig(),
  moveSteps: number[] = []
): PageTurnGestureDecision {
  const ctrl = new PageTurnPhysicsController(config);
  if (ctrl.tryLockDirection(initialDx, initialDy) === 'NONE') {
    return {
      lockedDirection: 'NONE',
      outcome: 'IGNORE',
      clampedDragOffset: 0,
      isRubberBand: false,
    };
  }
  for (let i = 0; i < moveSteps.length; i++) {
    ctrl.updateDrag(moveSteps[i], viewportWidth, hasPrev, hasNext);
  }
  return ctrl.resolveRelease(finalDx, velocityPerSec, viewportWidth, hasPrev, hasNext);
}

export function evaluateAbortAnimSettlement(
  isAnimating: boolean,
  pendingDirection: DragDirectionLock,
  currentPage: number,
  totalPages: number
): AbortAnimSettlement {
  if (!isAnimating) {
    return {
      settledPage: currentPage,
      committedPendingTurn: false,
      resetOffsetToZero: false,
    };
  }
  if (pendingDirection === 'NEXT' && currentPage + 1 < totalPages) {
    return {
      settledPage: currentPage + 1,
      committedPendingTurn: true,
      resetOffsetToZero: true,
    };
  }
  if (pendingDirection === 'PREV' && currentPage > 0) {
    return {
      settledPage: currentPage - 1,
      committedPendingTurn: true,
      resetOffsetToZero: true,
    };
  }
  return {
    settledPage: currentPage,
    committedPendingTurn: false,
    resetOffsetToZero: true,
  };
}

export function evaluateTapWithOverlay(
  hasOverlayOpen: boolean,
  wasDraggingPastSlop: boolean,
  tapXRatio: number
): ReaderTapAction {
  if (wasDraggingPastSlop) {
    return 'NONE';
  }
  if (hasOverlayOpen) {
    return 'DISMISS_OVERLAY';
  }
  if (tapXRatio < 0.3) {
    return 'PREV_PAGE';
  }
  if (tapXRatio > 0.7) {
    return 'NEXT_PAGE';
  }
  return 'TOGGLE_HUD';
}

export type GlobalBackAction =
  | 'DISMISS_DIALOG'
  | 'DISMISS_READER_OVERLAY'
  | 'EXIT_FOCUS_MODE'
  | 'CLOSE_READER'
  | 'SWITCH_TO_BOOKSHELF'
  | 'PROMPT_EXIT'
  | 'EXIT_APP';

export interface GlobalBackState {
  hasActiveDialog: boolean;
  hasReaderOverlay: boolean;
  isReaderOpen: boolean;
  isFocusMode: boolean;
  activeTab: string;
  nowMs: number;
  lastBackPressMs: number;
}

export interface GlobalBackDecision {
  action: GlobalBackAction;
  intercepted: boolean;
}

/**
 * Unified 5-level global back navigation coordinator aligned with
 * `shared/test-vectors/reader_interaction.vectors.json`.
 */
export class GlobalBackCoordinator {
  private readonly exitConfirmWindowMs: number;
  private lastRootBackPressMs: number = 0;

  constructor(exitConfirmWindowMs: number = 2000) {
    this.exitConfirmWindowMs = exitConfirmWindowMs;
  }

  evaluate(state: GlobalBackState): GlobalBackDecision {
    if (state.hasActiveDialog) {
      return { action: 'DISMISS_DIALOG', intercepted: true };
    }
    if (state.hasReaderOverlay) {
      return { action: 'DISMISS_READER_OVERLAY', intercepted: true };
    }
    if (state.isReaderOpen) {
      if (state.isFocusMode) {
        return { action: 'EXIT_FOCUS_MODE', intercepted: true };
      }
      return { action: 'CLOSE_READER', intercepted: true };
    }
    if (state.activeTab !== 'BOOKSHELF') {
      return { action: 'SWITCH_TO_BOOKSHELF', intercepted: true };
    }
    if (state.lastBackPressMs > 0 && state.nowMs - state.lastBackPressMs <= this.exitConfirmWindowMs) {
      return { action: 'EXIT_APP', intercepted: false };
    }
    return { action: 'PROMPT_EXIT', intercepted: true };
  }

  handleBackPress(
    hasActiveDialog: boolean,
    hasReaderOverlay: boolean,
    isReaderOpen: boolean,
    isFocusMode: boolean,
    activeTab: string,
    nowMs: number = Date.now()
  ): GlobalBackDecision {
    const decision = this.evaluate({
      hasActiveDialog,
      hasReaderOverlay,
      isReaderOpen,
      isFocusMode,
      activeTab,
      nowMs,
      lastBackPressMs: this.lastRootBackPressMs,
    });
    this.lastRootBackPressMs = decision.action === 'PROMPT_EXIT' ? nowMs : 0;
    return decision;
  }
}
