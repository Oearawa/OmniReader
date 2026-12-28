/**
 * Latest-wins frame coalescer for high-frequency window / safe-area / fold callbacks.
 * Ensures bursts of layout events within a single frame flush once with the latest state
 * instead of triggering repeated AppStorage writes and UI relayout jitter.
 */
export class FrameCoalescer {
  private readonly intervalMs: number;
  private pendingTask: (() => void) | null = null;
  private timerId: number = -1;

  constructor(intervalMs: number = 16) {
    this.intervalMs = Math.max(0, Math.floor(intervalMs));
  }

  schedule(task: () => void): void {
    this.pendingTask = task;
    if (this.timerId >= 0) {
      return;
    }
    this.timerId = setTimeout(() => {
      this.timerId = -1;
      const next: (() => void) | null = this.pendingTask;
      this.pendingTask = null;
      if (next !== null) {
        next();
      }
    }, this.intervalMs);
  }

  cancel(): void {
    if (this.timerId >= 0) {
      clearTimeout(this.timerId);
      this.timerId = -1;
    }
    this.pendingTask = null;
  }

  hasPending(): boolean {
    return this.pendingTask !== null;
  }
}
