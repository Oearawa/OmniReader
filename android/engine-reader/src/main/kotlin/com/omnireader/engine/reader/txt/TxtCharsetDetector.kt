package com.omnireader.engine.reader.txt

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileInputStream
import java.io.RandomAccessFile
import java.nio.charset.Charset
import kotlin.math.max
import kotlin.math.min

data class DetectedCharset(
    val charset: Charset,
    val bomLength: Int,
    val name: String,
)

/**
 * Automatic TXT encoding detector supporting UTF-8 (with/without BOM),
 * UTF-16LE, UTF-16BE, and GB18030.
 */
object TxtCharsetDetector {
    private const val SAMPLE_SIZE_BYTES = 65536
    private const val MID_SAMPLE_SIZE_BYTES = 32768
    private val GB18030: Charset = Charset.forName("GB18030")
    private val BIG5: Charset = Charset.forName("Big5")

    val SUPPORTED_ENCODINGS: List<String> = listOf(
        "UTF-8",
        "GB18030",
        "Big5",
        "UTF-16LE",
        "UTF-16BE",
    )

    fun resolveCharsetByName(name: String?, bomHint: Int = 0): DetectedCharset? {
        val norm = name?.trim()?.uppercase() ?: return null
        if (norm.isEmpty() || norm == "AUTO") return null
        return when (norm) {
            "UTF-8", "UTF8" -> DetectedCharset(Charsets.UTF_8, bomLength = bomHint, name = "UTF-8")
            "GB18030", "GBK", "GB2312" -> DetectedCharset(GB18030, bomLength = 0, name = "GB18030")
            "BIG5", "BIG-5" -> DetectedCharset(BIG5, bomLength = 0, name = "Big5")
            "UTF-16LE", "UTF16LE" -> DetectedCharset(Charsets.UTF_16LE, bomLength = bomHint, name = "UTF-16LE")
            "UTF-16BE", "UTF16BE" -> DetectedCharset(Charsets.UTF_16BE, bomLength = bomHint, name = "UTF-16BE")
            else -> null
        }
    }

    suspend fun detect(file: File): DetectedCharset = withContext(Dispatchers.IO) {
        val fileLen = file.length()
        val headSize = min(SAMPLE_SIZE_BYTES.toLong(), fileLen).toInt()
        val sample = ByteArray(headSize)
        if (sample.isNotEmpty()) {
            FileInputStream(file).use { input ->
                var offset = 0
                while (offset < sample.size) {
                    val read = input.read(sample, offset, sample.size - offset)
                    if (read <= 0) break
                    offset += read
                }
            }
        }
        var midSample: ByteArray? = null
        if (fileLen > SAMPLE_SIZE_BYTES.toLong() && hasNoBom(sample) && isPureAscii(sample)) {
            val midStart = max(SAMPLE_SIZE_BYTES.toLong(), (fileLen / 2L) - (MID_SAMPLE_SIZE_BYTES / 2L))
            val midLen = min(MID_SAMPLE_SIZE_BYTES.toLong(), fileLen - midStart).toInt()
            if (midLen > 0) {
                val buf = ByteArray(midLen)
                runCatching {
                    RandomAccessFile(file, "r").use { raf ->
                        raf.seek(midStart)
                        var off = 0
                        while (off < midLen) {
                            val r = raf.read(buf, off, midLen - off)
                            if (r <= 0) break
                            off += r
                        }
                        midSample = if (off == midLen) buf else buf.copyOf(off)
                    }
                }
            }
        }
        detectWithMidSample(sample, midSample)
    }

    fun detectWithMidSample(headSample: ByteArray, midSample: ByteArray?): DetectedCharset {
        val headDetected = detect(headSample)
        if (headDetected.bomLength > 0) {
            return headDetected
        }
        if (midSample != null && midSample.isNotEmpty() && isPureAscii(headSample)) {
            return if (isValidUtf8(midSample, allowLeadingContinuation = true)) {
                DetectedCharset(Charsets.UTF_8, bomLength = 0, name = "UTF-8")
            } else {
                DetectedCharset(GB18030, bomLength = 0, name = "GB18030")
            }
        }
        return headDetected
    }

    internal fun hasNoBom(sample: ByteArray): Boolean {
        if (sample.size >= 3 &&
            (sample[0].toInt() and 0xff) == 0xEF &&
            (sample[1].toInt() and 0xff) == 0xBB &&
            (sample[2].toInt() and 0xff) == 0xBF
        ) return false
        if (sample.size >= 2 &&
            (sample[0].toInt() and 0xff) == 0xFF &&
            (sample[1].toInt() and 0xff) == 0xFE
        ) return false
        if (sample.size >= 2 &&
            (sample[0].toInt() and 0xff) == 0xFE &&
            (sample[1].toInt() and 0xff) == 0xFF
        ) return false
        return true
    }

    internal fun isPureAscii(bytes: ByteArray): Boolean {
        for (b in bytes) {
            if ((b.toInt() and 0x80) != 0) return false
        }
        return true
    }

    fun detect(sample: ByteArray): DetectedCharset {
        if (sample.size >= 3 &&
            (sample[0].toInt() and 0xff) == 0xEF &&
            (sample[1].toInt() and 0xff) == 0xBB &&
            (sample[2].toInt() and 0xff) == 0xBF
        ) {
            return DetectedCharset(Charsets.UTF_8, bomLength = 3, name = "UTF-8")
        }
        if (sample.size >= 2 &&
            (sample[0].toInt() and 0xff) == 0xFF &&
            (sample[1].toInt() and 0xff) == 0xFE
        ) {
            return DetectedCharset(Charsets.UTF_16LE, bomLength = 2, name = "UTF-16LE")
        }
        if (sample.size >= 2 &&
            (sample[0].toInt() and 0xff) == 0xFE &&
            (sample[1].toInt() and 0xff) == 0xFF
        ) {
            return DetectedCharset(Charsets.UTF_16BE, bomLength = 2, name = "UTF-16BE")
        }

        if (sample.isEmpty()) {
            return DetectedCharset(Charsets.UTF_8, bomLength = 0, name = "UTF-8")
        }

        if (isValidUtf8(sample)) {
            return DetectedCharset(Charsets.UTF_8, bomLength = 0, name = "UTF-8")
        }

        return DetectedCharset(GB18030, bomLength = 0, name = "GB18030")
    }

    /**
     * Strict UTF-8 validation that tolerates an incomplete trailing multi-byte sequence
     * at the end of a fixed-size sample buffer, and optionally skips up to 3 leading
     * continuation bytes when validating an arbitrary mid-file sample.
     */
    internal fun isValidUtf8(bytes: ByteArray, allowLeadingContinuation: Boolean = false): Boolean {
        var i = 0
        val len = bytes.size
        if (allowLeadingContinuation) {
            var skipped = 0
            while (i < len && skipped < 3 && (bytes[i].toInt() and 0xC0) == 0x80) {
                i++
                skipped++
            }
        }
        while (i < len) {
            val b0 = bytes[i].toInt() and 0xff
            if (b0 <= 0x7F) {
                i++
                continue
            }
            val expectedContinuation = when {
                b0 in 0xC2..0xDF -> 1
                b0 in 0xE0..0xEF -> 2
                b0 in 0xF0..0xF4 -> 3
                else -> return false
            }
            if (i + expectedContinuation >= len) {
                // Truncated at end of sample buffer: verify available continuation bytes.
                for (k in 1 until (len - i)) {
                    val bk = bytes[i + k].toInt() and 0xff
                    if ((bk and 0xC0) != 0x80) return false
                }
                return true
            }
            for (k in 1..expectedContinuation) {
                val bk = bytes[i + k].toInt() and 0xff
                if ((bk and 0xC0) != 0x80) return false
            }
            val b1 = bytes[i + 1].toInt() and 0xff
            if (b0 == 0xE0 && b1 < 0xA0) return false
            if (b0 == 0xED && b1 >= 0xA0) return false
            if (b0 == 0xF0 && b1 < 0x90) return false
            if (b0 == 0xF4 && b1 >= 0x90) return false
            i += 1 + expectedContinuation
        }
        return true
    }
}
