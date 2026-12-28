import {
  AbortAnimSettlement,
  DragDirectionLock,
  PageTurnGestureOutcome,
  PageTurnPhysicsController,
  ReaderTapAction,
  evaluateAbortAnimSettlement,
  evaluateTapWithOverlay,
} from './ReaderInteractionControllers';
import { ReaderPageTurnMode } from '../model/PersistenceModels';

export type PageDirection = 'NONE' | 'PREV' | 'NEXT';
export type SlotShiftDirection = 'NONE' | 'PREV' | 'NEXT';
export type ScrollBoundaryHit = 'NONE' | 'FIRST_PAGE' | 'LAST_PAGE';

export const SLOT_PREV: number = 0;
export const SLOT_CURRENT: number = 1;
export const SLOT_NEXT: number = 2;

export interface SimulationCurlGeometry {
  creaseX: number;
  flapWidth: number;
  foldTopX: number;
  foldBottomX: number;
  backLeftTop: number;
  backLeftBottom: number;
  frontCtrlX: number;
  backCtrlX: number;
  castShadowWidth: number;
  isCurlVisible: boolean;
}

export interface ScrollStepResult {
  slotShift: SlotShiftDirection;
  settledOffsetY: number;
  boundary: ScrollBoundaryHit;
}

function clampNumber(v: number, minV: number, maxV: number): number {
  return Math.min(maxV, Math.max(minV, v));
}

function round2Number(v: number): number {
  return Math.round(v * 100) / 100;
}

export function computeSimulationCurlGeometry(
  viewWidth: number,
  viewHeight: number,
  rawCreaseX: number | null,
  touchY: number | null
): SimulationCurlGeometry {
  const w = Number.isFinite(viewWidth) && viewWidth > 1 ? viewWidth : 1;
  const h = Number.isFinite(viewHeight) && viewHeight > 1 ? viewHeight : 1;
  const creaseX =
    rawCreaseX !== null && Number.isFinite(rawCreaseX) ? clampNumber(rawCreaseX, 0, w) : w;
  const safeTouchY =
    touchY !== null && Number.isFinite(touchY) ? clampNumber(touchY, 0, h) : h * 0.5;
  const normTouchY = (safeTouchY - h * 0.5) / (h * 0.5);

  const flapWidth = clampNumber(
    Math.min(w * 0.28, Math.min(creaseX, w - creaseX) * 0.9 + 26),
    0,
    w * 0.35
  );
  const tiltOffset = clampNumber(
    normTouchY * flapWidth * 0.14,
    -flapWidth * 0.16,
    flapWidth * 0.16
  );
  const foldTopX = clampNumber(creaseX - flapWidth * 0.14 + tiltOffset, 0, w);
  const foldBottomX = clampNumber(creaseX - tiltOffset * 0.5, 0, w);
  const isCurlVisible = flapWidth > 2 && creaseX > 2 && creaseX < w - 2;
  const backLeftTop = clampNumber(foldTopX - flapWidth, 0, foldTopX);
  const backLeftBottom = clampNumber(foldBottomX - flapWidth * 0.86, 0, foldBottomX);
  const frontCtrlX = clampNumber((foldTopX + foldBottomX) * 0.5 + flapWidth * 0.08, 0, w);
  const backCtrlX = clampNumber((backLeftTop + backLeftBottom) * 0.5 - flapWidth * 0.06, 0, w);
  const castShadowWidth = clampNumber(
    flapWidth * 0.85,
    16,
    Math.min(96, Math.max(16, w - creaseX))
  );

  return {
    creaseX: round2Number(creaseX),
    flapWidth: round2Number(flapWidth),
    foldTopX: round2Number(foldTopX),
    foldBottomX: round2Number(foldBottomX),
    backLeftTop: round2Number(backLeftTop),
    backLeftBottom: round2Number(backLeftBottom),
    frontCtrlX: round2Number(frontCtrlX),
    backCtrlX: round2Number(backCtrlX),
    castShadowWidth: round2Number(castShadowWidth),
    isCurlVisible: isCurlVisible,
  };
}

export function evaluateScrollStep(
  viewportHeight: number,
  currentScrollOffsetY: number,
  deltaY: number,
  hasPrev: boolean,
  hasNext: boolean
): ScrollStepResult {
  const vh = Number.isFinite(viewportHeight) && viewportHeight > 1 ? viewportHeight : 1;
  const safeOffset = Number.isFinite(currentScrollOffsetY) ? currentScrollOffsetY : 0;
  const safeDelta = Number.isFinite(deltaY) ? deltaY : 0;
  const rawNext = safeOffset + safeDelta;

  if (!hasPrev && rawNext > 0) {
    const maxPull = vh * 0.16;
    const damping = Math.max(1, vh * 0.42);
    const damped = maxPull * (1 - Math.exp(-rawNext / damping));
    return {
      slotShift: 'NONE',
      settledOffsetY: round2Number(damped),
      boundary: 'FIRST_PAGE',
    };
  }
  if (!hasNext && rawNext < 0) {
    const maxPull = vh * 0.16;
    const damping = Math.max(1, vh * 0.42);
    const damped = maxPull * (1 - Math.exp(-Math.abs(rawNext) / damping));
    return {
      slotShift: 'NONE',
      settledOffsetY: round2Number(-damped),
      boundary: 'LAST_PAGE',
    };
  }
  if (rawNext <= -vh && hasNext) {
    return {
      slotShift: 'NEXT',
      settledOffsetY: round2Number(rawNext + vh),
      boundary: 'NONE',
    };
  }
  if (rawNext >= vh && hasPrev) {
    return {
      slotShift: 'PREV',
      settledOffsetY: round2Number(rawNext - vh),
      boundary: 'NONE',
    };
  }
  return {
    slotShift: 'NONE',
    settledOffsetY: round2Number(clampNumber(rawNext, -vh, vh)),
    boundary: 'NONE',
  };
}

export interface OffscreenSlotHolder<T> {
  buffer: T | null;
  contentKey: string | null;
  widthPx: number;
  heightPx: number;
  dirty: boolean;
}

/**
 * Fixed 3-slot offscreen buffer pool (`prev`, `current`, `next`) rotating buffer references
 * across page turns so only the newly exposed slot re-renders.
 */
export class ThreeSlotBufferPool<T> {
  private readonly slots: OffscreenSlotHolder<T>[];
  private readonly createBuffer: (widthPx: number, heightPx: number) => T;
  private readonly destroyBuffer: (buf: T) => void;
  private readonly renderToBuffer: (buf: T, key: string, widthPx: number, heightPx: number) => T | null;

  bufferAllocations: number = 0;
  totalRenders: number = 0;

  constructor(
    createBuffer: (widthPx: number, heightPx: number) => T,
    destroyBuffer: (buf: T) => void,
    renderToBuffer: (buf: T, key: string, widthPx: number, heightPx: number) => T | null
  ) {
    this.createBuffer = createBuffer;
    this.destroyBuffer = destroyBuffer;
    this.renderToBuffer = renderToBuffer;
    this.slots = [
      { buffer: null, contentKey: null, widthPx: 0, heightPx: 0, dirty: true },
      { buffer: null, contentKey: null, widthPx: 0, heightPx: 0, dirty: true },
      { buffer: null, contentKey: null, widthPx: 0, heightPx: 0, dirty: true },
    ];
  }

  getSlotKey(slotIndex: number): string | null {
    return this.slots[slotIndex].contentKey;
  }

  getSlotBuffer(slotIndex: number): T | null {
    return this.slots[slotIndex].buffer;
  }

  invalidateAll(): void {
    for (let i = 0; i < this.slots.length; i++) {
      this.slots[i].dirty = true;
    }
  }

  ensureSlots(
    prevKey: string | null,
    currentKey: string | null,
    nextKey: string | null,
    widthPx: number,
    heightPx: number
  ): void {
    if (widthPx <= 0 || heightPx <= 0) {
      return;
    }
    this.ensureSingleSlot(SLOT_PREV, prevKey, widthPx, heightPx);
    this.ensureSingleSlot(SLOT_CURRENT, currentKey, widthPx, heightPx);
    this.ensureSingleSlot(SLOT_NEXT, nextKey, widthPx, heightPx);
  }

  rotateNext(newNextKey: string | null, widthPx: number, heightPx: number): void {
    const recycledPrev = this.slots[SLOT_PREV];
    this.slots[SLOT_PREV] = this.slots[SLOT_CURRENT];
    this.slots[SLOT_CURRENT] = this.slots[SLOT_NEXT];
    recycledPrev.contentKey = null;
    recycledPrev.dirty = true;
    this.slots[SLOT_NEXT] = recycledPrev;
    if (widthPx > 0 && heightPx > 0) {
      this.ensureSingleSlot(SLOT_NEXT, newNextKey, widthPx, heightPx);
    }
  }

  rotatePrev(newPrevKey: string | null, widthPx: number, heightPx: number): void {
    const recycledNext = this.slots[SLOT_NEXT];
    this.slots[SLOT_NEXT] = this.slots[SLOT_CURRENT];
    this.slots[SLOT_CURRENT] = this.slots[SLOT_PREV];
    recycledNext.contentKey = null;
    recycledNext.dirty = true;
    this.slots[SLOT_PREV] = recycledNext;
    if (widthPx > 0 && heightPx > 0) {
      this.ensureSingleSlot(SLOT_PREV, newPrevKey, widthPx, heightPx);
    }
  }

  releaseAll(): void {
    for (let i = 0; i < this.slots.length; i++) {
      const s = this.slots[i];
      if (s.buffer !== null) {
        this.destroyBuffer(s.buffer);
      }
      s.buffer = null;
      s.contentKey = null;
      s.widthPx = 0;
      s.heightPx = 0;
      s.dirty = true;
    }
  }

  private ensureSingleSlot(
    slotIndex: number,
    key: string | null,
    widthPx: number,
    heightPx: number
  ): void {
    const slot = this.slots[slotIndex];
    if (key === null) {
      slot.contentKey = null;
      slot.dirty = true;
      return;
    }
    const sizeChanged =
      slot.buffer === null || slot.widthPx !== widthPx || slot.heightPx !== heightPx;
    if (sizeChanged) {
      if (slot.buffer !== null) {
        this.destroyBuffer(slot.buffer);
      }
      slot.buffer = this.createBuffer(widthPx, heightPx);
      slot.widthPx = widthPx;
      slot.heightPx = heightPx;
      slot.dirty = true;
      this.bufferAllocations += 1;
    }
    if (slot.dirty || slot.contentKey !== key) {
      const buf = slot.buffer;
      if (buf !== null) {
        const rendered: T | null = this.renderToBuffer(buf, key, widthPx, heightPx);
        if (rendered !== null) {
          if (rendered !== buf) {
            this.destroyBuffer(buf);
          }
          slot.buffer = rendered;
        }
        slot.contentKey = key;
        slot.dirty = false;
        this.totalRenders += 1;
      }
    }
  }
}

export interface PageDelegateDragFrame {
  direction: PageDirection;
  visualOffsetPx: number;
  isRubberBand: boolean;
  scrollSlotShift: SlotShiftDirection;
  boundaryHit: ScrollBoundaryHit;
}

export interface PageDelegateReleaseDecision {
  direction: PageDirection;
  outcome: PageTurnGestureOutcome;
  targetOffsetPx: number;
  durationMs: number;
  isRubberBand: boolean;
}

export interface PageTurnLayerPlan {
  modeWireValue: ReaderPageTurnMode;
  bottomSlot: number;
  topSlot: number;
  bottomOffsetX: number;
  topOffsetX: number;
  shadowEdgeX: number;
  shadowToRight: boolean;
  turningNext: boolean;
}

export function resolvePageTurnLayerPlan(
  modeWireValue: ReaderPageTurnMode | string,
  viewportWidth: number,
  dragOffsetPx: number,
  lockedDirection: DragDirectionLock = 'NONE'
): PageTurnLayerPlan {
  const w = Number.isFinite(viewportWidth) && viewportWidth > 1 ? viewportWidth : 1;
  const safeDx = Number.isFinite(dragOffsetPx) ? dragOffsetPx : 0;
  const turningNext =
    lockedDirection === 'NEXT' || (lockedDirection === 'NONE' && safeDx < 0);
  const clampedDx = turningNext ? clampNumber(safeDx, -w, 0) : clampNumber(safeDx, 0, w);
  const normalized = modeWireValue.toLowerCase();

  if (normalized === 'simulation') {
    const edge = turningNext ? clampNumber(w + clampedDx, 0, w) : clampNumber(clampedDx, 0, w);
    return {
      modeWireValue: 'simulation',
      bottomSlot: turningNext ? SLOT_NEXT : SLOT_CURRENT,
      topSlot: turningNext ? SLOT_CURRENT : SLOT_PREV,
      bottomOffsetX: 0,
      topOffsetX: 0,
      shadowEdgeX: round2Number(edge),
      shadowToRight: true,
      turningNext: turningNext,
    };
  }

  // Coplanar zero-gap slide (legacy 'cover' also migrates to 'slide')
  if (turningNext) {
    const seam = clampNumber(w + clampedDx, 0, w);
    return {
      modeWireValue: 'slide',
      bottomSlot: SLOT_NEXT,
      topSlot: SLOT_CURRENT,
      bottomOffsetX: round2Number(seam),
      topOffsetX: round2Number(clampedDx),
      shadowEdgeX: round2Number(seam),
      shadowToRight: false,
      turningNext: true,
    };
  }
  const seam = clampNumber(clampedDx, 0, w);
  return {
    modeWireValue: 'slide',
    bottomSlot: SLOT_CURRENT,
    topSlot: SLOT_PREV,
    bottomOffsetX: round2Number(seam),
    topOffsetX: round2Number(seam - w),
    shadowEdgeX: round2Number(seam),
    shadowToRight: true,
    turningNext: false,
  };
}

export function lockToPageDirection(lock: DragDirectionLock): PageDirection {
  if (lock === 'NEXT') {
    return 'NEXT';
  }
  if (lock === 'PREV') {
    return 'PREV';
  }
  return 'NONE';
}

export class PageDelegate {
  readonly modeWireValue: ReaderPageTurnMode;
  readonly isVerticalScroll: boolean;
  protected readonly physics: PageTurnPhysicsController;
  protected lockedHorizontalDirection: DragDirectionLock = 'NONE';
  protected verticalLocked: boolean = false;
  protected currentTouchX: number = 0;
  protected currentTouchY: number = 0;
  protected currentOffsetPx: number = 0;

  constructor(
    modeWireValue: ReaderPageTurnMode,
    isVerticalScroll: boolean,
    physics: PageTurnPhysicsController = new PageTurnPhysicsController()
  ) {
    this.modeWireValue = modeWireValue;
    this.isVerticalScroll = isVerticalScroll;
    this.physics = physics;
  }

  reset(): void {
    this.physics.reset();
    this.lockedHorizontalDirection = 'NONE';
    this.verticalLocked = false;
    this.currentOffsetPx = 0;
  }

  onTouchDown(x: number, y: number): void {
    this.reset();
    this.currentTouchX = x;
    this.currentTouchY = y;
  }

  tryLockHorizontal(dx: number, dy: number): PageDirection {
    const lock = this.physics.tryLockDirection(dx, dy);
    this.lockedHorizontalDirection = lock;
    return lockToPageDirection(lock);
  }

  getTouchY(): number {
    return this.currentTouchY;
  }

  getLockedDirection(): DragDirectionLock {
    return this.lockedHorizontalDirection;
  }

  isBoundaryRubberBand(): boolean {
    return this.physics.isBoundaryRubberBand();
  }

  onTouchMove(
    rawDx: number,
    rawDy: number,
    touchX: number,
    touchY: number,
    viewportWidth: number,
    _viewportHeight: number,
    hasPrev: boolean,
    hasNext: boolean
  ): PageDelegateDragFrame {
    this.currentTouchX = touchX;
    this.currentTouchY = touchY;
    if (this.lockedHorizontalDirection === 'NONE') {
      this.tryLockHorizontal(rawDx, rawDy);
    }
    if (this.lockedHorizontalDirection === 'NONE') {
      return {
        direction: 'NONE',
        visualOffsetPx: 0,
        isRubberBand: false,
        scrollSlotShift: 'NONE',
        boundaryHit: 'NONE',
      };
    }
    const visual = this.physics.updateDrag(rawDx, viewportWidth, hasPrev, hasNext);
    this.currentOffsetPx = visual;
    return {
      direction: lockToPageDirection(this.lockedHorizontalDirection),
      visualOffsetPx: visual,
      isRubberBand: this.physics.isBoundaryRubberBand(),
      scrollSlotShift: 'NONE',
      boundaryHit: 'NONE',
    };
  }

  onTouchUp(
    finalDx: number,
    _finalDy: number,
    velocityXPerSec: number,
    _velocityYPerSec: number,
    viewportWidth: number,
    _viewportHeight: number,
    hasPrev: boolean,
    hasNext: boolean
  ): PageDelegateReleaseDecision {
    const vw = Math.max(1, viewportWidth);
    const decision = this.physics.resolveRelease(finalDx, velocityXPerSec, vw, hasPrev, hasNext);
    if (decision.outcome === 'COMMIT_NEXT') {
      return {
        direction: 'NEXT',
        outcome: 'COMMIT_NEXT',
        targetOffsetPx: -vw,
        durationMs: this.computeDurationMs(vw - Math.abs(this.currentOffsetPx), vw),
        isRubberBand: false,
      };
    }
    if (decision.outcome === 'COMMIT_PREV') {
      return {
        direction: 'PREV',
        outcome: 'COMMIT_PREV',
        targetOffsetPx: vw,
        durationMs: this.computeDurationMs(vw - Math.abs(this.currentOffsetPx), vw),
        isRubberBand: false,
      };
    }
    if (decision.outcome === 'BOUNDARY_FIRST_PAGE' || decision.outcome === 'BOUNDARY_LAST_PAGE') {
      return {
        direction: lockToPageDirection(decision.lockedDirection),
        outcome: decision.outcome,
        targetOffsetPx: 0,
        durationMs: this.computeDurationMs(Math.abs(decision.clampedDragOffset), vw),
        isRubberBand: true,
      };
    }
    if (decision.outcome === 'CANCEL_SNAP_BACK') {
      return {
        direction: lockToPageDirection(decision.lockedDirection),
        outcome: 'CANCEL_SNAP_BACK',
        targetOffsetPx: 0,
        durationMs: this.computeDurationMs(Math.abs(decision.clampedDragOffset), vw),
        isRubberBand: false,
      };
    }
    return {
      direction: 'NONE',
      outcome: 'IGNORE',
      targetOffsetPx: 0,
      durationMs: 0,
      isRubberBand: false,
    };
  }

  computeDurationMs(remainingDistancePx: number, viewportSpanPx: number): number {
    return this.physics.computeDurationMs(remainingDistancePx, viewportSpanPx);
  }

  onTapZone(
    tapXRatio: number,
    _tapYRatio: number,
    hasOverlayOpen: boolean,
    wasDraggingPastSlop: boolean
  ): ReaderTapAction {
    return evaluateTapWithOverlay(hasOverlayOpen, wasDraggingPastSlop, tapXRatio);
  }

  abortAnim(
    isAnimating: boolean,
    pendingDirection: DragDirectionLock,
    currentPage: number,
    totalPages: number
  ): AbortAnimSettlement {
    return evaluateAbortAnimSettlement(isAnimating, pendingDirection, currentPage, totalPages);
  }
}

export class CoverPageDelegate extends PageDelegate {
  constructor(physics: PageTurnPhysicsController = new PageTurnPhysicsController()) {
    super('slide', false, physics);
  }
}

export class SlidePageDelegate extends PageDelegate {
  constructor(physics: PageTurnPhysicsController = new PageTurnPhysicsController()) {
    super('slide', false, physics);
  }
}

export class SimulationPageDelegate extends PageDelegate {
  constructor(physics: PageTurnPhysicsController = new PageTurnPhysicsController()) {
    super('simulation', false, physics);
  }

  computeCurl(
    viewportWidth: number,
    viewportHeight: number,
    dragOffsetPx: number,
    turningNext: boolean
  ): SimulationCurlGeometry {
    const rawCrease = turningNext ? viewportWidth + dragOffsetPx : dragOffsetPx;
    return computeSimulationCurlGeometry(
      viewportWidth,
      viewportHeight,
      rawCrease,
      this.currentTouchY
    );
  }
}

export class NoAnimPageDelegate extends PageDelegate {
  constructor(physics: PageTurnPhysicsController = new PageTurnPhysicsController()) {
    super('none', false, physics);
  }

  override computeDurationMs(_remainingDistancePx: number, _viewportSpanPx: number): number {
    return 0;
  }

  override onTouchMove(
    rawDx: number,
    rawDy: number,
    touchX: number,
    touchY: number,
    viewportWidth: number,
    viewportHeight: number,
    hasPrev: boolean,
    hasNext: boolean
  ): PageDelegateDragFrame {
    const frame = super.onTouchMove(
      rawDx,
      rawDy,
      touchX,
      touchY,
      viewportWidth,
      viewportHeight,
      hasPrev,
      hasNext
    );
    return {
      direction: frame.direction,
      visualOffsetPx: 0,
      isRubberBand: frame.isRubberBand,
      scrollSlotShift: frame.scrollSlotShift,
      boundaryHit: frame.boundaryHit,
    };
  }
}

export class ScrollPageDelegate extends PageDelegate {
  scrollOffsetY: number = 0;
  private lastTouchY: number = 0;
  activeBoundary: ScrollBoundaryHit = 'NONE';

  constructor(physics: PageTurnPhysicsController = new PageTurnPhysicsController()) {
    super('scroll', true, physics);
  }

  setScrollOffset(offsetY: number): void {
    this.scrollOffsetY = Number.isFinite(offsetY) ? offsetY : 0;
  }

  override onTouchDown(x: number, y: number): void {
    super.onTouchDown(x, y);
    this.lastTouchY = y;
    this.activeBoundary = 'NONE';
  }

  override onTouchMove(
    rawDx: number,
    rawDy: number,
    touchX: number,
    touchY: number,
    _viewportWidth: number,
    viewportHeight: number,
    hasPrev: boolean,
    hasNext: boolean
  ): PageDelegateDragFrame {
    this.currentTouchX = touchX;
    this.currentTouchY = touchY;
    if (
      !this.verticalLocked &&
      Math.abs(rawDy) >= this.physics.config.touchSlop &&
      Math.abs(rawDy) >= Math.abs(rawDx) * 0.75
    ) {
      this.verticalLocked = true;
      this.lastTouchY = touchY;
      return {
        direction: 'NONE',
        visualOffsetPx: this.scrollOffsetY,
        isRubberBand: false,
        scrollSlotShift: 'NONE',
        boundaryHit: 'NONE',
      };
    }
    if (!this.verticalLocked) {
      return {
        direction: 'NONE',
        visualOffsetPx: this.scrollOffsetY,
        isRubberBand: false,
        scrollSlotShift: 'NONE',
        boundaryHit: 'NONE',
      };
    }
    const stepDelta = touchY - this.lastTouchY;
    this.lastTouchY = touchY;
    const step = evaluateScrollStep(
      viewportHeight,
      this.scrollOffsetY,
      stepDelta,
      hasPrev,
      hasNext
    );
    this.scrollOffsetY = step.settledOffsetY;
    this.activeBoundary = step.boundary;
    let dir: PageDirection = 'NONE';
    if (step.slotShift === 'NEXT' || (step.slotShift === 'NONE' && this.scrollOffsetY < 0)) {
      dir = 'NEXT';
    } else if (step.slotShift === 'PREV' || (step.slotShift === 'NONE' && this.scrollOffsetY > 0)) {
      dir = 'PREV';
    }
    return {
      direction: dir,
      visualOffsetPx: this.scrollOffsetY,
      isRubberBand: step.boundary !== 'NONE',
      scrollSlotShift: step.slotShift,
      boundaryHit: step.boundary,
    };
  }

  override onTouchUp(
    _finalDx: number,
    _finalDy: number,
    _velocityXPerSec: number,
    velocityYPerSec: number,
    _viewportWidth: number,
    viewportHeight: number,
    hasPrev: boolean,
    hasNext: boolean
  ): PageDelegateReleaseDecision {
    if (!this.verticalLocked) {
      return {
        direction: 'NONE',
        outcome: 'IGNORE',
        targetOffsetPx: this.scrollOffsetY,
        durationMs: 0,
        isRubberBand: false,
      };
    }
    this.verticalLocked = false;
    const vh = Math.max(1, viewportHeight);
    if (this.activeBoundary !== 'NONE') {
      return {
        direction: 'NONE',
        outcome: this.activeBoundary === 'FIRST_PAGE' ? 'BOUNDARY_FIRST_PAGE' : 'BOUNDARY_LAST_PAGE',
        targetOffsetPx: 0,
        durationMs: this.computeDurationMs(Math.abs(this.scrollOffsetY), vh),
        isRubberBand: true,
      };
    }
    const flingDelta = clampNumber(velocityYPerSec * 0.22, -vh * 0.85, vh * 0.85);
    const projected = this.scrollOffsetY + flingDelta;
    let clampedTarget = projected;
    if (!hasPrev && projected > 0) {
      clampedTarget = 0;
    } else if (!hasNext && projected < 0) {
      clampedTarget = 0;
    }
    const dur =
      Math.abs(flingDelta) < 6
        ? 0
        : this.computeDurationMs(Math.abs(clampedTarget - this.scrollOffsetY), vh);
    return {
      direction: clampedTarget < this.scrollOffsetY ? 'NEXT' : 'PREV',
      outcome: 'CANCEL_SNAP_BACK',
      targetOffsetPx: round2Number(clampedTarget),
      durationMs: dur,
      isRubberBand: false,
    };
  }

  override onTapZone(
    tapXRatio: number,
    tapYRatio: number,
    hasOverlayOpen: boolean,
    wasDraggingPastSlop: boolean
  ): ReaderTapAction {
    if (wasDraggingPastSlop) {
      return 'NONE';
    }
    if (hasOverlayOpen) {
      return 'DISMISS_OVERLAY';
    }
    if (tapYRatio < 0.25 || tapXRatio < 0.30) {
      return 'PREV_PAGE';
    }
    if (tapYRatio > 0.75 || tapXRatio > 0.70) {
      return 'NEXT_PAGE';
    }
    return 'TOGGLE_HUD';
  }
}

export function createPageDelegate(
  mode: ReaderPageTurnMode | string,
  physics: PageTurnPhysicsController = new PageTurnPhysicsController()
): PageDelegate {
  if (mode === 'simulation') {
    return new SimulationPageDelegate(physics);
  }
  if (mode === 'scroll') {
    return new ScrollPageDelegate(physics);
  }
  if (mode === 'none') {
    return new NoAnimPageDelegate(physics);
  }
  return new SlidePageDelegate(physics);
}
