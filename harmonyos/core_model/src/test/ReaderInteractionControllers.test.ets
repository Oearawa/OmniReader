import { describe, it, expect } from '@ohos/hypium';
import {
  AppStatePersistenceCoordinator,
  DragDirectionLock,
  GlobalBackCoordinator,
  InMemoryPersistenceStore,
  PageTurnPhysicsConfig,
  ReaderPageTurnMode,
  SLOT_CURRENT,
  SLOT_NEXT,
  SLOT_PREV,
  ThreeSlotBufferPool,
  computeSimulationCurlGeometry,
  resolvePageTurnLayerPlan,
  createPageDelegate,
  evaluateAbortAnimSettlement,
  evaluatePageTurnGestureStateless,
  evaluateScrollStep,
  evaluateTapWithOverlay,
} from '../../Index';
import { READER_INTERACTION_VECTORS_JSON } from './SharedVectorsData.generated';

interface GestureVectorCase {
  id: string;
  viewportWidth: number;
  initialDx: number;
  initialDy: number;
  moveSteps?: number[];
  finalDx: number;
  velocityPerSec: number;
  hasPrev: boolean;
  hasNext: boolean;
  expectedLockedDirection: string;
  expectedOutcome: string;
  expectedClampedDragOffset: number;
  expectedRubberBand: boolean;
}

interface AbortAnimVectorCase {
  id: string;
  isAnimating: boolean;
  pendingDirection: DragDirectionLock;
  currentPage: number;
  totalPages: number;
  expectedSettledPage: number;
  expectedCommittedPendingTurn: boolean;
  expectedResetOffsetToZero: boolean;
}

interface OverlayTapIsolationVectorCase {
  id: string;
  hasOverlayOpen: boolean;
  wasDraggingPastSlop: boolean;
  tapXRatio: number;
  expectedTapAction: string;
}

interface GlobalBackVectorCase {
  id: string;
  hasActiveDialog: boolean;
  hasReaderOverlay: boolean;
  isReaderOpen: boolean;
  isFocusMode: boolean;
  activeTab: string;
  nowMs: number;
  lastBackPressMs: number;
  expectedAction: string;
  expectedIntercepted: boolean;
}

interface BackConfig {
  exitConfirmWindowMs: number;
}

interface SimulationCurlVectorCase {
  id: string;
  viewWidth: number;
  viewHeight: number;
  rawCreaseX: number | null;
  touchY: number | null;
  expectedCurlVisible: boolean;
  expectedCreaseX: number;
}

interface ScrollDelegateVectorCase {
  id: string;
  viewportHeight: number;
  currentScrollOffsetY: number;
  deltaY: number;
  hasPrev: boolean;
  hasNext: boolean;
  expectedSlotShift: string;
  expectedSettledOffsetY: number;
  expectedBoundary: string;
}

interface PageTurnLayerVectorCase {
  id: string;
  mode: ReaderPageTurnMode;
  viewportWidth: number;
  dragOffsetPx: number;
  lockedDirection: DragDirectionLock;
  expectedBottomSlot: string;
  expectedTopSlot: string;
  expectedBottomOffsetX: number;
  expectedTopOffsetX: number;
  expectedShadowEdgeX: number;
  expectedShadowToRight: boolean;
  expectedTurningNext: boolean;
}

interface InteractionVectorsFile {
  physicsConfig: PageTurnPhysicsConfig;
  backConfig: BackConfig;
  gesturePhysicsCases: GestureVectorCase[];
  abortAnimCases: AbortAnimVectorCase[];
  overlayTapIsolationCases: OverlayTapIsolationVectorCase[];
  globalBackCases: GlobalBackVectorCase[];
  simulationCurlCases: SimulationCurlVectorCase[];
  scrollDelegateCases: ScrollDelegateVectorCase[];
  pageTurnLayerCases: PageTurnLayerVectorCase[];
}

export default function readerInteractionControllersTest(): void {
  describe('ReaderInteractionControllersTest', () => {
    it('pageTurnPhysics_abortAnim_overlayIsolation_andGlobalBack_matchAllSharedVectors', 0, () => {
      const vectors = JSON.parse(READER_INTERACTION_VECTORS_JSON) as InteractionVectorsFile;
      expect(vectors.gesturePhysicsCases.length >= 12).assertTrue();
      expect(vectors.abortAnimCases.length >= 4).assertTrue();
      expect(vectors.overlayTapIsolationCases.length >= 6).assertTrue();
      expect(vectors.globalBackCases.length >= 8).assertTrue();

      for (let i = 0; i < vectors.gesturePhysicsCases.length; i++) {
        const c = vectors.gesturePhysicsCases[i];
        const actual = evaluatePageTurnGestureStateless(
          c.viewportWidth,
          c.initialDx,
          c.initialDy,
          c.finalDx,
          c.velocityPerSec,
          c.hasPrev,
          c.hasNext,
          vectors.physicsConfig,
          c.moveSteps ?? []
        );
        expect(actual.lockedDirection).assertEqual(c.expectedLockedDirection);
        expect(actual.outcome).assertEqual(c.expectedOutcome);
        expect(actual.isRubberBand).assertEqual(c.expectedRubberBand);
        expect(Math.abs(actual.clampedDragOffset - c.expectedClampedDragOffset) <= 0.05).assertTrue();
      }

      for (let i = 0; i < vectors.abortAnimCases.length; i++) {
        const a = vectors.abortAnimCases[i];
        const actual = evaluateAbortAnimSettlement(
          a.isAnimating,
          a.pendingDirection,
          a.currentPage,
          a.totalPages
        );
        expect(actual.settledPage).assertEqual(a.expectedSettledPage);
        expect(actual.committedPendingTurn).assertEqual(a.expectedCommittedPendingTurn);
        expect(actual.resetOffsetToZero).assertEqual(a.expectedResetOffsetToZero);
      }

      for (let i = 0; i < vectors.overlayTapIsolationCases.length; i++) {
        const t = vectors.overlayTapIsolationCases[i];
        const actual = evaluateTapWithOverlay(
          t.hasOverlayOpen,
          t.wasDraggingPastSlop,
          t.tapXRatio
        );
        expect(actual).assertEqual(t.expectedTapAction);
      }

      const backCoordinator = new GlobalBackCoordinator(vectors.backConfig.exitConfirmWindowMs);
      for (let i = 0; i < vectors.globalBackCases.length; i++) {
        const b = vectors.globalBackCases[i];
        const decision = backCoordinator.evaluate({
          hasActiveDialog: b.hasActiveDialog,
          hasReaderOverlay: b.hasReaderOverlay,
          isReaderOpen: b.isReaderOpen,
          isFocusMode: b.isFocusMode,
          activeTab: b.activeTab,
          nowMs: b.nowMs,
          lastBackPressMs: b.lastBackPressMs,
        });
        expect(decision.action).assertEqual(b.expectedAction);
        expect(decision.intercepted).assertEqual(b.expectedIntercepted);
      }
    });

    it('readerSettings_simulationPageTurnModeRoundTripsInPersistence', 0, async () => {
      const store = new InMemoryPersistenceStore();
      const session1 = new AppStatePersistenceCoordinator(store);
      const saved = await session1.saveReaderSettings({ pageTurnMode: 'simulation', fontSizeSp: 20 });
      expect(saved.pageTurnMode).assertEqual('simulation');

      const session2 = new AppStatePersistenceCoordinator(store);
      const hydrated = await session2.hydrateColdStart();
      expect(hydrated.settings.pageTurnMode).assertEqual('simulation');
      expect(hydrated.settings.fontSizeSp).assertEqual(20);
    });

    it('pageDelegates_allFiveModes_simulationCurl_scrollSteps_andThreeSlotPool_matchVectors', 0, async () => {
      const vectors = JSON.parse(READER_INTERACTION_VECTORS_JSON) as InteractionVectorsFile;
      expect(vectors.simulationCurlCases.length >= 5).assertTrue();
      for (let i = 0; i < vectors.simulationCurlCases.length; i++) {
        const s = vectors.simulationCurlCases[i];
        const g = computeSimulationCurlGeometry(s.viewWidth, s.viewHeight, s.rawCreaseX, s.touchY);
        expect(Number.isFinite(g.foldTopX)).assertTrue();
        expect(Number.isFinite(g.foldBottomX)).assertTrue();
        expect(Number.isFinite(g.frontCtrlX)).assertTrue();
        expect(Number.isFinite(g.backCtrlX)).assertTrue();
        expect(g.backLeftTop <= g.foldTopX && g.backLeftBottom <= g.foldBottomX).assertTrue();
        expect(g.isCurlVisible).assertEqual(s.expectedCurlVisible);
        expect(Math.abs(g.creaseX - s.expectedCreaseX) <= 0.05).assertTrue();
      }
      const nanGeom = computeSimulationCurlGeometry(Number.NaN, -10, Number.POSITIVE_INFINITY, Number.NaN);
      expect(Number.isFinite(nanGeom.creaseX) && Number.isFinite(nanGeom.foldTopX)).assertTrue();

      expect(vectors.scrollDelegateCases.length >= 4).assertTrue();
      for (let i = 0; i < vectors.scrollDelegateCases.length; i++) {
        const sc = vectors.scrollDelegateCases[i];
        const res = evaluateScrollStep(
          sc.viewportHeight,
          sc.currentScrollOffsetY,
          sc.deltaY,
          sc.hasPrev,
          sc.hasNext
        );
        expect(res.slotShift).assertEqual(sc.expectedSlotShift);
        expect(res.boundary).assertEqual(sc.expectedBoundary);
        expect(Math.abs(res.settledOffsetY - sc.expectedSettledOffsetY) <= 0.05).assertTrue();
      }

      const destroyed: string[] = [];
      let idSeq = 0;
      const pool = new ThreeSlotBufferPool<string>(
        (w: number, h: number): string => {
          idSeq += 1;
          return `buf_${idSeq}_${w}x${h}`;
        },
        (buf: string): void => {
          destroyed.push(buf);
        },
        (_buf: string, _key: string, _w: number, _h: number): string | null => { return null; }
      );
      pool.ensureSlots('c0p0', 'c0p1', 'c0p2', 400, 800);
      expect(pool.bufferAllocations).assertEqual(3);
      expect(pool.totalRenders).assertEqual(3);

      pool.rotateNext('c0p3', 400, 800);
      expect(pool.bufferAllocations).assertEqual(3);
      expect(pool.totalRenders).assertEqual(4);
      expect(pool.getSlotKey(SLOT_PREV)).assertEqual('c0p1');
      expect(pool.getSlotKey(SLOT_CURRENT)).assertEqual('c0p2');
      expect(pool.getSlotKey(SLOT_NEXT)).assertEqual('c0p3');

      pool.rotatePrev('c0p0', 400, 800);
      expect(pool.bufferAllocations).assertEqual(3);
      expect(pool.totalRenders).assertEqual(5);
      expect(pool.getSlotKey(SLOT_PREV)).assertEqual('c0p0');

      pool.invalidateAll();
      pool.ensureSlots('c0p0_fs22', 'c0p1_fs22', 'c0p2_fs22', 400, 800);
      expect(pool.bufferAllocations).assertEqual(3);
      expect(pool.totalRenders).assertEqual(8);

      pool.releaseAll();
      expect(destroyed.length).assertEqual(3);

      expect(createPageDelegate('cover').modeWireValue).assertEqual('slide');
      const modes: ReaderPageTurnMode[] = ['slide', 'simulation', 'scroll', 'none'];
      for (let i = 0; i < modes.length; i++) {
        const m = modes[i];
        const d = createPageDelegate(m);
        expect(d.modeWireValue).assertEqual(m);
        expect(d.isVerticalScroll).assertEqual(m === 'scroll');
        if (!d.isVerticalScroll) {
          d.onTouchDown(300, 400);
          d.onTouchMove(-45, 2, 255, 402, 400, 800, true, true);
          const up = d.onTouchUp(-45, 2, -200, 0, 400, 800, true, true);
          expect(up.outcome).assertEqual('COMMIT_NEXT');
          if (m === 'none') {
            expect(up.durationMs).assertEqual(0);
          }
        } else {
          d.onTouchDown(200, 600);
          d.onTouchMove(2, -14, 202, 586, 400, 800, true, true);
          const frame = d.onTouchMove(2, -180, 202, 420, 400, 800, true, true);
          expect(frame.visualOffsetPx < 0).assertTrue();
          expect(d.onTapZone(0.5, 0.85, false, false)).assertEqual('NEXT_PAGE');
        }
      }

      const scrollStore = new InMemoryPersistenceStore();
      const c1 = new AppStatePersistenceCoordinator(scrollStore);
      const savedScroll = await c1.saveReaderSettings({ pageTurnMode: 'scroll', theme: 'dark' });
      expect(savedScroll.pageTurnMode).assertEqual('scroll');
      expect(savedScroll.theme).assertEqual('dark');
      const c2 = new AppStatePersistenceCoordinator(scrollStore);
      expect((await c2.hydrateColdStart()).settings.pageTurnMode).assertEqual('scroll');

      expect(vectors.pageTurnLayerCases.length >= 6).assertTrue();
      for (let i = 0; i < vectors.pageTurnLayerCases.length; i++) {
        const lc = vectors.pageTurnLayerCases[i];
        const plan = resolvePageTurnLayerPlan(
          lc.mode,
          lc.viewportWidth,
          lc.dragOffsetPx,
          lc.lockedDirection
        );
        const slotName = (slot: number): string =>
          slot === SLOT_PREV ? 'PREV' : (slot === SLOT_NEXT ? 'NEXT' : 'CURRENT');
        expect(slotName(plan.bottomSlot)).assertEqual(lc.expectedBottomSlot);
        expect(slotName(plan.topSlot)).assertEqual(lc.expectedTopSlot);
        expect(Math.abs(plan.bottomOffsetX - lc.expectedBottomOffsetX) <= 0.05).assertTrue();
        expect(Math.abs(plan.topOffsetX - lc.expectedTopOffsetX) <= 0.05).assertTrue();
        expect(Math.abs(plan.shadowEdgeX - lc.expectedShadowEdgeX) <= 0.05).assertTrue();
        expect(plan.shadowToRight).assertEqual(lc.expectedShadowToRight);
        expect(plan.turningNext).assertEqual(lc.expectedTurningNext);
      }
    });
  });
}
