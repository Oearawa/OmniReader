import { describe, it, expect } from '@ohos/hypium';
import {
  Book,
  Locator,
  SyncConflictAction,
  SyncRecord,
  computePartialHash,
  decodeBook,
  decodeLocator,
  decodeSyncRecord,
  encodeBook,
  encodeLocator,
  encodeSyncRecord,
  generateLcgBytes,
  resolveSyncConflict,
  resolveTxtAnchor,
  utf8Encode,
} from '../../Index';
import {
  CONTRACT_SAMPLES_JSON,
  PARTIAL_HASH_VECTORS_JSON,
  SYNC_CONFLICT_VECTORS_JSON,
  TXT_ANCHOR_VECTORS_JSON,
} from './SharedVectorsData.generated';

interface PartialHashInputSpec {
  type: string;
  text?: string;
  length?: number;
  seed?: number;
}

interface PartialHashCase {
  id: string;
  input: PartialHashInputSpec;
  expectedFileSize: number;
  expectedSha256: string;
}

interface PartialHashVectorFile {
  cases: PartialHashCase[];
}

interface SyncConflictCase {
  id: string;
  local: SyncRecord | null;
  remote: SyncRecord | null;
  expectedAction: SyncConflictAction;
  expectedReason: string;
}

interface SyncConflictVectorFile {
  cases: SyncConflictCase[];
}

interface TxtAnchorCase {
  id: string;
  chapterText: string;
  expectedCharOffset: number;
  anchorText: string;
  windowRadius: number;
  expectedResolvedOffset: number;
  expectedMatchType: string;
}

interface TxtAnchorVectorFile {
  cases: TxtAnchorCase[];
}

interface ContractSample {
  id: string;
  schema: string;
  expectValid: boolean;
  payload: Object;
}

interface ContractSampleFile {
  samples: ContractSample[];
}

function generateVectorBytes(spec: PartialHashInputSpec): Uint8Array {
  if (spec.type === 'literal_utf8') {
    return utf8Encode(spec.text ?? '');
  }
  if (spec.type === 'lcg_bytes') {
    return generateLcgBytes(spec.length ?? 0, spec.seed ?? 0);
  }
  throw new Error(`Unsupported input type: ${spec.type}`);
}

export default function sharedTestVectorsTest(): void {
  describe('SharedTestVectorsTest', () => {
    it('partialHash_matchesAllSharedTestVectors', 0, () => {
      const vectors = JSON.parse(PARTIAL_HASH_VECTORS_JSON) as PartialHashVectorFile;
      expect(vectors.cases.length >= 5).assertTrue();

      for (let i = 0; i < vectors.cases.length; i++) {
        const c = vectors.cases[i];
        const bytes = generateVectorBytes(c.input);
        expect(bytes.length).assertEqual(c.expectedFileSize);
        const actual = computePartialHash(bytes);
        expect(actual).assertEqual(c.expectedSha256);
      }
    });

    it('syncConflict_matchesAllSharedTestVectors', 0, () => {
      const vectors = JSON.parse(SYNC_CONFLICT_VECTORS_JSON) as SyncConflictVectorFile;
      expect(vectors.cases.length >= 6).assertTrue();

      for (let i = 0; i < vectors.cases.length; i++) {
        const c = vectors.cases[i];
        const res = resolveSyncConflict(c.local, c.remote);
        expect(res.action).assertEqual(c.expectedAction);
        expect(res.reason).assertEqual(c.expectedReason);
      }
    });

    it('txtAnchorFallback_matchesAllSharedTestVectors', 0, () => {
      const vectors = JSON.parse(TXT_ANCHOR_VECTORS_JSON) as TxtAnchorVectorFile;
      expect(vectors.cases.length >= 6).assertTrue();

      for (let i = 0; i < vectors.cases.length; i++) {
        const c = vectors.cases[i];
        const res = resolveTxtAnchor(
          c.chapterText,
          c.expectedCharOffset,
          c.anchorText,
          c.windowRadius
        );
        expect(res.resolvedOffset).assertEqual(c.expectedResolvedOffset);
        expect(res.matchType).assertEqual(c.expectedMatchType);
      }
    });

    it('contractSamples_validSamplesRoundTripSerializeCleanly', 0, () => {
      const file = JSON.parse(CONTRACT_SAMPLES_JSON) as ContractSampleFile;
      let validCount = 0;
      for (let i = 0; i < file.samples.length; i++) {
        const sample = file.samples[i];
        if (!sample.expectValid) {
          continue;
        }
        validCount++;
        const raw = JSON.stringify(sample.payload);
        if (sample.schema === 'book.schema.json') {
          const decoded: Book = decodeBook(raw);
          const roundTrip: Book = decodeBook(encodeBook(decoded));
          expect(roundTrip.bookId).assertEqual(decoded.bookId);
          expect(roundTrip.format).assertEqual(decoded.format);
        } else if (sample.schema === 'locator.schema.json') {
          const decoded: Locator = decodeLocator(raw);
          const roundTrip: Locator = decodeLocator(encodeLocator(decoded));
          expect(roundTrip.format).assertEqual(decoded.format);
          expect(roundTrip.progressRatio).assertEqual(decoded.progressRatio);
        } else if (sample.schema === 'sync_payload.schema.json') {
          const decoded: SyncRecord = decodeSyncRecord(raw);
          const roundTrip: SyncRecord = decodeSyncRecord(encodeSyncRecord(decoded));
          expect(roundTrip.bookId).assertEqual(decoded.bookId);
          expect(roundTrip.deviceId).assertEqual(decoded.deviceId);
        } else {
          throw new Error(`Unhandled schema: ${sample.schema}`);
        }
      }
      expect(validCount >= 4).assertTrue();
    });
  });
}
