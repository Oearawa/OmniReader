import { bundleManager } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { applyAuditPreferredOrientation } from '../common/WindowSystemBarHelper';

const AUDIT_DOMAIN: number = 0x0000;
const AUDIT_TAG: string = 'OMNI_AUDIT_JSON';

export const AUDIT_JUMP_SEQ_KEY: string = 'omni_audit_jump_seq';
export const AUDIT_SCRUB_SEQ_KEY: string = 'omni_audit_scrub_seq';
export const AUDIT_DRAG_PATH_SEQ_KEY: string = 'omni_audit_drag_path_seq';

export const AUDIT_FLAG_SNAPSHOT_HIT: number = 1;
export const AUDIT_FLAG_SNAPSHOT_MISS_UNDERLAY: number = 2;
export const AUDIT_FLAG_FALLBACK_INSTANT_CUT: number = 4;
export const AUDIT_FLAG_CURR_HIDDEN: number = 8;
export const AUDIT_FLAG_MODE_MISMATCH: number = 16;

export interface AuditStateMeta {
  ready: boolean;
  platform: string;
  book: string;
  chapter: number;
  pageIndex: number;
  totalPages: number;
  charOffset: number;
  columnCount: number;
  mode: string;
  theme: string;
  viewport: string;
  safeArea: string;
}

export interface AuditJumpRequest {
  seq: number;
  book: string;
  chapter: number;
  charOffset: number;
  columnCount: number;
  mode: string;
  theme: string;
}

export interface AuditScrubState {
  seq: number;
  active: boolean;
  direction: string;
  progress: number;
  touchXRatio: number;
  touchYRatio: number;
}

export interface AuditDragPathRequest {
  seq: number;
  pointsX: number[];
  pointsY: number[];
  durationMs: number;
  release: boolean;
}

export type AuditCommandKind = 'jump' | 'scrub' | 'drag_path' | 'telemetry_reset' | 'telemetry_dump' | 'invalid';

export interface ParsedAuditCommand {
  kind: AuditCommandKind;
  jump: AuditJumpRequest | null;
  scrub: AuditScrubState | null;
  dragPath: AuditDragPathRequest | null;
  errorReason: string;
}

function escapeJsonStr(raw: string): string {
  let out = '';
  for (let i = 0; i < raw.length; i++) {
    const ch = raw.charAt(i);
    if (ch === '\\') {
      out += '\\\\';
    } else if (ch === '"') {
      out += '\\"';
    } else if (ch === '\n') {
      out += '\\n';
    } else if (ch === '\r') {
      out += '\\r';
    } else if (ch === '\t') {
      out += '\\t';
    } else {
      out += ch;
    }
  }
  return out;
}

function round2(v: number): number {
  return Math.round(v * 100) / 100;
}

function round3(v: number): number {
  return Math.round(v * 1000) / 1000;
}

export function createEmptyAuditMeta(): AuditStateMeta {
  return {
    ready: false,
    platform: 'harmony',
    book: '',
    chapter: 0,
    pageIndex: 0,
    totalPages: 1,
    charOffset: 0,
    columnCount: 1,
    mode: 'simulation',
    theme: 'sepia',
    viewport: '0x0',
    safeArea: '0,0,0,0',
  };
}

export function createIdleAuditScrub(seq: number = 0): AuditScrubState {
  return {
    seq,
    active: false,
    direction: 'next',
    progress: 0,
    touchXRatio: -1,
    touchYRatio: 0.5,
  };
}

export function computeAuditPercentile(sortedValues: number[], percentile: number): number {
  if (sortedValues.length === 0) {
    return 0;
  }
  const p = Math.max(0, Math.min(1, percentile));
  const idx = Math.max(0, Math.min(sortedValues.length - 1, Math.round((sortedValues.length - 1) * p)));
  return round2(sortedValues[idx]);
}

function zoneCodeFromYRatio(yRatio: number): number {
  if (yRatio < 1 / 3) {
    return 0;
  }
  if (yRatio > 2 / 3) {
    return 2;
  }
  return 1;
}

function zoneNameFromCode(code: number): string {
  if (code === 0) {
    return 'TOP';
  }
  if (code === 2) {
    return 'BOTTOM';
  }
  if (code === 1) {
    return 'MIDDLE';
  }
  return 'UNKNOWN';
}

function foldModeNameFromCode(code: number): string {
  if (code === 2) {
    return 'HORIZONTAL';
  }
  if (code === 1) {
    return 'CURL_SPINE';
  }
  if (code === 0) {
    return 'CURL_FREE';
  }
  return 'CONTINUOUS';
}

/**
 * Fixed-capacity pre-allocated ring buffer for zero-allocation frame telemetry.
 * Strictly zero object allocations, zero I/O, and zero hilog calls during `recordFrame`.
 */
export class AuditTelemetryRing {
  readonly capacity: number;
  private readonly vsyncDeltaMs: Float64Array;
  private readonly drawCostMs: Float64Array;
  private readonly renderDrawMs: Float64Array;
  private readonly progressArr: Float64Array;
  private readonly flagsArr: Int32Array;
  private readonly cornerYErrorArr: Float64Array;
  private readonly touchToRenderMsArr: Float64Array;
  private readonly cpTargets: number[] = [0.15, 0.50, 0.85];
  private readonly cpCaptured: boolean[] = [false, false, false];
  private readonly cpProgress: number[] = [0, 0, 0];
  private readonly cpStartZone: number[] = [-1, -1, -1];
  private readonly cpTouchZone: number[] = [-1, -1, -1];
  private readonly cpTouchX: number[] = [0, 0, 0];
  private readonly cpTouchY: number[] = [0, 0, 0];
  private readonly cpCornerX: number[] = [0, 0, 0];
  private readonly cpCornerY: number[] = [0, 0, 0];
  private readonly cpFoldMode: number[] = [-1, -1, -1];
  private activeFlag: boolean = false;
  private writeHead: number = 0;
  private frameCount: number = 0;
  private renderDrawHead: number = 0;
  private renderDrawCount: number = 0;
  private totalRenderDrawCount: number = 0;
  private vsyncTickCount: number = 0;
  private refreshRateHz: number = 120;
  private rasterCount: number = 0;
  private rasterMaxMs: number = 0;
  private rasterTotalMs: number = 0;
  private drawMaxMs: number = 0;
  private lastFrameMs: number = 0;
  private fallbackEventCount: number = 0;
  private modeMismatchEventCount: number = 0;
  private selfFlipCount: number = 0;
  private monotonicViolationCount: number = 0;
  private droppedAnimCount: number = 0;
  private staleSessionCallbackCount: number = 0;
  private maxReleaseJumpRatio: number = 0;
  private maxCancelSnapRatio: number = 0;
  private maxFirstDragJumpRatio: number = 0;

  private touchActive: boolean = false;
  private lastTouchXRatio: number = 0.5;
  private lastTouchYRatio: number = 0.5;
  private lastTouchTimeMs: number = 0;
  private dragStartZone: number = -1;
  private dragFrameCount: number = 0;
  private cornerYErrorHead: number = 0;
  private cornerYErrorCount: number = 0;
  private cornerYErrorMax: number = 0;
  private touchLatencyHead: number = 0;
  private touchLatencyCount: number = 0;
  private hasPrevCurlSample: boolean = false;
  private prevTouchZone: number = -1;
  private prevCornerXRatio: number = 0;
  private prevCornerYRatio: number = 0;
  private prevCurlProgress: number = 0;
  private prevFoldMode: number = -1;
  private maxCrossZoneCornerJumpRatio: number = 0;
  private maxCornerJumpSteadyProgressRatio: number = 0;
  private modeSwitchCount: number = 0;
  private horizontalOnlyFrameCount: number = 0;
  private continuousCurlFrameCount: number = 0;

  private dragStartSyncCount: number = 0;
  private dragStartSyncHitCount: number = 0;
  private dragStartSyncMaxMs: number = 0;
  private dragStartSyncTotalMs: number = 0;

  constructor(capacity: number = 512) {
    this.capacity = Math.max(16, capacity);
    this.vsyncDeltaMs = new Float64Array(this.capacity);
    this.drawCostMs = new Float64Array(this.capacity);
    this.renderDrawMs = new Float64Array(this.capacity);
    this.progressArr = new Float64Array(this.capacity);
    this.flagsArr = new Int32Array(this.capacity);
    this.cornerYErrorArr = new Float64Array(this.capacity);
    this.touchToRenderMsArr = new Float64Array(this.capacity);
  }

  isActive(): boolean {
    return this.activeFlag;
  }

  reset(): void {
    this.writeHead = 0;
    this.frameCount = 0;
    this.renderDrawHead = 0;
    this.renderDrawCount = 0;
    this.totalRenderDrawCount = 0;
    this.vsyncTickCount = 0;
    this.rasterCount = 0;
    this.rasterMaxMs = 0;
    this.rasterTotalMs = 0;
    this.drawMaxMs = 0;
    this.lastFrameMs = 0;
    this.fallbackEventCount = 0;
    this.modeMismatchEventCount = 0;
    this.selfFlipCount = 0;
    this.monotonicViolationCount = 0;
    this.droppedAnimCount = 0;
    this.staleSessionCallbackCount = 0;
    this.maxReleaseJumpRatio = 0;
    this.maxCancelSnapRatio = 0;
    this.maxFirstDragJumpRatio = 0;
    this.touchActive = false;
    this.lastTouchXRatio = 0.5;
    this.lastTouchYRatio = 0.5;
    this.lastTouchTimeMs = 0;
    this.dragStartZone = -1;
    this.dragFrameCount = 0;
    this.cornerYErrorHead = 0;
    this.cornerYErrorCount = 0;
    this.cornerYErrorMax = 0;
    this.touchLatencyHead = 0;
    this.touchLatencyCount = 0;
    this.hasPrevCurlSample = false;
    this.prevTouchZone = -1;
    this.prevCornerXRatio = 0;
    this.prevCornerYRatio = 0;
    this.prevCurlProgress = 0;
    this.prevFoldMode = -1;
    this.maxCrossZoneCornerJumpRatio = 0;
    this.maxCornerJumpSteadyProgressRatio = 0;
    this.modeSwitchCount = 0;
    this.horizontalOnlyFrameCount = 0;
    this.continuousCurlFrameCount = 0;
    this.dragStartSyncCount = 0;
    this.dragStartSyncHitCount = 0;
    this.dragStartSyncMaxMs = 0;
    this.dragStartSyncTotalMs = 0;
    for (let i = 0; i < 3; i++) {
      this.cpCaptured[i] = false;
      this.cpProgress[i] = 0;
      this.cpStartZone[i] = -1;
      this.cpTouchZone[i] = -1;
      this.cpTouchX[i] = 0;
      this.cpTouchY[i] = 0;
      this.cpCornerX[i] = 0;
      this.cpCornerY[i] = 0;
      this.cpFoldMode[i] = -1;
    }
    this.activeFlag = true;
  }

  setRefreshRateHz(hz: number): void {
    if (Number.isFinite(hz) && hz >= 30 && hz <= 240) {
      this.refreshRateHz = hz;
    }
  }

  beginTouchDrag(startXRatio: number, startYRatio: number, nowMs: number): void {
    if (!this.activeFlag) {
      return;
    }
    const x = Number.isFinite(startXRatio) ? Math.max(0, Math.min(1, startXRatio)) : 0.5;
    const y = Number.isFinite(startYRatio) ? Math.max(0, Math.min(1, startYRatio)) : 0.5;
    this.touchActive = true;
    this.lastTouchXRatio = x;
    this.lastTouchYRatio = y;
    this.lastTouchTimeMs = nowMs;
    this.dragStartZone = zoneCodeFromYRatio(y);
    this.hasPrevCurlSample = false;
    this.prevTouchZone = this.dragStartZone;
    this.prevFoldMode = -1;
  }

  recordTouchSample(touchXRatio: number, touchYRatio: number, nowMs: number): void {
    if (!this.activeFlag) {
      return;
    }
    const x = Number.isFinite(touchXRatio) ? Math.max(0, Math.min(1, touchXRatio)) : this.lastTouchXRatio;
    const y = Number.isFinite(touchYRatio) ? Math.max(0, Math.min(1, touchYRatio)) : this.lastTouchYRatio;
    this.touchActive = true;
    this.lastTouchXRatio = x;
    this.lastTouchYRatio = y;
    this.lastTouchTimeMs = nowMs;
    if (this.dragStartZone < 0) {
      this.dragStartZone = zoneCodeFromYRatio(y);
    }
  }

  endTouchDrag(): void {
    this.touchActive = false;
    this.hasPrevCurlSample = false;
  }

  recordDragStartSync(costMs: number, cacheHit: boolean): void {
    if (!this.activeFlag) {
      return;
    }
    const safeMs = Number.isFinite(costMs) && costMs >= 0 ? costMs : 0;
    this.dragStartSyncCount += 1;
    if (cacheHit) {
      this.dragStartSyncHitCount += 1;
    }
    this.dragStartSyncTotalMs += safeMs;
    if (safeMs > this.dragStartSyncMaxMs) {
      this.dragStartSyncMaxMs = safeMs;
    }
  }

  recordCurlFrame(
    progress: number,
    cornerXRatio: number,
    cornerYRatio: number,
    foldModeCode: number,
    renderTimeMs: number,
  ): void {
    if (!this.activeFlag || !this.touchActive) {
      return;
    }
    if (!Number.isFinite(cornerXRatio) || !Number.isFinite(cornerYRatio)) {
      return;
    }
    const safeP = Number.isFinite(progress) ? Math.max(0, Math.min(1, progress)) : 0;
    this.dragFrameCount += 1;
    if (foldModeCode === 2) {
      this.horizontalOnlyFrameCount += 1;
    } else {
      this.continuousCurlFrameCount += 1;
    }
    const errY = Math.abs(this.lastTouchYRatio - cornerYRatio);
    this.cornerYErrorArr[this.cornerYErrorHead] = errY;
    this.cornerYErrorHead = (this.cornerYErrorHead + 1) % this.capacity;
    if (this.cornerYErrorCount < this.capacity) {
      this.cornerYErrorCount += 1;
    }
    if (errY > this.cornerYErrorMax) {
      this.cornerYErrorMax = errY;
    }
    if (this.lastTouchTimeMs > 0 && renderTimeMs >= this.lastTouchTimeMs) {
      const lat = Math.min(500, renderTimeMs - this.lastTouchTimeMs);
      this.touchToRenderMsArr[this.touchLatencyHead] = lat;
      this.touchLatencyHead = (this.touchLatencyHead + 1) % this.capacity;
      if (this.touchLatencyCount < this.capacity) {
        this.touchLatencyCount += 1;
      }
    }
    const curZone = zoneCodeFromYRatio(this.lastTouchYRatio);
    if (this.hasPrevCurlSample) {
      const jump = Math.hypot(cornerXRatio - this.prevCornerXRatio, cornerYRatio - this.prevCornerYRatio);
      if (curZone !== this.prevTouchZone && jump > this.maxCrossZoneCornerJumpRatio) {
        this.maxCrossZoneCornerJumpRatio = jump;
      }
      if (Math.abs(safeP - this.prevCurlProgress) < 0.05 && jump > this.maxCornerJumpSteadyProgressRatio) {
        this.maxCornerJumpSteadyProgressRatio = jump;
      }
      if (this.prevFoldMode >= 0 && foldModeCode !== this.prevFoldMode) {
        this.modeSwitchCount += 1;
      }
    }
    this.hasPrevCurlSample = true;
    this.prevTouchZone = curZone;
    this.prevCornerXRatio = cornerXRatio;
    this.prevCornerYRatio = cornerYRatio;
    this.prevCurlProgress = safeP;
    this.prevFoldMode = foldModeCode;

    for (let i = 0; i < 3; i++) {
      if (!this.cpCaptured[i] && safeP >= this.cpTargets[i]) {
        this.cpCaptured[i] = true;
        this.cpProgress[i] = safeP;
        this.cpStartZone[i] = this.dragStartZone;
        this.cpTouchZone[i] = curZone;
        this.cpTouchX[i] = this.lastTouchXRatio;
        this.cpTouchY[i] = this.lastTouchYRatio;
        this.cpCornerX[i] = cornerXRatio;
        this.cpCornerY[i] = cornerYRatio;
        this.cpFoldMode[i] = foldModeCode;
      }
    }
  }

  deactivate(): void {
    this.activeFlag = false;
    this.lastFrameMs = 0;
  }

  resetFrameClock(): void {
    this.lastFrameMs = 0;
  }

  recordFrameNow(nowMs: number, drawMs: number, progress: number, flags: number): void {
    if (!this.activeFlag) {
      return;
    }
    const deltaMs = this.lastFrameMs > 0 && nowMs > this.lastFrameMs ? nowMs - this.lastFrameMs : 0;
    this.lastFrameMs = nowMs;
    this.recordFrame(deltaMs, drawMs, progress, flags);
  }

  recordFrame(vsyncMs: number, drawMs: number, progress: number, flags: number): void {
    if (!this.activeFlag) {
      return;
    }
    const idx = this.writeHead;
    this.vsyncDeltaMs[idx] = Number.isFinite(vsyncMs) && vsyncMs >= 0 ? vsyncMs : 0;
    this.drawCostMs[idx] = Number.isFinite(drawMs) && drawMs >= 0 ? drawMs : 0;
    this.progressArr[idx] = Number.isFinite(progress) ? Math.max(0, Math.min(1, progress)) : 0;
    this.flagsArr[idx] = flags;
    this.writeHead = (idx + 1) % this.capacity;
    if (this.frameCount < this.capacity) {
      this.frameCount += 1;
    }
  }

  recordEventFlags(flags: number): void {
    if (!this.activeFlag) {
      return;
    }
    if ((flags & AUDIT_FLAG_FALLBACK_INSTANT_CUT) !== 0) {
      this.fallbackEventCount += 1;
    }
    if ((flags & AUDIT_FLAG_MODE_MISMATCH) !== 0) {
      this.modeMismatchEventCount += 1;
    }
  }

  recordSelfFlip(): void {
    if (this.activeFlag) {
      this.selfFlipCount += 1;
    }
  }

  recordMonotonicViolation(): void {
    if (this.activeFlag) {
      this.monotonicViolationCount += 1;
    }
  }

  recordDroppedAnim(): void {
    if (this.activeFlag) {
      this.droppedAnimCount += 1;
    }
  }

  recordStaleSessionCallback(): void {
    if (this.activeFlag) {
      this.staleSessionCallbackCount += 1;
    }
  }

  recordReleaseJumpRatio(ratio: number): void {
    if (this.activeFlag && Number.isFinite(ratio) && ratio > this.maxReleaseJumpRatio) {
      this.maxReleaseJumpRatio = ratio;
    }
  }

  recordCancelSnapRatio(ratio: number): void {
    if (this.activeFlag && Number.isFinite(ratio) && ratio > this.maxCancelSnapRatio) {
      this.maxCancelSnapRatio = ratio;
    }
  }

  recordFirstDragJumpRatio(ratio: number): void {
    if (this.activeFlag && Number.isFinite(ratio) && ratio > this.maxFirstDragJumpRatio) {
      this.maxFirstDragJumpRatio = ratio;
    }
  }

  recordRenderDraw(drawMs: number): void {
    if (!this.activeFlag) {
      return;
    }
    const safeMs = Number.isFinite(drawMs) && drawMs >= 0 ? drawMs : 0;
    this.renderDrawMs[this.renderDrawHead] = safeMs;
    this.renderDrawHead = (this.renderDrawHead + 1) % this.capacity;
    if (this.renderDrawCount < this.capacity) {
      this.renderDrawCount += 1;
    }
    this.totalRenderDrawCount += 1;
    if (safeMs > this.drawMaxMs) {
      this.drawMaxMs = safeMs;
    }
  }

  recordVsyncTick(): void {
    if (this.activeFlag) {
      this.vsyncTickCount += 1;
    }
  }

  recordRasterCost(costMs: number): void {
    if (!this.activeFlag) {
      return;
    }
    const safeMs = Number.isFinite(costMs) && costMs >= 0 ? costMs : 0;
    this.rasterCount += 1;
    this.rasterTotalMs += safeMs;
    if (safeMs > this.rasterMaxMs) {
      this.rasterMaxMs = safeMs;
    }
  }

  getFrameCount(): number {
    return this.frameCount;
  }

  dumpJson(meta: AuditStateMeta): string {
    const n = this.frameCount;
    const startIdx = n < this.capacity ? 0 : this.writeHead;
    const positiveDeltas: number[] = [];
    let sumDeltaMs = 0;
    let over83 = 0;
    let over167 = 0;
    const budgetMs = 1000 / Math.max(30, this.refreshRateHz);
    const budgetThreshold = budgetMs * 1.15;
    let overBudgetFrames = 0;
    let snapHits = 0;
    let snapMiss = 0;
    let fallbackCount = this.fallbackEventCount;
    let mismatchCount = this.modeMismatchEventCount;
    let currHiddenFrames = 0;

    for (let i = 0; i < n; i++) {
      const slot = (startIdx + i) % this.capacity;
      const dt = this.vsyncDeltaMs[slot];
      if (dt > 0) {
        positiveDeltas.push(dt);
        sumDeltaMs += dt;
        if (dt > 8.33) {
          over83 += 1;
        }
        if (dt > 16.67) {
          over167 += 1;
        }
        if (dt > budgetThreshold) {
          overBudgetFrames += 1;
        }
      }
      const fl = this.flagsArr[slot];
      if ((fl & AUDIT_FLAG_SNAPSHOT_HIT) !== 0) {
        snapHits += 1;
      }
      if ((fl & AUDIT_FLAG_SNAPSHOT_MISS_UNDERLAY) !== 0) {
        snapMiss += 1;
      }
      if ((fl & AUDIT_FLAG_FALLBACK_INSTANT_CUT) !== 0) {
        fallbackCount += 1;
      }
      if ((fl & AUDIT_FLAG_MODE_MISMATCH) !== 0) {
        mismatchCount += 1;
      }
      if ((fl & AUDIT_FLAG_CURR_HIDDEN) !== 0) {
        currHiddenFrames += 1;
      }
    }

    positiveDeltas.sort((a: number, b: number): number => a - b);
    const p50 = computeAuditPercentile(positiveDeltas, 0.50);
    const p95 = computeAuditPercentile(positiveDeltas, 0.95);
    const p99 = computeAuditPercentile(positiveDeltas, 0.99);
    const drawSamples: number[] = [];
    const drawN = this.renderDrawCount;
    const drawStart = drawN < this.capacity ? 0 : this.renderDrawHead;
    for (let i = 0; i < drawN; i++) {
      drawSamples.push(this.renderDrawMs[(drawStart + i) % this.capacity]);
    }
    drawSamples.sort((a: number, b: number): number => a - b);
    const drawP50 = computeAuditPercentile(drawSamples, 0.50);
    const drawP95 = computeAuditPercentile(drawSamples, 0.95);
    const drawP99 = computeAuditPercentile(drawSamples, 0.99);
    const drawVsyncRatio = this.vsyncTickCount > 0
      ? round3(this.totalRenderDrawCount / this.vsyncTickCount)
      : 0;
    const avgFps = positiveDeltas.length > 0 && sumDeltaMs > 0
      ? round2((positiveDeltas.length * 1000) / sumDeltaMs)
      : 0;
    const snapTotal = snapHits + snapMiss;
    const snapHitRate = snapTotal > 0 ? round3(snapHits / snapTotal) : 1;

    const errSamples: number[] = [];
    const errN = this.cornerYErrorCount;
    const errStart = errN < this.capacity ? 0 : this.cornerYErrorHead;
    for (let i = 0; i < errN; i++) {
      errSamples.push(this.cornerYErrorArr[(errStart + i) % this.capacity]);
    }
    errSamples.sort((a: number, b: number): number => a - b);
    const errP50 = errSamples.length > 0 ? round3(errSamples[Math.round((errSamples.length - 1) * 0.50)]) : 0;
    const errP95 = errSamples.length > 0 ? round3(errSamples[Math.round((errSamples.length - 1) * 0.95)]) : 0;

    const latSamples: number[] = [];
    const latN = this.touchLatencyCount;
    const latStart = latN < this.capacity ? 0 : this.touchLatencyHead;
    for (let i = 0; i < latN; i++) {
      latSamples.push(this.touchToRenderMsArr[(latStart + i) % this.capacity]);
    }
    latSamples.sort((a: number, b: number): number => a - b);
    const latP50 = computeAuditPercentile(latSamples, 0.50);
    const latP95 = computeAuditPercentile(latSamples, 0.95);

    const syncHitRate = this.dragStartSyncCount > 0 ? round3(this.dragStartSyncHitCount / this.dragStartSyncCount) : 1;
    const syncAvgMs = this.dragStartSyncCount > 0 ? round2(this.dragStartSyncTotalMs / this.dragStartSyncCount) : 0;

    const cpParts: string[] = [];
    for (let i = 0; i < 3; i++) {
      if (!this.cpCaptured[i]) {
        continue;
      }
      cpParts.push(
        `{` +
        `"targetProgress":${round2(this.cpTargets[i])},` +
        `"progress":${round3(this.cpProgress[i])},` +
        `"startZone":"${zoneNameFromCode(this.cpStartZone[i])}",` +
        `"touchZone":"${zoneNameFromCode(this.cpTouchZone[i])}",` +
        `"touchXRatio":${round3(this.cpTouchX[i])},` +
        `"touchYRatio":${round3(this.cpTouchY[i])},` +
        `"cornerXRatio":${round3(this.cpCornerX[i])},` +
        `"cornerYRatio":${round3(this.cpCornerY[i])},` +
        `"foldMode":"${foldModeNameFromCode(this.cpFoldMode[i])}"` +
        `}`,
      );
    }

    const curveParts: string[] = [];
    if (n > 0) {
      const samples = Math.min(24, n);
      for (let s = 0; s < samples; s++) {
        const offset = samples === 1 ? 0 : Math.floor((s * (n - 1)) / (samples - 1));
        const slot = (startIdx + offset) % this.capacity;
        curveParts.push(`${round3(this.progressArr[slot])}`);
      }
    }

    return `{` +
      `"platform":"${escapeJsonStr(meta.platform)}",` +
      `"ready":${meta.ready},` +
      `"book":"${escapeJsonStr(meta.book)}",` +
      `"columnCount":${meta.columnCount},` +
      `"mode":"${escapeJsonStr(meta.mode)}",` +
      `"theme":"${escapeJsonStr(meta.theme)}",` +
      `"viewport":"${escapeJsonStr(meta.viewport)}",` +
      `"safeArea":"${escapeJsonStr(meta.safeArea)}",` +
      `"chapter":${meta.chapter},` +
      `"pageIndex":${meta.pageIndex},` +
      `"totalPages":${meta.totalPages},` +
      `"charOffset":${meta.charOffset},` +
      `"frameCount":${n},` +
      `"avgFps":${avgFps},` +
      `"p50Ms":${p50},` +
      `"p95Ms":${p95},` +
      `"p99Ms":${p99},` +
      `"over8_3ms":${over83},` +
      `"over16_7ms":${over167},` +
      `"snapshotHitRate":${snapHitRate},` +
      `"fallbackCount":${fallbackCount},` +
      `"modeMismatchCount":${mismatchCount},` +
      `"currHiddenFrames":${currHiddenFrames},` +
      `"selfFlipCount":${this.selfFlipCount},` +
      `"monotonicViolationCount":${this.monotonicViolationCount},` +
      `"droppedAnimCount":${this.droppedAnimCount},` +
      `"staleSessionCallbackCount":${this.staleSessionCallbackCount},` +
      `"maxReleaseJumpRatio":${round3(this.maxReleaseJumpRatio)},` +
      `"maxCancelSnapRatio":${round3(this.maxCancelSnapRatio)},` +
      `"maxFirstDragJumpRatio":${round3(this.maxFirstDragJumpRatio)},` +
      `"drawP50Ms":${drawP50},` +
      `"drawP95Ms":${drawP95},` +
      `"drawP99Ms":${drawP99},` +
      `"drawMaxMs":${round2(this.drawMaxMs)},` +
      `"drawCount":${this.totalRenderDrawCount},` +
      `"vsyncCount":${this.vsyncTickCount},` +
      `"drawVsyncRatio":${drawVsyncRatio},` +
      `"rasterCount":${this.rasterCount},` +
      `"rasterMaxMs":${round2(this.rasterMaxMs)},` +
      `"rasterTotalMs":${round2(this.rasterTotalMs)},` +
      `"deformation":{` +
      `"dragFrameCount":${this.dragFrameCount},` +
      `"startZone":"${zoneNameFromCode(this.dragStartZone)}",` +
      `"cornerYErrorP50":${errP50},` +
      `"cornerYErrorP95":${errP95},` +
      `"cornerYErrorMax":${round3(this.cornerYErrorMax)},` +
      `"maxCrossZoneCornerJumpRatio":${round3(this.maxCrossZoneCornerJumpRatio)},` +
      `"maxCornerJumpSteadyProgressRatio":${round3(this.maxCornerJumpSteadyProgressRatio)},` +
      `"modeSwitchCount":${this.modeSwitchCount},` +
      `"horizontalOnlyFrameCount":${this.horizontalOnlyFrameCount},` +
      `"continuousCurlFrameCount":${this.continuousCurlFrameCount},` +
      `"touchToRenderP50Ms":${latP50},` +
      `"touchToRenderP95Ms":${latP95},` +
      `"checkpoints":[${cpParts.join(',')}]` +
      `},` +
      `"performance":{` +
      `"refreshRateHz":${round2(this.refreshRateHz)},` +
      `"frameBudgetMs":${round2(budgetMs)},` +
      `"overBudgetFrames":${overBudgetFrames},` +
      `"frameIntervalP50Ms":${p50},` +
      `"frameIntervalP95Ms":${p95},` +
      `"frameIntervalP99Ms":${p99},` +
      `"drawP50Ms":${drawP50},` +
      `"drawP95Ms":${drawP95},` +
      `"drawP99Ms":${drawP99},` +
      `"drawMaxMs":${round2(this.drawMaxMs)},` +
      `"dragStartSyncCount":${this.dragStartSyncCount},` +
      `"dragStartSyncHitRate":${syncHitRate},` +
      `"dragStartSyncMaxMs":${round2(this.dragStartSyncMaxMs)},` +
      `"dragStartSyncAvgMs":${syncAvgMs}` +
      `},` +
      `"progressCurve":[${curveParts.join(',')}]` +
      `}`;
  }
}

export function formatAuditStateJson(meta: AuditStateMeta): string {
  return `{` +
    `"ready":${meta.ready},` +
    `"platform":"${escapeJsonStr(meta.platform)}",` +
    `"book":"${escapeJsonStr(meta.book)}",` +
    `"chapter":${meta.chapter},` +
    `"pageIndex":${meta.pageIndex},` +
    `"totalPages":${meta.totalPages},` +
    `"charOffset":${meta.charOffset},` +
    `"columnCount":${meta.columnCount},` +
    `"mode":"${escapeJsonStr(meta.mode)}",` +
    `"theme":"${escapeJsonStr(meta.theme)}",` +
    `"viewport":"${escapeJsonStr(meta.viewport)}",` +
    `"safeArea":"${escapeJsonStr(meta.safeArea)}"` +
    `}`;
}

export function parseAuditCommandMap(
  cmdRaw: string,
  params: Map<string, string>,
  nextSeq: number,
): ParsedAuditCommand {
  const cmd = cmdRaw.trim().toLowerCase();
  if (cmd === 'jump') {
    const book = (params.get('book') ?? '').trim();
    const chParsed = Number.parseInt(params.get('chapter') ?? '-1', 10);
    const chapter = Number.isFinite(chParsed) && chParsed >= 0 ? chParsed : -1;
    const offParsed = Number.parseInt(params.get('charOffset') ?? '-1', 10);
    const charOffset = Number.isFinite(offParsed) && offParsed >= 0 ? offParsed : -1;
    const colParsed = Number.parseInt(params.get('columnCount') ?? '0', 10);
    const columnCount = colParsed === 1 || colParsed === 2 ? colParsed : 0;
    const modeRaw = (params.get('mode') ?? '').trim().toLowerCase();
    const mode = (modeRaw === 'simulation' || modeRaw === 'slide' || modeRaw === 'none' || modeRaw === 'scroll')
      ? modeRaw
      : '';
    const themeRaw = (params.get('theme') ?? '').trim().toLowerCase();
    const theme = (themeRaw === 'light' || themeRaw === 'sepia' || themeRaw === 'green' || themeRaw === 'dark')
      ? themeRaw
      : '';
    return {
      kind: 'jump',
      jump: { seq: nextSeq, book, chapter, charOffset, columnCount, mode, theme },
      scrub: null,
      dragPath: null,
      errorReason: '',
    };
  }
  if (cmd === 'scrub') {
    const activeRaw = (params.get('active') ?? '').trim().toLowerCase();
    const active = activeRaw === 'true' || activeRaw === '1';
    const dirRaw = (params.get('direction') ?? '').trim().toLowerCase();
    const direction = dirRaw === 'prev' ? 'prev' : 'next';
    const pParsed = Number.parseFloat(params.get('progress') ?? '0');
    const progress = Number.isFinite(pParsed) ? Math.max(0, Math.min(1, pParsed)) : 0;
    const txParsed = Number.parseFloat(params.get('touchXRatio') ?? '-1');
    const touchXRatio = Number.isFinite(txParsed) && txParsed >= 0 && txParsed <= 1 ? txParsed : -1;
    const tyParsed = Number.parseFloat(params.get('touchYRatio') ?? '0.5');
    const touchYRatio = Number.isFinite(tyParsed) ? Math.max(0.02, Math.min(0.98, tyParsed)) : 0.5;
    return {
      kind: 'scrub',
      jump: null,
      scrub: { seq: nextSeq, active, direction, progress, touchXRatio, touchYRatio },
      dragPath: null,
      errorReason: '',
    };
  }
  if (cmd === 'drag_path') {
    const rawPts = (params.get('points') ?? '').trim();
    const segments = rawPts.length > 0 ? rawPts.split(';') : [];
    const xs: number[] = [];
    const ys: number[] = [];
    for (let i = 0; i < segments.length; i++) {
      const seg = segments[i].trim();
      if (seg.length === 0) {
        continue;
      }
      const pair = seg.split(',');
      if (pair.length >= 2) {
        const px = Number.parseFloat(pair[0].trim());
        const py = Number.parseFloat(pair[1].trim());
        if (Number.isFinite(px) && Number.isFinite(py)) {
          xs.push(Math.max(0.01, Math.min(0.99, px)));
          ys.push(Math.max(0.01, Math.min(0.99, py)));
        }
      }
    }
    if (xs.length < 2) {
      return { kind: 'invalid', jump: null, scrub: null, dragPath: null, errorReason: 'drag_path_requires_2_points' };
    }
    const durParsed = Number.parseInt(params.get('durationMs') ?? '500', 10);
    const durationMs = Number.isFinite(durParsed) ? Math.max(80, Math.min(3000, durParsed)) : 500;
    const relRaw = (params.get('release') ?? 'true').trim().toLowerCase();
    const release = relRaw !== 'false' && relRaw !== '0';
    return {
      kind: 'drag_path',
      jump: null,
      scrub: null,
      dragPath: { seq: nextSeq, pointsX: xs, pointsY: ys, durationMs, release },
      errorReason: '',
    };
  }
  if (cmd === 'telemetry_reset') {
    return { kind: 'telemetry_reset', jump: null, scrub: null, dragPath: null, errorReason: '' };
  }
  if (cmd === 'telemetry_dump') {
    return { kind: 'telemetry_dump', jump: null, scrub: null, dragPath: null, errorReason: '' };
  }
  return {
    kind: 'invalid',
    jump: null,
    scrub: null,
    dragPath: null,
    errorReason: cmd.length === 0 ? 'missing_cmd' : `unknown_cmd:${cmd}`,
  };
}

export function resolveAuditScrubCoordinates(
  direction: string,
  progress: number,
  touchXRatio: number,
  touchYRatio: number,
  widthVp: number,
  heightVp: number,
): [number, number, number] {
  const p = Number.isFinite(progress) ? Math.max(0, Math.min(1, progress)) : 0;
  const forward = direction !== 'prev';
  const visualOffsetVp = (forward ? -widthVp : widthVp) * p;
  const tx = touchXRatio >= 0 && touchXRatio <= 1
    ? widthVp * touchXRatio
    : (forward ? widthVp * (1 - p) : widthVp * p);
  const ty = heightVp * (Number.isFinite(touchYRatio) ? Math.max(0.02, Math.min(0.98, touchYRatio)) : 0.5);
  return [visualOffsetVp, tx, ty];
}

let cachedDebugFlag: boolean | null = null;

/**
 * Runtime debug gate for HarmonyOS: strictly checks `appInfo.debug` from BundleManager.
 * Always returns `false` on release builds and in offline unit-test runtimes.
 */
export function isAppDebugBuild(): boolean {
  if (cachedDebugFlag !== null) {
    return cachedDebugFlag;
  }
  try {
    const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
    cachedDebugFlag = info.appInfo.debug === true;
  } catch {
    cachedDebugFlag = false;
  }
  return cachedDebugFlag;
}

class OmniAuditBridgeImpl {
  readonly telemetry: AuditTelemetryRing = new AuditTelemetryRing(512);
  private seqCounter: number = 0;
  private filesDirPath: string = '';
  private currentMeta: AuditStateMeta = createEmptyAuditMeta();
  private pendingJump: AuditJumpRequest | null = null;
  private latestJump: AuditJumpRequest | null = null;
  private currentScrub: AuditScrubState = createIdleAuditScrub(0);
  private currentDragPath: AuditDragPathRequest | null = null;
  private jumpHandler: ((req: AuditJumpRequest) => void) | null = null;

  private nextSeq(): number {
    this.seqCounter += 1;
    return this.seqCounter;
  }

  setJumpHandler(handler: ((req: AuditJumpRequest) => void) | null): void {
    this.jumpHandler = handler;
    if (handler !== null && this.pendingJump !== null) {
      const req = this.pendingJump;
      this.pendingJump = null;
      handler(req);
    }
  }

  getPendingJump(): AuditJumpRequest | null {
    return this.pendingJump;
  }

  getLatestJump(): AuditJumpRequest | null {
    return this.latestJump;
  }

  consumePendingJump(seq: number): void {
    if (this.pendingJump !== null && this.pendingJump.seq === seq) {
      this.pendingJump = null;
    }
  }

  getScrubState(): AuditScrubState {
    return this.currentScrub;
  }

  getDragPathRequest(): AuditDragPathRequest | null {
    return this.currentDragPath;
  }

  getCurrentMeta(): AuditStateMeta {
    return this.currentMeta;
  }

  private writeAuditFile(fileName: string, json: string): void {
    if (this.filesDirPath.length === 0) {
      return;
    }
    try {
      const dir = `${this.filesDirPath}/audit`;
      if (!fileIo.accessSync(dir)) {
        fileIo.mkdirSync(dir, true);
      }
      const target = `${dir}/${fileName}`;
      const file = fileIo.openSync(target, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, json);
      fileIo.closeSync(file);
    } catch {
      // Never crash host app on audit file write failure
    }
  }

  updateMeta(meta: AuditStateMeta): void {
    this.currentMeta = meta;
    if (isAppDebugBuild() && meta.ready) {
      this.writeAuditFile('audit_state.json', formatAuditStateJson(meta));
    }
  }

  handleWantParameters(params: Record<string, Object> | undefined, filesDir: string): void {
    if (!isAppDebugBuild() || params === undefined) {
      return;
    }
    const rawCmd = params['omni_audit_cmd'];
    if (typeof rawCmd !== 'string' || rawCmd.trim().length === 0) {
      return;
    }
    this.filesDirPath = filesDir;
    if (rawCmd.trim().toLowerCase() === 'orientation') {
      const orientRaw = params['omni_audit_orientation'];
      if (typeof orientRaw === 'string') {
        applyAuditPreferredOrientation(orientRaw);
      }
      return;
    }
    const map = new Map<string, string>();
    const keys: string[] = ['book', 'chapter', 'charOffset', 'columnCount', 'mode', 'theme', 'active', 'direction', 'progress', 'touchXRatio', 'touchYRatio', 'points', 'durationMs', 'release'];
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      const v = params[`omni_audit_${k}`];
      if (v !== undefined && v !== null) {
        map.set(k, String(v));
      }
    }
    const parsed = parseAuditCommandMap(rawCmd, map, this.nextSeq());
    if (parsed.kind === 'jump' && parsed.jump !== null) {
      this.currentMeta = {
        ready: false,
        platform: this.currentMeta.platform,
        book: this.currentMeta.book,
        chapter: this.currentMeta.chapter,
        pageIndex: this.currentMeta.pageIndex,
        totalPages: this.currentMeta.totalPages,
        charOffset: this.currentMeta.charOffset,
        columnCount: this.currentMeta.columnCount,
        mode: this.currentMeta.mode,
        theme: this.currentMeta.theme,
        viewport: this.currentMeta.viewport,
        safeArea: this.currentMeta.safeArea,
      };
      this.currentScrub = createIdleAuditScrub(this.nextSeq());
      AppStorage.setOrCreate<number>(AUDIT_SCRUB_SEQ_KEY, this.currentScrub.seq);
      this.writeAuditFile('audit_state.json', formatAuditStateJson(this.currentMeta));
      this.latestJump = parsed.jump;
      if (this.jumpHandler !== null) {
        this.jumpHandler(parsed.jump);
      } else {
        this.pendingJump = parsed.jump;
      }
      AppStorage.setOrCreate<number>(AUDIT_JUMP_SEQ_KEY, parsed.jump.seq);
      return;
    }
    if (parsed.kind === 'scrub' && parsed.scrub !== null) {
      this.currentScrub = parsed.scrub;
      AppStorage.setOrCreate<number>(AUDIT_SCRUB_SEQ_KEY, parsed.scrub.seq);
      return;
    }
    if (parsed.kind === 'drag_path' && parsed.dragPath !== null) {
      this.currentDragPath = parsed.dragPath;
      AppStorage.setOrCreate<number>(AUDIT_DRAG_PATH_SEQ_KEY, parsed.dragPath.seq);
      return;
    }
    if (parsed.kind === 'telemetry_reset') {
      this.telemetry.reset();
      return;
    }
    if (parsed.kind === 'telemetry_dump') {
      const json = this.telemetry.dumpJson(this.currentMeta);
      this.telemetry.deactivate();
      this.writeAuditFile('telemetry.json', json);
      hilog.info(AUDIT_DOMAIN, AUDIT_TAG, '%{public}s', json);
      return;
    }
    hilog.warn(AUDIT_DOMAIN, AUDIT_TAG, '%{public}s', `{"error":"${parsed.errorReason}"}`);
  }
}

export const OmniAuditBridge: OmniAuditBridgeImpl = new OmniAuditBridgeImpl();
