import { fileIo } from '@kit.CoreFileKit';
import {
  CacheFileSystemAdapter,
  EpubFootnoteEntry,
  extractFootnotesFromHtml,
} from 'core_model';
import {
  EpubPackage,
  ExternalChapterSource,
  extractEpubPlainText,
  extractEpubStructuredText,
} from 'engine_reader';
import { TtsChapterPayload, TtsChapterProvider } from '../tts/TtsPlaybackEngine';

export const EPUB_HILOG_DOMAIN: number = 0x0001;
export const EPUB_HILOG_TAG: string = 'OmniEpubHost';

export function computeHarmonyDirectorySize(dirPath: string): number {
  let total = 0;
  try {
    const entries: string[] = fileIo.listFileSync(dirPath);
    for (let i = 0; i < entries.length; i++) {
      const fullPath = `${dirPath}/${entries[i]}`;
      try {
        const st = fileIo.statSync(fullPath);
        if (st.isDirectory()) {
          total += computeHarmonyDirectorySize(fullPath);
        } else {
          total += st.size;
        }
      } catch {
        // Ignore inaccessible entry
      }
    }
  } catch {
    // Ignore missing dir
  }
  return total;
}

export class HarmonyDirCacheFileSystem implements CacheFileSystemAdapter {
  private readonly rootDir: string;

  constructor(rootDir: string) {
    this.rootDir = rootDir;
  }

  deleteEntry(key: string): boolean {
    const target = `${this.rootDir}/${key}`;
    try {
      if (fileIo.accessSync(target)) {
        fileIo.rmdirSync(target);
      }
      return true;
    } catch {
      return false;
    }
  }
}

export interface EpubTouchSample {
  x: number;
  y: number;
  timeMs: number;
}

export function findExtractedFileCaseInsensitive(rootDir: string, relPath: string): string | null {
  const clean = relPath.replace(/^\/+/, '');
  if (clean.length === 0) {
    return null;
  }
  const direct = `${rootDir}/${clean}`;
  try {
    if (fileIo.accessSync(direct) && fileIo.statSync(direct).isFile()) {
      return direct;
    }
  } catch {
    // Fallback to case-insensitive segment walk
  }
  const segments = clean.split('/');
  let current = rootDir;
  for (let i = 0; i < segments.length; i++) {
    const seg = segments[i];
    if (seg.length === 0 || seg === '.' || seg === '..') {
      continue;
    }
    const candidate = `${current}/${seg}`;
    try {
      if (fileIo.accessSync(candidate)) {
        current = candidate;
        continue;
      }
    } catch {
      // Fall through to directory listing
    }
    try {
      const entries: string[] = fileIo.listFileSync(current);
      const lowerSeg = seg.toLowerCase();
      let matched: string | null = null;
      for (let j = 0; j < entries.length; j++) {
        if (entries[j].toLowerCase() === lowerSeg) {
          matched = entries[j];
          break;
        }
      }
      if (matched === null) {
        return null;
      }
      current = `${current}/${matched}`;
    } catch {
      return null;
    }
  }
  try {
    return fileIo.statSync(current).isFile() ? current : null;
  } catch {
    return null;
  }
}

export function loadEpubChapterFootnotes(
  extractedDir: string,
  pkg: EpubPackage | null,
  chapterIndex: number,
): EpubFootnoteEntry[] {
  if (pkg === null || extractedDir.length === 0 || chapterIndex < 0 || chapterIndex >= pkg.spine.length) {
    return [];
  }
  const href = pkg.spine[chapterIndex].href;
  const diskPath = findExtractedFileCaseInsensitive(extractedDir, href);
  if (diskPath === null) {
    return [];
  }
  try {
    const rawHtml = fileIo.readTextSync(diskPath);
    return extractFootnotesFromHtml(rawHtml, chapterIndex);
  } catch {
    return [];
  }
}

export class EpubStructuredChapterSource implements ExternalChapterSource {
  private readonly extractedDir: string;
  private readonly pkg: EpubPackage;
  private readonly spineTitles: string[];

  constructor(extractedDir: string, pkg: EpubPackage, spineTitles: string[]) {
    this.extractedDir = extractedDir;
    this.pkg = pkg;
    this.spineTitles = spineTitles;
  }

  async loadChapterContent(chapterIndex: number): Promise<string> {
    if (chapterIndex < 0 || chapterIndex >= this.pkg.spine.length) {
      return '';
    }
    const fallbackTitle =
      chapterIndex < this.spineTitles.length ? this.spineTitles[chapterIndex] : `第 ${chapterIndex + 1} 节`;
    const href = this.pkg.spine[chapterIndex].href;
    const diskPath = findExtractedFileCaseInsensitive(this.extractedDir, href);
    if (diskPath === null) {
      return fallbackTitle;
    }
    try {
      const rawHtml = fileIo.readTextSync(diskPath);
      const extracted = extractEpubStructuredText(rawHtml, href);
      return extracted.trim().length > 0 ? extracted : fallbackTitle;
    } catch {
      return fallbackTitle;
    }
  }
}

export class EpubExtractedTtsChapterProvider implements TtsChapterProvider {
  private readonly extractedDir: string;
  private readonly pkg: EpubPackage | null;

  constructor(extractedDir: string, pkg: EpubPackage | null) {
    this.extractedDir = extractedDir;
    this.pkg = pkg;
  }

  async loadChapter(chapterIndex: number): Promise<TtsChapterPayload | null> {
    if (this.pkg === null || this.extractedDir.length === 0) {
      return null;
    }
    if (chapterIndex < 0 || chapterIndex >= this.pkg.spine.length) {
      return null;
    }
    const spineItem = this.pkg.spine[chapterIndex];
    const diskPath = findExtractedFileCaseInsensitive(this.extractedDir, spineItem.href);
    let title = `第 ${chapterIndex + 1} 章`;
    for (let i = 0; i < this.pkg.toc.length; i++) {
      if (this.pkg.toc[i].spineIndex === chapterIndex) {
        title = this.pkg.toc[i].title;
        break;
      }
    }
    if (diskPath === null) {
      return { chapterIndex, chapterTitle: title, chapterText: title };
    }
    try {
      const raw = fileIo.readTextSync(diskPath);
      const text = extractEpubPlainText(raw);
      return {
        chapterIndex,
        chapterTitle: title,
        chapterText: text.length > 0 ? text : title,
      };
    } catch {
      return { chapterIndex, chapterTitle: title, chapterText: title };
    }
  }
}
