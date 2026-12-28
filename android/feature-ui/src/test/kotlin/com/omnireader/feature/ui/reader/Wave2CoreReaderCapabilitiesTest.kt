package com.omnireader.feature.ui.reader

import com.omnireader.core.model.ChineseScriptConverter
import com.omnireader.core.model.ReaderSettings
import com.omnireader.core.model.ReaderTapAction
import com.omnireader.core.model.ReaderUxHelpers
import com.omnireader.core.model.mergeReaderSettings
import com.omnireader.engine.reader.pdf.PdfTextStreamSearch
import java.io.ByteArrayOutputStream
import java.util.zip.Deflater
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class Wave2CoreReaderCapabilitiesTest {
    @Test
    fun chineseScriptConverter_convertsSimplifiedAndTraditional() {
        val simplified = "阅读本书时可以自由转换简体和繁体文字，体验极佳。"
        val traditional = ChineseScriptConverter.convert(simplified, ChineseScriptConverter.MODE_S2T)
        assertTrue(traditional.contains("閱讀"))
        assertTrue(traditional.contains("書"))
        assertTrue(traditional.contains("體"))
        assertEquals(simplified, ChineseScriptConverter.convert(simplified, ChineseScriptConverter.MODE_OFF))

        val backToSimp = ChineseScriptConverter.convert("閱讀書籍與體會", ChineseScriptConverter.MODE_T2S)
        assertTrue(backToSimp.contains("阅读"))
        assertTrue(backToSimp.contains("书"))
        assertEquals(ChineseScriptConverter.MODE_OFF, ChineseScriptConverter.sanitizeMode("unknown"))
    }

    @Test
    fun nineGridTapZone_evaluatesPresetsAndCustomActions() {
        val defaultGrid = ReaderUxHelpers.resolveTapZonePresetGrid("default")
        assertEquals(
            ReaderTapAction.PREV_PAGE,
            ReaderUxHelpers.evaluateNineGridTapZone(0.1, 0.5, defaultGrid, hasOverlayOpen = false, wasDraggingPastSlop = false),
        )
        assertEquals(
            ReaderTapAction.TOGGLE_HUD,
            ReaderUxHelpers.evaluateNineGridTapZone(0.5, 0.5, defaultGrid, hasOverlayOpen = false, wasDraggingPastSlop = false),
        )
        assertEquals(
            ReaderTapAction.NEXT_PAGE,
            ReaderUxHelpers.evaluateNineGridTapZone(0.9, 0.5, defaultGrid, hasOverlayOpen = false, wasDraggingPastSlop = false),
        )

        val leftNextGrid = ReaderUxHelpers.resolveTapZonePresetGrid("left_next")
        assertEquals(
            ReaderTapAction.NEXT_PAGE,
            ReaderUxHelpers.evaluateNineGridTapZone(0.1, 0.5, leftNextGrid, hasOverlayOpen = false, wasDraggingPastSlop = false),
        )

        val rightHandGrid = ReaderUxHelpers.resolveTapZonePresetGrid("right_hand")
        assertEquals(
            ReaderTapAction.NEXT_PAGE,
            ReaderUxHelpers.evaluateNineGridTapZone(0.5, 0.1, rightHandGrid, hasOverlayOpen = false, wasDraggingPastSlop = false),
        )
        assertEquals(
            ReaderTapAction.NEXT_PAGE,
            ReaderUxHelpers.evaluateNineGridTapZone(0.5, 0.9, rightHandGrid, hasOverlayOpen = false, wasDraggingPastSlop = false),
        )

        assertEquals(0, ReaderUxHelpers.clampAutoTurnIntervalSec(-5))
        assertEquals(3, ReaderUxHelpers.clampAutoTurnIntervalSec(1))
        assertEquals(60, ReaderUxHelpers.clampAutoTurnIntervalSec(120))
    }

    @Test
    fun readerSettings_clampsAndMergesWave2Fields() {
        val local = ReaderSettings(
            chineseConversionMode = "s2t",
            tapZonePreset = "right_hand",
            nineGridTapActions = ReaderUxHelpers.RIGHT_HAND_NINE_GRID_TAP_ACTIONS,
            autoTurnIntervalSec = 15,
            updatedAt = 100L,
        )
        val remote = ReaderSettings(
            chineseConversionMode = "t2s",
            tapZonePreset = "left_next",
            nineGridTapActions = ReaderUxHelpers.LEFT_NEXT_NINE_GRID_TAP_ACTIONS,
            autoTurnIntervalSec = 10,
            updatedAt = 200L,
        )
        val merged = mergeReaderSettings(local, remote)
        assertEquals("t2s", merged.chineseConversionMode)
        assertEquals("left_next", merged.tapZonePreset)
        assertEquals(10, merged.autoTurnIntervalSec)
    }

    @Test
    fun pdfTextStreamSearch_findsMatchesInUncompressedAndFlateStreams() {
        val rawPdf = (
            "%PDF-1.4\n" +
                "1 0 obj\n<< /Length 64 >>\nstream\n" +
                "BT /F1 12 Tf (Hello OmniReader PDF Search World) Tj ET\n" +
                "endstream\nendobj\n%%EOF"
            ).toByteArray(Charsets.ISO_8859_1)

        val rawMatches = PdfTextStreamSearch.searchBytes(rawPdf, "omnireader", totalPages = 2)
        assertEquals(1, rawMatches.size)
        assertEquals(0, rawMatches[0].pageIndex)
        assertTrue(rawMatches[0].snippet.contains("OmniReader"))

        // FlateDecode stream test
        val streamBody = "BT /F1 12 Tf (Chapter Two Flate Stream Content) Tj ET".toByteArray(Charsets.ISO_8859_1)
        val compressed = deflateBytes(streamBody)
        val out = ByteArrayOutputStream()
        out.write("%PDF-1.4\n1 0 obj\n<< /Filter /FlateDecode /Length ${compressed.size} >>\nstream\n".toByteArray(Charsets.ISO_8859_1))
        out.write(compressed)
        out.write("\nendstream\nendobj\n%%EOF".toByteArray(Charsets.ISO_8859_1))

        val flateMatches = PdfTextStreamSearch.searchBytes(out.toByteArray(), "flate stream", totalPages = 3)
        assertEquals(1, flateMatches.size)
        assertTrue(flateMatches[0].snippet.contains("Flate Stream"))
    }

    private fun deflateBytes(input: ByteArray): ByteArray {
        val deflater = Deflater()
        deflater.setInput(input)
        deflater.finish()
        val buf = ByteArray(1024)
        val out = ByteArrayOutputStream()
        while (!deflater.finished()) {
            val n = deflater.deflate(buf)
            if (n > 0) out.write(buf, 0, n)
        }
        deflater.end()
        return out.toByteArray()
    }
}
