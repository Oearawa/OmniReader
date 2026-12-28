export {
  ReaderEngine,
  PlaceholderReaderEngine,
  TxtEngine,
  EpubEngine,
  PdfEngine,
  ReaderEngineRouter,
} from './src/main/ets/ReaderEngine';

export {
  TxtEncoding,
  DetectedCharset,
  TxtByteDecoder,
  PureArkTsByteDecoder,
  HarmonyTxtByteDecoder,
  decodeUtf8Bytes,
  decodeUtf16Bytes,
  isValidUtf8Sample,
  detectTxtCharset,
  isPureAsciiSample,
  detectTxtCharsetWithMidSample,
  resolveTxtEncodingByName,
} from './src/main/ets/txt/TxtCharsetDetector';

export {
  ChapterIndex,
  TextChapterSlice,
  TxtChapterRules,
  STREAM_SCAN_CHUNK_BYTES,
  DEFAULT_TXT_CHAPTER_RULES,
  parseTxtChapterRules,
  buildTxtChapterRulesWithCustomPattern,
  normalizeTxtNewlines,
  splitTxtText,
  indexTxtBytes,
} from './src/main/ets/txt/TxtChapterIndexer';

export {
  TxtFileScanResult,
  FileHashScanResult,
  scanTxtFileConcurrent,
  readTxtSliceConcurrent,
  hashFileConcurrent,
  scanTxtFileInTaskPool,
  readTxtSliceInTaskPool,
  hashFileInTaskPool,
} from './src/main/ets/txt/TxtTaskPoolWorkers';

export {
  ChapterByteSource,
  MemoryChapterByteSource,
  TaskPoolFileChapterByteSource,
  TxtChapterRepository,
} from './src/main/ets/txt/TxtChapterRepository';

export {
  TextMeasurer,
  TypographyConfig,
  PagedColumnMetrics,
  RenderedLine,
  RenderedImageBlock,
  RenderedPage,
  ANCHOR_SNIPPET_LENGTH,
  LINE_START_FORBIDDEN,
  LINE_END_FORBIDDEN,
  resolvePagedColumnMetrics,
  resolveSymmetricDualColumnGutter,
  createDefaultTypographyConfig,
  cloneTypographyConfig,
  computeTypographySignature,
  computeColumnWidth,
  computeContentHeight,
  paginateTxtChapter,
  findPageIndexForOffset,
} from './src/main/ets/txt/TxtPaginator';

export {
  ScrollStreamLine,
  ScrollStreamImage,
  ScrollChapterStream,
  VisibleLineRange,
  buildScrollChapterStream,
  findVisibleScrollLineRange,
  findScrollPageIndexAtY,
  findStreamYForScrollPage,
} from './src/main/ets/txt/TxtScrollStream';

export {
  SyncStepStatus,
  SyncStepResult,
  PageSpreadSnapshot,
  PageTurnFrameSnapshot,
  ExternalChapterSource,
  TxtReaderState,
  TxtReaderEngine,
  getActiveSpreadPages,
  getTotalSpreads,
  getCurrentSpreadNumber,
} from './src/main/ets/txt/TxtReaderEngine';

export {
  BookSearchHit,
  SearchSnippet,
  SearchableChapterText,
  buildSearchSnippet,
  searchChaptersText,
} from './src/main/ets/txt/BookSearchEngine';

export {
  PdfPageLayoutMode,
  PdfSearchMatch,
  PdfDocumentMeta,
  PdfPlatformAdapter,
  NoOpPdfPlatformAdapter,
  PdfReaderState,
  PDF_MIN_ZOOM,
  PDF_MAX_ZOOM,
  PDF_ZOOM_STEP,
  clampPdfScrollY,
  getPdfPageStep,
  PdfReaderEngine,
} from './src/main/ets/pdf/PdfReaderEngine';

export {
  ParsedEpubCfi,
  buildEpubCfi,
  parseEpubCfi,
  extractSpineIndexFromCfi,
  compareEpubCfi,
} from './src/main/ets/epub/EpubCfi';

export {
  EpubManifestItem,
  EpubSpineItem,
  EpubTocItem,
  ResolvedEpubHref,
  EpubPackage,
  safeDecodeEpubUri,
  normalizeEpubResourcePath,
  resolveEpubTocHref,
  matchEpubSpineIndex,
  parseContainerXml,
  resolveEpubRelativePath,
  parseEpubPackage,
  guessEpubMimeType,
} from './src/main/ets/epub/EpubPackageParser';

export {
  EpubTheme,
  EpubFlowMode,
  EpubCustomThemeColors,
  EpubRenderConfig,
  EpubWebBridge,
  NoOpEpubWebBridge,
  EpubReaderState,
  EpubVirtualRouteKind,
  EpubVirtualRoute,
  EPUB_VIRTUAL_ORIGIN,
  EPUB_RUNTIME_SCRIPT_PATH,
  EPUB_READER_SHELL_PATH,
  EPUB_READER_SHELL_URL,
  EPUB_BOOK_MOUNT_URL,
  buildEpubVirtualUrl,
  isEpubTextMime,
  guessExactEpubBookMime,
  classifyEpubVirtualRoute,
  createDefaultEpubRenderConfig,
  mapReaderSettingsToEpubRenderConfig,
  decodeFoliateTocItemsJson,
  extractSpineIndexFromHostCfi,
  EpubReaderEngine,
} from './src/main/ets/epub/EpubReaderEngine';

export {
  EpubInlineImage,
  EpubStructuredExtraction,
  RichBlockKind,
  RichTextAlign,
  InlineTextSpan,
  ParsedInlineText,
  ParsedStructuredLine,
  IMAGE_MARKER_PREFIX,
  IMAGE_MARKER_SUFFIX,
  H1_MARKER,
  H2_MARKER,
  H3_MARKER,
  BQ_MARKER,
  CAPTION_MARKER,
  CENTER_MARKER,
  RIGHT_MARKER,
  HR_MARKER,
  NOINDENT_MARKER,
  BOLD_START,
  BOLD_END,
  ITALIC_START,
  ITALIC_END,
  resolveEpubRelativeResourcePath,
  parseImageMarkerLine,
  parseInlineStyledText,
  parseStructuredBlockLine,
  extractEpubPlainText,
  extractEpubStructuredText,
  extractEpubStructuredTextWithAnchors,
  resolveEpubAnchorOffset,
} from './src/main/ets/epub/EpubTextExtractor';

export {
  UnpackedEbookChapter,
  UnpackedEbookImage,
  UnpackedEbookArchive,
  decodeFb2XmlBytes,
  decodeBase64ToBytes,
  parseFb2Xml,
  stripMobiTrailingData,
  decompressPalmDoc,
  parseMobiBytes,
  sanitizeHtmlToXhtmlFragment,
  buildStandardEpubContainerXml,
  buildStandardEpubContentOpf,
  buildStandardEpubTocNcx,
} from './src/main/ets/epub/ReflowableBookUnpacker';
