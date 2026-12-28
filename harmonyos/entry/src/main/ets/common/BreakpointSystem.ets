export type BreakpointType = 'sm' | 'md' | 'lg';

export type AdaptiveNavigationMode = 'bottom_tabs' | 'sidebar';

export const BREAKPOINT_STORAGE_KEY: string = 'currentBreakpoint';
export const BREAKPOINT_SM_MAX_VP: number = 600;
export const BREAKPOINT_MD_MAX_VP: number = 840;

export interface AdaptiveLayoutConfig {
  breakpoint: BreakpointType;
  navigationMode: AdaptiveNavigationMode;
  bookshelfColumns: number;
  columnsTemplate: string;
}

export function resolveBreakpoint(widthVp: number): BreakpointType {
  if (widthVp < BREAKPOINT_SM_MAX_VP) {
    return 'sm';
  }
  if (widthVp < BREAKPOINT_MD_MAX_VP) {
    return 'md';
  }
  return 'lg';
}

export function buildColumnsTemplate(columns: number): string {
  const safeCols = Math.max(1, Math.min(6, Math.floor(columns)));
  const parts: string[] = [];
  for (let i = 0; i < safeCols; i++) {
    parts.push('1fr');
  }
  return parts.join(' ');
}

/**
 * Computes bookshelf grid column count from the full-width bookshelf container width (vp).
 */
export function resolveBookshelfColumnsForWidth(containerWidthVp: number): number {
  if (containerWidthVp <= 0) {
    return 3;
  }
  if (containerWidthVp < BREAKPOINT_SM_MAX_VP) {
    return containerWidthVp < 300 ? 2 : 3;
  }
  const usable = Math.max(0, containerWidthVp - 32);
  const cols = Math.floor((usable + 12) / 136);
  return Math.max(3, Math.min(6, cols));
}

export function resolveAdaptiveLayoutConfig(breakpoint: BreakpointType): AdaptiveLayoutConfig {
  switch (breakpoint) {
    case 'sm':
      return {
        breakpoint: 'sm',
        navigationMode: 'bottom_tabs',
        bookshelfColumns: 3,
        columnsTemplate: '1fr 1fr 1fr',
      };
    case 'md':
      return {
        breakpoint: 'md',
        navigationMode: 'sidebar',
        bookshelfColumns: 4,
        columnsTemplate: '1fr 1fr 1fr 1fr',
      };
    case 'lg':
      return {
        breakpoint: 'lg',
        navigationMode: 'sidebar',
        bookshelfColumns: 5,
        columnsTemplate: '1fr 1fr 1fr 1fr 1fr',
      };
  }
}
