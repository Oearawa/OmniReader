package com.omnireader.core.model

import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import kotlin.math.max
import kotlin.math.min

/**
 * OmniReader deterministic partial SHA-256 hash (`omni_reader_partial_sha256_v1`).
 *
 * Matches `shared/scripts/algorithms.mjs` and `shared/test-vectors/partial_hash.vectors.json`:
 *   head = slice[0, min(65536, N))
 *   midOffset = floor(max(0, N - 65536) / 2)
 *   mid = slice[midOffset, midOffset + min(65536, N - midOffset))
 *   tailOffset = max(0, N - 65536)
 *   tail = slice[tailOffset, tailOffset + min(65536, N - tailOffset))
 *   sizeBytes = uint64_be(N)
 *   SHA-256(head || mid || tail || sizeBytes) -> lowercase hex
 */
object PartialHash {
    const val CHUNK_SIZE: Int = 65536

    fun compute(bytes: ByteArray): String {
        val fileSize = bytes.size.toLong()
        val digest = MessageDigest.getInstance("SHA-256")

        val headLen = min(CHUNK_SIZE, bytes.size)
        digest.update(bytes, 0, headLen)

        val midOffset = (max(0L, fileSize - CHUNK_SIZE) / 2L).toInt()
        val midLen = min(CHUNK_SIZE, bytes.size - midOffset)
        digest.update(bytes, midOffset, midLen)

        val tailOffset = max(0L, fileSize - CHUNK_SIZE).toInt()
        val tailLen = min(CHUNK_SIZE, bytes.size - tailOffset)
        digest.update(bytes, tailOffset, tailLen)

        digest.update(uint64Be(fileSize))
        return digest.digest().toLowerHex()
    }

    fun compute(file: File): String {
        RandomAccessFile(file, "r").use { raf ->
            val fileSize = raf.length()
            val digest = MessageDigest.getInstance("SHA-256")

            val headLen = min(CHUNK_SIZE.toLong(), fileSize).toInt()
            if (headLen > 0) {
                digest.update(readSlice(raf, 0L, headLen))
            }

            val midOffset = max(0L, fileSize - CHUNK_SIZE) / 2L
            val midLen = min(CHUNK_SIZE.toLong(), fileSize - midOffset).toInt()
            if (midLen > 0) {
                digest.update(readSlice(raf, midOffset, midLen))
            }

            val tailOffset = max(0L, fileSize - CHUNK_SIZE)
            val tailLen = min(CHUNK_SIZE.toLong(), fileSize - tailOffset).toInt()
            if (tailLen > 0) {
                digest.update(readSlice(raf, tailOffset, tailLen))
            }

            digest.update(uint64Be(fileSize))
            return digest.digest().toLowerHex()
        }
    }

    private fun readSlice(raf: RandomAccessFile, offset: Long, length: Int): ByteArray {
        val buf = ByteArray(length)
        raf.seek(offset)
        raf.readFully(buf)
        return buf
    }

    private fun uint64Be(value: Long): ByteArray =
        ByteBuffer.allocate(8)
            .order(ByteOrder.BIG_ENDIAN)
            .putLong(value)
            .array()

    private fun ByteArray.toLowerHex(): String =
        joinToString(separator = "") { b -> "%02x".format(b.toInt() and 0xff) }
}
