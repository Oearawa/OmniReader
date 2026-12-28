package com.omnireader.core.model

import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class SharedTestVectorsTest {

    private val vectorJson = Json { ignoreUnknownKeys = true }

    private fun resolveVectorsDir(): File {
        val candidates = listOf(
            File("../../shared/test-vectors"),
            File("../shared/test-vectors"),
            File("shared/test-vectors"),
        )
        return candidates.firstOrNull { it.isDirectory }
            ?: error("Unable to locate shared/test-vectors from cwd=${File("").absolutePath}")
    }

    @Serializable
    private data class PartialHashInputSpec(
        val type: String,
        val text: String? = null,
        val length: Int? = null,
        val seed: Int? = null,
    )

    @Serializable
    private data class PartialHashCase(
        val id: String,
        val input: PartialHashInputSpec,
        val expectedFileSize: Int,
        val expectedSha256: String,
    )

    @Serializable
    private data class PartialHashVectorFile(
        val cases: List<PartialHashCase>,
    )

    @Serializable
    private data class SyncConflictCase(
        val id: String,
        val local: SyncRecord? = null,
        val remote: SyncRecord? = null,
        val expectedAction: SyncConflictAction,
        val expectedReason: String,
    )

    @Serializable
    private data class SyncConflictVectorFile(
        val cases: List<SyncConflictCase>,
    )

    @Serializable
    private data class TxtAnchorCase(
        val id: String,
        val chapterText: String,
        val expectedCharOffset: Int,
        val anchorText: String,
        val windowRadius: Int,
        val expectedResolvedOffset: Int,
        val expectedMatchType: String,
    )

    @Serializable
    private data class TxtAnchorVectorFile(
        val cases: List<TxtAnchorCase>,
    )

    @Serializable
    private data class ContractSample(
        val id: String,
        val schema: String,
        val expectValid: Boolean,
        val payload: JsonElement,
    )

    @Serializable
    private data class ContractSampleFile(
        val samples: List<ContractSample>,
    )

    private fun generateBytes(spec: PartialHashInputSpec): ByteArray = when (spec.type) {
        "literal_utf8" -> requireNotNull(spec.text).toByteArray(Charsets.UTF_8)
        "lcg_bytes" -> {
            val length = requireNotNull(spec.length)
            val seed = requireNotNull(spec.seed)
            ByteArray(length) { i ->
                ((seed + i * 31 + (i / 256) * 17) and 0xff).toByte()
            }
        }
        else -> error("Unsupported input spec type: ${spec.type}")
    }

    @Test
    fun partialHash_matchesAllSharedTestVectors() {
        val file = File(resolveVectorsDir(), "partial_hash.vectors.json")
        val vectors = vectorJson.decodeFromString<PartialHashVectorFile>(file.readText(Charsets.UTF_8))
        assertTrue("Expected at least 5 partial hash cases", vectors.cases.size >= 5)

        for (c in vectors.cases) {
            val bytes = generateBytes(c.input)
            assertEquals("${c.id}: byte length mismatch", c.expectedFileSize, bytes.size)

            val actualFromBytes = PartialHash.compute(bytes)
            assertEquals("${c.id}: ByteArray SHA-256 mismatch", c.expectedSha256, actualFromBytes)

            val tempFile = File.createTempFile("omnireader_${c.id}_", ".bin")
            try {
                tempFile.writeBytes(bytes)
                val actualFromFile = PartialHash.compute(tempFile)
                assertEquals("${c.id}: File SHA-256 mismatch", c.expectedSha256, actualFromFile)
            } finally {
                tempFile.delete()
            }
        }
    }

    @Test
    fun syncConflict_matchesAllSharedTestVectors() {
        val file = File(resolveVectorsDir(), "sync_conflict.vectors.json")
        val vectors = vectorJson.decodeFromString<SyncConflictVectorFile>(file.readText(Charsets.UTF_8))
        assertTrue("Expected at least 6 sync conflict cases", vectors.cases.size >= 6)

        for (c in vectors.cases) {
            val result = SyncConflictResolver.resolve(c.local, c.remote)
            assertEquals("${c.id}: action mismatch", c.expectedAction, result.action)
            assertEquals("${c.id}: reason mismatch", c.expectedReason, result.reason)
        }
    }

    @Test
    fun txtAnchorFallback_matchesAllSharedTestVectors() {
        val file = File(resolveVectorsDir(), "txt_anchor_fallback.vectors.json")
        val vectors = vectorJson.decodeFromString<TxtAnchorVectorFile>(file.readText(Charsets.UTF_8))
        assertTrue("Expected at least 6 TXT anchor fallback cases", vectors.cases.size >= 6)

        for (c in vectors.cases) {
            val result = TxtAnchorResolver.resolve(
                chapterText = c.chapterText,
                expectedCharOffset = c.expectedCharOffset,
                anchorText = c.anchorText,
                windowRadius = c.windowRadius,
            )
            assertEquals("${c.id}: resolvedOffset mismatch", c.expectedResolvedOffset, result.resolvedOffset)
            assertEquals("${c.id}: matchType mismatch", c.expectedMatchType, result.matchType.wireValue)
        }
    }

    @Test
    fun contractSamples_validSamplesRoundTripSerializeCleanly() {
        val file = File(resolveVectorsDir(), "contract_samples.vectors.json")
        val samples = vectorJson.decodeFromString<ContractSampleFile>(file.readText(Charsets.UTF_8))
        val validSamples = samples.samples.filter { it.expectValid }
        assertTrue("Expected valid contract samples", validSamples.isNotEmpty())

        for (sample in validSamples) {
            val raw = sample.payload.toString()
            when (sample.schema) {
                "book.schema.json" -> {
                    val decoded = OmniJson.instance.decodeFromString<Book>(raw)
                    val reEncoded = OmniJson.instance.encodeToString(decoded)
                    assertEquals(decoded, OmniJson.instance.decodeFromString<Book>(reEncoded))
                }
                "locator.schema.json" -> {
                    val decoded = OmniJson.instance.decodeFromString<Locator>(raw)
                    val reEncoded = OmniJson.instance.encodeToString(decoded)
                    assertEquals(decoded, OmniJson.instance.decodeFromString<Locator>(reEncoded))
                }
                "sync_payload.schema.json" -> {
                    val decoded = OmniJson.instance.decodeFromString<SyncRecord>(raw)
                    val reEncoded = OmniJson.instance.encodeToString(decoded)
                    assertEquals(decoded, OmniJson.instance.decodeFromString<SyncRecord>(reEncoded))
                }
                else -> error("Unhandled schema: ${sample.schema}")
            }
        }
    }
}
