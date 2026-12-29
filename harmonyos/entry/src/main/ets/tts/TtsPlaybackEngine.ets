import {
  TtsSkipRuleConfig,
  TtsVoiceOption,
  applyTtsSkipRules,
  createDefaultTtsSkipRuleConfig,
} from 'core_model';
import { setVolumeKeyTtsPlaying } from '../reader/HarmonyVolumeKeyController';

export const TTS_DEFAULT_MAX_CHUNK_CHARS: number = 400;
export const TTS_MIN_SPEED: number = 0.5;
export const TTS_MAX_SPEED: number = 2.0;
export const TTS_MIN_PITCH: number = 0.5;
export const TTS_MAX_PITCH: number = 2.0;

export type TtsPlaybackStatus = 'IDLE' | 'PLAYING' | 'PAUSED' | 'ERROR';

export interface TtsSentence {
  index: number;
  text: string;
  startCharOffset: number;
  endCharOffset: number;
}

export interface TtsChapterPayload {
  chapterIndex: number;
  chapterTitle: string;
  chapterText: string;
}

export interface TtsChapterProvider {
  loadChapter(chapterIndex: number): Promise<TtsChapterPayload | null>;
}

export interface TtsSpeechCallbacks {
  onStart(requestId: string): void;
  onComplete(requestId: string): void;
  onStop(requestId: string): void;
  onError(requestId: string, message: string): void;
}

export interface TtsSpeechAdapter {
  init(): Promise<void>;
  setCallbacks(callbacks: TtsSpeechCallbacks): void;
  speak(text: string, requestId: string, speed: number, pitch: number): Promise<void>;
  stop(): Promise<void>;
  shutdown(): Promise<void>;
  listVoices?(): Promise<TtsVoiceOption[]>;
  setVoice?(voiceId: string | null): Promise<boolean>;
}

export interface MediaSessionCommandCallbacks {
  onPlay(): void;
  onPause(): void;
  onStop(): void;
  onNext(): void;
  onPrevious(): void;
}

export interface MediaSessionAdapter {
  startSession(
    bookTitle: string,
    chapterTitle: string,
    author: string,
    callbacks: MediaSessionCommandCallbacks,
  ): Promise<void>;
  updateMetadata(bookTitle: string, chapterTitle: string, author: string): Promise<void>;
  updatePlaybackState(status: TtsPlaybackStatus, speed: number): Promise<void>;
  stopSession(): Promise<void>;
}

export interface TtsEngineSnapshot {
  status: TtsPlaybackStatus;
  bookId: string;
  bookTitle: string;
  bookAuthor: string;
  chapterIndex: number;
  chapterTitle: string;
  sentenceIndex: number;
  totalSentences: number;
  currentSentenceText: string;
  currentCharOffset: number;
  sentenceStartOffset?: number;
  sentenceEndOffset?: number;
  followReading?: boolean;
  backgroundPlaybackEnabled?: boolean;
  speed: number;
  pitch: number;
  selectedVoiceId?: string | null;
  errorMessage: string;
}

export type TtsStateListener = (snapshot: TtsEngineSnapshot) => void;
export type TtsProgressSyncListener = (chapterIndex: number, charOffset: number, anchorText: string) => void;

export function clampTtsSpeed(speed: number): number {
  const clamped = Math.max(TTS_MIN_SPEED, Math.min(TTS_MAX_SPEED, speed));
  return Math.round(clamped * 100) / 100;
}

export function clampTtsPitch(pitch: number): number {
  const clamped = Math.max(TTS_MIN_PITCH, Math.min(TTS_MAX_PITCH, pitch));
  return Math.round(clamped * 100) / 100;
}

function isSentenceDelimiter(ch: string): boolean {
  return (
    ch === '。' ||
    ch === '！' ||
    ch === '？' ||
    ch === '；' ||
    ch === '.' ||
    ch === '!' ||
    ch === '?' ||
    ch === ';' ||
    ch === '…' ||
    ch === '\n'
  );
}

function isClosingQuote(ch: string): boolean {
  return ch === '”' || ch === '’' || ch === '"' || ch === "'" || ch === '」' || ch === '』' || ch === '）' || ch === ')';
}

/**
 * Splits chapter text into speech-friendly sentences bounded by `maxChunkLength` (default 400 chars),
 * preserving exact `startCharOffset` and `endCharOffset` in the original chapter string.
 */
export class TtsSentenceSplitter {
  static split(chapterText: string, maxChunkLength: number = TTS_DEFAULT_MAX_CHUNK_CHARS): TtsSentence[] {
    const safeMax = Math.max(16, maxChunkLength);
    const result: TtsSentence[] = [];
    const len = chapterText.length;
    let pos = 0;

    while (pos < len) {
      // Skip leading whitespace/newlines
      while (pos < len && /\s/.test(chapterText.charAt(pos))) {
        pos++;
      }
      if (pos >= len) {
        break;
      }

      const start = pos;
      let end = pos;
      while (end < len && (end - start) < safeMax) {
        const ch = chapterText.charAt(end);
        end++;
        if (isSentenceDelimiter(ch)) {
          while (end < len && (end - start) < safeMax && isClosingQuote(chapterText.charAt(end))) {
            end++;
          }
          break;
        }
      }

      // Trim trailing whitespace from slice while keeping exact offsets
      let trimmedEnd = end;
      while (trimmedEnd > start && /\s/.test(chapterText.charAt(trimmedEnd - 1))) {
        trimmedEnd--;
      }

      if (trimmedEnd > start) {
        result.push({
          index: result.length,
          text: chapterText.substring(start, trimmedEnd),
          startCharOffset: start,
          endCharOffset: trimmedEnd,
        });
      }
      pos = end;
    }

    return result;
  }
}

class InternalSpeechCallbackBridge implements TtsSpeechCallbacks {
  private readonly engine: TtsPlaybackEngine;

  constructor(engine: TtsPlaybackEngine) {
    this.engine = engine;
  }

  onStart(requestId: string): void {
    this.engine.handleSpeechStart(requestId);
  }

  onComplete(requestId: string): void {
    this.engine.handleSpeechComplete(requestId);
  }

  onStop(requestId: string): void {
    this.engine.handleSpeechStop(requestId);
  }

  onError(requestId: string, message: string): void {
    this.engine.handleSpeechError(requestId, message);
  }
}

class InternalMediaCommandBridge implements MediaSessionCommandCallbacks {
  private readonly engine: TtsPlaybackEngine;

  constructor(engine: TtsPlaybackEngine) {
    this.engine = engine;
  }

  onPlay(): void {
    this.engine.resume();
  }

  onPause(): void {
    this.engine.pause();
  }

  onStop(): void {
    this.engine.stop();
  }

  onNext(): void {
    this.engine.nextChapter();
  }

  onPrevious(): void {
    this.engine.previousChapter();
  }
}

/**
 * Pure ArkTS TTS playback state machine decoupled from native HarmonyOS Kits.
 * Supports sentence-level pause/resume, speed/pitch clamping, automatic next-chapter
 * continuation, and bidirectional AVSession media center control.
 */
export class TtsPlaybackEngine {
  private readonly speechAdapter: TtsSpeechAdapter;
  private readonly mediaAdapter: MediaSessionAdapter;
  private readonly maxChunkLength: number;
  private chapterProvider: TtsChapterProvider | null = null;
  private stateListener: TtsStateListener | null = null;
  private progressListener: TtsProgressSyncListener | null = null;

  private status: TtsPlaybackStatus = 'IDLE';
  private bookId: string = '';
  private bookTitle: string = '';
  private bookAuthor: string = '';
  private chapterIndex: number = 0;
  private chapterTitle: string = '';
  private currentRawChapterText: string = '';
  private sentences: TtsSentence[] = [];
  private sentenceIndex: number = 0;
  private speed: number = 1.0;
  private pitch: number = 1.0;
  private errorMessage: string = '';
  private activeRequestId: string = '';
  private requestCounter: number = 0;
  private sessionGeneration: number = 0;
  private initialized: boolean = false;

  constructor(
    speechAdapter: TtsSpeechAdapter,
    mediaAdapter: MediaSessionAdapter,
    maxChunkLength: number = TTS_DEFAULT_MAX_CHUNK_CHARS,
  ) {
    this.speechAdapter = speechAdapter;
    this.mediaAdapter = mediaAdapter;
    this.maxChunkLength = maxChunkLength;
    this.speechAdapter.setCallbacks(new InternalSpeechCallbackBridge(this));
  }

  setChapterProvider(provider: TtsChapterProvider | null): void {
    this.chapterProvider = provider;
  }

  setStateListener(listener: TtsStateListener | null): void {
    this.stateListener = listener;
  }

  private followReading: boolean = true;
  private backgroundPlaybackEnabled: boolean = true;
  private chapterCompletedListener: ((completedChapterIndex: number) => void) | null = null;
  private textPreprocessor: ((bookId: string, bookTitle: string, rawText: string) => string) | null = null;
  private skipRuleConfig: TtsSkipRuleConfig = createDefaultTtsSkipRuleConfig();
  private selectedVoiceId: string | null = null;

  setProgressSyncListener(listener: TtsProgressSyncListener | null): void {
    this.progressListener = listener;
  }

  setTextPreprocessor(preprocessor: ((bookId: string, bookTitle: string, rawText: string) => string) | null): void {
    this.textPreprocessor = preprocessor;
  }

  getSkipRuleConfig(): TtsSkipRuleConfig {
    return this.skipRuleConfig;
  }

  setSkipRuleConfig(config: TtsSkipRuleConfig): void {
    this.skipRuleConfig = {
      skipBracketedNotes: config.skipBracketedNotes,
      skipUrlsAndEmails: config.skipUrlsAndEmails,
      skipSymbolOnlyLines: config.skipSymbolOnlyLines,
      customSkipPatterns: config.customSkipPatterns.slice(),
    };
    if (this.currentRawChapterText.length > 0 && (this.status === 'PLAYING' || this.status === 'PAUSED')) {
      const prevOffset = (this.sentenceIndex >= 0 && this.sentenceIndex < this.sentences.length)
        ? this.sentences[this.sentenceIndex].startCharOffset
        : 0;
      const rebuilt = this.buildAlignedSentences(this.currentRawChapterText);
      if (rebuilt.length > 0) {
        this.sentences = rebuilt;
        this.sentenceIndex = this.findSentenceIndexForOffset(prevOffset);
        this.emitState();
        if (this.status === 'PLAYING') {
          this.sessionGeneration++;
          this.activeRequestId = '';
          this.speechAdapter.stop().then(() => {
            void this.speakCurrentSentence();
          }).catch(() => {});
        }
      }
    }
  }

  async listAvailableVoices(): Promise<TtsVoiceOption[]> {
    try {
      if (!this.initialized) {
        await this.speechAdapter.init();
        this.initialized = true;
        if (this.selectedVoiceId !== null && this.speechAdapter.setVoice !== undefined) {
          await this.speechAdapter.setVoice(this.selectedVoiceId);
        }
      }
      if (this.speechAdapter.listVoices !== undefined) {
        return await this.speechAdapter.listVoices();
      }
      return [];
    } catch (_err) {
      return [];
    }
  }

  async setVoiceId(voiceId: string | null): Promise<boolean> {
    const normalized = voiceId !== null && voiceId.trim().length > 0 ? voiceId.trim() : null;
    const wasPlaying = this.status === 'PLAYING';
    this.selectedVoiceId = normalized;
    this.emitState();
    if (!this.initialized) {
      return true;
    }
    if (wasPlaying) {
      this.sessionGeneration++;
      this.activeRequestId = '';
      await this.speechAdapter.stop();
    }
    let applied = normalized === null;
    if (this.speechAdapter.setVoice !== undefined) {
      try {
        applied = await this.speechAdapter.setVoice(normalized);
      } catch (_err) {
        applied = false;
      }
    }
    if (!applied && normalized !== null) {
      this.selectedVoiceId = null;
      this.emitState();
    }
    if (wasPlaying) {
      await this.speakCurrentSentence();
    }
    return applied || normalized === null;
  }

  async previewVoice(voiceId: string | null, sampleText: string = '境阅听书音色试听，祝您阅读愉快。'): Promise<boolean> {
    const ok = await this.setVoiceId(voiceId);
    if (!ok && voiceId !== null && voiceId.trim().length > 0) {
      return false;
    }
    if (this.status === 'PLAYING') {
      return true;
    }
    try {
      if (!this.initialized) {
        await this.speechAdapter.init();
        this.initialized = true;
        if (this.selectedVoiceId !== null && this.speechAdapter.setVoice !== undefined) {
          await this.speechAdapter.setVoice(this.selectedVoiceId);
        }
      }
      await this.speechAdapter.stop();
      const previewReqId = `omnittspreview${++this.requestCounter}`;
      await this.speechAdapter.speak(sampleText, previewReqId, this.speed, this.pitch);
      return true;
    } catch (_err) {
      return false;
    }
  }

  private buildAlignedSentences(rawChapterText: string): TtsSentence[] {
    const prepared = this.prepareTtsText(rawChapterText);
    const rawSentences = TtsSentenceSplitter.split(prepared, this.maxChunkLength);
    if (rawSentences.length === 0 || rawChapterText.length === 0) {
      return rawSentences;
    }

    // Build paragraph segments matching TxtPaginator's exact offset coordinate space:
    // - Leading spaces/tabs/ideographic spaces are skipped for paraStart.
    // - Internal [[OMNI_...]] / [[/OMNI_...]] markers are stripped for visible text matching,
    //   while line startCharOffset in TxtPaginator stays at paraStart + localOffsetInCleanText.
    const paraStarts: number[] = [];
    const paraEnds: number[] = [];
    const paraCleans: string[] = [];
    const rawLen = rawChapterText.length;
    let pCursor = 0;
    while (pCursor < rawLen) {
      const nlIdx = rawChapterText.indexOf('\n', pCursor);
      const pEnd = nlIdx === -1 ? rawLen : nlIdx;
      const nextPCursor = nlIdx === -1 ? rawLen : nlIdx + 1;
      let pStart = pCursor;
      while (
        pStart < pEnd &&
        (rawChapterText.charAt(pStart) === ' ' ||
          rawChapterText.charAt(pStart) === '\t' ||
          rawChapterText.charAt(pStart) === '\u3000')
      ) {
        pStart += 1;
      }
      if (pStart < pEnd) {
        const slice = rawChapterText.substring(pStart, pEnd);
        const clean = slice.replace(/\[\[\/?OMNI_[A-Z0-9_]+(?::[^\]]*)?\]\]/g, '');
        if (clean.length > 0) {
          paraStarts.push(pStart);
          paraEnds.push(pEnd);
          paraCleans.push(clean);
        }
      }
      pCursor = nextPCursor;
    }

    const aligned: TtsSentence[] = [];
    let paraIdx = 0;
    let charInPara = 0;
    let fallbackCursor = 0;

    for (let i = 0; i < rawSentences.length; i++) {
      const s = rawSentences[i];
      const txt = s.text.trim();
      if (txt.length === 0) {
        continue;
      }

      // Build candidate head anchors from longest to shortest for resilient matching
      const headCandidates: string[] = [];
      if (txt.length >= 16) {
        headCandidates.push(txt.substring(0, 16));
      }
      if (txt.length >= 8) {
        headCandidates.push(txt.substring(0, 8));
      }
      if (txt.length >= 4) {
        headCandidates.push(txt.substring(0, 4));
      }
      if (headCandidates.length === 0 || headCandidates[headCandidates.length - 1] !== txt) {
        headCandidates.push(txt);
      }

      const maxParaLookahead = txt.length <= 4 ? 3 : 12;
      let matchedPara = -1;
      let matchedLocalStart = -1;
      const searchEndPara = Math.min(paraCleans.length, paraIdx + maxParaLookahead);

      for (let c = 0; c < headCandidates.length && matchedPara < 0; c++) {
        const anchor = headCandidates[c];
        for (let p = paraIdx; p < searchEndPara; p++) {
          const startFrom = p === paraIdx ? charInPara : 0;
          const idx = paraCleans[p].indexOf(anchor, startFrom);
          if (idx >= 0) {
            matchedPara = p;
            matchedLocalStart = idx;
            break;
          }
        }
      }

      // Broader forward search for longer sentences if a whole paragraph was skipped
      if (matchedPara < 0 && txt.length >= 6) {
        const primaryAnchor = headCandidates[0];
        for (let p = searchEndPara; p < paraCleans.length; p++) {
          const idx = paraCleans[p].indexOf(primaryAnchor);
          if (idx >= 0) {
            matchedPara = p;
            matchedLocalStart = idx;
            break;
          }
        }
      }

      let mappedStart: number;
      let mappedEnd: number;
      if (matchedPara >= 0) {
        const clean = paraCleans[matchedPara];
        const pStart = paraStarts[matchedPara];
        const pEnd = paraEnds[matchedPara];

        let localEnd = Math.min(clean.length, matchedLocalStart + txt.length);
        // Refine end with tail anchor within the same paragraph (handles skipped inline parentheses)
        const tailLen = txt.length >= 8 ? 8 : (txt.length >= 4 ? 4 : txt.length);
        const tailAnchor = txt.substring(txt.length - tailLen);
        const searchTailFrom = Math.min(clean.length, matchedLocalStart + Math.max(0, txt.length - tailLen));
        let foundTail = clean.indexOf(tailAnchor, searchTailFrom);
        if (foundTail < 0) {
          foundTail = clean.indexOf(tailAnchor, matchedLocalStart);
        }
        if (foundTail >= matchedLocalStart && foundTail - matchedLocalStart <= txt.length + 120) {
          localEnd = Math.min(clean.length, foundTail + tailAnchor.length);
        }

        mappedStart = pStart + matchedLocalStart;
        mappedEnd = localEnd >= clean.length ? pEnd : Math.min(pEnd, pStart + localEnd);
        paraIdx = matchedPara;
        charInPara = localEnd;
        if (charInPara >= clean.length && paraIdx + 1 < paraCleans.length) {
          paraIdx += 1;
          charInPara = 0;
        }
        fallbackCursor = Math.min(rawLen, mappedEnd);
      } else {
        const ratio = prepared.length > 0 ? s.startCharOffset / prepared.length : 0;
        mappedStart = Math.max(fallbackCursor, Math.min(rawLen, Math.floor(ratio * rawLen)));
        mappedEnd = Math.min(rawLen, mappedStart + txt.length);
        fallbackCursor = mappedEnd;
      }

      aligned.push({
        index: aligned.length,
        text: s.text,
        startCharOffset: mappedStart,
        endCharOffset: mappedEnd,
      });
    }
    return aligned;
  }

  private prepareTtsText(rawText: string): string {
    const stripped = rawText.replace(/\[\[\/?OMNI_[A-Z0-9_]+(?::[^\]]*)?\]\]/g, '');
    const afterReplace = this.textPreprocessor !== null
      ? this.textPreprocessor(this.bookId, this.bookTitle, stripped).replace(/\[\[\/?OMNI_[A-Z0-9_]+(?::[^\]]*)?\]\]/g, '')
      : stripped;
    return applyTtsSkipRules(afterReplace, this.skipRuleConfig);
  }

  setChapterCompletedListener(listener: ((completedChapterIndex: number) => void) | null): void {
    this.chapterCompletedListener = listener;
  }

  setFollowReading(enabled: boolean): void {
    if (this.followReading !== enabled) {
      this.followReading = enabled;
      this.emitState();
    }
  }

  setBackgroundPlaybackEnabled(enabled: boolean): void {
    if (this.backgroundPlaybackEnabled !== enabled) {
      this.backgroundPlaybackEnabled = enabled;
      this.emitState();
    }
  }

  getSnapshot(): TtsEngineSnapshot {
    const current = (this.sentenceIndex >= 0 && this.sentenceIndex < this.sentences.length)
      ? this.sentences[this.sentenceIndex]
      : null;
    return {
      status: this.status,
      bookId: this.bookId,
      bookTitle: this.bookTitle,
      bookAuthor: this.bookAuthor,
      chapterIndex: this.chapterIndex,
      chapterTitle: this.chapterTitle,
      sentenceIndex: this.sentenceIndex,
      totalSentences: this.sentences.length,
      currentSentenceText: current !== null ? current.text : '',
      currentCharOffset: current !== null ? current.startCharOffset : 0,
      sentenceStartOffset: current !== null ? current.startCharOffset : 0,
      sentenceEndOffset: current !== null ? current.endCharOffset : 0,
      followReading: this.followReading,
      backgroundPlaybackEnabled: this.backgroundPlaybackEnabled,
      speed: this.speed,
      pitch: this.pitch,
      selectedVoiceId: this.selectedVoiceId,
      errorMessage: this.errorMessage,
    };
  }

  setSpeed(speed: number): void {
    this.speed = clampTtsSpeed(speed);
    this.mediaAdapter.updatePlaybackState(this.status, this.speed);
    this.emitState();
  }

  setPitch(pitch: number): void {
    const clamped = clampTtsPitch(pitch);
    const changed = clamped !== this.pitch;
    this.pitch = clamped;
    this.emitState();
    if (changed && this.status === 'PLAYING') {
      this.sessionGeneration++;
      this.activeRequestId = '';
      this.speechAdapter.stop().then(() => {
        void this.speakCurrentSentence();
      }).catch(() => {});
    }
  }

  async startChapter(
    bookId: string,
    bookTitle: string,
    bookAuthor: string,
    chapterIndex: number,
    chapterTitle: string,
    chapterText: string,
    startCharOffset: number = 0,
  ): Promise<void> {
    if (!this.initialized) {
      try {
        await this.speechAdapter.init();
        this.initialized = true;
      } catch (err) {
        const msg = err instanceof Error ? err.message : '系统语音引擎初始化失败';
        this.activeRequestId = '';
        this.status = 'ERROR';
        this.errorMessage = msg;
        await this.mediaAdapter.updatePlaybackState('ERROR', this.speed);
        await this.mediaAdapter.stopSession();
        this.emitState();
        return;
      }
      if (this.selectedVoiceId !== null && this.speechAdapter.setVoice !== undefined) {
        try {
          const ok = await this.speechAdapter.setVoice(this.selectedVoiceId);
          if (!ok) {
            this.selectedVoiceId = null;
          }
        } catch (_err) {
          this.selectedVoiceId = null;
        }
      }
    }
    this.bookId = bookId;
    this.bookTitle = bookTitle;
    this.bookAuthor = bookAuthor;
    this.chapterIndex = chapterIndex;
    this.chapterTitle = chapterTitle;
    this.errorMessage = '';
    this.currentRawChapterText = chapterText;
    this.sentences = this.buildAlignedSentences(chapterText);

    if (this.sentences.length === 0) {
      this.sentenceIndex = 0;
      this.status = 'IDLE';
      this.emitState();
      return;
    }

    this.sentenceIndex = this.findSentenceIndexForOffset(startCharOffset);
    await this.mediaAdapter.startSession(
      bookTitle,
      chapterTitle,
      bookAuthor,
      new InternalMediaCommandBridge(this),
    );
    await this.speakCurrentSentence();
  }

  async pause(): Promise<void> {
    if (this.status !== 'PLAYING') {
      return;
    }
    this.activeRequestId = '';
    this.status = 'PAUSED';
    await this.speechAdapter.stop();
    await this.mediaAdapter.updatePlaybackState('PAUSED', this.speed);
    this.emitState();
  }

  async resume(): Promise<void> {
    if (this.status !== 'PAUSED' || this.sentences.length === 0) {
      return;
    }
    await this.speakCurrentSentence();
  }

  async togglePlayPause(): Promise<void> {
    if (this.status === 'PLAYING') {
      await this.pause();
    } else if (this.status === 'PAUSED') {
      await this.resume();
    }
  }

  async nextSentence(): Promise<void> {
    if (this.sentences.length === 0) {
      return;
    }
    if (this.sentenceIndex + 1 < this.sentences.length) {
      const gen = ++this.sessionGeneration;
      this.activeRequestId = '';
      this.sentenceIndex++;
      await this.speechAdapter.stop();
      if (gen !== this.sessionGeneration) {
        return;
      }
      await this.speakCurrentSentence(gen);
    } else {
      await this.nextChapter();
    }
  }

  async previousSentence(): Promise<void> {
    if (this.sentences.length === 0) {
      return;
    }
    if (this.sentenceIndex > 0) {
      const gen = ++this.sessionGeneration;
      this.activeRequestId = '';
      this.sentenceIndex--;
      await this.speechAdapter.stop();
      if (gen !== this.sessionGeneration) {
        return;
      }
      await this.speakCurrentSentence(gen);
    } else {
      await this.previousChapter();
    }
  }

  async nextChapter(): Promise<boolean> {
    if (this.chapterProvider === null) {
      await this.stop();
      return false;
    }
    const gen = ++this.sessionGeneration;
    this.activeRequestId = '';
    const next = await this.chapterProvider.loadChapter(this.chapterIndex + 1);
    if (gen !== this.sessionGeneration) {
      return false;
    }
    if (next === null) {
      await this.stop();
      return false;
    }
    await this.speechAdapter.stop();
    if (gen !== this.sessionGeneration) {
      return false;
    }
    this.chapterIndex = next.chapterIndex;
    this.chapterTitle = next.chapterTitle;
    this.currentRawChapterText = next.chapterText;
    this.sentences = this.buildAlignedSentences(next.chapterText);
    this.sentenceIndex = 0;
    await this.mediaAdapter.updateMetadata(this.bookTitle, this.chapterTitle, this.bookAuthor);
    if (gen !== this.sessionGeneration) {
      return false;
    }
    if (this.sentences.length === 0) {
      await this.stop();
      return false;
    }
    await this.speakCurrentSentence();
    return true;
  }

  async previousChapter(): Promise<boolean> {
    if (this.chapterProvider === null || this.chapterIndex <= 0) {
      return false;
    }
    const gen = ++this.sessionGeneration;
    this.activeRequestId = '';
    const prev = await this.chapterProvider.loadChapter(this.chapterIndex - 1);
    if (gen !== this.sessionGeneration || prev === null) {
      return false;
    }
    await this.speechAdapter.stop();
    if (gen !== this.sessionGeneration) {
      return false;
    }
    this.chapterIndex = prev.chapterIndex;
    this.chapterTitle = prev.chapterTitle;
    this.currentRawChapterText = prev.chapterText;
    this.sentences = this.buildAlignedSentences(prev.chapterText);
    this.sentenceIndex = 0;
    await this.mediaAdapter.updateMetadata(this.bookTitle, this.chapterTitle, this.bookAuthor);
    if (gen !== this.sessionGeneration) {
      return false;
    }
    if (this.sentences.length === 0) {
      await this.stop();
      return false;
    }
    await this.speakCurrentSentence();
    return true;
  }

  async stop(): Promise<void> {
    this.sessionGeneration++;
    this.activeRequestId = '';
    this.status = 'IDLE';
    await this.speechAdapter.stop();
    await this.mediaAdapter.updatePlaybackState('IDLE', this.speed);
    await this.mediaAdapter.stopSession();
    this.emitState();
  }

  async shutdown(): Promise<void> {
    await this.stop();
    if (this.initialized) {
      await this.speechAdapter.shutdown();
      this.initialized = false;
    }
  }

  handleSpeechStart(requestId: string): void {
    if (requestId !== this.activeRequestId) {
      return;
    }
    this.status = 'PLAYING';
    this.emitState();
  }

  handleSpeechComplete(requestId: string): void {
    if (requestId !== this.activeRequestId || this.status !== 'PLAYING') {
      return;
    }
    if (this.sentenceIndex + 1 < this.sentences.length) {
      this.sentenceIndex++;
      this.speakCurrentSentence();
    } else {
      if (this.chapterCompletedListener !== null) {
        this.chapterCompletedListener(this.chapterIndex);
      }
      if (this.status === 'PLAYING') {
        this.nextChapter();
      }
    }
  }

  handleSpeechStop(requestId: string): void {
    if (requestId !== this.activeRequestId) {
      return;
    }
    this.activeRequestId = '';
  }

  handleSpeechError(requestId: string, message: string): void {
    if (requestId !== this.activeRequestId) {
      return;
    }
    this.activeRequestId = '';
    this.status = 'ERROR';
    this.errorMessage = message;
    this.mediaAdapter.updatePlaybackState('ERROR', this.speed).catch(() => {});
    this.mediaAdapter.stopSession().catch(() => {});
    this.emitState();
  }

  private findSentenceIndexForOffset(charOffset: number): number {
    for (let i = 0; i < this.sentences.length; i++) {
      if (charOffset <= this.sentences[i].endCharOffset) {
        return i;
      }
    }
    return 0;
  }

  private async speakCurrentSentence(expectedGen: number = this.sessionGeneration): Promise<void> {
    if (expectedGen !== this.sessionGeneration) {
      return;
    }
    if (this.sentenceIndex < 0 || this.sentenceIndex >= this.sentences.length) {
      return;
    }
    const sentence = this.sentences[this.sentenceIndex];
    this.requestCounter++;
    const reqId = `omnitts${this.requestCounter}`;
    this.activeRequestId = reqId;
    this.status = 'PLAYING';
    this.errorMessage = '';

    if (this.progressListener !== null) {
      this.progressListener(
        this.chapterIndex,
        sentence.startCharOffset,
        sentence.text.substring(0, 24),
      );
    }

    await this.mediaAdapter.updatePlaybackState('PLAYING', this.speed);
    if (expectedGen !== this.sessionGeneration || reqId !== this.activeRequestId) {
      return;
    }
    this.emitState();

    try {
      await this.speechAdapter.speak(sentence.text, reqId, this.speed, this.pitch);
    } catch (err) {
      if (expectedGen !== this.sessionGeneration || reqId !== this.activeRequestId) {
        return;
      }
      const msg = err instanceof Error ? err.message : 'TTS 朗读失败';
      this.handleSpeechError(reqId, msg);
    }
  }

  private emitState(): void {
    setVolumeKeyTtsPlaying(this.status === 'PLAYING');
    if (this.stateListener !== null) {
      this.stateListener(this.getSnapshot());
    }
  }
}
