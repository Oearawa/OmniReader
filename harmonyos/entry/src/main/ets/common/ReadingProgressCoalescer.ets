import { Book, Locator } from 'core_model';

export interface ProgressPersistencePayload {
  book: Book;
  locator: Locator;
  updatedAtMs: number;
  pendingSync: boolean;
}

export interface CoalescerTimerScheduler {
  schedule(delayMs: number, callback: () => void): number;
  cancel(timerId: number): void;
}

class SystemCoalescerTimerScheduler implements CoalescerTimerScheduler {
  schedule(delayMs: number, callback: () => void): number {
    return setTimeout(callback, delayMs);
  }

  cancel(timerId: number): void {
    clearTimeout(timerId);
  }
}

/**
 * Coalesces high-frequency reading locator updates (page turns, scroll ticks) into bounded
 * periodic persistence writes while supporting immediate synchronous flush on exit/background.
 */
export class ReadingProgressPersistenceCoalescer {
  private readonly onFlush: (payload: ProgressPersistencePayload) => void;
  private readonly debounceMs: number;
  private readonly scheduler: CoalescerTimerScheduler;
  private pendingPayload: ProgressPersistencePayload | null = null;
  private timerId: number = -1;
  private scheduledCount: number = 0;
  private flushedCount: number = 0;

  constructor(
    onFlush: (payload: ProgressPersistencePayload) => void,
    debounceMs: number = 500,
    scheduler: CoalescerTimerScheduler = new SystemCoalescerTimerScheduler(),
  ) {
    this.onFlush = onFlush;
    this.debounceMs = Math.max(0, Math.floor(debounceMs));
    this.scheduler = scheduler;
  }

  schedule(
    book: Book,
    locator: Locator,
    updatedAtMs: number = Date.now(),
    pendingSync: boolean = true,
  ): void {
    if (this.pendingPayload !== null && this.pendingPayload.book.bookId !== book.bookId) {
      this.flushNow();
    }
    this.pendingPayload = {
      book,
      locator,
      updatedAtMs,
      pendingSync,
    };
    this.scheduledCount += 1;
    if (this.timerId >= 0) {
      this.scheduler.cancel(this.timerId);
      this.timerId = -1;
    }
    this.timerId = this.scheduler.schedule(this.debounceMs, () => {
      this.timerId = -1;
      this.commitPending();
    });
  }

  flushNow(): boolean {
    if (this.timerId >= 0) {
      this.scheduler.cancel(this.timerId);
      this.timerId = -1;
    }
    return this.commitPending();
  }

  private commitPending(): boolean {
    if (this.pendingPayload === null) {
      return false;
    }
    const payload = this.pendingPayload;
    this.pendingPayload = null;
    this.flushedCount += 1;
    this.onFlush(payload);
    return true;
  }

  hasPending(): boolean {
    return this.pendingPayload !== null;
  }

  getScheduledCount(): number {
    return this.scheduledCount;
  }

  getFlushedCount(): number {
    return this.flushedCount;
  }

  dispose(): void {
    this.flushNow();
  }
}
