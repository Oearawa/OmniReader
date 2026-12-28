import { Book } from 'core_model';
import { OMNI_SHAPES } from '../common/OmniDesignTokens';
import { OmniBookCover } from '../common/OmniBookCover';

export const OMNI_INDEX_ROOT_STACK_ID: string = 'omni_index_root_stack';

export function resolveBookMorphCoverId(bookId: string): string {
  return `omni_morph_cover_${bookId}`;
}

export interface BookMorphRectVp {
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface BookMorphOverlayState {
  active: boolean;
  book: Book | null;
  paperBgHex: string;
  x: number;
  y: number;
  width: number;
  height: number;
  radius: number;
  coverOpacity: number;
  paperOpacity: number;
  shadowRadius: number;
}

export function createIdleBookMorphOverlayState(): BookMorphOverlayState {
  return {
    active: false,
    book: null,
    paperBgHex: '#F7F4EE',
    x: 0,
    y: 0,
    width: 0,
    height: 0,
    radius: OMNI_SHAPES.radiusCover,
    coverOpacity: 1,
    paperOpacity: 0,
    shadowRadius: 0,
  };
}

export function measureBookMorphRectVp(uiContext: UIContext, componentId: string): BookMorphRectVp | null {
  try {
    const utils = uiContext.getComponentUtils();
    const target = utils.getRectangleById(componentId);
    const root = utils.getRectangleById(OMNI_INDEX_ROOT_STACK_ID);
    const wVp: number = uiContext.px2vp(target.size.width);
    const hVp: number = uiContext.px2vp(target.size.height);
    if (!Number.isFinite(wVp) || !Number.isFinite(hVp) || wVp <= 4 || hVp <= 4) {
      return null;
    }
    const xVp: number = uiContext.px2vp(target.windowOffset.x - root.windowOffset.x);
    const yVp: number = uiContext.px2vp(target.windowOffset.y - root.windowOffset.y);
    return { x: xVp, y: yVp, width: wVp, height: hVp };
  } catch {
    return null;
  }
}

export function measureIndexRootSizeVp(uiContext: UIContext): BookMorphRectVp | null {
  try {
    const root = uiContext.getComponentUtils().getRectangleById(OMNI_INDEX_ROOT_STACK_ID);
    const wVp: number = uiContext.px2vp(root.size.width);
    const hVp: number = uiContext.px2vp(root.size.height);
    if (!Number.isFinite(wVp) || !Number.isFinite(hVp) || wVp <= 10 || hVp <= 10) {
      return null;
    }
    return { x: 0, y: 0, width: wVp, height: hVp };
  } catch {
    return null;
  }
}

/**
 * Top-level overlay proxy for continuous single-take book cover <-> reader morph.
 * Lives in Index's root Stack above Header/Filter/Grid/BottomBar so it is NEVER
 * clipped by Grid bounds or occluded by sibling cards (mirroring Android Compose's
 * SharedTransitionLayout overlay layer).
 */
@Component
export struct BookMorphOverlay {
  @Prop morphState: BookMorphOverlayState = createIdleBookMorphOverlayState();

  build() {
    if (this.morphState.active && this.morphState.book !== null && this.morphState.width > 0 && this.morphState.height > 0) {
      Stack({ alignContent: Alignment.TopStart }) {
        Stack() {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(this.morphState.paperBgHex)
            .opacity(this.morphState.paperOpacity)

          OmniBookCover({
            bookId: this.morphState.book.bookId,
            title: this.morphState.book.title,
            author: this.morphState.book.author,
            format: this.morphState.book.format,
            coverUri: this.morphState.book.coverUri ?? '',
          })
            .width('100%')
            .height('100%')
            .opacity(this.morphState.coverOpacity)
        }
        .position({ x: this.morphState.x, y: this.morphState.y })
        .width(this.morphState.width)
        .height(this.morphState.height)
        .borderRadius(this.morphState.radius)
        .clip(true)
        .shadow({
          radius: this.morphState.shadowRadius,
          color: '#22000000',
          offsetX: 0,
          offsetY: 4,
        })
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Block)
    }
  }
}
