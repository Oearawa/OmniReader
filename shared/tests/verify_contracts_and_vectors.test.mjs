import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import { SchemaRegistry } from '../scripts/schema_validator.mjs';
import {
  generateVectorBytes,
  computePartialHash,
  resolveTxtAnchor,
  resolveSyncConflict,
  splitTxtChapters,
  sanitizeBookIdForWebDav,
  buildWebDavProgressPath,
  planCacheLruEvictions,
  evaluatePageTurnGesture,
  evaluateAbortAnimSettlement,
  evaluateTapWithOverlay,
  resolveGlobalBackAction,
  computeSimulationCurlGeometry,
  resolvePageTurnLayerPlan,
  evaluateScrollStep,
  simulateThreeSlotCache,
  resolveScreenNavigationMode,
  supportsDualColumnLayout,
  resolveEffectiveColumnCount,
  buildSearchSnippet,
  searchBookChapters,
  formatAnnotationsMarkdown,
  mergeBookmarks,
  mergeHighlightNotes,
  mergeReaderSettings,
  mergeReadingSessions,
  computeReadingStatsSnapshot,
  filterAndSortBooks,
  mergeBookGroups,
  validateBackupEntryPath,
  planBackupRestoreMerge,
  tickSleepTimer,
  locateSentenceOnPages,
  normalizeLookupQuery,
  formatAllBooksAnnotationsMarkdown,
  sanitizeTransferFilename,
  resolveOpdsUrl,
  expandOpdsSearchTemplate,
  classifyOpdsLink,
  applyReplaceRulesToText,
  parseReplaceRulesJson,
  isValidThemeWire,
  sanitizeThemeWire,
  computeContrastRatio,
  applyTtsSkipRules,
  buildReadingHeatmap,
} from '../scripts/algorithms.mjs';
import {
  buildEpubCfi,
  parseEpubCfi,
  extractSpineIndexFromCfi,
  compareEpubCfi,
  normalizeEpubResourcePath,
  resolveEpubTocHref,
  matchEpubSpineIndex,
} from '../epub-runtime/src/cfi.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const sharedRoot = path.resolve(__dirname, '..');
const contractsDir = path.join(sharedRoot, 'contracts');
const vectorsDir = path.join(sharedRoot, 'test-vectors');

const registry = new SchemaRegistry(contractsDir);

function readJson(filePath) {
  return JSON.parse(fs.readFileSync(filePath, 'utf8'));
}

test('contracts: all 3 required JSON Schemas exist and have valid metadata', () => {
  const requiredSchemas = [
    'book.schema.json',
    'locator.schema.json',
    'sync_payload.schema.json',
  ];

  for (const name of requiredSchemas) {
    const schemaPath = path.join(contractsDir, name);
    assert.ok(fs.existsSync(schemaPath), `Missing schema: ${name}`);
    const schema = readJson(schemaPath);
    assert.equal(schema.$schema, 'https://json-schema.org/draft/2020-12/schema', `${name} $schema`);
    assert.ok(typeof schema.$id === 'string' && schema.$id.endsWith(name), `${name} $id`);
    assert.ok(typeof schema.title === 'string' && schema.title.length > 0, `${name} title`);
    assert.equal(schema.type, 'object', `${name} root type`);
    assert.ok(schema.properties && Object.keys(schema.properties).length > 0, `${name} properties`);
  }
});

test('contracts: positive and negative contract_samples.vectors.json validate as expected', () => {
  const data = readJson(path.join(vectorsDir, 'contract_samples.vectors.json'));
  assert.ok(Array.isArray(data.samples) && data.samples.length >= 6);

  for (const sample of data.samples) {
    const res = registry.validate(sample.schema, sample.payload);
    if (sample.expectValid) {
      assert.equal(
        res.valid,
        true,
        `Sample ${sample.id} should be valid against ${sample.schema}, got errors: ${res.errors.join('; ')}`
      );
    } else {
      assert.equal(
        res.valid,
        false,
        `Sample ${sample.id} should be INVALID against ${sample.schema}`
      );
    }
  }
});

test('test-vectors: partial_hash.vectors.json has >= 5 cases and matches reference SHA-256', () => {
  const data = readJson(path.join(vectorsDir, 'partial_hash.vectors.json'));
  assert.ok(Array.isArray(data.cases) && data.cases.length >= 5, 'Need at least 5 partial hash cases');

  for (const c of data.cases) {
    const buf = generateVectorBytes(c.input);
    assert.equal(buf.length, c.expectedFileSize, `${c.id}: fileSize mismatch`);
    const digest = computePartialHash(buf);
    assert.equal(digest, c.expectedSha256, `${c.id}: SHA-256 mismatch`);
  }

  // Verify partial-hash sampling property on 300 KiB disjoint case:
  // Gap between head [0, 65536) and mid [120832, 186368) includes offset 80000.
  const largeCase = data.cases.find((c) => c.id === 'ph_06_disjoint_300kib');
  assert.ok(largeCase, 'Expected ph_06_disjoint_300kib vector');
  const bufGapMutated = generateVectorBytes(largeCase.input);
  bufGapMutated[80000] ^= 0xff;
  assert.equal(
    computePartialHash(bufGapMutated),
    largeCase.expectedSha256,
    'Mutating a byte outside head/mid/tail windows should preserve partial hash'
  );

  const bufMidMutated = generateVectorBytes(largeCase.input);
  bufMidMutated[150000] ^= 0xff;
  assert.notEqual(
    computePartialHash(bufMidMutated),
    largeCase.expectedSha256,
    'Mutating a byte inside mid window must change partial hash'
  );
});

test('test-vectors: sync_conflict.vectors.json validates against sync_payload.schema.json and passes conflict logic', () => {
  const data = readJson(path.join(vectorsDir, 'sync_conflict.vectors.json'));
  assert.ok(Array.isArray(data.cases) && data.cases.length >= 6, 'Need at least 6 sync conflict cases');

  for (const c of data.cases) {
    if (c.local !== null) {
      const localCheck = registry.validate('sync_payload.schema.json', c.local);
      assert.equal(
        localCheck.valid,
        true,
        `${c.id} local invalid: ${localCheck.errors.join('; ')}`
      );
    }
    if (c.remote !== null) {
      const remoteCheck = registry.validate('sync_payload.schema.json', c.remote);
      assert.equal(
        remoteCheck.valid,
        true,
        `${c.id} remote invalid: ${remoteCheck.errors.join('; ')}`
      );
    }

    const res = resolveSyncConflict(c.local, c.remote);
    assert.equal(res.action, c.expectedAction, `${c.id}: action mismatch`);
    assert.equal(res.reason, c.expectedReason, `${c.id}: reason mismatch`);
  }
});

test('test-vectors: txt_anchor_fallback.vectors.json passes deterministic anchor search', () => {
  const data = readJson(path.join(vectorsDir, 'txt_anchor_fallback.vectors.json'));
  assert.ok(Array.isArray(data.cases) && data.cases.length >= 6, 'Need at least 6 TXT anchor fallback cases');

  for (const c of data.cases) {
    const res = resolveTxtAnchor(
      c.chapterText,
      c.expectedCharOffset,
      c.anchorText,
      c.windowRadius
    );
    assert.equal(res.resolvedOffset, c.expectedResolvedOffset, `${c.id}: resolvedOffset mismatch`);
    assert.equal(res.matchType, c.expectedMatchType, `${c.id}: matchType mismatch`);
  }
});

test('test-vectors: txt_chapter_split.vectors.json matches shared txt_chapter_rules.json', () => {
  const rules = readJson(path.join(contractsDir, 'txt_chapter_rules.json'));
  assert.ok(Array.isArray(rules.patterns) && rules.patterns.length >= 3);
  const data = readJson(path.join(vectorsDir, 'txt_chapter_split.vectors.json'));
  assert.ok(Array.isArray(data.cases) && data.cases.length >= 6);

  for (const c of data.cases) {
    const chapters = splitTxtChapters(
      c.rawText,
      rules,
      c.fallbackChunkCharsOverride ?? null
    );
    assert.equal(
      chapters.length,
      c.expectedChapters.length,
      `${c.id}: chapter count mismatch`
    );
    for (let i = 0; i < c.expectedChapters.length; i++) {
      const exp = c.expectedChapters[i];
      const act = chapters[i];
      assert.equal(act.index, exp.index, `${c.id}[${i}]: index mismatch`);
      assert.equal(act.title, exp.title, `${c.id}[${i}]: title mismatch`);
      assert.ok(
        act.content.startsWith(exp.startsWith),
        `${c.id}[${i}]: content did not start with ${JSON.stringify(exp.startsWith)}`
      );
      if (c.expectedNormalizedNewlines) {
        assert.equal(act.content.includes('\r'), false, `${c.id}[${i}]: unnormalized CR found`);
      }
    }
  }
});

test('contracts: webdav_layout.json defines deterministic remote progress path and safeBookId', () => {
  const layout = readJson(path.join(contractsDir, 'webdav_layout.json'));
  assert.equal(layout.progressPathPrefix, 'omni-reader/v1/progress');
  assert.deepEqual(layout.directorySegments, ['omni-reader', 'v1', 'progress']);
  assert.equal(layout.fileExtension, '.json');
  assert.ok(Array.isArray(layout.examples) && layout.examples.length >= 2);

  for (const ex of layout.examples) {
    const fileName = `${sanitizeBookIdForWebDav(ex.bookId)}${layout.fileExtension}`;
    assert.equal(fileName, ex.expectedFileName);
    assert.equal(buildWebDavProgressPath(ex.bookId, layout), ex.expectedRelativePath);
  }
});

test('epub-runtime: foliate-js vendor & single-page host build, bridge schema valid, and epub_cfi.vectors.json passes', () => {
  const bridgeSchema = readJson(path.join(contractsDir, 'epub_bridge.schema.json'));
  assert.equal(bridgeSchema.properties.virtualOrigin.const, 'https://epub.omnireader.local');
  assert.equal(bridgeSchema.properties.readerShellPath.const, '/__omni__/reader.html');
  assert.equal(bridgeSchema.properties.foliateHostPath.const, '/__omni__/omni-foliate-host.js');
  assert.equal(bridgeSchema.properties.bookMountPrefix.const, '/book/');

  const distDir = path.join(sharedRoot, 'epub-runtime', 'dist');
  const readerHtmlPath = path.join(distDir, 'reader.html');
  const hostJsPath = path.join(distDir, 'omni-foliate-host.js');
  assert.ok(fs.existsSync(readerHtmlPath), 'Expected built reader.html single-page shell');
  assert.ok(fs.existsSync(hostJsPath), 'Expected built omni-foliate-host.js');

  const readerHtml = fs.readFileSync(readerHtmlPath, 'utf8');
  assert.ok(readerHtml.includes('<foliate-view'), 'reader.html must mount <foliate-view>');
  assert.ok(readerHtml.includes('omni-foliate-host.js'), 'reader.html must load omni-foliate-host.js');

  const hostCode = fs.readFileSync(hostJsPath, 'utf8');
  assert.ok(hostCode.includes('OmniFoliateHost'), 'Host must expose OmniFoliateHost');
  assert.ok(hostCode.includes('Overlayer.highlight'), 'Host must render highlights via foliate-js Overlayer');
  assert.ok(hostCode.includes('@font-face'), 'Host must support custom @font-face injection');
  assert.ok(hostCode.includes('OmniCustomFont'), 'Host must declare OmniCustomFont family');
  assert.ok(hostCode.includes('customFontUrl'), 'Host must accept customFontUrl in render config');
  assert.ok(hostCode.includes('onRelocate'), 'Host must emit onRelocate callback');
  assert.ok(hostCode.includes('onTocLoaded'), 'Host must emit onTocLoaded callback');
  assert.ok(hostCode.includes('https://epub.omnireader.local/book/'), 'Host must use native extracted /book/ loader');

  const requiredFoliateModules = [
    'LICENSE',
    'view.js',
    'paginator.js',
    'epub.js',
    'epubcfi.js',
    'overlayer.js',
    'fixed-layout.js',
    'progress.js',
    'text-walker.js',
  ];
  for (const mod of requiredFoliateModules) {
    const p = path.join(distDir, 'vendor', 'foliate-js', mod);
    assert.ok(fs.existsSync(p), `Missing dist foliate-js artifact: ${mod}`);
    assert.ok(fs.statSync(p).size > 100, `Unexpectedly empty foliate-js module: ${mod}`);
  }
  assert.ok(
    !fs.existsSync(path.join(sharedRoot, 'epub-runtime', 'vendor', 'foliate-js', '.git')),
    'Vendor foliate-js must not contain .git directory'
  );

  const bundlePath = path.join(distDir, 'omni-epub-runtime.js');
  assert.ok(fs.existsSync(bundlePath), 'Expected built omni-epub-runtime.js bundle');
  const bundleCode = fs.readFileSync(bundlePath, 'utf8');
  assert.ok(bundleCode.includes('OmniEpubRuntime'), 'Bundle must expose OmniEpubRuntime');

  const vectors = readJson(path.join(vectorsDir, 'epub_cfi.vectors.json'));
  assert.ok(vectors.cfiCases.length >= 8, 'Expected >= 8 CFI test cases');

  for (const c of vectors.cfiCases) {
    const parsed = parseEpubCfi(c.cfi);
    assert.equal(parsed.valid, c.expectValid, `${c.id}: validity mismatch`);
    assert.equal(extractSpineIndexFromCfi(c.cfi), c.expectedSpineIndex, `${c.id}: spineIndex mismatch`);
    if (c.expectValid) {
      assert.equal(parsed.spineStep, c.expectedSpineStep, `${c.id}: spineStep mismatch`);
      assert.equal(parsed.idAssertion, c.expectedIdAssertion, `${c.id}: idAssertion mismatch`);
      assert.equal(parsed.charOffset, c.expectedCharOffset, `${c.id}: charOffset mismatch`);
    }
  }

  for (const o of vectors.orderingCases) {
    assert.equal(compareEpubCfi(o.a, o.b), o.expected, `${o.id}: ordering mismatch`);
  }

  const built = buildEpubCfi(4, [4, 2, 14], 22, 'chap05');
  assert.equal(built, 'epubcfi(/6/10[chap05]!/4/2/14/1:22)');

  assert.ok(Array.isArray(vectors.tocResolutionCases) && vectors.tocResolutionCases.length >= 4);
  for (const tc of vectors.tocResolutionCases) {
    const resolved = resolveEpubTocHref(tc.tocFilePath, tc.rawHref);
    assert.equal(resolved.path, tc.expectedPath, `${tc.id}: resolved path mismatch`);
    assert.equal(resolved.fragment, tc.expectedFragment, `${tc.id}: fragment mismatch`);
    assert.equal(
      matchEpubSpineIndex(tc.spineHrefs, resolved.path),
      tc.expectedSpineIndex,
      `${tc.id}: spineIndex mismatch`
    );
  }

  assert.ok(Array.isArray(vectors.resourceUrlCases) && vectors.resourceUrlCases.length >= 3);
  for (const rc of vectors.resourceUrlCases) {
    assert.equal(
      normalizeEpubResourcePath(rc.virtualUrl),
      rc.expectedNormalizedPath,
      `${rc.id}: normalized resource path mismatch`
    );
  }

  assert.ok(bundleCode.includes('goToFragment'), 'Bundle must expose goToFragment');
  assert.ok(bundleCode.includes('onBoundaryReached'), 'Bundle must support onBoundaryReached callback');
});

test('contracts: reader_settings.schema.json validates valid/invalid samples and clamping vectors', () => {
  const vectors = readJson(path.join(vectorsDir, 'reader_settings.vectors.json'));

  for (const sample of vectors.validSamples) {
    const res = registry.validate('reader_settings.schema.json', sample.payload);
    assert.equal(res.valid, true, `${sample.id} should be valid: ${JSON.stringify(res.errors)}`);
  }

  for (const sample of vectors.invalidSamples) {
    const res = registry.validate('reader_settings.schema.json', sample.payload);
    assert.equal(res.valid, false, `${sample.id} should be rejected by reader_settings.schema.json`);
  }

  for (const c of vectors.clampingCases) {
    const res = registry.validate('reader_settings.schema.json', c.expected);
    assert.equal(res.valid, true, `${c.id} expected clamped output must be valid: ${JSON.stringify(res.errors)}`);
  }

  const typoValid = registry.validate('reader_settings.schema.json', {
    ...vectors.validSamples[0].payload,
    typographyMode: 'purified',
  });
  assert.equal(typoValid.valid, true, 'typographyMode=purified must validate');

  const typoLegacyPublisher = registry.validate('reader_settings.schema.json', {
    ...vectors.validSamples[0].payload,
    typographyMode: 'publisher',
  });
  assert.equal(typoLegacyPublisher.valid, false, 'legacy typographyMode=publisher must be rejected by strict schema');

  const typoInvalid = registry.validate('reader_settings.schema.json', {
    ...vectors.validSamples[0].payload,
    typographyMode: 'unknown_style',
  });
  assert.equal(typoInvalid.valid, false, 'invalid typographyMode must be rejected');
});

test('contracts & test-vectors: cache_policy.schema.json and cache_lru.vectors.json pass', () => {
  const vectors = readJson(path.join(vectorsDir, 'cache_lru.vectors.json'));
  const policyRes = registry.validate('cache_policy.schema.json', vectors.defaultPolicy);
  assert.equal(policyRes.valid, true, `defaultPolicy invalid: ${JSON.stringify(policyRes.errors)}`);
  assert.ok(vectors.evictionCases.length >= 6);

  for (const c of vectors.evictionCases) {
    const actual = planCacheLruEvictions(c);
    assert.deepEqual(actual.evictedKeys, c.expectedEvictedKeys, `${c.id}: evictedKeys mismatch`);
    assert.deepEqual(actual.remainingKeys.sort(), [...c.expectedRemainingKeys].sort(), `${c.id}: remainingKeys mismatch`);
  }
});

test('test-vectors: reader_interaction.vectors.json validates gesture physics, abortAnim, overlay isolation, and 5-level global back', () => {
  const vectors = readJson(path.join(vectorsDir, 'reader_interaction.vectors.json'));
  assert.ok(vectors.gesturePhysicsCases.length >= 12);
  assert.ok(vectors.abortAnimCases.length >= 4);
  assert.ok(vectors.overlayTapIsolationCases.length >= 6);
  assert.ok(vectors.globalBackCases.length >= 8);

  for (const c of vectors.gesturePhysicsCases) {
    const actual = evaluatePageTurnGesture(c, vectors.physicsConfig);
    assert.equal(actual.lockedDirection, c.expectedLockedDirection, `${c.id}: lockedDirection mismatch`);
    assert.equal(actual.outcome, c.expectedOutcome, `${c.id}: outcome mismatch`);
    assert.equal(actual.isRubberBand, c.expectedRubberBand, `${c.id}: isRubberBand mismatch`);
    assert.ok(
      Math.abs(actual.clampedDragOffset - c.expectedClampedDragOffset) <= 0.05,
      `${c.id}: clampedDragOffset expected ${c.expectedClampedDragOffset}, got ${actual.clampedDragOffset}`
    );
  }

  for (const a of vectors.abortAnimCases) {
    const actual = evaluateAbortAnimSettlement(a);
    assert.equal(actual.settledPage, a.expectedSettledPage, `${a.id}: settledPage mismatch`);
    assert.equal(actual.committedPendingTurn, a.expectedCommittedPendingTurn, `${a.id}: committedPendingTurn mismatch`);
    assert.equal(actual.resetOffsetToZero, a.expectedResetOffsetToZero, `${a.id}: resetOffsetToZero mismatch`);
  }

  for (const t of vectors.overlayTapIsolationCases) {
    const actual = evaluateTapWithOverlay(t);
    assert.equal(actual, t.expectedTapAction, `${t.id}: tap action mismatch`);
  }

  for (const b of vectors.globalBackCases) {
    const actual = resolveGlobalBackAction(b, vectors.backConfig.exitConfirmWindowMs);
    assert.equal(actual.action, b.expectedAction, `${b.id}: action mismatch`);
    assert.equal(actual.intercepted, b.expectedIntercepted, `${b.id}: intercepted mismatch`);
  }

  assert.ok(Array.isArray(vectors.simulationCurlCases) && vectors.simulationCurlCases.length >= 5);
  for (const s of vectors.simulationCurlCases) {
    const g = computeSimulationCurlGeometry(s);
    for (const [k, v] of Object.entries(g)) {
      if (typeof v === 'number') {
        assert.ok(Number.isFinite(v), `${s.id}: ${k} must be finite, got ${v}`);
      }
    }
    assert.equal(g.isCurlVisible, s.expectedCurlVisible, `${s.id}: isCurlVisible mismatch`);
    assert.equal(g.creaseX, s.expectedCreaseX, `${s.id}: creaseX mismatch`);
    assert.ok(g.backLeftTop <= g.foldTopX && g.backLeftBottom <= g.foldBottomX, `${s.id}: flap inverted`);
  }

  assert.ok(Array.isArray(vectors.scrollDelegateCases) && vectors.scrollDelegateCases.length >= 4);
  for (const sc of vectors.scrollDelegateCases) {
    const res = evaluateScrollStep(sc);
    assert.equal(res.slotShift, sc.expectedSlotShift, `${sc.id}: slotShift mismatch`);
    assert.equal(res.boundary, sc.expectedBoundary, `${sc.id}: boundary mismatch`);
    assert.ok(
      Math.abs(res.settledOffsetY - sc.expectedSettledOffsetY) <= 0.05,
      `${sc.id}: settledOffsetY expected ${sc.expectedSettledOffsetY}, got ${res.settledOffsetY}`
    );
  }

  assert.ok(Array.isArray(vectors.slotCacheCases) && vectors.slotCacheCases.length >= 2);
  for (const cacheCase of vectors.slotCacheCases) {
    const res = simulateThreeSlotCache(cacheCase.initialKeys, cacheCase.operations);
    assert.deepEqual(res.finalKeys, cacheCase.expectedFinalKeys, `${cacheCase.id}: finalKeys mismatch`);
    assert.equal(res.bufferAllocations, cacheCase.expectedBufferAllocations, `${cacheCase.id}: allocations mismatch`);
    assert.equal(res.totalRenders, cacheCase.expectedTotalRenders, `${cacheCase.id}: totalRenders mismatch`);
  }

  assert.ok(Array.isArray(vectors.pageTurnLayerCases) && vectors.pageTurnLayerCases.length >= 6);
  for (const lc of vectors.pageTurnLayerCases) {
    const plan = resolvePageTurnLayerPlan(lc.mode, lc.viewportWidth, lc.dragOffsetPx, lc.lockedDirection);
    assert.equal(plan.bottomSlot, lc.expectedBottomSlot, `${lc.id}: bottomSlot mismatch`);
    assert.equal(plan.topSlot, lc.expectedTopSlot, `${lc.id}: topSlot mismatch`);
    assert.ok(Math.abs(plan.bottomOffsetX - lc.expectedBottomOffsetX) <= 0.05, `${lc.id}: bottomOffsetX mismatch`);
    assert.ok(Math.abs(plan.topOffsetX - lc.expectedTopOffsetX) <= 0.05, `${lc.id}: topOffsetX mismatch`);
    assert.ok(Math.abs(plan.shadowEdgeX - lc.expectedShadowEdgeX) <= 0.05, `${lc.id}: shadowEdgeX mismatch`);
    assert.equal(plan.shadowToRight, lc.expectedShadowToRight, `${lc.id}: shadowToRight mismatch`);
    assert.equal(plan.turningNext, lc.expectedTurningNext, `${lc.id}: turningNext mismatch`);
  }
});

test('foliate-js paginator: CSS Blob/null transform fault tolerance and settleDrag cross-chapter & cancel semantics', async () => {
  // Build minimal DOM shims in Node to exercise real vendored paginator.js without a browser
  const saved = {
    HTMLElement: globalThis.HTMLElement,
    customElements: globalThis.customElements,
    ResizeObserver: globalThis.ResizeObserver,
    matchMedia: globalThis.matchMedia,
    document: globalThis.document,
    getComputedStyle: globalThis.getComputedStyle,
    innerWidth: globalThis.innerWidth,
    innerHeight: globalThis.innerHeight,
    NodeFilter: globalThis.NodeFilter,
    DOMRect: globalThis.DOMRect,
    requestAnimationFrame: globalThis.requestAnimationFrame,
  };

  const makeStyle = () => ({
    _props: new Map(),
    setProperty(k, v) { this._props.set(k, v); },
    getPropertyValue(k) { return this._props.get(k) ?? ''; },
    removeProperty(k) { this._props.delete(k); },
  });

  class MockElement extends EventTarget {
    constructor(tag = 'div') {
      super();
      this.nodeType = 1;
      this.tagName = tag.toUpperCase();
      this.style = makeStyle();
      this.children = [];
      this.attrs = new Map();
      this.scrollLeft = 0;
      this.scrollTop = 0;
      this.classList = { toggle() {} };
    }
    setAttribute(k, v) { this.attrs.set(k, String(v)); }
    getAttribute(k) { return this.attrs.has(k) ? this.attrs.get(k) : null; }
    hasAttribute(k) { return this.attrs.has(k); }
    removeAttribute(k) { this.attrs.delete(k); }
    append(...nodes) { this.children.push(...nodes); }
    prepend(...nodes) { this.children.unshift(...nodes); }
    removeChild(node) { this.children = this.children.filter((c) => c !== node); }
    replaceChildren(...nodes) { this.children = [...nodes]; }
    getBoundingClientRect() {
      const w = parseFloat(this.style.width) || 400;
      const h = parseFloat(this.style.height) || 800;
      return { left: 0, top: 0, width: w, height: h, right: w, bottom: h };
    }
  }

  const makeMockDoc = (contentPages) => {
    const body = new MockElement('body');
    body.querySelectorAll = () => [];
    const head = new MockElement('head');
    const documentElement = new MockElement('html');
    documentElement.getBoundingClientRect = () => ({ left: 0, top: 0, width: 400, height: 800, right: 400, bottom: 800 });
    const doc = Object.assign(new EventTarget(), {
      head,
      body,
      documentElement,
      hasFocus: () => false,
      fonts: { ready: Promise.resolve() },
      defaultView: {
        getComputedStyle: () => ({ writingMode: 'horizontal-tb', direction: 'ltr', backgroundColor: '#F6F1E3', backgroundImage: 'none', background: '#F6F1E3' }),
        getSelection: () => ({ rangeCount: 0, removeAllRanges() {}, addRange() {} }),
        focus() {},
      },
      createElement: (tag) => new MockElement(tag),
      createRange: () => ({
        selectNodeContents() {},
        setStart() {},
        setEnd() {},
        collapse() {},
        cloneRange() { return this; },
        getBoundingClientRect: () => ({ left: 0, top: 0, width: contentPages * 400, height: 800, right: contentPages * 400, bottom: 800 }),
      }),
      createTreeWalker: () => ({ nextNode: () => null }),
      getSelection: () => ({ rangeCount: 0 }),
    });
    return doc;
  };

  let nextChapterPages = 3;
  try {
    globalThis.HTMLElement = MockElement;
    globalThis.customElements = { define() {} };
    globalThis.ResizeObserver = class { observe() {} unobserve() {} };
    globalThis.matchMedia = () => ({ addEventListener() {}, removeEventListener() {} });
    globalThis.innerWidth = 400;
    globalThis.innerHeight = 800;
    globalThis.NodeFilter = { SHOW_ELEMENT: 1, SHOW_TEXT: 4, SHOW_CDATA_SECTION: 8, FILTER_ACCEPT: 1, FILTER_REJECT: 2, FILTER_SKIP: 3 };
    globalThis.DOMRect = class { constructor(x, y, w, h) { this.left = x; this.top = y; this.width = w; this.height = h; this.right = x + w; this.bottom = y + h; } };
    globalThis.requestAnimationFrame = (fn) => { fn(Date.now()); return 1; };
    globalThis.getComputedStyle = () => ({
      getPropertyValue(prop) {
        if (prop === '--_max-inline-size') return '900';
        if (prop === '--_max-column-count-spread') return '1';
        if (prop === '--_margin') return '24';
        if (prop === '--_gap') return '7';
        return '';
      },
    });
    globalThis.document = {
      hidden: true,
      createElement(tag) {
        const el = new MockElement(tag);
        if (tag === 'iframe') {
          Object.defineProperty(el, 'src', {
            set() {
              el.contentDocument = makeMockDoc(nextChapterPages);
              queueMicrotask(() => el.dispatchEvent(new Event('load')));
            },
            get() { return ''; },
          });
        }
        return el;
      },
      createRange() {
        return {
          startContainer: { ownerDocument: { defaultView: { getSelection: () => null } } },
          selectNode() {},
          selectNodeContents() {},
          setStart() {},
          setEnd() {},
          collapse() {},
          cloneRange() { return this; },
          getBoundingClientRect: () => ({ left: 0, top: 0, width: nextChapterPages * 400, height: 800, right: nextChapterPages * 400, bottom: 800 }),
        };
      },
    };
    MockElement.prototype.attachShadow = function () {
      const elements = {
        top: new MockElement('div'),
        background: new MockElement('div'),
        container: new MockElement('div'),
        header: new MockElement('div'),
        footer: new MockElement('div'),
      };
      return {
        set innerHTML(_v) {},
        getElementById: (id) => elements[id],
      };
    };

    const { Paginator } = await import('../epub-runtime/vendor/foliate-js/paginator.js');
    const paginator = new Paginator();

    // 1. Uninitialized touch guard: scrollBy / snap before view is loaded must NOT throw
    assert.doesNotThrow(() => paginator.scrollBy(100, 0));
    assert.doesNotThrow(() => paginator.snap(0.5, 0));

    // 2. CSS transform fault tolerance for Blob, string, and null payloads
    const transformTarget = new EventTarget();
    const loadedSections = [];
    const sections = [0, 1, 2].map((idx) => ({
      id: `sec-${idx}`,
      linear: 'yes',
      load: async () => {
        loadedSections.push(idx);
        return `blob:mock-section-${idx}`;
      },
      unload() {},
    }));
    paginator.open({ dir: 'ltr', sections, transformTarget });

    const blobCss = new Blob(['body { width: 50vw; height: 25vh; page-break-inside: avoid; }'], { type: 'text/css' });
    const evBlob = new CustomEvent('data', { detail: { type: 'text/css', data: Promise.resolve(blobCss) } });
    transformTarget.dispatchEvent(evBlob);
    const transformedBlobCss = await evBlob.detail.data;
    assert.equal(typeof transformedBlobCss, 'string', 'Blob CSS must resolve to string');
    assert.ok(transformedBlobCss.includes('200px'), '50vw should transform to 200px');
    assert.ok(transformedBlobCss.includes('200px') && transformedBlobCss.includes('-webkit-column-break-inside:'));

    const evNull = new CustomEvent('data', { detail: { type: 'text/css', data: Promise.resolve(null) } });
    transformTarget.dispatchEvent(evNull);
    assert.equal(await evNull.detail.data, null, 'Null CSS data must pass through safely without TypeError');

    // 3. Load chapter 1 (3 content pages -> total 5 with sentinels: pages 0,1,2,3,4) and test settleDrag
    nextChapterPages = 3;
    await paginator.goTo({ index: 1, anchor: 0 });
    assert.equal(paginator.page, 1, 'Chapter 1 should open on page 1');
    assert.equal(paginator.pages, 5, '3 content pages + 2 sentinels = 5');

    // 3a. Drag >60% then commit (+1) -> must advance exactly 1 page (to page 2, NOT page 3!)
    paginator.scrollBy(260, 0);
    assert.equal(paginator.page, 2, 'Mid-drag scroll >50% temporarily shifts paginator.page to 2');
    await paginator.settleDrag(1, 1);
    assert.equal(paginator.page, 2, 'settleDrag(startPage=1, +1) must land on page 2, never skip to page 3');

    // 3b. Drag >60% then cancel (delta=0, pull-back reversal) -> must spring back to startPage (2)!
    paginator.scrollBy(260, 0);
    await paginator.settleDrag(2, 0);
    assert.equal(paginator.page, 2, 'settleDrag(startPage=2, 0) must snap back to page 2 even after >50% drag');

    // 3c. Cross-chapter forward: from last content page (3), settleDrag(3, +1) enters chapter 2 page 1
    await paginator.settleDrag(2, 1);
    assert.equal(paginator.page, 3);
    nextChapterPages = 2;
    await paginator.settleDrag(3, 1);
    assert.equal(loadedSections.at(-1), 2, 'Dragging past last page of ch1 must load ch2');
    assert.equal(paginator.page, 1, 'Entering ch2 forward must land on page 1');

    // 3d. Cross-chapter backward: from ch2 page 1, settleDrag(1, -1) returns to ch1 last content page (3)
    nextChapterPages = 3;
    await paginator.settleDrag(1, -1);
    assert.equal(loadedSections.at(-1), 1, 'Dragging before page 1 of ch2 must load ch1');
    assert.equal(paginator.page, 3, 'Returning to ch1 backward must land on its last content page');

    // 3e. Book start boundary bounce: at ch0 page 1, settleDrag(1, -1) stays on ch0 page 1
    nextChapterPages = 2;
    await paginator.goTo({ index: 0, anchor: 0 });
    assert.equal(paginator.page, 1);
    await paginator.settleDrag(1, -1);
    assert.equal(loadedSections.at(-1), 0, 'Must stay on chapter 0 at start of book');
    assert.equal(paginator.page, 1, 'Book-start drag must bounce back to page 1');

    // 4. Empty or negative-left fragment anchor (<a id="..."/>) must NEVER strand paginator on blank sentinel page 0
    nextChapterPages = 5;
    const emptyAnchorEl = {
      nodeType: 1,
      getClientRects: () => [],
      nextElementSibling: null,
      parentElement: null,
    };
    await paginator.goTo({ index: 2, anchor: () => emptyAnchorEl });
    assert.equal(paginator.page, 1, 'Empty fragment anchor must fall back to content page 1, never sentinel page 0');

    const negativeRectAnchor = {
      nodeType: 1,
      getClientRects: () => [{ left: -8, top: 0, width: 100, height: 24, right: 92, bottom: 24 }],
    };
    await paginator.scrollToAnchor(negativeRectAnchor);
    assert.equal(paginator.page, 1, 'Negative-left anchor rect must clamp to content page 1, never sentinel page 0');

    const siblingRectAnchor = {
      nodeType: 1,
      getClientRects: () => [],
      nextElementSibling: {
        getClientRects: () => [{ left: 820, top: 0, width: 200, height: 28, right: 1020, bottom: 28 }],
      },
    };
    await paginator.scrollToAnchor(siblingRectAnchor);
    assert.equal(paginator.page, 3, 'Empty anchor before visible sibling at x=820 must scroll to content page 3');

    // 5. Orphaned touchend/touchmove without prior touchstart (e.g. dismissing ArkWeb text selection) must not throw
    const paginatorSrc = fs.readFileSync(
      path.join(sharedRoot, 'epub-runtime/vendor/foliate-js/paginator.js'),
      'utf8',
    );
    assert.match(paginatorSrc, /if\s*\(!state\s*\|\|\s*state\.pinched\)\s*return/);
    assert.match(paginatorSrc, /globalThis\.visualViewport\.scale\s*===\s*1\s*&&\s*this\.#touchState/);
  } finally {
    for (const [k, v] of Object.entries(saved)) {
      if (v === undefined) delete globalThis[k];
      else globalThis[k] = v;
    }
  }
});

test('epub-runtime: reader.html locks pinch zoom and Paginator enforces exact 1/2-col widths, safe-area resting [M, W-M], and edge-to-edge drag', async () => {
  const readerHtml = fs.readFileSync(path.join(sharedRoot, 'epub-runtime/src/reader.html'), 'utf8');
  assert.match(readerHtml, /initial-scale=1\.0/);
  assert.match(readerHtml, /minimum-scale=1\.0/);
  assert.match(readerHtml, /maximum-scale=1\.0/);
  assert.match(readerHtml, /user-scalable=no/);

  const hostSrc = fs.readFileSync(path.join(sharedRoot, 'epub-runtime/src/omni-foliate-host.js'), 'utf8');
  assert.match(hostSrc, /safe-inset-left/);
  assert.match(hostSrc, /safe-inset-right/);

  const paginatorSrc = fs.readFileSync(path.join(sharedRoot, 'epub-runtime/vendor/foliate-js/paginator.js'), 'utf8');
  assert.doesNotMatch(paginatorSrc, /minmax\(var\(--_half-gap\)/, '#top must NOT have horizontal outer clipping tracks');

  const saved = {
    HTMLElement: globalThis.HTMLElement,
    customElements: globalThis.customElements,
    ResizeObserver: globalThis.ResizeObserver,
    matchMedia: globalThis.matchMedia,
    document: globalThis.document,
    getComputedStyle: globalThis.getComputedStyle,
    innerWidth: globalThis.innerWidth,
    innerHeight: globalThis.innerHeight,
    NodeFilter: globalThis.NodeFilter,
    DOMRect: globalThis.DOMRect,
    requestAnimationFrame: globalThis.requestAnimationFrame,
    visualViewport: globalThis.visualViewport,
  };

  let viewportW = 411;
  let viewportH = 900;
  let baseMarginActive = 24;
  let activeSafeLeft = 0;
  let activeSafeRight = 0;
  let activeCols = 1;
  let fontScaleFactor = 1;
  let mockDocRef = null;
  let containerRef = null;

  const computeExpectedGeom = () => {
    const divisor = activeCols >= 2 ? 2 : 1;
    const M = Math.min(
      Math.max(8, Math.floor((viewportW / divisor - 120) / 2)),
      Math.max(baseMarginActive, activeSafeLeft, activeSafeRight),
    );
    const gap = 2 * M;
    const columnWidth = Math.max(120, Math.floor((viewportW - divisor * gap) / divisor));
    const pageStride = divisor * (columnWidth + gap);
    return { divisor, M, gap, columnWidth, pageStride };
  };

  const makeStyle = () => ({
    _props: new Map(),
    setProperty(k, v) { this._props.set(k, String(v)); },
    getPropertyValue(k) { return this._props.get(k) ?? ''; },
    removeProperty(k) { this._props.delete(k); },
  });

  class MockElement extends EventTarget {
    constructor(tag = 'div') {
      super();
      this.nodeType = 1;
      this.tagName = tag.toUpperCase();
      this.style = makeStyle();
      this.children = [];
      this.attrs = new Map();
      this.scrollLeft = 0;
      this.scrollTop = 0;
      this.classList = { toggle() {} };
    }
    setAttribute(k, v) { this.attrs.set(k, String(v)); }
    getAttribute(k) { return this.attrs.has(k) ? this.attrs.get(k) : null; }
    hasAttribute(k) { return this.attrs.has(k); }
    removeAttribute(k) { this.attrs.delete(k); }
    append(...nodes) { this.children.push(...nodes); }
    prepend(...nodes) { this.children.unshift(...nodes); }
    removeChild(node) { this.children = this.children.filter((c) => c !== node); }
    replaceChildren(...nodes) { this.children = [...nodes]; }
    querySelector(sel) {
      if (sel === 'iframe') return this.children.find((c) => c.tagName === 'IFRAME') ?? null;
      return null;
    }
    getBoundingClientRect() {
      const { pageStride } = computeExpectedGeom();
      if (this.tagName === 'IFRAME') {
        const w = parseFloat(this.style.width) || pageStride;
        const left = pageStride - (containerRef?.scrollLeft ?? 0);
        return { left, top: 0, width: w, height: viewportH, right: left + w, bottom: viewportH };
      }
      const w = parseFloat(this.style.width) || viewportW;
      const h = parseFloat(this.style.height) || viewportH;
      return { left: 0, top: 0, width: w, height: h, right: w, bottom: h };
    }
  }

  const makeMockDoc = (contentPages) => {
    const body = new MockElement('body');
    body.querySelectorAll = () => [];
    const head = new MockElement('head');
    const documentElement = new MockElement('html');
    documentElement.getBoundingClientRect = () => {
      const { pageStride } = computeExpectedGeom();
      return { left: 0, top: 0, width: pageStride, height: viewportH, right: pageStride, bottom: viewportH };
    };
    const textNodes = Array.from({ length: contentPages }, (_, idx) => ({
      nodeType: 3,
      nodeValue: `Page ${idx + 1} content`,
      _pageIndex: idx,
    }));
    const doc = Object.assign(new EventTarget(), {
      head,
      body,
      documentElement,
      hasFocus: () => false,
      fonts: { ready: Promise.resolve() },
      defaultView: {
        getComputedStyle: () => {
          const { M, gap, pageStride } = computeExpectedGeom();
          return {
            writingMode: 'horizontal-tb',
            direction: 'ltr',
            backgroundColor: '#F6F1E3',
            backgroundImage: 'none',
            background: '#F6F1E3',
            width: `${pageStride}px`,
            marginLeft: '0px',
            marginRight: '0px',
            paddingLeft: `${M}px`,
            paddingRight: `${M}px`,
            boxSizing: 'border-box',
            columnWidth: 'auto',
            columnGap: `${gap}px`,
            columnCount: 'auto',
          };
        },
        getSelection: () => ({ rangeCount: 0, removeAllRanges() {}, addRange() {} }),
        focus() {},
      },
      createElement: (tag) => new MockElement(tag),
      createRange: () => {
        let selectedPage = 0;
        return {
          selectNodeContents(node) { selectedPage = node?._pageIndex ?? 0; },
          setStart() {},
          setEnd() {},
          collapse() {},
          cloneRange() { return this; },
          getClientRects: () => {
            const { M, pageStride } = computeExpectedGeom();
            const pLeft = selectedPage * pageStride + M;
            const pRight = (selectedPage + 1) * pageStride - M;
            return [{
              left: pLeft,
              top: 24,
              width: pRight - pLeft,
              height: 40,
              right: pRight,
              bottom: 64,
            }];
          },
          getBoundingClientRect: () => {
            const { pageStride } = computeExpectedGeom();
            return {
              left: 0,
              top: 0,
              width: contentPages * fontScaleFactor * pageStride,
              height: viewportH,
              right: contentPages * fontScaleFactor * pageStride,
              bottom: viewportH,
            };
          },
        };
      },
      createTreeWalker: () => {
        let idx = 0;
        return { nextNode: () => (idx < textNodes.length ? textNodes[idx++] : null) };
      },
      getSelection: () => ({ rangeCount: 0 }),
    });
    mockDocRef = doc;
    return doc;
  };

  let topElRef = null;
  try {
    globalThis.HTMLElement = MockElement;
    globalThis.customElements = { define() {} };
    globalThis.ResizeObserver = class { observe() {} unobserve() {} };
    globalThis.matchMedia = () => ({ addEventListener() {}, removeEventListener() {} });
    globalThis.innerWidth = viewportW;
    globalThis.innerHeight = viewportH;
    globalThis.visualViewport = { scale: 1 };
    globalThis.NodeFilter = { SHOW_ELEMENT: 1, SHOW_TEXT: 4, SHOW_CDATA_SECTION: 8, FILTER_ACCEPT: 1, FILTER_REJECT: 2, FILTER_SKIP: 3 };
    globalThis.DOMRect = class { constructor(x, y, w, h) { this.left = x; this.top = y; this.width = w; this.height = h; this.right = x + w; this.bottom = y + h; } };
    globalThis.requestAnimationFrame = (fn) => { fn(Date.now()); return 1; };
    globalThis.getComputedStyle = () => ({
      getPropertyValue(prop) {
        const inlineVal = topElRef?.style?.getPropertyValue(prop);
        if (inlineVal) return inlineVal;
        if (prop === '--_max-inline-size') return '960';
        if (prop === '--_max-column-count-spread') return topElRef?.style?.getPropertyValue('--_max-column-count') || '1';
        if (prop === '--_margin') return String(baseMarginActive);
        return '';
      },
    });
    globalThis.document = {
      hidden: true,
      createElement(tag) {
        const el = new MockElement(tag);
        if (tag === 'iframe') {
          Object.defineProperty(el, 'src', {
            set() {
              el.contentDocument = makeMockDoc(14);
              queueMicrotask(() => el.dispatchEvent(new Event('load')));
            },
            get() { return ''; },
          });
        }
        return el;
      },
      createRange() {
        return {
          startContainer: { ownerDocument: { defaultView: { getSelection: () => null } } },
          selectNode() {},
          selectNodeContents() {},
          setStart() {},
          setEnd() {},
          collapse() {},
          cloneRange() { return this; },
          getBoundingClientRect: () => {
            const { pageStride } = computeExpectedGeom();
            return {
              left: 0,
              top: 0,
              width: 14 * fontScaleFactor * pageStride,
              height: viewportH,
              right: 14 * fontScaleFactor * pageStride,
              bottom: viewportH,
            };
          },
        };
      },
    };
    MockElement.prototype.attachShadow = function () {
      const elements = {
        top: new MockElement('div'),
        background: new MockElement('div'),
        container: new MockElement('div'),
        header: new MockElement('div'),
        footer: new MockElement('div'),
      };
      topElRef = elements.top;
      containerRef = elements.container;
      return {
        set innerHTML(_v) {},
        getElementById: (id) => elements[id],
      };
    };

    const { Paginator } = await import(`../epub-runtime/vendor/foliate-js/paginator.js?t=${Date.now()}`);
    const runScenario = async (w, h, cols, safeLeft = 0, safeRight = 0, marginPx = 24) => {
      viewportW = w;
      viewportH = h;
      activeCols = cols;
      baseMarginActive = marginPx;
      activeSafeLeft = safeLeft;
      activeSafeRight = safeRight;
      fontScaleFactor = 1;
      globalThis.innerWidth = w;
      globalThis.innerHeight = h;

      const paginator = new Paginator();
      paginator.setAttribute('flow', 'paginated');
      paginator.setAttribute('max-column-count', String(cols));
      paginator.setAttribute('margin', `${baseMarginActive}px`);
      paginator.setAttribute('safe-inset-left', String(safeLeft));
      paginator.setAttribute('safe-inset-right', String(safeRight));
      paginator.setAttribute('max-inline-size', cols === 2 ? '680px' : '960px');

      const sections = [0, 1].map((idx) => ({
        id: `sec-${idx}`,
        linear: 'yes',
        load: async () => `blob:sec-${idx}`,
        unload() {},
      }));
      paginator.open({ dir: 'ltr', sections, transformTarget: new EventTarget() });
      await paginator.goTo({ index: 0, anchor: 0 });

      const expected = computeExpectedGeom();
      const m1 = paginator.getLayoutMetrics();
      assert.equal(m1.containerLeft, 0, 'containerLeft must coincide with physical left edge 0');
      assert.equal(m1.containerWidth, w, 'containerWidth must span 100% physical width W');
      assert.equal(m1.divisor, cols, `${w}x${h} cols=${cols}: divisor must equal ${cols}`);
      assert.equal(m1.safeMargin, expected.M, `${w}x${h}: safeMargin mismatch`);
      assert.equal(m1.columnWidth, expected.columnWidth, `${w}x${h}: columnWidth mismatch`);
      assert.equal(m1.pageStride, expected.pageStride, `${w}x${h}: pageStride mismatch`);
      assert.ok(Math.abs(m1.actualPageStride - m1.size) <= 0.5, `${w}x${h}: actualPageStride must equal renderer.size`);
      assert.equal(mockDocRef.documentElement.style.getPropertyValue('column-count'), '', `${w}x${h}: columnize must NOT force column-count`);
      assert.equal(mockDocRef.body.style.getPropertyValue('padding'), '0', 'body horizontal padding must be reset to 0');
      assert.ok(m1.minTextLeftViewport >= expected.M - 1, `${w}x${h} p1: resting left must be >= M`);
      assert.ok(m1.maxTextRightViewport <= w - expected.M + 1, `${w}x${h} p1: resting right must be <= W - M`);
      assert.ok(m1.maxOverflowLeft <= 1 && m1.maxOverflowRight <= 1, `p1 overflow L=${m1.maxOverflowLeft} R=${m1.maxOverflowRight}`);

      // Step through pages 2..12 and verify zero stride drift and resting [M, W - M] bounds
      let prevMetric = m1;
      for (let p = 2; p <= 12; p++) {
        await paginator.next();
        const mp = paginator.getLayoutMetrics();
        if (prevMetric.minTextLeftIframe != null && mp.minTextLeftIframe != null) {
          const stride = mp.minTextLeftIframe - prevMetric.minTextLeftIframe;
          assert.ok(Math.abs(stride - mp.size) <= 0.5, `${w}x${h} cols=${cols} p${p}: stride=${stride} vs size=${mp.size}`);
        }
        assert.ok(Math.abs(mp.scrollLeft - mp.page * mp.size) <= 0.5, `${w}x${h} p${p}: scrollLeft must align to page`);
        if ([3, 5, 8, 12].includes(p)) {
          assert.ok(mp.minTextLeftViewport >= expected.M - 1, `${w}x${h} p${p}: left=${mp.minTextLeftViewport} < M=${expected.M}`);
          assert.ok(mp.maxTextRightViewport <= w - expected.M + 1, `${w}x${h} p${p}: right=${mp.maxTextRightViewport} > W-M=${w - expected.M}`);
          assert.ok(mp.maxOverflowLeft <= 1 && mp.maxOverflowRight <= 1, `${w}x${h} cols=${cols} p${p} overflow L=${mp.maxOverflowLeft} R=${mp.maxOverflowRight}`);
        }
        prevMetric = mp;
      }

      // Edge-to-edge swipe test: dragging left by (M - 4)px moves resting text into x < M smoothly without an inner clipping wall!
      const dragDelta = Math.max(8, expected.M - 4);
      paginator.scrollBy(dragDelta, 0);
      const mDrag = paginator.getLayoutMetrics();
      assert.ok(
        mDrag.minTextLeftViewport < expected.M && mDrag.minTextLeftViewport >= 0,
        `${w}x${h} mid-drag: text must slide past resting M=${expected.M} toward 0px, got ${mDrag.minTextLeftViewport}`,
      );

      // Snap back to integer page eliminates mid-drag offset
      await paginator.snapToNearestPage();
      const mSnap = paginator.getLayoutMetrics();
      assert.ok(Math.abs(mSnap.scrollLeft - mSnap.page * mSnap.size) <= 0.5, 'snapToNearestPage must eliminate offset');
      assert.ok(mSnap.minTextLeftViewport >= expected.M - 1, 'snapToNearestPage must restore resting left >= M');

      // Large-font reflow preserves integer page alignment
      fontScaleFactor = 1.5;
      await paginator.render();
      const mReflow = paginator.getLayoutMetrics();
      assert.ok(Math.abs(mReflow.scrollLeft - mReflow.page * mReflow.size) <= 0.5, 'reflow scrollLeft must stay integer-aligned');

      // Double-buffered cross-chapter switch: jumping directly to section 1 last page (anchor = () => 1)
      await paginator.goTo({ index: 1, anchor: () => 1 });
      const mSec1End = paginator.getLayoutMetrics();
      assert.equal(containerRef.children.length, 1, 'atomic swap must leave exactly 1 active View in #container');
      assert.equal(mSec1End.page, mSec1End.pages - 2, 'backward/last-page anchor must land directly on last content page');
      assert.ok(Math.abs(mSec1End.scrollLeft - mSec1End.page * mSec1End.size) <= 0.5, 'cross-chapter target page must be aligned');
      paginator.destroy();
    };

    await runScenario(412, 915, 1, 0, 0, 24);
    await runScenario(412, 915, 1, 0, 0, 12);
    await runScenario(412, 915, 1, 0, 0, 36);
    await runScenario(700, 700, 2, 0, 0, 24);
    await runScenario(915, 412, 2, 44, 0, 24);
    await runScenario(1108, 660, 2, 0, 0, 36);
  } finally {
    for (const [k, v] of Object.entries(saved)) {
      if (v === undefined) delete globalThis[k];
      else globalThis[k] = v;
    }
  }
});

test('epub-runtime: publishing CSS overrides, 4 WeRead palettes, marginal-height decoupling, and zero hot-path scans', () => {
  const hostPath = path.join(sharedRoot, 'epub-runtime', 'src', 'omni-foliate-host.js');
  const paginatorPath = path.join(sharedRoot, 'epub-runtime', 'vendor', 'foliate-js', 'paginator.js');
  const hostSrc = fs.readFileSync(hostPath, 'utf8');
  const paginatorSrc = fs.readFileSync(paginatorPath, 'utf8');

  // Assert exact 4 WeRead paper palettes + quote/override CSS rules
  assert.ok(hostSrc.includes("bg: '#F5EFE4'") && hostSrc.includes("fg: '#2C261E'"));
  assert.ok(hostSrc.includes("green: {") && hostSrc.includes("bg: '#CBE6CE'") && hostSrc.includes("fg: '#1E2E22'"));
  assert.ok(hostSrc.includes("bg: '#191A1C'") && hostSrc.includes("fg: '#A6AAB0'"));
  assert.ok(hostSrc.includes('background-color: transparent !important;'));
  assert.ok(hostSrc.includes('blockquote, pre, aside'));
  assert.ok(hostSrc.includes('brightness(0.84) contrast(0.96)'));
  assert.ok(hostSrc.includes('text-justify: inter-ideograph;'));
  assert.ok(hostSrc.includes('text-indent: 2em !important;'));
  assert.ok(hostSrc.includes('margin-right: 0 !important;'));
  assert.ok(hostSrc.includes('max-height: calc(100% - 2em) !important;'));
  assert.ok(hostSrc.includes('prev.paragraphSpacingEm') && hostSrc.includes('prev.firstLineIndent') && hostSrc.includes('prev.fontFamily'));
  // Ensure Stage 1 invariant: zero hot-path [OMNI_GEOM] scanning
  assert.ok(!hostSrc.includes('[OMNI_GEOM]'));

  // Ensure bilingual chapter-header anti-overlap & anti-negative-margin rules
  assert.ok(hostSrc.includes('position: static !important;'));
  assert.ok(hostSrc.includes('float: none !important;'));
  assert.ok(hostSrc.includes('margin-top: 0.85em !important;'));
  assert.ok(hostSrc.includes('margin-left: 0 !important;'));
  assert.ok(hostSrc.includes('box-sizing: border-box !important;'));

  // Ensure paginator decouples fixed marginal header/footer height from horizontal margin
  assert.ok(paginatorSrc.includes('--_marginal-height: 28px;'));
  assert.ok(paginatorSrc.includes('height: var(--_marginal-height);'));

  // Stage 1: purified vs publisher typography split, 0 rAF drag latency, no will-change tile thrash
  const readerHtmlSrc = fs.readFileSync(path.join(sharedRoot, 'epub-runtime', 'src', 'reader.html'), 'utf8');
  assert.ok(!readerHtmlSrc.includes('will-change: transform'), 'reader.html must not force will-change: transform');
  assert.ok(!paginatorSrc.includes("willChange = 'transform'"), 'paginator.js must not set willChange=transform on wide iframe');
  assert.ok(!hostSrc.includes('pendingDragDx'), 'touchmove drag must not defer to next-frame rAF');
  assert.ok(hostSrc.includes("cfg.typographyMode === 'publisher'"));
  assert.ok(hostSrc.includes('renderer.setPageTurnMode'));
  assert.ok(hostSrc.includes('preloaded=${preloaded}'));
  assert.ok(!paginatorSrc.includes('#turn-fx') && !paginatorSrc.includes('#turn-edge') && !paginatorSrc.includes('renderTurnFx'));
  assert.ok(!hostSrc.includes("rawMode === 'cover' || rawMode === 'simulation'"), 'publisher mode must not force cover/simulation downgrade to slide');
  assert.ok(hostSrc.includes('nativeTurnOverlay'), 'host must support nativeTurnOverlay for publisher snapshot page turn');
});

test('epub-runtime: Paginator offscreen preload pool (MAX=2, LRU, invalidation, 5 page-turn modes)', async () => {
  const saved = {
    HTMLElement: globalThis.HTMLElement,
    customElements: globalThis.customElements,
    ResizeObserver: globalThis.ResizeObserver,
    matchMedia: globalThis.matchMedia,
    innerWidth: globalThis.innerWidth,
    innerHeight: globalThis.innerHeight,
    visualViewport: globalThis.visualViewport,
    NodeFilter: globalThis.NodeFilter,
    DOMRect: globalThis.DOMRect,
    requestAnimationFrame: globalThis.requestAnimationFrame,
    getComputedStyle: globalThis.getComputedStyle,
    document: globalThis.document,
  };

  let containerRef = null;
  let topElRef = null;
  const vw = 412;
  const vh = 915;

  const makeStyle = () => ({
    _props: new Map(),
    setProperty(k, v) { this._props.set(k, String(v)); },
    getPropertyValue(k) { return this._props.get(k) ?? ''; },
    removeProperty(k) { this._props.delete(k); },
  });

  class MockElement extends EventTarget {
    constructor(tag = 'div') {
      super();
      this.nodeType = 1;
      this.tagName = tag.toUpperCase();
      this.style = makeStyle();
      this.children = [];
      this.attrs = new Map();
      this.scrollLeft = 0;
      this.scrollTop = 0;
      this.width = 0;
      this.height = 0;
      this.parentNode = null;
      this.classList = { toggle() {} };
    }
    setAttribute(k, v) { this.attrs.set(k, String(v)); }
    getAttribute(k) { return this.attrs.has(k) ? this.attrs.get(k) : null; }
    hasAttribute(k) { return this.attrs.has(k); }
    removeAttribute(k) { this.attrs.delete(k); }
    append(...nodes) {
      for (const n of nodes) {
        if (n) n.parentNode = this;
        this.children.push(n);
      }
    }
    prepend(...nodes) {
      for (const n of nodes) {
        if (n) n.parentNode = this;
      }
      this.children.unshift(...nodes);
    }
    removeChild(node) {
      this.children = this.children.filter((c) => c !== node);
      if (node) node.parentNode = null;
    }
    remove() {
      if (this.parentNode) this.parentNode.removeChild(this);
    }
    replaceChildren(...nodes) {
      this.children = [];
      this.append(...nodes);
    }
    querySelector(sel) {
      if (sel === 'iframe') return this.children.find((c) => c.tagName === 'IFRAME') ?? null;
      return null;
    }
    getContext(kind) {
      return kind === '2d' ? new MockCanvasContext() : null;
    }
    getBoundingClientRect() {
      return { left: 0, top: 0, width: vw, height: vh, right: vw, bottom: vh };
    }
  }

  const makeMockDoc = (contentPages = 6) => {
    const body = new MockElement('body');
    body.querySelectorAll = () => [];
    const head = new MockElement('head');
    const documentElement = new MockElement('html');
    documentElement.getBoundingClientRect = () => ({ left: 0, top: 0, width: vw, height: vh, right: vw, bottom: vh });
    const textNodes = Array.from({ length: contentPages }, (_, idx) => ({
      nodeType: 3,
      nodeValue: `Page ${idx + 1}`,
      _pageIndex: idx,
    }));
    return Object.assign(new EventTarget(), {
      head,
      body,
      documentElement,
      hasFocus: () => false,
      fonts: { ready: Promise.resolve() },
      defaultView: {
        document: {
          documentElement: { style: makeStyle() },
          scrollingElement: { scrollLeft: 0, scrollTop: 0 },
          createElement: (tag) => new MockElement(tag),
          getSelection: () => ({ rangeCount: 0, removeAllRanges() {}, addRange() {} }),
          focus() {},
        },
        getComputedStyle: () => ({
          writingMode: 'horizontal-tb',
          direction: 'ltr',
          backgroundColor: '#F5EFE4',
          backgroundImage: 'none',
          background: '#F5EFE4',
          columnWidth: `${vw}px`,
          width: `${vw}px`,
          height: `${vh}px`,
        }),
        getSelection: () => ({ rangeCount: 0, removeAllRanges() {}, addRange() {} }),
        focus() {},
      },
      createElement: (tag) => new MockElement(tag),
      createRange: () => ({
        selectNodeContents() {},
        setStart() {},
        setEnd() {},
        collapse() {},
        cloneRange() { return this; },
        getClientRects: () => [{ left: 24, top: 24, width: vw - 48, height: 40, right: vw - 24, bottom: 64 }],
        getBoundingClientRect: () => ({ left: 0, top: 0, width: contentPages * vw, height: vh, right: contentPages * vw, bottom: vh }),
      }),
      createTreeWalker: () => {
        let idx = 0;
        return { nextNode: () => (idx < textNodes.length ? textNodes[idx++] : null) };
      },
      getSelection: () => ({ rangeCount: 0 }),
    });
  };

  try {
    globalThis.HTMLElement = MockElement;
    globalThis.customElements = { define() {} };
    globalThis.ResizeObserver = class { observe() {} unobserve() {} };
    globalThis.matchMedia = () => ({ addEventListener() {}, removeEventListener() {} });
    globalThis.innerWidth = vw;
    globalThis.innerHeight = vh;
    globalThis.visualViewport = { scale: 1 };
    globalThis.NodeFilter = { SHOW_ELEMENT: 1, SHOW_TEXT: 4, SHOW_CDATA_SECTION: 8, FILTER_ACCEPT: 1, FILTER_REJECT: 2, FILTER_SKIP: 3 };
    globalThis.DOMRect = class { constructor(x, y, w, h) { this.left = x; this.top = y; this.width = w; this.height = h; this.right = x + w; this.bottom = y + h; } };
    globalThis.requestAnimationFrame = (fn) => { fn(Date.now()); return 1; };
    globalThis.getComputedStyle = () => ({
      getPropertyValue(prop) {
        const inlineVal = topElRef?.style?.getPropertyValue(prop);
        if (inlineVal) return inlineVal;
        if (prop === '--_max-inline-size') return '960';
        if (prop === '--_max-column-count-spread') return '1';
        if (prop === '--_margin') return '24';
        return '';
      },
    });
    globalThis.document = {
      hidden: true,
      createElement(tag) {
        const el = new MockElement(tag);
        if (tag === 'iframe') {
          Object.defineProperty(el, 'src', {
            set() {
              el.contentDocument = makeMockDoc(6);
              queueMicrotask(() => el.dispatchEvent(new Event('load')));
            },
            get() { return ''; },
          });
        }
        return el;
      },
      createRange() {
        return {
          startContainer: { ownerDocument: { defaultView: { getSelection: () => null } } },
          selectNode() {},
          selectNodeContents() {},
          setStart() {},
          setEnd() {},
          collapse() {},
          cloneRange() { return this; },
          getBoundingClientRect: () => ({ left: 0, top: 0, width: 6 * vw, height: vh, right: 6 * vw, bottom: vh }),
        };
      },
    };
    MockElement.prototype.attachShadow = function () {
      const elements = {
        top: new MockElement('div'),
        background: new MockElement('div'),
        container: new MockElement('div'),
        header: new MockElement('div'),
        footer: new MockElement('div'),
      };
      topElRef = elements.top;
      containerRef = elements.container;
      return {
        set innerHTML(_v) {},
        getElementById: (id) => elements[id],
      };
    };

    const { Paginator } = await import(`../epub-runtime/vendor/foliate-js/paginator.js?t=${Date.now()}_preload`);
    const paginator = new Paginator();
    paginator.setAttribute('flow', 'paginated');
    paginator.setAttribute('max-column-count', '1');
    paginator.setAttribute('margin', '24px');
    paginator.setAttribute('animated', '');

    const sections = [0, 1, 2, 3, 4].map((idx) => ({
      id: `chap-${idx}`,
      linear: 'yes',
      load: async () => `blob:chap-${idx}`,
      unload() {},
    }));
    paginator.open({ dir: 'ltr', sections, transformTarget: new EventTarget() });
    await paginator.goTo({ index: 0, anchor: 0 });
    await paginator.preloadAdjacentNow();

    assert.equal(paginator.hasPreloadedSection(1), true, 'adjacent section 1 must be preloaded');
    assert.ok(paginator.getPreloadPoolSize() <= 2, 'preload pool must be capped at 2');

    // Navigating to preloaded section 1 must hit pool atomically
    await paginator.goTo({ index: 1, anchor: 0 });
    assert.equal(paginator.lastSwapPreloaded, true, 'goTo(1) must hit preloaded offscreen view');
    assert.equal(containerRef.children.length, 1, 'container must hold exactly 1 visible view after atomic swap');

    // Preload around sections 1..3 and verify MAX_PRELOAD_VIEWS=2 LRU eviction
    await paginator.preloadAdjacentNow();
    await paginator.goTo({ index: 3, anchor: 0 });
    await paginator.preloadAdjacentNow();
    assert.ok(paginator.getPreloadPoolSize() <= 2, 'LRU eviction must keep pool size <= 2');

    // setStyles must invalidate stale preloaded views
    paginator.setStyles('body { color: #2C261E; }');
    assert.equal(paginator.getPreloadPoolSize(), 0, 'setStyles must clear preload pool');

    // Publisher mode supports all 5 modes (cover/slide/simulation/scroll/none) with zero DOM overlays
    for (const mode of ['slide', 'simulation', 'scroll', 'none']) {
      paginator.setPageTurnMode(mode);
      paginator.setDragOffset(-120, 420);
      paginator.setDragOffset(0, 420);
    }
    paginator.destroy();
  } finally {
    for (const [k, v] of Object.entries(saved)) {
      if (v === undefined) delete globalThis[k];
      else globalThis[k] = v;
    }
  }
});

test('test-vectors: screen_layout.vectors.json matches NoyACG navigation hysteresis and EPUB/TXT adaptive dual-column policy', () => {
  const vectors = readJson(path.join(vectorsDir, 'screen_layout.vectors.json'));
  assert.ok(Array.isArray(vectors.navigationModeCases) && vectors.navigationModeCases.length >= 6);
  assert.ok(Array.isArray(vectors.dualColumnCases) && vectors.dualColumnCases.length >= 8);

  for (const c of vectors.navigationModeCases) {
    assert.equal(
      resolveScreenNavigationMode(c.widthVp, c.heightVp, c.currentMode),
      c.expectedMode,
      `${c.id}: navigation mode mismatch`,
    );
  }
  for (const d of vectors.dualColumnCases) {
    assert.equal(
      supportsDualColumnLayout(d.widthVp, d.heightVp),
      d.expectedSupportsDualColumn,
      `${d.id}: supportsDualColumn mismatch`,
    );
    assert.equal(
      resolveEffectiveColumnCount(d.widthVp, d.heightVp, d.dualColumnMode),
      d.expectedColumnCount,
      `${d.id}: effectiveColumnCount mismatch`,
    );
  }
});

test('contracts & test-vectors: annotations.schema.json and annotations.vectors.json validate search, snippets, and markdown export', () => {
  const schema = readJson(path.join(contractsDir, 'annotations.schema.json'));
  assert.equal(schema.$schema, 'https://json-schema.org/draft/2020-12/schema');
  assert.equal(schema.type, 'object');

  const vectors = readJson(path.join(vectorsDir, 'annotations.vectors.json'));
  assert.ok(Array.isArray(vectors.schemaSamples) && vectors.schemaSamples.length >= 3);
  for (const sample of vectors.schemaSamples) {
    const res = registry.validate('annotations.schema.json', sample.payload);
    assert.equal(
      res.valid,
      sample.expectValid,
      `Sample ${sample.id}: expected valid=${sample.expectValid}, errors=${res.errors.join('; ')}`,
    );
  }

  for (const sc of vectors.searchCases) {
    const hits = searchBookChapters(sc.chapters, sc.query, sc.limit);
    assert.equal(hits.length, sc.expectedCount, `${sc.id}: hit count mismatch`);
    if (sc.expectedFirstChapterIndex !== undefined && hits.length > 0) {
      assert.equal(hits[0].chapterIndex, sc.expectedFirstChapterIndex, `${sc.id}: first hit chapter mismatch`);
    }
    if (sc.expectedSecondChapterIndex !== undefined && hits.length > 1) {
      assert.equal(hits[1].chapterIndex, sc.expectedSecondChapterIndex, `${sc.id}: second hit chapter mismatch`);
    }
    for (const hit of hits) {
      const matchedSlice = hit.snippet.slice(hit.matchStart, hit.matchStart + hit.matchLength);
      assert.equal(
        matchedSlice.toLowerCase(),
        sc.query.trim().toLowerCase(),
        `${sc.id}: snippet matchStart/matchLength mismatch ("${matchedSlice}")`,
      );
    }
  }

  const sampleText = '这是一段很长的前置背景文本，用来测试搜索摘要在关键词两侧精确裁剪二十四个字符并附带省略号的行为。';
  const keyIdx = sampleText.indexOf('关键');
  const clipped = buildSearchSnippet(sampleText, keyIdx, 2, 12);
  assert.equal(clipped.snippet.slice(clipped.matchStart, clipped.matchStart + clipped.matchLength), '关键');
  assert.equal(clipped.snippet.startsWith('…'), true);
  assert.equal(clipped.snippet.endsWith('…'), true);

  for (const md of vectors.markdownExportCases) {
    const actual = formatAnnotationsMarkdown(md.bookTitle, md.highlights, md.bookmarks);
    assert.equal(actual, md.expectedMarkdown, `${md.id}: Markdown export mismatch`);
  }
});

test('contracts & test-vectors: reading_stats.schema.json, reading_stats.vectors.json, and sync_merge.vectors.json', () => {
  const layout = readJson(path.join(contractsDir, 'webdav_layout.json'));
  assert.equal(layout.annotationsPathPrefix, 'omni-reader/v1/annotations');
  assert.equal(layout.settingsPath, 'omni-reader/v1/settings/reader_settings.json');
  assert.equal(layout.statsPath, 'omni-reader/v1/stats/reading_sessions.json');

  const statsVectors = readJson(path.join(vectorsDir, 'reading_stats.vectors.json'));
  for (const sample of statsVectors.schemaSamples) {
    const res = registry.validate('reading_stats.schema.json', sample.payload);
    assert.equal(
      res.valid,
      sample.expectValid,
      `Sample ${sample.id}: expected valid=${sample.expectValid}, errors=${res.errors.join('; ')}`,
    );
  }

  for (const c of statsVectors.aggregationCases) {
    const snap = computeReadingStatsSnapshot(c.sessions, c.todayDateKey);
    assert.equal(snap.todayDurationSec, c.expected.todayDurationSec, `${c.id}: todayDurationSec`);
    assert.equal(snap.weekDurationSec, c.expected.weekDurationSec, `${c.id}: weekDurationSec`);
    assert.equal(snap.totalDurationSec, c.expected.totalDurationSec, `${c.id}: totalDurationSec`);
    assert.equal(snap.streakDays, c.expected.streakDays, `${c.id}: streakDays`);
    assert.deepEqual(
      snap.last7Days.map((b) => b.durationSec),
      c.expected.last7DayTotals,
      `${c.id}: last7Days`,
    );
    assert.equal(snap.bookRankings[0].bookFingerprint, c.expected.topBookFingerprint, `${c.id}: topBookFingerprint`);
    assert.equal(snap.bookRankings[0].totalDurationSec, c.expected.topBookDurationSec, `${c.id}: topBookDurationSec`);
  }

  const mergeVectors = readJson(path.join(vectorsDir, 'sync_merge.vectors.json'));
  const bm = mergeVectors.bookmarkMergeCase;
  const mergedBm = mergeBookmarks(bm.local, bm.remote);
  assert.deepEqual(mergedBm.map((x) => x.id), bm.expectedIds);
  assert.equal(mergedBm.find((x) => x.id === 'bm-1')?.excerpt, bm.expectedBm1Excerpt);
  assert.equal(mergedBm.find((x) => x.id === 'bm-2')?.deleted, bm.expectedBm2Deleted);
  assert.deepEqual(mergeBookmarks(mergedBm, bm.remote), mergedBm, 'bookmark merge must be idempotent');

  const hl = mergeVectors.highlightMergeCase;
  const mergedHl = mergeHighlightNotes(hl.local, hl.remote);
  assert.deepEqual(mergedHl.map((x) => x.id), hl.expectedIds);
  assert.equal(mergedHl.find((x) => x.id === 'hl-1')?.noteText, hl.expectedHl1Note);
  assert.equal(mergedHl.find((x) => x.id === 'hl-1')?.color, hl.expectedHl1Color);
  assert.equal(mergedHl.find((x) => x.id === 'hl-2')?.deleted, hl.expectedHl2Deleted);
  assert.deepEqual(mergeHighlightNotes(mergedHl, hl.remote), mergedHl, 'highlight merge must be idempotent');

  for (const sc of mergeVectors.settingsMergeCases) {
    const merged = mergeReaderSettings(sc.local, sc.remote);
    const settingsRes = registry.validate('reader_settings.schema.json', merged);
    assert.equal(settingsRes.valid, true, `${sc.id}: merged settings invalid: ${settingsRes.errors.join('; ')}`);
    for (const [k, v] of Object.entries(sc.expected)) {
      assert.equal(merged[k], v, `${sc.id}: field ${k}`);
    }
  }

  const sm = mergeVectors.sessionMergeCase;
  const mergedSessions = mergeReadingSessions(sm.local, sm.remote);
  assert.deepEqual(mergedSessions.map((x) => x.sessionId), sm.expectedSessionIds);
  assert.equal(mergedSessions.find((x) => x.sessionId === 's-1')?.durationSec, sm.expectedS1DurationSec);
  const totalSec = mergedSessions.reduce((acc, s) => acc + s.durationSec, 0);
  assert.equal(totalSec, sm.expectedTotalDurationSec);
  assert.deepEqual(mergeReadingSessions(mergedSessions, sm.remote), mergedSessions, 'session merge must be idempotent');
});

test('contracts & test-vectors: bookshelf_backup.schema.json and bookshelf_backup.vectors.json', () => {
  const vectors = readJson(path.join(vectorsDir, 'bookshelf_backup.vectors.json'));
  for (const sample of vectors.schemaSamples) {
    const res = registry.validate('bookshelf_backup.schema.json', sample.payload);
    assert.equal(
      res.valid,
      sample.expectValid,
      `Sample ${sample.id}: expected valid=${sample.expectValid}, errors=${res.errors.join('; ')}`,
    );
  }

  const fsCase = vectors.filterSortCases;
  for (const q of fsCase.queries) {
    const actual = filterAndSortBooks(fsCase.books, q.filter, fsCase.groupMembership).map((b) => b.bookId);
    assert.deepEqual(actual, q.expectedIds, `${q.id}: filterAndSortBooks mismatch`);
  }

  const gm = vectors.groupMergeCase;
  const mergedGroups = mergeBookGroups(gm.local, gm.remote);
  assert.deepEqual(mergedGroups.map((g) => g.groupId), gm.expectedIds);
  assert.equal(mergedGroups.find((g) => g.groupId === 'g-1')?.name, gm.expectedG1Name);
  assert.equal(mergedGroups.find((g) => g.groupId === 'g-2')?.deleted, gm.expectedG2Deleted);
  assert.deepEqual(mergeBookGroups(mergedGroups, gm.remote), mergedGroups, 'group merge must be idempotent');

  for (const z of vectors.zipPathValidationCases) {
    assert.equal(validateBackupEntryPath(z.path), z.expectValid, `zip path ${z.path}`);
  }

  const rc = vectors.backupRestoreCase;
  const planned = planBackupRestoreMerge(
    { books: rc.localBooks, groups: gm.local, bookmarks: [], highlights: [], sessions: [] },
    { books: rc.backupBooks, groups: gm.remote, bookmarks: [], highlights: [], sessions: [] },
  );
  assert.equal(planned.matchedBooks, 1);
  assert.equal(planned.books[0].fileUri, rc.expectedPreservedFileUri);
  assert.equal(planned.books[0].progress, rc.expectedMergedProgress);
  assert.deepEqual(planned.books[0].groupIds, rc.expectedMergedGroupIds);
});

test('contracts & test-vectors: tts_and_lookup.schema.json and tts_and_lookup.vectors.json', () => {
  const vectors = readJson(path.join(vectorsDir, 'tts_and_lookup.vectors.json'));
  for (const sample of vectors.schemaSamples) {
    const res = registry.validate('tts_and_lookup.schema.json', sample.payload);
    assert.equal(
      res.valid,
      sample.expectValid,
      `Sample ${sample.id}: expected valid=${sample.expectValid}, errors=${res.errors.join('; ')}`,
    );
  }

  for (const tc of vectors.sleepTimerCases) {
    const out = tickSleepTimer(tc.state, tc.nowMs, tc.currentChapterIndex, tc.chapterJustCompleted);
    assert.equal(out.state.remainingSec, tc.expectedRemainingSec, `${tc.id}: remainingSec`);
    assert.equal(out.state.mode, tc.expectedMode, `${tc.id}: mode`);
    assert.equal(out.shouldPause, tc.expectedShouldPause, `${tc.id}: shouldPause`);
  }

  for (const sc of vectors.sentenceLocateCases) {
    const out = locateSentenceOnPages(sc.pages, sc.sentenceStart, sc.sentenceEnd);
    assert.equal(out.pageIndex, sc.expectedPageIndex, `${sc.id}: pageIndex`);
    assert.equal(out.highlightStart, sc.expectedHighlightStart, `${sc.id}: highlightStart`);
    assert.equal(out.highlightEnd, sc.expectedHighlightEnd, `${sc.id}: highlightEnd`);
  }

  for (const lc of vectors.lookupNormalizeCases) {
    assert.equal(normalizeLookupQuery(lc.raw), lc.expected, `normalizeLookupQuery(${lc.raw})`);
  }

  const mc = vectors.allBooksMarkdownCase;
  const md = formatAllBooksAnnotationsMarkdown(mc.items, mc.exportedDateLabel);
  for (const token of mc.mustContain) {
    assert.equal(md.includes(token), true, `markdown must contain: ${token}`);
  }
  for (const token of mc.mustNotContain) {
    assert.equal(md.includes(token), false, `markdown must not contain: ${token}`);
  }
});

test('contracts & test-vectors: lan_and_opds.schema.json and lan_and_opds.vectors.json', () => {
  const vectors = readJson(path.join(vectorsDir, 'lan_and_opds.vectors.json'));
  for (const sample of vectors.schemaSamples) {
    const res = registry.validate('lan_and_opds.schema.json', sample.payload);
    assert.equal(
      res.valid,
      sample.expectValid,
      `Sample ${sample.id}: expected valid=${sample.expectValid}, errors=${res.errors.join('; ')}`,
    );
  }

  for (const fc of vectors.sanitizeFilenameCases) {
    const out = sanitizeTransferFilename(fc.raw);
    assert.equal(out.valid, fc.expectValid, `${fc.id}: valid`);
    assert.equal(out.safeName, fc.expectedSafeName, `${fc.id}: safeName`);
    assert.equal(out.extension, fc.expectedExtension, `${fc.id}: extension`);
    assert.equal(out.format, fc.expectedFormat, `${fc.id}: format`);
  }

  for (const rc of vectors.resolveUrlCases) {
    assert.equal(resolveOpdsUrl(rc.baseUrl, rc.href), rc.expected, `${rc.id}: resolveOpdsUrl`);
  }

  for (const sc of vectors.searchTemplateCases) {
    assert.equal(
      expandOpdsSearchTemplate(sc.templateUrl, sc.query),
      sc.expected,
      `${sc.id}: expandOpdsSearchTemplate`,
    );
  }

  for (const lc of vectors.classifyLinkCases) {
    const out = classifyOpdsLink(lc.rel, lc.type, lc.href);
    assert.equal(out.kind, lc.expectedKind, `${lc.id}: kind`);
    assert.equal(out.format, lc.expectedFormat, `${lc.id}: format`);
  }
});

test('contracts & test-vectors: replace_rules_and_source_check.schema.json and vectors', () => {
  const vectors = readJson(path.join(vectorsDir, 'replace_rules_and_source_check.vectors.json'));
  for (const sample of vectors.schemaSamples) {
    const res = registry.validate('replace_rules_and_source_check.schema.json', sample.payload);
    assert.equal(
      res.valid,
      sample.expectValid,
      `Sample ${sample.id}: expected valid=${sample.expectValid}, errors=${res.errors.join('; ')}`,
    );
  }

  for (const rc of vectors.replaceRuleCases) {
    const out = applyReplaceRulesToText(rc.text, rc.rules, rc.context);
    assert.equal(out.text, rc.expectedText, `${rc.id}: text`);
    assert.deepEqual(out.invalidRuleIds, rc.expectedInvalidRuleIds, `${rc.id}: invalidRuleIds`);
  }

  for (const ic of vectors.ruleImportCases) {
    const parsed = parseReplaceRulesJson(ic.rawJson, 1764000000000);
    assert.equal(parsed.rules.length, ic.expectedCount, `${ic.id}: count`);
    assert.equal(parsed.rejectedCount, ic.expectedRejected, `${ic.id}: rejected`);
    if (parsed.rules.length > 0) {
      assert.equal(parsed.rules[0].name, ic.expectedFirstName, `${ic.id}: first name`);
      assert.equal(parsed.rules[0].groupName, ic.expectedFirstGroup, `${ic.id}: first group`);
    }
  }
});

test('contracts & test-vectors: custom_themes_and_heatmap.schema.json and vectors', () => {
  const vectors = readJson(path.join(vectorsDir, 'custom_themes_and_heatmap.vectors.json'));
  for (const sample of vectors.schemaSamples) {
    const res = registry.validate('custom_themes_and_heatmap.schema.json', sample.payload);
    assert.equal(
      res.valid,
      sample.expectValid,
      `Sample ${sample.id}: expected valid=${sample.expectValid}, errors=${res.errors.join('; ')}`,
    );
  }

  assert.equal(isValidThemeWire('custom:warm_paper_01'), true);
  assert.equal(isValidThemeWire('custom:../evil'), false);
  assert.equal(sanitizeThemeWire('custom:../evil'), 'sepia');
  assert.equal(validateBackupEntryPath('custom_themes.json'), true);

  for (const cc of vectors.contrastCases) {
    const ratio = computeContrastRatio(cc.fg, cc.bg);
    assert.ok(
      ratio >= cc.expectedMin && ratio <= cc.expectedMax,
      `${cc.id}: expected ${cc.expectedMin}..${cc.expectedMax}, got ${ratio}`,
    );
  }

  for (const tc of vectors.ttsSkipCases) {
    const actual = applyTtsSkipRules(tc.text, tc.config);
    assert.equal(actual, tc.expectedText, `${tc.id}: applyTtsSkipRules mismatch`);
  }

  for (const hc of vectors.heatmapCases) {
    const summary = buildReadingHeatmap(hc.sessions, hc.endDateKey, hc.daysCount);
    assert.equal(summary.totalActiveDays, hc.expectedActiveDays, `${hc.id}: totalActiveDays`);
    assert.equal(summary.longestStreakDays, hc.expectedLongestStreak, `${hc.id}: longestStreakDays`);
    assert.equal(summary.currentStreakDays, hc.expectedCurrentStreak, `${hc.id}: currentStreakDays`);
    assert.equal(summary.totalDurationSec, hc.expectedTotalDurationSec, `${hc.id}: totalDurationSec`);
    assert.deepEqual(summary.cells.map((c) => c.level), hc.expectedLevels, `${hc.id}: levels`);
    assert.deepEqual(summary.cells.map((c) => c.bookCount), hc.expectedBookCounts, `${hc.id}: bookCounts`);
  }

  const hostJs = fs.readFileSync(path.resolve(vectorsDir, '..', 'epub-runtime', 'dist', 'omni-foliate-host.js'), 'utf8');
  assert.ok(hostJs.includes('customThemeColors') && hostJs.includes('resolveActiveTheme'), 'EPUB host must support customThemeColors');
});
