(function (globalScope) {
  'use strict';

  var CFI_REGEX = /^epubcfi\(\/6\/(\d+)(?:\[([^\]]+)\])?!(\/[^:]+)(?::(\d+))?\)$/;
  var TOUCH_SLOP = 10;
  var COMMIT_DISTANCE_RATIO = 0.08;
  var COMMIT_VELOCITY_THRESHOLD = 320;
  var PULL_BACK_CANCEL_DISTANCE = 12;
  var LAST_MOVE_UPDATE_SLOP = 3;
  var MAX_RUBBER_BAND_RATIO = 0.16;
  var RUBBER_BAND_DAMPING_RATIO = 0.42;
  var MIN_ANIM_DURATION_MS = 120;
  var MAX_ANIM_DURATION_MS = 260;
  var CROSS_CHAPTER_COOLDOWN_MS = 280;

  function buildEpubCfi(spineIndex, elementSteps, charOffset, idAssertion) {
    var spineStep = (spineIndex + 1) * 2;
    var assertion = idAssertion ? '[' + idAssertion + ']' : '';
    var steps = elementSteps && elementSteps.length > 0 ? elementSteps : [4, 2];
    var safeOffset = typeof charOffset === 'number' && charOffset >= 0 ? Math.floor(charOffset) : 0;
    return 'epubcfi(/6/' + spineStep + assertion + '!/' + steps.join('/') + '/1:' + safeOffset + ')';
  }

  function parseEpubCfi(cfi) {
    if (typeof cfi !== 'string') return { valid: false };
    var m = CFI_REGEX.exec(cfi.trim());
    if (!m) return { valid: false };
    var spineStep = parseInt(m[1], 10);
    if (!isFinite(spineStep) || spineStep < 2 || spineStep % 2 !== 0) return { valid: false };
    var segments = m[3].split('/').filter(function (s) { return s.length > 0; });
    var steps = [];
    for (var i = 0; i < segments.length; i++) {
      var clean = segments[i].replace(/\[[^\]]*\]$/, '');
      if (!/^\d+$/.test(clean)) return { valid: false };
      steps.push(parseInt(clean, 10));
    }
    if (steps.length === 0) return { valid: false };
    return {
      valid: true,
      spineIndex: spineStep / 2 - 1,
      spineStep: spineStep,
      idAssertion: m[2] || null,
      steps: steps,
      charOffset: m[4] !== undefined ? parseInt(m[4], 10) : 0
    };
  }

  var THEMES = {
    light: { bg: '#FFFFFF', fg: '#1F2937', link: '#2563EB' },
    sepia: { bg: '#F6F1E7', fg: '#3B2F2F', link: '#9A3412' },
    dark: { bg: '#111827', fg: '#E5E7EB', link: '#60A5FA' }
  };

  var state = {
    spineIndex: 0,
    spineId: null,
    theme: 'sepia',
    fontSizePx: 18,
    lineHeight: 1.6,
    columnCount: 1,
    marginPx: 24,
    pageInChapter: 0,
    totalPagesInChapter: 1,
    highlights: [],
    listenersAttached: false,
    resizeObserver: null,
    lastSwipeTs: 0,
    lastBoundaryTs: 0,
    touchStartX: 0,
    touchStartY: 0,
    touchStartTime: 0,
    touchActive: false,
    touchMovedPastSlop: false,
    touchLockedDir: null,
    lastTouchDx: 0,
    lastRawDx: 0,
    lastMoveSign: 0,
    peakSameDirDx: 0,
    touchSamples: [],
    revealed: false,
    revealTimer: null
  };

  function bridge() {
    return globalScope.OmniEpubBridge || null;
  }

  function notify(method, args) {
    var b = bridge();
    if (b && typeof b[method] === 'function') {
      try {
        b[method].apply(b, args);
      } catch (_e) {}
    }
  }

  function ensureStyleElement() {
    var id = 'omni-epub-runtime-style';
    var el = document.getElementById(id);
    if (!el) {
      el = document.createElement('style');
      el.id = id;
      (document.head || document.documentElement).appendChild(el);
    }
    return el;
  }

  /**
   * foliate-js / carrel fixed-viewport column geometry:
   * - column-gap = 2 * sidePadding
   * - 1-column width = vw - 2 * sidePadding => stride = colWidth + gap = vw
   * - 2-column width = (vw - 4 * sidePadding) / 2 => 2-col stride = 2 * colWidth + 2 * gap = vw
   * Ensures every page jump is strictly an exact integer multiple of viewport width (zero cumulative drift).
   */
  function computeViewportMetrics() {
    var vw = Math.max(1, globalScope.innerWidth || document.documentElement.clientWidth || 360);
    var vh = Math.max(1, globalScope.innerHeight || document.documentElement.clientHeight || 640);
    var sidePadding = Math.max(8, Math.min(state.marginPx, Math.floor(vw * 0.12)));
    var gap = sidePadding * 2;
    var colWidth = state.columnCount === 2
      ? Math.max(100, (vw - sidePadding * 4) / 2)
      : Math.max(100, vw - sidePadding * 2);
    return { vw: vw, vh: vh, sidePadding: sidePadding, gap: gap, colWidth: colWidth };
  }

  function injectCss() {
    var t = THEMES[state.theme] || THEMES.sepia;
    var m = computeViewportMetrics();
    var vPad = Math.max(48, m.sidePadding * 2 + 16);
    var css = [
      ':root {',
      '  --omni-v-padding: ' + vPad + 'px;',
      '}',
      'html, body {',
      '  margin: 0 !important;',
      '  padding: 0 !important;',
      '  width: 100% !important;',
      '  height: 100% !important;',
      '  background: ' + t.bg + ' !important;',
      '  color: ' + t.fg + ' !important;',
      '  font-size: ' + state.fontSizePx + 'px !important;',
      '  line-height: ' + state.lineHeight + ' !important;',
      '  overflow: hidden !important;',
      '  box-sizing: border-box !important;',
      '  -webkit-touch-callout: none;',
      '}',
      'html {',
      '  width: ' + m.vw + 'px !important;',
      '  height: ' + m.vh + 'px !important;',
      '}',
      'body {',
      '  width: ' + m.vw + 'px !important;',
      '  height: ' + m.vh + 'px !important;',
      '  padding: ' + m.sidePadding + 'px ' + m.sidePadding + 'px !important;',
      '  column-width: ' + m.colWidth + 'px !important;',
      '  column-gap: ' + m.gap + 'px !important;',
      '  column-fill: auto !important;',
      '  opacity: ' + (state.revealed ? '1' : '0') + ';',
      '  transition: opacity 110ms ease-out;',
      '  will-change: transform, opacity;',
      '}',
      'a { color: ' + t.link + ' !important; }',
      'img, svg, image, figure, picture {',
      '  max-width: 100% !important;',
      '  max-height: calc(100vh - var(--omni-v-padding, 64px)) !important;',
      '  width: auto !important;',
      '  height: auto !important;',
      '  object-fit: contain !important;',
      '  display: block !important;',
      '  margin: 0 auto !important;',
      '  break-inside: avoid !important;',
      '  page-break-inside: avoid !important;',
      '  -webkit-user-drag: none !important;',
      '}',
      'pre, code, table {',
      '  max-width: 100% !important;',
      '  break-inside: avoid !important;',
      '  page-break-inside: avoid !important;',
      '}',
      'mark.omni-highlight { border-radius: 2px; padding: 0 1px; }'
    ].join('\n');
    ensureStyleElement().textContent = css;
  }

  function recalculatePages() {
    var vw = Math.max(1, globalScope.innerWidth || document.documentElement.clientWidth || 360);
    var docScrollW = document.documentElement ? document.documentElement.scrollWidth : vw;
    var bodyScrollW = document.body ? document.body.scrollWidth : vw;
    var scrollW = Math.max(vw, docScrollW || vw, bodyScrollW || vw);
    var computed = Math.max(1, Math.ceil((scrollW - 2) / vw));
    state.totalPagesInChapter = computed;
    if (state.pageInChapter >= state.totalPagesInChapter) {
      state.pageInChapter = state.totalPagesInChapter - 1;
    }
    return state.totalPagesInChapter;
  }

  function getElementSteps(node) {
    var el = node && node.nodeType === 1 ? node : (node ? node.parentElement : null);
    var steps = [];
    while (el && el !== document.body && el !== document.documentElement) {
      var parent = el.parentElement;
      if (!parent) break;
      var idx = 0;
      for (var i = 0; i < parent.children.length; i++) {
        if (parent.children[i] === el) {
          idx = i;
          break;
        }
      }
      steps.unshift((idx + 1) * 2);
      el = parent;
    }
    steps.unshift(4);
    return steps;
  }

  function resolveNodeBySteps(steps) {
    var current = document.body;
    if (!current || !steps || steps.length === 0) return document.body;
    var startIdx = steps[0] === 4 ? 1 : 0;
    for (var i = startIdx; i < steps.length; i++) {
      var step = steps[i];
      if (step % 2 !== 0) break;
      var childIdx = step / 2 - 1;
      if (!current.children || childIdx < 0 || childIdx >= current.children.length) break;
      current = current.children[childIdx];
    }
    return current;
  }

  function computeCurrentVisibleCfi() {
    var candidates = document.body ? document.body.querySelectorAll('p, h1, h2, h3, h4, li, blockquote, div, figure, img') : [];
    var target = null;
    for (var i = 0; i < candidates.length; i++) {
      var rect = candidates[i].getBoundingClientRect();
      if (rect.width > 0 && rect.height > 0 && rect.right > 0 && rect.left >= -4) {
        target = candidates[i];
        break;
      }
    }
    var steps = target ? getElementSteps(target) : [4, 2];
    var anchor = target ? (target.textContent || '').trim().slice(0, 32) : '';
    return {
      cfi: buildEpubCfi(state.spineIndex, steps, 0, state.spineId),
      anchorText: anchor
    };
  }

  function emitCurrentLocation() {
    var loc = computeCurrentVisibleCfi();
    var progress = state.totalPagesInChapter <= 1 ? 0 : state.pageInChapter / (state.totalPagesInChapter - 1);
    notify('onLocationChanged', [
      loc.cfi,
      state.pageInChapter,
      state.totalPagesInChapter,
      progress,
      loc.anchorText
    ]);
    return loc.cfi;
  }

  function reveal() {
    if (state.revealTimer) {
      clearTimeout(state.revealTimer);
      state.revealTimer = null;
    }
    state.revealed = true;
    if (document.body) {
      var applyReveal = function () {
        if (document.body) document.body.style.opacity = '1';
      };
      if (typeof globalScope.requestAnimationFrame === 'function') {
        globalScope.requestAnimationFrame(applyReveal);
      } else {
        applyReveal();
      }
    }
  }

  function computeProportionalDurationMs(remainingDistance, vw) {
    var safeVw = Math.max(1, vw);
    var ratio = Math.max(0, Math.min(1, Math.abs(remainingDistance) / safeVw));
    var raw = Math.round(MAX_ANIM_DURATION_MS * ratio);
    return Math.max(MIN_ANIM_DURATION_MS, Math.min(MAX_ANIM_DURATION_MS, raw));
  }

  function applyDragVisualTransform(dx, animate, durationMs) {
    if (!document.body) return;
    if (animate) {
      var dur = typeof durationMs === 'number' ? durationMs : 180;
      document.body.style.transition = 'transform ' + dur + 'ms cubic-bezier(0.22, 1, 0.36, 1), opacity 110ms ease-out';
    } else {
      document.body.style.transition = 'opacity 110ms ease-out';
    }
    document.body.style.transform = dx === 0 ? 'translate3d(0,0,0)' : 'translate3d(' + dx.toFixed(1) + 'px,0,0)';
  }

  function scrollToPage(pageIdx) {
    recalculatePages();
    var clamped = Math.max(0, Math.min(pageIdx, state.totalPagesInChapter - 1));
    state.pageInChapter = clamped;
    var vw = Math.max(1, globalScope.innerWidth || document.documentElement.clientWidth || 360);
    applyDragVisualTransform(0, false);
    if (typeof globalScope.scrollTo === 'function') {
      globalScope.scrollTo(clamped * vw, 0);
    }
    reveal();
    return emitCurrentLocation();
  }

  function scrollToLastPage() {
    recalculatePages();
    return scrollToPage(Math.max(0, state.totalPagesInChapter - 1));
  }

  function goToCfi(cfi) {
    var parsed = parseEpubCfi(cfi);
    if (!parsed.valid) return false;
    var node = resolveNodeBySteps(parsed.steps);
    if (!node) return false;
    recalculatePages();
    var vw = Math.max(1, globalScope.innerWidth || document.documentElement.clientWidth || 360);
    var rect = node.getBoundingClientRect();
    var absLeft = rect.left + (globalScope.scrollX || 0);
    var targetPage = Math.max(0, Math.floor(absLeft / vw));
    scrollToPage(targetPage);
    return true;
  }

  function goToFragment(fragmentId) {
    if (typeof fragmentId !== 'string' || !fragmentId.trim()) {
      scrollToPage(0);
      return false;
    }
    var cleanId = fragmentId.trim().replace(/^#/, '');
    try {
      cleanId = decodeURIComponent(cleanId);
    } catch (_e) {}
    var target = document.getElementById(cleanId);
    if (!target && document.querySelector) {
      var escaped = cleanId.replace(/\\/g, '\\\\').replace(/"/g, '\\"');
      try {
        target = document.querySelector('[name="' + escaped + '"]');
      } catch (_e2) {
        target = null;
      }
    }
    recalculatePages();
    if (!target) {
      scrollToPage(0);
      return false;
    }
    var vw = Math.max(1, globalScope.innerWidth || document.documentElement.clientWidth || 360);
    var rect = target.getBoundingClientRect();
    var absLeft = rect.left + (globalScope.scrollX || 0);
    var targetPage = Math.max(0, Math.floor(absLeft / vw));
    scrollToPage(targetPage);
    return true;
  }

  function syncLayoutAfterMediaOrResize() {
    var prevTotal = state.totalPagesInChapter;
    injectCss();
    var nextTotal = recalculatePages();
    if (nextTotal !== prevTotal) {
      emitCurrentLocation();
    }
    return nextTotal;
  }

  function bindMediaAndResizeWatchers() {
    if (!globalScope.document) return;
    var imgs = document.images || document.querySelectorAll('img');
    for (var i = 0; i < imgs.length; i++) {
      var img = imgs[i];
      if (!img.getAttribute('data-omni-bound')) {
        img.setAttribute('data-omni-bound', '1');
        img.addEventListener('load', syncLayoutAfterMediaOrResize);
        img.addEventListener('error', syncLayoutAfterMediaOrResize);
        if (typeof img.decode === 'function') {
          try {
            img.decode().then(syncLayoutAfterMediaOrResize, syncLayoutAfterMediaOrResize);
          } catch (_e) {}
        }
      }
    }
    if (typeof globalScope.ResizeObserver === 'function' && !state.resizeObserver && document.body) {
      try {
        state.resizeObserver = new globalScope.ResizeObserver(function () {
          syncLayoutAfterMediaOrResize();
        });
        state.resizeObserver.observe(document.body);
      } catch (_e2) {}
    }
  }

  function applyConfig(cfg) {
    var preserve = !cfg || cfg.preservePosition !== false;
    var saved = preserve ? computeCurrentVisibleCfi().cfi : null;
    if (cfg) {
      if (cfg.theme) state.theme = cfg.theme;
      if (typeof cfg.fontSizePx === 'number') state.fontSizePx = cfg.fontSizePx;
      if (typeof cfg.lineHeight === 'number') state.lineHeight = cfg.lineHeight;
      if (cfg.columnCount === 1 || cfg.columnCount === 2) state.columnCount = cfg.columnCount;
      if (typeof cfg.marginPx === 'number') state.marginPx = cfg.marginPx;
      if (typeof cfg.spineIndex === 'number') state.spineIndex = cfg.spineIndex;
      if (cfg.spineId !== undefined) state.spineId = cfg.spineId;
    }
    injectCss();
    bindMediaAndResizeWatchers();
    recalculatePages();
    if (saved) {
      goToCfi(saved);
    }
    return state.totalPagesInChapter;
  }

  function emitBoundaryWithCooldown(direction) {
    var now = Date.now();
    if (now - state.lastBoundaryTs < CROSS_CHAPTER_COOLDOWN_MS) {
      return false;
    }
    state.lastBoundaryTs = now;
    notify('onBoundaryReached', [direction]);
    return true;
  }

  function nextPage() {
    recalculatePages();
    if (state.pageInChapter + 1 < state.totalPagesInChapter) {
      scrollToPage(state.pageInChapter + 1);
      return { moved: true, pageInChapter: state.pageInChapter, totalPagesInChapter: state.totalPagesInChapter };
    }
    emitBoundaryWithCooldown('next');
    return { moved: false, boundary: 'next', totalPagesInChapter: state.totalPagesInChapter };
  }

  function prevPage() {
    recalculatePages();
    if (state.pageInChapter > 0) {
      scrollToPage(state.pageInChapter - 1);
      return { moved: true, pageInChapter: state.pageInChapter, totalPagesInChapter: state.totalPagesInChapter };
    }
    emitBoundaryWithCooldown('prev');
    return { moved: false, boundary: 'prev', totalPagesInChapter: state.totalPagesInChapter };
  }

  function restoreHighlights(highlights) {
    state.highlights = Array.isArray(highlights) ? highlights : [];
    var existing = document.querySelectorAll('mark.omni-highlight');
    for (var i = 0; i < existing.length; i++) {
      var parent = existing[i].parentNode;
      if (parent) {
        while (existing[i].firstChild) parent.insertBefore(existing[i].firstChild, existing[i]);
        parent.removeChild(existing[i]);
      }
    }
    for (var j = 0; j < state.highlights.length; j++) {
      var hl = state.highlights[j];
      var parsed = parseEpubCfi(hl.startCfi);
      if (!parsed.valid) continue;
      var node = resolveNodeBySteps(parsed.steps);
      if (node && hl.quote && node.textContent && node.textContent.indexOf(hl.quote) !== -1) {
        var mark = document.createElement('mark');
        mark.className = 'omni-highlight';
        mark.setAttribute('data-omni-hl', hl.id || '');
        mark.style.backgroundColor = hl.color || '#FFE082';
        mark.textContent = hl.quote;
        node.innerHTML = node.innerHTML.replace(hl.quote, mark.outerHTML);
      }
    }
    return state.highlights.length;
  }

  function createHighlightFromSelection(color) {
    var sel = globalScope.getSelection ? globalScope.getSelection() : null;
    if (!sel || sel.isCollapsed) return null;
    var text = sel.toString().trim();
    if (!text) return null;
    var range = sel.getRangeAt(0);
    var startSteps = getElementSteps(range.startContainer);
    var endSteps = getElementSteps(range.endContainer);
    var startCfi = buildEpubCfi(state.spineIndex, startSteps, range.startOffset, state.spineId);
    var endCfi = buildEpubCfi(state.spineIndex, endSteps, range.endOffset, state.spineId);
    notify('onHighlightCreated', [startCfi, endCfi, text]);
    restoreHighlights(state.highlights.concat([{ id: 'hl-' + Date.now(), startCfi: startCfi, endCfi: endCfi, color: color || '#FFE082', quote: text }]));
    sel.removeAllRanges();
    return { startCfi: startCfi, endCfi: endCfi, selectedText: text };
  }

  function estimateVelocityPxPerSec() {
    if (state.touchSamples.length < 2) return 0;
    var latest = state.touchSamples[state.touchSamples.length - 1];
    var earliest = state.touchSamples[0];
    for (var i = state.touchSamples.length - 2; i >= 0; i--) {
      earliest = state.touchSamples[i];
      if (latest.t - earliest.t >= 80) break;
    }
    var dtSec = Math.max(0.012, (latest.t - earliest.t) / 1000);
    return (latest.x - earliest.x) / dtSec;
  }

  function attachInteractionListeners() {
    if (!globalScope.document || state.listenersAttached) return;
    state.listenersAttached = true;

    document.addEventListener('touchstart', function (ev) {
      if (!ev.touches || ev.touches.length !== 1) {
        state.touchActive = false;
        state.touchLockedDir = null;
        return;
      }
      var sel = globalScope.getSelection ? globalScope.getSelection() : null;
      if (sel && !sel.isCollapsed) {
        state.touchActive = false;
        return;
      }
      state.touchActive = true;
      state.touchMovedPastSlop = false;
      state.touchLockedDir = null;
      state.lastTouchDx = 0;
      state.lastRawDx = 0;
      state.lastMoveSign = 0;
      state.peakSameDirDx = 0;
      state.touchStartX = ev.touches[0].clientX;
      state.touchStartY = ev.touches[0].clientY;
      state.touchStartTime = Date.now();
      state.touchSamples = [{ x: state.touchStartX, t: state.touchStartTime }];
      applyDragVisualTransform(0, false);
    }, true);

    document.addEventListener('touchmove', function (ev) {
      if (!state.touchActive || !ev.touches || ev.touches.length !== 1) return;
      var sel = globalScope.getSelection ? globalScope.getSelection() : null;
      if (sel && !sel.isCollapsed) {
        state.touchActive = false;
        applyDragVisualTransform(0, true, MIN_ANIM_DURATION_MS);
        return;
      }
      var curX = ev.touches[0].clientX;
      var dx = curX - state.touchStartX;
      var dy = ev.touches[0].clientY - state.touchStartY;
      var absX = Math.abs(dx);
      var absY = Math.abs(dy);
      var now = Date.now();
      state.touchSamples.push({ x: curX, t: now });
      if (state.touchSamples.length > 8) state.touchSamples.shift();
      if (absX >= TOUCH_SLOP || absY >= TOUCH_SLOP) {
        state.touchMovedPastSlop = true;
      }
      if (!state.touchLockedDir) {
        if (absX >= TOUCH_SLOP && absX > absY) {
          state.touchLockedDir = dx < 0 ? 'next' : 'prev';
          state.lastRawDx = dx;
          state.lastMoveSign = dx < 0 ? -1 : 1;
        } else {
          return;
        }
      }
      var stepDelta = dx - state.lastRawDx;
      if (Math.abs(stepDelta) >= LAST_MOVE_UPDATE_SLOP) {
        state.lastMoveSign = stepDelta > 0 ? 1 : -1;
        state.lastRawDx = dx;
      }
      var vw = Math.max(1, globalScope.innerWidth || 360);
      var clampedDx = state.touchLockedDir === 'next' ? Math.min(0, dx) : Math.max(0, dx);
      if (Math.abs(clampedDx) > state.peakSameDirDx) {
        state.peakSameDirDx = Math.abs(clampedDx);
      }
      var atEdge = (state.touchLockedDir === 'next' && state.pageInChapter + 1 >= state.totalPagesInChapter) ||
        (state.touchLockedDir === 'prev' && state.pageInChapter <= 0);
      var visualDx = clampedDx;
      if (atEdge) {
        var maxPull = vw * MAX_RUBBER_BAND_RATIO;
        var damping = Math.max(1, vw * RUBBER_BAND_DAMPING_RATIO);
        var mag = maxPull * (1 - Math.exp(-Math.abs(clampedDx) / damping));
        visualDx = state.touchLockedDir === 'next' ? -mag : mag;
      }
      state.lastTouchDx = clampedDx;
      applyDragVisualTransform(visualDx, false);
    }, true);

    document.addEventListener('touchend', function (ev) {
      if (!state.touchActive || !ev.changedTouches || ev.changedTouches.length === 0) {
        state.touchActive = false;
        state.touchLockedDir = null;
        return;
      }
      var lockedDir = state.touchLockedDir;
      var movedPastSlop = state.touchMovedPastSlop;
      state.touchActive = false;
      state.touchLockedDir = null;
      var sel = globalScope.getSelection ? globalScope.getSelection() : null;
      if (sel && !sel.isCollapsed) {
        applyDragVisualTransform(0, true, MIN_ANIM_DURATION_MS);
        return;
      }
      var endX = ev.changedTouches[0].clientX;
      var dx = endX - state.touchStartX;
      var dy = ev.changedTouches[0].clientY - state.touchStartY;
      state.touchSamples.push({ x: endX, t: Date.now() });
      var absX = Math.abs(dx);
      var absY = Math.abs(dy);
      var vw = Math.max(1, globalScope.innerWidth || 360);
      var effDir = lockedDir || (absX >= TOUCH_SLOP && absX > absY ? (dx < 0 ? 'next' : 'prev') : null);
      if (!effDir) {
        if (movedPastSlop) {
          state.lastSwipeTs = Date.now();
        }
        applyDragVisualTransform(0, true, computeProportionalDurationMs(Math.abs(state.lastTouchDx), vw));
        return;
      }
      var stepDelta = dx - state.lastRawDx;
      if (Math.abs(stepDelta) >= LAST_MOVE_UPDATE_SLOP) {
        state.lastMoveSign = stepDelta > 0 ? 1 : -1;
      }
      var expectedSign = effDir === 'next' ? -1 : 1;
      var sameDirDx = effDir === 'next' ? Math.min(0, dx) : Math.max(0, dx);
      var absSameDir = Math.abs(sameDirDx);
      var pullBack = Math.max(0, state.peakSameDirDx - absSameDir);
      var velX = estimateVelocityPxPerSec();
      var sameDirVel = effDir === 'next' ? -velX : velX;
      var reverseVel = -sameDirVel;
      var reversedIntent =
        (state.lastMoveSign !== 0 && state.lastMoveSign !== expectedSign && pullBack >= PULL_BACK_CANCEL_DISTANCE) ||
        reverseVel >= COMMIT_VELOCITY_THRESHOLD;

      state.lastSwipeTs = Date.now();
      if (!reversedIntent && (absSameDir >= vw * COMMIT_DISTANCE_RATIO || (absSameDir > 0 && sameDirVel >= COMMIT_VELOCITY_THRESHOLD))) {
        applyDragVisualTransform(0, false);
        if (effDir === 'next') {
          nextPage();
        } else {
          prevPage();
        }
      } else {
        applyDragVisualTransform(0, true, computeProportionalDurationMs(absSameDir, vw));
      }
    }, true);

    document.addEventListener('click', function (ev) {
      if (Date.now() - state.lastSwipeTs < 350) return;
      var sel = globalScope.getSelection ? globalScope.getSelection() : null;
      if (sel && !sel.isCollapsed) return;
      var vw = Math.max(1, globalScope.innerWidth || 360);
      var ratio = ev.clientX / vw;
      if (ratio < 0.3) notify('onTapZone', ['left']);
      else if (ratio > 0.7) notify('onTapZone', ['right']);
      else notify('onTapZone', ['center']);
    }, true);

    globalScope.addEventListener('resize', syncLayoutAfterMediaOrResize);
    globalScope.addEventListener('load', syncLayoutAfterMediaOrResize);
    document.addEventListener('DOMContentLoaded', syncLayoutAfterMediaOrResize);
  }

  function init(initialConfig) {
    state.revealed = false;
    attachInteractionListeners();
    var cfg = initialConfig || {};
    cfg.preservePosition = false;
    var total = applyConfig(cfg);
    notify('onReady', [total]);
    state.revealTimer = setTimeout(reveal, 180);
    return total;
  }

  globalScope.OmniEpubRuntime = {
    version: 2,
    init: init,
    reveal: reveal,
    applyConfig: applyConfig,
    goToCfi: goToCfi,
    goToFragment: goToFragment,
    nextPage: nextPage,
    prevPage: prevPage,
    scrollToPage: scrollToPage,
    scrollToLastPage: scrollToLastPage,
    restoreHighlights: restoreHighlights,
    createHighlightFromSelection: createHighlightFromSelection,
    buildEpubCfi: buildEpubCfi,
    parseEpubCfi: parseEpubCfi
  };
})(typeof window !== 'undefined' ? window : globalThis);
