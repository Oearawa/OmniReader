import {
  CustomFontRecord,
  Locator,
  ReaderPageTurnMode,
} from 'core_model';
import {
  ChapterIndex,
  TxtReaderEngine,
} from 'engine_reader';
import { TtsChapterPayload, TtsChapterProvider } from '../tts/TtsPlaybackEngine';
import { ReaderHudPageTurnOption, ReaderHudTocItem } from './WeReadReaderHud';

export class TxtEngineTtsChapterProvider implements TtsChapterProvider {
  private readonly engine: TxtReaderEngine;

  constructor(engine: TxtReaderEngine) {
    this.engine = engine;
  }

  async loadChapter(chapterIndex: number): Promise<TtsChapterPayload | null> {
    const state = this.engine.getState();
    if (chapterIndex < 0 || chapterIndex >= state.chapters.length) {
      return null;
    }
    await this.engine.goToChapter(chapterIndex, 0, null);
    const updated = this.engine.getState();
    return {
      chapterIndex: updated.currentChapterIndex,
      chapterTitle: updated.currentChapterTitle,
      chapterText: updated.currentChapterText,
    };
  }
}

export function resolveActiveCustomFontPath(
  fontFamily: string,
  customFonts: CustomFontRecord[],
): string {
  if (!fontFamily.startsWith('custom:')) {
    return '';
  }
  const targetId = fontFamily.substring(7);
  for (let i = 0; i < customFonts.length; i++) {
    const cf = customFonts[i];
    if (cf.fontId === targetId && cf.filePath.length > 0) {
      return cf.filePath;
    }
  }
  return '';
}

export function buildTxtTocItems(
  chapters: ChapterIndex[],
  currentChapterIndex: number,
  _isWebBook: boolean = false,
  _cachedChapterIndices: Set<number> = new Set<number>(),
): ReaderHudTocItem[] {
  const out: ReaderHudTocItem[] = [];
  for (let i = 0; i < chapters.length; i++) {
    const ch = chapters[i];
    out.push({
      id: `${ch.chapterIndex}`,
      title: ch.title,
      isCurrent: ch.chapterIndex === currentChapterIndex,
      isCached: false,
      isVolume: false,
    });
  }
  return out;
}

export function getPageTurnModeLabel(pageTurnMode: ReaderPageTurnMode): string {
  if (pageTurnMode === 'simulation') {
    return '仿真';
  }
  if (pageTurnMode === 'scroll') {
    return '滚动';
  }
  if (pageTurnMode === 'none') {
    return '无动画';
  }
  return '平移';
}

export function buildTxtPageTurnOptions(pageTurnMode: ReaderPageTurnMode): ReaderHudPageTurnOption[] {
  return [
    { wireValue: 'slide', label: '平移', selected: pageTurnMode === 'slide' },
    { wireValue: 'simulation', label: '仿真', selected: pageTurnMode === 'simulation' },
    { wireValue: 'scroll', label: '滚动', selected: pageTurnMode === 'scroll' },
    { wireValue: 'none', label: '无动画', selected: pageTurnMode === 'none' },
  ];
}

export function computeTxtProgressRatio(
  isWebBook: boolean,
  chaptersCount: number,
  currentChapterIndex: number,
  locator: Locator | null,
): number {
  if (isWebBook) {
    if (chaptersCount <= 1) {
      return 0;
    }
    return Math.max(0, Math.min(1, currentChapterIndex / Math.max(1, chaptersCount - 1)));
  }
  if (locator !== null) {
    return locator.progressRatio;
  }
  if (chaptersCount <= 1) {
    return 0;
  }
  return Math.max(0, Math.min(1, currentChapterIndex / Math.max(1, chaptersCount - 1)));
}
