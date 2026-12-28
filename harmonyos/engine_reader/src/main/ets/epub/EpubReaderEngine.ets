import {
  Book,
  BookFormat,
  CustomThemeRecord,
  HighlightRecord,
  Locator,
  ReaderFontFamily,
  ReaderPageTurnMode,
  ReaderSettings,
  ReaderTypographyMode,
  resolveActiveCustomTheme,
  sanitizeFontFamilyWire,
} from 'core_model';
import { ReaderEngine } from '../ReaderEngineContract';
import { buildEpubCfi, extractSpineIndexFromCfi, parseEpubCfi } from './EpubCfi';
import {
  EpubPackage,
  EpubTocItem,
  guessEpubMimeType,
  normalizeEpubResourcePath,
} from './EpubPackageParser';

export type EpubTheme = 'light' | 'sepia' | 'green' | 'dark';
export type EpubFlowMode = 'paginated' | 'scrolled';

export interface EpubCustomThemeColors {
  background: string;
  text: string;
  secondary: string;
  accent: string;
  isDark: boolean;
}

export interface EpubRenderConfig {
  theme: EpubTheme;
  themeWire?: string;
  customThemeColors?: EpubCustomThemeColors | null;
  fontSizePx: number;
  lineHeight: number;
  columnCount: number;
  marginPx: number;
  safeInsetLeftPx?: number;
  safeInsetRightPx?: number;
  flow?: EpubFlowMode;
  animated?: boolean;
  paragraphSpacingEm?: number;
  firstLineIndent?: boolean;
  fontFamily?: ReaderFontFamily;
  customFontUrl?: string;
  customFontFormat?: string;
  pageTurnMode?: ReaderPageTurnMode;
  typographyMode?: ReaderTypographyMode;
}

export interface EpubWebBridge {
  readonly supportsSinglePageHost?: boolean;
  loadChapterUrl(url: string, spineIndex: number, spineId: string): void;
  openBookInHost?(
    bookBaseUrl: string,
    lastLocation: string | null,
    config: EpubRenderConfig,
    highlights: HighlightRecord[]
  ): void;
  applyConfig(config: EpubRenderConfig, spineIndex: number, spineId: string): void;
  goToTarget?(target: string): void;
  goToCfi(cfi: string): void;
  goToFragment(fragmentId: string): void;
  scrollToLastPage(): void;
  nextPage(): boolean;
  prevPage(): boolean;
  restoreHighlights(highlights: HighlightRecord[]): void;
}

export class NoOpEpubWebBridge implements EpubWebBridge {
  loadChapterUrl(_url: string, _spineIndex: number, _spineId: string): void {}
  applyConfig(_config: EpubRenderConfig, _spineIndex: number, _spineId: string): void {}
  goToCfi(_cfi: string): void {}
  goToFragment(_fragmentId: string): void {}
  scrollToLastPage(): void {}
  nextPage(): boolean {
    return false;
  }
  prevPage(): boolean {
    return false;
  }
  restoreHighlights(_highlights: HighlightRecord[]): void {}
}

export interface EpubReaderState {
  book: Book | null;
  epubPackage: EpubPackage | null;
  tocItems: EpubTocItem[];
  currentSpineIndex: number;
  currentChapterTitle: string;
  pageInChapter: number;
  totalPagesInChapter: number;
  currentCfi: string;
  bookFraction: number;
  renderConfig: EpubRenderConfig;
  highlights: HighlightRecord[];
  isLoading: boolean;
  errorMessage: string | null;
}

export type EpubVirtualRouteKind = 'PASSTHROUGH' | 'HOST_ASSET' | 'CUSTOM_FONT' | 'BOOK_FILE';

export interface EpubVirtualRoute {
  kind: EpubVirtualRouteKind;
  subPath: string;
  mimeType: string;
  encoding: string | null;
}

export const EPUB_VIRTUAL_ORIGIN: string = 'https://epub.omnireader.local';
export const EPUB_RUNTIME_SCRIPT_PATH: string = '/__omni__/omni-epub-runtime.js';
export const EPUB_READER_SHELL_PATH: string = '/__omni__/reader.html';
export const EPUB_READER_SHELL_URL: string = `${EPUB_VIRTUAL_ORIGIN}${EPUB_READER_SHELL_PATH}`;
export const EPUB_BOOK_MOUNT_URL: string = `${EPUB_VIRTUAL_ORIGIN}/book/`;

export function buildEpubVirtualUrl(entryHref: string): string {
  const clean = entryHref.replace(/^\/+/, '');
  return `${EPUB_VIRTUAL_ORIGIN}/${clean}`;
}

export function isEpubTextMime(mimeType: string): boolean {
  return (
    mimeType.startsWith('text/') ||
    mimeType === 'application/javascript' ||
    mimeType === 'application/json' ||
    mimeType === 'application/xml' ||
    mimeType === 'application/xhtml+xml' ||
    mimeType === 'application/oebps-package+xml' ||
    mimeType === 'application/x-dtbncx+xml'
  );
}

export function guessExactEpubBookMime(relPath: string): string {
  const clean = relPath.split('#')[0].split('?')[0].toLowerCase();
  if (clean.endsWith('.opf')) {
    return 'application/oebps-package+xml';
  }
  if (clean.endsWith('.ncx')) {
    return 'application/x-dtbncx+xml';
  }
  if (clean.endsWith('.html') || clean.endsWith('.htm')) {
    return 'text/html';
  }
  if (clean.endsWith('.xhtml')) {
    return 'application/xhtml+xml';
  }
  return guessEpubMimeType(relPath);
}

function guessHostAssetMime(subPath: string): string {
  const lower = subPath.toLowerCase();
  if (lower.endsWith('.html') || lower.endsWith('.htm')) {
    return 'text/html';
  }
  if (lower.endsWith('.js') || lower.endsWith('.mjs')) {
    return 'application/javascript';
  }
  if (lower.endsWith('.css')) {
    return 'text/css';
  }
  if (lower.endsWith('.json')) {
    return 'application/json';
  }
  if (lower.endsWith('.svg')) {
    return 'image/svg+xml';
  }
  return 'text/plain';
}

/**
 * Classifies ArkWeb intercepted URLs for `foliate-js`:
 *  - `blob:` / `data:` / external origins -> `PASSTHROUGH` (return `null` in `onInterceptRequest`)
 *  - `/__omni__/*` -> `HOST_ASSET` (`rawfile/epub/*` with `application/javascript` / `text/html`)
 *  - `/book/*` -> `BOOK_FILE` (extracted archive files; images/fonts get `encoding = null`)
 */
export function classifyEpubVirtualRoute(
  requestUrl: string,
  virtualOrigin: string = EPUB_VIRTUAL_ORIGIN
): EpubVirtualRoute {
  const originPrefix = `${virtualOrigin.replace(/\/+$/, '')}/`;
  if (!requestUrl.startsWith(originPrefix)) {
    return {
      kind: 'PASSTHROUGH',
      subPath: '',
      mimeType: '',
      encoding: null,
    };
  }
  const normalized = normalizeEpubResourcePath(requestUrl, virtualOrigin);
  if (normalized.startsWith('__omni__/')) {
    const subPath = normalized.slice('__omni__/'.length);
    const mime = guessHostAssetMime(subPath);
    return {
      kind: 'HOST_ASSET',
      subPath: subPath,
      mimeType: mime,
      encoding: isEpubTextMime(mime) ? 'utf-8' : null,
    };
  }
  if (normalized.startsWith('__omni_fonts/')) {
    const rawName = normalized.slice('__omni_fonts/'.length);
    const safeName = rawName.split('/').pop() ?? '';
    const lower = safeName.toLowerCase();
    const isValid = safeName.length > 0 &&
      safeName.indexOf('..') < 0 &&
      (lower.endsWith('.ttf') || lower.endsWith('.otf'));
    return {
      kind: 'CUSTOM_FONT',
      subPath: isValid ? safeName : '',
      mimeType: lower.endsWith('.otf') ? 'font/otf' : 'font/ttf',
      encoding: null,
    };
  }
  const entryPath = normalized.startsWith('book/') ? normalized.slice('book/'.length) : normalized;
  const mime = guessExactEpubBookMime(entryPath);
  return {
    kind: 'BOOK_FILE',
    subPath: entryPath,
    mimeType: mime,
    encoding: isEpubTextMime(mime) ? 'utf-8' : null,
  };
}

export function createDefaultEpubRenderConfig(columnCount: number = 1): EpubRenderConfig {
  return {
    theme: 'sepia',
    themeWire: 'sepia',
    customThemeColors: null,
    fontSizePx: 18,
    lineHeight: 1.7,
    columnCount: columnCount === 2 ? 2 : 1,
    marginPx: 24,
    safeInsetLeftPx: 0,
    safeInsetRightPx: 0,
    flow: 'paginated',
    animated: true,
    paragraphSpacingEm: 0.5,
    firstLineIndent: true,
    fontFamily: 'system',
    pageTurnMode: 'slide',
    typographyMode: 'purified',
  };
}

export function mapReaderSettingsToEpubRenderConfig(
  settings: ReaderSettings,
  defaultDualColumn: boolean,
  currentFlow: EpubFlowMode = 'paginated',
  safeInsetLeftPx: number = 0,
  safeInsetRightPx: number = 0,
  customThemes: CustomThemeRecord[] = []
): EpubRenderConfig {
  const matchedCustom = resolveActiveCustomTheme(settings.theme, customThemes);
  let mappedTheme: EpubTheme = 'sepia';
  let resolvedWire: string = 'sepia';
  let customColors: EpubCustomThemeColors | null = null;
  if (matchedCustom !== null) {
    mappedTheme = matchedCustom.isDark ? 'dark' : 'sepia';
    resolvedWire = `custom:${matchedCustom.themeId}`;
    customColors = {
      background: matchedCustom.backgroundHex,
      text: matchedCustom.textHex,
      secondary: matchedCustom.secondaryTextHex,
      accent: matchedCustom.accentHex,
      isDark: matchedCustom.isDark,
    };
  } else {
    const rawTheme = settings.theme.trim().toLowerCase();
    if (rawTheme === 'light') {
      mappedTheme = 'light';
      resolvedWire = 'light';
    } else if (rawTheme === 'green') {
      mappedTheme = 'green';
      resolvedWire = 'green';
    } else if (rawTheme === 'dark') {
      mappedTheme = 'dark';
      resolvedWire = 'dark';
    } else {
      mappedTheme = 'sepia';
      resolvedWire = 'sepia';
    }
  }

  let mappedCols = defaultDualColumn ? 2 : 1;
  const rawDual = settings.dualColumnMode.trim().toLowerCase();
  if (rawDual === 'double') {
    mappedCols = 2;
  } else if (rawDual === 'single') {
    mappedCols = 1;
  }

  const clampedFont = Math.max(12, Math.min(36, Math.round(settings.fontSizeSp)));
  const clampedLineHeight = Math.max(1.2, Math.min(2.4, settings.lineHeightMultiplier));
  const clampedMargin = Math.max(12, Math.min(40, Math.round(settings.horizontalMarginDp ?? 24)));
  const clampedParaEm = Math.max(0.2, Math.min(1.2, settings.paragraphSpacingEm ?? 0.5));
  const safeFontFamily: ReaderFontFamily = sanitizeFontFamilyWire(settings.fontFamily);
  const rawTurn = (settings.pageTurnMode ?? 'slide').trim().toLowerCase();
  const safePageTurn: ReaderPageTurnMode =
    rawTurn === 'slide' || rawTurn === 'simulation' || rawTurn === 'scroll' || rawTurn === 'none'
      ? rawTurn
      : 'slide';
  const safeFlow: EpubFlowMode = (safePageTurn === 'scroll' || currentFlow === 'scrolled') ? 'scrolled' : 'paginated';
  const safeTypographyMode: ReaderTypographyMode = 'purified';
  return {
    theme: mappedTheme,
    themeWire: resolvedWire,
    customThemeColors: customColors,
    fontSizePx: clampedFont,
    lineHeight: clampedLineHeight,
    columnCount: mappedCols,
    marginPx: clampedMargin,
    safeInsetLeftPx: Math.max(0, safeInsetLeftPx),
    safeInsetRightPx: Math.max(0, safeInsetRightPx),
    flow: safeFlow,
    animated: safePageTurn !== 'none',
    paragraphSpacingEm: clampedParaEm,
    firstLineIndent: settings.firstLineIndent !== false,
    fontFamily: safeFontFamily,
    pageTurnMode: safePageTurn,
    typographyMode: safeTypographyMode,
  };
}

interface RawFoliateTocEntry {
  title?: string | null;
  href?: string | null;
  rawHref?: string | null;
  spineIndex?: number | null;
  fragment?: string | null;
}

export function decodeFoliateTocItemsJson(tocJson: string): EpubTocItem[] {
  const result: EpubTocItem[] = [];
  if (tocJson.trim().length === 0) {
    return result;
  }
  try {
    const parsed: Object = JSON.parse(tocJson) as Object;
    if (!Array.isArray(parsed)) {
      return result;
    }
    const entries = parsed as Array<RawFoliateTocEntry | null | undefined>;
    for (let i = 0; i < entries.length; i++) {
      const dto = entries[i];
      if (dto === null || dto === undefined || typeof dto !== 'object') {
        continue;
      }
      const rawTitle = typeof dto.title === 'string' ? dto.title.trim() : '';
      const title = rawTitle.length > 0 ? rawTitle : `章节 ${i + 1}`;
      const rawHrefVal = typeof dto.rawHref === 'string' ? dto.rawHref.trim() : '';
      const hrefVal = typeof dto.href === 'string' ? dto.href.trim() : '';
      const resolvedHref = rawHrefVal.length > 0 ? rawHrefVal : hrefVal;
      const spineIdx = typeof dto.spineIndex === 'number' && Number.isFinite(dto.spineIndex)
        ? Math.max(0, Math.floor(dto.spineIndex))
        : 0;
      const rawFrag = typeof dto.fragment === 'string' ? dto.fragment.trim() : '';
      const fragment: string | null = rawFrag.length > 0 ? rawFrag : null;
      result.push({
        title: title,
        href: resolvedHref,
        spineIndex: spineIdx,
        fragment: fragment,
      });
    }
  } catch {
    return [];
  }
  return result;
}

const HOST_CFI_SPINE_REGEX: RegExp = /^epubcfi\(\/6\/(\d+)(?:\[[^\]]+\])?!/;

export function extractSpineIndexFromHostCfi(cfi: string | null | undefined): number {
  const strictIdx = extractSpineIndexFromCfi(cfi);
  if (strictIdx >= 0) {
    return strictIdx;
  }
  if (cfi === null || cfi === undefined) {
    return -1;
  }
  const match = HOST_CFI_SPINE_REGEX.exec(cfi.trim());
  if (match === null) {
    return -1;
  }
  const step = Number.parseInt(match[1], 10);
  if (!Number.isInteger(step) || step < 2 || step % 2 !== 0) {
    return -1;
  }
  return step / 2 - 1;
}

/**
 * Unified HarmonyOS EPUB `ReaderEngine` backing `johnfactotum/foliate-js`
 * persistent `<foliate-view>` rendering, standard EPUB CFI `Locator` emission,
 * TOC navigation, Overlayer highlights, and WebDAV sync restoration.
 */
export class EpubReaderEngine implements ReaderEngine {
  readonly engineName: string = 'EpubEngine (ArkWeb + foliate-js)';
  readonly supportedFormats: BookFormat[] = ['EPUB', 'MOBI', 'AZW3', 'FB2'];

  private bridge: EpubWebBridge;
  private currentLocator: Locator | null = null;
  private state: EpubReaderState;
  private pendingTargetCfi: string | null = null;
  private pendingTargetFragment: string | null = null;
  private pendingJumpToLastPage: boolean = false;
  private isHostShellReady: boolean = false;
  private pendingHostOpen: boolean = false;
  private initialHostLocation: string | null = null;

  constructor(bridge: EpubWebBridge = new NoOpEpubWebBridge()) {
    this.bridge = bridge;
    this.state = this.createEmptyState(createDefaultEpubRenderConfig(1));
  }

  private createEmptyState(config: EpubRenderConfig): EpubReaderState {
    return {
      book: null,
      epubPackage: null,
      tocItems: [],
      currentSpineIndex: 0,
      currentChapterTitle: '',
      pageInChapter: 0,
      totalPagesInChapter: 1,
      currentCfi: '',
      bookFraction: 0,
      renderConfig: config,
      highlights: [],
      isLoading: false,
      errorMessage: null,
    };
  }

  private isSinglePageHost(): boolean {
    return this.bridge.supportsSinglePageHost === true;
  }

  getState(): EpubReaderState {
    return this.state;
  }

  getCurrentLocator(): Locator | null {
    return this.currentLocator;
  }

  attachBridge(newBridge: EpubWebBridge): void {
    this.bridge = newBridge;
    if (this.isSinglePageHost()) {
      if (this.isHostShellReady && this.state.book !== null && this.pendingHostOpen) {
        this.dispatchOpenToHost();
      }
      return;
    }
    const spineItem = this.getSpineItem(this.state.currentSpineIndex);
    if (spineItem !== null) {
      newBridge.loadChapterUrl(buildEpubVirtualUrl(spineItem.href), spineItem.index, spineItem.idref);
    }
  }

  onHostReady(): void {
    this.isHostShellReady = true;
    if (this.isSinglePageHost() && this.pendingHostOpen && this.state.book !== null) {
      this.dispatchOpenToHost();
    }
  }

  detachHostShell(): void {
    this.isHostShellReady = false;
    this.pendingHostOpen = this.state.book !== null;
  }

  async open(book: Book, initialLocator: Locator | null): Promise<void> {
    if (!this.supportedFormats.includes(book.format)) {
      throw new Error(`${this.engineName} does not support format ${book.format}`);
    }
    const preserveHostReady = this.isSinglePageHost() && this.isHostShellReady;
    await this.close();
    this.isHostShellReady = preserveHostReady;
    this.openWithPackage(book, null, initialLocator, []);
  }

  openWithPackage(
    book: Book,
    epubPackage: EpubPackage | null,
    initialLocator: Locator | null = null,
    initialHighlights: HighlightRecord[] = []
  ): void {
    const targetLoc = initialLocator ?? book.currentLocator ?? null;
    const cfi = targetLoc?.epubCfi ?? null;
    const spineFromCfi = extractSpineIndexFromHostCfi(cfi);
    const totalSpine = epubPackage !== null ? Math.max(1, epubPackage.spine.length) : Math.max(1, book.totalChapters);

    let startSpine = 0;
    if (spineFromCfi >= 0 && spineFromCfi < totalSpine) {
      startSpine = spineFromCfi;
    } else if (targetLoc?.chapterIndex !== undefined && targetLoc.chapterIndex !== null) {
      startSpine = Math.max(0, Math.min(targetLoc.chapterIndex, totalSpine - 1));
    }

    const spineId = epubPackage !== null && startSpine < epubPackage.spine.length
      ? epubPackage.spine[startSpine].idref
      : null;
    const validSavedCfi = this.isValidHostCfi(cfi) && cfi !== null ? cfi : null;
    const effectiveCfi = validSavedCfi ?? buildEpubCfi(startSpine, [4, 2], 0, spineId);

    this.pendingTargetCfi = effectiveCfi;
    this.pendingJumpToLastPage = false;
    const spineHref = epubPackage !== null && startSpine < epubPackage.spine.length
      ? epubPackage.spine[startSpine].href
      : null;
    this.initialHostLocation = validSavedCfi ?? spineHref;
    this.pendingHostOpen = true;

    this.state.book = book;
    this.state.epubPackage = epubPackage;
    this.state.tocItems = epubPackage !== null ? [...epubPackage.toc] : [];
    this.state.currentSpineIndex = startSpine;
    this.state.currentChapterTitle = this.resolveChapterTitle(
      epubPackage,
      startSpine,
      targetLoc?.chapterTitle ?? null
    );
    this.state.currentCfi = effectiveCfi;
    this.state.bookFraction = Math.max(0, Math.min(1, targetLoc?.progressRatio ?? book.progressRatio));
    this.state.highlights = initialHighlights;
    this.state.isLoading = false;
    this.state.errorMessage = null;

    if (this.isSinglePageHost()) {
      if (this.isHostShellReady) {
        this.dispatchOpenToHost();
      }
    } else {
      const spineItem = this.getSpineItem(startSpine);
      if (spineItem !== null) {
        this.bridge.loadChapterUrl(buildEpubVirtualUrl(spineItem.href), spineItem.index, spineItem.idref);
      }
    }
    this.emitLocator(effectiveCfi, 0, null, targetLoc?.progressRatio ?? null);
  }

  private dispatchOpenToHost(): void {
    this.pendingHostOpen = false;
    if (this.bridge.openBookInHost !== undefined) {
      this.bridge.openBookInHost(
        EPUB_BOOK_MOUNT_URL,
        this.initialHostLocation,
        this.state.renderConfig,
        this.state.highlights
      );
    }
  }

  async goTo(locator: Locator): Promise<void> {
    if (!this.supportedFormats.includes(locator.format)) {
      throw new Error(`${this.engineName} cannot navigate to locator format ${locator.format}`);
    }
    const cfi = locator.epubCfi ?? null;
    const spineCount = this.getSpineCount();
    const extracted = extractSpineIndexFromHostCfi(cfi);
    let targetSpine = this.state.currentSpineIndex;
    if (extracted >= 0 && extracted < spineCount) {
      targetSpine = extracted;
    } else if (locator.chapterIndex !== undefined && locator.chapterIndex !== null) {
      targetSpine = Math.max(0, Math.min(locator.chapterIndex, spineCount - 1));
    }

    const spineItem = this.getSpineItem(targetSpine);
    const targetCfi = this.isValidHostCfi(cfi) && cfi !== null
      ? cfi
      : buildEpubCfi(targetSpine, [4, 2], 0, spineItem !== null ? spineItem.idref : null);

    if (this.isSinglePageHost()) {
      this.state.currentSpineIndex = targetSpine;
      this.state.currentChapterTitle = this.resolveChapterTitle(
        this.state.epubPackage,
        targetSpine,
        locator.chapterTitle ?? null
      );
      this.state.currentCfi = targetCfi;
      if (this.isHostShellReady) {
        if (this.bridge.goToTarget !== undefined) {
          this.bridge.goToTarget(targetCfi);
        } else {
          this.bridge.goToCfi(targetCfi);
        }
      } else {
        this.initialHostLocation = spineItem !== null ? spineItem.href : targetCfi;
        this.pendingHostOpen = true;
      }
      this.emitLocator(targetCfi, 0, null, locator.progressRatio);
      return;
    }

    if (targetSpine !== this.state.currentSpineIndex) {
      this.pendingTargetCfi = targetCfi;
      this.pendingJumpToLastPage = false;
      this.loadSpineChapter(targetSpine);
    } else {
      this.state.currentCfi = targetCfi;
      this.bridge.goToCfi(targetCfi);
      this.emitLocator(targetCfi, 0, null, null);
    }
  }

  goToSpine(spineIndex: number, fragment: string | null = null): void {
    const count = this.getSpineCount();
    const safeIdx = Math.max(0, Math.min(spineIndex, count - 1));
    const item = this.getSpineItem(safeIdx);
    const cfi = buildEpubCfi(safeIdx, [4, 2], 0, item !== null ? item.idref : null);
    const cleanFrag = fragment !== null ? fragment.trim().replace(/^#/, '') : '';

    if (this.isSinglePageHost() && item !== null) {
      const targetHref = cleanFrag.length > 0 ? `${item.href}#${cleanFrag}` : item.href;
      this.state.currentSpineIndex = safeIdx;
      this.state.currentChapterTitle = this.resolveChapterTitle(this.state.epubPackage, safeIdx, null);
      this.state.currentCfi = cfi;
      if (this.isHostShellReady) {
        if (this.bridge.goToTarget !== undefined) {
          this.bridge.goToTarget(targetHref);
        } else {
          this.bridge.goToCfi(targetHref);
        }
      } else {
        this.initialHostLocation = targetHref;
        this.pendingHostOpen = true;
      }
      return;
    }

    if (safeIdx === this.state.currentSpineIndex && cleanFrag.length > 0) {
      this.pendingTargetFragment = null;
      this.pendingTargetCfi = null;
      this.pendingJumpToLastPage = false;
      this.bridge.goToFragment(cleanFrag);
      return;
    }

    this.pendingTargetFragment = cleanFrag.length > 0 ? cleanFrag : null;
    this.pendingTargetCfi = cleanFrag.length > 0 ? null : cfi;
    this.pendingJumpToLastPage = false;
    this.loadSpineChapter(safeIdx);
  }

  goToTocItem(item: EpubTocItem): void {
    const cleanFrag = item.fragment !== null ? item.fragment.trim().replace(/^#/, '') : '';
    if (this.isSinglePageHost()) {
      const targetHref = item.href.includes('#')
        ? item.href
        : (cleanFrag.length > 0 ? `${item.href}#${cleanFrag}` : item.href);
      this.state.currentSpineIndex = Math.max(0, item.spineIndex);
      this.state.currentChapterTitle = item.title;
      if (this.isHostShellReady) {
        if (this.bridge.goToTarget !== undefined) {
          this.bridge.goToTarget(targetHref);
        } else {
          this.bridge.goToCfi(targetHref);
        }
      } else {
        this.initialHostLocation = targetHref;
        this.pendingHostOpen = true;
      }
      return;
    }

    const count = this.getSpineCount();
    if (count <= 0) {
      return;
    }
    const safeIdx = Math.max(0, Math.min(item.spineIndex, count - 1));
    if (safeIdx === this.state.currentSpineIndex) {
      this.pendingTargetFragment = null;
      this.pendingTargetCfi = null;
      this.pendingJumpToLastPage = false;
      if (cleanFrag.length > 0) {
        this.bridge.goToFragment(cleanFrag);
      } else {
        const spineItem = this.getSpineItem(safeIdx);
        const topCfi = buildEpubCfi(safeIdx, [4, 2], 0, spineItem !== null ? spineItem.idref : null);
        this.state.currentChapterTitle = item.title;
        this.state.pageInChapter = 0;
        this.state.currentCfi = topCfi;
        this.bridge.goToCfi(topCfi);
        this.emitLocator(topCfi, 0, null, null);
      }
    } else {
      this.goToSpine(safeIdx, cleanFrag.length > 0 ? cleanFrag : null);
      this.state.currentChapterTitle = item.title;
    }
  }

  onBoundaryReached(direction: string): boolean {
    const dir = direction.toLowerCase();
    if (this.isSinglePageHost()) {
      if (dir === 'next') {
        return this.bridge.nextPage();
      }
      if (dir === 'prev') {
        return this.bridge.prevPage();
      }
      return false;
    }
    const spineCount = this.getSpineCount();
    if (dir === 'next') {
      if (this.state.currentSpineIndex + 1 < spineCount) {
        this.goToSpine(this.state.currentSpineIndex + 1);
        return true;
      }
      return false;
    }
    if (dir === 'prev') {
      if (this.state.currentSpineIndex > 0) {
        this.pendingTargetCfi = null;
        this.pendingTargetFragment = null;
        this.pendingJumpToLastPage = true;
        this.loadSpineChapter(this.state.currentSpineIndex - 1);
        return true;
      }
      return false;
    }
    return false;
  }

  nextPage(): boolean {
    const moved = this.bridge.nextPage();
    if (moved || this.isSinglePageHost()) {
      return moved;
    }
    return this.onBoundaryReached('next');
  }

  previousPage(): boolean {
    const moved = this.bridge.prevPage();
    if (moved || this.isSinglePageHost()) {
      return moved;
    }
    return this.onBoundaryReached('prev');
  }

  updateRenderConfig(config: EpubRenderConfig): void {
    const savedCfi = this.state.currentCfi;
    this.state.renderConfig = config;
    const item = this.getSpineItem(this.state.currentSpineIndex);
    this.bridge.applyConfig(config, this.state.currentSpineIndex, item !== null ? item.idref : '');
    if (!this.isSinglePageHost() && parseEpubCfi(savedCfi).valid) {
      this.bridge.goToCfi(savedCfi);
    }
  }

  onFoliateTocLoaded(items: EpubTocItem[]): void {
    if (items.length === 0) {
      return;
    }
    this.state.tocItems = items;
    for (let i = 0; i < items.length; i++) {
      if (items[i].spineIndex === this.state.currentSpineIndex) {
        this.state.currentChapterTitle = items[i].title;
        break;
      }
    }
  }

  onFoliateRelocate(
    epubCfi: string,
    spineIndex: number,
    chapterTitle: string,
    pageInChapter: number,
    totalPagesInChapter: number,
    bookFraction: number,
    anchorText: string
  ): void {
    const safeSpine = Math.max(0, spineIndex);
    const safeCfi = epubCfi.startsWith('epubcfi(') ? epubCfi : this.state.currentCfi;
    const safeFraction = Math.max(0, Math.min(1, bookFraction));
    let resolvedTitle = chapterTitle.trim();
    if (resolvedTitle.length === 0) {
      for (let i = 0; i < this.state.tocItems.length; i++) {
        if (this.state.tocItems[i].spineIndex === safeSpine) {
          resolvedTitle = this.state.tocItems[i].title;
          break;
        }
      }
    }
    if (resolvedTitle.length === 0) {
      resolvedTitle = this.resolveChapterTitle(
        this.state.epubPackage,
        safeSpine,
        this.state.currentChapterTitle
      );
    }

    this.state.currentSpineIndex = safeSpine;
    this.state.currentChapterTitle = resolvedTitle;
    this.state.currentCfi = safeCfi;
    this.state.pageInChapter = Math.max(0, pageInChapter);
    this.state.totalPagesInChapter = Math.max(1, totalPagesInChapter);
    this.state.bookFraction = safeFraction;
    this.emitLocator(safeCfi, safeFraction, anchorText.length > 0 ? anchorText : null, safeFraction);
  }

  onHostError(message: string): void {
    this.state.isLoading = false;
    this.state.errorMessage = message.length > 0 ? message : 'EPUB 加载失败';
  }

  onRuntimeReady(totalPagesInChapter: number): void {
    const safeTotal = Math.max(1, totalPagesInChapter);
    this.state.totalPagesInChapter = safeTotal;
    this.state.isLoading = false;
    if (this.isSinglePageHost()) {
      return;
    }
    const item = this.getSpineItem(this.state.currentSpineIndex);
    this.bridge.applyConfig(
      this.state.renderConfig,
      this.state.currentSpineIndex,
      item !== null ? item.idref : ''
    );
    this.bridge.restoreHighlights(this.state.highlights);

    if (this.pendingTargetFragment !== null) {
      const frag = this.pendingTargetFragment;
      this.pendingTargetFragment = null;
      this.pendingTargetCfi = null;
      this.bridge.goToFragment(frag);
    } else if (this.pendingTargetCfi !== null) {
      const target = this.pendingTargetCfi;
      this.pendingTargetCfi = null;
      this.bridge.goToCfi(target);
    } else if (this.pendingJumpToLastPage) {
      this.pendingJumpToLastPage = false;
      this.state.pageInChapter = safeTotal - 1;
      this.bridge.scrollToLastPage();
    }
  }

  onLocationChanged(
    epubCfi: string,
    pageInChapter: number,
    totalPagesInChapter: number,
    progressInChapter: number,
    anchorText: string
  ): void {
    const safeCfi = parseEpubCfi(epubCfi).valid || epubCfi.startsWith('epubcfi(')
      ? epubCfi
      : this.state.currentCfi;
    this.state.currentCfi = safeCfi;
    this.state.pageInChapter = Math.max(0, pageInChapter);
    this.state.totalPagesInChapter = Math.max(1, totalPagesInChapter);
    const safeProgress = Math.max(0, Math.min(1, progressInChapter));
    this.emitLocator(safeCfi, safeProgress, anchorText.length > 0 ? anchorText : null, null);
  }

  onHighlightCreated(
    startCfi: string,
    endCfi: string,
    selectedText: string,
    color: string = '#FFE082'
  ): HighlightRecord {
    const progress = this.currentLocator?.progressRatio ?? 0;
    const activeFormat: BookFormat = this.state.book?.format ?? 'EPUB';
    const record: HighlightRecord = {
      id: `hl-${Date.now()}-${this.state.highlights.length}`,
      createdAt: Date.now(),
      color: color,
      quote: selectedText,
      locator: {
        format: activeFormat,
        progressRatio: progress,
        chapterIndex: this.state.currentSpineIndex,
        chapterTitle: this.state.currentChapterTitle,
        epubCfi: startCfi,
      },
      endLocator: {
        format: activeFormat,
        progressRatio: progress,
        chapterIndex: this.state.currentSpineIndex,
        chapterTitle: this.state.currentChapterTitle,
        epubCfi: endCfi,
      },
    };
    this.state.highlights = [...this.state.highlights, record];
    this.bridge.restoreHighlights(this.state.highlights);
    return record;
  }

  restoreHighlights(highlights: HighlightRecord[]): void {
    this.state.highlights = highlights;
    this.bridge.restoreHighlights(highlights);
  }

  async close(): Promise<void> {
    this.pendingTargetCfi = null;
    this.pendingTargetFragment = null;
    this.pendingJumpToLastPage = false;
    this.isHostShellReady = false;
    this.pendingHostOpen = false;
    this.initialHostLocation = null;
    this.currentLocator = null;
    this.state = this.createEmptyState(this.state.renderConfig);
  }

  private isValidHostCfi(cfi: string | null): boolean {
    if (cfi === null) {
      return false;
    }
    const trimmed = cfi.trim();
    if (trimmed.length === 0) {
      return false;
    }
    if (parseEpubCfi(trimmed).valid) {
      return true;
    }
    return trimmed.startsWith('epubcfi(') && trimmed.endsWith(')') && trimmed.indexOf('!') >= 0;
  }

  private getSpineCount(): number {
    if (this.state.epubPackage !== null && this.state.epubPackage.spine.length > 0) {
      return this.state.epubPackage.spine.length;
    }
    return Math.max(1, this.state.book?.totalChapters ?? 1);
  }

  private getSpineItem(index: number) {
    if (this.state.epubPackage === null) {
      return null;
    }
    if (index < 0 || index >= this.state.epubPackage.spine.length) {
      return null;
    }
    return this.state.epubPackage.spine[index];
  }

  private loadSpineChapter(spineIndex: number): void {
    const item = this.getSpineItem(spineIndex);
    const title = this.resolveChapterTitle(this.state.epubPackage, spineIndex, null);
    const cfi = this.pendingTargetCfi ?? buildEpubCfi(spineIndex, [4, 2], 0, item !== null ? item.idref : null);

    this.state.currentSpineIndex = spineIndex;
    this.state.currentChapterTitle = title;
    this.state.pageInChapter = 0;
    this.state.currentCfi = cfi;

    if (item !== null) {
      this.bridge.loadChapterUrl(buildEpubVirtualUrl(item.href), item.index, item.idref);
    }
    this.emitLocator(cfi, 0, null, null);
  }

  private resolveChapterTitle(
    pkg: EpubPackage | null,
    spineIndex: number,
    fallback: string | null
  ): string {
    if (pkg !== null) {
      for (let i = 0; i < pkg.toc.length; i++) {
        if (pkg.toc[i].spineIndex === spineIndex) {
          return pkg.toc[i].title;
        }
      }
    }
    if (fallback !== null && fallback.length > 0) {
      return fallback;
    }
    return `第 ${spineIndex + 1} 章`;
  }

  private emitLocator(
    cfi: string,
    progressInChapter: number,
    anchorText: string | null,
    explicitOverallRatio: number | null
  ): void {
    const total = this.getSpineCount();
    const overall = Math.max(
      0,
      Math.min(
        1,
        explicitOverallRatio !== null
          ? explicitOverallRatio
          : (this.state.currentSpineIndex + progressInChapter) / total
      )
    );
    this.currentLocator = {
      format: this.state.book?.format ?? 'EPUB',
      progressRatio: overall,
      chapterIndex: this.state.currentSpineIndex,
      chapterTitle: this.state.currentChapterTitle,
      anchorText: anchorText,
      epubCfi: cfi,
    };
  }
}
