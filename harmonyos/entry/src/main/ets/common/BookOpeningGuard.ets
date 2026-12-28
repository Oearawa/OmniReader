/**
 * Deterministic single-flight guard for book opening (Bookshelf tap & Explore Read Now).
 * Prevents duplicate clicks while async progress/source hydration is in flight and
 * guarantees state reset on ready or error.
 */
export class BookOpeningGuard {
  isOpeningBook: boolean = false;
  openingBookTitle: string = '';
  openingStageMessage: string = '';
  lastError: string | null = null;
  private generation: number = 0;

  beginOpen(title: string, stageMessage: string = ''): boolean {
    if (this.isOpeningBook) {
      return false;
    }
    this.generation += 1;
    this.isOpeningBook = true;
    this.openingBookTitle = title;
    this.openingStageMessage = stageMessage.trim().length > 0
      ? stageMessage
      : `正在打开《${title}》…`;
    this.lastError = null;
    return true;
  }

  getGeneration(): number {
    return this.generation;
  }

  isActiveGeneration(gen: number): boolean {
    return this.isOpeningBook && this.generation === gen;
  }

  markReady(gen?: number): void {
    if (gen !== undefined && gen !== this.generation) {
      return;
    }
    this.isOpeningBook = false;
    this.openingBookTitle = '';
    this.openingStageMessage = '';
    this.lastError = null;
  }

  markError(message: string, gen?: number): void {
    if (gen !== undefined && gen !== this.generation) {
      return;
    }
    this.isOpeningBook = false;
    this.openingBookTitle = '';
    this.openingStageMessage = '';
    this.lastError = message;
  }

  cancel(reason: string = '已取消打开'): void {
    this.generation += 1;
    this.isOpeningBook = false;
    this.openingBookTitle = '';
    this.openingStageMessage = '';
    this.lastError = reason;
  }
}
