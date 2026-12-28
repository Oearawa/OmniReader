import {
  BreakpointType,
  BREAKPOINT_SM_MAX_VP,
  BREAKPOINT_MD_MAX_VP,
  resolveBreakpoint,
} from './BreakpointSystem';

export {
  BreakpointType,
  BREAKPOINT_SM_MAX_VP,
  BREAKPOINT_MD_MAX_VP,
  resolveBreakpoint,
};

export const OMNI_GRID_COLUMNS: number = 24;
export const OMNI_READABLE_MAX_WIDTH_VP: number = 720;

export interface OmniLayoutSpec {
  breakpoint: BreakpointType;
  pageMarginVp: number;
  gutterVp: number;
  bookshelfColumns: number;
  bookshelfColSpan: number;
  hudBarMaxWidthVp: number;
  sidePaneWidthVp: number;
  listDetailLeftCols: number;
  listDetailRightCols: number;
}

export function resolveOmniBreakpoint(widthVp: number): BreakpointType {
  const safeW: number = !Number.isFinite(widthVp) || widthVp <= 0 ? 0 : widthVp;
  return resolveBreakpoint(safeW);
}

export function resolveOmniLayoutSpec(widthVp: number): OmniLayoutSpec {
  const safeW: number = !Number.isFinite(widthVp) || widthVp <= 0 ? 0 : widthVp;
  const breakpoint: BreakpointType = resolveOmniBreakpoint(safeW);
  if (breakpoint === 'sm') {
    const cols: number = safeW > 0 && safeW < 300 ? 2 : 3;
    return {
      breakpoint: 'sm',
      pageMarginVp: 16,
      gutterVp: 12,
      bookshelfColumns: cols,
      bookshelfColSpan: cols === 2 ? 12 : 8,
      hudBarMaxWidthVp: Math.max(0, Math.floor(safeW) - 32),
      sidePaneWidthVp: 0,
      listDetailLeftCols: 0,
      listDetailRightCols: 24,
    };
  }
  if (breakpoint === 'md') {
    return {
      breakpoint: 'md',
      pageMarginVp: 24,
      gutterVp: 16,
      bookshelfColumns: 4,
      bookshelfColSpan: 6,
      hudBarMaxWidthVp: 560,
      sidePaneWidthVp: 360,
      listDetailLeftCols: 0,
      listDetailRightCols: 24,
    };
  }
  return {
    breakpoint: 'lg',
    pageMarginVp: 32,
    gutterVp: 20,
    bookshelfColumns: 6,
    bookshelfColSpan: 4,
    hudBarMaxWidthVp: 560,
    sidePaneWidthVp: 400,
    listDetailLeftCols: 9,
    listDetailRightCols: 15,
  };
}
