import { fileIo } from '@kit.CoreFileKit';
import { OMNI_MOTION, OMNI_REDUCE_MOTION_STORAGE_KEY } from './OmniDesignTokens';
import { EditorialPaperSwatch, WEREAD_TOKENS, resolveEditorialPaperSwatch } from './WeReadTheme';

const COVER_PATH_LRU_CAPACITY: number = 128;
const coverPathLru: Map<string, string> = new Map<string, string>();

/**
 * Resolves a book cover URI with a 128-entry in-memory LRU cache for local file existence checks.
 * Prevents synchronous `fileIo.accessSync`/`statSync` calls on every ArkUI `build()`.
 */
export function resolveCachedBookCoverSource(coverUri: string | undefined | null): string {
  if (coverUri === undefined || coverUri === null) {
    return '';
  }
  const trimmed: string = coverUri.trim();
  if (trimmed.length === 0) {
    return '';
  }
  if (
    trimmed.startsWith('http://') ||
    trimmed.startsWith('https://') ||
    trimmed.startsWith('data:')
  ) {
    return trimmed;
  }
  const localPath: string = trimmed.startsWith('file://') ? trimmed.substring(7) : trimmed;
  if (localPath.length === 0) {
    return '';
  }
  const cached: string | undefined = coverPathLru.get(localPath);
  if (cached !== undefined) {
    // Refresh recency in insertion-ordered Map
    coverPathLru.delete(localPath);
    coverPathLru.set(localPath, cached);
    return cached;
  }

  let resolved: string = '';
  try {
    if (fileIo.accessSync(localPath) && fileIo.statSync(localPath).size > 0) {
      resolved = `file://${localPath}`;
    }
  } catch {
    resolved = '';
  }

  if (coverPathLru.size >= COVER_PATH_LRU_CAPACITY) {
    const oldestKey: IteratorResult<string> = coverPathLru.keys().next();
    if (!oldestKey.done) {
      coverPathLru.delete(oldestKey.value);
    }
  }
  coverPathLru.set(localPath, resolved);
  return resolved;
}

/**
 * Invalidates one cached cover path (or clears the entire LRU cache if omitted).
 */
export function invalidateBookCoverPathCache(coverUri?: string): void {
  if (coverUri === undefined) {
    coverPathLru.clear();
    return;
  }
  const trimmed: string = coverUri.trim();
  const localPath: string = trimmed.startsWith('file://') ? trimmed.substring(7) : trimmed;
  if (localPath.length > 0) {
    coverPathLru.delete(localPath);
  }
}

/**
 * Same-URL idempotency guard: returns false when the target source is already loaded without error,
 * preventing parent re-renders from flashing the cover back to placeholder state.
 */
export function shouldReloadCoverImage(
  nextSource: string,
  loadedSource: string,
  hasError: boolean,
): boolean {
  if (nextSource.length === 0) {
    return false;
  }
  if (nextSource === loadedSource && !hasError) {
    return false;
  }
  return true;
}

/**
 * Anti-flicker book cover component:
 * - Fixed Stack root (never swaps root node types between placeholder and Image)
 * - Persistent EditorialPaperCover backdrop guaranteeing identical geometry across Loading/Success/Error
 * - Same-URL idempotency guard + smooth opacity reveal on decode completion (never syncLoad on network URLs)
 */
@Component
export struct OmniBookCover {
  @Prop bookId: string = '';
  @Prop title: string = '';
  @Prop author: string = '';
  @Prop format: string = '';
  @Prop @Watch('onCoverUriChanged') coverUri: string = '';
  @StorageProp(OMNI_REDUCE_MOTION_STORAGE_KEY) reduceMotion: boolean = false;

  @State private resolvedSource: string = '';
  @State private loadedSource: string = '';
  @State private hasError: boolean = false;
  @State private imageOpacity: number = 0;

  aboutToAppear(): void {
    const nextSource: string = resolveCachedBookCoverSource(this.coverUri);
    this.resolvedSource = nextSource;
    this.hasError = false;
    this.loadedSource = '';
    this.imageOpacity = this.reduceMotion ? 1 : 0;
  }

  private onCoverUriChanged(): void {
    const nextSource: string = resolveCachedBookCoverSource(this.coverUri);
    if (nextSource === this.resolvedSource && !shouldReloadCoverImage(nextSource, this.loadedSource, this.hasError)) {
      return;
    }
    this.resolvedSource = nextSource;
    this.hasError = false;
    this.loadedSource = '';
    this.imageOpacity = this.reduceMotion ? 1 : 0;
  }

  @Builder
  private EditorialBackdrop(swatch: EditorialPaperSwatch) {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: 160,
          colors: [[swatch.bgTop, 0.0], [swatch.bgBottom, 1.0]],
        })

      Row()
        .width(8)
        .height('100%')
        .position({ x: 0, y: 0 })
        .linearGradient({
          angle: 90,
          colors: [[swatch.spineShadow, 0.0], ['#00000000', 1.0]],
        })

      Column({ space: 6 }) {
        Text(this.format)
          .fontSize(9)
          .fontWeight(FontWeight.Medium)
          .fontColor(swatch.metaColor)
          .letterSpacing(1)

        Text(this.title)
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor(swatch.titleColor)
          .textAlign(TextAlign.Center)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: 12, right: 12 })

        Text(this.author)
          .fontSize(10)
          .fontColor(swatch.metaColor)
          .textAlign(TextAlign.Center)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: 12, right: 12 })
      }
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .width('100%')
      .height('100%')
      .padding({ top: 18 })
    }
    .width('100%')
    .height('100%')
    .borderRadius(WEREAD_TOKENS.radiusCover)
    .clip(true)
    .border({ width: WEREAD_TOKENS.hairlineBorderWidth, color: swatch.border })
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      this.EditorialBackdrop(resolveEditorialPaperSwatch(this.bookId))

      if (this.resolvedSource.length > 0 && !this.hasError) {
        Image(this.resolvedSource)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .opacity(this.imageOpacity)
          .animation(
            this.reduceMotion
              ? { duration: 0 }
              : { duration: OMNI_MOTION.microMs, curve: Curve.EaseOut },
          )
          .onComplete(() => {
            this.loadedSource = this.resolvedSource;
            this.hasError = false;
            this.imageOpacity = 1;
          })
          .onError(() => {
            this.hasError = true;
            this.imageOpacity = 0;
          })
      }
    }
    .width('100%')
    .height('100%')
  }
}
