package com.omnireader.feature.ui.common

/**
 * Deterministic single-flight guard for book opening (Bookshelf tap & Explore Read Now).
 * Prevents duplicate clicks while async progress/source hydration is in flight and
 * guarantees state reset on ready or error.
 */
class BookOpeningGuard {
    var isOpeningBook: Boolean = false
        private set
    var openingBookTitle: String = ""
        private set
    var openingStageMessage: String = ""
        private set
    var lastError: String? = null
        private set
    private var generation: Int = 0

    fun beginOpen(title: String, stageMessage: String = ""): Boolean {
        if (isOpeningBook) return false
        generation += 1
        isOpeningBook = true
        openingBookTitle = title
        openingStageMessage = stageMessage.ifBlank { "正在打开《$title》…" }
        lastError = null
        return true
    }

    fun getGeneration(): Int = generation

    fun isActiveGeneration(gen: Int): Boolean = isOpeningBook && generation == gen

    fun markReady(gen: Int? = null) {
        if (gen != null && gen != generation) return
        isOpeningBook = false
        openingBookTitle = ""
        openingStageMessage = ""
        lastError = null
    }

    fun markError(message: String, gen: Int? = null) {
        if (gen != null && gen != generation) return
        isOpeningBook = false
        openingBookTitle = ""
        openingStageMessage = ""
        lastError = message
    }

    fun cancel(reason: String = "已取消打开") {
        generation += 1
        isOpeningBook = false
        openingBookTitle = ""
        openingStageMessage = ""
        lastError = reason
    }
}
