import { describe, expect, it } from '@ohos/hypium';
import {
  AUDIT_FLAG_FALLBACK_INSTANT_CUT,
  AUDIT_FLAG_MODE_MISMATCH,
  AUDIT_FLAG_SNAPSHOT_HIT,
  AUDIT_FLAG_SNAPSHOT_MISS_UNDERLAY,
  AuditTelemetryRing,
  parseAuditCommandMap,
  resolveAuditScrubCoordinates,
} from '../main/ets/reader/OmniAuditBridge';

export default function omniAuditBridgeTest(): void {
  describe('OmniAuditBridgeTest', () => {
    it('telemetryRing_handlesWraparoundPercentilesFlagsAndCurve', 0, () => {
      const ring = new AuditTelemetryRing(16);
      expect(ring.isActive()).assertFalse();
      ring.recordFrame(10, 2, 0.5, AUDIT_FLAG_SNAPSHOT_HIT);
      expect(ring.getFrameCount()).assertEqual(0);

      ring.reset();
      expect(ring.isActive()).assertTrue();
      for (let i = 1; i <= 20; i++) {
        const dt = i === 20 ? 22 : 8;
        const fl = i % 2 === 0 ? AUDIT_FLAG_SNAPSHOT_HIT : AUDIT_FLAG_SNAPSHOT_MISS_UNDERLAY;
        ring.recordFrame(dt, 1.2, i / 20, fl);
      }
      ring.recordEventFlags(AUDIT_FLAG_FALLBACK_INSTANT_CUT);
      ring.recordEventFlags(AUDIT_FLAG_MODE_MISMATCH);
      expect(ring.getFrameCount()).assertEqual(16);

      const json = ring.dumpJson({
        ready: true,
        platform: 'harmony',
        book: '龙族',
        chapter: 0,
        pageIndex: 2,
        totalPages: 10,
        charOffset: 100,
        columnCount: 2,
        mode: 'simulation',
        theme: 'sepia',
        viewport: '800x600',
        safeArea: '28,20,0,0',
      });
      expect(json.indexOf('"frameCount":16') >= 0).assertTrue();
      expect(json.indexOf('"over16_7ms":1') >= 0).assertTrue();
      expect(json.indexOf('"snapshotHitRate":0.5') >= 0).assertTrue();
      expect(json.indexOf('"fallbackCount":1') >= 0).assertTrue();
      expect(json.indexOf('"modeMismatchCount":1') >= 0).assertTrue();
      expect(json.indexOf('"selfFlipCount":0') >= 0).assertTrue();
      expect(json.indexOf('"monotonicViolationCount":0') >= 0).assertTrue();
      expect(json.indexOf('"droppedAnimCount":0') >= 0).assertTrue();
      expect(json.indexOf('"staleSessionCallbackCount":0') >= 0).assertTrue();
      expect(json.indexOf('"progressCurve":[') >= 0).assertTrue();

      ring.recordSelfFlip();
      ring.recordMonotonicViolation();
      ring.recordDroppedAnim();
      ring.recordStaleSessionCallback();
      const json2 = ring.dumpJson({
        ready: true,
        platform: 'harmony',
        book: '龙族',
        chapter: 0,
        pageIndex: 2,
        totalPages: 10,
        charOffset: 100,
        columnCount: 2,
        mode: 'simulation',
        theme: 'sepia',
        viewport: '800x600',
        safeArea: '28,20,0,0',
      });
      expect(json2.indexOf('"selfFlipCount":1') >= 0).assertTrue();
      expect(json2.indexOf('"monotonicViolationCount":1') >= 0).assertTrue();
      expect(json2.indexOf('"droppedAnimCount":1') >= 0).assertTrue();
      expect(json2.indexOf('"staleSessionCallbackCount":1') >= 0).assertTrue();
      ring.recordReleaseJumpRatio(0.062);
      ring.recordCancelSnapRatio(0.008);
      ring.recordFirstDragJumpRatio(0.015);
      ring.recordRenderDraw(1.25);
      ring.recordRenderDraw(2.10);
      ring.recordVsyncTick();
      ring.recordVsyncTick();
      ring.recordRasterCost(18.5);
      const json3 = ring.dumpJson({
        ready: true,
        platform: 'harmony',
        book: '龙族',
        chapter: 0,
        pageIndex: 2,
        totalPages: 10,
        charOffset: 100,
        columnCount: 2,
        mode: 'simulation',
        theme: 'sepia',
        viewport: '800x600',
        safeArea: '28,20,0,0',
      });
      expect(json3.indexOf('"maxReleaseJumpRatio":0.062') >= 0).assertTrue();
      expect(json3.indexOf('"maxCancelSnapRatio":0.008') >= 0).assertTrue();
      expect(json3.indexOf('"maxFirstDragJumpRatio":0.015') >= 0).assertTrue();
      expect(json3.indexOf('"drawCount":2') >= 0).assertTrue();
      expect(json3.indexOf('"vsyncCount":2') >= 0).assertTrue();
      expect(json3.indexOf('"drawVsyncRatio":1') >= 0).assertTrue();
      expect(json3.indexOf('"rasterCount":1') >= 0).assertTrue();
      expect(json3.indexOf('"rasterMaxMs":18.5') >= 0).assertTrue();
    });

    it('parseAuditCommandMap_validatesJumpScrubAndRejectsInvalid', 0, () => {
      const jumpMap = new Map<string, string>();
      jumpMap.set('book', '龙族');
      jumpMap.set('columnCount', '2');
      jumpMap.set('mode', 'simulation');
      jumpMap.set('theme', 'dark');
      const jump = parseAuditCommandMap('jump', jumpMap, 3);
      expect(jump.kind).assertEqual('jump');
      expect(jump.jump !== null && jump.jump.book === '龙族' && jump.jump.columnCount === 2).assertTrue();

      const scrubMap = new Map<string, string>();
      scrubMap.set('active', 'true');
      scrubMap.set('direction', 'prev');
      scrubMap.set('progress', '1.8');
      scrubMap.set('touchYRatio', '0.85');
      const scrub = parseAuditCommandMap('scrub', scrubMap, 4);
      expect(scrub.kind).assertEqual('scrub');
      expect(scrub.scrub !== null && scrub.scrub.active && scrub.scrub.progress === 1).assertTrue();

      const invalid = parseAuditCommandMap('unknown_op', new Map<string, string>(), 5);
      expect(invalid.kind).assertEqual('invalid');

      const coords = resolveAuditScrubCoordinates('next', 0.5, -1, 0.85, 1000, 800);
      expect(Math.abs(coords[0] - (-500)) < 0.1).assertTrue();
      expect(Math.abs(coords[1] - 500) < 0.1).assertTrue();
      expect(Math.abs(coords[2] - 680) < 0.1).assertTrue();
    });
  });
}
