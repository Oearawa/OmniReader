import { describe, it, expect } from '@ohos/hypium';
import {
  applySimulationSpineTension,
  Book,
  clampReaderSettings,
  computeEffectiveDragSpan,
  computeModeCancelDurationMs,
  computeModeCommitDurationMs,
  computeRelativeDragProgress,
  DragDirectionLock,
  easeForPageTurnMode,
  HighlightNoteRecord,
  ReaderPageTurnMode,
  resolvePageTurnLayerPlan,
  resolvePageTurnModeProfile,
  shouldCommitModeTurn,
  shouldCommitSimulationProgress,
  SLOT_CURRENT,
  SLOT_NEXT,
  SLOT_PREV,
  ThreeSlotBufferPool,
} from 'core_model';
import {
  ExternalChapterSource,
  PageSpreadSnapshot,
  RenderedLine,
  RenderedPage,
  TextMeasurer,
  TxtReaderEngine,
  buildScrollChapterStream,
  cloneTypographyConfig,
  computeTypographySignature,
  createDefaultTypographyConfig,
  extractEpubStructuredText,
  findScrollPageIndexAtY,
  findVisibleScrollLineRange,
  mapReaderSettingsToEpubRenderConfig,
  paginateTxtChapter,
  resolvePagedColumnMetrics,
  resolveSymmetricDualColumnGutter,
} from 'engine_reader';
import {
  computeDualSpinePhaseGeometry,
  computeDualSpineSoftPageMesh,
  computeFooterTitleMaxWidth,
  computeMonotonicAnimStep,
  computeSimulationCurlBezierSpec,
  computeSimulationFoldGeometry,
  computeSimulationReleaseDurationMs,
  computeSingleColumnRollGeometry,
  easeSimulationReleaseProgress,
  hexToRgba0,
  resolveAuthoritativeViewportVp,
  resolveTxtThemePalette,
  SimulationCurlGestureState,
  SPINE_MESH_FULL_COLS,
  SPINE_MESH_HALF_COLS,
  SPINE_MESH_ROWS,
  SPINE_MESH_VERTEX_COUNT,
} from '../main/ets/reader/TxtPageTurnRenderer';
import {
  buildDualColumnBlocks,
  computeCenterSpinePeakAlpha,
  computeDualColumnSlideTransforms,
  computeDualColumnSnapshotScale,
  DualColumnAnnotationContext,
  DualColumnSnapshotCache,
  DualColumnTextSpan,
  resolveCurlNodeContainerVisibility,
  resolveDualColumnOverlayVisibility,
  resolveDualColumnTurnDispatch,
  shouldAllowSimulationSnapshotCapture,
  shouldHideCurrLayerForCurl,
  SIM_SNAPSHOT_POST_TURN_DELAY_MS,
} from '../main/ets/reader/DualColumnSpreadModel';
import {
  FiveSlotSpreadLru,
  HarmonyPagedFsm,
  computeRasterFooterTitleMaxWidthPx,
  computeTwoPageSlideRects,
  hitTestSpreadIllustration,
  shouldUseTextBlobFastPath,
} from '../main/ets/reader/HarmonyPagedFsm';
import {
  resolveReaderLayoutSpec,
} from '../main/ets/reader/ReaderKitConfigMapper';
import {
  ChapterWindowSwitchCoordinator,
  OnlineReaderKitBoundaryController,
  SerialSessionQueue,
  buildChapterWindowText,
  buildReaderKitChapterPath,
  buildReaderKitWindowEpubPath,
  buildReaderKitSandboxBookDir,
  buildReaderKitSandboxBookPath,
  buildReaderKitSetting,
  mapFlipModeToReaderKit,
  normalizeReaderKitThemeColor,
  resolveReaderKitRoute,
  resolveReaderKitScaledDensity,
  resolveReaderKitViewportPx,
} from '../main/ets/reader/ReaderKitConfigMapper';
import {
  SCROLL_FADE_HEIGHT_VP,
  ScrollChapterLoadCoordinator,
  ScrollProgrammaticSyncGuard,
  buildChapterScrollBlocks,
  buildScrollItemKey,
  buildScrollRenderStyleKey,
  buildStyledTextSegments,
  computeScrollChromeLayout,
  findNearestBlockIndexForCharOffset,
} from '../main/ets/reader/HarmonyScrollListReader';
import { shouldHideScrollSystemBars } from '../main/ets/common/WindowSystemBarHelper';

class MockScrollTextMeasurer implements TextMeasurer {
  readonly lineHeightPx: number = 24;

  measureCharWidth(_ch: string): number {
    return 18;
  }

  measureTextWidth(t: string): number {
    return t.length * 18;
  }
}

class MockScrollChapterSource implements ExternalChapterSource {
  remoteCalls: number = 0;

  async loadChapterContent(chapterIndex: number): Promise<string> {
    this.remoteCalls += 1;
    return `第${chapterIndex + 1}章正文\n第一段测试内容。\n第二段测试内容。`;
  }
}

export default function pageTurnVisualAndGestureTest(): void {
  describe('PageTurnVisualAndGestureTest', () => {
    it('computeFooterTitleMaxWidth_enforcesSingleAndTwoColumnCaps', 0, () => {
      const single = computeFooterTitleMaxWidth(400, 400, 60, 1);
      expect(single <= 240.01 && single >= 239.9).assertTrue();

      const singleTight = computeFooterTitleMaxWidth(200, 200, 110, 1);
      expect(singleTight <= 82).assertTrue();

      const twoCol = computeFooterTitleMaxWidth(900, 430, 60, 2);
      expect(Math.abs(twoCol - 430 * 0.85) < 0.5).assertTrue();
    });

    it('simulationCurlGestureState_clampsExtremeDragCoordinates', 0, () => {
      const w = 400;
      const h = 800;

      const topState = new SimulationCurlGestureState();
      topState.beginGesture(40, h);
      topState.dragTo(-2000, 2000, h);
      const gtTop = topState.computeGrabAndTarget(w, h, 0.8, false);
      const txTop = gtTop[1].x;
      const tyTop = gtTop[1].y;
      expect(txTop >= -1.02 * w - 0.1).assertTrue();
      expect(txTop < w).assertTrue();
      expect(tyTop >= 0 && tyTop <= h + 0.1).assertTrue();
      expect(Math.hypot(txTop, tyTop - gtTop[0].y) <= w + 0.5).assertTrue();

      const bottomState = new SimulationCurlGestureState();
      bottomState.beginGesture(760, h);
      bottomState.dragTo(-2000, -1000, h);
      const gtBottom = bottomState.computeGrabAndTarget(w, h, 0.8, false);
      const txBot = gtBottom[1].x;
      const tyBot = gtBottom[1].y;
      expect(txBot >= -1.02 * w - 0.1).assertTrue();
      expect(tyBot >= 0 && tyBot <= h + 0.1).assertTrue();
      expect(Math.hypot(txBot, tyBot - gtBottom[0].y) <= w + 0.5).assertTrue();

      const midState = new SimulationCurlGestureState();
      midState.beginGesture(400, h);
      midState.dragTo(100, 790, h);
      const gtMid = midState.computeGrabAndTarget(w, h, 0.5, false);
      expect(gtMid[1].y > gtMid[0].y).assertTrue();
      expect(Math.hypot(gtMid[1].x, gtMid[1].y - gtMid[0].y) <= w + 0.5).assertTrue();
    });

    it('prevSimulationCurl_growsMonotonicallyFromLeftWithZeroReleaseJump', 0, () => {
      const w = 400;
      const h = 800;
      const state = new SimulationCurlGestureState();
      state.beginGesture(700, h);

      const stages: number[] = [0.05, 0.25, 0.5, 0.75, 0.95];
      let prevMidX = -1e9;
      let lastTx = 0;
      let lastTy = 0;
      for (let i = 0; i < stages.length; i++) {
        const p = stages[i];
        state.dragTo(w * p, 700 - 120 * p, h);
        const gt = state.computeGrabAndTarget(w, h, p, true);
        const gx = gt[0].x;
        const tx = gt[1].x;
        const ty = gt[1].y;
        const midX = (gx + tx) * 0.5;
        expect(Math.abs(gx - w) < 0.01).assertTrue();
        expect(gx > tx).assertTrue();
        expect(midX > prevMidX).assertTrue();
        prevMidX = midX;
        lastTx = tx;
        lastTy = ty;
      }

      state.release();
      const firstRel = state.computeGrabAndTarget(w, h, 0.95, true);
      expect(Math.abs(firstRel[1].x - lastTx) < 0.01).assertTrue();
      expect(Math.abs(firstRel[1].y - lastTy) < 0.01).assertTrue();
    });

    it('typographySignature_mutatesOnFontLineHeightFamilyAndIndent', 0, () => {
      const base = createDefaultTypographyConfig(1);
      const baseSig = computeTypographySignature(base);

      const bigger = createDefaultTypographyConfig(1);
      bigger.fontSizeVp = 24;
      expect(computeTypographySignature(bigger) !== baseSig).assertTrue();

      const looser = createDefaultTypographyConfig(1);
      looser.lineSpacingMultiplier = 2.0;
      expect(computeTypographySignature(looser) !== baseSig).assertTrue();

      const serif = createDefaultTypographyConfig(1);
      serif.fontFamilyCss = 'serif';
      expect(computeTypographySignature(serif) !== baseSig).assertTrue();

      const noIndent = createDefaultTypographyConfig(1);
      noIndent.firstLineIndentEm = 0;
      expect(computeTypographySignature(noIndent) !== baseSig).assertTrue();
    });

    it('pageTurnPhysics_differentiatesSlideAndSimulationAndMigratesLegacyCover', 0, () => {
      // Legacy 'cover' silently maps to 'slide' in both physics profile and settings clamping
      expect(clampReaderSettings({ pageTurnMode: 'cover' }).pageTurnMode).assertEqual('slide');
      expect(resolvePageTurnModeProfile('cover').modeWire).assertEqual('slide');
      expect(resolvePageTurnModeProfile('slide').commitDistanceRatio).assertEqual(0.20);
      expect(resolvePageTurnModeProfile('simulation').commitDistanceRatio).assertEqual(0.22);
      expect(resolvePageTurnModeProfile('simulation').commitVelocityThreshold).assertEqual(400);
      expect(resolvePageTurnModeProfile('simulation').minVelocityCommitDistanceRatio).assertEqual(0.04);

      const sDur = computeModeCommitDurationMs('slide', 320, 400);
      const simDur = computeModeCommitDurationMs('simulation', 320, 400);
      expect(sDur >= 280 && sDur <= 360).assertTrue();
      expect(simDur >= 310 && simDur <= 340).assertTrue();
      expect(Math.abs(sDur - simDur) <= 30).assertTrue();

      expect(computeModeCancelDurationMs('slide', 200, 400) >= 180).assertTrue();
      expect(easeForPageTurnMode('simulation', 0)).assertEqual(0);
      expect(easeForPageTurnMode('simulation', 1)).assertEqual(1);
      expect(easeForPageTurnMode('simulation', Number.NaN)).assertEqual(0);
      const slideQ = easeForPageTurnMode('slide', 0.25);
      expect(slideQ >= 0.20 && slideQ <= 0.78).assertTrue();
      expect(applySimulationSpineTension(20, 400) > 20).assertTrue();
    });

    it('prevSimulationRelease_convergesWithoutHorizontalCreaseFlip', 0, () => {
      const w = 1080;
      const h = 2400;
      const yOffsets = [-0.4 * h, 0.4 * h];
      const xFracs = [0.7, 0.85, 0.95, 0.99];
      for (let yi = 0; yi < yOffsets.length; yi++) {
        for (let xi = 0; xi < xFracs.length; xi++) {
          const state = new SimulationCurlGestureState();
          state.beginGesture(h * 0.5, h);
          const fy = Math.max(0, Math.min(h, h * 0.5 + yOffsets[yi]));
          state.dragTo(w * xFracs[xi], fy, h, w);
          state.computeGrabAndTarget(w, h, 0.5, true);
          state.release();
          for (let step = 6; step <= 10; step++) {
            const gt = state.computeGrabAndTarget(w, h, step / 10, true);
            const absDx = Math.max(1, gt[0].x - gt[1].x);
            const absDy = Math.abs(gt[1].y - gt[0].y);
            const deg = (Math.atan2(absDy, absDx) * 180) / Math.PI;
            expect(deg <= 36.1).assertTrue();
          }
        }
      }
    });

    it('simulationCurl_freeDragArcContinuousAndSpineSafe', 0, () => {
      const w = 1080;
      const h = 2400;
      const state = new SimulationCurlGestureState();
      state.beginGesture(h * 0.5, h);
      let prevAngle = Number.NaN;
      for (let i = 0; i <= 20; i++) {
        const t = i / 20;
        const fx = w * (0.6 - 0.1 * Math.sin(t * Math.PI));
        const fy = h * (0.25 + 0.5 * t);
        state.dragTo(fx, fy, h, w);
        const gt = state.computeGrabAndTarget(w, h, 0.45, false);
        const gx = gt[0].x;
        const gy = gt[0].y;
        const tx = gt[1].x;
        const ty = gt[1].y;
        expect(Number.isFinite(tx) && Number.isFinite(ty)).assertTrue();
        expect(Math.hypot(tx, ty - gy) <= w + 1).assertTrue();
        const angle = Math.atan2(gy - ty, gx - tx);
        if (!Number.isNaN(prevAngle)) {
          expect(Math.abs(angle - prevAngle) < 0.35).assertTrue();
        }
        prevAngle = angle;
      }
    });

    it('simulationCurl_tapHorizontal_middleFlat_lowerDiagonalNaturalTilt', 0, () => {
      const w = 1080;
      const h = 2400;
      const tapState = new SimulationCurlGestureState();
      const tapGt = tapState.computeGrabAndTarget(w, h, 0.5, false);
      expect(Math.abs(tapGt[0].y - h * 0.5) < 0.01).assertTrue();
      expect(Math.abs(tapGt[1].y - tapGt[0].y) < 0.01).assertTrue();

      const midDrag = new SimulationCurlGestureState();
      midDrag.beginGesture(h * 0.5, h);
      midDrag.dragTo(w * 0.45, h * 0.5, h, w);
      const midGt = midDrag.computeGrabAndTarget(w, h, 0.55, false);
      const midTilt = (Math.atan2(Math.abs(midGt[1].y - midGt[0].y), Math.max(1, midGt[0].x - midGt[1].x)) * 180) / Math.PI;
      expect(midTilt < 5.0).assertTrue();

      const diagDrag = new SimulationCurlGestureState();
      diagDrag.beginGesture(h * 0.82, h);
      diagDrag.dragTo(w * 0.45, h * 0.52, h, w);
      const diagGt = diagDrag.computeGrabAndTarget(w, h, 0.55, false);
      const diagTilt = (Math.atan2(Math.abs(diagGt[1].y - diagGt[0].y), Math.max(1, diagGt[0].x - diagGt[1].x)) * 180) / Math.PI;
      expect(diagTilt > 18.0 && diagTilt <= 45.1).assertTrue();

      diagDrag.release();
      const relMid = diagDrag.computeGrabAndTarget(w, h, 0.72, false);
      expect(Number.isFinite(relMid[1].x) && Number.isFinite(relMid[1].y)).assertTrue();
      expect(Math.abs(relMid[1].y - relMid[0].y) > 40).assertTrue();
    });

    it('scrollStream_buildsContinuousHeaderlessLinesAndBinarySearches', 0, () => {
      const line1: RenderedLine = {
        text: 'Line 1',
        x: 0,
        y: 40,
        startCharOffset: 0,
        endCharOffset: 6,
        isParagraphFirstLine: true,
        isParagraphLastLine: false,
        contentWidthPx: 100,
        targetWidthPx: 100,
        extraLetterSpacingVp: 0,
      };
      const line2: RenderedLine = {
        text: 'Line 2',
        x: 0,
        y: 80,
        startCharOffset: 6,
        endCharOffset: 12,
        isParagraphFirstLine: false,
        isParagraphLastLine: true,
        contentWidthPx: 100,
        targetWidthPx: 100,
        extraLetterSpacingVp: 0,
      };
      const line3: RenderedLine = {
        text: 'Line 3',
        x: 0,
        y: 40,
        startCharOffset: 20,
        endCharOffset: 26,
        isParagraphFirstLine: true,
        isParagraphLastLine: true,
        contentWidthPx: 100,
        targetWidthPx: 100,
        extraLetterSpacingVp: 0,
      };
      const p0: RenderedPage = {
        pageIndex: 0,
        chapterIndex: 0,
        startCharOffset: 0,
        endCharOffset: 20,
        anchorText: 'Line 1',
        lines: [line1, line2],
        images: [],
      };
      const p1: RenderedPage = {
        pageIndex: 1,
        chapterIndex: 0,
        startCharOffset: 20,
        endCharOffset: 40,
        anchorText: 'Line 3',
        lines: [line3],
        images: [],
      };
      const pages: RenderedPage[] = [p0, p1];
      const stream = buildScrollChapterStream(0, '第一章', pages, 40, 20);
      expect(stream.lines.length).assertEqual(3);
      expect(stream.lines[1].yVp > stream.lines[0].yVp).assertTrue();
      expect(stream.lines[2].yVp > stream.lines[1].yVp).assertTrue();
      const visible = findVisibleScrollLineRange(stream.lines, 0, 100, 40);
      expect(visible.end >= visible.start).assertTrue();
      expect(findScrollPageIndexAtY(stream.lines, stream.lines[2].yVp)).assertEqual(1);
    });

    it('consecutiveNextAndPrevTurns_zeroFlashBackUnderFullAndInterruptedTransitions', 0, () => {
      const renderedPages = new Map<string, number>();
      const pool = new ThreeSlotBufferPool<number>(
        () => 0,
        () => {},
        (buf: number, key: string) => {
          const p = Number.parseInt(key.substring(1), 10);
          renderedPages.set(key, p);
          return buf;
        }
      );
      const slotPage = (slotIdx: number): number => {
        const k = pool.getSlotKey(slotIdx);
        if (k === null) return -1;
        return renderedPages.get(k) ?? -1;
      };

      let curPage = 12;
      pool.ensureSlots(`p${curPage - 1}`, `p${curPage}`, `p${curPage + 1}`, 400, 800);
      const nextSeq: number[] = [slotPage(SLOT_CURRENT)];
      for (let i = 0; i < 4; i++) {
        const startPage = curPage;
        const plan = resolvePageTurnLayerPlan('cover', 400, -60, 'NEXT' as DragDirectionLock);
        expect(slotPage(plan.topSlot)).assertEqual(startPage);
        expect(slotPage(plan.bottomSlot)).assertEqual(startPage + 1);
        curPage += 1;
        pool.rotateNext(`p${curPage + 1}`, 400, 800);
        expect(slotPage(SLOT_CURRENT)).assertEqual(curPage);
        expect(slotPage(SLOT_PREV)).assertEqual(curPage - 1);
        expect(slotPage(SLOT_NEXT)).assertEqual(curPage + 1);
        nextSeq.push(slotPage(SLOT_CURRENT));
      }
      expect(nextSeq.join(',')).assertEqual('12,13,14,15,16');

      const prevSeq: number[] = [slotPage(SLOT_CURRENT)];
      for (let i = 0; i < 4; i++) {
        const startPage = curPage;
        const plan = resolvePageTurnLayerPlan('cover', 400, 60, 'PREV' as DragDirectionLock);
        expect(slotPage(plan.topSlot)).assertEqual(startPage - 1);
        expect(slotPage(plan.bottomSlot)).assertEqual(startPage);
        expect(slotPage(plan.topSlot) !== startPage - 2).assertTrue();
        expect(slotPage(plan.bottomSlot) !== startPage - 2).assertTrue();
        curPage -= 1;
        pool.rotatePrev(`p${curPage - 1}`, 400, 800);
        expect(slotPage(SLOT_CURRENT)).assertEqual(curPage);
        expect(slotPage(SLOT_PREV)).assertEqual(curPage - 1);
        expect(slotPage(SLOT_NEXT)).assertEqual(curPage + 1);
        prevSeq.push(slotPage(SLOT_CURRENT));
      }
      expect(prevSeq.join(',')).assertEqual('16,15,14,13,12');
    });

    it('scrollFadeEndpointMatchesBgRgbWithZeroAlphaAndFooterTitleNotOverTruncated', 0, () => {
      expect(hexToRgba0('#F7F1E3')).assertEqual('rgba(247,241,227,0)');
      expect(hexToRgba0('#CCE8CF')).assertEqual('rgba(204,232,207,0)');
      expect(hexToRgba0('#141416')).assertEqual('rgba(20,20,22,0)');
      const maxTitleW = computeFooterTitleMaxWidth(360, 360, 48, 1);
      expect(maxTitleW >= 210).assertTrue();
    });

    it('unfoldViewportResolution_keepsCanvasDimensionsAuthoritativeAndReusesThreeSlots', 0, () => {
      // Before Canvas.onAreaChange updates canvasWidth (400vp -> 840vp), windowWidthVp=840 must NOT force dual-column into 400vp
      const preAreaDims = resolveAuthoritativeViewportVp(400, 860, 840, 860, 'lg');
      expect(preAreaDims[0]).assertEqual(400);
      expect(preAreaDims[1]).assertEqual(860);

      // Once Canvas.onAreaChange updates canvasWidth=840, both dimensions and column count match full unfolded width
      const unfoldedDims = resolveAuthoritativeViewportVp(840, 860, 840, 860, 'lg');
      expect(unfoldedDims[0]).assertEqual(840);
      expect(unfoldedDims[1]).assertEqual(860);

      // ThreeSlotBufferPool reuses exactly 3 slots across consecutive turns without extra allocations
      const pool = new ThreeSlotBufferPool<number>(
        () => 1,
        () => {},
        (buf: number) => buf
      );
      pool.ensureSlots('p0', 'p1', 'p2', 840, 860);
      expect(pool.bufferAllocations).assertEqual(3);
      pool.rotateNext('p3', 840, 860);
      pool.rotateNext('p4', 840, 860);
      pool.rotatePrev('p1', 840, 860);
      expect(pool.bufferAllocations).assertEqual(3);
    });

    it('scrollList_styleKeyRefreshesOnTypographyAndPaletteAndProgrammaticGuardBlocksOverwrite', 0, () => {
      const baseTypo = createDefaultTypographyConfig(1);
      const sepiaPal = resolveTxtThemePalette('sepia', []);
      const darkPal = resolveTxtThemePalette('dark', []);

      const baseStyleKey = buildScrollRenderStyleKey(baseTypo, sepiaPal);
      const blocks = buildChapterScrollBlocks(2, '第三章', '段落一。\n\n段落二。', baseTypo.firstLineIndentEm);
      const baseItemKey = buildScrollItemKey(blocks[1], baseStyleKey);

      // Font size change mutates key
      const biggerTypo = createDefaultTypographyConfig(1);
      biggerTypo.fontSizeVp = baseTypo.fontSizeVp + 4;
      expect(buildScrollItemKey(blocks[1], buildScrollRenderStyleKey(biggerTypo, sepiaPal)) !== baseItemKey).assertTrue();

      // Line height change mutates key
      const looserTypo = createDefaultTypographyConfig(1);
      looserTypo.lineSpacingMultiplier = baseTypo.lineSpacingMultiplier + 0.3;
      expect(buildScrollItemKey(blocks[1], buildScrollRenderStyleKey(looserTypo, sepiaPal)) !== baseItemKey).assertTrue();

      // Font family change mutates key
      const serifTypo = createDefaultTypographyConfig(1);
      serifTypo.fontFamilyCss = 'serif';
      expect(buildScrollItemKey(blocks[1], buildScrollRenderStyleKey(serifTypo, sepiaPal)) !== baseItemKey).assertTrue();

      // Indent change mutates key
      const noIndentTypo = createDefaultTypographyConfig(1);
      noIndentTypo.firstLineIndentEm = 0;
      expect(buildScrollItemKey(blocks[1], buildScrollRenderStyleKey(noIndentTypo, sepiaPal)) !== baseItemKey).assertTrue();

      // Palette theme change mutates key
      expect(buildScrollItemKey(blocks[1], buildScrollRenderStyleKey(baseTypo, darkPal)) !== baseItemKey).assertTrue();

      // Programmatic scroll guard blocks onScrollIndex overwrite during mount/jump and unlocks after settle
      const guard = new ScrollProgrammaticSyncGuard();
      expect(guard.shouldSuppressCallback(1000)).assertFalse();
      guard.beginProgrammaticScroll(1000, 200);
      expect(guard.shouldSuppressCallback(1020)).assertTrue();
      guard.markProgrammaticScrollDispatched(1024, 96);
      expect(guard.shouldSuppressCallback(1100)).assertTrue();
      expect(guard.shouldSuppressCallback(1250)).assertFalse();

      // Full-bleed waterfall scroll chrome: zero header, zero footer, zero fade, zero top/bottom safe-area spacer
      const chrome = computeScrollChromeLayout(38, 28, 36);
      expect(SCROLL_FADE_HEIGHT_VP).assertEqual(0);
      expect(chrome.headerHeightVp).assertEqual(0);
      expect(chrome.footerHeightVp).assertEqual(0);
      expect(chrome.fadeHeightVp).assertEqual(0);
      expect(chrome.topSpacerHeightVp).assertEqual(0);
      expect(chrome.bottomSpacerHeightVp).assertEqual(0);
      expect(chrome.showHeader).assertFalse();
      expect(chrome.showFooter).assertFalse();
    });

    it('scrollToPagination_preservesExactScrolledAnchorWithoutReverting', 0, async () => {
      // Verify ScrollProgrammaticSyncGuard never leaks suppression even on double beginProgrammaticScroll
      const guard = new ScrollProgrammaticSyncGuard();
      guard.beginProgrammaticScroll(1000, 180);
      guard.beginProgrammaticScroll(1000, 180);
      guard.markProgrammaticScrollDispatched(1024, 96);
      expect(guard.shouldSuppressCallback(1200)).assertFalse();

      // Open real TxtReaderEngine with 6+ pages, start on page 1, simulate scrolling 3 pages down to page 4, then sync back to pagination
      const paragraphs: string[] = [];
      for (let i = 0; i < 60; i++) {
        paragraphs.push(`第${i + 1}段测试正文内容，用于验证滚动模式向后推进多页后切回仿真或平移分页模式时精确停留在目标页码绝不倒退。`);
      }
      const rawText = `第一章 滚动重锚测试\n${paragraphs.join('\n')}`;
      const engine = new TxtReaderEngine();
      await engine.openWithRawText(
        {
          bookId: 'scroll_reanchor_book',
          title: '滚动重锚测试',
          author: 'Tester',
          format: 'TXT',
          sourceType: 'LOCAL',
          totalChapters: 1,
          progressRatio: 0,
          addedAt: 1,
          lastReadAt: 1,
        },
        rawText,
        null
      );
      const measurer: TextMeasurer = new MockScrollTextMeasurer();
      engine.updateLayout(360, 640, measurer, createDefaultTypographyConfig(1));
      const pages = engine.getState().pages;
      expect(pages.length >= 6).assertTrue();

      // Start at page 1, then scroll down 3 pages to page 4
      expect(engine.syncScrollChapterAndOffset(0, pages[1].startCharOffset)).assertTrue();
      expect(engine.getState().currentPageIndex).assertEqual(1);

      const scrolledOffset = pages[4].startCharOffset;
      expect(engine.syncScrollChapterAndOffset(0, scrolledOffset)).assertTrue();
      // Switching back to simulation/slide MUST land strictly on page 4, never revert to page 1
      expect(engine.getState().currentPageIndex).assertEqual(4);
      const slots = engine.getFrameSlots();
      expect(slots.current !== null && slots.current.startPageIndex === 4).assertTrue();
      expect(slots.prev !== null && slots.prev.startPageIndex === 3).assertTrue();
      expect(slots.next !== null && slots.next.startPageIndex === 5).assertTrue();
    });

    it('scrollWaterfall_immersiveSystemBarsAndPublisherUnifiedPhysics', 0, () => {
      // Immersive system bar hiding ONLY active in scroll mode when HUD is closed
      expect(shouldHideScrollSystemBars('scroll', false)).assertTrue();
      expect(shouldHideScrollSystemBars('scroll', true)).assertFalse();
      expect(shouldHideScrollSystemBars('slide', false)).assertFalse();
      expect(shouldHideScrollSystemBars('simulation', false)).assertFalse();
      expect(shouldHideScrollSystemBars('none', false)).assertFalse();

      // Unified Publisher & Purified commit thresholds (simulation: 0.28W / 620vp/s / min 0.08W; slide: 0.20W / 380vp/s / min 0.04W)
      expect(shouldCommitModeTurn('simulation', -120, 0, 400, true)).assertTrue();
      expect(shouldCommitModeTurn('simulation', -80, 0, 400, true)).assertFalse();
      expect(shouldCommitModeTurn('simulation', -10, -680, 400, true)).assertFalse();
      expect(shouldCommitModeTurn('simulation', -24, -450, 400, true)).assertTrue();
      expect(shouldCommitModeTurn('slide', -85, 0, 400, true)).assertTrue();
      expect(shouldCommitModeTurn('slide', -50, 0, 400, true)).assertFalse();
      expect(shouldCommitModeTurn('slide', -20, -350, 400, true)).assertFalse();
      expect(shouldCommitModeTurn('slide', -20, -400, 400, true)).assertTrue();
    });

    it('legacyPublisherMigration_and_epubRichNativeTypography', 0, () => {
      // 1. Legacy 'publisher' silently migrates to unified 'purified' native mode
      const migrated = clampReaderSettings({ typographyMode: 'publisher' });
      expect(migrated.typographyMode).assertEqual('purified');
      const epubCfg = mapReaderSettingsToEpubRenderConfig(migrated, false, 'paginated', 0, 0, []);
      expect(epubCfg.typographyMode).assertEqual('purified');

      // 2. Rich EPUB XHTML parsing, pagination, and scroll-list block conversion
      const xhtml = [
        '<html><head><style>p { color: #ff00ff; background: #000; }</style></head><body>',
        '<h1>第一卷 序幕</h1>',
        '<h2>第一章 风起</h2>',
        '<h3>小节一</h3>',
        '<blockquote style="color:#ff0000"><p>引语段落内容</p></blockquote>',
        '<p>普通正文<strong>加粗词</strong>以及<em>斜体词</em>结束。</p>',
        '<p style="text-align:center">居中诗句</p>',
        '<p align="right">右对齐落款</p>',
        '<hr/>',
        '<figure><img src="../images/scene.jpg" alt="插画"/><figcaption>图注说明文字</figcaption></figure>',
        '</body></html>',
      ].join('\n');
      const structured = extractEpubStructuredText(xhtml, 'OEBPS/Text/ch01.xhtml');
      expect(structured.includes('#ff00ff')).assertFalse();

      const measurer: TextMeasurer = new MockScrollTextMeasurer();
      const cfg = createDefaultTypographyConfig(1);
      const pages = paginateTxtChapter(0, structured, 400, 640, measurer, cfg, () => 1.0);
      const allLines: RenderedLine[] = [];
      let imgCount = 0;
      let imgPageIndex = -1;
      let imgY = -1;
      let imgH = 0;
      for (let pi = 0; pi < pages.length; pi++) {
        for (let li = 0; li < pages[pi].lines.length; li++) {
          allLines.push(pages[pi].lines[li]);
        }
        const imgs = pages[pi].images ?? [];
        for (let ii = 0; ii < imgs.length; ii++) {
          imgCount += 1;
          imgPageIndex = pages[pi].pageIndex;
          imgY = imgs[ii].y;
          imgH = imgs[ii].height;
        }
      }

      const h1 = allLines.find((l: RenderedLine) => l.blockKind === 'H1');
      const h2 = allLines.find((l: RenderedLine) => l.blockKind === 'H2');
      const h3 = allLines.find((l: RenderedLine) => l.blockKind === 'H3');
      expect(h1 !== undefined && h1.fontScale === 1.35 && h1.isBold === true && h1.x === 0).assertTrue();
      expect(h2 !== undefined && h2.fontScale === 1.2 && h2.isBold === true).assertTrue();
      expect(h3 !== undefined && h3.fontScale === 1.1 && h3.isBold === true).assertTrue();

      const bq = allLines.find((l: RenderedLine) => l.blockKind === 'BLOCKQUOTE');
      expect(bq !== undefined && bq.x > 0).assertTrue();

      const richBody = allLines.find((l: RenderedLine) => l.text.includes('加粗词'));
      expect(richBody !== undefined).assertTrue();
      if (richBody !== undefined) {
        const spans = richBody.inlineSpans ?? [];
        expect(spans.some((s) => s.bold)).assertTrue();
        expect(spans.some((s) => s.italic)).assertTrue();
        const segs = buildStyledTextSegments(richBody.text, spans);
        expect(segs.some((s) => s.bold && s.text.includes('加粗词'))).assertTrue();
        expect(segs.some((s) => s.italic && s.text.includes('斜体词'))).assertTrue();
      }

      const centered = allLines.find((l: RenderedLine) => l.text.includes('居中诗句'));
      expect(centered !== undefined && centered.align === 'CENTER' && centered.x > 0).assertTrue();

      const rightAligned = allLines.find((l: RenderedLine) => l.text.includes('右对齐落款'));
      expect(rightAligned !== undefined && rightAligned.align === 'RIGHT' && rightAligned.x > 0).assertTrue();

      expect(allLines.some((l: RenderedLine) => l.blockKind === 'HR')).assertTrue();
      const caption = allLines.find((l: RenderedLine) => l.blockKind === 'CAPTION');
      expect(caption !== undefined && caption.isMetaColor === true && Math.abs((caption.fontScale ?? 1) - 0.86) < 0.01).assertTrue();

      expect(imgCount).assertEqual(1);
      expect(imgPageIndex >= 1 && imgY === 0 && imgH > 0).assertTrue();

      // Scroll-list blocks preserve rich block kinds and inline spans
      const scrollBlocks = buildChapterScrollBlocks(0, '序幕', structured, 2);
      expect(scrollBlocks.some((b) => b.blockKind === 'H1')).assertTrue();
      expect(scrollBlocks.some((b) => b.blockKind === 'BLOCKQUOTE')).assertTrue();
      expect(scrollBlocks.some((b) => b.blockKind === 'HR')).assertTrue();
      expect(scrollBlocks.some((b) => b.inlineSpans.length > 0)).assertTrue();
    });

    it('readerKitConfigMapper_mapsFlipModeColorsViewportDensitySandboxAndScrollRoute', 0, () => {
      // 1. Route split: pagination -> READER_KIT, scroll -> SCROLL_WATERFALL
      expect(resolveReaderKitRoute('simulation')).assertEqual('READER_KIT');
      expect(resolveReaderKitRoute('slide')).assertEqual('READER_KIT');
      expect(resolveReaderKitRoute('none')).assertEqual('READER_KIT');
      expect(resolveReaderKitRoute('scroll')).assertEqual('SCROLL_WATERFALL');

      // 2. Flip mode mapping: simulation -> '0', slide/none -> '1'
      expect(mapFlipModeToReaderKit('simulation')).assertEqual('0');
      expect(mapFlipModeToReaderKit('slide')).assertEqual('1');
      expect(mapFlipModeToReaderKit('none')).assertEqual('1');

      // 3. Strict 6-digit hex & rgba(..., 1) color normalization
      expect(normalizeReaderKitThemeColor('#f6f1e7')).assertEqual('#F6F1E7');
      expect(normalizeReaderKitThemeColor('#CC123456')).assertEqual('#123456');
      expect(normalizeReaderKitThemeColor('#abc')).assertEqual('#AABBCC');
      expect(normalizeReaderKitThemeColor('rgba(18, 18, 18, 0.5)')).assertEqual('rgba(18, 18, 18, 1)');
      expect(normalizeReaderKitThemeColor('invalid', '#121212')).assertEqual('#121212');

      // 4. scaledDensity fallback & foldable unfold viewport vp -> px conversion
      expect(resolveReaderKitScaledDensity(3.25)).assertEqual(3.25);
      expect(resolveReaderKitScaledDensity(0)).assertEqual(1.0);
      expect(resolveReaderKitScaledDensity(-2)).assertEqual(1.0);
      expect(resolveReaderKitScaledDensity(Number.NaN)).assertEqual(1.0);

      const foldedPx = resolveReaderKitViewportPx(360, 780, 3.0);
      expect(foldedPx.widthPx).assertEqual(1080);
      expect(foldedPx.heightPx).assertEqual(2340);
      const unfoldedPx = resolveReaderKitViewportPx(720, 800, 3.0);
      expect(unfoldedPx.widthPx).assertEqual(2160);
      expect(unfoldedPx.heightPx).assertEqual(2400);

      // 5. Full ReaderSetting mapping (day sepia simulation + night dark slide)
      const sepiaPal = resolveTxtThemePalette('sepia', []);
      const daySetting = buildReaderKitSetting(
        20,
        1.75,
        'serif',
        sepiaPal,
        'simulation',
        unfoldedPx.widthPx,
        unfoldedPx.heightPx,
        3.0,
      );
      expect(daySetting.fontSize).assertEqual(20);
      expect(daySetting.lineHeight).assertEqual(1.75);
      expect(daySetting.flipMode).assertEqual('0');
      expect(daySetting.nightMode).assertFalse();
      expect(/^#[0-9A-F]{6}$/.test(daySetting.themeColor)).assertTrue();
      expect(/^#[0-9A-F]{6}$/.test(daySetting.fontColor)).assertTrue();
      expect(daySetting.viewPortWidth).assertEqual(2160);
      expect(daySetting.viewPortHeight).assertEqual(2400);
      expect(daySetting.scaledDensity).assertEqual(3.0);

      const darkPal = resolveTxtThemePalette('dark', []);
      const nightSetting = buildReaderKitSetting(
        18,
        1.6,
        'system',
        darkPal,
        'slide',
        1080,
        2340,
        0,
      );
      expect(nightSetting.flipMode).assertEqual('1');
      expect(nightSetting.nightMode).assertTrue();
      expect(nightSetting.scaledDensity).assertEqual(1.0);

      // 6. Isolated per-book sandbox directory & multi-format paths (epub/txt/mobi/azw3/online)
      const dirA = buildReaderKitSandboxBookDir('/data/storage/el2/base/haps/entry/files/', 'local:book-a');
      const dirB = buildReaderKitSandboxBookDir('/data/storage/el2/base/haps/entry/files', 'local:book-b');
      expect(dirA !== dirB).assertTrue();
      expect(dirA.endsWith('/reader_kit_books/local_book-a')).assertTrue();
      expect(buildReaderKitSandboxBookPath('/files', 'b1', 'epub')).assertEqual('/files/reader_kit_books/b1/book.epub');
      expect(buildReaderKitSandboxBookPath('/files', 'b2', 'mobi')).assertEqual('/files/reader_kit_books/b2/book.mobi');
      expect(buildReaderKitSandboxBookPath('/files', 'b3', 'azw3')).assertEqual('/files/reader_kit_books/b3/book.azw3');
      expect(buildReaderKitChapterPath('/files', 'web:99', 5)).assertEqual('/files/reader_kit_books/web_99/chapter_5_r0.txt');
      expect(buildReaderKitChapterPath('/files', 'web:99', 5, 3)).assertEqual('/files/reader_kit_books/web_99/chapter_5_r3.txt');
    });

    it('onlineReaderKitBoundary_switchesNextAndPrevChaptersAndStitchesWindow', 0, () => {
      // 1. Multi-chapter stitched window embeds prefetched next chapter seamlessly
      const single = buildChapterWindowText('第一章 初入江湖', '正文第一段。');
      expect(single.hasEmbeddedNextChapter).assertFalse();
      expect(single.combinedText.includes('第一章 初入江湖')).assertTrue();

      const stitched = buildChapterWindowText(
        '第一章 初入江湖',
        '正文第一段。',
        '第二章 阴阳神脉',
        '第二章正文内容。',
      );
      expect(stitched.hasEmbeddedNextChapter).assertTrue();
      expect(stitched.combinedText.includes('第一章 初入江湖')).assertTrue();
      expect(stitched.combinedText.includes('第二章 阴阳神脉')).assertTrue();

      // 2. Boundary controller: at end of Chapter 1 of 10 -> LOAD_NEXT_CHAPTER (never "没有下一页了")
      const ctrl = new OnlineReaderKitBoundaryController();
      ctrl.updateChapterBounds(0, 10);
      ctrl.updatePagePosition('3/3', 420, 0, 1);
      expect(ctrl.atChapterEnd).assertTrue();
      expect(ctrl.decideBoundaryFlip(true)).assertEqual('LOAD_NEXT_CHAPTER');
      expect(ctrl.decideBoundaryFlip(false)).assertEqual('NONE');

      // 3. TOC jump to Chapter 2 (index 1), page 1/4 -> prev triggers LOAD_PREV_CHAPTER, next stays in chapter
      ctrl.updateChapterBounds(1, 10);
      ctrl.updatePagePosition('1/4', 0, 0, 1);
      expect(ctrl.atChapterStart).assertTrue();
      expect(ctrl.atChapterEnd).assertFalse();
      expect(ctrl.decideBoundaryFlip(false)).assertEqual('LOAD_PREV_CHAPTER');
      expect(ctrl.decideBoundaryFlip(true)).assertEqual('NONE');

      // 4. While loading chapter, duplicate boundary triggers are blocked
      ctrl.isLoadingChapter = true;
      expect(ctrl.decideBoundaryFlip(false)).assertEqual('NONE');
      ctrl.isLoadingChapter = false;

      // 5. At final chapter (index 9 of 10) end -> NONE (legitimate end of book)
      ctrl.updateChapterBounds(9, 10);
      ctrl.updatePagePosition('5/5', 900, 0, 1);
      expect(ctrl.decideBoundaryFlip(true)).assertEqual('NONE');
    });

    it('onlineTocJump_updatesSandboxContentTitleAndDiscardsStaleSeq', 0, () => {
      const coord = new ChapterWindowSwitchCoordinator();
      // Open Chapter 1 (index 0)
      const seq1 = coord.beginChapterSwitch(0, '第1章 地狱灵芝');
      expect(coord.completeChapterSwitch(seq1, 0, '第1章 地狱灵芝', '第一章正文内容。')).assertTrue();
      expect(coord.displayedChapterIndex).assertEqual(0);
      expect(coord.displayedChapterTitle).assertEqual('第1章 地狱灵芝');
      expect(coord.displayedText.includes('第一章正文内容。')).assertTrue();
      const rev1 = coord.contentRevision;

      // User jumps via TOC to Chapter 4 (index 3), then quickly to Chapter 6 (index 5) before Chapter 4 resolves
      const seq4 = coord.beginChapterSwitch(3, '第4章 绝境逢生');
      const seq6 = coord.beginChapterSwitch(5, '第6章 破境而出');
      expect(coord.displayedChapterIndex).assertEqual(5);
      expect(coord.displayedChapterTitle).assertEqual('第6章 破境而出');

      // Stale Chapter 4 response arrives late -> MUST be discarded, never overwrites Chapter 6
      expect(coord.completeChapterSwitch(seq4, 3, '第4章 绝境逢生', '第四章旧正文。')).assertFalse();
      expect(coord.displayedChapterIndex).assertEqual(5);
      expect(coord.displayedChapterTitle).assertEqual('第6章 破境而出');

      // Chapter 6 resolves -> updates sandbox text, bumps contentRevision, keeps title/index in sync
      expect(coord.completeChapterSwitch(seq6, 5, '第6章 破境而出', '第六章最新正文。')).assertTrue();
      expect(coord.displayedChapterIndex).assertEqual(5);
      expect(coord.displayedChapterTitle).assertEqual('第6章 破境而出');
      expect(coord.displayedText.includes('第六章最新正文。')).assertTrue();
      expect(coord.contentRevision > rev1).assertTrue();

      // Background prefetch failure for Chapter 7 (index 6) MUST NOT pollute foreground error
      expect(coord.reportChapterError(6, '章节正文为空')).assertFalse();
      expect(coord.shouldShowBlockingError(false)).assertFalse();
    });

    it('onlineBoundaryGestures_routeSwipeTapAndVolumeToNextChapterInsteadOfNoNextPage', 0, () => {
      const ctrl = new OnlineReaderKitBoundaryController();
      // Online book at chapter 1 of 10, on last page of sandbox window (percentage footer 100.0%)
      ctrl.updateChapterBounds(0, 10);
      ctrl.updatePagePosition('100.0%', 980, 0, 1);
      expect(ctrl.atChapterEnd).assertTrue();
      expect(ctrl.decideGestureAction('SWIPE_LEFT')).assertEqual('REQUEST_NEXT_CHAPTER');
      expect(ctrl.decideGestureAction('TAP_RIGHT')).assertEqual('REQUEST_NEXT_CHAPTER');
      expect(ctrl.decideGestureAction('VOLUME_NEXT')).assertEqual('REQUEST_NEXT_CHAPTER');
      // Turning backward from last page stays inside current chapter
      expect(ctrl.decideGestureAction('SWIPE_RIGHT')).assertEqual('NATIVE_FLIP');

      // At start of chapter 2 of 10 -> backward gestures route to REQUEST_PREV_CHAPTER
      ctrl.updateChapterBounds(1, 10);
      ctrl.updatePagePosition('1/5', 0, 0, 1);
      expect(ctrl.atChapterStart).assertTrue();
      expect(ctrl.decideGestureAction('SWIPE_RIGHT')).assertEqual('REQUEST_PREV_CHAPTER');
      expect(ctrl.decideGestureAction('TAP_LEFT')).assertEqual('REQUEST_PREV_CHAPTER');
      expect(ctrl.decideGestureAction('VOLUME_PREV')).assertEqual('REQUEST_PREV_CHAPTER');

      // At true last page of final chapter (index 9 of 10) -> NO_NEXT_PAGE
      ctrl.updateChapterBounds(9, 10);
      ctrl.updatePagePosition('100%', 1200, 0, 1);
      expect(ctrl.decideGestureAction('SWIPE_LEFT')).assertEqual('NO_NEXT_PAGE');
      expect(ctrl.decideGestureAction('TAP_RIGHT')).assertEqual('NO_NEXT_PAGE');
      expect(ctrl.decideGestureAction('VOLUME_NEXT')).assertEqual('NO_NEXT_PAGE');
    });

    it('serialSessionQueue_enforcesStrictSerializationAcrossRapid3ChapterSwitches', 0, async () => {
      const queue = new SerialSessionQueue();
      const events: string[] = [];
      const runSwitch = (id: number, delayMsVal: number): Promise<void> => {
        return queue.enqueue(async (): Promise<void> => {
          events.push(`start-${id}`);
          await new Promise<void>((resolve: () => void) => setTimeout(() => resolve(), delayMsVal));
          events.push(`end-${id}`);
        });
      };

      const p1 = runSwitch(1, 20);
      const p2 = runSwitch(2, 10);
      const p3 = runSwitch(3, 5);
      await Promise.all([p1, p2, p3]);

      expect(queue.getMaxObservedConcurrency()).assertEqual(1);
      expect(events.join(',')).assertEqual('start-1,end-1,start-2,end-2,start-3,end-3');
    });

    it('scrollChapterLoadCoordinator_andTxtEngineTextCache_preventInfiniteMicrotaskLoop', 0, async () => {
      // 1. Verify TxtReaderEngine.loadChapterText populates getCachedChapterText (eliminates rebuildWindow loop)
      const engine = new TxtReaderEngine();
      const source = new MockScrollChapterSource();
      const book: Book = {
        bookId: 'scroll_loop_fix_test',
        format: 'TXT',
        title: '献给阿尔吉侬的花束',
        author: 'Daniel Keyes',
        sourceType: 'LOCAL',
        totalChapters: 3,
        addedAt: 1000,
        lastReadAt: 1000,
        progressRatio: 0,
      };
      await engine.openWithStructuredChapters(
        book,
        ['进步报告 1', '进步报告 2', '进步报告 3'],
        source,
        null,
      );
      expect(engine.getCachedChapterText(1) === null).assertTrue();
      const firstLoad = await engine.loadChapterText(1);
      expect((firstLoad ?? '').includes('第2章正文')).assertTrue();
      expect(engine.getCachedChapterText(1)).assertEqual(firstLoad);
      const callsAfterFirst = source.remoteCalls;
      const secondLoad = await engine.loadChapterText(1);
      expect(secondLoad).assertEqual(firstLoad);
      expect(source.remoteCalls).assertEqual(callsAfterFirst);

      // 2. Verify ScrollChapterLoadCoordinator deduplicates in-flight, loaded, and empty/failed chapters
      const coord = new ScrollChapterLoadCoordinator(8);
      expect(coord.shouldFetch(1)).assertTrue();
      coord.markInFlight(1);
      expect(coord.shouldFetch(1)).assertFalse();
      coord.markLoaded(1, firstLoad ?? '');
      expect(coord.getText(1)).assertEqual(firstLoad);
      expect(coord.shouldFetch(1)).assertFalse();

      expect(coord.shouldFetch(2)).assertTrue();
      coord.markInFlight(2);
      coord.markEmptyOrFailed(2);
      expect(coord.shouldFetch(2)).assertFalse();

      // 3. Verify ScrollProgrammaticSyncGuard + initialCharOffset block lookup
      const blocks = buildChapterScrollBlocks(1, '进步报告 2', '第一段\n第二段目标文字\n第三段', 2);
      expect(blocks.length).assertEqual(4);
      const nearestIdx = findNearestBlockIndexForCharOffset(blocks, 1, 5);
      expect(nearestIdx >= 1).assertTrue();

      const syncGuard = new ScrollProgrammaticSyncGuard();
      syncGuard.beginProgrammaticScroll(1000, 200);
      expect(syncGuard.shouldSuppressCallback(1050)).assertTrue();
      syncGuard.markProgrammaticScrollDispatched(1060, 80);
      expect(syncGuard.shouldSuppressCallback(1100)).assertTrue();
      expect(syncGuard.shouldSuppressCallback(1250)).assertFalse();
    });

    it('dualColumnOffscreenScaleAndMonotonicAnim_preventMemoryChurnAndStall', 0, () => {
      // 1. ComponentSnapshot uses full 1.0x native resolution & non-starving post-turn capture <= 24ms
      expect(computeDualColumnSnapshotScale(360, 780)).assertEqual(1.0);
      expect(computeDualColumnSnapshotScale(500, 620)).assertEqual(1.0);
      expect(computeDualColumnSnapshotScale(940, 665)).assertEqual(1.0);
      expect(SIM_SNAPSHOT_POST_TURN_DELAY_MS >= 0 && SIM_SNAPSHOT_POST_TURN_DELAY_MS <= 24).assertTrue();

      // 2. Monotonic animation step converges smoothly and forces finish at hardTimeout
      const s0 = computeMonotonicAnimStep(0, 260, 600);
      const sMid = computeMonotonicAnimStep(130, 260, 600);
      const sEnd = computeMonotonicAnimStep(260, 260, 600);
      const sTimeout = computeMonotonicAnimStep(610, 800, 600);
      expect(s0.rawT).assertEqual(0);
      expect(s0.finished).assertFalse();
      expect(sMid.rawT > 0.49 && sMid.rawT < 0.51).assertTrue();
      expect(sMid.finished).assertFalse();
      expect(sEnd.rawT).assertEqual(1);
      expect(sEnd.finished).assertTrue();
      expect(sTimeout.finished).assertTrue();

      // 3. Simulation release sweeps monotonically across tail frames & theme switch preserves layoutSignature
      const curl = new SimulationCurlGestureState();
      curl.beginGesture(420, 600);
      curl.dragTo(30, 380, 600, 800);
      curl.computeGrabAndTarget(800, 600, 1.0, false);
      curl.release(true);
      expect(curl.isReleased()).assertTrue();
      const relDur = computeSimulationReleaseDurationMs(800, 1616, true);
      expect(relDur >= 240 && relDur <= 320).assertTrue();

      let prevTx = 1e9;
      const steps: number[] = [0, 0.25, 0.5, 0.75, 1];
      for (let i = 0; i < steps.length; i++) {
        const eased = easeSimulationReleaseProgress(steps[i]);
        curl.setReleaseAnimProgress(eased);
        const gt = curl.computeGrabAndTarget(800, 600, 1.0, false);
        if (i > 0) {
          expect(gt[1].x < prevTx).assertTrue();
        }
        prevTx = gt[1].x;
      }

      const specLight = resolveReaderLayoutSpec({
        containerWidthVp: 795,
        containerHeightVp: 562,
        windowWidthVp: 795,
        windowHeightVp: 562,
        breakpoint: 'md',
        dualColumnMode: 'auto',
        pageTurnMode: 'simulation',
        readerKitEligible: true,
        fontSizeSp: 18,
        lineHeight: 1.7,
        horizontalMarginVp: 24,
        paragraphSpacingEm: 0.5,
        firstLineIndent: true,
        fontFamily: 'system',
        themeSignature: 'light_0',
        safeTopVp: 28,
        safeBottomVp: 20,
        safeLeftVp: 0,
        safeRightVp: 0,
      });
      const specDark = resolveReaderLayoutSpec({
        containerWidthVp: 795,
        containerHeightVp: 562,
        windowWidthVp: 795,
        windowHeightVp: 562,
        breakpoint: 'md',
        dualColumnMode: 'auto',
        pageTurnMode: 'simulation',
        readerKitEligible: true,
        fontSizeSp: 18,
        lineHeight: 1.7,
        horizontalMarginVp: 24,
        paragraphSpacingEm: 0.5,
        firstLineIndent: true,
        fontFamily: 'system',
        themeSignature: 'dark_0',
        safeTopVp: 28,
        safeBottomVp: 20,
        safeLeftVp: 0,
        safeRightVp: 0,
      });
      expect(specLight.layoutSignature).assertEqual(specDark.layoutSignature);
      expect(specLight.paintSignature !== specDark.paintSignature).assertTrue();
    });

    it('simulationFoldGeometry_supportsHorizontalRollDiagonalDragAndPrevMirrorWithoutNaN', 0, () => {
      // 1. Tap horizontal roll (ny == 0)
      const tapCurl = new SimulationCurlGestureState();
      const tapGeom = computeSimulationFoldGeometry(940, 665, 0.35, true, tapCurl);
      expect(tapGeom.valid).assertTrue();
      expect(Math.abs(tapGeom.normal.y) < 1e-5).assertTrue();
      expect(tapGeom.flat.length >= 3).assertTrue();
      expect(tapGeom.lifted.length >= 3).assertTrue();
      expect(tapGeom.flap.length === tapGeom.lifted.length).assertTrue();

      // 2. Diagonal lower-right drag produces non-zero tilt and finite polygon vertices
      const dragCurl = new SimulationCurlGestureState();
      dragCurl.beginGesture(590, 665);
      dragCurl.dragTo(520, 460, 665, 940);
      const dragGeom = computeSimulationFoldGeometry(940, 665, 0.45, true, dragCurl);
      expect(dragGeom.valid).assertTrue();
      expect(Math.abs(dragGeom.normal.y) > 0.05).assertTrue();
      for (let i = 0; i < dragGeom.flap.length; i++) {
        expect(Number.isFinite(dragGeom.flap[i].x) && Number.isFinite(dragGeom.flap[i].y)).assertTrue();
      }

      // 3. Mirrored PREV turn produces valid geometry with opposite sweep direction
      const prevGeom = computeSimulationFoldGeometry(940, 665, 0.40, false, tapCurl);
      expect(prevGeom.valid).assertTrue();
      expect(prevGeom.flat.length >= 3).assertTrue();
      expect(prevGeom.lifted.length >= 3).assertTrue();
    });

    it('dualColumnSpreadModel_coalescesBodyParagraphsAndPreservesRichBlocks', 0, () => {
      const cfg = createDefaultTypographyConfig(2);
      const lines: RenderedLine[] = [
        {
          text: '第一章 初始',
          x: 0,
          y: 28,
          startCharOffset: 0,
          endCharOffset: 7,
          isParagraphFirstLine: true,
          isParagraphLastLine: true,
          blockKind: 'H1',
          align: 'CENTER',
          fontScale: 1.35,
          isBold: true,
        },
        {
          text: '续前段内容第一行',
          x: 0,
          y: 60,
          startCharOffset: 8,
          endCharOffset: 16,
          isParagraphFirstLine: false,
          isParagraphLastLine: true,
          blockKind: 'BODY',
          align: 'LEFT',
        },
      ];
      let offset = 16;
      for (let p = 0; p < 10; p++) {
        const lineA = `第${p}段第一行正文`;
        const lineB = `第二行收尾。`;
        lines.push({
          text: lineA,
          x: 36,
          y: 90 + p * 60,
          startCharOffset: offset,
          endCharOffset: offset + lineA.length,
          isParagraphFirstLine: true,
          isParagraphLastLine: false,
          blockKind: 'BODY',
          align: 'LEFT',
          inlineSpans: p === 2 ? [{ start: 2, end: 5, bold: true, italic: true }] : [],
        });
        offset += lineA.length;
        lines.push({
          text: lineB,
          x: 0,
          y: 120 + p * 60,
          startCharOffset: offset,
          endCharOffset: offset + lineB.length,
          isParagraphFirstLine: false,
          isParagraphLastLine: true,
          blockKind: 'BODY',
          align: 'LEFT',
        });
        offset += lineB.length;
      }
      lines.push({
        text: '',
        x: 0,
        y: 720,
        startCharOffset: offset,
        endCharOffset: offset,
        isParagraphFirstLine: true,
        isParagraphLastLine: true,
        blockKind: 'HR',
        align: 'CENTER',
      });

      const page: RenderedPage = {
        pageIndex: 0,
        chapterIndex: 0,
        startCharOffset: 0,
        endCharOffset: offset,
        anchorText: '第一章',
        lines,
        images: [
          {
            relPath: 'images/cover.png',
            altText: '封面图',
            x: 10,
            y: 750,
            width: 120,
            height: 80,
            startCharOffset: offset,
            endCharOffset: offset + 1,
          },
        ],
      };

      const hl: HighlightNoteRecord = {
        id: 'hl_1',
        bookId: 'b1',
        bookFingerprint: 'fp_1',
        chapterIndex: 0,
        chapterTitle: '第一章 初始',
        startCharOffset: 10,
        endCharOffset: 14,
        quoteText: '段内容第',
        color: 'yellow',
        noteText: '',
        createdAt: 1000,
        updatedAt: 1000,
        deleted: false,
      };
      const annCtx: DualColumnAnnotationContext = {
        highlights: [hl],
        searchPulseChapter: -1,
        searchPulseStart: -1,
        searchPulseEnd: -1,
        ttsHighlightChapter: -1,
        ttsHighlightStart: -1,
        ttsHighlightEnd: -1,
        isDark: false,
      };

      const blocks = buildDualColumnBlocks(page, cfg, annCtx);
      // Expect H1, 1 coalesced TEXT_RUN (11 paragraphs -> 1 block!), HR, IMAGE = 4 blocks total
      expect(blocks.length).assertEqual(4);
      expect(blocks[0].kind).assertEqual('HEADING');
      expect(blocks[1].kind).assertEqual('TEXT_RUN');
      expect(blocks[1].hasRichSpans).assertTrue();
      // First continuation paragraph must NOT receive indentation, whereas subsequent ones start with \u3000\u3000
      expect(blocks[1].plainText.startsWith('续前段内容第一行\n\u3000\u3000第0段')).assertTrue();
      expect(blocks[2].kind).assertEqual('HR');
      expect(blocks[3].kind).assertEqual('IMAGE');
      expect(blocks[3].imageRelPath).assertEqual('images/cover.png');

      // With zero inline styles/highlights, plain block has hasRichSpans === false (single leaf Text node)
      const plainAnn: DualColumnAnnotationContext = {
        highlights: [],
        searchPulseChapter: -1,
        searchPulseStart: -1,
        searchPulseEnd: -1,
        ttsHighlightChapter: -1,
        ttsHighlightStart: -1,
        ttsHighlightEnd: -1,
        isDark: true,
      };
      const plainPage: RenderedPage = {
        pageIndex: 1,
        chapterIndex: 0,
        startCharOffset: 0,
        endCharOffset: 20,
        anchorText: '纯文本',
        lines: [
          {
            text: '纯文本第一行',
            x: 36,
            y: 28,
            startCharOffset: 0,
            endCharOffset: 6,
            isParagraphFirstLine: true,
            isParagraphLastLine: true,
            blockKind: 'BODY',
            align: 'LEFT',
          },
        ],
      };
      const plainBlocks = buildDualColumnBlocks(plainPage, cfg, plainAnn);
      expect(plainBlocks.length).assertEqual(1);
      expect(plainBlocks[0].hasRichSpans).assertFalse();
      expect(plainBlocks[0].spans.length).assertEqual(0);
    });

    it('dualColumnSnapshotCache_rotatesSlotsAndStrictlyReleasesPixelMaps', 0, () => {
      const released: string[] = [];
      const cache = new DualColumnSnapshotCache<string>((id: string) => {
        released.push(id);
      });

      const gen0 = cache.getGeneration();
      expect(cache.putIfCurrent('prev', 'k0', 'pm_0', gen0)).assertTrue();
      expect(cache.putIfCurrent('curr', 'k1', 'pm_1', gen0)).assertTrue();
      expect(cache.putIfCurrent('next', 'k2', 'pm_2', gen0)).assertTrue();

      // Overwriting same slot releases previous handle
      expect(cache.putIfCurrent('next', 'k2b', 'pm_2b', gen0)).assertTrue();
      expect(released.join(',')).assertEqual('pm_2');

      // Rotate NEXT: pm_0 released, pm_1 -> prev, pm_2b -> curr, next -> null
      cache.rotateNext('k1', 'k2b', 'k3');
      expect(released.join(',')).assertEqual('pm_2,pm_0');
      expect(cache.get('prev', 'k1')).assertEqual('pm_1');
      expect(cache.get('curr', 'k2b')).assertEqual('pm_2b');
      expect(cache.get('next', 'k3')).assertEqual(null);

      // Stale generation async capture is rejected and immediately released
      expect(cache.putIfCurrent('next', 'k3', 'pm_stale', gen0)).assertFalse();
      expect(released.join(',')).assertEqual('pm_2,pm_0,pm_stale');

      // Current generation put succeeds; rotate PREV releases new next/curr cleanly
      const gen1 = cache.getGeneration();
      expect(cache.putIfCurrent('next', 'k3', 'pm_3', gen1)).assertTrue();
      cache.rotatePrev('k0b', 'k1', 'k2b');
      expect(released.join(',')).assertEqual('pm_2,pm_0,pm_stale,pm_3');
      expect(cache.get('curr', 'k1')).assertEqual('pm_1');
      expect(cache.get('next', 'k2b')).assertEqual('pm_2b');

      // releaseAll clears remaining handles
      cache.releaseAll();
      expect(released.length).assertEqual(6);
      expect(cache.get('curr', 'k1')).assertEqual(null);
      expect(cache.get('next', 'k2b')).assertEqual(null);
    });

    it('dualColumnHostOverlayAndSlideTransforms_followOfficialThreePageStackContract', 0, () => {
      // 1. NodeContainer overlay visibility: hidden at rest and always hidden for none/slide/scroll
      expect(resolveDualColumnOverlayVisibility('none', true)).assertFalse();
      expect(resolveDualColumnOverlayVisibility('slide', true)).assertFalse();
      expect(resolveDualColumnOverlayVisibility('scroll', true)).assertFalse();
      expect(resolveDualColumnOverlayVisibility('simulation', false)).assertFalse();
      expect(resolveDualColumnOverlayVisibility('simulation', true)).assertTrue();

      // 1b. Simulation NEVER degrades into slide & non-starving capture runs while not sliding
      expect(resolveDualColumnTurnDispatch('simulation', true, false)).assertEqual('CURL');
      expect(resolveDualColumnTurnDispatch('simulation', false, false)).assertEqual('INSTANT_CUT');
      expect(resolveDualColumnTurnDispatch('simulation', true, true)).assertEqual('NONE_BOUNDARY');
      expect(resolveDualColumnTurnDispatch('simulation', false, true)).assertEqual('NONE_BOUNDARY');
      expect(resolveDualColumnTurnDispatch('slide', false, false)).assertEqual('SLIDE');
      expect(resolveDualColumnTurnDispatch('none', true, false)).assertEqual('INSTANT_CUT');
      expect(shouldAllowSimulationSnapshotCapture('simulation', false)).assertTrue();
      expect(shouldAllowSimulationSnapshotCapture('simulation', true)).assertFalse();
      expect(shouldAllowSimulationSnapshotCapture('slide', false)).assertFalse();
      expect(shouldAllowSimulationSnapshotCapture('none', false)).assertFalse();

      // 2. Three-page native Stack translations (rest / NEXT / PREV / rubberBand)
      const rest = computeDualColumnSlideTransforms(940, 0, 'NONE', false);
      expect(rest.currX).assertEqual(0);
      expect(rest.prevX).assertEqual(-940);
      expect(rest.nextX).assertEqual(0);

      const nextMid = computeDualColumnSlideTransforms(940, -300, 'NEXT', false);
      expect(nextMid.currX).assertEqual(-300);
      expect(nextMid.nextX).assertEqual(640);
      expect(nextMid.prevX).assertEqual(-940);

      const prevMid = computeDualColumnSlideTransforms(940, 280, 'PREV', false);
      expect(prevMid.currX).assertEqual(280);
      expect(prevMid.prevX).assertEqual(-660);
      expect(prevMid.nextX).assertEqual(0);

      const rubber = computeDualColumnSlideTransforms(940, 120, 'PREV', true);
      expect(rubber.currX).assertEqual(120);
      expect(rubber.prevX).assertEqual(-940);

      // 3. Rotation round-trip preserves persisted dualColumnMode preference
      const landscapeBefore = resolveReaderLayoutSpec({
        containerWidthVp: 940,
        containerHeightVp: 665,
        windowWidthVp: 940,
        windowHeightVp: 665,
        breakpoint: 'lg',
        dualColumnMode: 'double',
        pageTurnMode: 'simulation',
        readerKitEligible: true,
        fontSizeSp: 18,
        lineHeight: 1.7,
        horizontalMarginVp: 24,
        paragraphSpacingEm: 0.5,
        firstLineIndent: true,
        fontFamily: 'system',
        themeSignature: 'sepia_0',
        safeTopVp: 28,
        safeBottomVp: 20,
        safeLeftVp: 0,
        safeRightVp: 0,
      });
      expect(landscapeBefore.effectiveColumnCount).assertEqual(2);
      expect(landscapeBefore.renderRoute).assertEqual('DUAL_COLUMN_CANVAS');

      const portrait = resolveReaderLayoutSpec({
        containerWidthVp: 412,
        containerHeightVp: 880,
        windowWidthVp: 412,
        windowHeightVp: 880,
        breakpoint: 'sm',
        dualColumnMode: 'double',
        pageTurnMode: 'simulation',
        readerKitEligible: true,
        fontSizeSp: 18,
        lineHeight: 1.7,
        horizontalMarginVp: 24,
        paragraphSpacingEm: 0.5,
        firstLineIndent: true,
        fontFamily: 'system',
        themeSignature: 'sepia_0',
        safeTopVp: 28,
        safeBottomVp: 20,
        safeLeftVp: 0,
        safeRightVp: 0,
      });
      expect(portrait.effectiveColumnCount).assertEqual(2);
      expect(portrait.renderRoute).assertEqual('DUAL_COLUMN_CANVAS');

      const landscapeAfter = resolveReaderLayoutSpec({
        containerWidthVp: 940,
        containerHeightVp: 665,
        windowWidthVp: 940,
        windowHeightVp: 665,
        breakpoint: 'lg',
        dualColumnMode: 'double',
        pageTurnMode: 'simulation',
        readerKitEligible: true,
        fontSizeSp: 18,
        lineHeight: 1.7,
        horizontalMarginVp: 24,
        paragraphSpacingEm: 0.5,
        firstLineIndent: true,
        fontFamily: 'system',
        themeSignature: 'sepia_0',
        safeTopVp: 28,
        safeBottomVp: 20,
        safeLeftVp: 0,
        safeRightVp: 0,
      });
      expect(landscapeAfter.effectiveColumnCount).assertEqual(2);
      expect(landscapeAfter.layoutSignature).assertEqual(landscapeBefore.layoutSignature);
    });

    it('unifiedFullWidthSimulationGeometry_sweepsOffViewportWithBezierParity', 0, () => {
      const w = 1000;
      const h = 700;
      const curl = new SimulationCurlGestureState();

      // Forward sweep exits completely past left edge (zero fade-out or half-screen slab)
      const fwdStart = computeSimulationFoldGeometry(w, h, 0, true, curl);
      const fwdMid = computeSimulationFoldGeometry(w, h, 0.5, true, curl);
      const fwdEnd = computeSimulationFoldGeometry(w, h, 1, true, curl);
      expect(fwdStart.valid).assertFalse();
      expect(fwdMid.valid).assertTrue();
      expect(Math.abs(fwdMid.mid.x - w * 0.495) < 0.2).assertTrue();
      expect(fwdEnd.mid.x < 0).assertTrue();
      expect(fwdEnd.flat.length).assertEqual(0);

      // Backward sweep enters from left and exits completely past right edge
      const prevStart = computeSimulationFoldGeometry(w, h, 0, false, curl);
      const prevEnd = computeSimulationFoldGeometry(w, h, 1, false, curl);
      expect(prevStart.valid).assertTrue();
      expect(prevStart.mid.x < 0).assertTrue();
      expect(prevEnd.valid).assertFalse();
      const prevEndPts = curl.computeGrabAndTarget(w, h, 1, true);
      expect(Math.abs((prevEndPts[0].x + prevEndPts[1].x) * 0.5 - w) < 1e-2).assertTrue();

      // Quadratic-Bezier crease arc matches Android computeAndroidCurlBezierSpec 1:1
      const spec = computeSimulationCurlBezierSpec(
        [{ x: 500, y: 0 }, { x: 1000, y: 0 }, { x: 1000, y: h }, { x: 500, y: h }],
        { x: 500, y: h * 0.5 },
        { x: 1, y: 0 },
        w,
        0.5
      );
      expect(spec !== null).assertTrue();
      if (spec !== null) {
        expect(Math.abs(spec.arcBulge - 32) < 1e-3).assertTrue();
        expect(Math.abs(spec.ctrlX - 468) < 1e-3).assertTrue();
      }

      // Resting dual-column center-spine gutter peak alpha parity
      expect(Math.abs(computeCenterSpinePeakAlpha(false, 'light') - 0.070) < 1e-4).assertTrue();
      expect(Math.abs(computeCenterSpinePeakAlpha(false, 'green') - 0.070) < 1e-4).assertTrue();
      expect(Math.abs(computeCenterSpinePeakAlpha(false, 'sepia') - 0.078) < 1e-4).assertTrue();
      expect(Math.abs(computeCenterSpinePeakAlpha(true, 'dark') - 0.260) < 1e-4).assertTrue();

      // Release easing monotonicity + velocity-aware duration bands
      let prevRel = -1;
      const steps: number[] = [0, 0.1, 0.25, 0.4, 0.55, 0.7, 0.85, 1.0];
      for (let i = 0; i < steps.length; i++) {
        const re = easeSimulationReleaseProgress(steps[i]);
        expect(Number.isFinite(re) && re >= prevRel).assertTrue();
        prevRel = re;
      }

      const slowCommitDur = computeSimulationReleaseDurationMs(700, 1000, true, 0);
      const fastCommitDur = computeSimulationReleaseDurationMs(700, 1000, true, 1800);
      expect(slowCommitDur >= 240 && slowCommitDur <= 320).assertTrue();
      expect(fastCommitDur >= 240 && fastCommitDur <= 320).assertTrue();
      expect(fastCommitDur < slowCommitDur).assertTrue();

      const slowCancelDur = computeSimulationReleaseDurationMs(700, 1000, false, 0);
      const fastCancelDur = computeSimulationReleaseDurationMs(700, 1000, false, 1800);
      expect(slowCancelDur >= 200 && slowCancelDur <= 280).assertTrue();
      expect(fastCancelDur >= 200 && fastCancelDur <= 280).assertTrue();
      expect(fastCancelDur < slowCancelDur).assertTrue();
    });

    it('firstDragFlickerGuard_keepsCurrVisibleWhenBothSnapshotsReadyAndWarmOverlayLayout', 0, () => {
      // When both curr and target snapshots are ready, curr MUST stay visible (zero bleed-through)
      expect(shouldHideCurrLayerForCurl(true, true)).assertFalse();
      // Only rapid-burst fallback with missing target snapshot exposes live native underlay
      expect(shouldHideCurrLayerForCurl(true, false)).assertTrue();
      // Without curr snapshot no curl overlay starts
      expect(shouldHideCurrLayerForCurl(false, false)).assertFalse();
      expect(shouldHideCurrLayerForCurl(false, true)).assertFalse();

      // NodeContainer stays laid out at rest (`hidden`, NEVER `none`) to eliminate cold measure lag
      expect(resolveCurlNodeContainerVisibility(false)).assertEqual('hidden');
      expect(resolveCurlNodeContainerVisibility(true)).assertEqual('visible');
    });

    it('unifiedPagedHost_supportsSingleAndDualColumnBlocksAndExactPhysicsPaletteParity', 0, () => {
      // 1. Single-column & dual-column dispatch across all paginated modes (zero slide/cut leakage)
      expect(resolveDualColumnTurnDispatch('simulation', true, false)).assertEqual('CURL');
      expect(resolveDualColumnTurnDispatch('simulation', true, true)).assertEqual('NONE_BOUNDARY');
      expect(resolveDualColumnTurnDispatch('slide', false, false)).assertEqual('SLIDE');
      expect(resolveDualColumnTurnDispatch('none', true, false)).assertEqual('INSTANT_CUT');

      // 2. Single-column & dual-column theme palette exact 1:1 hex parity with Android TxtThemePalette
      const light = resolveTxtThemePalette('light', []);
      const sepia = resolveTxtThemePalette('sepia', []);
      const green = resolveTxtThemePalette('green', []);
      const dark = resolveTxtThemePalette('dark', []);
      expect(light.bgHex).assertEqual('#FFFFFF');
      expect(light.textHex).assertEqual('#1F1F1F');
      expect(sepia.bgHex).assertEqual('#F5EFE4');
      expect(sepia.textHex).assertEqual('#2C261E');
      expect(green.bgHex).assertEqual('#CBE6CE');
      expect(green.textHex).assertEqual('#1E2E22');
      expect(dark.bgHex).assertEqual('#191A1C');
      expect(dark.textHex).assertEqual('#A6AAB0');

      // 3. Slide physics commit/cancel bands match Android PageTurnPhysics.SLIDE 1:1
      const slideCommitFull = computeModeCommitDurationMs('slide', 1000, 1000, 0);
      const slideCancelHalf = computeModeCancelDurationMs('slide', 500, 1000);
      expect(slideCommitFull).assertEqual(360);
      expect(slideCancelHalf).assertEqual(220);

      // 4. Single-column buildDualColumnBlocks preserves body text, highlights, search & TTS spans
      const line1: RenderedLine = {
        text: '这是一段单栏排版测试文字',
        x: 0,
        y: 0,
        startCharOffset: 0,
        endCharOffset: 12,
        isParagraphFirstLine: true,
        isParagraphLastLine: false,
        blockKind: 'BODY',
        align: 'LEFT',
      };
      const line2: RenderedLine = {
        text: '继续保留高亮和搜索脉冲。',
        x: 0,
        y: 26,
        startCharOffset: 12,
        endCharOffset: 24,
        isParagraphFirstLine: false,
        isParagraphLastLine: true,
        blockKind: 'BODY',
        align: 'LEFT',
      };
      const singlePage: RenderedPage = {
        pageIndex: 0,
        chapterIndex: 0,
        startCharOffset: 0,
        endCharOffset: 24,
        lines: [line1, line2],
        anchorText: '这是一段单栏排版测试文字',
      };
      const blocks1 = buildDualColumnBlocks(singlePage, createDefaultTypographyConfig(1), {
        highlights: [],
        searchPulseChapter: 0,
        searchPulseStart: 2,
        searchPulseEnd: 6,
        ttsHighlightChapter: 0,
        ttsHighlightStart: 12,
        ttsHighlightEnd: 18,
        isDark: false,
      });
      expect(blocks1.length).assertEqual(1);
      expect(blocks1[0].kind).assertEqual('TEXT_RUN');
      expect(blocks1[0].hasRichSpans).assertTrue();
      expect(blocks1[0].spans.some((s: DualColumnTextSpan): boolean => s.highlightBgHex.length > 0)).assertTrue();
    });

    it('txtReaderEngine_preservesLogicalAnchorAcrossColumnAndTypographyRelayouts', 0, async () => {
      const paragraphs: string[] = ['第一章 锚点测试'];
      for (let i = 0; i < 40; i++) {
        paragraphs.push(`第${i + 1}段测试内容用于验证单双栏与排版参数反复切换时阅读锚点零漂移，确保翻页进度稳定准确。`);
      }
      const engine = new TxtReaderEngine();
      const book: Book = {
        bookId: 'anchor-test-book',
        title: '锚点稳定性测试',
        author: 'OmniReader',
        format: 'TXT',
        sourceType: 'LOCAL',
        totalChapters: 1,
        progressRatio: 0,
        addedAt: 1000,
        lastReadAt: 1000,
      };
      const measurer: TextMeasurer = new MockScrollTextMeasurer();
      const singleTypo = createDefaultTypographyConfig(1);
      await engine.openWithRawText(book, paragraphs.join('\n'), null);
      engine.updateLayout(360, 480, measurer, singleTypo);
      expect(engine.getState().pages.length >= 6).assertTrue();

      // Advance forward with user steps to an odd page index in 1-col mode (col=2 rounds spread start down)
      engine.stepPageSync(true);
      engine.stepPageSync(true);
      engine.stepPageSync(true);
      const anchorAfterSteps = engine.getCurrentLocator()?.charOffset ?? -1;
      expect(anchorAfterSteps > 0).assertTrue();
      expect(engine.getState().currentPageIndex).assertEqual(3);

      // Repeated passive relayouts: col 1 -> 2 -> 1 -> 2 -> typography change -> col 1
      engine.setColumnCount(2);
      expect(engine.getCurrentLocator()?.charOffset ?? -1).assertEqual(anchorAfterSteps);
      engine.setColumnCount(1);
      expect(engine.getCurrentLocator()?.charOffset ?? -1).assertEqual(anchorAfterSteps);
      engine.setColumnCount(2);
      expect(engine.getCurrentLocator()?.charOffset ?? -1).assertEqual(anchorAfterSteps);

      const biggerTypo = createDefaultTypographyConfig(2);
      biggerTypo.fontSizeVp = 22;
      biggerTypo.lineSpacingMultiplier = 1.8;
      engine.updateTypography(biggerTypo);
      expect(engine.getCurrentLocator()?.charOffset ?? -1).assertEqual(anchorAfterSteps);

      engine.setColumnCount(1);
      expect(engine.getCurrentLocator()?.charOffset ?? -1).assertEqual(anchorAfterSteps);

      // Explicit user step MUST advance the logical anchor
      const stepped = engine.stepPageSync(true);
      expect(stepped.status).assertEqual('STEPPED');
      const anchorAfterNextStep = engine.getCurrentLocator()?.charOffset ?? -1;
      expect(anchorAfterNextStep > anchorAfterSteps).assertTrue();

      // Scroll-mode lightweight sync MUST update logical anchor for SCROLL -> PAGED handoff
      const scrollTargetOffset = Math.max(0, anchorAfterSteps - 25);
      expect(engine.syncScrollLocatorLightweight(0, scrollTargetOffset)).assertTrue();
      expect(engine.getCurrentLocator()?.charOffset ?? -1).assertEqual(scrollTargetOffset);
      engine.updateLayout(360, 480, measurer, singleTypo);
      expect(engine.getCurrentLocator()?.charOffset ?? -1).assertEqual(scrollTargetOffset);

      await engine.close();
    });

    it('harmonyPagedFsm_enforcesRapidTapInterruptCommitMonotonicityAndSelfFlipGuard', 0, () => {
      const fsm = new HarmonyPagedFsm();
      expect(fsm.getState()).assertEqual('IDLE');

      // 1. Self-flip guard rejects identical or empty keys
      expect(fsm.beginSettleCommit('NEXT', 'k1', 'k1', 0, 0, 0, 0, 0, 0, 280, false) === null).assertTrue();
      expect(fsm.beginDrag('NEXT', '', 'k2', 0, 0, 0, 1) === null).assertTrue();
      expect(fsm.getCounters().selfFlipCount).assertEqual(2);
      expect(fsm.getState()).assertEqual('IDLE');

      // 2. Rapid-burst forward 8x: every interrupt synchronously commits previous page monotonically
      let curPage = 0;
      for (let i = 0; i < 8; i++) {
        const pendingDir = fsm.interruptForNewInput();
        if (pendingDir === 'NEXT') {
          curPage += 1;
        } else if (pendingDir === 'PREV') {
          curPage -= 1;
        }
        const s = fsm.beginSettleCommit('NEXT', `p${curPage}`, `p${curPage + 1}`, 0, curPage, 0, curPage + 1, 0, i * 105, 280, false);
        expect(s !== null).assertTrue();
        expect(fsm.getState()).assertEqual('SETTLING_COMMIT');
      }
      // Complete final forward turn
      const lastFwdId = fsm.getCurrentSessionId();
      expect(fsm.completeSession(lastFwdId)).assertEqual('COMMIT_NEXT');
      curPage += 1;
      expect(curPage).assertEqual(8);
      expect(fsm.getCounters().monotonicViolationCount).assertEqual(0);

      // 3. Stale sessionId callback MUST be ignored and counted
      expect(fsm.advanceSession(lastFwdId, 0.5)).assertFalse();
      expect(fsm.completeSession(lastFwdId)).assertEqual('STALE');
      expect(fsm.getCounters().staleSessionCallbackCount).assertEqual(2);

      // 4. Rapid reversal 8x backward
      for (let i = 0; i < 8; i++) {
        const pendingDir = fsm.interruptForNewInput();
        if (pendingDir === 'PREV') {
          curPage -= 1;
        }
        const s = fsm.beginSettleCommit('PREV', `p${curPage}`, `p${curPage - 1}`, 0, curPage, 0, curPage - 1, 0, 1000 + i * 105, 280, false);
        expect(s !== null).assertTrue();
      }
      const lastRevId = fsm.getCurrentSessionId();
      expect(fsm.completeSession(lastRevId)).assertEqual('COMMIT_PREV');
      curPage -= 1;
      expect(curPage).assertEqual(0);
      expect(fsm.getCounters().monotonicViolationCount).assertEqual(0);

      // 5. Alternating forward/backward 6x
      for (let i = 0; i < 6; i++) {
        const pendingDir = fsm.interruptForNewInput();
        if (pendingDir === 'NEXT') {
          curPage += 1;
        } else if (pendingDir === 'PREV') {
          curPage -= 1;
        }
        const dir = i % 2 === 0 ? 'NEXT' : 'PREV';
        const nextPage = dir === 'NEXT' ? curPage + 1 : curPage - 1;
        const s = fsm.beginSettleCommit(dir, `p${curPage}`, `p${nextPage}`, 0, curPage, 0, nextPage, 0, 2000 + i * 110, 280, false);
        expect(s !== null).assertTrue();
      }
      const lastAltDir = fsm.interruptForNewInput();
      expect(lastAltDir !== null).assertTrue();
      expect(fsm.getCounters().monotonicViolationCount).assertEqual(0);

      // 6. Two-page SLIDE zero-seam invariant
      for (let step = 0; step <= 4; step++) {
        const p = step * 0.25;
        const fwd = computeTwoPageSlideRects(1000, 'NEXT', p);
        expect(Math.abs((fwd.fromX + 1000) - fwd.toX) < 0.001).assertTrue();
        const rev = computeTwoPageSlideRects(1000, 'PREV', p);
        expect(Math.abs((rev.toX + 1000) - rev.fromX) < 0.001).assertTrue();
      }

      // 7. Illustration hit-test matches exact column layout for both 1-col and 2-col
      const typo1 = createDefaultTypographyConfig(1);
      typo1.safeTopVp = 20;
      typo1.paddingHorizontalVp = 20;
      typo1.paddingVerticalVp = 30;
      const spreadWithImg: PageSpreadSnapshot = {
        chapterIndex: 0,
        chapterTitle: '插图章',
        spreadNumber: 1,
        totalSpreads: 1,
        progressPercent: 100,
        startPageIndex: 0,
        bookTitle: '龙族',
        slotKey: 'slot-img-0',
        pages: [{
          pageIndex: 0,
          chapterIndex: 0,
          startCharOffset: 0,
          endCharOffset: 10,
          lines: [],
          anchorText: '',
          images: [{
            relPath: 'images/fig1.jpg',
            altText: '图1',
            x: 10,
            y: 40,
            width: 200,
            height: 150,
            startCharOffset: 0,
            endCharOffset: 5,
          }],
        }],
      };
      // Hit inside (originX=20, originY=50 => image box [30..230, 90..240])
      const hit = hitTestSpreadIllustration(spreadWithImg, typo1, 100, 150, 400, 800);
      expect(hit !== null && hit.relPath === 'images/fig1.jpg' && hit.altText === '图1').assertTrue();
      expect(hitTestSpreadIllustration(spreadWithImg, typo1, 10, 150, 400, 800) === null).assertTrue();
    });

    it('simulationDragContinuity_wideScreenThresholdAndFooterTitleCap', 0, () => {
      // 1. Wide-screen full-drag mapping eliminates 47%W dead slab
      const w = 940;
      const h = 665;
      const state = new SimulationCurlGestureState();
      state.beginGesture(h * 0.5, h);
      state.dragTo(w * 0.15, h * 0.5, h, w);
      const gtEnd = state.computeGrabAndTarget(w, h, 0.85, false);
      const midX = (gtEnd[0].x + gtEnd[1].x) * 0.5;
      expect(midX <= w * 0.06).assertTrue();

      // 2. Release first-frame jump ratio stays smooth (<= 0.08W, zero 30%-63%W teleport)
      state.dragTo(w * 0.55, h * 0.65, h, w);
      state.computeGrabAndTarget(w, h, 0.45, false);
      const lastX = state.getLastCornerX();
      const lastY = state.getLastCornerY();
      state.release(true);
      const dur = computeSimulationReleaseDurationMs(Math.abs(-1.02 * w - lastX), w * 2.02, true, 0);
      const firstT = easeSimulationReleaseProgress((1000 / 120) / dur);
      state.setReleaseAnimProgress(firstT);
      state.computeGrabAndTarget(w, h, 0.45, false);
      const firstJumpRatio = Math.hypot(state.getLastCornerX() - lastX, state.getLastCornerY() - lastY) / w;
      expect(firstJumpRatio <= 0.08).assertTrue();

      // 3. Cancel returns cleanly to exact anchor (< 0.5px remaining)
      const cancelState = new SimulationCurlGestureState();
      cancelState.beginGesture(h * 0.80, h);
      cancelState.dragTo(w * 0.80, h * 0.78, h, w);
      cancelState.computeGrabAndTarget(w, h, 0.20, false);
      cancelState.release(false);
      cancelState.setReleaseAnimProgress(1);
      cancelState.computeGrabAndTarget(w, h, 0, false);
      expect(cancelState.getRemainingCancelDistance(w, h, false) < 0.5).assertTrue();

      // 4. Adaptive commit threshold: min(0.22*W, 160vp)
      expect(shouldCommitModeTurn('simulation', -160, 0, 940, true)).assertTrue();
      expect(shouldCommitModeTurn('simulation', -140, 0, 940, true)).assertFalse();
      expect(shouldCommitModeTurn('simulation', -88, 0, 400, true)).assertTrue();
      expect(shouldCommitModeTurn('simulation', -80, 0, 400, true)).assertFalse();

      // 5. Footer title max width caps strictly inside left safe region (never crosses midpoint in 2-col)
      const cap1 = computeRasterFooterTitleMaxWidthPx(900, 120, 16, 1);
      const cap2 = computeRasterFooterTitleMaxWidthPx(900, 120, 16, 2);
      expect(cap1 <= 900 * 0.55 + 0.01).assertTrue();
      expect(cap2 <= 900 * 0.48 + 0.01).assertTrue();
    });

    it('singleColBoundedRoll_relativeProgress_easingAndDualSpinePhase_parity', 0, () => {
      const w = 940;
      const h = 665;

      // 1. Relative drag progress from mid-screen (0.5W) starts strictly at 0 (zero teleport!)
      const spanWide = computeEffectiveDragSpan(w, 1);
      expect(Math.abs(spanWide - 720) < 0.01).assertTrue();
      const spanDual = computeEffectiveDragSpan(w, 1, 2);
      expect(Math.abs(spanDual - 420) < 0.01).assertTrue();
      expect(Math.abs(computeRelativeDragProgress(w * 0.5, w * 0.5, spanWide, true)) < 0.0001).assertTrue();
      const smallLeft = computeRelativeDragProgress(w * 0.5, w * 0.5 - 24, spanWide, true);
      expect(smallLeft <= 0.08).assertTrue();
      expect(shouldCommitSimulationProgress(0.25, 0)).assertTrue();
      expect(shouldCommitSimulationProgress(0.18, 0)).assertFalse();
      expect(shouldCommitSimulationProgress(0.30, -500)).assertFalse();
      expect(shouldCommitSimulationProgress(0.16, 0, 2)).assertTrue();
      expect(shouldCommitSimulationProgress(0.12, 0, 2)).assertFalse();
      expect(shouldCommitSimulationProgress(0.05, 340, 2)).assertTrue();

      // 2. Click simulation bezier (0.28, 0.42, 0.40, 1.0): t=0.20 sits inside 30%..38%
      const p20 = easeForPageTurnMode('simulation', 0.20);
      expect(p20 >= 0.30 && p20 <= 0.38).assertTrue();

      // 3. Single-column bounded-roll geometry: peaks <= 0.26W, restrained arch/tilt, PREV unobstructed
      const roll0 = computeSingleColumnRollGeometry(w, h, 0, true);
      const roll50N = computeSingleColumnRollGeometry(w, h, 0.5, true);
      const roll50Tilt = computeSingleColumnRollGeometry(w, h, 0.5, true, 1);
      const roll1 = computeSingleColumnRollGeometry(w, h, 1, true);
      expect(roll0.valid).assertFalse();
      expect(roll1.valid).assertFalse();
      expect(roll50N.valid).assertTrue();
      expect(roll50N.maxRollW <= w * 0.265).assertTrue();
      expect(Math.abs(roll50N.creaseCtrlX - roll50N.creaseX) <= w * 0.008).assertTrue();
      expect(Math.abs(roll50Tilt.creaseTopX - roll50Tilt.creaseX) <= h * 0.11).assertTrue();
      expect(Math.abs(roll50N.creaseX - w * 0.5) < 0.5).assertTrue();
      expect(roll50N.outerTopX < roll50N.creaseTopX).assertTrue();

      const roll25P = computeSingleColumnRollGeometry(w, h, 0.25, false);
      expect(Math.abs(roll25P.creaseX - w * 0.25) < 0.5).assertTrue();
      expect(roll25P.outerTopX > roll25P.creaseTopX).assertTrue();

      // 4. Dual-column center-spine hinged two-phase invariants (NEXT & PREV)
      const spineN0 = computeDualSpinePhaseGeometry(w, 0.0, true);
      const spineN25 = computeDualSpinePhaseGeometry(w, 0.25, true);
      const spineN50 = computeDualSpinePhaseGeometry(w, 0.50, true);
      const spineN75 = computeDualSpinePhaseGeometry(w, 0.75, true);
      const spineN100 = computeDualSpinePhaseGeometry(w, 1.0, true);
      expect(Math.abs(spineN25.spineX - w * 0.5) < 0.1).assertTrue();
      expect(spineN0.isPhase1 && spineN0.leafOnRight && spineN0.leafUseFrom).assertTrue();
      expect(Math.abs(spineN0.leafWidthPx - w * 0.5) < 0.5).assertTrue();
      expect(spineN25.isPhase1 && spineN25.leafOnRight && spineN25.leafUseFrom && spineN25.leftBaseUseFrom && !spineN25.rightBaseUseFrom).assertTrue();
      expect(Math.abs(spineN50.leafWidthPx) < 0.5).assertTrue();
      expect(Math.abs(spineN50.sinLift - 1.0) < 0.01).assertTrue();
      expect(!spineN75.isPhase1 && !spineN75.leafOnRight && !spineN75.leafUseFrom).assertTrue();
      expect(Math.abs(spineN100.leafWidthPx - w * 0.5) < 0.5).assertTrue();

      const spineP25 = computeDualSpinePhaseGeometry(w, 0.25, false);
      const spineP75 = computeDualSpinePhaseGeometry(w, 0.75, false);
      expect(spineP25.isPhase1 && !spineP25.leafOnRight && spineP25.leafUseFrom && !spineP25.leftBaseUseFrom && spineP25.rightBaseUseFrom).assertTrue();
      expect(!spineP75.isPhase1 && spineP75.leafOnRight && !spineP75.leafUseFrom).assertTrue();
    });

    it('dualSpineSoftPageMesh_textBlobRouting_andFiveSlotLru_parity', 0, () => {
      const w = 1000;
      const h = 700;
      const verts: number[] = new Array<number>(SPINE_MESH_VERTEX_COUNT * 2).fill(0);
      const colors: number[] = new Array<number>(SPINE_MESH_VERTEX_COUNT).fill(0xFFFFFFFF);
      const colsPlus1 = SPINE_MESH_FULL_COLS + 1;

      // 1. Resting p=0 & p=1 strictly flat, zero lift, all vertices alpha=255
      const restStates: number[] = [0, 1];
      for (let i = 0; i < restStates.length; i++) {
        const res = computeDualSpineSoftPageMesh(w, h, restStates[i], true, 0, verts, colors);
        expect(Math.abs(res.maxLiftZ) < 0.001).assertTrue();
        expect(Math.abs(res.sinLift) < 0.001).assertTrue();
        for (let ci = 0; ci < colors.length; ci++) {
          expect(((colors[ci] >>> 24) & 0xFF)).assertEqual(0xFF);
        }
      }

      // 2. Phase 1 (p=0.25): hinge pinned at W/2, real 3D lift + perspective flare, right half >= W/2
      const m25 = computeDualSpineSoftPageMesh(w, h, 0.25, true, 0, verts, colors);
      expect(m25.isPhase1 && m25.leafOnRight && m25.leafUseFrom).assertTrue();
      expect(m25.maxLiftZ > 20).assertTrue();
      expect((m25.outerEdgeY[SPINE_MESH_ROWS] - m25.outerEdgeY[0]) > h).assertTrue();
      for (let row = 0; row <= SPINE_MESH_ROWS; row++) {
        const hingeIdx = (row * colsPlus1 + SPINE_MESH_HALF_COLS) * 2;
        expect(Math.abs(verts[hingeIdx] - w * 0.5) < 0.01).assertTrue();
        for (let col = SPINE_MESH_HALF_COLS; col <= SPINE_MESH_FULL_COLS; col++) {
          expect(verts[(row * colsPlus1 + col) * 2] >= w * 0.5 - 0.01).assertTrue();
        }
      }

      // 3. Phase 2 (p=0.75): left half <= W/2, uses destination page L2
      const m75 = computeDualSpineSoftPageMesh(w, h, 0.75, true, 0, verts, colors);
      expect(!m75.isPhase1 && !m75.leafOnRight && !m75.leafUseFrom).assertTrue();
      for (let row = 0; row <= SPINE_MESH_ROWS; row++) {
        for (let col = 0; col <= SPINE_MESH_HALF_COLS; col++) {
          expect(verts[(row * colsPlus1 + col) * 2] <= w * 0.5 + 0.01).assertTrue();
        }
      }

      // 4. Corner twist lag: bottom drag leads bottom; top drag leads top
      const mBot = computeDualSpineSoftPageMesh(w, h, 0.25, true, -0.85, verts, colors);
      expect(mBot.thetaBottomRad > mBot.thetaTopRad + 0.15).assertTrue();
      const mTop = computeDualSpineSoftPageMesh(w, h, 0.25, true, 0.85, verts, colors);
      expect(mTop.thetaTopRad > mTop.thetaBottomRad + 0.15).assertTrue();

      // 5. TextBlob fast-path eligibility vs ParagraphBuilder safe fallback
      expect(shouldUseTextBlobFastPath({
        blockKind: 'BODY',
        hasInlineSpans: false,
        isBold: false,
        isMetaColor: false,
        hasCustomFont: false,
        hasHighlights: false,
        hasEllipsis: false,
        hasImages: false,
        fontScale: 1,
        align: 'JUSTIFY',
      })).assertTrue();
      expect(shouldUseTextBlobFastPath({
        blockKind: 'H2',
        hasInlineSpans: false,
        isBold: true,
        isMetaColor: false,
        hasCustomFont: false,
        hasHighlights: false,
        hasEllipsis: false,
        hasImages: false,
        fontScale: 1.25,
        align: 'LEFT',
      })).assertFalse();
      expect(shouldUseTextBlobFastPath({
        blockKind: 'BODY',
        hasInlineSpans: false,
        isBold: false,
        isMetaColor: false,
        hasCustomFont: false,
        hasHighlights: true,
        hasEllipsis: false,
        hasImages: false,
        fontScale: 1,
        align: 'JUSTIFY',
      })).assertFalse();
      expect(shouldUseTextBlobFastPath({
        blockKind: 'BODY',
        hasInlineSpans: false,
        isBold: false,
        isMetaColor: false,
        hasCustomFont: false,
        hasHighlights: false,
        hasEllipsis: true,
        hasImages: false,
        fontScale: 1,
        align: 'LEFT',
      })).assertFalse();

      // 6. Five-slot LRU retains prev2/prev/curr/next/next2 and respects pinned slots on eviction
      const lru = new FiveSlotSpreadLru(5);
      expect(lru.put('p0').length).assertEqual(0);
      expect(lru.put('p1').length).assertEqual(0);
      expect(lru.put('p2').length).assertEqual(0);
      expect(lru.put('p3').length).assertEqual(0);
      expect(lru.put('p4').length).assertEqual(0);
      expect(lru.size()).assertEqual(5);
      const evicted = lru.put('p5', ['p0', 'p2']);
      expect(evicted.length).assertEqual(1);
      expect(evicted[0]).assertEqual('p1');
      expect(lru.has('p0')).assertTrue();
      expect(lru.has('p5')).assertTrue();
    });

    it('dualColumnSymmetricMarginsAndHitTestAndAnchorPreservation', 0, async () => {
      const vpW = 940;
      const vpH = 665;
      const spineX = vpW * 0.5;

      // 1. Margin sweep 12 -> 24 -> 40: outerMargin === spineMargin === columnGap / 2 strictly
      const margins: number[] = [12, 24, 40];
      let prevGap = -1;
      let prevColW = 999999;
      for (let i = 0; i < margins.length; i++) {
        const m = margins[i];
        const met = resolvePagedColumnMetrics(vpW, 2, m);
        expect(met.columnCount).assertEqual(2);
        expect(Math.abs(met.outerMargin - m) < 0.001).assertTrue();
        expect(Math.abs(met.spineMargin - m) < 0.001).assertTrue();
        expect(Math.abs(met.columnGap - m * 2) < 0.001).assertTrue();
        expect(Math.abs(resolveSymmetricDualColumnGutter(m) - met.columnGap) < 0.001).assertTrue();
        expect(Math.abs(met.spineX - spineX) < 0.001).assertTrue();
        expect(Math.abs((met.spineX - (met.leftColX + met.columnWidth)) - met.spineMargin) < 0.001).assertTrue();
        expect(Math.abs((met.rightColX - met.spineX) - met.spineMargin) < 0.001).assertTrue();
        expect(Math.abs((vpW - (met.rightColX + met.columnWidth)) - met.outerMargin) < 0.001).assertTrue();
        expect(met.columnGap > prevGap).assertTrue();
        expect(met.columnWidth < prevColW).assertTrue();
        prevGap = met.columnGap;
        prevColW = met.columnWidth;
      }

      // 2. Single-column mode unchanged (zero spine margin / gutter)
      const single = resolvePagedColumnMetrics(vpW, 1, 28);
      expect(single.columnCount).assertEqual(1);
      expect(Math.abs(single.outerMargin - 28) < 0.001).assertTrue();
      expect(single.spineMargin).assertEqual(0);
      expect(single.columnGap).assertEqual(0);
      expect(Math.abs(single.columnWidth - (vpW - 56)) < 0.001).assertTrue();

      // 3. Extremely small margin (< 8) keeps safe spine floor
      const tiny = resolvePagedColumnMetrics(vpW, 2, 4);
      expect(Math.abs(tiny.outerMargin - 4) < 0.001).assertTrue();
      expect(Math.abs(tiny.spineMargin - 8) < 0.001).assertTrue();
      expect(Math.abs(tiny.columnGap - 16) < 0.001).assertTrue();

      // 4. Narrow viewport with huge margin shrinks proportionally without crossing W/2
      const narrow = resolvePagedColumnMetrics(300, 2, 80);
      expect(narrow.outerMargin >= 0 && narrow.spineMargin >= 0).assertTrue();
      expect(Math.abs(narrow.outerMargin - narrow.spineMargin) < 0.001).assertTrue();
      expect(narrow.columnWidth >= 119.99).assertTrue();
      expect(narrow.leftColX + narrow.columnWidth <= narrow.spineX + 0.001).assertTrue();
      expect(narrow.rightColX >= narrow.spineX - 0.001).assertTrue();

      // 5. hitTestSpreadIllustration follows updated symmetric rightColX & typography signature updates
      const base = createDefaultTypographyConfig(2);
      const t12 = cloneTypographyConfig(base, 18, 1.45, 2, 14, 12);
      const t40 = cloneTypographyConfig(base, 18, 1.45, 2, 14, 40);
      expect(t12.columnGutterVp).assertEqual(24);
      expect(t40.columnGutterVp).assertEqual(80);
      expect(computeTypographySignature(t12) !== computeTypographySignature(t40)).assertTrue();

      const emptyPage: RenderedPage = {
        chapterIndex: 0,
        pageIndex: 0,
        lines: [],
        startCharOffset: 0,
        endCharOffset: 0,
        anchorText: '',
        images: [],
      };
      const rightImgPage: RenderedPage = {
        chapterIndex: 0,
        pageIndex: 1,
        lines: [],
        startCharOffset: 0,
        endCharOffset: 0,
        anchorText: '',
        images: [{
          relPath: 'img/a.png',
          altText: '插图',
          x: 10,
          y: 20,
          width: 100,
          height: 80,
          startCharOffset: 0,
          endCharOffset: 1,
        }],
      };
      const spread: PageSpreadSnapshot = {
        chapterIndex: 0,
        chapterTitle: '测试',
        startPageIndex: 0,
        pages: [emptyPage, rightImgPage],
        spreadNumber: 1,
        totalSpreads: 1,
        progressPercent: 100,
      };
      // At m=40, rightColX = 470 + 40 = 510, image x range = [520, 620]
      // Point x=505 (would have hit when gutter was frozen at 40 -> rightColX=490) MUST miss!
      expect(hitTestSpreadIllustration(spread, t40, 505, 60, vpW, vpH) === null).assertTrue();
      // Point x=530 MUST hit!
      const hit = hitTestSpreadIllustration(spread, t40, 530, 60, vpW, vpH);
      expect(hit !== null && hit.relPath === 'img/a.png').assertTrue();

      // 6. Dual-column repeated margin sweep preserves logicalAnchorCharOffset with zero backward drift
      let chapterText = '';
      for (let i = 1; i <= 120; i++) {
        chapterText += `第${i}段：双栏对称页边距重排锚点保真测试文本内容。\n`;
      }
      const measurer: TextMeasurer = new MockScrollTextMeasurer();
      const testBook: Book = {
        bookId: 'margin-test-hm',
        title: '边距测试',
        author: '测试',
        format: 'TXT',
        sourceType: 'LOCAL',
        localPath: '/mem/margin.txt',
        totalChapters: 1,
        progressRatio: 0,
        addedAt: 1000,
        lastReadAt: 1000,
      };
      const engine = new TxtReaderEngine();
      await engine.openWithRawText(
        testBook,
        `第一章 对称边距\n${chapterText}`,
        null,
      );
      engine.updateLayout(vpW, vpH, measurer, cloneTypographyConfig(base, 16, 1.4, 2, 12, 24));
      engine.stepPageSync(true);
      engine.stepPageSync(true);
      const anchorAfterFlip = engine.getCurrentLocator()?.charOffset ?? 0;
      expect(anchorAfterFlip > 0).assertTrue();
      const sweep: number[] = [12, 40, 16, 36, 24];
      for (let i = 0; i < sweep.length; i++) {
        engine.updateLayout(vpW, vpH, measurer, cloneTypographyConfig(base, 16, 1.4, 2, 12, sweep[i]));
        expect(engine.getCurrentLocator()?.charOffset ?? -1).assertEqual(anchorAfterFlip);
      }
    });

    it('singleColumnSimulation_followVerticalDragAndOobSpineConstraints_parity', 0, () => {
      const w = 1080;
      const h = 2200;
      const out5: number[] = [0, 0, 0, 0, 0];

      // 1. 1:1 crease follow across full width (no 0.5W stall) + stable bottom corner anchor
      const gesture = new SimulationCurlGestureState();
      gesture.beginGesture(1848, h);
      gesture.dragTo(900, 1848, h, w);
      gesture.dragTo(540, 1848, h, w);
      gesture.resolvePageCurlTouchAndCorner(w, h, 0.35, true, out5);
      expect(Math.abs((out5[0] + out5[2]) * 0.5 - 720) < 2).assertTrue();
      expect(out5[3] > out5[1]).assertTrue();

      gesture.dragTo(120, 1848, h, w);
      gesture.resolvePageCurlTouchAndCorner(w, h, 0.80, true, out5);
      expect((out5[0] + out5[2]) * 0.5 < w * 0.35).assertTrue();

      // 2. Vertical drag upward keeps anchor near bottom so fold line tilts like real paper
      const anchorBeforeUp = out5[3];
      gesture.dragTo(520, 600, h, w);
      gesture.resolvePageCurlTouchAndCorner(w, h, 0.40, true, out5);
      expect(out5[3] > h * 0.85).assertTrue();
      expect(out5[3] - out5[1] > 600).assertTrue();
      expect(Math.abs(out5[3] - anchorBeforeUp) < 40).assertTrue();

      // 3. Out-of-bounds finger positions strictly obey spine inextensibility circles
      const oobX: number[] = [-600, -600, 1600, 1600];
      const oobY: number[] = [-800, 3200, -400, 2800];
      for (let i = 0; i < oobX.length; i++) {
        gesture.dragTo(oobX[i], oobY[i], h, w);
        gesture.resolvePageCurlTouchAndCorner(w, h, 0.90, true, out5);
        expect(Number.isFinite(out5[0]) && Number.isFinite(out5[1])).assertTrue();
        expect(Math.hypot(out5[0], out5[1] - out5[3]) <= w + 1.5).assertTrue();
        expect(Math.hypot(out5[0], out5[1]) <= Math.hypot(w, out5[3]) + 1.5).assertTrue();
        expect(Math.hypot(out5[0], out5[1] - h) <= Math.hypot(w, h - out5[3]) + 1.5).assertTrue();
      }

      // 4. PREV turn starts seamlessly at left edge (midX = 0) and advances 1:1 rightward
      const prevGesture = new SimulationCurlGestureState();
      prevGesture.beginGesture(1100, h);
      prevGesture.dragTo(180, 1100, h, w);
      prevGesture.resolvePageCurlTouchAndCorner(w, h, 0, false, out5);
      expect(Math.abs((out5[0] + out5[2]) * 0.5) < 1).assertTrue();
      prevGesture.dragTo(480, 1100, h, w);
      prevGesture.resolvePageCurlTouchAndCorner(w, h, 0.30, false, out5);
      expect(Math.abs((out5[0] + out5[2]) * 0.5 - 300) < 2).assertTrue();

      // 5. Small diagonal nudge in top/bottom zone must never explode fold-line intercept across page
      const topNudge = new SimulationCurlGestureState();
      topNudge.beginGesture(0.25 * 1848, 1848);
      topNudge.dragTo(0.85 * 1264, 0.25 * 1848, 1848, 1264);
      topNudge.dragTo(0.85 * 1264 - 20, 0.25 * 1848 + 36, 1848, 1264);
      topNudge.resolvePageCurlTouchAndCorner(1264, 1848, 0.02, true, out5);
      const topMidX = (out5[0] + out5[2]) * 0.5;
      const topMidY = (out5[1] + out5[3]) * 0.5;
      const topXIntercept = topMidX - (0 - topMidY) * ((out5[3] - out5[1]) / (out5[2] - out5[0]));
      expect(topXIntercept > 1264 * 0.92).assertTrue();

      const botNudge = new SimulationCurlGestureState();
      botNudge.beginGesture(0.75 * 1848, 1848);
      botNudge.dragTo(0.85 * 1264, 0.75 * 1848, 1848, 1264);
      botNudge.dragTo(0.85 * 1264 - 20, 0.75 * 1848 - 36, 1848, 1264);
      botNudge.resolvePageCurlTouchAndCorner(1264, 1848, 0.02, true, out5);
      const botMidX = (out5[0] + out5[2]) * 0.5;
      const botMidY = (out5[1] + out5[3]) * 0.5;
      const botXIntercept = botMidX - (1848 - botMidY) * ((out5[3] - out5[1]) / (out5[2] - out5[0]));
      expect(botXIntercept > 1264 * 0.92).assertTrue();

      // 6. Small reverse tremors in TOP/BOTTOM never flip 180deg; MIDDLE small wobble stays calm
      topNudge.dragTo(0.85 * 1264 - 60, 0.25 * 1848 - 80, 1848, 1264);
      topNudge.resolvePageCurlTouchAndCorner(1264, 1848, 0.05, true, out5);
      expect(out5[1] >= out5[3] - 0.01).assertTrue();

      botNudge.dragTo(0.85 * 1264 - 60, 0.75 * 1848 + 80, 1848, 1264);
      botNudge.resolvePageCurlTouchAndCorner(1264, 1848, 0.05, true, out5);
      expect(out5[1] <= out5[3] + 0.01).assertTrue();

      const midWobble = new SimulationCurlGestureState();
      midWobble.beginGesture(924, 1848);
      midWobble.dragTo(0.90 * 1264, 924, 1848, 1264);
      midWobble.dragTo(0.90 * 1264 - 60, 924 + 20, 1848, 1264);
      midWobble.resolvePageCurlTouchAndCorner(1264, 1848, 0.05, true, out5);
      const mwSpan = Math.abs(1848 * ((out5[3] - out5[1]) / (out5[2] - out5[0])));
      expect(mwSpan < 1264 * 0.08).assertTrue();

      // 7. Tap/trajectory PREV & NEXT curls converge smoothly to exact flat endpoints (never rotate into a horizontal bar)
      const tapBotPrev = new SimulationCurlGestureState();
      tapBotPrev.beginGesture(1800, 2200);
      tapBotPrev.resolvePageCurlTouchAndCorner(1080, 2200, 0, false, out5);
      expect(out5[0] <= -1080 * 1.10).assertTrue();
      expect(Math.abs(out5[1] - out5[3]) < 0.5).assertTrue();
      tapBotPrev.resolvePageCurlTouchAndCorner(1080, 2200, 0.96, false, out5);
      const lateSlope = Math.abs((out5[3] - out5[1]) / (out5[2] - out5[0]));
      expect(lateSlope < 1.0).assertTrue();
      tapBotPrev.resolvePageCurlTouchAndCorner(1080, 2200, 1, false, out5);
      expect(Math.abs(out5[0] - 1080) < 0.5).assertTrue();
      expect(Math.abs(out5[1] - out5[3]) < 0.5).assertTrue();
    });
  });
}
