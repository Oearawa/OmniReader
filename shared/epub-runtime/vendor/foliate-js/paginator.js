const wait = ms => new Promise(resolve => setTimeout(resolve, ms))

const debounce = (f, wait, immediate) => {
    let timeout
    return (...args) => {
        const later = () => {
            timeout = null
            if (!immediate) f(...args)
        }
        const callNow = immediate && !timeout
        if (timeout) clearTimeout(timeout)
        timeout = setTimeout(later, wait)
        if (callNow) f(...args)
    }
}

const lerp = (min, max, x) => x * (max - min) + min
const easeOutCubic = x => 1 - Math.pow(1 - x, 3)
const animate = (a, b, duration, ease, render) => new Promise(resolve => {
    if (document.hidden || duration <= 0) {
        render(lerp(a, b, 1))
        return resolve()
    }
    let start
    const step = now => {
        if (document.hidden) {
            render(lerp(a, b, 1))
            return resolve()
        }
        start ??= now
        const fraction = Math.min(1, (now - start) / duration)
        render(lerp(a, b, ease(fraction)))
        if (fraction < 1) requestAnimationFrame(step)
        else resolve()
    }
    requestAnimationFrame(step)
})

// collapsed range doesn't return client rects sometimes (or always?)
// try make get a non-collapsed range or element
const uncollapse = range => {
    if (!range?.collapsed) return range
    const { endOffset, endContainer } = range
    if (endContainer.nodeType === 1) {
        const node = endContainer.childNodes[endOffset]
        if (node?.nodeType === 1) return node
        return endContainer
    }
    if (endOffset + 1 < endContainer.length) range.setEnd(endContainer, endOffset + 1)
    else if (endOffset > 1) range.setStart(endContainer, endOffset - 1)
    else return endContainer.parentNode
    return range
}

const makeRange = (doc, node, start, end = start) => {
    const range = doc.createRange()
    range.setStart(node, start)
    range.setEnd(node, end)
    return range
}

// use binary search to find an offset value in a text node
const bisectNode = (doc, node, cb, start = 0, end = node.nodeValue.length) => {
    if (end - start === 1) {
        const result = cb(makeRange(doc, node, start), makeRange(doc, node, end))
        return result < 0 ? start : end
    }
    const mid = Math.floor(start + (end - start) / 2)
    const result = cb(makeRange(doc, node, start, mid), makeRange(doc, node, mid, end))
    return result < 0 ? bisectNode(doc, node, cb, start, mid)
        : result > 0 ? bisectNode(doc, node, cb, mid, end) : mid
}

const { SHOW_ELEMENT, SHOW_TEXT, SHOW_CDATA_SECTION,
    FILTER_ACCEPT, FILTER_REJECT, FILTER_SKIP } = NodeFilter

const filter = SHOW_ELEMENT | SHOW_TEXT | SHOW_CDATA_SECTION

// needed cause there seems to be a bug in `getBoundingClientRect()` in Firefox
// where it fails to include rects that have zero width and non-zero height
// (CSSOM spec says "rectangles [...] of which the height or width is not zero")
// which makes the visible range include an extra space at column boundaries
const getBoundingClientRect = target => {
    let top = Infinity, right = -Infinity, left = Infinity, bottom = -Infinity
    for (const rect of target.getClientRects()) {
        left = Math.min(left, rect.left)
        top = Math.min(top, rect.top)
        right = Math.max(right, rect.right)
        bottom = Math.max(bottom, rect.bottom)
    }
    return new DOMRect(left, top, right - left, bottom - top)
}

const getVisibleRange = (doc, start, end, mapRect) => {
    // first get all visible nodes
    const acceptNode = node => {
        const name = node.localName?.toLowerCase()
        // ignore all scripts, styles, and their children
        if (name === 'script' || name === 'style') return FILTER_REJECT
        if (node.nodeType === 1) {
            const { left, right } = mapRect(node.getBoundingClientRect())
            // no need to check child nodes if it's completely out of view
            if (right < start || left > end) return FILTER_REJECT
            // elements must be completely in view to be considered visible
            // because you can't specify offsets for elements
            if (left >= start && right <= end) return FILTER_ACCEPT
            // TODO: it should probably allow elements that do not contain text
            // because they can exceed the whole viewport in both directions
            // especially in scrolled mode
        } else {
            // ignore empty text nodes
            if (!node.nodeValue?.trim()) return FILTER_SKIP
            // create range to get rect
            const range = doc.createRange()
            range.selectNodeContents(node)
            const { left, right } = mapRect(range.getBoundingClientRect())
            // it's visible if any part of it is in view
            if (right >= start && left <= end) return FILTER_ACCEPT
        }
        return FILTER_SKIP
    }
    const walker = doc.createTreeWalker(doc.body, filter, { acceptNode })
    const nodes = []
    for (let node = walker.nextNode(); node; node = walker.nextNode())
        nodes.push(node)

    // we're only interested in the first and last visible nodes
    const from = nodes[0] ?? doc.body
    const to = nodes[nodes.length - 1] ?? from

    // find the offset at which visibility changes
    const startOffset = from.nodeType === 1 ? 0
        : bisectNode(doc, from, (a, b) => {
            const p = mapRect(getBoundingClientRect(a))
            const q = mapRect(getBoundingClientRect(b))
            if (p.right < start && q.left > start) return 0
            return q.left > start ? -1 : 1
        })
    const endOffset = to.nodeType === 1 ? 0
        : bisectNode(doc, to, (a, b) => {
            const p = mapRect(getBoundingClientRect(a))
            const q = mapRect(getBoundingClientRect(b))
            if (p.right < end && q.left > end) return 0
            return q.left > end ? -1 : 1
        })

    const range = doc.createRange()
    range.setStart(from, startOffset)
    range.setEnd(to, endOffset)
    return range
}

const selectionIsBackward = sel => {
    const range = document.createRange()
    range.setStart(sel.anchorNode, sel.anchorOffset)
    range.setEnd(sel.focusNode, sel.focusOffset)
    return range.collapsed
}

const setSelectionTo = (target, collapse) => {
    let range
    if (target.startContainer) range = target.cloneRange()
    else if (target.nodeType) {
        range = document.createRange()
        range.selectNode(target)
    }
    if (range) {
        const sel = range.startContainer.ownerDocument.defaultView.getSelection()
        if (sel) {
            sel.removeAllRanges()
            if (collapse === -1) range.collapse(true)
            else if (collapse === 1) range.collapse()
            sel.addRange(range)
        }
    }
}

const getDirection = doc => {
    const { defaultView } = doc
    const { writingMode, direction } = defaultView.getComputedStyle(doc.body)
    const vertical = writingMode === 'vertical-rl'
        || writingMode === 'vertical-lr'
    const rtl = doc.body.dir === 'rtl'
        || direction === 'rtl'
        || doc.documentElement.dir === 'rtl'
    return { vertical, rtl }
}

const getBackground = doc => {
    const bodyStyle = doc.defaultView.getComputedStyle(doc.body)
    return bodyStyle.backgroundColor === 'rgba(0, 0, 0, 0)'
        && bodyStyle.backgroundImage === 'none'
        ? doc.defaultView.getComputedStyle(doc.documentElement).background
        : bodyStyle.background
}

const makeMarginals = (length, part) => Array.from({ length }, () => {
    const div = document.createElement('div')
    const child = document.createElement('div')
    div.append(child)
    child.setAttribute('part', part)
    return div
})

const setStylesImportant = (el, styles) => {
    const { style } = el
    for (const [k, v] of Object.entries(styles)) style.setProperty(k, v, 'important')
}

class View {
    #observer = new ResizeObserver(() => this.expand())
    #element = document.createElement('div')
    #iframe = document.createElement('iframe')
    #contentRange = document.createRange()
    #overlayer
    #vertical = false
    #rtl = false
    #column = true
    #size
    #layout = {}
    constructor({ container, onExpand }) {
        this.container = container
        this.onExpand = onExpand
        this.#iframe.setAttribute('part', 'filter')
        this.#element.append(this.#iframe)
        Object.assign(this.#element.style, {
            boxSizing: 'content-box',
            position: 'relative',
            overflow: 'hidden',
            flex: '0 0 auto',
            width: '100%', height: '100%',
            display: 'flex',
            justifyContent: 'center',
            alignItems: 'center',
        })
        Object.assign(this.#iframe.style, {
            overflow: 'hidden',
            border: '0',
            display: 'none',
            width: '100%', height: '100%',
        })
        // `allow-scripts` is needed for events because of WebKit bug
        // https://bugs.webkit.org/show_bug.cgi?id=218086
        this.#iframe.setAttribute('sandbox', 'allow-same-origin allow-scripts')
        this.#iframe.setAttribute('scrolling', 'no')
    }
    get element() {
        return this.#element
    }
    get document() {
        return this.#iframe.contentDocument
    }
    async load(src, afterLoad, beforeRender) {
        if (typeof src !== 'string') throw new Error(`${src} is not string`)
        return new Promise(resolve => {
            this.#iframe.addEventListener('load', () => {
                const doc = this.document
                afterLoad?.(doc)

                // it needs to be visible for Firefox to get computed style
                this.#iframe.style.display = 'block'
                const { vertical, rtl } = getDirection(doc)
                const background = getBackground(doc)
                this.#iframe.style.display = 'none'

                this.#vertical = vertical
                this.#rtl = rtl

                this.#contentRange.selectNodeContents(doc.body)
                const layout = beforeRender?.({ vertical, rtl, background })
                this.#iframe.style.display = 'block'
                this.render(layout)
                this.#observer.observe(doc.body)

                // the resize observer above doesn't work in Firefox
                // (see https://bugzilla.mozilla.org/show_bug.cgi?id=1832939)
                // until the bug is fixed we can at least account for font load
                doc.fonts.ready.then(() => this.expand())

                resolve()
            }, { once: true })
            this.#iframe.src = src
        })
    }
    render(layout) {
        if (!layout) return
        this.#column = layout.flow !== 'scrolled'
        this.#layout = layout
        if (this.#column) this.columnize(layout)
        else this.scrolled(layout)
    }
    scrolled({ gap, columnWidth }) {
        const vertical = this.#vertical
        const doc = this.document
        setStylesImportant(doc.documentElement, {
            'box-sizing': 'border-box',
            'padding': vertical ? `${gap}px 0` : `0 ${gap}px`,
            'column-width': 'auto',
            'height': 'auto',
            'width': 'auto',
        })
        setStylesImportant(doc.body, {
            [vertical ? 'max-height' : 'max-width']: `${columnWidth}px`,
            'margin': 'auto',
        })
        this.setImageSize()
        this.expand()
    }
    columnize({ width, height, gap, columnWidth, pageStride }) {
        const vertical = this.#vertical
        this.#size = vertical ? height : (pageStride > 0 ? pageStride : width)

        const doc = this.document
        setStylesImportant(doc.documentElement, {
            'box-sizing': 'border-box',
            'column-width': `${Math.trunc(columnWidth)}px`,
            'column-gap': `${gap}px`,
            'column-fill': 'auto',
            ...(vertical
                ? { 'width': `${width}px` }
                : { 'height': `${height}px` }),
            'padding': vertical ? `${gap / 2}px 0` : `0 ${gap / 2}px`,
            'overflow': 'hidden',
            // force wrap long words
            'overflow-wrap': 'break-word',
            // reset some potentially problematic props
            'position': 'static', 'border': '0', 'margin': '0',
            'max-height': 'none', 'max-width': 'none',
            'min-height': 'none', 'min-width': 'none',
            // fix glyph clipping in WebKit
            '-webkit-line-box-contain': 'block glyphs replaced',
        })
        setStylesImportant(doc.body, {
            'max-height': 'none',
            'max-width': 'none',
            'margin': '0',
            'padding': '0',
        })
        this.setImageSize()
        this.expand()
    }
    setImageSize() {
        const { width, height, margin } = this.#layout
        const vertical = this.#vertical
        const doc = this.document
        for (const el of doc.body.querySelectorAll('img, svg, video')) {
            // preserve max size if they are already set
            const { maxHeight, maxWidth } = doc.defaultView.getComputedStyle(el)
            setStylesImportant(el, {
                'max-height': vertical
                    ? (maxHeight !== 'none' && maxHeight !== '0px' ? maxHeight : '100%')
                    : `${height - margin * 2}px`,
                'max-width': vertical
                    ? `${width - margin * 2}px`
                    : (maxWidth !== 'none' && maxWidth !== '0px' ? maxWidth : '100%'),
                'object-fit': 'contain',
                'page-break-inside': 'avoid',
                'break-inside': 'avoid',
                'box-sizing': 'border-box',
            })
        }
    }
    expand() {
        const { documentElement } = this.document
        if (this.#column) {
            const side = this.#vertical ? 'height' : 'width'
            const otherSide = this.#vertical ? 'width' : 'height'
            const contentRect = this.#contentRange.getBoundingClientRect()
            const rootRect = documentElement.getBoundingClientRect()
            // offset caused by column break at the start of the page
            // which seem to be supported only by WebKit and only for horizontal writing
            const contentStart = this.#vertical ? 0
                : this.#rtl ? rootRect.right - contentRect.right : contentRect.left - rootRect.left
            const contentSize = contentStart + contentRect[side]
            const pageCount = Math.ceil(contentSize / this.#size)
            const expandedSize = pageCount * this.#size
            const nextIframeSize = `${expandedSize}px`
            const nextElSize = `${expandedSize + this.#size * 2}px`
            const sizeChanged =
                this.#iframe.style[side] !== nextIframeSize ||
                this.#element.style[side] !== nextElSize
            this.#element.style.padding = '0'
            this.#iframe.style[side] = nextIframeSize
            this.#element.style[side] = nextElSize
            this.#iframe.style[otherSide] = '100%'
            this.#element.style[otherSide] = '100%'
            documentElement.style.setProperty(side, `${this.#size}px`, 'important')
            if (this.#overlayer) {
                this.#overlayer.element.style.margin = '0'
                this.#overlayer.element.style.left = this.#vertical ? '0' : `${this.#size}px`
                this.#overlayer.element.style.top = this.#vertical ? `${this.#size}px` : '0'
                this.#overlayer.element.style[side] = nextIframeSize
                this.#overlayer.redraw()
            }
            if (sizeChanged) this.onExpand()
            return
        } else {
            const side = this.#vertical ? 'width' : 'height'
            const otherSide = this.#vertical ? 'height' : 'width'
            const contentSize = documentElement.getBoundingClientRect()[side]
            const expandedSize = contentSize
            const { margin } = this.#layout
            const padding = this.#vertical ? `0 ${margin}px` : `${margin}px 0`
            this.#element.style.padding = padding
            this.#iframe.style[side] = `${expandedSize}px`
            this.#element.style[side] = `${expandedSize}px`
            this.#iframe.style[otherSide] = '100%'
            this.#element.style[otherSide] = '100%'
            if (this.#overlayer) {
                this.#overlayer.element.style.margin = padding
                this.#overlayer.element.style.left = '0'
                this.#overlayer.element.style.top = '0'
                this.#overlayer.element.style[side] = `${expandedSize}px`
                this.#overlayer.redraw()
            }
        }
        this.onExpand()
    }
    set overlayer(overlayer) {
        this.#overlayer = overlayer
        this.#element.append(overlayer.element)
    }
    get overlayer() {
        return this.#overlayer
    }
    destroy() {
        if (this.document) this.#observer.unobserve(this.document.body)
    }
}

// NOTE: everything here assumes the so-called "negative scroll type" for RTL
export class Paginator extends HTMLElement {
    static observedAttributes = [
        'flow', 'gap', 'margin',
        'safe-inset-left', 'safe-inset-right',
        'max-inline-size', 'max-block-size', 'max-column-count',
    ]
    #root = this.attachShadow({ mode: 'closed' })
    #observer = new ResizeObserver(() => {
        const rect = this.#container?.getBoundingClientRect?.()
        const w = Math.floor(rect?.width ?? 0)
        const h = Math.floor(rect?.height ?? 0)
        if (w !== this.#lastObservedW || h !== this.#lastObservedH) {
            this.#lastObservedW = w
            this.#lastObservedH = h
            this.clearPreloadPool()
        }
        this.render()
    })
    #lastObservedW = 0
    #lastObservedH = 0
    #top
    #background
    #container
    #header
    #footer
    #view
    #vertical = false
    #rtl = false
    #margin = 0
    #index = -1
    #anchor = 0 // anchor view to a fraction (0-1), Range, or Element
    #justAnchored = false
    #locked = false // while true, prevent any further navigation
    #styles
    #styleMap = new WeakMap()
    #mediaQuery = matchMedia('(prefers-color-scheme: dark)')
    #mediaQueryListener
    #scrollBounds
    #touchState
    #touchScrolled
    #lastVisibleRange
    #lastLayout = null
    #pageStride = 0
    #pendingSnap = false
    #dragOffsetPx = 0
    #dragTouchY = null
    #displaySeq = 0
    #pageTurnMode = 'slide'
    #preloadPool = new Map()
    #preloadTimer = null
    #preloadIsIdle = false
    #preloadVersion = 0
    lastSwapPreloaded = false
    static MAX_PRELOAD_VIEWS = 2
    constructor() {
        super()
        this.#root.innerHTML = `<style>
        :host {
            display: block;
            container-type: size;
        }
        :host, #top {
            box-sizing: border-box;
            position: relative;
            overflow: hidden;
            width: 100%;
            height: 100%;
        }
        #top {
            --_gap: 7%;
            --_margin: 24px;
            --_marginal-height: 28px;
            --_safe-margin: 24px;
            --_max-inline-size: 720px;
            --_max-block-size: 1440px;
            --_max-column-count: 2;
            --_max-column-count-portrait: 1;
            --_max-column-count-spread: var(--_max-column-count);
            --_max-width: calc(var(--_max-inline-size) * var(--_max-column-count-spread));
            --_max-height: var(--_max-block-size);
            display: grid;
            grid-template-columns: minmax(0, 1fr);
            grid-template-rows:
                var(--_marginal-height)
                minmax(0, 1fr)
                var(--_marginal-height);
            &.vertical {
                --_max-column-count-spread: var(--_max-column-count-portrait);
                --_max-width: var(--_max-block-size);
                --_max-height: calc(var(--_max-inline-size) * var(--_max-column-count-spread));
            }
            @container (orientation: portrait) {
                & {
                    --_max-column-count-spread: var(--_max-column-count-portrait);
                }
                &.vertical {
                    --_max-column-count-spread: var(--_max-column-count);
                }
            }
        }
        :host([max-column-count]) #top {
            --_max-column-count-portrait: var(--_max-column-count);
        }
        #background {
            grid-column: 1 / -1;
            grid-row: 1 / -1;
        }
        #container {
            grid-column: 1 / -1;
            grid-row: 2;
            position: relative;
            overflow: hidden;
        }
        :host([flow="scrolled"]) #container {
            grid-column: 1 / -1;
            grid-row: 1 / -1;
            overflow: auto;
        }
        #header {
            grid-column: 1 / -1;
            grid-row: 1;
            box-sizing: border-box;
            padding-inline: var(--_safe-margin, 24px);
        }
        #footer {
            grid-column: 1 / -1;
            grid-row: 3;
            align-self: end;
            box-sizing: border-box;
            padding-inline: var(--_safe-margin, 24px);
        }
        #header, #footer {
            display: grid;
            height: var(--_marginal-height);
            pointer-events: none;
            user-select: none;
        }
        :is(#header, #footer) > * {
            display: flex;
            align-items: center;
            min-width: 0;
        }
        :is(#header, #footer) > * > * {
            width: 100%;
            overflow: hidden;
            white-space: nowrap;
            text-overflow: ellipsis;
            color: var(--omni-meta, currentColor);
            font-size: 11px;
            line-height: 1.2;
            opacity: .88;
        }
        #header > * > * {
            text-align: left;
        }
        #footer > * > * {
            display: flex;
            align-items: center;
            justify-content: space-between;
            gap: 12px;
        }
        </style>
        <div id="top">
            <div id="background" part="filter"></div>
            <div id="header"></div>
            <div id="container"></div>
            <div id="footer"></div>
        </div>
        `

        this.#top = this.#root.getElementById('top')
        this.#background = this.#root.getElementById('background')
        this.#container = this.#root.getElementById('container')
        this.#header = this.#root.getElementById('header')
        this.#footer = this.#root.getElementById('footer')

        this.#observer.observe(this.#container)
        this.#container.addEventListener('scroll', () => this.dispatchEvent(new Event('scroll')))
        this.#container.addEventListener('scroll', debounce(() => {
            if (this.scrolled) {
                if (this.#justAnchored) this.#justAnchored = false
                else this.#afterScroll('scroll')
            }
        }, 250))

        const opts = { passive: false }
        this.addEventListener('touchstart', this.#onTouchStart.bind(this), opts)
        this.addEventListener('touchmove', this.#onTouchMove.bind(this), opts)
        this.addEventListener('touchend', this.#onTouchEnd.bind(this))
        this.addEventListener('load', ({ detail: { doc } }) => {
            doc.addEventListener('touchstart', this.#onTouchStart.bind(this), opts)
            doc.addEventListener('touchmove', this.#onTouchMove.bind(this), opts)
            doc.addEventListener('touchend', this.#onTouchEnd.bind(this))
        })

        this.addEventListener('relocate', ({ detail }) => {
            if (detail.reason === 'selection') setSelectionTo(this.#anchor, 0)
            else if (detail.reason === 'navigation') {
                if (this.#anchor === 1) setSelectionTo(detail.range, 1)
                else if (typeof this.#anchor === 'number')
                    setSelectionTo(detail.range, -1)
                else setSelectionTo(this.#anchor, -1)
            }
        })
        const checkPointerSelection = debounce((range, sel) => {
            if (!sel.rangeCount) return
            const selRange = sel.getRangeAt(0)
            const backward = selectionIsBackward(sel)
            if (backward && selRange.compareBoundaryPoints(Range.START_TO_START, range) < 0)
                this.prev()
            else if (!backward && selRange.compareBoundaryPoints(Range.END_TO_END, range) > 0)
                this.next()
        }, 700)
        this.addEventListener('load', ({ detail: { doc } }) => {
            let isPointerSelecting = false
            doc.addEventListener('pointerdown', () => isPointerSelecting = true)
            doc.addEventListener('pointerup', () => isPointerSelecting = false)
            let isKeyboardSelecting = false
            doc.addEventListener('keydown', () => isKeyboardSelecting = true)
            doc.addEventListener('keyup', () => isKeyboardSelecting = false)
            doc.addEventListener('selectionchange', () => {
                if (this.scrolled) return
                const range = this.#lastVisibleRange
                if (!range) return
                const sel = doc.getSelection()
                if (!sel.rangeCount) return
                if (isPointerSelecting && sel.type === 'Range')
                    checkPointerSelection(range, sel)
                else if (isKeyboardSelecting) {
                    const selRange = sel.getRangeAt(0).cloneRange()
                    const backward = selectionIsBackward(sel)
                    if (!backward) selRange.collapse()
                    this.#scrollToAnchor(selRange)
                }
            })
            doc.addEventListener('focusin', e => this.scrolled ? null :
                // NOTE: `requestAnimationFrame` is needed in WebKit
                requestAnimationFrame(() => this.#scrollToAnchor(e.target)))
        })

        this.#mediaQueryListener = () => {
            if (!this.#view) return
            this.#background.style.background = getBackground(this.#view.document)
        }
        this.#mediaQuery.addEventListener('change', this.#mediaQueryListener)
    }
    attributeChangedCallback(name, _, value) {
        switch (name) {
            case 'flow':
            case 'safe-inset-left':
            case 'safe-inset-right':
                this.clearPreloadPool()
                this.render()
                break
            case 'gap':
            case 'margin':
            case 'max-block-size':
            case 'max-column-count':
            case 'max-inline-size':
                this.#top.style.setProperty('--_' + name, value)
                this.clearPreloadPool()
                this.render()
                break
        }
    }
    setPageTurnMode(mode, _fxPalette) {
        if (mode === 'scroll' || mode === 'none' || mode === 'slide') {
            this.#pageTurnMode = mode
        } else {
            // Publisher mode (foliate-js) uses native CSS/scroll transitions cleanly;
            // downgrade cover/simulation to smooth slide without fake single-iframe overlays.
            this.#pageTurnMode = 'slide'
        }
    }
    getPreloadPoolSize() {
        return this.#preloadPool.size
    }
    hasPreloadedSection(index) {
        return this.#preloadPool.has(index)
    }
    clearPreloadPool() {
        this.#preloadVersion++
        if (this.#preloadTimer !== null) {
            if (this.#preloadIsIdle && typeof globalThis.cancelIdleCallback === 'function') {
                globalThis.cancelIdleCallback(this.#preloadTimer)
            } else {
                clearTimeout(this.#preloadTimer)
            }
            this.#preloadTimer = null
            this.#preloadIsIdle = false
        }
        for (const [k, entry] of this.#preloadPool.entries()) {
            try {
                entry.view.destroy()
                this.#container.removeChild(entry.view.element)
            } catch (_e) {}
            if (k !== this.#index) {
                try { this.sections?.[k]?.unload?.() } catch (_e) {}
            }
        }
        this.#preloadPool.clear()
    }
    #pruneFarPreloads(centerIdx) {
        for (const [k, entry] of this.#preloadPool.entries()) {
            if (Math.abs(k - centerIdx) > 1) {
                this.#preloadPool.delete(k)
                try {
                    entry.view.destroy()
                    this.#container.removeChild(entry.view.element)
                } catch (_e) {}
                if (k !== this.#index) {
                    try { this.sections?.[k]?.unload?.() } catch (_e) {}
                }
            }
        }
    }
    open(book) {
        this.clearPreloadPool()
        this.bookDir = book.dir
        this.sections = book.sections
        book.transformTarget?.addEventListener('data', ({ detail }) => {
            if (detail.type !== 'text/css') return
            const w = innerWidth
            const h = innerHeight
            detail.data = Promise.resolve(detail.data).then(async data => {
                if (data instanceof Blob) data = await data.text()
                if (typeof data !== 'string') return data
                return data
                    // unprefix as most of the props are (only) supported unprefixed
                    .replace(/(?<=[{\s;])-epub-/gi, '')
                    // replace vw and vh as they cause problems with layout
                    .replace(/(\d*\.?\d+)vw/gi, (_, d) => parseFloat(d) * w / 100 + 'px')
                    .replace(/(\d*\.?\d+)vh/gi, (_, d) => parseFloat(d) * h / 100 + 'px')
                    // `page-break-*` unsupported in columns; replace with `column-break-*`
                    .replace(/page-break-(after|before|inside)\s*:/gi, (_, x) =>
                        `-webkit-column-break-${x}:`)
                    .replace(/break-(after|before|inside)\s*:\s*(avoid-)?page/gi, (_, x, y) =>
                        `break-${x}: ${y ?? ''}column`)
            })
        })
    }
    #createView() {
        if (this.#view) {
            this.#view.destroy()
            this.#container.removeChild(this.#view.element)
        }
        this.#view = new View({
            container: this,
            onExpand: () => this.#scrollToAnchor(this.#anchor),
        })
        this.#container.append(this.#view.element)
        return this.#view
    }
    #computeLayoutOnly({ vertical, rtl }) {
        const rect = this.#container.getBoundingClientRect()
        const width = Math.floor(rect.width)
        const height = Math.floor(rect.height)
        const size = vertical ? height : width

        const style = getComputedStyle(this.#top)
        const rawMaxInline = parseFloat(style.getPropertyValue('--_max-inline-size'))
        const maxInlineSize = Number.isFinite(rawMaxInline) && rawMaxInline > 0 ? rawMaxInline : 720
        const rawMaxCols = parseInt(style.getPropertyValue('--_max-column-count-spread'))
        const attrMaxCols = parseInt(this.getAttribute('max-column-count') ?? '')
        const maxColumnCount = Number.isFinite(attrMaxCols) && attrMaxCols > 0
            ? attrMaxCols
            : (Number.isFinite(rawMaxCols) && rawMaxCols > 0 ? rawMaxCols : 1)
        const rawBaseMargin = parseFloat(style.getPropertyValue('--_margin'))
        const baseMargin = Number.isFinite(rawBaseMargin) && rawBaseMargin > 0
            ? Math.max(8, Math.min(72, Math.round(rawBaseMargin)))
            : 24
        const safeInsetLeft = Math.max(0, Math.ceil(parseFloat(this.getAttribute('safe-inset-left') ?? '0') || 0))
        const safeInsetRight = Math.max(0, Math.ceil(parseFloat(this.getAttribute('safe-inset-right') ?? '0') || 0))

        const flow = this.getAttribute('flow')
        if (flow === 'scrolled') {
            const scrolledMargin = Math.max(baseMargin, safeInsetLeft, safeInsetRight)
            return {
                flow,
                margin: scrolledMargin,
                gap: scrolledMargin,
                columnWidth: maxInlineSize,
                pageStride: 0,
                divisor: 1,
                width,
                height,
                viewportWidth: size,
                safeMargin: scrolledMargin,
                safeInsetLeft,
                safeInsetRight,
                maxColumnCount,
                maxInlineSize,
                vertical,
                rtl,
            }
        }

        const divisor = maxColumnCount >= 2 ? 2 : 1
        const maxAllowedM = Math.max(8, Math.floor((size / divisor - 120) / 2))
        const safeMargin = Math.min(maxAllowedM, Math.max(baseMargin, safeInsetLeft, safeInsetRight))
        const gap = 2 * safeMargin
        const columnWidth = Math.max(120, Math.floor((size - divisor * gap) / divisor))
        const pageStride = divisor * (columnWidth + gap)
        return {
            height,
            width,
            viewportWidth: size,
            margin: safeMargin,
            safeMargin,
            safeInsetLeft,
            safeInsetRight,
            gap,
            columnWidth,
            divisor,
            pageStride,
            maxColumnCount,
            maxInlineSize,
            vertical,
            rtl,
        }
    }
    #beforeRender({ vertical, rtl, background }) {
        this.#vertical = vertical
        this.#rtl = rtl
        this.#top.classList.toggle('vertical', vertical)

        // set background to `doc` background
        // this is needed because the iframe does not fill the whole element
        this.#background.style.background = background

        const layout = this.#computeLayoutOnly({ vertical, rtl })
        if (layout.flow === 'scrolled') {
            this.#pageStride = 0
            this.#margin = layout.margin
            // FIXME: vertical-rl only, not -lr
            this.setAttribute('dir', vertical ? 'rtl' : 'ltr')
            this.#top.style.padding = '0'

            this.heads = null
            this.feet = null
            this.#header.replaceChildren()
            this.#footer.replaceChildren()

            return { flow: layout.flow, margin: layout.margin, gap: layout.gap, columnWidth: layout.columnWidth }
        }

        this.#margin = layout.safeMargin
        this.#pageStride = layout.pageStride
        this.#top.style.setProperty('--_safe-margin', `${layout.safeMargin}px`)
        this.#lastLayout = layout
        this.setAttribute('dir', rtl ? 'rtl' : 'ltr')

        const marginalDivisor = vertical
            ? Math.min(2, Math.ceil(layout.width / layout.maxInlineSize))
            : layout.divisor
        const marginalStyle = {
            gridTemplateColumns: `repeat(${marginalDivisor}, 1fr)`,
            gap: `${layout.gap}px`,
            direction: this.bookDir === 'rtl' ? 'rtl' : 'ltr',
        }
        Object.assign(this.#header.style, marginalStyle)
        Object.assign(this.#footer.style, marginalStyle)
        const heads = makeMarginals(marginalDivisor, 'head')
        const feet = makeMarginals(marginalDivisor, 'foot')
        this.heads = heads.map(el => el.children[0])
        this.feet = feet.map(el => el.children[0])
        this.#header.replaceChildren(...heads)
        this.#footer.replaceChildren(...feet)

        return {
            height: layout.height,
            width: layout.width,
            margin: layout.safeMargin,
            gap: layout.gap,
            columnWidth: layout.columnWidth,
            divisor: layout.divisor,
            pageStride: layout.pageStride,
        }
    }
    render() {
        if (!this.#view) return
        this.clearDragOffset()
        this.#view.render(this.#beforeRender({
            vertical: this.#vertical,
            rtl: this.#rtl,
        }))
        return this.#scrollToAnchor(this.#anchor)
    }
    get scrolled() {
        return this.getAttribute('flow') === 'scrolled'
    }
    get scrollProp() {
        const { scrolled } = this
        return this.#vertical ? (scrolled ? 'scrollLeft' : 'scrollTop')
            : scrolled ? 'scrollTop' : 'scrollLeft'
    }
    get sideProp() {
        const { scrolled } = this
        return this.#vertical ? (scrolled ? 'width' : 'height')
            : scrolled ? 'height' : 'width'
    }
    get size() {
        if (!this.scrolled && this.#pageStride > 0) {
            return this.#pageStride
        }
        return this.#container.getBoundingClientRect()[this.sideProp]
    }
    get viewSize() {
        return this.#view.element.getBoundingClientRect()[this.sideProp]
    }
    get start() {
        return Math.abs(this.#container[this.scrollProp])
    }
    get end() {
        return this.start + this.size
    }
    get page() {
        return Math.floor(((this.start + this.end) / 2) / this.size)
    }
    get pages() {
        return Math.round(this.viewSize / this.size)
    }
    setDragOffset(dxPx, touchY = null) {
        if (!this.#scrollBounds || !this.#view || this.scrolled || this.#vertical || this.#locked) return
        if (this.#pageTurnMode === 'none' || this.#pageTurnMode === 'scroll') {
            this.#dragOffsetPx = 0
            return
        }
        const [offset, a, b] = this.#scrollBounds
        const cur = this.#container[this.scrollProp]
        const rtl = this.#rtl
        const minScroll = rtl ? offset - b : offset - a
        const maxScroll = rtl ? offset + a : offset + b
        const targetScroll = Math.max(minScroll, Math.min(maxScroll, cur - dxPx))
        const clampedDx = cur - targetScroll
        this.#dragOffsetPx = clampedDx
        this.#dragTouchY = touchY
        const el = this.#view.element
        el.style.transition = 'none'
        el.style.transform = clampedDx === 0 ? '' : `translate3d(${clampedDx.toFixed(1)}px,0,0)`
    }
    clearDragOffset(commitToScroll = false) {
        const dragDx = this.#dragOffsetPx
        this.#dragOffsetPx = 0
        this.#dragTouchY = null
        if (!this.#view) return
        const el = this.#view.element
        if (commitToScroll && dragDx !== 0 && !this.scrolled && !this.#vertical) {
            const { scrollProp } = this
            const cur = this.#container[scrollProp]
            if (this.#scrollBounds) {
                const [offset, a, b] = this.#scrollBounds
                const rtl = this.#rtl
                const minScroll = rtl ? offset - b : offset - a
                const maxScroll = rtl ? offset + a : offset + b
                this.#container[scrollProp] = Math.max(minScroll, Math.min(maxScroll, cur - dragDx))
            } else {
                this.#container[scrollProp] = Math.max(0, cur - dragDx)
            }
        }
        el.style.transform = ''
    }
    scrollBy(dx, dy) {
        if (!this.#scrollBounds || !this.#view) return
        const delta = this.#vertical ? dy : dx
        const element = this.#container
        const { scrollProp } = this
        const [offset, a, b] = this.#scrollBounds
        const rtl = this.#rtl
        const min = rtl ? offset - b : offset - a
        const max = rtl ? offset + a : offset + b
        element[scrollProp] = Math.max(min, Math.min(max,
            element[scrollProp] + delta))
    }
    snap(vx, vy) {
        if (!this.#scrollBounds || !this.#view) return
        const velocity = this.#vertical ? vy : vx
        const [offset, a, b] = this.#scrollBounds
        const { start, end, pages, size } = this
        const min = Math.abs(offset) - a
        const max = Math.abs(offset) + b
        const d = velocity * (this.#rtl ? -size : size)
        const page = Math.floor(
            Math.max(min, Math.min(max, (start + end) / 2
                + (isNaN(d) ? 0 : d))) / size)

        this.#scrollToPage(page, 'snap').then(() => {
            const dir = page <= 0 ? -1 : page >= pages - 1 ? 1 : null
            if (dir) return this.#goTo({
                index: this.#adjacentIndex(dir),
                anchor: dir < 0 ? () => 1 : () => 0,
            })
        })
    }
    getLayoutMetrics() {
        const rect = this.#container.getBoundingClientRect()
        const doc = this.#view?.document
        const docEl = doc?.documentElement
        const iframeEl = this.#view?.element?.querySelector?.('iframe') ?? null
        const iframeRect = iframeEl?.getBoundingClientRect?.() ?? null
        const csHtml = doc?.defaultView?.getComputedStyle?.(docEl) ?? null
        const csBody = (doc?.body && doc?.defaultView?.getComputedStyle) ? doc.defaultView.getComputedStyle(doc.body) : null

        let visibleRectCount = 0
        let minTextLeftViewport = null
        let maxTextRightViewport = null
        let minTextLeftIframe = null
        let maxOverflowLeft = 0
        let maxOverflowRight = 0
        let sampleOverflowText = ''

        if (iframeRect && doc?.body && typeof doc.createTreeWalker === 'function' && typeof doc.createRange === 'function') {
            const walker = doc.createTreeWalker(doc.body, SHOW_TEXT, null)
            for (let node = walker.nextNode(); node; node = walker.nextNode()) {
                if (!node.nodeValue || !node.nodeValue.trim()) continue
                const range = doc.createRange()
                range.selectNodeContents(node)
                const rects = range.getClientRects?.()
                if (!rects) continue
                for (const r of rects) {
                    if (r.width <= 0 || r.height <= 0) continue
                    const vxLeft = iframeRect.left + r.left
                    const vxRight = iframeRect.left + r.right
                    if (vxRight > rect.left + 1 && vxLeft < rect.right - 1) {
                        visibleRectCount++
                        if (minTextLeftViewport === null || vxLeft < minTextLeftViewport) minTextLeftViewport = vxLeft
                        if (maxTextRightViewport === null || vxRight > maxTextRightViewport) maxTextRightViewport = vxRight
                        if (minTextLeftIframe === null || r.left < minTextLeftIframe) minTextLeftIframe = r.left
                        const ovL = Math.max(0, rect.left - vxLeft)
                        const ovR = Math.max(0, vxRight - rect.right)
                        if (ovL > maxOverflowLeft) {
                            maxOverflowLeft = ovL
                            if (!sampleOverflowText) sampleOverflowText = `L:${node.nodeValue.trim().slice(0, 12)}`
                        }
                        if (ovR > maxOverflowRight) {
                            maxOverflowRight = ovR
                            sampleOverflowText = `R:${node.nodeValue.trim().slice(-12)}`
                        }
                    }
                }
            }
        }

        return {
            containerLeft: rect.left,
            containerRight: rect.right,
            containerWidth: rect.width,
            containerHeight: rect.height,
            containerClientWidth: this.#container.clientWidth ?? rect.width,
            scrollLeft: this.#container.scrollLeft,
            scrollTop: this.#container.scrollTop,
            size: this.size,
            start: this.start,
            page: this.page,
            pages: this.pages,
            maxColumnCount: this.#lastLayout?.maxColumnCount ?? null,
            maxInlineSize: this.#lastLayout?.maxInlineSize ?? null,
            gap: this.#lastLayout?.gap ?? null,
            safeMargin: this.#lastLayout?.safeMargin ?? null,
            safeInsetLeft: this.#lastLayout?.safeInsetLeft ?? 0,
            safeInsetRight: this.#lastLayout?.safeInsetRight ?? 0,
            pageStride: this.#pageStride,
            actualPageStride: this.#lastLayout
                ? this.#lastLayout.divisor * (this.#lastLayout.columnWidth + this.#lastLayout.gap)
                : null,
            divisor: this.#lastLayout?.divisor ?? null,
            columnWidth: this.#lastLayout?.columnWidth ?? null,
            iframeLeft: iframeRect?.left ?? null,
            iframeRight: iframeRect?.right ?? null,
            iframeWidthRect: iframeRect?.width ?? null,
            iframeColumnCount: docEl?.style?.getPropertyValue?.('column-count') ?? '',
            iframeColumnWidth: docEl?.style?.getPropertyValue?.('column-width') ?? '',
            iframeColumnGap: docEl?.style?.getPropertyValue?.('column-gap') ?? '',
            iframeWidth: docEl?.style?.getPropertyValue?.('width') ?? '',
            htmlStyle: csHtml ? {
                width: csHtml.width,
                marginLeft: csHtml.marginLeft,
                marginRight: csHtml.marginRight,
                paddingLeft: csHtml.paddingLeft,
                paddingRight: csHtml.paddingRight,
                boxSizing: csHtml.boxSizing,
                columnWidth: csHtml.columnWidth,
                columnGap: csHtml.columnGap,
                columnCount: csHtml.columnCount,
            } : null,
            bodyStyle: csBody ? {
                width: csBody.width,
                marginLeft: csBody.marginLeft,
                marginRight: csBody.marginRight,
                paddingLeft: csBody.paddingLeft,
                paddingRight: csBody.paddingRight,
            } : null,
            visibleRectCount,
            minTextLeftViewport,
            maxTextRightViewport,
            minTextLeftIframe,
            maxOverflowLeft,
            maxOverflowRight,
            sampleOverflowText,
        }
    }
    async snapToNearestPage() {
        if (!this.#view || this.scrolled) return
        this.clearDragOffset(false)
        const pages = Math.max(1, this.pages)
        const maxContentPage = Math.max(1, pages - 2)
        const nearest = pages >= 3
            ? Math.max(1, Math.min(maxContentPage, Math.round(this.start / Math.max(1, this.size))))
            : 0
        await this.#scrollToPage(nearest, 'snap', false)
    }
    async settleDrag(startPage, delta) {
        if (!this.#view) return
        if (this.#locked) {
            this.clearDragOffset(false)
            if (delta === 0) this.#pendingSnap = true
            return
        }
        this.#locked = true
        this.#pendingSnap = false
        try {
            const pages = this.pages
            const targetPage = Math.max(0, Math.min(pages - 1, startPage + delta))
            const dir = delta !== 0 ? (targetPage <= 0 ? -1 : targetPage >= pages - 1 ? 1 : null) : null
            if (dir) {
                const nextIndex = this.#adjacentIndex(dir)
                if (nextIndex != null) {
                    // Hold current page without snap-back or animating into empty sentinel page;
                    // #display swaps atomically to the adjacent chapter's target page.
                    await this.#goTo({
                        index: nextIndex,
                        anchor: dir < 0 ? () => 1 : () => 0,
                    })
                    if (!this.hasAttribute('animated')) await wait(50)
                    return
                }
                this.clearDragOffset(true)
                await this.#scrollToPage(startPage, 'snap', true)
                if (!this.hasAttribute('animated')) await wait(50)
                return
            }
            this.clearDragOffset(true)
            await this.#scrollToPage(targetPage, 'snap', true)
            if (!this.hasAttribute('animated')) await wait(50)
        } finally {
            this.#locked = false
            if (this.#pendingSnap) {
                this.#pendingSnap = false
                await this.snapToNearestPage()
            }
        }
    }
    #onTouchStart(e) {
        const touch = e.changedTouches[0]
        this.#touchState = {
            x: touch?.screenX, y: touch?.screenY,
            t: e.timeStamp,
            vx: 0, xy: 0,
        }
    }
    #onTouchMove(e) {
        const state = this.#touchState
        if (!state || state.pinched) return
        state.pinched = globalThis.visualViewport.scale > 1
        if (this.scrolled || state.pinched) return
        if (e.touches.length > 1) {
            if (this.#touchScrolled) e.preventDefault()
            return
        }
        e.preventDefault()
        const touch = e.changedTouches[0]
        const x = touch.screenX, y = touch.screenY
        const dx = state.x - x, dy = state.y - y
        const dt = e.timeStamp - state.t
        state.x = x
        state.y = y
        state.t = e.timeStamp
        state.vx = dx / dt
        state.vy = dy / dt
        this.#touchScrolled = true
        this.scrollBy(dx, dy)
    }
    #onTouchEnd() {
        this.#touchScrolled = false
        if (this.scrolled) return

        // XXX: Firefox seems to report scale as 1... sometimes...?
        // at this point I'm basically throwing `requestAnimationFrame` at
        // anything that doesn't work
        requestAnimationFrame(() => {
            if (globalThis.visualViewport.scale === 1 && this.#touchState)
                this.snap(this.#touchState.vx, this.#touchState.vy)
        })
    }
    // allows one to process rects as if they were LTR and horizontal
    #getRectMapper() {
        if (this.scrolled) {
            const size = this.viewSize
            const margin = this.#margin
            return this.#vertical
                ? ({ left, right }) =>
                    ({ left: size - right - margin, right: size - left - margin })
                : ({ top, bottom }) => ({ left: top + margin, right: bottom + margin })
        }
        const pxSize = this.pages * this.size
        return this.#rtl
            ? ({ left, right }) =>
                ({ left: pxSize - right, right: pxSize - left })
            : this.#vertical
                ? ({ top, bottom }) => ({ left: top, right: bottom })
                : f => f
    }
    async #scrollToRect(rect, reason) {
        if (this.scrolled) {
            const offset = Math.max(0, this.#getRectMapper()(rect).left - this.#margin)
            return this.#scrollTo(offset, reason)
        }
        const offset = this.#getRectMapper()(rect).left
        const rawPage = Math.floor(offset / this.size) + (this.#rtl ? -1 : 1)
        const maxContentPage = Math.max(1, this.pages - 2)
        const clampedPage = Math.max(1, Math.min(maxContentPage, rawPage))
        return this.#scrollToPage(clampedPage, reason)
    }
    async #scrollTo(offset, reason, smooth) {
        const element = this.#container
        const { scrollProp, size } = this
        if (element[scrollProp] === offset) {
            this.#scrollBounds = [offset, this.atStart ? 0 : size, this.atEnd ? 0 : size]
            this.#afterScroll(reason)
            return
        }
        // FIXME: vertical-rl only, not -lr
        if (this.scrolled && this.#vertical) offset = -offset
        const startOffset = element[scrollProp]
        const useAnim =
            (reason === 'snap' || smooth) &&
            this.hasAttribute('animated') &&
            this.#pageTurnMode !== 'none'
        if (useAnim) {
            return animate(
                startOffset, offset, 200, easeOutCubic,
                x => {
                    element[scrollProp] = x
                },
            ).then(() => {
                this.#scrollBounds = [offset, this.atStart ? 0 : size, this.atEnd ? 0 : size]
                this.#afterScroll(reason)
            })
        } else {
            element[scrollProp] = offset
            this.#scrollBounds = [offset, this.atStart ? 0 : size, this.atEnd ? 0 : size]
            this.#afterScroll(reason)
        }
    }
    async #scrollToPage(page, reason, smooth) {
        const offset = this.size * (this.#rtl ? -page : page)
        return this.#scrollTo(offset, reason, smooth)
    }
    async scrollToAnchor(anchor, select) {
        return this.#scrollToAnchor(anchor, select ? 'selection' : 'navigation')
    }
    async #scrollToAnchor(anchor, reason = 'anchor') {
        this.#anchor = anchor
        const target = uncollapse(anchor)
        const rects = target?.getClientRects?.()
        // if anchor is an element or a range
        if (rects) {
            // when the start of the range is immediately after a hyphen in the
            // previous column, there is an extra zero width rect in that column
            let rect = Array.from(rects)
                .find(r => r.width > 0 && r.height > 0) || rects[0]
            if (!rect && target && target.nodeType === 1) {
                // Empty/collapsed fragment anchor (e.g. <a id="..."/> before heading):
                // resolve to nearest visible sibling or parent rect instead of leaving scrollLeft at sentinel page 0
                const fallbackEl = target.nextElementSibling || target.parentElement
                const fallbackRects = fallbackEl?.getClientRects?.()
                if (fallbackRects) {
                    rect = Array.from(fallbackRects).find(r => r.width > 0 && r.height > 0) || fallbackRects[0]
                }
            }
            if (rect) {
                await this.#scrollToRect(rect, reason)
                return
            }
            if (!this.scrolled && this.pages > 0) {
                await this.#scrollToPage(1, reason)
                return
            }
            return
        }
        // if anchor is a fraction
        if (typeof anchor !== 'number' || !Number.isFinite(anchor)) {
            if (!this.scrolled && this.pages > 0) {
                await this.#scrollToPage(1, reason)
            }
            return
        }
        if (this.scrolled) {
            await this.#scrollTo(anchor * this.viewSize, reason)
            return
        }
        const { pages } = this
        if (!pages) return
        const textPages = pages - 2
        const newPage = Math.round(anchor * (textPages - 1))
        await this.#scrollToPage(newPage + 1, reason)
    }
    #getVisibleRange() {
        if (this.scrolled) return getVisibleRange(this.#view.document,
            this.start + this.#margin, this.end - this.#margin, this.#getRectMapper())
        const size = this.#rtl ? -this.size : this.size
        return getVisibleRange(this.#view.document,
            this.start - size, this.end - size, this.#getRectMapper())
    }
    #afterScroll(reason) {
        const range = this.#getVisibleRange()
        this.#lastVisibleRange = range
        // don't set new anchor if relocation was to scroll to anchor
        if (reason !== 'selection' && reason !== 'navigation' && reason !== 'anchor')
            this.#anchor = range
        else this.#justAnchored = true

        const index = this.#index
        const detail = { reason, range, index }
        if (this.scrolled) detail.fraction = this.start / this.viewSize
        else if (this.pages > 0) {
            const { page, pages } = this
            this.#header.style.visibility = page > 1 ? 'visible' : 'hidden'
            detail.fraction = (page - 1) / (pages - 2)
            detail.size = 1 / (pages - 2)
            if (reason !== 'anchor' && page <= 2) {
                const prevIdx = this.#adjacentIndex(-1)
                if (prevIdx != null && !this.#preloadPool.has(prevIdx)) {
                    this.#scheduleAdjacentPreload(true)
                }
            }
        }
        this.dispatchEvent(new CustomEvent('relocate', { detail }))
    }
    #evictPreloadIfFull() {
        while (this.#preloadPool.size >= Paginator.MAX_PRELOAD_VIEWS) {
            let oldestKey = null
            let oldestTs = Infinity
            for (const [k, v] of this.#preloadPool.entries()) {
                if (v.lastUsed < oldestTs) {
                    oldestTs = v.lastUsed
                    oldestKey = k
                }
            }
            if (oldestKey === null) break
            const evicted = this.#preloadPool.get(oldestKey)
            this.#preloadPool.delete(oldestKey)
            try {
                evicted.view.destroy()
                this.#container.removeChild(evicted.view.element)
            } catch (_e) {}
            if (oldestKey !== this.#index) {
                try { this.sections?.[oldestKey]?.unload?.() } catch (_e) {}
            }
        }
    }
    #preloadingIndices = new Set()
    async #preloadOneSection(idx, ver) {
        if (ver !== this.#preloadVersion || idx == null || idx === this.#index) return false
        if (this.#preloadPool.has(idx) || this.#preloadingIndices.has(idx) || !this.#canGoToIndex(idx) || !this.sections?.[idx]) return false
        this.#preloadingIndices.add(idx)
        try {
        let src = null
        try {
            src = await this.sections[idx].load()
        } catch (_e) {
            return false
        }
        if (ver !== this.#preloadVersion || !src || idx === this.#index || this.#preloadPool.has(idx)) {
            if (idx !== this.#index) {
                try { this.sections?.[idx]?.unload?.() } catch (_e) {}
            }
            return false
        }
        const preView = new View({
            container: this,
            onExpand: () => {
                if (this.#view === preView) {
                    this.#scrollToAnchor(this.#anchor)
                }
            },
        })
        Object.assign(preView.element.style, {
            position: 'absolute',
            top: '0',
            left: '0',
            visibility: 'hidden',
            pointerEvents: 'none',
            zIndex: '-1',
        })
        this.#container.append(preView.element)

        let capturedMeta = { vertical: false, rtl: false, background: '' }
        const afterLoad = doc => {
            if (doc.head) {
                const $styleBefore = doc.createElement('style')
                doc.head.prepend($styleBefore)
                const $style = doc.createElement('style')
                doc.head.append($style)
                this.#styleMap.set(doc, [$styleBefore, $style])
            }
            this.#applyStylesToDoc(doc)
        }
        const beforeRenderPreload = details => {
            capturedMeta = {
                vertical: Boolean(details.vertical),
                rtl: Boolean(details.rtl),
                background: details.background || '',
            }
            const layout = this.#computeLayoutOnly(capturedMeta)
            if (layout.flow === 'scrolled') {
                return { flow: layout.flow, margin: layout.margin, gap: layout.gap, columnWidth: layout.columnWidth }
            }
            return {
                height: layout.height,
                width: layout.width,
                margin: layout.safeMargin,
                gap: layout.gap,
                columnWidth: layout.columnWidth,
                divisor: layout.divisor,
                pageStride: layout.pageStride,
            }
        }

        try {
            await preView.load(src, afterLoad, beforeRenderPreload)
        } catch (_e) {
            try {
                preView.destroy()
                this.#container.removeChild(preView.element)
            } catch (_e2) {}
            if (idx !== this.#index) {
                try { this.sections?.[idx]?.unload?.() } catch (_e2) {}
            }
            return false
        }
        if (ver !== this.#preloadVersion || idx === this.#index || this.#preloadPool.has(idx)) {
            try {
                preView.destroy()
                this.#container.removeChild(preView.element)
            } catch (_e2) {}
            if (idx !== this.#index) {
                try { this.sections?.[idx]?.unload?.() } catch (_e2) {}
            }
            return false
        }
        this.#evictPreloadIfFull()
        this.#preloadPool.set(idx, {
            index: idx,
            view: preView,
            doc: preView.document,
            vertical: capturedMeta.vertical,
            rtl: capturedMeta.rtl,
            background: capturedMeta.background,
            lastUsed: Date.now(),
        })
        return true
        } finally {
            this.#preloadingIndices.delete(idx)
        }
    }
    async preloadAdjacentNow(preferPrevFirst = false) {
        if (!this.sections || this.#index < 0) return 0
        const ver = this.#preloadVersion
        const nextIdx = this.#adjacentIndex(1)
        const prevIdx = this.#adjacentIndex(-1)
        const candidates = []
        if (preferPrevFirst) {
            if (prevIdx != null) candidates.push(prevIdx)
            if (nextIdx != null) candidates.push(nextIdx)
        } else {
            if (nextIdx != null) candidates.push(nextIdx)
            if (prevIdx != null && (this.page <= 2 || !nextIdx)) candidates.push(prevIdx)
        }
        let loaded = 0
        for (const idx of candidates) {
            if (ver !== this.#preloadVersion) break
            const ok = await this.#preloadOneSection(idx, ver)
            if (ok) loaded++
        }
        return loaded
    }
    #scheduleAdjacentPreload(preferPrevFirst = false) {
        if (!this.sections || this.#index < 0) return
        if (this.#preloadTimer !== null) {
            if (this.#preloadIsIdle && typeof globalThis.cancelIdleCallback === 'function') {
                globalThis.cancelIdleCallback(this.#preloadTimer)
            } else {
                clearTimeout(this.#preloadTimer)
            }
            this.#preloadTimer = null
            this.#preloadIsIdle = false
        }
        const ver = this.#preloadVersion
        const run = () => {
            if (ver !== this.#preloadVersion) return
            if (typeof globalThis.requestIdleCallback === 'function') {
                this.#preloadIsIdle = true
                this.#preloadTimer = globalThis.requestIdleCallback(() => {
                    this.#preloadTimer = null
                    this.#preloadIsIdle = false
                    this.preloadAdjacentNow(preferPrevFirst)
                }, { timeout: 300 })
            } else {
                this.#preloadTimer = null
                this.#preloadIsIdle = false
                this.preloadAdjacentNow(preferPrevFirst)
            }
        }
        this.#preloadIsIdle = false
        this.#preloadTimer = setTimeout(run, 150)
    }
    #applyStylesToDoc(doc) {
        const $$styles = this.#styleMap.get(doc)
        if (!$$styles) return false
        const [$beforeStyle, $style] = $$styles
        const styles = this.#styles
        if (Array.isArray(styles)) {
            const [beforeStyle, style] = styles
            $beforeStyle.textContent = beforeStyle
            $style.textContent = style
        } else if (styles !== undefined) {
            $style.textContent = styles
        }
        return true
    }
    async #display(promise) {
        const seq = ++this.#displaySeq
        const { index, src, anchor, onLoad, select, prevIndex } = await promise
        if (seq !== this.#displaySeq) return
        const hasFocus = this.#view?.document?.hasFocus()
        if (src) {
            const oldView = this.#view
            const newView = new View({
                container: this,
                onExpand: () => {
                    if (this.#view === newView) {
                        this.#scrollToAnchor(this.#anchor)
                    }
                },
            })
            Object.assign(newView.element.style, {
                position: 'absolute',
                top: '0',
                left: '0',
                visibility: 'hidden',
                pointerEvents: 'none',
                zIndex: '0',
            })
            this.#container.append(newView.element)

            const afterLoad = doc => {
                if (doc.head) {
                    const $styleBefore = doc.createElement('style')
                    doc.head.prepend($styleBefore)
                    const $style = doc.createElement('style')
                    doc.head.append($style)
                    this.#styleMap.set(doc, [$styleBefore, $style])
                }
                this.#applyStylesToDoc(doc)
                onLoad?.({ doc, index })
            }
            const beforeRender = details => {
                const savedBg = this.#background.style.background
                const layout = this.#beforeRender(details)
                if (oldView) {
                    this.#background.style.background = savedBg
                }
                return layout
            }
            await newView.load(src, afterLoad, beforeRender)
            if (seq !== this.#displaySeq) {
                newView.destroy()
                this.#container.removeChild(newView.element)
                return
            }

            this.#dragOffsetPx = 0
            this.#dragTouchY = null
            if (oldView) {
                oldView.destroy()
                this.#container.removeChild(oldView.element)
            }
            if (typeof prevIndex === 'number' && prevIndex >= 0 && prevIndex !== index) {
                this.sections[prevIndex]?.unload?.()
            }
            Object.assign(newView.element.style, {
                position: '',
                top: '',
                left: '',
                visibility: '',
                pointerEvents: '',
                zIndex: '',
            })
            this.#index = index
            this.#view = newView
            this.lastSwapPreloaded = false
            this.#pruneFarPreloads(index)
            this.dispatchEvent(new CustomEvent('create-overlayer', {
                detail: {
                    doc: newView.document, index,
                    attach: overlayer => newView.overlayer = overlayer,
                },
            }))
            if (newView.document) {
                this.#background.style.background = getBackground(newView.document)
            }
        } else {
            this.#index = index
        }
        if (!this.#view) return
        await this.scrollToAnchor((typeof anchor === 'function'
            ? anchor(this.#view.document) : anchor) ?? 0, select)
        if (hasFocus) this.focusView()
        this.#scheduleAdjacentPreload(false)
    }
    async #displayPreloaded(entry, anchor, select, prevIndex) {
        const seq = ++this.#displaySeq
        const hasFocus = this.#view?.document?.hasFocus()
        const oldView = this.#view
        this.#dragOffsetPx = 0
        this.#dragTouchY = null
        if (oldView) {
            oldView.destroy()
            this.#container.removeChild(oldView.element)
        }
        if (typeof prevIndex === 'number' && prevIndex >= 0 && prevIndex !== entry.index) {
            this.sections[prevIndex]?.unload?.()
        }
        Object.assign(entry.view.element.style, {
            position: '',
            top: '',
            left: '',
            visibility: '',
            pointerEvents: '',
            zIndex: '',
        })
        this.#index = entry.index
        this.#view = entry.view
        this.lastSwapPreloaded = true
        this.#pruneFarPreloads(entry.index)
        this.#beforeRender({
            vertical: entry.vertical,
            rtl: entry.rtl,
            background: entry.background,
        })
        this.dispatchEvent(new CustomEvent('load', { detail: { doc: entry.doc, index: entry.index } }))
        this.dispatchEvent(new CustomEvent('create-overlayer', {
            detail: {
                doc: entry.doc,
                index: entry.index,
                attach: overlayer => entry.view.overlayer = overlayer,
            },
        }))
        if (entry.doc) {
            this.#background.style.background = getBackground(entry.doc)
        }
        if (seq !== this.#displaySeq || !this.#view) return
        await this.scrollToAnchor((typeof anchor === 'function'
            ? anchor(this.#view.document) : anchor) ?? 0, select)
        if (hasFocus) this.focusView()
        this.#scheduleAdjacentPreload(false)
    }
    #canGoToIndex(index) {
        return index >= 0 && index <= this.sections.length - 1
    }
    async #goTo({ index, anchor, select}) {
        if (index === this.#index) await this.#display({ index, anchor, select })
        else if (this.#preloadPool.has(index)) {
            const entry = this.#preloadPool.get(index)
            this.#preloadPool.delete(index)
            const oldIndex = this.#index
            await this.#displayPreloaded(entry, anchor, select, oldIndex)
        } else {
            // Cancel any in-flight background preload so section.load() does not race
            this.#preloadVersion++
            const oldIndex = this.#index
            const onLoad = detail => {
                this.#applyStylesToDoc(detail.doc)
                this.dispatchEvent(new CustomEvent('load', { detail }))
            }
            await this.#display(Promise.resolve(this.sections[index].load())
                .then(src => ({ index, src, anchor, onLoad, select, prevIndex: oldIndex }))
                .catch(e => {
                    console.warn(e)
                    console.warn(new Error(`Failed to load section ${index}`))
                    return {}
                }))
        }
    }
    async goTo(target) {
        if (this.#locked) return
        const resolved = await target
        if (this.#canGoToIndex(resolved.index)) return this.#goTo(resolved)
    }
    #scrollPrev(distance) {
        if (!this.#view) return true
        if (this.scrolled) {
            if (this.start > 0) return this.#scrollTo(
                Math.max(0, this.start - (distance ?? this.size)), null, true)
            return true
        }
        if (this.atStart) return
        const page = this.page - 1
        return this.#scrollToPage(page, 'page', true).then(() => page <= 0)
    }
    #scrollNext(distance) {
        if (!this.#view) return true
        if (this.scrolled) {
            if (this.viewSize - this.end > 2) return this.#scrollTo(
                Math.min(this.viewSize, distance ? this.start + distance : this.end), null, true)
            return true
        }
        if (this.atEnd) return
        const page = this.page + 1
        const pages = this.pages
        return this.#scrollToPage(page, 'page', true).then(() => page >= pages - 1)
    }
    get atStart() {
        return this.#adjacentIndex(-1) == null && this.page <= 1
    }
    get atEnd() {
        return this.#adjacentIndex(1) == null && this.page >= this.pages - 2
    }
    #adjacentIndex(dir) {
        for (let index = this.#index + dir; this.#canGoToIndex(index); index += dir)
            if (this.sections[index]?.linear !== 'no') return index
    }
    async #turnPage(dir, distance) {
        if (this.#locked) return
        this.#locked = true
        try {
            const prev = dir === -1
            if (!this.scrolled && (prev ? this.page <= 1 : this.page >= this.pages - 2)) {
                const nextIndex = this.#adjacentIndex(dir)
                if (nextIndex != null) {
                    await this.#goTo({
                        index: nextIndex,
                        anchor: prev ? () => 1 : () => 0,
                    })
                }
                return
            }
            const shouldGo = await (prev ? this.#scrollPrev(distance) : this.#scrollNext(distance))
            if (shouldGo) await this.#goTo({
                index: this.#adjacentIndex(dir),
                anchor: prev ? () => 1 : () => 0,
            })
            if (!this.hasAttribute('animated')) await wait(50)
        } finally {
            this.#locked = false
            if (this.#pendingSnap) {
                this.#pendingSnap = false
                await this.snapToNearestPage()
            }
        }
    }
    prev(distance) {
        return this.#turnPage(-1, distance)
    }
    next(distance) {
        return this.#turnPage(1, distance)
    }
    prevSection() {
        return this.goTo({ index: this.#adjacentIndex(-1) })
    }
    nextSection() {
        return this.goTo({ index: this.#adjacentIndex(1) })
    }
    firstSection() {
        const index = this.sections.findIndex(section => section.linear !== 'no')
        return this.goTo({ index })
    }
    lastSection() {
        const index = this.sections.findLastIndex(section => section.linear !== 'no')
        return this.goTo({ index })
    }
    getContents() {
        if (this.#view) return [{
            index: this.#index,
            overlayer: this.#view.overlayer,
            doc: this.#view.document,
        }]
        return []
    }
    setStyles(styles, targetDoc = this.#view?.document) {
        const changed = this.#styles !== styles
        this.#styles = styles
        if (!this.#applyStylesToDoc(targetDoc)) return

        if (targetDoc === this.#view?.document) {
            if (changed) this.clearPreloadPool()
            // NOTE: needs `requestAnimationFrame` in Chromium
            requestAnimationFrame(() =>
                this.#background.style.background = getBackground(this.#view.document))

            // needed because the resize observer doesn't work in Firefox
            this.#view?.document?.fonts?.ready?.then(() => this.#view?.expand())
        }
    }
    focusView() {
        this.#view.document.defaultView.focus()
    }
    destroy() {
        this.clearPreloadPool()
        this.#observer.unobserve(this)
        this.#view?.destroy()
        this.#view = null
        this.sections[this.#index]?.unload?.()
        this.#mediaQuery.removeEventListener('change', this.#mediaQueryListener)
    }
}

customElements.define('foliate-paginator', Paginator)
