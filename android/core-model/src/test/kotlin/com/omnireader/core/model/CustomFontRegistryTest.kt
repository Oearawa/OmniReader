package com.omnireader.core.model

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CustomFontRegistryTest {

    @Test
    fun importDeleteAndMissingFallbackWorkCorrectly() = runBlocking {
        val store = InMemoryCustomFontStore()
        val registry = CustomFontRegistry(store)
        val fakeFontBytes = byteArrayOf(0x00, 0x01, 0x00, 0x00, 0x10, 0x20)

        // Reject unsupported extension and tiny files
        assertNull(registry.importFont("notes.txt", fakeFontBytes))
        assertNull(registry.importFont("mini.ttf", byteArrayOf(1, 2)))

        // Import .ttf and .otf
        val ttfRecord = registry.importFont("LXGWWenKai.ttf", fakeFontBytes, nowMs = 1000L)
        assertNotNull(ttfRecord)
        assertEquals("ttf", ttfRecord!!.format)
        assertEquals("LXGWWenKai", ttfRecord.displayName)

        val otfRecord = registry.importFont("SourceHanSerif.otf", fakeFontBytes, nowMs = 2000L)
        assertNotNull(otfRecord)
        assertEquals("otf", otfRecord!!.format)

        val listed = registry.listFonts()
        assertEquals(2, listed.size)
        assertEquals(otfRecord.fontId, listed[0].fontId)

        // Resolve existing imported font
        val resolved = registry.resolveFontForRender("custom:${ttfRecord.fontId}")
        assertNotNull(resolved)
        assertEquals(ttfRecord.fontId, resolved!!.fontId)

        // Built-in or missing synced custom font safely returns null (fallback to system)
        assertNull(registry.resolveFontForRender("system"))
        assertNull(registry.resolveFontForRender("custom:synced_from_other_device_missing"))

        // Delete removes both file & manifest entry cleanly
        assertTrue(registry.deleteFont(ttfRecord.fontId))
        assertFalse(store.fontFileExists(ttfRecord.filePath))
        assertNull(registry.resolveFontForRender("custom:${ttfRecord.fontId}"))
        assertFalse(registry.deleteFont("non_existent_font_id"))
    }

    @Test
    fun readerSettingsClampingAcceptsValidCustomFontAndRejectsTraversal() {
        val valid = ReaderSettings(fontFamily = "custom:LXGWWenKai_3e8").clamped()
        assertEquals("custom:LXGWWenKai_3e8", valid.fontFamily)

        val traversal = ReaderSettings(fontFamily = "custom:../evil").clamped()
        assertEquals("system", traversal.fontFamily)

        val unknown = ReaderSettings(fontFamily = "comic-sans").clamped()
        assertEquals("system", unknown.fontFamily)

        assertEquals("custom:abc-12_Z", sanitizeFontFamilyWire("  custom:abc-12_Z "))
        assertEquals("system", sanitizeFontFamilyWire("custom:bad/slash"))
    }
}
