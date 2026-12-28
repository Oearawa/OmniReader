import {
  Book,
  Locator,
  ReaderDualColumnMode,
  ReaderPageTurnMode,
  ReaderSettings,
  sanitizeReaderSettings,
  validateCustomChapterRegex,
} from 'core_model';
import {
  DEFAULT_TXT_CHAPTER_RULES,
  TxtChapterRules,
  buildTxtChapterRulesWithCustomPattern,
} from 'engine_reader';

export function resolveEffectiveTxtChapterRules(book: Book): TxtChapterRules {
  const validPattern = validateCustomChapterRegex(book.chapterRegexOverride);
  if (validPattern === null) {
    return DEFAULT_TXT_CHAPTER_RULES;
  }
  return buildTxtChapterRulesWithCustomPattern(validPattern, DEFAULT_TXT_CHAPTER_RULES);
}

export function buildSanitizedTxtReaderSettings(
  base: ReaderSettings,
  theme: string,
  fontSizeSp: number,
  lineHeightMultiplier: number,
  paragraphSpacingDp: number,
  horizontalMarginDp: number,
  paragraphSpacingEm: number,
  firstLineIndent: boolean,
  fontFamily: string,
  pageTurnMode: ReaderPageTurnMode,
  dualColumnMode: ReaderDualColumnMode,
  autoTurnIntervalSecOverride?: number,
  volumeKeyTurnOverride?: boolean,
  volumeKeyInvertOverride?: boolean,
): ReaderSettings {
  return sanitizeReaderSettings({
    schemaVersion: base.schemaVersion,
    theme,
    fontSizeSp,
    lineHeightMultiplier,
    letterSpacingEm: base.letterSpacingEm,
    paragraphSpacingDp,
    horizontalMarginDp,
    paragraphSpacingEm,
    firstLineIndent,
    typographyMode: base.typographyMode,
    fontFamily,
    pageTurnMode,
    dualColumnMode,
    darkMode: base.darkMode,
    keepScreenOn: base.keepScreenOn,
    volumeKeyTurn: volumeKeyTurnOverride !== undefined ? volumeKeyTurnOverride : base.volumeKeyTurn,
    volumeKeyInvert: volumeKeyInvertOverride !== undefined ? volumeKeyInvertOverride : base.volumeKeyInvert,
    leftTapNextPage: base.leftTapNextPage,
    preloadChapterCount: base.preloadChapterCount,
    ttsSpeechRate: base.ttsSpeechRate,
    chineseConversionMode: base.chineseConversionMode,
    tapZonePreset: base.tapZonePreset,
    nineGridTapActions: base.nineGridTapActions,
    autoTurnIntervalSec: autoTurnIntervalSecOverride !== undefined
      ? autoTurnIntervalSecOverride
      : base.autoTurnIntervalSec,
    featureModules: base.featureModules,
    updatedAt: Date.now(),
  });
}

export function buildBookWithCharsetOverride(
  book: Book,
  nextCharset: string | null,
  totalChapters: number,
  currentLocator: Locator | null,
): Book {
  return {
    bookId: book.bookId,
    format: book.format,
    title: book.title,
    author: book.author,
    coverUri: book.coverUri,
    sourceType: book.sourceType,
    localPath: book.localPath,
    fileSize: book.fileSize,
    partialHash: book.partialHash,
    charset: nextCharset ?? null,
    bookUrl: book.bookUrl,
    totalChapters,
    addedAt: book.addedAt,
    lastReadAt: book.lastReadAt,
    progressRatio: currentLocator?.progressRatio ?? book.progressRatio,
    currentLocator: currentLocator ?? book.currentLocator,
    groupName: book.groupName,
    inBookshelf: book.inBookshelf,
    isPinned: book.isPinned,
    chapterRegexOverride: book.chapterRegexOverride,
  };
}
