import { describe, it, expect } from '@ohos/hypium';
import {
  EpubEngine,
  PdfEngine,
  ReaderEngineRouter,
  TxtEngine,
} from 'engine_reader';
import {
  buildColumnsTemplate,
  resolveAdaptiveLayoutConfig,
  resolveBookshelfColumnsForWidth,
  resolveBreakpoint,
} from '../main/ets/common/BreakpointSystem';

export default function breakpointSystemTest(): void {
  describe('BreakpointSystemTest', () => {
    it('resolveBreakpoint_mapsSmMdLgCorrectly', 0, () => {
      expect(resolveBreakpoint(360)).assertEqual('sm');
      expect(resolveBreakpoint(599)).assertEqual('sm');
      expect(resolveBreakpoint(600)).assertEqual('md');
      expect(resolveBreakpoint(839)).assertEqual('md');
      expect(resolveBreakpoint(840)).assertEqual('lg');
      expect(resolveBreakpoint(1280)).assertEqual('lg');
    });

    it('resolveAdaptiveLayoutConfig_returnsExpectedColumnsAndModes', 0, () => {
      const sm = resolveAdaptiveLayoutConfig('sm');
      expect(sm.navigationMode).assertEqual('bottom_tabs');
      expect(sm.bookshelfColumns).assertEqual(3);

      const md = resolveAdaptiveLayoutConfig('md');
      expect(md.navigationMode).assertEqual('sidebar');
      expect(md.bookshelfColumns).assertEqual(4);

      const lg = resolveAdaptiveLayoutConfig('lg');
      expect(lg.navigationMode).assertEqual('sidebar');
      expect(lg.bookshelfColumns).assertEqual(5);
    });

    it('readerEngineRouter_routesEachFormatToIsolatedEngine', 0, () => {
      const router = new ReaderEngineRouter();
      expect(router.engineFor('TXT') instanceof TxtEngine).assertTrue();
      expect(router.engineFor('WEB') instanceof TxtEngine).assertTrue();
      expect(router.engineFor('EPUB') instanceof EpubEngine).assertTrue();
      expect(router.engineFor('PDF') instanceof PdfEngine).assertTrue();
    });

    it('resolveBookshelfColumnsForWidth_scalesFullWidthBookshelfCleanly', 0, () => {
      // sm straight phone (360–599vp) returns 3 columns (<300 returns 2)
      expect(resolveBookshelfColumnsForWidth(280)).assertEqual(2);
      expect(resolveBookshelfColumnsForWidth(360)).assertEqual(3);
      expect(resolveBookshelfColumnsForWidth(412)).assertEqual(3);

      // md/lg full-width areas scale cleanly up to 6 columns without overflow
      expect(resolveBookshelfColumnsForWidth(600)).assertEqual(4);
      expect(resolveBookshelfColumnsForWidth(960)).assertEqual(6);
      expect(buildColumnsTemplate(resolveBookshelfColumnsForWidth(360))).assertEqual('1fr 1fr 1fr');
    });
  });
}
