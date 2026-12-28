import { systemDateTime } from '@kit.BasicServicesKit';
import { displaySync } from '@kit.ArkGraphics2D';
import {
  DragDirectionLock,
  HighlightNoteRecord,
  ReaderPageTurnMode,
  ReaderTapAction,
  computeEffectiveDragSpan,
  computeModeCancelDurationMs,
  computeModeCommitDurationMs,
  computeRelativeDragProgress,
  createPageDelegate,
  easeForPageTurnMode,
  shouldCommitModeTurn,
  shouldCommitSimulationProgress,
} from 'core_model';
import {
  PageSpreadSnapshot,
  PageTurnFrameSnapshot,
  TxtReaderEngine,
  TypographyConfig,
  createDefaultTypographyConfig,
} from 'engine_reader';
import { EpubIllustrationPixelMapCache } from './EpubIllustrationLightbox';
import { DualColumnCompositeMode, DualColumnCurlFrameState, DualColumnNodeController } from './HarmonyDualColumnRenderNode';
import {
  HarmonyPagedFsm,
  PagedTurnDirection,
  hitTestSpreadIllustration,
} from './HarmonyPagedFsm';
import { hitTestHighlightOnSpread } from './ReaderAnnotationSupport';
import {
  HarmonyPageOffscreenRasterizer,
  PageRasterRequest,
  RasterizedPageBuffer,
  buildDeterministicPageKey,
} from './HarmonyPageOffscreenRasterizer';
import {
  SimulationCurlGestureState,
  TxtThemePalette,
  computeMonotonicAnimStep,
  computeSimulationReleaseDurationMs,
  easeSimulationReleaseProgress,
  resolveTxtThemePalette,
} from './TxtPageTurnRenderer';
import {
  AUDIT_DRAG_PATH_SEQ_KEY,
  AUDIT_FLAG_SNAPSHOT_HIT,
  AUDIT_FLAG_SNAPSHOT_MISS_UNDERLAY,
  AUDIT_SCRUB_SEQ_KEY,
  AuditDragPathRequest,
  OmniAuditBridge,
  isAppDebugBuild,
  resolveAuditScrubCoordinates,
} from './OmniAuditBridge';

export class HarmonyDualColumnHostHandle {
  private flipHandler: ((isNext: boolean) => void) | null = null;
  private redrawHandler: (() => void) | null = null;

  bind(
    onFlip: (isNext: boolean) => void,
    onRedraw: () => void,
  ): void {
    this.flipHandler = onFlip;
    this.redrawHandler = onRedraw;
  }

  unbind(): void {
    this.flipHandler = null;
    this.redrawHandler = null;
  }

  flipPage(isNext: boolean): void {
    if (this.flipHandler !== null) {
      this.flipHandler(isNext);
    }
  }

  redraw(): void {
    if (this.redrawHandler !== null) {
      this.redrawHandler();
    }
  }
}

/**
 * Unified single-`RenderNode` paged reader host for HarmonyOS (1-col & 2-col; `simulation` / `slide` / `none`):
 * - ZERO `ComponentSnapshot.get` async screenshots
 * - ZERO declarative 3-page `Stack` (`omni_dual_prev/curr/next`)
 * - ZERO `animateTo` slide animation
 * - ZERO `32ms` delayed hide timers
 * - Deterministic pure-data offscreen rasterizer (`HarmonyPageOffscreenRasterizer`) + 3-slot `PixelMap` pool
 * - Single `120Hz displaySync` loop + strict finite state machine (`HarmonyPagedFsm`)
 */
@Component
export struct HarmonyDualColumnPageHost {
  engine: TxtReaderEngine = new TxtReaderEngine();
  hostHandle: HarmonyDualColumnHostHandle = new HarmonyDualColumnHostHandle();
  illustrationCache: EpubIllustrationPixelMapCache | null = null;

  @Prop @Watch('onRenderRevisionChanged') renderRevision: number = 0;
  @Prop @Watch('onAnnotationStateChanged') annotationRevision: number = 0;
  @Prop @Watch('onPageTurnModeChanged') pageTurnMode: ReaderPageTurnMode = 'slide';
  @Prop @Watch('onPaletteOrTypographyChanged') palette: TxtThemePalette = resolveTxtThemePalette('sepia', []);
  @Prop @Watch('onPaletteOrTypographyChanged') themeSignature: string = 'sepia';
  @Prop @Watch('onPaletteOrTypographyChanged') typographySignature: string = '';
  @Prop @Watch('onLayoutSignatureChanged') layoutSignature: string = '';
  @Prop leftTapNextPage: boolean = false;
  @Prop @Watch('onAnnotationStateChanged') highlightNotes: HighlightNoteRecord[] = [];
  @Prop @Watch('onAnnotationStateChanged') searchPulseChapter: number = -1;
  @Prop @Watch('onAnnotationStateChanged') searchPulseStart: number = -1;
  @Prop @Watch('onAnnotationStateChanged') searchPulseEnd: number = -1;
  @Prop @Watch('onAnnotationStateChanged') ttsHighlightChapter: number = -1;
  @Prop @Watch('onAnnotationStateChanged') ttsHighlightStart: number = -1;
  @Prop @Watch('onAnnotationStateChanged') ttsHighlightEnd: number = -1;

  hasOverlayOpen: () => boolean = () => false;
  onTapAction: (action: ReaderTapAction) => void = () => {};
  onAreaMeasured: (widthVp: number, heightVp: number) => void = () => {};
  onDidStepPage: (forward: boolean) => void = () => {};
  onBoundaryHit: (isFirstPage: boolean) => void = () => {};
  onOpenLightbox: (relPath: string, altText: string) => void = () => {};
  onTapHighlight: ((record: HighlightNoteRecord) => void) | null = null;
  onLongPressPoint: ((xVp: number, yVp: number) => void) | null = null;
  onLongPressMovePoint: ((xVp: number, yVp: number) => void) | null = null;
  onLongPressEnd: (() => void) | null = null;

  @StorageProp(AUDIT_SCRUB_SEQ_KEY) @Watch('onAuditScrubSeqChanged') private auditScrubSeq: number = 0;
  @StorageProp(AUDIT_DRAG_PATH_SEQ_KEY) @Watch('onAuditDragPathSeqChanged') private auditDragPathSeq: number = 0;
  private auditScrubActive: boolean = false;
  private lastAppliedAuditScrubSeq: number = -1;
  private lastAppliedAuditDragPathSeq: number = -1;
  private auditDragPathTimerId: number = -1;
  private activeAuditDragPath: AuditDragPathRequest | null = null;
  private auditDragPathStartMs: number = 0;

  private readonly nodeController: DualColumnNodeController = new DualColumnNodeController();
  private readonly rasterizer: HarmonyPageOffscreenRasterizer = new HarmonyPageOffscreenRasterizer();
  private readonly fsm: HarmonyPagedFsm = new HarmonyPagedFsm();
  private readonly curlState: SimulationCurlGestureState = new SimulationCurlGestureState();

  private activeTypography: TypographyConfig = createDefaultTypographyConfig(1);
  private hostWidthVp: number = 0;
  private hostHeightVp: number = 0;
  private hostWidthPx: number = 0;
  private hostHeightPx: number = 0;
  private disposed: boolean = false;

  private dragOffsetVp: number = 0;
  private lockedDirection: DragDirectionLock = 'NONE';
  private isRubberBand: boolean = false;
  private panDownX: number = 0;
  private panDownY: number = 0;
  private panStartMs: number = 0;
  private lastPanX: number = 0;
  private lastPanMs: number = 0;
  private instantVelX: number = 0;
  private isPanDragging: boolean = false;
  private isLongPressSelecting: boolean = false;
  private activeFromBuf: RasterizedPageBuffer | null = null;
  private activeToBuf: RasterizedPageBuffer | null = null;
  private activeRenderMode: DualColumnCompositeMode = 'IDLE';
  private activeTurningNext: boolean = true;
  private activeSessionId: number = 0;
  private activeSessionAlignedStartMs: number = -1;
  private activeSessionAlignedId: number = 0;
  private lastTelemetryResetActive: boolean = false;
  private pendingFirstDragJumpCheck: boolean = false;
  private pendingReleaseJumpCheck: boolean = false;
  private dragFrameDirty: boolean = false;
  private lastDragProgress: number = 0;
  private releaseStartProgress: number = 0;

  private vsync: displaySync.DisplaySync | null = null;
  private vsyncActive: boolean = false;
  private fallbackTickTimerId: number = -1;
  private lastTurnCommitMs: number = 0;
  private prewarmTimerId: number = -1;
  private pixelSizeSyncTimerId: number = -1;
  private lastAppliedStyleSig: string = '';
  private lastAppliedLayoutSig: string = '';
  private lastAppliedAnnotSig: string = '';
  private readonly reusableFrameState: DualColumnCurlFrameState = {
    mode: 'IDLE',
    fromPm: null,
    fromWidthPx: 0,
    fromHeightPx: 0,
    fromKey: '',
    fromRenderSeq: 0,
    toPm: null,
    toWidthPx: 0,
    toHeightPx: 0,
    toKey: '',
    turningNext: true,
    progress: 0,
    columnCount: 1,
    palette: resolveTxtThemePalette('sepia', []),
    curlState: null,
  };
  private readonly vsyncCallback = (_info: displaySync.IntervalInfo): void => {
    this.onVsyncFrame();
  };

  private computeStyleSig(): string {
    return `${this.themeSignature}|${this.typographySignature}|${this.palette.bgHex}|${this.palette.textHex}|${this.palette.metaHex}`;
  }

  private computeAnnotSig(): string {
    return `${this.annotationRevision}|${this.highlightNotes.length}|${this.searchPulseChapter}:${this.searchPulseStart}:${this.searchPulseEnd}|${this.ttsHighlightChapter}:${this.ttsHighlightStart}:${this.ttsHighlightEnd}`;
  }

  aboutToAppear(): void {
    this.disposed = false;
    this.activeTypography = this.engine.getState().typography;
    this.lastAppliedStyleSig = this.computeStyleSig();
    this.lastAppliedLayoutSig = this.layoutSignature;
    this.lastAppliedAnnotSig = this.computeAnnotSig();
    this.nodeController.setOnPixelSizeObserved((wPx: number, hPx: number) => {
      if (this.disposed || wPx <= 0 || hPx <= 0) {
        return;
      }
      if (wPx !== this.hostWidthPx || hPx !== this.hostHeightPx) {
        this.hostWidthPx = wPx;
        this.hostHeightPx = hPx;
        const needsPixelResync =
          this.activeFromBuf === null ||
          this.activeFromBuf.widthPx !== wPx ||
          this.activeFromBuf.heightPx !== hPx;
        if (needsPixelResync && this.fsm.getState() === 'IDLE' && !this.auditScrubActive) {
          if (this.pixelSizeSyncTimerId >= 0) {
            clearTimeout(this.pixelSizeSyncTimerId);
          }
          this.pixelSizeSyncTimerId = setTimeout(() => {
            this.pixelSizeSyncTimerId = -1;
            if (!this.disposed && this.fsm.getState() === 'IDLE' && !this.auditScrubActive) {
              this.renderIdleCurrentFrame(true);
              this.scheduleNeighborPrewarm('next', 0);
            }
          }, 0);
        }
      }
    });
    this.hostHandle.bind(
      (isNext: boolean) => {
        this.flipPageProgrammatic(isNext);
      },
      () => {
        this.interruptAndCommitIfNeeded();
        this.rasterizer.releaseAll();
        this.renderIdleCurrentFrame(true);
        this.scheduleNeighborPrewarm('next');
      },
    );
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.cancelTimers();
    this.fsm.forceIdle();
    this.disposeVsync();
    this.hostHandle.unbind();
    this.nodeController.dispose();
    this.activeFromBuf = null;
    this.activeToBuf = null;
    this.rasterizer.releaseAll();
  }

  private cancelTimers(): void {
    if (this.auditDragPathTimerId >= 0) {
      clearInterval(this.auditDragPathTimerId);
      this.auditDragPathTimerId = -1;
      this.activeAuditDragPath = null;
    }
    if (this.prewarmTimerId >= 0) {
      clearTimeout(this.prewarmTimerId);
      this.prewarmTimerId = -1;
    }
    if (this.fallbackTickTimerId >= 0) {
      clearTimeout(this.fallbackTickTimerId);
      this.fallbackTickTimerId = -1;
    }
    if (this.pixelSizeSyncTimerId >= 0) {
      clearTimeout(this.pixelSizeSyncTimerId);
      this.pixelSizeSyncTimerId = -1;
    }
  }

  private readMonotonicMs(): number {
    try {
      return systemDateTime.getUptime(systemDateTime.TimeType.STARTUP, true) / 1000000;
    } catch {
      return Date.now();
    }
  }

  private resolvePhysicalSize(): [number, number] {
    if (this.hostWidthPx > 0 && this.hostHeightPx > 0) {
      return [this.hostWidthPx, this.hostHeightPx];
    }
    let wPx = Math.max(1, Math.round(this.hostWidthVp));
    let hPx = Math.max(1, Math.round(this.hostHeightVp));
    try {
      const uiCtx = this.getUIContext();
      const candW = Math.round(uiCtx.vp2px(this.hostWidthVp));
      const candH = Math.round(uiCtx.vp2px(this.hostHeightVp));
      if (candW > 0 && candH > 0) {
        wPx = candW;
        hPx = candH;
      }
    } catch {
      // Fallback to vp size if UIContext unavailable
    }
    return [wPx, hPx];
  }

  private handleContainerSized(w: number, h: number): void {
    if (this.disposed || !Number.isFinite(w) || !Number.isFinite(h) || w <= 0 || h <= 0) {
      return;
    }
    const changed = Math.abs(w - this.hostWidthVp) >= 1 || Math.abs(h - this.hostHeightVp) >= 1;
    this.hostWidthVp = w;
    this.hostHeightVp = h;
    this.nodeController.syncViewportSize(w, h);
    if (changed) {
      this.interruptAndCommitIfNeeded();
      this.hostWidthPx = 0;
      this.hostHeightPx = 0;
      this.dragOffsetVp = 0;
      this.lockedDirection = 'NONE';
      this.isRubberBand = false;
      this.isPanDragging = false;
      this.curlState.reset();
      this.activeFromBuf = null;
      this.activeToBuf = null;
      this.rasterizer.releaseAll();
      this.onAreaMeasured(w, h);
      this.renderIdleCurrentFrame(true);
      this.scheduleNeighborPrewarm('next');
    } else if (this.activeFromBuf === null) {
      this.renderIdleCurrentFrame(true);
      this.scheduleNeighborPrewarm('next');
    }
  }

  private buildRasterRequest(spread: PageSpreadSnapshot): PageRasterRequest | null {
    if (this.hostWidthVp <= 0 || this.hostHeightVp <= 0) {
      return null;
    }
    const dims = this.resolvePhysicalSize();
    const state = this.engine.getState();
    this.activeTypography = state.typography;
    const illRev = this.illustrationCache !== null ? this.illustrationCache.revision : 0;
    return {
      spread,
      widthPx: dims[0],
      heightPx: dims[1],
      widthVp: this.hostWidthVp,
      heightVp: this.hostHeightVp,
      typography: state.typography,
      palette: this.palette,
      themeSignature: this.themeSignature,
      typographySignature: this.typographySignature,
      layoutSignature: this.layoutSignature,
      highlightNotes: this.highlightNotes,
      annotationRevision: this.annotationRevision,
      searchPulseChapter: this.searchPulseChapter,
      searchPulseStart: this.searchPulseStart,
      searchPulseEnd: this.searchPulseEnd,
      ttsHighlightChapter: this.ttsHighlightChapter,
      ttsHighlightStart: this.ttsHighlightStart,
      ttsHighlightEnd: this.ttsHighlightEnd,
      illustrationCache: this.illustrationCache,
      illustrationRevision: illRev,
    };
  }

  private computeSpreadKey(spread: PageSpreadSnapshot | null): string {
    if (spread === null) {
      return '';
    }
    const req = this.buildRasterRequest(spread);
    if (req === null) {
      return '';
    }
    return buildDeterministicPageKey(req);
  }

  private renderIdleCurrentFrame(forceSync: boolean = false): void {
    if (this.disposed || this.hostWidthVp <= 0 || this.hostHeightVp <= 0) {
      return;
    }
    const slots = this.engine.getFrameSlots();
    if (slots.current === null) {
      this.activeFromBuf = null;
      this.activeToBuf = null;
      this.activeRenderMode = 'IDLE';
      this.nodeController.clearFrame();
      return;
    }
    const req = this.buildRasterRequest(slots.current);
    if (req === null) {
      return;
    }
    const curBuf = forceSync || this.activeFromBuf === null
      ? this.rasterizer.getOrRender('curr', req)
      : (this.rasterizer.getCached(buildDeterministicPageKey(req)) ?? this.rasterizer.getOrRender('curr', req));
    this.activeFromBuf = curBuf;
    this.activeToBuf = null;
    this.activeRenderMode = 'IDLE';
    if (curBuf !== null) {
      this.nodeController.updateFrameState({
        mode: 'IDLE',
        fromPm: curBuf.pixelMap,
        fromWidthPx: curBuf.widthPx,
        fromHeightPx: curBuf.heightPx,
        fromKey: curBuf.key,
        fromRenderSeq: curBuf.renderSeq,
        toPm: null,
        toWidthPx: 0,
        toHeightPx: 0,
        toKey: '',
        turningNext: true,
        progress: 0,
        columnCount: this.activeTypography.columnCount === 2 ? 2 : 1,
        palette: this.palette,
        curlState: null,
      });
    }
    const st = this.engine.getState();
    this.fsm.syncCommittedAnchor(st.currentChapterIndex, st.currentPageIndex);
    if (this.fsm.getState() === 'IDLE' && !this.isPanDragging && !this.auditScrubActive) {
      this.scheduleNeighborPrewarm('next', 0);
    }
  }

  private scheduleNeighborPrewarm(preferred: 'next' | 'prev', pass: number = 0): void {
    if (this.disposed || this.pageTurnMode === 'none' || this.hostWidthVp <= 0 || this.hostHeightVp <= 0) {
      return;
    }
    if (this.prewarmTimerId >= 0) {
      clearTimeout(this.prewarmTimerId);
    }
    const delayMs = pass === 0 ? 52 : 110;
    this.prewarmTimerId = setTimeout(() => {
      this.prewarmTimerId = -1;
      if (this.disposed || this.fsm.getState() !== 'IDLE' || this.isPanDragging || this.auditScrubActive) {
        return;
      }
      // Rapid-flip debounce: defer secondary/lookahead prewarm during continuous rapid turning
      const sinceCommitMs = this.readMonotonicMs() - this.lastTurnCommitMs;
      if (pass > 0 && sinceCommitMs < 240) {
        this.scheduleNeighborPrewarm(preferred, pass);
        return;
      }
      const slots = this.engine.getFrameSlots();
      const other: 'next' | 'prev' = preferred === 'next' ? 'prev' : 'next';
      if (pass === 0) {
        const targetSpread = preferred === 'next' ? slots.next : slots.prev;
        let didRender = false;
        if (targetSpread !== null) {
          const req = this.buildRasterRequest(targetSpread);
          if (req !== null && !this.rasterizer.hasCached(buildDeterministicPageKey(req))) {
            this.rasterizer.getOrRender(preferred, req);
            didRender = true;
          }
        }
        if (this.fsm.getState() === 'IDLE' && !this.isPanDragging && !this.auditScrubActive) {
          if (didRender) {
            this.scheduleNeighborPrewarm(preferred, 1);
            return;
          }
          // Preferred neighbor already cached: check opposite neighbor or lookahead spread
          const otherSpread = other === 'next' ? slots.next : slots.prev;
          if (otherSpread !== null) {
            const reqOther = this.buildRasterRequest(otherSpread);
            if (reqOther !== null && !this.rasterizer.hasCached(buildDeterministicPageKey(reqOther))) {
              this.rasterizer.getOrRender(other, reqOther);
              this.scheduleNeighborPrewarm(preferred, 2);
              return;
            }
          }
          this.scheduleNeighborPrewarm(preferred, 2);
        }
        return;
      }
      if (pass === 1) {
        const otherSpread = other === 'next' ? slots.next : slots.prev;
        let didRenderOther = false;
        if (otherSpread !== null) {
          const reqOther = this.buildRasterRequest(otherSpread);
          if (reqOther !== null && !this.rasterizer.hasCached(buildDeterministicPageKey(reqOther))) {
            this.rasterizer.getOrRender(other, reqOther);
            didRenderOther = true;
          }
        }
        if (this.fsm.getState() === 'IDLE' && !this.isPanDragging && !this.auditScrubActive) {
          if (didRenderOther) {
            this.scheduleNeighborPrewarm(preferred, 2);
            return;
          }
          const lookahead = this.engine.peekLookaheadSpread(preferred === 'next');
          if (lookahead !== null) {
            const reqLookahead = this.buildRasterRequest(lookahead);
            if (reqLookahead !== null && !this.rasterizer.hasCached(buildDeterministicPageKey(reqLookahead))) {
              this.rasterizer.prewarmSpread(reqLookahead);
            }
          }
        }
        return;
      }
      // pass >= 2: prewarm `next2` / `prev2` into 5-slot LRU so cold-start 2nd page turn hits cache
      const lookahead = this.engine.peekLookaheadSpread(preferred === 'next');
      if (lookahead !== null) {
        const reqLookahead = this.buildRasterRequest(lookahead);
        if (reqLookahead !== null && !this.rasterizer.hasCached(buildDeterministicPageKey(reqLookahead))) {
          this.rasterizer.prewarmSpread(reqLookahead);
        }
      }
    }, delayMs);
  }

  private syncTelemetrySessionBoundary(): void {
    const active = OmniAuditBridge.telemetry.isActive();
    if (active && !this.lastTelemetryResetActive) {
      this.fsm.resetCounters();
    }
    this.lastTelemetryResetActive = active;
  }

  private onRenderRevisionChanged(): void {
    if (this.disposed || this.isPanDragging || this.fsm.getState() !== 'IDLE' || this.auditScrubActive) {
      return;
    }
    this.renderIdleCurrentFrame(true);
    this.scheduleNeighborPrewarm('next');
  }

  private onPageTurnModeChanged(): void {
    if (this.disposed) {
      return;
    }
    this.interruptAndCommitIfNeeded();
    this.dragOffsetVp = 0;
    this.lockedDirection = 'NONE';
    this.isRubberBand = false;
    this.curlState.reset();
    this.renderIdleCurrentFrame(false);
    this.scheduleNeighborPrewarm('next');
  }

  private onPaletteOrTypographyChanged(): void {
    if (this.disposed) {
      return;
    }
    const styleSig = this.computeStyleSig();
    if (styleSig === this.lastAppliedStyleSig) {
      return;
    }
    this.lastAppliedStyleSig = styleSig;
    const livePm = this.activeFromBuf !== null ? this.activeFromBuf.pixelMap : null;
    this.interruptAndCommitIfNeeded();
    this.rasterizer.invalidateContentKeepBuffers(livePm);
    this.activeFromBuf = null;
    this.activeToBuf = null;
    this.renderIdleCurrentFrame(true);
    this.scheduleNeighborPrewarm('next', 0);
  }

  private onLayoutSignatureChanged(): void {
    if (this.disposed) {
      return;
    }
    if (this.layoutSignature === this.lastAppliedLayoutSig) {
      return;
    }
    this.lastAppliedLayoutSig = this.layoutSignature;
    const livePm = this.activeFromBuf !== null ? this.activeFromBuf.pixelMap : null;
    this.interruptAndCommitIfNeeded();
    this.dragOffsetVp = 0;
    this.lockedDirection = 'NONE';
    this.isRubberBand = false;
    this.isPanDragging = false;
    this.curlState.reset();
    this.rasterizer.invalidateContentKeepBuffers(livePm);
    this.activeFromBuf = null;
    this.activeToBuf = null;
    this.renderIdleCurrentFrame(true);
    this.scheduleNeighborPrewarm('next', 0);
  }

  private onAnnotationStateChanged(): void {
    if (this.disposed) {
      return;
    }
    const annotSig = this.computeAnnotSig();
    if (annotSig === this.lastAppliedAnnotSig) {
      return;
    }
    this.lastAppliedAnnotSig = annotSig;
    const livePm = this.activeFromBuf !== null ? this.activeFromBuf.pixelMap : null;
    this.interruptAndCommitIfNeeded();
    this.rasterizer.invalidateContentKeepBuffers(livePm);
    this.activeFromBuf = null;
    this.activeToBuf = null;
    this.renderIdleCurrentFrame(true);
    this.scheduleNeighborPrewarm('next', 0);
  }

  private ensureVsyncRunning(): void {
    if (this.disposed) {
      return;
    }
    if (this.vsync === null) {
      try {
        const ds = displaySync.create();
        ds.setExpectedFrameRateRange({ min: 90, max: 120, expected: 120 });
        ds.on('frame', this.vsyncCallback);
        this.vsync = ds;
      } catch {
        this.vsync = null;
      }
    }
    if (this.vsync !== null) {
      if (!this.vsyncActive) {
        try {
          this.vsync.start();
          this.vsyncActive = true;
        } catch {
          this.vsyncActive = false;
          this.scheduleFallbackTick();
        }
      }
      return;
    }
    this.scheduleFallbackTick();
  }

  private scheduleFallbackTick(): void {
    if (this.fallbackTickTimerId >= 0 || this.disposed) {
      return;
    }
    this.fallbackTickTimerId = setTimeout(() => {
      this.fallbackTickTimerId = -1;
      this.onVsyncFrame();
      const s = this.fsm.getState();
      if (!this.disposed && (s === 'SETTLING_COMMIT' || s === 'SETTLING_CANCEL')) {
        this.scheduleFallbackTick();
      }
    }, 8);
  }

  private stopVsyncIfIdle(): void {
    const s = this.fsm.getState();
    if (s === 'SETTLING_COMMIT' || s === 'SETTLING_CANCEL' || this.isPanDragging) {
      return;
    }
    if (this.fallbackTickTimerId >= 0) {
      clearTimeout(this.fallbackTickTimerId);
      this.fallbackTickTimerId = -1;
    }
    if (this.vsync !== null && this.vsyncActive) {
      try {
        this.vsync.stop();
      } catch {
        // Ignore stop failure
      }
      this.vsyncActive = false;
    }
  }

  private disposeVsync(): void {
    if (this.fallbackTickTimerId >= 0) {
      clearTimeout(this.fallbackTickTimerId);
      this.fallbackTickTimerId = -1;
    }
    if (this.vsync !== null) {
      try {
        if (this.vsyncActive) {
          this.vsync.stop();
        }
      } catch {
        // Ignore
      }
      try {
        this.vsync.off('frame', this.vsyncCallback);
      } catch {
        // Ignore
      }
      this.vsync = null;
      this.vsyncActive = false;
    }
  }

  private commitStepSyncOrAsync(forward: boolean, onDone?: () => void): void {
    const syncRes = this.engine.stepPageSync(forward);
    if (syncRes.status === 'STEPPED') {
      this.lastTurnCommitMs = this.readMonotonicMs();
      this.rasterizer.rotateForStep(forward);
      this.onDidStepPage(forward);
      if (onDone !== undefined) {
        onDone();
      }
      return;
    }
    if (syncRes.status === 'NEEDS_ASYNC_LOAD') {
      void (forward ? this.engine.nextPage() : this.engine.previousPage()).then((ok: boolean) => {
        if (this.disposed) {
          return;
        }
        if (ok) {
          this.rasterizer.rotateForStep(forward);
          this.onDidStepPage(forward);
        } else {
          this.onBoundaryHit(!forward);
        }
        this.renderIdleCurrentFrame(true);
        this.scheduleNeighborPrewarm(forward ? 'next' : 'prev');
        if (onDone !== undefined) {
          onDone();
        }
      });
      return;
    }
    this.onBoundaryHit(!forward);
    if (onDone !== undefined) {
      onDone();
    }
  }

  /**
   * Synchronously commits any in-flight `SETTLING_COMMIT` session before handling new input,
   * guarantees monotonically advancing `sessionId`, and resets drag state cleanly.
   */
  private interruptAndCommitIfNeeded(): void {
    if (this.prewarmTimerId >= 0) {
      clearTimeout(this.prewarmTimerId);
      this.prewarmTimerId = -1;
    }
    const prevCounters = this.fsm.getCounters();
    const pendingCommitDir = this.fsm.interruptForNewInput();
    this.syncMonotonicDeltaToTelemetry(prevCounters.monotonicViolationCount);
    this.activeSessionId = 0;
    this.stopVsyncIfIdle();
    OmniAuditBridge.telemetry.resetFrameClock();
    this.dragOffsetVp = 0;
    this.lastDragProgress = 0;
    this.dragFrameDirty = false;
    this.pendingFirstDragJumpCheck = false;
    this.pendingReleaseJumpCheck = false;
    this.lockedDirection = 'NONE';
    this.isRubberBand = false;
    this.curlState.reset();
    if (pendingCommitDir !== null) {
      const forward = pendingCommitDir === 'NEXT';
      this.commitStepSyncOrAsync(forward);
      const st = this.engine.getState();
      this.fsm.syncCommittedAnchor(st.currentChapterIndex, st.currentPageIndex);
    }
    this.activeFromBuf = null;
    this.activeToBuf = null;
    this.activeRenderMode = 'IDLE';
  }

  private syncMonotonicDeltaToTelemetry(beforeCount: number): void {
    if (!OmniAuditBridge.telemetry.isActive()) {
      return;
    }
    const afterCount = this.fsm.getCounters().monotonicViolationCount;
    for (let i = beforeCount; i < afterCount; i++) {
      OmniAuditBridge.telemetry.recordMonotonicViolation();
    }
  }

  private pushActiveFrame(progress: number, recordVsync: boolean): void {
    if (this.disposed || this.activeFromBuf === null) {
      return;
    }
    const clampedP = Math.max(0, Math.min(1, progress));
    const hasTo = this.activeToBuf !== null;
    const isSelfFlip =
      this.activeRenderMode !== 'IDLE' &&
      hasTo &&
      (this.activeFromBuf.key === this.activeToBuf!.key ||
        this.activeFromBuf.pixelMap === this.activeToBuf!.pixelMap);
    if (isSelfFlip) {
      this.fsm.recordSelfFlip();
      if (OmniAuditBridge.telemetry.isActive()) {
        OmniAuditBridge.telemetry.recordSelfFlip();
      }
      return;
    }

    const telemetryOn = recordVsync && OmniAuditBridge.telemetry.isActive();
    const tStart = telemetryOn ? this.readMonotonicMs() : 0;
    const fs = this.reusableFrameState;
    fs.mode = this.activeRenderMode;
    fs.fromPm = this.activeFromBuf.pixelMap;
    fs.fromWidthPx = this.activeFromBuf.widthPx;
    fs.fromHeightPx = this.activeFromBuf.heightPx;
    fs.fromKey = this.activeFromBuf.key;
    fs.fromRenderSeq = this.activeFromBuf.renderSeq;
    fs.toPm = hasTo ? this.activeToBuf!.pixelMap : null;
    fs.toWidthPx = hasTo ? this.activeToBuf!.widthPx : 0;
    fs.toHeightPx = hasTo ? this.activeToBuf!.heightPx : 0;
    fs.toKey = hasTo ? this.activeToBuf!.key : '';
    fs.turningNext = this.activeTurningNext;
    fs.progress = clampedP;
    fs.columnCount = this.activeTypography.columnCount === 2 ? 2 : 1;
    fs.palette = this.palette;
    fs.curlState = this.activeRenderMode === 'SIMULATION' ? this.curlState : null;
    this.nodeController.updateFrameState(fs);
    if (telemetryOn) {
      const now = this.readMonotonicMs();
      const flags = hasTo ? AUDIT_FLAG_SNAPSHOT_HIT : AUDIT_FLAG_SNAPSHOT_MISS_UNDERLAY;
      OmniAuditBridge.telemetry.recordFrameNow(now, Math.max(0, now - tStart), clampedP, flags);
    }
  }

  private onVsyncFrame(): void {
    if (this.disposed) {
      this.disposeVsync();
      return;
    }
    const session = this.fsm.getActiveSession();
    const st = this.fsm.getState();
    if (st === 'DRAGGING' && this.isPanDragging) {
      if (OmniAuditBridge.telemetry.isActive()) {
        OmniAuditBridge.telemetry.recordVsyncTick();
      }
      if (this.dragFrameDirty) {
        this.dragFrameDirty = false;
        this.pushActiveFrame(this.lastDragProgress, true);
      }
      return;
    }
    if (session === null || (st !== 'SETTLING_COMMIT' && st !== 'SETTLING_CANCEL')) {
      this.stopVsyncIfIdle();
      return;
    }
    if (session.sessionId !== this.activeSessionId) {
      this.fsm.recordStaleSessionCallback();
      if (OmniAuditBridge.telemetry.isActive()) {
        OmniAuditBridge.telemetry.recordStaleSessionCallback();
      }
      return;
    }
    if (OmniAuditBridge.telemetry.isActive()) {
      OmniAuditBridge.telemetry.recordVsyncTick();
    }
    const nowFrameMs = this.readMonotonicMs();
    if (this.activeSessionAlignedId !== session.sessionId) {
      this.activeSessionAlignedId = session.sessionId;
      this.activeSessionAlignedStartMs = (nowFrameMs - session.startMs > 16)
        ? (nowFrameMs - 8)
        : session.startMs;
    }
    const effectiveStartMs = this.activeSessionAlignedStartMs >= 0
      ? this.activeSessionAlignedStartMs
      : session.startMs;
    const elapsedMs = Math.max(0, nowFrameMs - effectiveStartMs);
    const step = computeMonotonicAnimStep(elapsedMs, session.durationMs, session.durationMs + 160);
    const modeWire = this.activeRenderMode === 'SIMULATION' ? 'simulation' : 'slide';
    const eased = session.isReleasedCurl
      ? easeSimulationReleaseProgress(step.rawT)
      : easeForPageTurnMode(modeWire, step.rawT);
    const curProgress = session.fromProgress + (session.toProgress - session.fromProgress) * eased;
    if (!this.fsm.advanceSession(session.sessionId, curProgress)) {
      if (OmniAuditBridge.telemetry.isActive()) {
        OmniAuditBridge.telemetry.recordStaleSessionCallback();
      }
      return;
    }
    if (session.isReleasedCurl) {
      this.curlState.setReleaseAnimProgress(eased);
      if (this.pendingReleaseJumpCheck && OmniAuditBridge.telemetry.isActive()) {
        this.pendingReleaseJumpCheck = false;
        OmniAuditBridge.telemetry.recordReleaseJumpRatio(Math.abs(curProgress - this.releaseStartProgress));
      }
    }
    this.pushActiveFrame(curProgress, true);
    if (step.finished) {
      if (session.isReleasedCurl && session.toProgress === 0 && OmniAuditBridge.telemetry.isActive()) {
        OmniAuditBridge.telemetry.recordCancelSnapRatio(Math.abs(curProgress));
      }
      this.pendingReleaseJumpCheck = false;
      const beforeMono = this.fsm.getCounters().monotonicViolationCount;
      const result = this.fsm.completeSession(session.sessionId);
      this.syncMonotonicDeltaToTelemetry(beforeMono);
      this.activeSessionId = 0;
      this.stopVsyncIfIdle();
      OmniAuditBridge.telemetry.resetFrameClock();
      if (result === 'STALE') {
        if (OmniAuditBridge.telemetry.isActive()) {
          OmniAuditBridge.telemetry.recordStaleSessionCallback();
        }
        return;
      }
      if (result === 'COMMIT_NEXT' || result === 'COMMIT_PREV') {
        const forward = result === 'COMMIT_NEXT';
        // Push exact final frame (progress = 1) before swapping IDLE to the exact same Buffer
        this.pushActiveFrame(1, false);
        this.dragOffsetVp = 0;
        this.lockedDirection = 'NONE';
        this.isRubberBand = false;
        this.curlState.reset();
        this.commitStepSyncOrAsync(forward, () => {
          if (this.disposed) {
            return;
          }
          this.renderIdleCurrentFrame(false);
          this.scheduleNeighborPrewarm(forward ? 'next' : 'prev');
        });
      } else {
        if (this.activeRenderMode === 'SIMULATION' && this.curlState.isReleased()) {
          this.curlState.setReleaseAnimProgress(1);
          this.pushActiveFrame(0, false);
        }
        this.dragOffsetVp = 0;
        this.lockedDirection = 'NONE';
        this.isRubberBand = false;
        this.curlState.reset();
        this.renderIdleCurrentFrame(false);
        this.scheduleNeighborPrewarm('next');
      }
    }
  }

  private prepareTurnBuffers(
    slots: PageTurnFrameSnapshot,
    forward: boolean,
  ): boolean {
    if (slots.current === null) {
      return false;
    }
    const targetSpread = forward ? slots.next : slots.prev;
    if (targetSpread === null) {
      return false;
    }
    const fromReq = this.buildRasterRequest(slots.current);
    const toReq = this.buildRasterRequest(targetSpread);
    if (fromReq === null || toReq === null) {
      return false;
    }
    const fromKey = buildDeterministicPageKey(fromReq);
    const toKey = buildDeterministicPageKey(toReq);
    if (fromKey.length === 0 || toKey.length === 0 || fromKey === toKey) {
      this.fsm.recordSelfFlip();
      if (OmniAuditBridge.telemetry.isActive()) {
        OmniAuditBridge.telemetry.recordSelfFlip();
      }
      return false;
    }
    const fromBuf = this.rasterizer.getOrRender('curr', fromReq);
    const toBuf = this.rasterizer.getOrRender(forward ? 'next' : 'prev', toReq);
    if (fromBuf === null || toBuf === null) {
      return false;
    }
    this.activeFromBuf = fromBuf;
    this.activeToBuf = toBuf;
    this.activeTurningNext = forward;
    return true;
  }

  private flipPageProgrammatic(isNext: boolean, tapY: number = -1): void {
    if (this.disposed) {
      return;
    }
    this.syncTelemetrySessionBoundary();
    this.interruptAndCommitIfNeeded();
    const slots = this.engine.getFrameSlots();
    const targetSpread = isNext ? slots.next : slots.prev;
    if (slots.current === null || targetSpread === null) {
      this.commitStepSyncOrAsync(isNext, () => {
        this.renderIdleCurrentFrame(true);
        this.scheduleNeighborPrewarm(isNext ? 'next' : 'prev');
      });
      return;
    }
    if (this.pageTurnMode === 'none') {
      this.commitStepSyncOrAsync(isNext, () => {
        this.renderIdleCurrentFrame(true);
      });
      return;
    }
    if (!this.prepareTurnBuffers(slots, isNext) || this.activeFromBuf === null || this.activeToBuf === null) {
      this.fsm.recordDroppedAnim();
      if (OmniAuditBridge.telemetry.isActive()) {
        OmniAuditBridge.telemetry.recordDroppedAnim();
      }
      this.commitStepSyncOrAsync(isNext, () => {
        this.renderIdleCurrentFrame(true);
      });
      return;
    }
    const dir: PagedTurnDirection = isNext ? 'NEXT' : 'PREV';
    const w = Math.max(1, this.hostWidthVp);
    const modeWire = this.pageTurnMode === 'simulation' ? 'simulation' : 'slide';
    const baseDur = computeModeCommitDurationMs(modeWire, w, w, 0);
    const dur = modeWire === 'simulation' ? Math.max(310, Math.min(360, baseDur)) : Math.max(280, Math.min(360, baseDur));
    this.activeRenderMode = modeWire === 'simulation' ? 'SIMULATION' : 'SLIDE';
    this.curlState.reset();
    if (tapY >= 0 && this.hostHeightVp > 1) {
      this.curlState.beginGesture(tapY, this.hostHeightVp);
    }
    const session = this.fsm.beginSettleCommit(
      dir,
      this.activeFromBuf.key,
      this.activeToBuf.key,
      slots.current.chapterIndex,
      slots.current.startPageIndex,
      targetSpread.chapterIndex,
      targetSpread.startPageIndex,
      0,
      this.readMonotonicMs(),
      dur,
      false,
    );
    if (session === null) {
      if (OmniAuditBridge.telemetry.isActive()) {
        OmniAuditBridge.telemetry.recordSelfFlip();
      }
      this.renderIdleCurrentFrame(false);
      return;
    }
    this.activeSessionId = session.sessionId;
    this.pushActiveFrame(0, false);
    this.ensureVsyncRunning();
  }

  private onAuditScrubSeqChanged(): void {
    if (this.disposed || !isAppDebugBuild()) {
      return;
    }
    const scrub = OmniAuditBridge.getScrubState();
    if (scrub.seq === this.lastAppliedAuditScrubSeq) {
      return;
    }
    this.lastAppliedAuditScrubSeq = scrub.seq;
    if (!scrub.active) {
      if (this.auditScrubActive) {
        this.auditScrubActive = false;
        this.fsm.forceIdle();
        this.activeSessionId = 0;
        this.stopVsyncIfIdle();
        this.dragOffsetVp = 0;
        this.lockedDirection = 'NONE';
        this.isRubberBand = false;
        this.curlState.reset();
        this.renderIdleCurrentFrame(false);
      }
      return;
    }
    const w = Math.max(1, this.hostWidthVp);
    const h = Math.max(1, this.hostHeightVp);
    const coords = resolveAuditScrubCoordinates(
      scrub.direction,
      scrub.progress,
      scrub.touchXRatio,
      scrub.touchYRatio,
      w,
      h,
    );
    const forward = scrub.direction !== 'prev';
    this.auditScrubActive = true;
    this.cancelTimers();
    this.fsm.forceIdle();
    this.activeSessionId = 0;
    this.stopVsyncIfIdle();
    const slots = this.engine.getFrameSlots();
    if (!this.prepareTurnBuffers(slots, forward)) {
      return;
    }
    this.activeRenderMode = this.pageTurnMode === 'simulation' ? 'SIMULATION' : 'SLIDE';
    if (this.activeRenderMode === 'SIMULATION') {
      this.curlState.beginGesture(coords[2], h);
      this.curlState.dragTo(coords[1], coords[2], h, w);
    }
    this.pushActiveFrame(scrub.progress, false);
  }

  private onAuditDragPathSeqChanged(): void {
    if (this.disposed || !isAppDebugBuild()) {
      return;
    }
    const req = OmniAuditBridge.getDragPathRequest();
    if (req === null || req.seq === this.lastAppliedAuditDragPathSeq) {
      return;
    }
    if (req.pointsX.length < 2 || req.pointsY.length < 2) {
      return;
    }
    this.lastAppliedAuditDragPathSeq = req.seq;
    if (this.auditDragPathTimerId >= 0) {
      clearInterval(this.auditDragPathTimerId);
      this.auditDragPathTimerId = -1;
    }
    const w = Math.max(1, this.hostWidthVp);
    const h = Math.max(1, this.hostHeightVp);
    const x0 = req.pointsX[0] * w;
    const y0 = req.pointsY[0] * h;
    this.activeAuditDragPath = req;
    this.auditDragPathStartMs = this.readMonotonicMs();
    this.handlePanStartCoords(x0, y0);
    this.auditDragPathTimerId = setInterval(() => {
      const activeReq = this.activeAuditDragPath;
      if (this.disposed || activeReq === null) {
        if (this.auditDragPathTimerId >= 0) {
          clearInterval(this.auditDragPathTimerId);
          this.auditDragPathTimerId = -1;
        }
        return;
      }
      const curW = Math.max(1, this.hostWidthVp);
      const curH = Math.max(1, this.hostHeightVp);
      const elapsed = Math.max(0, this.readMonotonicMs() - this.auditDragPathStartMs);
      const dur = Math.max(80, activeReq.durationMs);
      const frac = Math.max(0, Math.min(1, elapsed / dur));
      const segCount = Math.min(activeReq.pointsX.length, activeReq.pointsY.length) - 1;
      const scaled = frac * segCount;
      const segIdx = Math.max(0, Math.min(segCount - 1, Math.floor(scaled)));
      const localT = Math.max(0, Math.min(1, scaled - segIdx));
      const curX = (activeReq.pointsX[segIdx] + (activeReq.pointsX[segIdx + 1] - activeReq.pointsX[segIdx]) * localT) * curW;
      const curY = (activeReq.pointsY[segIdx] + (activeReq.pointsY[segIdx + 1] - activeReq.pointsY[segIdx]) * localT) * curH;
      const dx = curX - this.panDownX;
      this.handlePanUpdateCoords(curX, curY, dx);
      if (frac >= 1) {
        clearInterval(this.auditDragPathTimerId);
        this.auditDragPathTimerId = -1;
        const doRelease = activeReq.release;
        this.activeAuditDragPath = null;
        if (doRelease) {
          this.handlePanEndCoords(dx);
        }
      }
    }, 8);
  }

  private handleTapPoint(localX: number, localY: number): void {
    const w = Math.max(1, this.hostWidthVp);
    const h = Math.max(1, this.hostHeightVp);
    if (this.hasOverlayOpen()) {
      this.onTapAction('DISMISS_OVERLAY');
      return;
    }
    // Check EPUB illustration tap hit-test before page-turn zones
    const currentSpread = this.engine.getFrameSlots().current;
    const imgHit = hitTestSpreadIllustration(
      currentSpread,
      this.engine.getState().typography,
      localX,
      localY,
      w,
      h,
    );
    if (imgHit !== null) {
      this.onOpenLightbox(imgHit.relPath, imgHit.altText);
      return;
    }
    if (this.onTapHighlight !== null && this.highlightNotes.length > 0) {
      const hlHit = hitTestHighlightOnSpread(
        currentSpread,
        this.highlightNotes,
        this.engine.getState().typography,
        w,
        localX,
        localY,
      );
      if (hlHit !== null) {
        this.onTapHighlight(hlHit);
        return;
      }
    }
    const modeWire = this.pageTurnMode === 'simulation' ? 'simulation' : 'slide';
    const delegate = createPageDelegate(modeWire);
    const rawAction = delegate.onTapZone(localX / w, localY / h, false, false);
    const action: ReaderTapAction =
      this.leftTapNextPage && rawAction === 'PREV_PAGE' ? 'NEXT_PAGE' : rawAction;
    if (action === 'TOGGLE_HUD') {
      this.onTapAction('TOGGLE_HUD');
      return;
    }
    if (action === 'NEXT_PAGE') {
      this.flipPageProgrammatic(true, localY);
    } else if (action === 'PREV_PAGE') {
      this.flipPageProgrammatic(false, localY);
    }
  }

  private handlePanStart(event: GestureEvent): void {
    const finger = event.fingerList.length > 0 ? event.fingerList[0] : null;
    const x = finger !== null ? finger.localX : event.offsetX;
    const y = finger !== null ? finger.localY : event.offsetY;
    this.handlePanStartCoords(x, y);
  }

  private handlePanStartCoords(x: number, y: number): void {
    if (this.hasOverlayOpen() || this.isLongPressSelecting) {
      return;
    }
    this.syncTelemetrySessionBoundary();
    this.interruptAndCommitIfNeeded();
    this.isPanDragging = true;
    this.panDownX = x;
    this.panDownY = y;
    const nowMs = this.readMonotonicMs();
    this.panStartMs = nowMs;
    this.lastPanX = x;
    this.lastPanMs = nowMs;
    this.instantVelX = 0;
    this.dragOffsetVp = 0;
    this.lastDragProgress = 0;
    this.pendingFirstDragJumpCheck = false;
    this.lockedDirection = 'NONE';
    this.isRubberBand = false;
    const w = Math.max(1, this.hostWidthVp);
    const h = Math.max(1, this.hostHeightVp);
    this.curlState.beginGesture(y, h);
    if (OmniAuditBridge.telemetry.isActive()) {
      OmniAuditBridge.telemetry.beginTouchDrag(x / w, y / h, nowMs);
    }
  }

  private handlePanUpdate(event: GestureEvent): void {
    const finger = event.fingerList.length > 0 ? event.fingerList[0] : null;
    const curX = finger !== null ? finger.localX : this.panDownX + event.offsetX;
    const curY = finger !== null ? finger.localY : this.panDownY + event.offsetY;
    this.handlePanUpdateCoords(curX, curY, event.offsetX);
  }

  private handlePanUpdateCoords(curX: number, curY: number, dx: number): void {
    if (this.hasOverlayOpen() || !this.isPanDragging || this.isLongPressSelecting) {
      return;
    }
    const w = Math.max(1, this.hostWidthVp);
    const h = Math.max(1, this.hostHeightVp);

    if (this.lockedDirection === 'NONE' && Math.abs(dx) >= 4) {
      const dy = curY - this.panDownY;
      const slopeRatio = this.pageTurnMode === 'simulation' && this.activeTypography.columnCount === 1 ? 0.55 : 1.0;
      if (Math.abs(dx) < Math.abs(dy) * slopeRatio) {
        return;
      }
      this.lockedDirection = dx < 0 ? 'NEXT' : 'PREV';
      const forward = this.lockedDirection === 'NEXT';
      const slots = this.engine.getFrameSlots();
      const targetSpread = forward ? slots.next : slots.prev;
      this.isRubberBand = targetSpread === null;
      if (!this.isRubberBand && this.pageTurnMode !== 'none' && slots.current !== null && targetSpread !== null) {
        const telActive = OmniAuditBridge.telemetry.isActive();
        const syncStartMs = telActive ? this.readMonotonicMs() : 0;
        const prepared = this.prepareTurnBuffers(slots, forward);
        if (telActive) {
          const syncCostMs = Math.max(0, this.readMonotonicMs() - syncStartMs);
          OmniAuditBridge.telemetry.recordDragStartSync(syncCostMs, syncCostMs < 2.0);
        }
        if (prepared && this.activeFromBuf !== null && this.activeToBuf !== null) {
          this.activeRenderMode = this.pageTurnMode === 'simulation' ? 'SIMULATION' : 'SLIDE';
          const session = this.fsm.beginDrag(
            forward ? 'NEXT' : 'PREV',
            this.activeFromBuf.key,
            this.activeToBuf.key,
            slots.current.chapterIndex,
            slots.current.startPageIndex,
            targetSpread.chapterIndex,
            targetSpread.startPageIndex,
          );
          this.activeSessionId = session !== null ? session.sessionId : 0;
          this.pendingFirstDragJumpCheck = this.activeSessionId !== 0;
        }
      }
    }
    if (this.lockedDirection === 'NONE' || this.pageTurnMode === 'none') {
      return;
    }
    const forward = this.lockedDirection === 'NEXT';
    const clamped = forward ? Math.max(-w, Math.min(0, dx)) : Math.min(w, Math.max(0, dx));
    this.dragOffsetVp = this.isRubberBand ? clamped * 0.28 : clamped;
    if (this.isRubberBand || this.activeSessionId === 0) {
      return;
    }
    const nowMoveMs = this.readMonotonicMs();
    const stepDtMs = nowMoveMs - this.lastPanMs;
    if (stepDtMs >= 4) {
      const sampleVel = ((curX - this.lastPanX) * 1000) / stepDtMs;
      this.instantVelX = this.instantVelX * 0.35 + sampleVel * 0.65;
      this.lastPanX = curX;
      this.lastPanMs = nowMoveMs;
    }
    // Single normalized relative progress p shared identically by visual render and commit threshold
    const isSim = this.activeRenderMode === 'SIMULATION';
    const colCount = this.activeTypography.columnCount === 2 ? 2 : 1;
    const effectiveSpan = isSim ? computeEffectiveDragSpan(w, 1, colCount) : w;
    const progress = isSim
      ? computeRelativeDragProgress(this.panDownX, curX, effectiveSpan, forward)
      : Math.max(0, Math.min(1, Math.abs(this.dragOffsetVp) / w));
    this.lastDragProgress = progress;
    const isFirstDragFrame = this.pendingFirstDragJumpCheck;
    if (isFirstDragFrame && OmniAuditBridge.telemetry.isActive()) {
      this.pendingFirstDragJumpCheck = false;
      OmniAuditBridge.telemetry.recordFirstDragJumpRatio(progress);
    } else if (isFirstDragFrame) {
      this.pendingFirstDragJumpCheck = false;
    }
    if (!this.fsm.updateDragProgress(this.activeSessionId, progress)) {
      return;
    }
    if (isSim) {
      if (OmniAuditBridge.telemetry.isActive()) {
        OmniAuditBridge.telemetry.recordTouchSample(curX / w, curY / h, nowMoveMs);
      }
      this.curlState.dragTo(curX, curY, h, w);
    }
    if (isFirstDragFrame) {
      this.dragFrameDirty = false;
      this.pushActiveFrame(progress, true);
      this.ensureVsyncRunning();
    } else {
      // Coalesce high-frequency touch move events to the single 120Hz displaySync loop
      this.dragFrameDirty = true;
      this.ensureVsyncRunning();
    }
  }

  private handlePanEnd(event: GestureEvent): void {
    this.handlePanEndCoords(event.offsetX);
  }

  private handlePanEndCoords(offsetX: number): void {
    const wasDragging = this.isPanDragging;
    this.isPanDragging = false;
    this.dragFrameDirty = false;
    if (OmniAuditBridge.telemetry.isActive()) {
      OmniAuditBridge.telemetry.endTouchDrag();
    }
    if (!wasDragging) {
      return;
    }
    const w = Math.max(1, this.hostWidthVp);
    if (this.lockedDirection === 'NONE') {
      this.dragOffsetVp = 0;
      this.curlState.reset();
      this.renderIdleCurrentFrame(false);
      return;
    }
    const forward = this.lockedDirection === 'NEXT';
    const slots = this.engine.getFrameSlots();
    const targetSpread = forward ? slots.next : slots.prev;
    const canTurn = targetSpread !== null;
    const endMs = this.readMonotonicMs();
    const dtSec = Math.max(0.016, (endMs - this.panStartMs) / 1000);
    const avgVelX = offsetX / dtSec;
    const useInstant = (endMs - this.lastPanMs) <= 90 && Math.abs(this.instantVelX) > 20;
    const velX = useInstant ? this.instantVelX : avgVelX;
    const signedVel = forward ? -velX : velX;
    const modeWire = this.pageTurnMode === 'simulation' ? 'simulation' : 'slide';
    const colCount = this.activeTypography.columnCount === 2 ? 2 : 1;
    const curProgress = modeWire === 'simulation'
      ? this.lastDragProgress
      : Math.max(0, Math.min(1, Math.abs(this.dragOffsetVp) / w));
    const shouldCommit =
      canTurn &&
      !this.isRubberBand &&
      (modeWire === 'simulation'
        ? shouldCommitSimulationProgress(curProgress, signedVel, colCount)
        : shouldCommitModeTurn(modeWire, offsetX, velX, w, forward));

    if (this.pageTurnMode === 'none') {
      this.dragOffsetVp = 0;
      this.lastDragProgress = 0;
      this.lockedDirection = 'NONE';
      this.isRubberBand = false;
      this.curlState.reset();
      if (shouldCommit) {
        this.commitStepSyncOrAsync(forward, () => {
          this.renderIdleCurrentFrame(true);
        });
      } else if (!canTurn) {
        this.onBoundaryHit(!forward);
      }
      return;
    }

    if (this.isRubberBand || this.activeSessionId === 0 || this.activeFromBuf === null || this.activeToBuf === null || slots.current === null || targetSpread === null) {
      this.dragOffsetVp = 0;
      this.lastDragProgress = 0;
      this.lockedDirection = 'NONE';
      this.isRubberBand = false;
      this.curlState.reset();
      if (!canTurn) {
        this.onBoundaryHit(!forward);
      }
      this.renderIdleCurrentFrame(false);
      return;
    }

    if (this.activeRenderMode === 'SIMULATION') {
      this.curlState.release(shouldCommit);
      if (this.curlState.isReleased()) {
        this.pendingReleaseJumpCheck = true;
        this.releaseStartProgress = curProgress;
      }
    }
    if (shouldCommit) {
      const targetOffset = forward ? -w : w;
      const isRel = this.activeRenderMode === 'SIMULATION' && this.curlState.isReleased();
      const dur = isRel
        ? computeSimulationReleaseDurationMs(Math.max(0, 1 - curProgress) * w, w, true, velX)
        : Math.max(180, Math.min(340, computeModeCommitDurationMs(modeWire, Math.abs(targetOffset - this.dragOffsetVp), w, velX)));
      const session = this.fsm.beginSettleCommit(
        forward ? 'NEXT' : 'PREV',
        this.activeFromBuf.key,
        this.activeToBuf.key,
        slots.current.chapterIndex,
        slots.current.startPageIndex,
        targetSpread.chapterIndex,
        targetSpread.startPageIndex,
        curProgress,
        this.readMonotonicMs(),
        dur,
        isRel,
      );
      this.activeSessionId = session !== null ? session.sessionId : 0;
      this.ensureVsyncRunning();
    } else {
      const isRel = this.activeRenderMode === 'SIMULATION' && this.curlState.isReleased();
      const dur = isRel
        ? computeSimulationReleaseDurationMs(curProgress * w, w, false, velX)
        : Math.max(160, Math.min(280, computeModeCancelDurationMs(modeWire, Math.abs(this.dragOffsetVp), w)));
      const session = this.fsm.beginSettleCancel(this.readMonotonicMs(), dur, isRel);
      this.activeSessionId = session !== null ? session.sessionId : 0;
      this.ensureVsyncRunning();
    }
  }

  build() {
    Stack() {
      NodeContainer(this.nodeController)
        .width('100%')
        .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.bgHex)
    .clip(true)
    .onAreaChange((_oldVal: Area, newVal: Area) => {
      const w = typeof newVal.width === 'number' ? newVal.width : Number(newVal.width);
      const h = typeof newVal.height === 'number' ? newVal.height : Number(newVal.height);
      this.handleContainerSized(w, h);
    })
    .onTouch((event: TouchEvent) => {
      if (!this.isLongPressSelecting) {
        return;
      }
      if (event.type === TouchType.Move) {
        if (event.touches.length > 0) {
          const t = event.touches[0];
          if (this.onLongPressMovePoint !== null) {
            this.onLongPressMovePoint(t.x, t.y);
          }
        }
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.isLongPressSelecting = false;
        if (this.onLongPressEnd !== null) {
          this.onLongPressEnd();
        }
      }
    })
    .priorityGesture(
      GestureGroup(
        GestureMode.Exclusive,
        LongPressGesture({ repeat: false, duration: 400 })
          .onAction((event: GestureEvent) => {
            if (this.hasOverlayOpen() || this.onLongPressPoint === null) {
              return;
            }
            const finger = event.fingerList.length > 0 ? event.fingerList[0] : null;
            if (finger === null) {
              return;
            }
            this.isPanDragging = false;
            this.isLongPressSelecting = true;
            this.onLongPressPoint(finger.localX, finger.localY);
          }),
        PanGesture({ fingers: 1, direction: PanDirection.All, distance: 8 })
          .onActionStart((event: GestureEvent) => {
            this.handlePanStart(event);
          })
          .onActionUpdate((event: GestureEvent) => {
            this.handlePanUpdate(event);
          })
          .onActionEnd((event: GestureEvent) => {
            this.handlePanEnd(event);
          })
          .onActionCancel(() => {
            if (this.isPanDragging && this.activeRenderMode === 'SIMULATION' && this.lockedDirection !== 'NONE') {
              this.handlePanEndCoords(this.dragOffsetVp);
            } else {
              this.isPanDragging = false;
              this.interruptAndCommitIfNeeded();
              this.renderIdleCurrentFrame(false);
            }
          }),
        TapGesture({ count: 1 })
          .onAction((event: GestureEvent) => {
            const finger = event.fingerList.length > 0 ? event.fingerList[0] : null;
            if (finger === null) {
              return;
            }
            this.handleTapPoint(finger.localX, finger.localY);
          }),
      ),
    )
  }
}
