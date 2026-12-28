import { deviceInfo } from '@kit.BasicServicesKit';
import {
  ReaderDualColumnMode,
  ReaderPageTurnMode,
  resolveEffectiveColumnCount,
} from 'core_model';
import { TxtThemePalette } from './TxtPageTurnRenderer';

export interface ReaderKitPageProgressEvent {
  resourceIndex: number;
  startDomPos: string;
  endDomPos: string;
  pageOffset: number;
  pageHeader: string;
  pageFooter: string;
  resourceHref?: string;
}

/**
 * External control handle exposed by `ReaderKitPageHost` so parent views (`TxtReaderView`,
 * `EpubReaderView`) can trigger official `flipPage`, `startPlay`, or catalog jumps without
 * pulling `@kit.ReaderKit` into cold-start module loading.
 */
export class ReaderKitHostHandle {
  private flipHandler: ((isNext: boolean) => void) | null = null;
  private jumpHandler: ((resourceIndex: number, domPos: string) => void) | null = null;
  private catalogHrefHandler: ((href: string) => void) | null = null;

  bind(
    onFlip: (isNext: boolean) => void,
    onJump: (resourceIndex: number, domPos: string) => void,
    onCatalogHref: (href: string) => void,
  ): void {
    this.flipHandler = onFlip;
    this.jumpHandler = onJump;
    this.catalogHrefHandler = onCatalogHref;
  }

  unbind(): void {
    this.flipHandler = null;
    this.jumpHandler = null;
    this.catalogHrefHandler = null;
  }

  flipPage(isNext: boolean): void {
    if (this.flipHandler !== null) {
      this.flipHandler(isNext);
    }
  }

  jumpToResource(resourceIndex: number, domPos: string = ''): void {
    if (this.jumpHandler !== null) {
      this.jumpHandler(resourceIndex, domPos);
    }
  }

  jumpToCatalogHref(href: string): void {
    if (this.catalogHrefHandler !== null) {
      this.catalogHrefHandler(href);
    }
  }
}

export interface ReaderKitHostParams {
  bookId: string;
  bookTitle: string;
  sourceLocalPath: string;
  bookExtension: string;
  inlineChapterTitle: string;
  inlineChapterText: string;
  inlineChapterIndex: number;
  inlineNextChapterTitle: string;
  inlineNextChapterBody: string;
  contentRevision: number;
  isStreamingBook: boolean;
  totalStreamChapters: number;
  hasEmbeddedNextChapter: boolean;
  isSwitchingChapter: boolean;
  isExternalLoading: boolean;
  initialResourceIndex: number;
  initialDomPos: string;
  initialSpineHref?: string;
  fontSizeSp: number;
  lineHeightMultiplier: number;
  fontFamily: string;
  pageTurnMode: ReaderPageTurnMode;
  palette: TxtThemePalette;
  customFontPath: string;
  horizontalMarginDp: number;
  paragraphSpacingEm: number;
  letterSpacingEm: number;
  leftTapNextPage: boolean;
  columnCount?: number;
  viewportWidthVp?: number;
  viewportHeightVp?: number;
  hostHandle: ReaderKitHostHandle;
  onToggleHud: () => void;
  onPageProgress: (evt: ReaderKitPageProgressEvent) => void;
  onRequestTargetChapter: (targetChapterIndex: number) => void;
  onSyncDisplayedChapter: (chapterIndex: number) => void;
  onRetryLoad: () => void;
  onBack: () => void;
  onOpenError: (message: string) => void;
}

export function resolveReaderKitRuntimeSupport(
  productModel: string,
  hasReaderCore: boolean,
  hasBookParser: boolean,
): boolean {
  const normalized = productModel.trim().toLowerCase();
  if (normalized === 'emulator' || normalized.includes('emulator')) {
    return false;
  }
  return hasReaderCore && hasBookParser;
}

export function isReaderKitRuntimeAvailable(): boolean {
  try {
    const model = deviceInfo.productModel ?? '';
    return resolveReaderKitRuntimeSupport(
      model,
      canIUse('SystemCapability.Reader.ReaderService.ReaderCore'),
      canIUse('SystemCapability.Reader.ReaderService.BookParser'),
    );
  } catch {
    return false;
  }
}

export type ReaderKitRenderRoute = 'READER_KIT' | 'SCROLL_WATERFALL';
export type HarmonyReaderRenderRoute = 'READER_KIT' | 'DUAL_COLUMN_CANVAS' | 'SCROLL_WATERFALL';

export interface ReaderKitViewportPx {
  widthPx: number;
  heightPx: number;
}

/**
 * Pure mirror of `readerCore.ReaderSetting` (all 13 required SDK fields) so configuration
 * mapping can be exhaustively verified in offline Hypium unit tests without native ReaderKit runtime.
 */
export interface ReaderKitSettingSnapshot {
  fontName: string;
  fontSize: number;
  fontWeight: number;
  fontColor: string;
  fontPath: string;
  lineHeight: number;
  nightMode: boolean;
  themeColor: string;
  themeBgImg: string;
  flipMode: string;
  scaledDensity: number;
  viewPortWidth: number;
  viewPortHeight: number;
}

/**
 * Routes pagination modes (`simulation`, `slide`, `none`) to official `@kit.ReaderKit`,
 * while routing `scroll` seamlessly to the full-bleed waterfall `HarmonyScrollListReader`.
 */
export function resolveReaderKitRoute(pageTurnMode: ReaderPageTurnMode): ReaderKitRenderRoute {
  return pageTurnMode === 'scroll' ? 'SCROLL_WATERFALL' : 'READER_KIT';
}

/**
 * Authoritative HarmonyOS reader surface router:
 * - `'scroll'` always uses continuous `HarmonyScrollListReader`;
 * - ALL paginated modes (`simulation` / `slide` / `none`) across BOTH single-column (`columnCount === 1`)
 *   and dual-column (`columnCount === 2`) unify onto the native `bpta-reader-page-flip` paged host
 *   (`'DUAL_COLUMN_CANVAS'`), retiring `@kit.ReaderKit` runtime splits and preserving progress on rotation.
 */
export function resolveHarmonyReaderRenderRoute(
  pageTurnMode: ReaderPageTurnMode,
  _effectiveColumnCount: number,
  _readerKitRuntimeSupported: boolean,
): HarmonyReaderRenderRoute {
  if (pageTurnMode === 'scroll') {
    return 'SCROLL_WATERFALL';
  }
  return 'DUAL_COLUMN_CANVAS';
}

/**
 * Maps OmniReader `ReaderPageTurnMode` to official `readerCore.ReaderSetting.flipMode`:
 * `'0'` = realistic 3D simulation curl, `'1'` = horizontal slide.
 */
export function mapFlipModeToReaderKit(pageTurnMode: ReaderPageTurnMode): string {
  return pageTurnMode === 'simulation' ? '0' : '1';
}

/**
 * Official `@kit.ReaderKit` `themeColor` only accepts 6-digit hex (`#RRGGBB`) or `rgba(r, g, b, 1)`.
 * Strips alpha from 8-digit hex (`#AARRGGBB` -> `#RRGGBB`), expands `#RGB`, and enforces alpha=1 on rgba.
 */
export function normalizeReaderKitThemeColor(rawColor: string, fallbackHex: string = '#F6F1E7'): string {
  const trimmed = rawColor.trim();
  if (/^#[0-9A-Fa-f]{6}$/.test(trimmed)) {
    return trimmed.toUpperCase();
  }
  if (/^#[0-9A-Fa-f]{8}$/.test(trimmed)) {
    return `#${trimmed.substring(3, 9).toUpperCase()}`;
  }
  if (/^#[0-9A-Fa-f]{3}$/.test(trimmed)) {
    const r = trimmed.charAt(1);
    const g = trimmed.charAt(2);
    const b = trimmed.charAt(3);
    return `#${r}${r}${g}${g}${b}${b}`.toUpperCase();
  }
  const rgbaMatch = /^rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})(?:\s*,\s*[\d.]+)?\s*\)$/i.exec(trimmed);
  if (rgbaMatch !== null) {
    const r = Math.max(0, Math.min(255, parseInt(rgbaMatch[1], 10)));
    const g = Math.max(0, Math.min(255, parseInt(rgbaMatch[2], 10)));
    const b = Math.max(0, Math.min(255, parseInt(rgbaMatch[3], 10)));
    return `rgba(${r}, ${g}, ${b}, 1)`;
  }
  return fallbackHex;
}

export function resolveReaderKitScaledDensity(rawDensity: number): number {
  if (!Number.isFinite(rawDensity) || rawDensity <= 0) {
    return 1.0;
  }
  return rawDensity;
}

export function resolveReaderKitViewportPx(
  widthVp: number,
  heightVp: number,
  density: number,
): ReaderKitViewportPx {
  const safeDensity = resolveReaderKitScaledDensity(density);
  const wVp = Number.isFinite(widthVp) && widthVp > 0 ? widthVp : 360;
  const hVp = Number.isFinite(heightVp) && heightVp > 0 ? heightVp : 720;
  return {
    widthPx: Math.max(1, Math.round(wVp * safeDensity)),
    heightPx: Math.max(1, Math.round(hVp * safeDensity)),
  };
}

export function sanitizeReaderKitBookKey(bookId: string): string {
  const cleaned = bookId.trim().replace(/[^a-zA-Z0-9_-]/g, '_');
  if (cleaned.length === 0) {
    return 'default_book';
  }
  return cleaned.length > 64 ? cleaned.substring(0, 64) : cleaned;
}

/**
 * Isolates each book in its own dedicated sandbox subdirectory to satisfy Reader Kit's
 * single-book-per-directory parser constraint.
 */
export function buildReaderKitSandboxBookDir(filesDir: string, bookId: string): string {
  const base = filesDir.replace(/\/+$/, '');
  return `${base}/reader_kit_books/${sanitizeReaderKitBookKey(bookId)}`;
}

export function normalizeReaderKitBookExtension(rawExtension: string): string {
  const lower = rawExtension.trim().toLowerCase().replace(/^\.+/, '');
  if (lower === 'epub' || lower === 'txt' || lower === 'mobi' || lower === 'azw' || lower === 'azw3') {
    return lower;
  }
  return 'txt';
}

export function buildReaderKitSandboxBookPath(
  filesDir: string,
  bookId: string,
  extension: string,
): string {
  const dir = buildReaderKitSandboxBookDir(filesDir, bookId);
  const ext = normalizeReaderKitBookExtension(extension);
  return `${dir}/book.${ext}`;
}

export function buildReaderKitChapterPath(
  filesDir: string,
  bookId: string,
  chapterIndex: number,
  revision: number = 0,
): string {
  const dir = buildReaderKitSandboxBookDir(filesDir, bookId);
  const safeIdx = Math.max(0, Math.floor(chapterIndex));
  const safeRev = Math.max(0, Math.floor(revision));
  return `${dir}/chapter_${safeIdx}_r${safeRev}.txt`;
}

export function buildReaderKitWindowEpubPath(
  filesDir: string,
  bookId: string,
  chapterIndex: number,
  revision: number = 0,
): string {
  const dir = buildReaderKitSandboxBookDir(filesDir, bookId);
  const safeIdx = Math.max(0, Math.floor(chapterIndex));
  const safeRev = Math.max(0, Math.floor(revision));
  return `${dir}/window_${safeIdx}_r${safeRev}.epub`;
}

export interface ChapterWindowBuildResult {
  combinedText: string;
  hasEmbeddedNextChapter: boolean;
}

/**
 * Builds a chapter text window payload for `@kit.ReaderKit`'s `bookParser`.
 * When the next chapter is already prefetched, embeds it seamlessly after a clear
 * chapter boundary so turning past the last page of the current chapter flows
 * directly into the next chapter without triggering "没有下一页了".
 */
export function buildChapterWindowText(
  currentChapterTitle: string,
  currentChapterBody: string,
  nextChapterTitle: string = '',
  nextChapterBody: string = '',
): ChapterWindowBuildResult {
  const curTitle = currentChapterTitle.trim();
  const curBody = currentChapterBody.trim();
  const curSection = curTitle.length > 0 && !curBody.startsWith(curTitle)
    ? `${curTitle}\n\n${curBody}`
    : curBody;

  const nxtBody = nextChapterBody.trim();
  if (nxtBody.length === 0) {
    return {
      combinedText: curSection.length > 0 ? curSection : ' ',
      hasEmbeddedNextChapter: false,
    };
  }
  const nxtTitle = nextChapterTitle.trim();
  const nxtSection = nxtTitle.length > 0 && !nxtBody.startsWith(nxtTitle)
    ? `${nxtTitle}\n\n${nxtBody}`
    : nxtBody;
  return {
    combinedText: `${curSection}\n\n${nxtSection}`,
    hasEmbeddedNextChapter: true,
  };
}

export type OnlineBoundaryDecision = 'NONE' | 'LOAD_NEXT_CHAPTER' | 'LOAD_PREV_CHAPTER';

export type OnlineBoundaryGestureType =
  | 'SWIPE_LEFT'
  | 'SWIPE_RIGHT'
  | 'TAP_RIGHT'
  | 'TAP_LEFT'
  | 'VOLUME_NEXT'
  | 'VOLUME_PREV';

export type OnlineBoundaryGestureResult =
  | 'REQUEST_NEXT_CHAPTER'
  | 'REQUEST_PREV_CHAPTER'
  | 'NATIVE_FLIP'
  | 'NO_NEXT_PAGE'
  | 'NO_PREV_PAGE';

/**
 * Pure deterministic boundary controller for online (`WEB`) books inside `ReaderKitPageHost`.
 * Decides whether a page-turn attempt at chapter boundaries should trigger loading the
 * next or previous online chapter instead of showing "没有下一页了".
 */
export class OnlineReaderKitBoundaryController {
  currentChapterIndex: number = 0;
  totalChapters: number = 0;
  isLoadingChapter: boolean = false;
  atChapterStart: boolean = true;
  atChapterEnd: boolean = false;

  updateChapterBounds(currentChapterIndex: number, totalChapters: number): void {
    this.currentChapterIndex = Math.max(0, currentChapterIndex);
    this.totalChapters = Math.max(0, totalChapters);
  }

  hasPrevChapter(): boolean {
    return this.currentChapterIndex > 0;
  }

  hasNextChapter(): boolean {
    return this.totalChapters > 0 && this.currentChapterIndex + 1 < this.totalChapters;
  }

  updatePagePosition(pageFooter: string, pageOffset: number, resourceIndex: number, totalSpines: number): void {
    const onLastSpine = totalSpines <= 1 || resourceIndex >= totalSpines - 1;
    this.atChapterStart = resourceIndex <= 0 && pageOffset <= 0;
    const footerMatch = /(\d+)\s*\/\s*(\d+)/.exec(pageFooter);
    if (footerMatch !== null) {
      const cur = parseInt(footerMatch[1], 10);
      const tot = parseInt(footerMatch[2], 10);
      if (tot > 0) {
        this.atChapterStart = resourceIndex <= 0 && cur <= 1;
        this.atChapterEnd = onLastSpine && cur >= tot;
        return;
      }
    }
    const pctMatch = /(\d+(?:\.\d+)?)\s*%/.exec(pageFooter);
    if (pctMatch !== null) {
      const pct = parseFloat(pctMatch[1]);
      if (Number.isFinite(pct)) {
        this.atChapterEnd = onLastSpine && pct >= 99.5;
        return;
      }
    }
    this.atChapterEnd = pageFooter.indexOf('100%') >= 0 && onLastSpine;
  }

  decideBoundaryFlip(isNext: boolean): OnlineBoundaryDecision {
    if (this.isLoadingChapter) {
      return 'NONE';
    }
    if (isNext && this.atChapterEnd && this.hasNextChapter()) {
      return 'LOAD_NEXT_CHAPTER';
    }
    if (!isNext && this.atChapterStart && this.hasPrevChapter()) {
      return 'LOAD_PREV_CHAPTER';
    }
    return 'NONE';
  }

  decideGestureAction(gesture: OnlineBoundaryGestureType): OnlineBoundaryGestureResult {
    if (this.isLoadingChapter) {
      return 'NATIVE_FLIP';
    }
    const isForward = gesture === 'SWIPE_LEFT' || gesture === 'TAP_RIGHT' || gesture === 'VOLUME_NEXT';
    if (isForward) {
      if (this.atChapterEnd) {
        return this.hasNextChapter() ? 'REQUEST_NEXT_CHAPTER' : 'NO_NEXT_PAGE';
      }
      return 'NATIVE_FLIP';
    }
    if (this.atChapterStart) {
      return this.hasPrevChapter() ? 'REQUEST_PREV_CHAPTER' : 'NO_PREV_PAGE';
    }
    return 'NATIVE_FLIP';
  }
}

/**
 * Pure deterministic coordinator for online (`WEB`) TOC / cross-chapter switches.
 * Guards against stale async callbacks via monotonic `chapterLoadSeq`, isolates background
 * prefetch errors from foreground display, and keeps chapter title/index/contentRevision in lockstep.
 */
export class ChapterWindowSwitchCoordinator {
  chapterLoadSeq: number = 0;
  targetChapterIndex: number = 0;
  displayedChapterIndex: number = 0;
  displayedChapterTitle: string = '';
  displayedText: string = '';
  currentChapterBody: string = '';
  nextChapterTitle: string = '';
  nextChapterBody: string = '';
  hasEmbeddedNextChapter: boolean = false;
  contentRevision: number = 0;
  chapterLoadError: string = '';

  beginChapterSwitch(targetIndex: number, targetTitle: string): number {
    this.chapterLoadSeq += 1;
    this.targetChapterIndex = Math.max(0, targetIndex);
    this.displayedChapterIndex = this.targetChapterIndex;
    if (targetTitle.length > 0) {
      this.displayedChapterTitle = targetTitle;
    }
    this.chapterLoadError = '';
    return this.chapterLoadSeq;
  }

  completeChapterSwitch(
    seq: number,
    chapterIndex: number,
    chapterTitle: string,
    chapterBody: string,
    nextChapterTitle: string = '',
    nextChapterBody: string = '',
  ): boolean {
    if (seq !== this.chapterLoadSeq) {
      return false;
    }
    const safeIdx = Math.max(0, chapterIndex);
    this.targetChapterIndex = safeIdx;
    this.displayedChapterIndex = safeIdx;
    this.displayedChapterTitle = chapterTitle;
    const win = buildChapterWindowText(chapterTitle, chapterBody, nextChapterTitle, nextChapterBody);
    const bodyNonEmpty = chapterBody.trim().length > 0;
    if (bodyNonEmpty) {
      this.chapterLoadError = '';
    }
    if (
      win.combinedText !== this.displayedText ||
      win.hasEmbeddedNextChapter !== this.hasEmbeddedNextChapter ||
      this.contentRevision === 0
    ) {
      this.displayedText = win.combinedText;
      this.currentChapterBody = chapterBody;
      this.nextChapterTitle = nextChapterTitle;
      this.nextChapterBody = nextChapterBody;
      this.hasEmbeddedNextChapter = win.hasEmbeddedNextChapter;
      this.contentRevision += 1;
    }
    return true;
  }

  reportChapterError(chapterIndex: number, message: string, seq?: number): boolean {
    if (seq !== undefined && seq !== this.chapterLoadSeq) {
      return false;
    }
    if (chapterIndex !== this.targetChapterIndex) {
      return false;
    }
    if (message.length > 0) {
      this.chapterLoadError = message;
      return true;
    }
    return false;
  }

  shouldShowBlockingError(isLoading: boolean): boolean {
    if (isLoading || this.chapterLoadError.length === 0) {
      return false;
    }
    return this.displayedText.trim().length === 0;
  }
}

/**
 * Pure deterministic serial execution queue for `ReaderKitPageHost` session transitions.
 * Guarantees each `releaseBook()` completes before the next `init()` / `startPlay()` begins,
 * preventing concurrent native C++ ReaderKit races during rapid chapter switches.
 */
export class SerialSessionQueue {
  private tail: Promise<void> = Promise.resolve();
  private runningCount: number = 0;
  private maxObservedConcurrency: number = 0;
  private timeoutCount: number = 0;

  enqueue(task: () => Promise<void>, timeoutMs: number = 5000): Promise<void> {
    const next = this.tail.then(async (): Promise<void> => {
      this.runningCount += 1;
      if (this.runningCount > this.maxObservedConcurrency) {
        this.maxObservedConcurrency = this.runningCount;
      }
      let timerId: number = -1;
      try {
        if (timeoutMs > 0) {
          const timeoutPromise = new Promise<void>((resolve) => {
            timerId = setTimeout(() => {
              this.timeoutCount += 1;
              resolve();
            }, timeoutMs);
          });
          await Promise.race([task(), timeoutPromise]);
        } else {
          await task();
        }
      } finally {
        if (timerId >= 0) {
          clearTimeout(timerId);
        }
        this.runningCount -= 1;
      }
    });
    this.tail = next.catch(() => {});
    return next;
  }

  getMaxObservedConcurrency(): number {
    return this.maxObservedConcurrency;
  }

  getTimeoutCount(): number {
    return this.timeoutCount;
  }
}

export function buildReaderKitSettingSignature(snap: ReaderKitSettingSnapshot): string {
  return `${snap.fontName}|${snap.fontSize}|${snap.fontColor}|${snap.fontPath}|${snap.lineHeight}|${snap.nightMode ? 1 : 0}|${snap.themeColor}|${snap.flipMode}|${snap.scaledDensity}|${snap.viewPortWidth}x${snap.viewPortHeight}`;
}

/**
 * Computes a strict render signature for `ReaderKitDynamicHost`'s `BuilderNode`.
 * Includes only fields that materially affect `ReadPageComponent` / `ReaderKitPageHost` rendering
 * and explicitly excludes HUD/locator progress fields (`initialResourceIndex`, `initialDomPos`) and
 * transient object identities (such as newly allocated `palette` objects with identical hex colors).
 */
export function buildReaderKitDynamicRenderSignature(params: ReaderKitHostParams): string {
  const palSig = `${params.palette.wireValue}|${params.palette.bgHex}|${params.palette.textHex}|${params.palette.metaHex}|${params.palette.dividerHex}|${params.palette.isDark ? 1 : 0}`;
  const cols = Math.max(1, Math.round(params.columnCount ?? 1));
  const vpW = Math.max(0, Math.round(params.viewportWidthVp ?? 0));
  const vpH = Math.max(0, Math.round(params.viewportHeightVp ?? 0));
  const layoutSig = `${params.fontSizeSp}|${params.lineHeightMultiplier}|${params.fontFamily}|${params.pageTurnMode}|${params.customFontPath}|${params.horizontalMarginDp}|${params.paragraphSpacingEm}|${params.letterSpacingEm}|${params.leftTapNextPage ? 1 : 0}|${cols}|${vpW}x${vpH}`;
  const sourceSig = `${params.bookId}|${params.bookTitle}|${params.sourceLocalPath}|${params.bookExtension}|${params.inlineChapterIndex}|${params.inlineChapterTitle}|${params.inlineChapterText.length}|${params.inlineNextChapterTitle}|${params.inlineNextChapterBody.length}|${params.contentRevision}|${params.isStreamingBook ? 1 : 0}|${params.totalStreamChapters}|${params.hasEmbeddedNextChapter ? 1 : 0}|${params.isSwitchingChapter ? 1 : 0}|${params.isExternalLoading ? 1 : 0}`;
  return `${sourceSig}::${layoutSig}::${palSig}`;
}

export function shouldUpdateReaderKitDynamicNode(
  lastSignature: string,
  nextParams: ReaderKitHostParams,
): boolean {
  return lastSignature !== buildReaderKitDynamicRenderSignature(nextParams);
}

export function resolveReaderKitFontName(fontFamily: string, customFontPath: string = ''): string {
  if (customFontPath.trim().length > 0) {
    const slash = customFontPath.lastIndexOf('/');
    const fileName = slash >= 0 ? customFontPath.substring(slash + 1) : customFontPath;
    const dot = fileName.lastIndexOf('.');
    const stem = dot > 0 ? fileName.substring(0, dot) : fileName;
    return stem.trim().length > 0 ? stem.trim() : 'CustomFont';
  }
  const lower = fontFamily.trim().toLowerCase();
  if (lower === 'serif') {
    return 'HarmonyOS Sans';
  }
  if (lower === 'kai') {
    return 'HarmonyOS Sans';
  }
  if (lower === 'mono') {
    return 'HarmonyOS Sans';
  }
  return '系统字体';
}

export function buildReaderKitSetting(
  fontSizeSp: number,
  lineHeightMultiplier: number,
  fontFamily: string,
  palette: TxtThemePalette,
  pageTurnMode: ReaderPageTurnMode,
  viewPortWidthPx: number,
  viewPortHeightPx: number,
  scaledDensity: number,
  customFontPath: string = '',
): ReaderKitSettingSnapshot {
  const safeFontSize = Math.max(12, Math.min(40, Math.round(fontSizeSp)));
  const safeLineHeight = Math.max(1.2, Math.min(3.0, Number(lineHeightMultiplier.toFixed(2))));
  const safeDensity = resolveReaderKitScaledDensity(scaledDensity);
  const safeW = Math.max(1, Math.round(viewPortWidthPx));
  const safeH = Math.max(1, Math.round(viewPortHeightPx));
  const isNight = palette.isDark === true || palette.wireValue === 'dark';

  return {
    fontName: resolveReaderKitFontName(fontFamily, customFontPath),
    fontSize: safeFontSize,
    fontWeight: 400,
    fontColor: normalizeReaderKitThemeColor(palette.textHex, isNight ? '#D8D8D8' : '#1F1F1F'),
    fontPath: customFontPath,
    lineHeight: safeLineHeight,
    nightMode: isNight,
    themeColor: normalizeReaderKitThemeColor(palette.bgHex, isNight ? '#121212' : '#F6F1E7'),
    themeBgImg: '',
    flipMode: mapFlipModeToReaderKit(pageTurnMode),
    scaledDensity: safeDensity,
    viewPortWidth: safeW,
    viewPortHeight: safeH,
  };
}

export interface ReaderKitChapterSyncResult {
  chapterIndex: number;
  chapterTitle: string;
  progressRatio: number;
}

export interface ReaderLayoutSpecInput {
  containerWidthVp: number;
  containerHeightVp: number;
  windowWidthVp: number;
  windowHeightVp: number;
  breakpoint: string;
  dualColumnMode: ReaderDualColumnMode;
  pageTurnMode: ReaderPageTurnMode;
  readerKitEligible: boolean;
  fontSizeSp: number;
  lineHeight: number;
  horizontalMarginVp: number;
  paragraphSpacingEm: number;
  firstLineIndent: boolean;
  fontFamily: string;
  themeSignature: string;
  safeTopVp: number;
  safeBottomVp: number;
  safeLeftVp: number;
  safeRightVp: number;
}

export interface ReaderLayoutSpec {
  viewportWidthVp: number;
  viewportHeightVp: number;
  canUseDualColumn: boolean;
  effectiveColumnCount: number;
  renderRoute: HarmonyReaderRenderRoute;
  layoutSignature: string;
  paintSignature?: string;
}

export function resolveReaderViewportVp(
  containerWidthVp: number,
  containerHeightVp: number,
  windowWidthVp: number,
  windowHeightVp: number,
  breakpoint: string,
): [number, number] {
  const hasContainer = Number.isFinite(containerWidthVp) && Number.isFinite(containerHeightVp) &&
    containerWidthVp > 0 && containerHeightVp > 0;
  const hasWindow = Number.isFinite(windowWidthVp) && Number.isFinite(windowHeightVp) &&
    windowWidthVp > 0 && windowHeightVp > 0;
  if (hasContainer && hasWindow) {
    const containerLandscape = containerWidthVp > containerHeightVp;
    const windowLandscape = windowWidthVp > windowHeightVp;
    // During an active rotation, windowSizeChange can fire ahead of root onAreaChange:
    // switch to the live window orientation immediately instead of latching stale container dimensions.
    if (containerLandscape !== windowLandscape) {
      return [windowWidthVp, windowHeightVp];
    }
    return [containerWidthVp, containerHeightVp];
  }
  if (hasContainer) {
    return [containerWidthVp, containerHeightVp];
  }
  if (hasWindow) {
    return [windowWidthVp, windowHeightVp];
  }
  return breakpoint === 'lg' ? [900, 600] : [360, 800];
}

export function resolveReaderLayoutSpec(input: ReaderLayoutSpecInput): ReaderLayoutSpec {
  const dims: [number, number] = resolveReaderViewportVp(
    input.containerWidthVp,
    input.containerHeightVp,
    input.windowWidthVp,
    input.windowHeightVp,
    input.breakpoint,
  );
  const viewportWidthVp = dims[0];
  const viewportHeightVp = dims[1];
  const canUseDualColumn = true;
  const effectiveColumnCount = resolveEffectiveColumnCount(
    viewportWidthVp,
    viewportHeightVp,
    input.dualColumnMode,
  );
  const renderRoute = resolveHarmonyReaderRenderRoute(
    input.pageTurnMode,
    effectiveColumnCount,
    input.readerKitEligible,
  );
  const vwRound = Math.round(viewportWidthVp);
  const vhRound = Math.round(viewportHeightVp);
  const layoutSignature =
    `${vwRound}x${vhRound}|${effectiveColumnCount}|${renderRoute}|${input.pageTurnMode}|` +
    `${Math.round(input.fontSizeSp * 10)}|${Math.round(input.lineHeight * 100)}|` +
    `${Math.round(input.horizontalMarginVp)}|${Math.round(input.paragraphSpacingEm * 100)}|` +
    `${input.firstLineIndent ? 1 : 0}|${input.fontFamily}|` +
    `${Math.round(input.safeTopVp)}_${Math.round(input.safeBottomVp)}_${Math.round(input.safeLeftVp)}_${Math.round(input.safeRightVp)}`;
  const paintSignature = input.themeSignature;
  return {
    viewportWidthVp,
    viewportHeightVp,
    canUseDualColumn,
    effectiveColumnCount,
    renderRoute,
    layoutSignature,
    paintSignature,
  };
}

export interface ReaderKitSpineRef {
  index: number;
  href: string;
}

export function normalizeEpubResourceHref(href: string): string {
  const strippedFragment = href.split('#')[0].split('?')[0].trim().replace(/\\/g, '/').toLowerCase();
  let cleaned = strippedFragment;
  while (cleaned.startsWith('./') || cleaned.startsWith('/')) {
    cleaned = cleaned.startsWith('./') ? cleaned.substring(2) : cleaned.substring(1);
  }
  return cleaned.replace(/_hw_\d+(?=\.x?html?$)/, '');
}

function extractHrefBasename(normalizedHref: string): string {
  const slash = normalizedHref.lastIndexOf('/');
  return slash >= 0 ? normalizedHref.substring(slash + 1) : normalizedHref;
}

export function resolveReaderKitResourceIndexByHref(
  spines: ReaderKitSpineRef[],
  targetHref: string,
  fallbackIndex: number,
): number {
  if (spines.length === 0) {
    return Math.max(0, Math.floor(fallbackIndex));
  }
  const safeFallback = Math.max(0, Math.min(spines.length - 1, Math.floor(fallbackIndex)));
  const normTarget = normalizeEpubResourceHref(targetHref);
  if (normTarget.length === 0) {
    return safeFallback;
  }
  for (let i = 0; i < spines.length; i++) {
    if (normalizeEpubResourceHref(spines[i].href) === normTarget) {
      return Math.max(0, Math.floor(spines[i].index));
    }
  }
  const targetBase = extractHrefBasename(normTarget);
  if (targetBase.length > 0) {
    for (let i = 0; i < spines.length; i++) {
      if (extractHrefBasename(normalizeEpubResourceHref(spines[i].href)) === targetBase) {
        return Math.max(0, Math.floor(spines[i].index));
      }
    }
  }
  return safeFallback;
}

export function resolvePackageSpineIndexByHref(
  packageSpineHrefs: string[],
  readerKitHref: string,
  fallbackIndex: number,
): number {
  if (packageSpineHrefs.length === 0) {
    return Math.max(0, Math.floor(fallbackIndex));
  }
  const safeFallback = Math.max(0, Math.min(packageSpineHrefs.length - 1, Math.floor(fallbackIndex)));
  const normRk = normalizeEpubResourceHref(readerKitHref);
  if (normRk.length === 0) {
    return safeFallback;
  }
  for (let i = 0; i < packageSpineHrefs.length; i++) {
    if (normalizeEpubResourceHref(packageSpineHrefs[i]) === normRk) {
      return i;
    }
  }
  const rkBase = extractHrefBasename(normRk);
  if (rkBase.length > 0) {
    for (let i = 0; i < packageSpineHrefs.length; i++) {
      if (extractHrefBasename(normalizeEpubResourceHref(packageSpineHrefs[i])) === rkBase) {
        return i;
      }
    }
  }
  return safeFallback;
}

export function resolveReaderKitChapterSync(
  resourceIndex: number,
  pageHeader: string,
  chapterTitles: string[],
  fallbackTotalChapters: number,
  fallbackChapterTitle: string
): ReaderKitChapterSyncResult {
  const totalChapters = Math.max(1, chapterTitles.length > 0 ? chapterTitles.length : fallbackTotalChapters);
  const safeIdx = Math.max(0, Math.min(totalChapters - 1, Math.floor(resourceIndex)));
  const trimmedHeader = pageHeader.trim();
  const fromList = safeIdx < chapterTitles.length ? chapterTitles[safeIdx].trim() : '';
  const resolvedTitle = trimmedHeader.length > 0
    ? trimmedHeader
    : (fromList.length > 0 ? fromList : fallbackChapterTitle);
  const ratio = totalChapters > 1
    ? Math.max(0, Math.min(1, safeIdx / (totalChapters - 1)))
    : 0;
  return {
    chapterIndex: safeIdx,
    chapterTitle: resolvedTitle,
    progressRatio: ratio,
  };
}
