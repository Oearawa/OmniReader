import { describe, it, expect } from '@ohos/hypium';
import {
  ScreenNavigationMode,
  resolveEffectiveColumnCount,
  resolveNavigationMode,
  supportsDualColumn,
} from '../../Index';
import { SCREEN_LAYOUT_VECTORS_JSON } from './SharedVectorsData.generated';

interface NavModeCase {
  id: string;
  widthVp: number;
  heightVp: number;
  currentMode: ScreenNavigationMode | null;
  expectedMode: ScreenNavigationMode;
}

interface DualColumnCase {
  id: string;
  widthVp: number;
  heightVp: number;
  dualColumnMode: string;
  expectedSupportsDualColumn: boolean;
  expectedColumnCount: number;
}

interface ScreenLayoutVectorFile {
  navigationModeCases: NavModeCase[];
  dualColumnCases: DualColumnCase[];
}

export default function screenLayoutPolicyTest(): void {
  describe('ScreenLayoutPolicyTest', () => {
    it('screenLayoutPolicy_matchesAllSharedNoyAcgAndDualColumnVectors', 0, () => {
      const vectors = JSON.parse(SCREEN_LAYOUT_VECTORS_JSON) as ScreenLayoutVectorFile;
      expect(vectors.navigationModeCases.length >= 6).assertTrue();
      expect(vectors.dualColumnCases.length >= 8).assertTrue();

      for (let i = 0; i < vectors.navigationModeCases.length; i++) {
        const c = vectors.navigationModeCases[i];
        const actual = resolveNavigationMode(
          c.widthVp,
          c.heightVp,
          c.currentMode !== null ? c.currentMode : undefined
        );
        expect(actual).assertEqual(c.expectedMode);
      }

      for (let i = 0; i < vectors.dualColumnCases.length; i++) {
        const d = vectors.dualColumnCases[i];
        expect(supportsDualColumn(d.widthVp, d.heightVp)).assertEqual(d.expectedSupportsDualColumn);
        expect(resolveEffectiveColumnCount(d.widthVp, d.heightVp, d.dualColumnMode))
          .assertEqual(d.expectedColumnCount);
      }
    });
  });
}
