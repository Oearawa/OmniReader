export type TtsSleepTimerMode = 'off' | 'minutes_15' | 'minutes_30' | 'minutes_60' | 'end_of_chapter';

export interface TtsSleepTimerState {
  mode: TtsSleepTimerMode;
  remainingSec: number;
  targetEndMs: number;
  stopAfterChapterIndex: number;
}

export interface TtsSleepTimerTickResult {
  state: TtsSleepTimerState;
  shouldPause: boolean;
}

export interface PageCharRange {
  pageIndex: number;
  startCharOffset: number;
  endCharOffset: number;
}

export interface SentencePageLocation {
  pageIndex: number;
  highlightStart: number;
  highlightEnd: number;
}

export function createOffSleepTimerState(): TtsSleepTimerState {
  return { mode: 'off', remainingSec: 0, targetEndMs: 0, stopAfterChapterIndex: -1 };
}

export function getSleepTimerModeMinutes(mode: TtsSleepTimerMode): number {
  if (mode === 'minutes_15') return 15;
  if (mode === 'minutes_30') return 30;
  if (mode === 'minutes_60') return 60;
  return 0;
}

export function getSleepTimerModeLabel(mode: TtsSleepTimerMode): string {
  if (mode === 'minutes_15') return '15 分钟';
  if (mode === 'minutes_30') return '30 分钟';
  if (mode === 'minutes_60') return '60 分钟';
  if (mode === 'end_of_chapter') return '读完本章';
  return '关闭';
}

export function formatSleepTimerShortLabel(state: TtsSleepTimerState): string {
  if (state.mode === 'off') return '定时';
  if (state.mode === 'end_of_chapter') return '本章末停';
  const sec = Math.max(0, state.remainingSec);
  const mm = Math.floor(sec / 60);
  const ss = sec % 60;
  const mmStr = mm < 10 ? `0${mm}` : `${mm}`;
  const ssStr = ss < 10 ? `0${ss}` : `${ss}`;
  return `${mmStr}:${ssStr}`;
}

export function tickSleepTimer(
  state: TtsSleepTimerState,
  nowMs: number,
  currentChapterIndex: number,
  chapterJustCompleted: boolean = false,
): TtsSleepTimerTickResult {
  if (state.mode === 'off') {
    return { state: createOffSleepTimerState(), shouldPause: false };
  }
  if (state.mode === 'end_of_chapter') {
    const targetCh = state.stopAfterChapterIndex;
    if (chapterJustCompleted && (targetCh < 0 || currentChapterIndex >= targetCh)) {
      return { state: createOffSleepTimerState(), shouldPause: true };
    }
    return { state, shouldPause: false };
  }
  const remainingMs = Math.max(0, state.targetEndMs - nowMs);
  if (remainingMs <= 0) {
    return { state: createOffSleepTimerState(), shouldPause: true };
  }
  return {
    state: {
      mode: state.mode,
      remainingSec: Math.ceil(remainingMs / 1000),
      targetEndMs: state.targetEndMs,
      stopAfterChapterIndex: -1,
    },
    shouldPause: false,
  };
}

export function locateSentenceOnPages(
  pageRanges: PageCharRange[],
  sentenceStart: number,
  sentenceEnd: number,
): SentencePageLocation {
  if (pageRanges.length === 0) {
    return { pageIndex: 0, highlightStart: 0, highlightEnd: 0 };
  }
  const sStart = Math.max(0, sentenceStart);
  const sEnd = Math.max(sStart, sentenceEnd);
  for (let i = 0; i < pageRanges.length; i++) {
    const p = pageRanges[i];
    if (sStart < p.endCharOffset && sEnd > p.startCharOffset) {
      return {
        pageIndex: p.pageIndex,
        highlightStart: Math.max(p.startCharOffset, sStart),
        highlightEnd: Math.min(p.endCharOffset, sEnd),
      };
    }
  }
  const last = pageRanges[pageRanges.length - 1];
  if (sStart >= last.endCharOffset) {
    return { pageIndex: last.pageIndex, highlightStart: last.startCharOffset, highlightEnd: last.endCharOffset };
  }
  const first = pageRanges[0];
  return { pageIndex: first.pageIndex, highlightStart: first.startCharOffset, highlightEnd: first.endCharOffset };
}

export type TtsSleepTimerListener = (state: TtsSleepTimerState) => void;

export class TtsSleepTimerController {
  private readonly nowMsProvider: () => number;
  private readonly onExpired: (msg: string) => void;
  private state: TtsSleepTimerState = createOffSleepTimerState();
  private listeners: TtsSleepTimerListener[] = [];
  private timerId: number = -1;
  private currentChapterIndex: number = 0;

  constructor(
    nowMsProvider: () => number = () => Date.now(),
    onExpired: (msg: string) => void = () => {},
  ) {
    this.nowMsProvider = nowMsProvider;
    this.onExpired = onExpired;
  }

  getState(): TtsSleepTimerState {
    return this.state;
  }

  addListener(listener: TtsSleepTimerListener): () => void {
    this.listeners.push(listener);
    listener(this.state);
    return () => {
      this.listeners = this.listeners.filter((l: TtsSleepTimerListener) => l !== listener);
    };
  }

  setMode(mode: TtsSleepTimerMode, chapterIndex: number = this.currentChapterIndex): void {
    this.currentChapterIndex = chapterIndex;
    this.stopTicker();
    const now = this.nowMsProvider();
    if (mode === 'off') {
      this.state = createOffSleepTimerState();
    } else if (mode === 'end_of_chapter') {
      this.state = {
        mode,
        remainingSec: 0,
        targetEndMs: 0,
        stopAfterChapterIndex: chapterIndex,
      };
    } else {
      const mins = getSleepTimerModeMinutes(mode);
      this.state = {
        mode,
        remainingSec: mins * 60,
        targetEndMs: now + mins * 60000,
        stopAfterChapterIndex: -1,
      };
      this.startTicker();
    }
    this.notify();
  }

  onTick(chapterIndex: number = this.currentChapterIndex, chapterJustCompleted: boolean = false): boolean {
    this.currentChapterIndex = chapterIndex;
    const res = tickSleepTimer(this.state, this.nowMsProvider(), chapterIndex, chapterJustCompleted);
    this.state = res.state;
    this.notify();
    if (res.shouldPause) {
      this.stopTicker();
      this.onExpired('定时关闭已到，已暂停朗读');
    }
    return res.shouldPause;
  }

  onChapterCompleted(completedChapterIndex: number): boolean {
    return this.onTick(completedChapterIndex, true);
  }

  clear(): void {
    this.stopTicker();
    this.state = createOffSleepTimerState();
    this.notify();
  }

  private startTicker(): void {
    this.timerId = setInterval(() => {
      if (this.state.mode === 'off' || this.state.mode === 'end_of_chapter') {
        this.stopTicker();
        return;
      }
      this.onTick(this.currentChapterIndex, false);
    }, 1000);
  }

  private stopTicker(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private notify(): void {
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i](this.state);
    }
  }
}
