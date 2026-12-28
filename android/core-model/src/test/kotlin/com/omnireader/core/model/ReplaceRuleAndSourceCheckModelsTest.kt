package com.omnireader.core.model

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class ReplaceRuleAndSourceCheckModelsTest {

    private fun locateVectorsFile(): File {
        val candidates = listOf(
            File("../shared/test-vectors/replace_rules_and_source_check.vectors.json"),
            File("../../shared/test-vectors/replace_rules_and_source_check.vectors.json"),
            File("shared/test-vectors/replace_rules_and_source_check.vectors.json"),
        )
        return candidates.first { it.isFile }
    }

    @Test
    fun sharedVectors_replaceRulesAndRuleImport_allMatch() {
        val raw = locateVectorsFile().readText(Charsets.UTF_8)
        val root = Json.parseToJsonElement(raw).jsonObject

        // 1. replaceRuleCases
        for (cEl in root["replaceRuleCases"]!!.jsonArray) {
            val c = cEl.jsonObject
            val text = c["text"]!!.jsonPrimitive.content
            val ctxObj = c["context"]!!.jsonObject
            val ctx = ReplaceRuleContext(
                bookTitle = ctxObj["bookTitle"]!!.jsonPrimitive.content,
                bookId = ctxObj["bookId"]!!.jsonPrimitive.content,
                sourceId = ctxObj["sourceId"]!!.jsonPrimitive.content,
                target = if (ctxObj["target"]!!.jsonPrimitive.content == "title") {
                    ReplaceRuleTarget.TITLE
                } else {
                    ReplaceRuleTarget.CONTENT
                },
            )
            val rules = c["rules"]!!.jsonArray.map { rEl ->
                val r = rEl.jsonObject
                ReplaceRuleRecord(
                    id = r["id"]!!.jsonPrimitive.content,
                    name = r["name"]!!.jsonPrimitive.content,
                    groupName = r["groupName"]!!.jsonPrimitive.content,
                    pattern = r["pattern"]!!.jsonPrimitive.content,
                    replacement = r["replacement"]!!.jsonPrimitive.content,
                    isRegex = r["isRegex"]!!.jsonPrimitive.boolean,
                    enabled = r["enabled"]!!.jsonPrimitive.boolean,
                    scope = r["scope"]!!.jsonPrimitive.content,
                    excludeScope = r["excludeScope"]!!.jsonPrimitive.content,
                    applyToTitle = r["applyToTitle"]!!.jsonPrimitive.boolean,
                    applyToContent = r["applyToContent"]!!.jsonPrimitive.boolean,
                    sortOrder = r["sortOrder"]!!.jsonPrimitive.int,
                    deleted = r["deleted"]!!.jsonPrimitive.boolean,
                )
            }
            val result = ReplaceRuleEngine.applyToText(text, rules, ctx, revision = 42L)
            assertEquals(c["id"]!!.jsonPrimitive.content, c["expectedText"]!!.jsonPrimitive.content, result.text)
            val expectedInvalid = c["expectedInvalidRuleIds"]!!.jsonArray.map { it.jsonPrimitive.content }
            assertEquals(expectedInvalid, result.invalidRuleIds)
        }

        // 2. ruleImportCases
        for (icEl in root["ruleImportCases"]!!.jsonArray) {
            val ic = icEl.jsonObject
            val report = ReplaceRuleEngine.parseReplaceRulesJson(
                ic["rawJson"]!!.jsonPrimitive.content,
                nowMs = 1764000000000L,
            )
            assertEquals(ic["expectedCount"]!!.jsonPrimitive.int, report.imported.size)
            assertEquals(ic["expectedRejected"]!!.jsonPrimitive.int, report.rejectedCount)
            assertEquals(ic["expectedFirstName"]!!.jsonPrimitive.content, report.imported.first().name)
            assertEquals(ic["expectedFirstGroup"]!!.jsonPrimitive.content, report.imported.first().groupName)
        }
    }

    @Test
    fun regexCache_presets_validate_and_backupOptionalReplaceRules() = runBlocking {
        ReplaceRuleEngine.clearCompiledCache()
        val presets = ReplaceRuleEngine.defaultPresetRules(1000L)
        assertEquals(3, presets.size)
        assertTrue(presets.all { !it.enabled })
        assertNull(ReplaceRuleEngine.validateRegex("\\n{3,}"))
        assertNotNull(ReplaceRuleEngine.validateRegex("[broken("))

        val activeRule = presets.first().copy(enabled = true)
        val out1 = ReplaceRuleEngine.applyToText("A\n\n\n\nB", listOf(activeRule), revision = 10L)
        assertEquals("A\n\nB", out1.text)
        assertEquals(1, ReplaceRuleEngine.compiledCacheSize())
        // Revision bump resets cache cleanly
        ReplaceRuleEngine.applyToText("A\n\n\nB", listOf(activeRule), revision = 11L)
        assertEquals(1, ReplaceRuleEngine.compiledCacheSize())

        // Persistence + Backup round-trip including replace_rules.json
        assertTrue(validateBackupEntryPath("replace_rules.json"))
        val srcStore = InMemoryPersistenceStore()
        srcStore.replaceRules.upsert(activeRule)
        srcStore.replaceRules.setBookReplaceEnabled("book-1", false)
        assertFalse(srcStore.replaceRules.isBookReplaceEnabled("book-1"))
        assertTrue(srcStore.replaceRules.isBookReplaceEnabled("book-other"))

        val bundle = BackupArchiveCodec.buildBackupBundle(srcStore, nowMs = 5000L)
        val entries = BackupArchiveCodec.encodeBackupEntries(bundle)
        assertTrue(entries.containsKey("replace_rules.json"))
        val decoded = BackupArchiveCodec.decodeAndValidateBackupEntries(entries)
        val dstStore = InMemoryPersistenceStore()
        BackupArchiveCodec.restoreBackupIntoStore(dstStore, decoded)
        assertEquals(1, dstStore.replaceRules.listActive().size)
        assertEquals(activeRule.id, dstStore.replaceRules.listActive().first().id)

        // Legacy backup without replace_rules.json still decodes cleanly
        val legacyEntries = entries.filterKeys { it != "replace_rules.json" }
        val legacyDecoded = BackupArchiveCodec.decodeAndValidateBackupEntries(legacyEntries)
        assertTrue(legacyDecoded.bundle.replaceRules.isEmpty())
    }
}
