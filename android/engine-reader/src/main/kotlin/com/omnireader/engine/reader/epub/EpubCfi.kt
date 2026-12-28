package com.omnireader.engine.reader.epub

import kotlin.math.min

data class ParsedEpubCfi(
    val valid: Boolean,
    val spineIndex: Int = -1,
    val spineStep: Int = -1,
    val idAssertion: String? = null,
    val steps: List<Int> = emptyList(),
    val charOffset: Int = 0,
    val error: String? = null,
)

/**
 * Deterministic EPUB CFI parser, builder, and comparator aligned with
 * `shared/epub-runtime/src/cfi.mjs` and `shared/test-vectors/epub_cfi.vectors.json`.
 */
object EpubCfi {
    private val CFI_REGEX = Regex("^epubcfi\\(/6/(\\d+)(?:\\[([^\\]]+)\\])?!(/[^:]+)(?::(\\d+))?\\)$")
    private val STEP_ASSERTION_REGEX = Regex("\\[[^\\]]*\\]$")
    private val DIGITS_REGEX = Regex("^\\d+$")

    fun build(
        spineIndex: Int,
        elementSteps: List<Int> = listOf(4, 2),
        charOffset: Int = 0,
        idAssertion: String? = null,
    ): String {
        require(spineIndex >= 0) { "Invalid spineIndex: $spineIndex" }
        val spineStep = (spineIndex + 1) * 2
        val assertion = if (!idAssertion.isNullOrEmpty()) "[$idAssertion]" else ""
        val steps = if (elementSteps.isNotEmpty()) elementSteps else listOf(4, 2)
        val safeOffset = charOffset.coerceAtLeast(0)
        return "epubcfi(/6/$spineStep$assertion!/${steps.joinToString("/")}/1:$safeOffset)"
    }

    fun parse(cfi: String?): ParsedEpubCfi {
        if (cfi == null) return ParsedEpubCfi(valid = false, error = "null_input")
        val match = CFI_REGEX.matchEntire(cfi.trim())
            ?: return ParsedEpubCfi(valid = false, error = "invalid_syntax")

        val spineStep = match.groupValues[1].toIntOrNull()
            ?: return ParsedEpubCfi(valid = false, error = "invalid_spine_step")
        if (spineStep < 2 || spineStep % 2 != 0) {
            return ParsedEpubCfi(valid = false, error = "invalid_spine_step")
        }

        val spineIndex = spineStep / 2 - 1
        val idAssertion = match.groupValues[2].ifEmpty { null }
        val rawPath = match.groupValues[3]
        val charOffset = if (match.groupValues[4].isNotEmpty()) {
            match.groupValues[4].toIntOrNull() ?: return ParsedEpubCfi(valid = false, error = "invalid_offset")
        } else {
            0
        }

        val segments = rawPath.split('/').filter { it.isNotEmpty() }
        val steps = mutableListOf<Int>()
        for (seg in segments) {
            val clean = STEP_ASSERTION_REGEX.replace(seg, "")
            if (!DIGITS_REGEX.matches(clean)) {
                return ParsedEpubCfi(valid = false, error = "invalid_path_step")
            }
            steps.add(clean.toInt())
        }
        if (steps.isEmpty()) {
            return ParsedEpubCfi(valid = false, error = "empty_path")
        }

        return ParsedEpubCfi(
            valid = true,
            spineIndex = spineIndex,
            spineStep = spineStep,
            idAssertion = idAssertion,
            steps = steps,
            charOffset = charOffset,
        )
    }

    fun extractSpineIndex(cfi: String?): Int {
        val parsed = parse(cfi)
        return if (parsed.valid) parsed.spineIndex else -1
    }

    fun compare(cfiA: String, cfiB: String): Int {
        val a = parse(cfiA)
        val b = parse(cfiB)
        if (!a.valid || !b.valid) {
            return cfiA.compareTo(cfiB).coerceIn(-1, 1)
        }
        if (a.spineIndex != b.spineIndex) return if (a.spineIndex < b.spineIndex) -1 else 1
        val minLen = min(a.steps.size, b.steps.size)
        for (i in 0 until minLen) {
            if (a.steps[i] != b.steps[i]) return if (a.steps[i] < b.steps[i]) -1 else 1
        }
        if (a.steps.size != b.steps.size) return if (a.steps.size < b.steps.size) -1 else 1
        if (a.charOffset != b.charOffset) return if (a.charOffset < b.charOffset) -1 else 1
        return 0
    }
}
