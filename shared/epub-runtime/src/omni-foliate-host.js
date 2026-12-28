import './vendor/foliate-js/view.js';
import { EPUB } from './vendor/foliate-js/epub.js';
import { Overlayer } from './vendor/foliate-js/overlayer.js';

const DEFAULT_BOOK_BASE_URL = 'https://epub.omnireader.local/book/';

const THEMES = {
  light: {
    bg: '#FFFFFF',
    fg: '#1F1F1F',
    meta: '#8C8C8C',
    link: '#2563EB',
    isDark: false,
    quoteBg: 'rgba(0, 0, 0, 0.035)',
    quoteBorder: 'rgba(0, 0, 0, 0.16)',
    backHighlight: '#FFFFFF',
    backBase: '#F2EFEA',
    divider: 'rgba(0, 0, 0, 0.14)',
  },
  sepia: {
    bg: '#F5EFE4',
    fg: '#2C261E',
    meta: '#8A7D6B',
    link: '#8B572A',
    isDark: false,
    quoteBg: 'rgba(44, 38, 30, 0.05)',
    quoteBorder: 'rgba(138, 125, 107, 0.38)',
    backHighlight: '#FDF8EE',
    backBase: '#EBE1CF',
    divider: 'rgba(138, 125, 107, 0.28)',
  },
  green: {
    bg: '#CBE6CE',
    fg: '#1E2E22',
    meta: '#5E7563',
    link: '#1E6B3A',
    isDark: false,
    quoteBg: 'rgba(30, 46, 34, 0.055)',
    quoteBorder: 'rgba(94, 117, 99, 0.40)',
    backHighlight: '#DCF2DE',
    backBase: '#B7D5BA',
    divider: 'rgba(94, 117, 99, 0.28)',
  },
  dark: {
    bg: '#191A1C',
    fg: '#A6AAB0',
    meta: '#63676E',
    link: '#60A5FA',
    isDark: true,
    quoteBg: 'rgba(255, 255, 255, 0.045)',
    quoteBorder: 'rgba(166, 170, 176, 0.28)',
    backHighlight: '#27292D',
    backBase: '#1C1D20',
    divider: 'rgba(255, 255, 255, 0.14)',
  },
};

function isValidHex6(v) {
  return typeof v === 'string' && /^#[0-9A-Fa-f]{6}$/.test(v.trim());
}

function resolveActiveTheme(cfg) {
  const rawTheme = typeof cfg?.theme === 'string' ? cfg.theme : 'sepia';
  const cc = cfg?.customThemeColors;
  if (rawTheme.startsWith('custom:') && cc && isValidHex6(cc.background) && isValidHex6(cc.text)) {
    const isDark = cc.isDark === true;
    const bg = cc.background.trim();
    const fg = cc.text.trim();
    const meta = isValidHex6(cc.secondary) ? cc.secondary.trim() : (isDark ? '#8B9099' : '#7A756C');
    const link = isValidHex6(cc.accent) ? cc.accent.trim() : (isDark ? '#60A5FA' : '#1B88EE');
    return {
      bg,
      fg,
      meta,
      link,
      isDark,
      quoteBg: isDark ? 'rgba(255, 255, 255, 0.045)' : 'rgba(0, 0, 0, 0.04)',
      quoteBorder: isDark ? 'rgba(255, 255, 255, 0.22)' : 'rgba(0, 0, 0, 0.18)',
      backHighlight: bg,
      backBase: bg,
      divider: isDark ? 'rgba(255, 255, 255, 0.14)' : 'rgba(0, 0, 0, 0.14)',
    };
  }
  return THEMES[rawTheme] || THEMES.sepia;
}

const FONT_STACKS = {
  system:
    '-apple-system, BlinkMacSystemFont, "PingFang SC", "HarmonyOS Sans SC", "Hiragino Sans GB", "Noto Sans CJK SC", "Microsoft YaHei", sans-serif',
  serif:
    '"Songti SC", "STSong", "Noto Serif CJK SC", "Source Han Serif SC", "SimSun", Georgia, serif',
  kai: '"Kaiti SC", "STKaiti", "BiauKai", "KaiTi", "Noto Serif CJK SC", serif',
  book: '',
};

// Cross-platform final-intent page-turn physics constants (aligned with reader_interaction.vectors.json)
const TOUCH_SLOP = 10;
const COMMIT_DISTANCE_RATIO = 0.08;
const COMMIT_VELOCITY_THRESHOLD = 320;
const PULL_BACK_CANCEL_DISTANCE = 12;
const LAST_MOVE_UPDATE_SLOP = 3;
const MIN_ANIM_DURATION_MS = 120;
const MAX_ANIM_DURATION_MS = 260;
const CROSS_PAGE_COOLDOWN_MS = 280;

const stageEl = document.getElementById('omni-stage');
const view = document.getElementById('omni-foliate-view');

const hostState = {
  book: null,
  isOpened: false,
  config: {
    theme: 'sepia',
    customThemeColors: null,
    fontSizePx: 18,
    lineHeight: 1.7,
    letterSpacingEm: 0.02,
    paragraphSpacingEm: 0.5,
    firstLineIndent: true,
    fontFamily: 'system',
    customFontUrl: '',
    customFontFormat: '',
    columnCount: 1,
    marginPx: 24,
    safeInsetLeft: 0,
    safeInsetRight: 0,
    flow: 'paginated',
    pageTurnMode: 'slide',
    typographyMode: 'purified',
    nativeTurnOverlay: false,
    animated: true,
  },
  lastMarginalState: {
    chapterTitle: '',
    pageCurrent: 0,
    pageTotal: 1,
    fraction: 0,
  },
  highlights: [],
  lastSwipeTs: 0,
  lastTurnTs: 0,
  lastAppliedConfig: null,
  activeHighlightIds: new Set(),
};

function getBridge() {
  return window.OmniEpubBridge || null;
}

function notifyNative(method, args) {
  const b = getBridge();
  if (b && typeof b[method] === 'function') {
    try {
      b[method].apply(b, args);
    } catch (err) {
      console.warn('[OmniFoliateHost] bridge call failed:', method, err);
    }
  }
}

/**
 * Custom extracted-directory EPUB loader for foliate-js.
 * Fetches only the requested entry on-demand via `https://epub.omnireader.local/book/<entryPath>`
 * so 50MB+ illustrated EPUBs never blow up JS heap memory.
 */
function makeNativeExtractedLoader(bookBaseUrl = DEFAULT_BOOK_BASE_URL, sizeMap = null) {
  const base = bookBaseUrl.endsWith('/') ? bookBaseUrl : `${bookBaseUrl}/`;
  const encodeEntryPath = (name) =>
    String(name || '')
      .replace(/^\/+/, '')
      .split('/')
      .filter((seg) => seg.length > 0)
      .map((seg) => encodeURIComponent(seg))
      .join('/');

  const loadText = async (name) => {
    const url = base + encodeEntryPath(name);
    const res = await fetch(url);
    if (!res.ok) return null;
    return await res.text();
  };

  const loadBlob = async (name) => {
    const url = base + encodeEntryPath(name);
    const res = await fetch(url);
    if (!res.ok) return null;
    return await res.blob();
  };

  const getSize = (name) => {
    if (sizeMap && typeof sizeMap[name] === 'number' && sizeMap[name] > 0) {
      return sizeMap[name];
    }
    return 4096;
  };

  return { loadText, loadBlob, getSize };
}

/**
 * Publishing-grade Readium/Anx-inspired CSS injected into foliate-js renderer.
 * Protects centered headings, poetry, tables, and responsive images/SVGs.
 */
function buildPublishingCss(cfg) {
  const theme = resolveActiveTheme(cfg);
  const fontSize = Math.max(12, Math.min(36, Number(cfg.fontSizePx) || 18));
  const lineHeight = Math.max(1.2, Math.min(2.4, Number(cfg.lineHeight) || 1.7));
  const letterSpacing = Number.isFinite(cfg.letterSpacingEm) ? cfg.letterSpacingEm : 0.02;
  const paraSpacingEm = Math.max(0.2, Math.min(1.2, Number(cfg.paragraphSpacingEm) || 0.5));
  const firstLineIndent = cfg.firstLineIndent !== false;
  const rawFontFamily = typeof cfg.fontFamily === 'string' ? cfg.fontFamily : 'system';
  const isCustomFontWire = /^custom:[a-zA-Z0-9_-]{1,64}$/.test(rawFontFamily);
  const customFontUrl = typeof cfg.customFontUrl === 'string' ? cfg.customFontUrl.trim() : '';
  const hasActiveCustomFont = isCustomFontWire && customFontUrl.length > 0;
  const fontFormat = cfg.customFontFormat === 'otf' ? 'opentype' : 'truetype';
  const safeFontUrl = customFontUrl.replace(/"/g, '%22');
  const customFontRule = hasActiveCustomFont
    ? `@font-face { font-family: "OmniCustomFont"; src: url("${safeFontUrl}") format("${fontFormat}"); font-display: swap; }\n`
    : '';
  const fontFamilyKey = Object.prototype.hasOwnProperty.call(FONT_STACKS, rawFontFamily)
    ? rawFontFamily
    : 'system';
  const fontStack = hasActiveCustomFont
    ? `"OmniCustomFont", ${FONT_STACKS.system}`
    : FONT_STACKS[fontFamilyKey];
  const isDark = theme.isDark === true;
  const isPublisherMode = cfg.typographyMode === 'publisher';

  if (isPublisherMode) {
    return `
    ${customFontRule}@namespace epub "http://www.idpf.org/2007/ops";
    html {
      color-scheme: ${isDark ? 'dark' : 'light'};
      background-color: ${theme.bg} !important;
      background-image: none !important;
      color: ${theme.fg};
      touch-action: ${cfg.flow === 'scrolled' ? 'pan-y' : 'none'};
    }
    body {
      background-color: ${theme.bg} !important;
      color: ${theme.fg};
      font-size: ${fontSize}px !important;
      line-height: ${lineHeight} !important;
      ${(hasActiveCustomFont || (fontFamilyKey !== 'system' && fontFamilyKey !== 'book')) && fontStack ? `font-family: ${fontStack} !important;` : ''}
      text-rendering: optimizeLegibility;
      -webkit-font-smoothing: antialiased;
      -webkit-touch-callout: none;
      touch-action: ${cfg.flow === 'scrolled' ? 'pan-y' : 'none'};
      ${cfg.flow === 'scrolled'
        ? `margin-top: 0 !important;
      margin-bottom: 0 !important;
      padding-top: 0 !important;
      padding-bottom: 0 !important;
      padding-left: ${Math.max(8, Math.min(72, Math.round(Number(cfg.marginPx) || 24)))}px !important;
      padding-right: ${Math.max(8, Math.min(72, Math.round(Number(cfg.marginPx) || 24)))}px !important;`
        : ''}
    }
    body p, body li, body dd {
      font-size: inherit !important;
      line-height: ${lineHeight} !important;
      ${(hasActiveCustomFont || (fontFamilyKey !== 'system' && fontFamilyKey !== 'book')) && fontStack ? `font-family: ${fontStack} !important;` : ''}
    }
    body p {
      ${firstLineIndent ? 'text-indent: 2em !important;' : 'text-indent: 0 !important;'}
      orphans: 2;
      widows: 2;
    }
    ul, ol {
      padding-left: 1.5em;
    }
    li, h1, h2, h3, h4, h5, h6, figure, figcaption, blockquote p, .poem p, .verse, .signature, .no-indent, .noindent, [align="center"], [align="right"], [style*="text-align: center"], [style*="text-align:center"], [style*="text-align: right"], [style*="text-align:right"] {
      text-indent: 0 !important;
    }
    body, body div, body section, body article, body blockquote, body p, body header, body footer, body main, body aside {
      box-sizing: border-box !important;
      max-width: 100% !important;
      overflow-wrap: break-word;
    }
    ${isDark ? `body, p, span, li, h1, h2, h3, h4, h5, h6 { color: ${theme.fg}; }` : ''}
    a, a:link, a:visited {
      color: ${theme.link};
    }
    figure {
      margin: 0.8em auto !important;
      text-align: center !important;
      break-inside: avoid !important;
      page-break-inside: avoid !important;
    }
    figcaption, .caption {
      font-size: 0.86em !important;
      color: ${theme.meta} !important;
      margin-top: 0.35em !important;
      text-align: center !important;
      text-indent: 0 !important;
    }
    img, svg, image, figure, picture {
      max-width: 100% !important;
      max-height: calc(100% - 2em) !important;
      height: auto !important;
      object-fit: contain !important;
      -webkit-user-drag: none !important;
    }
    ${isDark ? 'img, svg, image { filter: brightness(0.84) contrast(0.96); }' : ''}
    table {
      max-width: 100% !important;
      border-collapse: collapse;
      overflow-wrap: anywhere;
    }
    thead { display: table-header-group; }
    tr { break-inside: avoid; page-break-inside: avoid; }
    pre, code {
      max-width: 100%;
    }
  `;
  }

  return `
    ${customFontRule}@namespace epub "http://www.idpf.org/2007/ops";
    html {
      color-scheme: ${isDark ? 'dark' : 'light'};
      background-color: ${theme.bg} !important;
      background-image: none !important;
      color: ${theme.fg} !important;
      touch-action: ${cfg.flow === 'scrolled' ? 'pan-y' : 'none'};
    }
    body {
      background-color: ${theme.bg} !important;
      background-image: none !important;
      color: ${theme.fg} !important;
      font-size: ${fontSize}px !important;
      line-height: ${lineHeight} !important;
      letter-spacing: ${letterSpacing}em;
      ${fontStack ? `font-family: ${fontStack} !important;` : ''}
      text-rendering: optimizeLegibility;
      -webkit-font-smoothing: antialiased;
      -webkit-touch-callout: none;
      touch-action: ${cfg.flow === 'scrolled' ? 'pan-y' : 'none'};
      ${cfg.flow === 'scrolled'
        ? `margin-top: 0 !important;
      margin-bottom: 0 !important;
      padding-top: 0 !important;
      padding-bottom: 0 !important;
      padding-left: ${Math.max(8, Math.min(72, Math.round(Number(cfg.marginPx) || 24)))}px !important;
      padding-right: ${Math.max(8, Math.min(72, Math.round(Number(cfg.marginPx) || 24)))}px !important;`
        : ''}
    }
    body, body div, body section, body article, body blockquote, body p, body header, body footer, body main, body aside {
      box-sizing: border-box !important;
      max-width: 100% !important;
      overflow-wrap: break-word;
    }
    body div, body section, body article, body p, body span, body li, body dd, body dt, body td, body th, body header, body footer, body main, body nav {
      background-color: transparent !important;
      background-image: none !important;
      color: inherit !important;
    }
    body div, body section, body article, body header, body footer, body main, body aside {
      box-sizing: border-box !important;
      position: static !important;
      float: none !important;
      width: auto !important;
      max-width: 100% !important;
      height: auto !important;
      margin-left: 0 !important;
      margin-right: 0 !important;
    }
    ${
      fontStack
        ? `body p, body li, body dd, body div, body span, body blockquote, h1, h2, h3, h4, h5, h6 {
      font-family: ${fontStack} !important;
    }`
        : ''
    }
    p, li, dd {
      font-size: inherit !important;
      line-height: ${lineHeight} !important;
      margin-top: 0;
      margin-bottom: ${paraSpacingEm}em !important;
      color: ${theme.fg} !important;
    }
    p {
      box-sizing: border-box !important;
      position: static !important;
      float: none !important;
      width: auto !important;
      max-width: 100% !important;
      height: auto !important;
      margin-top: 0 !important;
      margin-left: 0 !important;
      margin-right: 0 !important;
      padding-left: 0 !important;
      padding-right: 0 !important;
      text-align: justify;
      text-justify: inter-ideograph;
      text-autospace: normal;
      line-break: strict;
      overflow-wrap: break-word;
      word-break: normal;
      hanging-punctuation: allow-end;
      hyphens: auto;
      -webkit-hyphens: auto;
      orphans: 2;
      widows: 2;
      ${firstLineIndent ? 'text-indent: 2em !important;' : 'text-indent: 0 !important;'}
    }
    ul, ol {
      padding-left: 1.5em !important;
      margin-top: 0.35em !important;
      margin-bottom: ${paraSpacingEm}em !important;
    }
    li {
      text-indent: 0 !important;
    }
    blockquote, pre, aside, div.quote, div.letter, section.quote, div.callout {
      box-sizing: border-box !important;
      position: static !important;
      float: none !important;
      width: auto !important;
      max-width: 100% !important;
      background-color: ${theme.quoteBg} !important;
      background-image: none !important;
      border-left: 3px solid ${theme.quoteBorder} !important;
      padding: 0.75em 1em !important;
      border-radius: 6px !important;
      margin-left: 0 !important;
      margin-right: 0 !important;
      margin-top: ${paraSpacingEm}em;
      margin-bottom: ${paraSpacingEm}em !important;
      color: ${theme.fg} !important;
    }
    blockquote p, blockquote span, blockquote div, aside p, aside div {
      background-color: transparent !important;
      text-indent: 0 !important;
    }
    .poem, .poetry {
      margin: ${paraSpacingEm}em 0 !important;
      padding-left: 1em !important;
    }
    .poem p, .verse {
      margin-bottom: 0.25em !important;
      text-indent: 0 !important;
      text-align: left !important;
    }
    code, kbd, samp {
      background-color: ${theme.quoteBg} !important;
      border-radius: 3px;
      padding: 0.08em 0.3em;
      font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace !important;
    }
    h1, h2, h3, h4, h5, h6,
    h1 p, h2 p, h3 p, h4 p, h5 p, h6 p,
    figcaption, .caption, .center, .title, .chapter-title, .heading, .poetry, .verse, .poem, .signature, .no-indent, .noindent,
    [align="center"], [align="center"] p,
    [align="right"], [align="right"] p,
    [style*="text-align: center"], [style*="text-align:center"],
    [style*="text-align: right"], [style*="text-align:right"] {
      text-indent: 0 !important;
    }
    figcaption, .caption, .center, .title, .chapter-title,
    [align="center"], [align="center"] p,
    [style*="text-align: center"], [style*="text-align:center"] {
      text-align: center !important;
    }
    figcaption, .caption {
      font-size: 0.86em !important;
      color: ${theme.meta} !important;
      margin-top: 0.35em !important;
    }
    .signature, [align="right"], [align="right"] p,
    [style*="text-align: right"], [style*="text-align:right"] {
      text-align: right !important;
    }
    figure {
      margin: 0.8em auto !important;
      text-align: center !important;
      break-inside: avoid !important;
      page-break-inside: avoid !important;
    }
    p:has(> img:only-child), p:has(> svg:only-child), p:has(> image:only-child) {
      text-indent: 0 !important;
      text-align: center !important;
    }
    h1, h2, h3, h4, h5, h6 {
      box-sizing: border-box !important;
      position: static !important;
      float: none !important;
      width: auto !important;
      max-width: 100% !important;
      height: auto !important;
      color: ${theme.fg} !important;
      border-color: ${theme.quoteBorder} !important;
      font-weight: 600 !important;
      line-height: 1.35 !important;
      margin-top: 0.85em !important;
      margin-bottom: 0.55em !important;
      margin-left: 0 !important;
      margin-right: 0 !important;
      padding-left: 0 !important;
      padding-right: 0 !important;
      break-after: avoid !important;
      page-break-after: avoid !important;
    }
    h1 { font-size: 1.35em !important; }
    h2 { font-size: 1.20em !important; }
    h3, h4, h5, h6 { font-size: 1.10em !important; }
    hr, hr.omni-scene-break {
      box-sizing: border-box !important;
      max-width: 100% !important;
      width: 36% !important;
      border: 0 !important;
      border-top: 1px solid ${theme.divider} !important;
      margin: 1.1em auto !important;
    }
    a, a:link, a:visited {
      color: ${theme.link} !important;
    }
    img, svg, image, figure, picture {
      max-width: 100% !important;
      max-height: calc(100% - 2em) !important;
      width: auto !important;
      height: auto !important;
      object-fit: contain !important;
      break-inside: avoid !important;
      page-break-inside: avoid !important;
      -webkit-user-drag: none !important;
    }
    ${isDark ? 'img, svg, image { filter: brightness(0.84) contrast(0.96); }' : ''}
    table {
      width: 100% !important;
      max-width: 100% !important;
      border-collapse: collapse !important;
      overflow-wrap: anywhere !important;
      margin: ${paraSpacingEm}em 0 !important;
    }
    thead { display: table-header-group !important; }
    tr {
      break-inside: avoid !important;
      page-break-inside: avoid !important;
    }
    td, th {
      padding: 0.3em 0.45em !important;
      border-bottom: 1px solid ${theme.divider} !important;
    }
    pre, code {
      max-width: 100% !important;
      break-inside: avoid !important;
      page-break-inside: avoid !important;
    }
  `;
}

function hasConfigChanged(prev, next) {
  if (!prev) return true;
  const prevCc = prev.customThemeColors ? JSON.stringify(prev.customThemeColors) : '';
  const nextCc = next.customThemeColors ? JSON.stringify(next.customThemeColors) : '';
  return (
    prev.theme !== next.theme ||
    prevCc !== nextCc ||
    Number(prev.fontSizePx) !== Number(next.fontSizePx) ||
    Number(prev.lineHeight) !== Number(next.lineHeight) ||
    Number(prev.letterSpacingEm) !== Number(next.letterSpacingEm) ||
    Number(prev.paragraphSpacingEm) !== Number(next.paragraphSpacingEm) ||
    (prev.firstLineIndent !== false) !== (next.firstLineIndent !== false) ||
    (prev.fontFamily || 'system') !== (next.fontFamily || 'system') ||
    (prev.customFontUrl || '') !== (next.customFontUrl || '') ||
    (prev.customFontFormat || '') !== (next.customFontFormat || '') ||
    Number(prev.columnCount) !== Number(next.columnCount) ||
    Number(prev.marginPx) !== Number(next.marginPx) ||
    Number(prev.safeInsetLeft) !== Number(next.safeInsetLeft) ||
    Number(prev.safeInsetRight) !== Number(next.safeInsetRight) ||
    prev.flow !== next.flow ||
    (prev.pageTurnMode || 'slide') !== (next.pageTurnMode || 'slide') ||
    (prev.typographyMode || 'purified') !== (next.typographyMode || 'purified') ||
    (prev.animated !== false) !== (next.animated !== false)
  );
}

function formatClockHHMM() {
  const now = new Date();
  const hh = String(now.getHours()).padStart(2, '0');
  const mm = String(now.getMinutes()).padStart(2, '0');
  return `${hh}:${mm}`;
}

function updateMarginals() {
  const renderer = view?.renderer;
  if (!renderer) return;
  const state = hostState.lastMarginalState;
  const heads = Array.isArray(renderer.heads) ? renderer.heads : [];
  const feet = Array.isArray(renderer.feet) ? renderer.feet : [];
  const isScrolled = hostState.config.flow === 'scrolled' || hostState.config.pageTurnMode === 'scroll';
  if (isScrolled) {
    heads.forEach((el) => {
      if (!el) return;
      el.replaceChildren();
      el.style.display = 'none';
    });
    feet.forEach((el) => {
      if (!el) return;
      el.replaceChildren();
      el.style.display = 'none';
    });
    return;
  }
  heads.forEach((el) => {
    if (el) el.style.display = '';
  });
  feet.forEach((el) => {
    if (el) el.style.display = '';
  });
  const chapterText = state.chapterTitle || '';
  const total = Math.max(1, Number(state.pageTotal) || 1);
  const current = Math.max(0, Math.min(total - 1, Number(state.pageCurrent) || 0));
  const pct = Math.max(0, Math.min(100, (Number(state.fraction) || 0) * 100)).toFixed(1);
  const progressText = `${current + 1}/${total} · ${pct}%`;
  const timeText = formatClockHHMM();

  heads.forEach((el, idx) => {
    if (!el) return;
    el.textContent = idx === 0 ? chapterText : '';
  });

  if (feet.length === 1 && feet[0]) {
    const footEl = feet[0];
    footEl.replaceChildren();
    const leftSpan = document.createElement('span');
    leftSpan.textContent = progressText;
    const rightSpan = document.createElement('span');
    rightSpan.textContent = timeText;
    footEl.append(leftSpan, rightSpan);
  } else if (feet.length >= 2) {
    feet.forEach((el, idx) => {
      if (!el) return;
      el.replaceChildren();
      if (idx === 0) {
        const leftSpan = document.createElement('span');
        leftSpan.textContent = progressText;
        el.append(leftSpan);
      } else if (idx === feet.length - 1) {
        const spacer = document.createElement('span');
        const rightSpan = document.createElement('span');
        rightSpan.textContent = timeText;
        el.append(spacer, rightSpan);
      }
    });
  }
}

function applyRendererAttributesAndStyles(force = false) {
  const cfg = hostState.config;
  const renderer = view?.renderer;
  if (!force && renderer && !hasConfigChanged(hostState.lastAppliedConfig, cfg)) {
    return;
  }

  const theme = resolveActiveTheme(cfg);
  document.documentElement.style.setProperty('--omni-bg', theme.bg);
  document.documentElement.style.setProperty('--omni-meta', theme.meta);
  document.body.style.background = theme.bg;
  if (stageEl) stageEl.style.background = theme.bg;

  if (!renderer) return;

  renderer.style.setProperty('--omni-meta', theme.meta);
  if (typeof renderer.clearPreloadPool === 'function') {
    renderer.clearPreloadPool();
  }

  const rawMode = typeof cfg.pageTurnMode === 'string' && cfg.pageTurnMode.length > 0
    ? cfg.pageTurnMode
    : (cfg.flow === 'scrolled' ? 'scroll' : 'slide');
  const pageTurnMode = rawMode;
  const flow = pageTurnMode === 'scroll' || cfg.flow === 'scrolled' ? 'scrolled' : 'paginated';
  cfg.flow = flow;
  const useNativeTurnOverlay = cfg.typographyMode === 'publisher'
    && (pageTurnMode === 'slide' || pageTurnMode === 'simulation')
    && cfg.nativeTurnOverlay !== false;
  cfg.nativeTurnOverlay = useNativeTurnOverlay;
  if (typeof renderer.setStyles === 'function') {
    renderer.setStyles(buildPublishingCss(cfg));
  }
  const maxCols = cfg.columnCount === 2 ? '2' : '1';
  const marginPx = Math.max(8, Math.min(72, Math.round(Number(cfg.marginPx) || 24)));
  const safeInsetLeft = Math.max(0, Math.ceil(Number(cfg.safeInsetLeft) || 0));
  const safeInsetRight = Math.max(0, Math.ceil(Number(cfg.safeInsetRight) || 0));
  const maxInlineSize = cfg.columnCount === 2 ? '680px' : '960px';

  const setAttrIfChanged = (name, val) => {
    if (renderer.getAttribute(name) !== val) {
      renderer.setAttribute(name, val);
    }
  };
  setAttrIfChanged('flow', flow);
  setAttrIfChanged('max-column-count', maxCols);
  setAttrIfChanged('margin', flow === 'scrolled' ? '0px' : `${marginPx}px`);
  setAttrIfChanged('safe-inset-left', `${safeInsetLeft}`);
  setAttrIfChanged('safe-inset-right', `${safeInsetRight}`);
  setAttrIfChanged('max-inline-size', maxInlineSize);
  const animated = !useNativeTurnOverlay && pageTurnMode !== 'none' && cfg.animated !== false;
  if (animated) {
    if (!renderer.hasAttribute('animated')) renderer.setAttribute('animated', '');
  } else if (renderer.hasAttribute('animated')) {
    renderer.removeAttribute('animated');
  }
  if (typeof renderer.setPageTurnMode === 'function') {
    renderer.setPageTurnMode(pageTurnMode, theme);
  }

  hostState.lastAppliedConfig = { ...cfg };
  if (hostState.isOpened && typeof renderer.render === 'function') {
    renderer.render();
    updateMarginals();
  }
}

function flattenTocItems(items, book, level = 0, out = []) {
  if (!Array.isArray(items)) return out;
  for (const item of items) {
    if (!item) continue;
    const label = String(item.label || '').trim();
    const href = item.href ? String(item.href) : '';
    let spineIndex = 0;
    let fragment = null;
    if (href && book && typeof book.resolveHref === 'function') {
      try {
        const resolved = book.resolveHref(href);
        if (resolved && typeof resolved.index === 'number' && resolved.index >= 0) {
          spineIndex = resolved.index;
        }
      } catch (_e) {}
    }
    const hashIdx = href.indexOf('#');
    if (hashIdx >= 0 && hashIdx + 1 < href.length) {
      fragment = href.slice(hashIdx + 1);
    }
    if (label.length > 0 || href.length > 0) {
      out.push({
        title: label || `章节 ${out.length + 1}`,
        href: hashIdx >= 0 ? href.slice(0, hashIdx) : href,
        rawHref: href,
        spineIndex,
        fragment,
        level,
      });
    }
    if (Array.isArray(item.subitems) && item.subitems.length > 0) {
      flattenTocItems(item.subitems, book, level + 1, out);
    }
  }
  return out;
}

function setStageTransform(dxPx, animate, durationMs = 180) {
  if (!stageEl) return;
  if (animate) {
    stageEl.style.transition = `transform ${durationMs}ms cubic-bezier(0.22, 1, 0.36, 1)`;
  } else {
    stageEl.style.transition = 'none';
  }
  stageEl.style.transform = dxPx === 0 ? 'translate3d(0,0,0)' : `translate3d(${dxPx.toFixed(1)}px,0,0)`;
}

function computeProportionalDurationMs(remainingPx, vw) {
  const ratio = Math.max(0, Math.min(1, Math.abs(remainingPx) / Math.max(1, vw)));
  const raw = Math.round(MAX_ANIM_DURATION_MS * ratio);
  return Math.max(MIN_ANIM_DURATION_MS, Math.min(MAX_ANIM_DURATION_MS, raw));
}

function hasActiveTextSelection(doc) {
  const win = doc?.defaultView || window;
  const sel = win.getSelection ? win.getSelection() : null;
  return Boolean(sel && !sel.isCollapsed && sel.toString().trim().length > 0);
}

/**
 * Compute normalized horizontal viewport tap ratio [0, 1] cleanly for BOTH
 * outer stage clicks (margins/gutters) and clicks inside foliate-js's horizontally
 * expanded multi-column iframe (where frameElement is null inside closed Shadow DOM).
 */
function computeTapViewportRatio(ev, doc, isInsideIframe) {
  if (!isInsideIframe) {
    const vw = Math.max(1, window.innerWidth || 360);
    return Math.max(0, Math.min(1, ev.clientX / vw));
  }
  const renderer = view?.renderer;
  if (
    hostState.config.flow !== 'scrolled' &&
    renderer &&
    typeof renderer.size === 'number' &&
    renderer.size > 0
  ) {
    const pageOffset = Math.max(0, (renderer.start || 0) - renderer.size);
    const localX = ev.clientX - pageOffset;
    return Math.max(0, Math.min(1, localX / renderer.size));
  }
  const iframeRect = doc?.defaultView?.frameElement?.getBoundingClientRect?.();
  const vw = Math.max(1, window.innerWidth || doc?.documentElement?.clientWidth || 360);
  const viewportX = iframeRect ? (ev.clientX + iframeRect.left) : ev.clientX;
  return Math.max(0, Math.min(1, viewportX / vw));
}

/**
 * Attach capture-phase tap zones + 1:1 follow-finger / final-intent swipe gestures
 * to either a loaded chapter iframe document or the outer stage (margins/gutters).
 */
function attachInteractionListeners(target, doc, isInsideIframe) {
  if (!target || target.__omniListenersBound) return;
  target.__omniListenersBound = true;

  let touchActive = false;
  let movedPastSlop = false;
  let lockedDir = null;
  let startScreenX = 0;
  let startScreenY = 0;
  let prevScreenX = 0;
  let dragStartPage = 1;
  let lastRawDx = 0;
  let lastMoveSign = 0;
  let peakSameDirDx = 0;
  let samples = [];

  const estimateVelocity = () => {
    if (samples.length < 2) return 0;
    const latest = samples[samples.length - 1];
    let earliest = samples[0];
    for (let i = samples.length - 2; i >= 0; i--) {
      earliest = samples[i];
      if (latest.t - earliest.t >= 80) break;
    }
    const dtSec = Math.max(0.012, (latest.t - earliest.t) / 1000);
    return (latest.x - earliest.x) / dtSec;
  };

  target.addEventListener(
    'touchstart',
    (ev) => {
      if (hostState.config.flow === 'scrolled' || hostState.config.nativeTurnOverlay === true) return;
      if (!ev.touches || ev.touches.length !== 1) {
        if (lockedDir !== null) {
          const renderer = view?.renderer;
          if (renderer && typeof renderer.settleDrag === 'function') {
            renderer.settleDrag(dragStartPage, 0);
          } else if (renderer && typeof renderer.snapToNearestPage === 'function') {
            renderer.snapToNearestPage();
          } else {
            setStageTransform(0, false);
          }
        }
        touchActive = false;
        lockedDir = null;
        return;
      }
      if (isInsideIframe && hasActiveTextSelection(doc)) {
        touchActive = false;
        ev.stopPropagation();
        return;
      }
      touchActive = true;
      movedPastSlop = false;
      hostState.lastSwipeTs = 0;
      lockedDir = null;
      lastRawDx = 0;
      lastMoveSign = 0;
      peakSameDirDx = 0;
      startScreenX = ev.touches[0].screenX;
      startScreenY = ev.touches[0].screenY;
      prevScreenX = startScreenX;
      dragStartPage = view?.renderer?.page ?? 1;
      samples = [{ x: startScreenX, t: Date.now() }];
      setStageTransform(0, false);
      // Prevent foliate-js paginator.js built-in bubble touch handler from double-handling
      ev.stopPropagation();
    },
    { capture: true, passive: true }
  );

  target.addEventListener(
    'touchmove',
    (ev) => {
      if (hostState.config.flow === 'scrolled' || hostState.config.nativeTurnOverlay === true) return;
      if (isInsideIframe && hasActiveTextSelection(doc)) {
        touchActive = false;
        ev.stopPropagation();
        return;
      }
      if (ev.touches && ev.touches.length > 1) {
        if (touchActive && lockedDir !== null) {
          const renderer = view?.renderer;
          if (renderer && typeof renderer.settleDrag === 'function') {
            renderer.settleDrag(dragStartPage, 0);
          } else if (renderer && typeof renderer.snapToNearestPage === 'function') {
            renderer.snapToNearestPage();
          }
        }
        touchActive = false;
        lockedDir = null;
        ev.stopPropagation();
        if (ev.cancelable) ev.preventDefault();
        return;
      }
      if (!touchActive || !ev.touches || ev.touches.length !== 1) return;

      const curX = ev.touches[0].screenX;
      const curY = ev.touches[0].screenY;
      const dx = curX - startScreenX;
      const dy = curY - startScreenY;
      const absX = Math.abs(dx);
      const absY = Math.abs(dy);

      samples.push({ x: curX, t: Date.now() });
      if (samples.length > 8) samples.shift();

      if (absX >= TOUCH_SLOP || absY >= TOUCH_SLOP) {
        movedPastSlop = true;
      }
      if (!lockedDir) {
        if (absX >= TOUCH_SLOP && absX > absY) {
          lockedDir = dx < 0 ? 'next' : 'prev';
          lastRawDx = dx;
          lastMoveSign = dx < 0 ? -1 : 1;
          prevScreenX = curX;
        } else {
          ev.stopPropagation();
          return;
        }
      }

      ev.stopPropagation();
      if (ev.cancelable) ev.preventDefault();

      const stepDelta = dx - lastRawDx;
      if (Math.abs(stepDelta) >= LAST_MOVE_UPDATE_SLOP) {
        lastMoveSign = stepDelta > 0 ? 1 : -1;
        lastRawDx = dx;
      }
      const sameDirDx = lockedDir === 'next' ? Math.min(0, dx) : Math.max(0, dx);
      if (Math.abs(sameDirDx) > peakSameDirDx) {
        peakSameDirDx = Math.abs(sameDirDx);
      }

      // Immediate synchronous drag offset update avoids 1-frame rAF input latency
      const renderer = view?.renderer;
      if (renderer && typeof renderer.setDragOffset === 'function') {
        renderer.setDragOffset(sameDirDx, curY);
      } else if (renderer && typeof renderer.scrollBy === 'function') {
        const scrollStep = prevScreenX - curX;
        renderer.scrollBy(scrollStep, 0);
      } else {
        setStageTransform(sameDirDx, false);
      }
      prevScreenX = curX;
    },
    { capture: true, passive: false }
  );

  target.addEventListener(
    'touchend',
    (ev) => {
      if (hostState.config.flow === 'scrolled' || hostState.config.nativeTurnOverlay === true) return;
      if (!touchActive || !ev.changedTouches || ev.changedTouches.length === 0) {
        touchActive = false;
        lockedDir = null;
        return;
      }
      ev.stopPropagation();

      const dir = lockedDir;
      const dragged = movedPastSlop;
      const startPage = dragStartPage;
      touchActive = false;
      lockedDir = null;

      if (isInsideIframe && hasActiveTextSelection(doc)) {
        return;
      }

      const endX = ev.changedTouches[0].screenX;
      const dx = endX - startScreenX;
      samples.push({ x: endX, t: Date.now() });
      const vw = Math.max(1, window.innerWidth || 360);
      const renderer = view?.renderer;

      if (!dir) {
        if (dragged) {
          hostState.lastSwipeTs = Date.now();
        }
        return;
      }

      const stepDelta = dx - lastRawDx;
      if (Math.abs(stepDelta) >= LAST_MOVE_UPDATE_SLOP) {
        lastMoveSign = stepDelta > 0 ? 1 : -1;
      }
      const expectedSign = dir === 'next' ? -1 : 1;
      const sameDirDx = dir === 'next' ? Math.min(0, dx) : Math.max(0, dx);
      const absSameDir = Math.abs(sameDirDx);
      const pullBack = Math.max(0, peakSameDirDx - absSameDir);
      const velX = estimateVelocity();
      const sameDirVel = dir === 'next' ? -velX : velX;
      const reverseVel = -sameDirVel;
      const reversedIntent =
        (lastMoveSign !== 0 && lastMoveSign !== expectedSign && pullBack >= PULL_BACK_CANCEL_DISTANCE) ||
        reverseVel >= COMMIT_VELOCITY_THRESHOLD;

      hostState.lastSwipeTs = Date.now();
      const now = Date.now();
      const shouldCommit =
        !reversedIntent &&
        now - hostState.lastTurnTs >= CROSS_PAGE_COOLDOWN_MS &&
        (absSameDir >= vw * COMMIT_DISTANCE_RATIO || (absSameDir > 0 && sameDirVel >= COMMIT_VELOCITY_THRESHOLD));

      if (shouldCommit) {
        hostState.lastTurnTs = now;
        chapterNavStartTs = performance.now();
        if (renderer && typeof renderer.settleDrag === 'function') {
          renderer.settleDrag(startPage, dir === 'next' ? 1 : -1);
        } else {
          setStageTransform(0, false);
          if (dir === 'next') view.next();
          else view.prev();
        }
      } else {
        if (renderer && typeof renderer.settleDrag === 'function') {
          renderer.settleDrag(startPage, 0);
        } else {
          setStageTransform(0, true, computeProportionalDurationMs(absSameDir, vw));
        }
      }
    },
    { capture: true, passive: true }
  );

  target.addEventListener(
    'touchcancel',
    (ev) => {
      if (hostState.config.flow === 'scrolled' || hostState.config.nativeTurnOverlay === true) return;
      const wasActive = touchActive || lockedDir !== null;
      const startPage = dragStartPage;
      touchActive = false;
      lockedDir = null;
      if (!wasActive) return;
      ev.stopPropagation();
      const vw = Math.max(1, window.innerWidth || 360);
      const renderer = view?.renderer;
      if (renderer && typeof renderer.settleDrag === 'function') {
        renderer.settleDrag(startPage, 0);
      } else if (renderer && typeof renderer.snapToNearestPage === 'function') {
        renderer.snapToNearestPage();
      } else {
        setStageTransform(0, true, Math.min(MAX_ANIM_DURATION_MS, Math.max(MIN_ANIM_DURATION_MS, Math.round(vw * 0.25))));
      }
    },
    { capture: true, passive: true }
  );

  target.addEventListener(
    'click',
    (ev) => {
      if (Date.now() - hostState.lastSwipeTs < 120) return;
      if (isInsideIframe && hasActiveTextSelection(doc)) return;
      if (ev.target && typeof ev.target.closest === 'function' && ev.target.closest('a[href]')) {
        return;
      }
      const ratio = computeTapViewportRatio(ev, doc, isInsideIframe);
      if (ratio < 0.3) notifyNative('onTapZone', ['left']);
      else if (ratio > 0.7) notifyNative('onTapZone', ['right']);
      else notifyNative('onTapZone', ['center']);
    },
    { capture: true }
  );
}

function attachDocumentInteractionListeners(doc) {
  attachInteractionListeners(doc, doc, true);
}

if (stageEl) {
  attachInteractionListeners(stageEl, document, false);
}

const HIGHLIGHT_COLOR_MAP = {
  yellow: 'rgba(255, 224, 130, 0.55)',
  blue: 'rgba(144, 202, 249, 0.52)',
  green: 'rgba(165, 214, 167, 0.52)',
  pink: 'rgba(244, 143, 177, 0.50)',
};

function resolveHighlightPaintColor(color) {
  const key = String(color || 'yellow').trim().toLowerCase();
  if (Object.prototype.hasOwnProperty.call(HIGHLIGHT_COLOR_MAP, key)) {
    return HIGHLIGHT_COLOR_MAP[key];
  }
  return color || HIGHLIGHT_COLOR_MAP.yellow;
}

async function applyHighlightsToView() {
  if (!view || !hostState.isOpened) return;
  for (const prevCfi of Array.from(hostState.activeHighlightIds)) {
    try {
      await view.deleteAnnotation({ value: prevCfi });
    } catch (_e) {}
  }
  hostState.activeHighlightIds.clear();

  for (const hl of hostState.highlights) {
    if (!hl || !hl.startCfi) continue;
    try {
      await view.addAnnotation({
        value: hl.startCfi,
        color: resolveHighlightPaintColor(hl.color),
        id: hl.id || '',
      });
      hostState.activeHighlightIds.add(hl.startCfi);
    } catch (_e) {}
  }
}

let lastLoggedSpine = -1;
let chapterNavStartTs = 0;

view.addEventListener('omni-chapter-nav-start', () => {
  chapterNavStartTs = performance.now();
});

view.addEventListener('load', ({ detail }) => {
  if (detail && detail.doc) {
    attachDocumentInteractionListeners(detail.doc);
  }
  if (typeof detail?.index === 'number' && detail.index !== lastLoggedSpine) {
    const dt = chapterNavStartTs > 0 ? Math.round(performance.now() - chapterNavStartTs) : -1;
    lastLoggedSpine = detail.index;
    if (dt >= 0) {
      const preloaded = Boolean(view?.renderer?.lastSwapPreloaded);
      console.log(`[OmniFoliateHost] chapterSwap(spine=${detail.index}, dtMs=${dt}, preloaded=${preloaded})`);
    }
    chapterNavStartTs = 0;
  }
});

view.addEventListener('create-overlay', () => {
  applyHighlightsToView();
});

view.addEventListener('draw-annotation', ({ detail }) => {
  if (!detail || typeof detail.draw !== 'function') return;
  const color = detail.annotation?.color || '#FFE082';
  detail.draw(Overlayer.highlight, { color });
});

view.addEventListener('relocate', ({ detail }) => {
  if (!detail) return;
  const cfi = detail.cfi || '';
  const spineIndex = typeof detail.section?.current === 'number'
    ? detail.section.current
    : (typeof detail.index === 'number' ? detail.index : 0);
  const chapterTitle = String(detail.tocItem?.label || '').trim();
  const fraction = typeof detail.fraction === 'number' ? Math.max(0, Math.min(1, detail.fraction)) : 0;
  const rendererPages = view.renderer?.pages;
  const pageTotal = typeof rendererPages === 'number' && rendererPages >= 3
    ? Math.max(1, rendererPages - 2)
    : Math.max(1, Number(detail.location?.total ?? 1));
  const pageCurrent = typeof rendererPages === 'number' && rendererPages >= 3
    ? Math.max(0, Math.min(pageTotal - 1, (view.renderer?.page ?? 1) - 1))
    : Math.max(0, Number(detail.location?.current ?? 0));
  const anchorText = (detail.range?.toString?.() || '').trim().replace(/\s+/g, ' ').slice(0, 48);
  hostState.lastMarginalState = {
    chapterTitle,
    pageCurrent,
    pageTotal,
    fraction,
  };
  updateMarginals();

  const b = getBridge();
  if (b && typeof b.onRelocate === 'function') {
    notifyNative('onRelocate', [
      cfi,
      spineIndex,
      chapterTitle,
      pageCurrent,
      pageTotal,
      fraction,
      anchorText,
    ]);
  } else {
    notifyNative('onLocationChanged', [
      cfi,
      pageCurrent,
      pageTotal,
      fraction,
      anchorText,
    ]);
  }
});

function normalizeMetadataText(value) {
  if (typeof value === 'string') return value.trim();
  if (Array.isArray(value)) {
    return value
      .map((item) => normalizeMetadataText(item))
      .filter((item) => item.length > 0)
      .join('、');
  }
  if (value && typeof value === 'object') {
    if (typeof value.name === 'string') return value.name.trim();
    const firstStr = Object.values(value).find((v) => typeof v === 'string' && v.trim().length > 0);
    if (typeof firstStr === 'string') return firstStr.trim();
  }
  return '';
}

function blobToDataUrl(blob, maxBytes = 2 * 1024 * 1024) {
  return new Promise((resolve) => {
    if (!blob || typeof blob.size !== 'number' || blob.size <= 0 || blob.size > maxBytes) {
      resolve('');
      return;
    }
    try {
      const reader = new FileReader();
      reader.onloadend = () => resolve(typeof reader.result === 'string' ? reader.result : '');
      reader.onerror = () => resolve('');
      reader.readAsDataURL(blob);
    } catch (_e) {
      resolve('');
    }
  });
}

async function emitBookMetadataAsync(book) {
  if (!book) return;
  try {
    const meta = book.metadata || {};
    const title = normalizeMetadataText(meta.title);
    const author = normalizeMetadataText(meta.author);
    let coverDataUrl = '';
    if (typeof book.getCover === 'function') {
      try {
        const coverBlob = await book.getCover();
        if (coverBlob) {
          coverDataUrl = await blobToDataUrl(coverBlob);
        }
      } catch (_coverErr) {}
    }
    if (title || author || coverDataUrl) {
      notifyNative('onBookMetadata', [JSON.stringify({ title, author, coverDataUrl })]);
    }
  } catch (_e) {}
}

function formatOpenError(err, fmt) {
  const raw = String(err?.message || err || `Unknown ${fmt} error`);
  if (/drm|encrypt|unsupported\s+encryption|huff/i.test(raw)) {
    return '此书籍受 DRM 保护或使用不支持的加密格式，暂无法打开';
  }
  return raw;
}

async function createBookInstance(opts, fmt) {
  if (fmt === 'MOBI' || fmt === 'AZW3') {
    const rawUrl = typeof opts.rawBookUrl === 'string' && opts.rawBookUrl.trim().length > 0
      ? opts.rawBookUrl.trim()
      : 'https://epub.omnireader.local/__omni_raw/book.mobi';
    const res = await fetch(rawUrl);
    if (!res.ok) {
      throw new Error(`Failed to fetch ${fmt} raw stream: HTTP ${res.status}`);
    }
    const blob = await res.blob();
    const [{ MOBI }, fflate] = await Promise.all([
      import('./vendor/foliate-js/mobi.js'),
      import('./vendor/foliate-js/vendor/fflate.js'),
    ]);
    return await new MOBI({ unzlib: fflate.unzlibSync }).open(blob);
  }
  if (fmt === 'FB2') {
    const rawUrl = typeof opts.rawBookUrl === 'string' && opts.rawBookUrl.trim().length > 0
      ? opts.rawBookUrl.trim()
      : 'https://epub.omnireader.local/__omni_raw/book.fb2';
    const res = await fetch(rawUrl);
    if (!res.ok) {
      throw new Error(`Failed to fetch FB2 raw stream: HTTP ${res.status}`);
    }
    const blob = await res.blob();
    const { makeFB2 } = await import('./vendor/foliate-js/fb2.js');
    return await makeFB2(blob);
  }
  const loader = makeNativeExtractedLoader(
    opts.bookBaseUrl || DEFAULT_BOOK_BASE_URL,
    opts.entrySizes || null
  );
  return await new EPUB(loader).init();
}

let openBookSeq = 0;

async function openBook(opts = {}) {
  const mySeq = ++openBookSeq;
  const fmt = String(opts.format || 'EPUB').trim().toUpperCase();
  try {
    if (hostState.isOpened) {
      view.close();
      hostState.isOpened = false;
    }
    if (hostState.book && typeof hostState.book.destroy === 'function') {
      try { hostState.book.destroy(); } catch (_e) {}
    }
    hostState.book = null;
    if (opts.config) {
      Object.assign(hostState.config, opts.config);
    }
    if (Array.isArray(opts.highlights)) {
      hostState.highlights = opts.highlights;
    }

    const book = await createBookInstance(opts, fmt);
    if (mySeq !== openBookSeq) {
      if (book && typeof book.destroy === 'function') {
        try { book.destroy(); } catch (_e) {}
      }
      return false;
    }
    hostState.book = book;
    await view.open(book);
    if (mySeq !== openBookSeq) {
      return false;
    }
    hostState.isOpened = true;
    hostState.lastAppliedConfig = null;

    applyRendererAttributesAndStyles(true);

    const flatToc = flattenTocItems(book.toc || [], book);
    notifyNative('onTocLoaded', [JSON.stringify(flatToc)]);
    if (fmt === 'MOBI' || fmt === 'AZW3' || fmt === 'FB2') {
      emitBookMetadataAsync(book);
    }

    const lastLocation = opts.lastLocation && String(opts.lastLocation).trim().length > 0
      ? String(opts.lastLocation).trim()
      : null;

    let openedInitial = false;
    if (lastLocation) {
      try {
        const resolved = view.resolveNavigation(lastLocation);
        if (resolved && typeof resolved.index === 'number' && resolved.index >= 0 && resolved.index < book.sections.length) {
          await view.init({ lastLocation, showTextStart: false });
          if (mySeq !== openBookSeq) return false;
          openedInitial = (view.renderer?.getContents?.()?.length || 0) > 0;
        }
      } catch (locErr) {
        console.warn('[OmniFoliateHost] Failed to restore lastLocation, falling back:', lastLocation, locErr);
      }
    }
    if (!openedInitial) {
      await view.init({ lastLocation: null, showTextStart: true });
      if (mySeq !== openBookSeq) return false;
      if ((view.renderer?.getContents?.()?.length || 0) === 0 && book.sections.length > 0) {
        await view.goTo(0);
        if (mySeq !== openBookSeq) return false;
      }
    }

    await applyHighlightsToView();
    if (mySeq !== openBookSeq) return false;
    const totalPages = Math.max(1, (view.renderer?.pages ?? 3) - 2);
    notifyNative('onReady', [totalPages]);
    return true;
  } catch (err) {
    if (mySeq !== openBookSeq) return false;
    console.error('[OmniFoliateHost] openBook failed:', err);
    notifyNative('onError', [formatOpenError(err, fmt)]);
    return false;
  }
}

function applyConfig(cfg = {}) {
  Object.assign(hostState.config, cfg);
  applyRendererAttributesAndStyles();
  return Math.max(1, view.renderer?.pages ?? 1);
}

async function goTo(target) {
  if (!hostState.isOpened || target === undefined || target === null) return false;
  try {
    view.dispatchEvent(new CustomEvent('omni-chapter-nav-start'));
    await view.goTo(target);
    return true;
  } catch (err) {
    console.warn('[OmniFoliateHost] goTo failed:', target, err);
    return false;
  }
}

async function goToCfi(cfi) {
  return goTo(cfi);
}

async function goToFragment(fragmentId) {
  if (!hostState.isOpened || !fragmentId) return false;
  const clean = String(fragmentId).replace(/^#/, '');
  const contents = view.renderer?.getContents?.() || [];
  if (contents.length > 0 && contents[0].doc) {
    const doc = contents[0].doc;
    const el = doc.getElementById(clean) || doc.querySelector(`[name="${CSS.escape(clean)}"]`);
    if (el) {
      const cfi = view.getCFI(contents[0].index, (() => {
        const r = doc.createRange();
        r.selectNodeContents(el);
        return r;
      })());
      return goTo(cfi);
    }
  }
  return false;
}

function getPageKey() {
  const renderer = view?.renderer;
  if (!renderer) return '';
  const idx = Number.isFinite(renderer.index) ? renderer.index : -1;
  const page = Number.isFinite(renderer.page) ? renderer.page : -1;
  const pages = Number.isFinite(renderer.pages) ? renderer.pages : -1;
  return `${idx}:${page}:${pages}`;
}

function hasAnyTextSelection() {
  if (!hostState.isOpened) return false;
  const contents = view?.renderer?.getContents?.() || [];
  for (const item of contents) {
    if (hasActiveTextSelection(item?.doc)) return true;
  }
  return false;
}

async function nextPage() {
  if (!hostState.isOpened) return false;
  const before = getPageKey();
  chapterNavStartTs = performance.now();
  await view.next();
  const moved = getPageKey() !== before;
  if (!moved && hostState.config.nativeTurnOverlay === true) {
    notifyNative('onBoundaryReached', ['next']);
  }
  return moved;
}

async function prevPage() {
  if (!hostState.isOpened) return false;
  const before = getPageKey();
  chapterNavStartTs = performance.now();
  await view.prev();
  const moved = getPageKey() !== before;
  if (!moved && hostState.config.nativeTurnOverlay === true) {
    notifyNative('onBoundaryReached', ['prev']);
  }
  return moved;
}

async function restoreHighlights(highlights) {
  hostState.highlights = Array.isArray(highlights) ? highlights : [];
  await applyHighlightsToView();
  return hostState.highlights.length;
}

function getSelectionInfo() {
  if (!hostState.isOpened) return null;
  const contents = view.renderer?.getContents?.() || [];
  for (const item of contents) {
    const doc = item.doc;
    const sel = doc?.defaultView?.getSelection?.();
    if (!sel || sel.isCollapsed || sel.rangeCount === 0) continue;
    const text = sel.toString().trim();
    if (!text) continue;
    const range = sel.getRangeAt(0).cloneRange();
    const cfi = view.getCFI(item.index, range);
    return {
      sectionIndex: typeof item.index === 'number' ? item.index : 0,
      selectedText: text,
      cfi: cfi || null,
    };
  }
  return null;
}

async function createHighlightFromSelection(color = 'yellow') {
  if (!hostState.isOpened) return null;
  const contents = view.renderer?.getContents?.() || [];
  for (const item of contents) {
    const doc = item.doc;
    const sel = doc?.defaultView?.getSelection?.();
    if (!sel || sel.isCollapsed || sel.rangeCount === 0) continue;
    const text = sel.toString().trim();
    if (!text) continue;
    const range = sel.getRangeAt(0).cloneRange();
    const cfi = view.getCFI(item.index, range);
    if (!cfi) continue;
    sel.removeAllRanges();
    const normColor = String(color || 'yellow').trim().toLowerCase();
    hostState.highlights = hostState.highlights.concat([
      { id: `hl-${Date.now()}`, startCfi: cfi, endCfi: cfi, color: normColor, quote: text },
    ]);
    await applyHighlightsToView();
    notifyNative('onHighlightCreated', [cfi, cfi, text, normColor]);
    return { startCfi: cfi, endCfi: cfi, selectedText: text, color: normColor };
  }
  return null;
}

async function findAndScrollToText(sectionIndex, snippet, approxRatio = 0) {
  if (!hostState.isOpened) return false;
  try {
    const targetIdx = Math.max(0, Number(sectionIndex) || 0);
    const currentRendererIdx = view.renderer?.index;
    if (currentRendererIdx !== targetIdx) {
      await goTo({ index: targetIdx, anchor: Math.max(0, Math.min(1, Number(approxRatio) || 0)) });
      await new Promise((resolve) => setTimeout(resolve, 60));
    }

    const rawSnippet = String(snippet || '').replace(/^…|…$/g, '').trim();
    const queryCandidates = [];
    if (rawSnippet.length > 0) {
      queryCandidates.push(rawSnippet);
      if (rawSnippet.length > 18) {
        queryCandidates.push(rawSnippet.slice(0, 18));
        queryCandidates.push(rawSnippet.slice(Math.max(0, Math.floor(rawSnippet.length / 2) - 8), Math.min(rawSnippet.length, Math.floor(rawSnippet.length / 2) + 8)));
      }
    }

    const contents = view.renderer?.getContents?.() || [];
    for (const item of contents) {
      if (typeof item.index === 'number' && item.index !== targetIdx) continue;
      const doc = item.doc;
      if (!doc || !doc.body || queryCandidates.length === 0) continue;

      const walker = doc.createTreeWalker(doc.body, NodeFilter.SHOW_TEXT);
      const nodes = [];
      let fullText = '';
      let node;
      while ((node = walker.nextNode())) {
        const val = node.nodeValue || '';
        if (val.length === 0) continue;
        nodes.push({ node, start: fullText.length, end: fullText.length + val.length });
        fullText += val;
      }

      const fullLower = fullText.toLowerCase();
      let matchStart = -1;
      let matchLen = 0;
      for (const candidate of queryCandidates) {
        const needle = candidate.trim().toLowerCase();
        if (!needle) continue;
        const found = fullLower.indexOf(needle);
        if (found >= 0) {
          matchStart = found;
          matchLen = needle.length;
          break;
        }
      }

      if (matchStart >= 0 && matchLen > 0) {
        const matchEnd = matchStart + matchLen;
        let startNode = null;
        let startOffset = 0;
        let endNode = null;
        let endOffset = 0;
        for (const entry of nodes) {
          if (!startNode && matchStart >= entry.start && matchStart < entry.end) {
            startNode = entry.node;
            startOffset = matchStart - entry.start;
          }
          if (matchEnd > entry.start && matchEnd <= entry.end) {
            endNode = entry.node;
            endOffset = matchEnd - entry.start;
            break;
          }
        }
        if (startNode && endNode) {
          const range = doc.createRange();
          range.setStart(startNode, startOffset);
          range.setEnd(endNode, endOffset);
          const cfi = view.getCFI(item.index, range);
          if (cfi) {
            await goTo(cfi);
            try {
              const pulseCfi = cfi;
              await view.addAnnotation({
                value: pulseCfi,
                color: 'rgba(27, 136, 238, 0.36)',
                id: '__search_pulse__',
              });
              setTimeout(() => {
                view.deleteAnnotation({ value: pulseCfi }).catch(() => {});
              }, 1400);
            } catch (_pulseErr) {}
            return true;
          }
        }
      }
    }

    return await goTo({
      index: targetIdx,
      anchor: Math.max(0, Math.min(1, Number(approxRatio) || 0)),
    });
  } catch (err) {
    console.warn('[OmniFoliateHost] findAndScrollToText failed:', err);
    return false;
  }
}

let activeTtsHighlightCfi = null;

async function clearTtsHighlight() {
  if (!activeTtsHighlightCfi || !view) return;
  try {
    await view.deleteAnnotation({ value: activeTtsHighlightCfi });
  } catch (_err) {}
  activeTtsHighlightCfi = null;
}

async function highlightTtsSentence(snippet, followReading = true) {
  if (!hostState.isOpened || !view) return false;
  try {
    await clearTtsHighlight();
    const needle = String(snippet || '').replace(/\s+/g, ' ').trim().slice(0, 32).toLowerCase();
    if (!needle) return false;
    const contents = view.renderer?.getContents?.() || [];
    for (const item of contents) {
      const doc = item.doc;
      if (!doc || !doc.body) continue;
      const walker = doc.createTreeWalker(doc.body, NodeFilter.SHOW_TEXT);
      const nodes = [];
      let fullText = '';
      let node;
      while ((node = walker.nextNode())) {
        const val = node.nodeValue || '';
        if (val.length === 0) continue;
        nodes.push({ node, start: fullText.length, end: fullText.length + val.length });
        fullText += val;
      }
      const idx = fullText.toLowerCase().indexOf(needle);
      if (idx < 0) continue;
      const endIdx = idx + needle.length;
      let startNode = null;
      let startOffset = 0;
      let endNode = null;
      let endOffset = 0;
      for (const entry of nodes) {
        if (!startNode && idx >= entry.start && idx < entry.end) {
          startNode = entry.node;
          startOffset = idx - entry.start;
        }
        if (endIdx > entry.start && endIdx <= entry.end) {
          endNode = entry.node;
          endOffset = endIdx - entry.start;
          break;
        }
      }
      if (startNode && endNode) {
        const range = doc.createRange();
        range.setStart(startNode, startOffset);
        range.setEnd(endNode, endOffset);
        const cfi = view.getCFI(item.index, range);
        if (cfi) {
          activeTtsHighlightCfi = cfi;
          if (followReading) {
            await goTo(cfi);
          }
          await view.addAnnotation({
            value: cfi,
            color: 'rgba(27, 136, 238, 0.22)',
            id: '__tts_sentence__',
          });
          return true;
        }
      }
    }
    return false;
  } catch (_err) {
    return false;
  }
}

const hostApi = {
  version: 4,
  engine: 'foliate-js',
  isReady: true,
  openBook,
  applyConfig,
  goTo,
  goToCfi,
  goToFragment,
  nextPage,
  prevPage,
  getPageKey,
  hasTextSelection: hasAnyTextSelection,
  getSelectionInfo,
  restoreHighlights,
  createHighlightFromSelection,
  findAndScrollToText,
  highlightTtsSentence,
  clearTtsHighlight,
  extractChapterText: async (spineIndex) => {
    try {
      const sections = hostState.book?.sections;
      if (!Array.isArray(sections) || spineIndex < 0 || spineIndex >= sections.length) return '';
      const sec = sections[spineIndex];
      if (!sec || typeof sec.createDocument !== 'function') return '';
      const doc = await sec.createDocument();
      return String(doc?.body?.textContent || '').replace(/\s+/g, ' ').trim();
    } catch (_e) {
      return '';
    }
  },
  getLayoutMetrics: () => {
    const renderer = view?.renderer;
    const metrics = renderer && typeof renderer.getLayoutMetrics === 'function'
      ? renderer.getLayoutMetrics()
      : null;
    return {
      innerWidth: window.innerWidth || 0,
      innerHeight: window.innerHeight || 0,
      visualViewportScale: window.visualViewport?.scale ?? 1,
      stageWidth: stageEl?.clientWidth ?? 0,
      stageHeight: stageEl?.clientHeight ?? 0,
      config: { ...hostState.config },
      renderer: metrics,
    };
  },
};

window.OmniFoliateHost = hostApi;
window.OmniEpubRuntime = hostApi;

{
  let resizeSnapTimer = null;
  const scheduleResizeSnap = () => {
    if (hostState.config.flow === 'scrolled') return;
    if (resizeSnapTimer !== null) clearTimeout(resizeSnapTimer);
    resizeSnapTimer = setTimeout(() => {
      resizeSnapTimer = null;
      const renderer = view?.renderer;
      if (hostState.isOpened && renderer && typeof renderer.snapToNearestPage === 'function') {
        renderer.snapToNearestPage();
      }
    }, 80);
  };
  window.addEventListener('resize', scheduleResizeSnap);
  if (window.visualViewport && typeof window.visualViewport.addEventListener === 'function') {
    window.visualViewport.addEventListener('resize', scheduleResizeSnap);
  }
}

if (window.__OMNI_PENDING_CONFIG__) {
  Object.assign(hostState.config, window.__OMNI_PENDING_CONFIG__);
  window.__OMNI_PENDING_CONFIG__ = null;
}

notifyNative('onHostReady', []);

if (window.__OMNI_PENDING_OPEN__) {
  const pending = window.__OMNI_PENDING_OPEN__;
  window.__OMNI_PENDING_OPEN__ = null;
  openBook(pending);
}
