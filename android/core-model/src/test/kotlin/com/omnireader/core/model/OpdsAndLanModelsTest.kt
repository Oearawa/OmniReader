package com.omnireader.core.model

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test
import java.io.File

class OpdsAndLanModelsTest {
    private fun findVectorsFile(): File {
        val candidates = listOf(
            File("../shared/test-vectors/lan_and_opds.vectors.json"),
            File("../../shared/test-vectors/lan_and_opds.vectors.json"),
            File("shared/test-vectors/lan_and_opds.vectors.json"),
        )
        return candidates.first { it.isFile }
    }

    @Test
    fun passesAllSharedLanAndOpdsVectors() {
        val root = Json.parseToJsonElement(findVectorsFile().readText(Charsets.UTF_8)).jsonObject

        for (el in root["sanitizeFilenameCases"]!!.jsonArray) {
            val c = el.jsonObject
            val id = c["id"]!!.jsonPrimitive.content
            val raw = c["raw"]!!.jsonPrimitive.content
            val expectValid = c["expectValid"]!!.jsonPrimitive.boolean
            val expectedSafeName = c["expectedSafeName"]!!.jsonPrimitive.content
            val expectedExt = c["expectedExtension"]!!.jsonPrimitive.content
            val expectedFormat = c["expectedFormat"]!!.jsonPrimitive.content.takeIf { it != "null" }

            val actual = OpdsAndLanAlgorithms.sanitizeTransferFilename(raw)
            assertEquals("$id: valid", expectValid, actual.valid)
            assertEquals("$id: safeName", expectedSafeName, actual.safeName)
            assertEquals("$id: extension", expectedExt, actual.extension)
            assertEquals("$id: format", expectedFormat, actual.format?.name)
        }

        for (el in root["resolveUrlCases"]!!.jsonArray) {
            val c = el.jsonObject
            val id = c["id"]!!.jsonPrimitive.content
            val actual = OpdsAndLanAlgorithms.resolveOpdsUrl(
                c["baseUrl"]!!.jsonPrimitive.content,
                c["href"]!!.jsonPrimitive.content,
            )
            assertEquals("$id: resolveOpdsUrl", c["expected"]!!.jsonPrimitive.content, actual)
        }

        for (el in root["searchTemplateCases"]!!.jsonArray) {
            val c = el.jsonObject
            val id = c["id"]!!.jsonPrimitive.content
            val actual = OpdsAndLanAlgorithms.expandOpdsSearchTemplate(
                c["templateUrl"]!!.jsonPrimitive.content,
                c["query"]!!.jsonPrimitive.content,
            )
            assertEquals("$id: expandOpdsSearchTemplate", c["expected"]!!.jsonPrimitive.content, actual)
        }

        for (el in root["classifyLinkCases"]!!.jsonArray) {
            val c = el.jsonObject
            val id = c["id"]!!.jsonPrimitive.content
            val actual = OpdsAndLanAlgorithms.classifyOpdsLink(
                c["rel"]!!.jsonPrimitive.content,
                c["type"]!!.jsonPrimitive.content,
                c["href"]!!.jsonPrimitive.content,
            )
            assertEquals("$id: kind", c["expectedKind"]!!.jsonPrimitive.content.uppercase(), actual.kind.name)
            val expectedFmt = c["expectedFormat"]!!.jsonPrimitive.content.takeIf { it != "null" }
            assertEquals("$id: format", expectedFmt, actual.format)
        }
    }

    @Test
    fun inMemoryOpdsCatalogDaoCrudAndOrdering() = runBlocking {
        val store = InMemoryPersistenceStore()
        val c1 = OpdsCatalogConfig("cat-1", "Calibre", "http://198.51.100.2:8083/opds", "u1", "p1", 100L, 100L)
        val c2 = OpdsCatalogConfig("cat-2", "Komga", "https://komga.local/opds", null, null, 200L, 300L)
        store.opdsCatalogs.upsert(c1)
        store.opdsCatalogs.upsert(c2)

        val listed = store.opdsCatalogs.listAll()
        assertEquals(listOf("cat-2", "cat-1"), listed.map { it.catalogId })
        assertNotNull(store.opdsCatalogs.getById("cat-1"))
        assertEquals("u1", store.opdsCatalogs.getById("cat-1")?.username)

        store.opdsCatalogs.upsert(c1.copy(name = "Calibre Home", updatedAt = 500L))
        assertEquals(listOf("cat-1", "cat-2"), store.opdsCatalogs.listAll().map { it.catalogId })
        assertEquals("Calibre Home", store.opdsCatalogs.getById("cat-1")?.name)

        store.opdsCatalogs.deleteById("cat-2")
        assertNull(store.opdsCatalogs.getById("cat-2"))
        assertEquals(1, store.opdsCatalogs.listAll().size)
    }
}
