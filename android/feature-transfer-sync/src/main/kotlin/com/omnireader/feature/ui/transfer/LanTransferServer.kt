package com.omnireader.feature.ui.transfer

import com.omnireader.core.model.Book
import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.LanTransferRecord
import com.omnireader.core.model.LanTransferStatus
import com.omnireader.feature.ui.reader.LocalTxtImporter
import com.omnireader.feature.ui.reader.SingleImportResult
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.CopyOnWriteArrayList

data class LanServerState(
    val running: Boolean = false,
    val host: String = "127.0.0.1",
    val port: Int = 0,
    val errorMessage: String? = null,
) {
    val serverUrl: String
        get() = if (running && port > 0) "http://$host:$port" else ""
}

/**
 * Lightweight zero-dependency local HTTP/1.1 TCP server for Wi-Fi browser book transfer.
 * All socket I/O, multipart parsing, and managed book ingestion run strictly on [Dispatchers.IO].
 */
class LanTransferServer(
    private val booksDir: File,
    private val existingBooksProvider: suspend () -> List<Book>,
    private val onBookImported: suspend (Book, Boolean) -> Unit,
    private val coverExtractor: suspend (String, File) -> String? = { _, _ -> null },
    private val pdfPageCounter: (File) -> Int = { 1 },
    private val onRecordAdded: (LanTransferRecord) -> Unit = {},
) {
    private var serverSocket: ServerSocket? = null
    private var serverScope: CoroutineScope? = null
    private var acceptJob: Job? = null
    private val records = CopyOnWriteArrayList<LanTransferRecord>()

    @Volatile
    var state: LanServerState = LanServerState()
        private set

    fun getRecords(): List<LanTransferRecord> = records.toList()

    fun start(
        preferredPorts: IntRange = 8088..8098,
        explicitPort: Int? = null,
        bindAddress: InetAddress? = null,
    ): LanServerState {
        if (state.running && serverSocket != null && serverSocket?.isClosed == false) {
            return state
        }
        val socket = bindSocket(preferredPorts, explicitPort, bindAddress)
            ?: run {
                val err = LanServerState(running = false, errorMessage = "无法绑定局域网端口（8088–8098 均被占用）")
                state = err
                return err
            }
        val host = if (bindAddress != null && bindAddress.isLoopbackAddress) {
            "127.0.0.1"
        } else {
            detectLanIpv4Address()
        }
        val nextState = LanServerState(
            running = true,
            host = host,
            port = socket.localPort,
            errorMessage = null,
        )
        serverSocket = socket
        state = nextState

        val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        serverScope = scope
        acceptJob = scope.launch {
            while (isActive && !socket.isClosed) {
                val client = try {
                    socket.accept()
                } catch (_: Throwable) {
                    break
                }
                launch {
                    handleClient(client)
                }
            }
        }
        return nextState
    }

    fun stop(): LanServerState {
        runCatching { serverSocket?.close() }
        serverSocket = null
        acceptJob?.cancel()
        acceptJob = null
        serverScope?.cancel()
        serverScope = null
        val stopped = state.copy(running = false, errorMessage = null)
        state = stopped
        return stopped
    }

    private fun bindSocket(
        preferredPorts: IntRange,
        explicitPort: Int?,
        bindAddress: InetAddress?,
    ): ServerSocket? {
        fun tryBind(port: Int): ServerSocket? = runCatching {
            ServerSocket().apply {
                reuseAddress = true
                bind(InetSocketAddress(bindAddress, port), 16)
            }
        }.getOrNull()

        if (explicitPort != null) {
            return tryBind(explicitPort)
        }
        for (port in preferredPorts) {
            val s = tryBind(port)
            if (s != null) return s
        }
        return tryBind(0)
    }

    private suspend fun handleClient(client: Socket) = withContext(Dispatchers.IO) {
        client.use { sock ->
            runCatching {
                sock.soTimeout = 30_000
                val input = sock.getInputStream()
                val output = sock.getOutputStream()

                val readHead = readHttpHead(input) ?: return@runCatching
                val head = LanTransferHttpCodec.parseRequestHead(readHead.headText)
                    ?: run {
                        output.write(
                            LanTransferHttpCodec.buildHttpResponse(
                                400,
                                "application/json; charset=utf-8",
                                "{\"ok\":false,\"message\":\"Invalid HTTP request\"}".toByteArray(Charsets.UTF_8),
                            ),
                        )
                        output.flush()
                        return@runCatching
                    }

                if (head.headers["expect"]?.lowercase()?.contains("100-continue") == true) {
                    output.write("HTTP/1.1 100 Continue\r\n\r\n".toByteArray(Charsets.US_ASCII))
                    output.flush()
                }

                if (head.contentLength > LanTransferHttpCodec.MAX_UPLOAD_BYTES) {
                    output.write(
                        LanTransferHttpCodec.buildHttpResponse(
                            413,
                            "application/json; charset=utf-8",
                            "{\"ok\":false,\"message\":\"文件超过 200MB 体积上限\"}".toByteArray(Charsets.UTF_8),
                        ),
                    )
                    output.flush()
                    return@runCatching
                }

                val responseBytes = when {
                    head.method == "OPTIONS" -> {
                        LanTransferHttpCodec.buildHttpResponse(204, "text/plain; charset=utf-8", ByteArray(0))
                    }
                    head.method == "GET" && (head.path == "/" || head.path == "/index.html") -> {
                        val html = LanTransferHttpCodec.renderUploadPageHtml(state.serverUrl)
                        LanTransferHttpCodec.buildHttpResponse(200, "text/html; charset=utf-8", html.toByteArray(Charsets.UTF_8))
                    }
                    head.method == "GET" && head.path == "/api/status" -> {
                        val json = LanTransferHttpCodec.buildStatusJson(state.running, state.serverUrl, records.toList())
                        LanTransferHttpCodec.buildHttpResponse(200, "application/json; charset=utf-8", json.toByteArray(Charsets.UTF_8))
                    }
                    head.method == "POST" && (head.path == "/api/upload" || head.path == "/upload") -> {
                        val bodyBytes = readExactBody(input, readHead.trailingBytes, head.contentLength.toInt())
                        val outcome = if (bodyBytes == null) {
                            LanTransferUploadOutcome(400, null, "上传连接中断，文件内容不完整")
                        } else {
                            processUpload(head, bodyBytes)
                        }
                        val json = LanTransferHttpCodec.buildUploadResultJson(outcome)
                        LanTransferHttpCodec.buildHttpResponse(
                            outcome.statusCode,
                            "application/json; charset=utf-8",
                            json.toByteArray(Charsets.UTF_8),
                        )
                    }
                    else -> {
                        LanTransferHttpCodec.buildHttpResponse(
                            404,
                            "application/json; charset=utf-8",
                            "{\"ok\":false,\"message\":\"Not Found\"}".toByteArray(Charsets.UTF_8),
                        )
                    }
                }
                output.write(responseBytes)
                output.flush()
            }
        }
    }

    private suspend fun processUpload(
        head: ParsedHttpRequestHead,
        bodyBytes: ByteArray,
    ): LanTransferUploadOutcome {
        return when (val parsed = LanTransferHttpCodec.parseUploadPayload(head, bodyBytes)) {
            is MultipartParseOutcome.Rejected -> LanTransferUploadOutcome(
                statusCode = parsed.statusCode,
                record = null,
                message = parsed.message,
            )
            is MultipartParseOutcome.Success -> ingestUploadedFile(parsed.file)
        }
    }

    private suspend fun ingestUploadedFile(file: ParsedUploadedFile): LanTransferUploadOutcome {
        booksDir.mkdirs()
        val ext = file.format.name.lowercase()
        val tempFile = File(booksDir, ".lan_upload_${System.nanoTime()}.$ext")
        try {
            tempFile.writeBytes(file.bytes)
            val result = LocalTxtImporter.importFromFile(
                sourceFile = tempFile,
                displayName = file.safeFileName,
                booksDir = booksDir,
                pdfPageCounter = pdfPageCounter,
            )
            val nowMs = System.currentTimeMillis()
            return when (result) {
                is SingleImportResult.Success -> {
                    val imported = result.book
                    val existing = existingBooksProvider().firstOrNull {
                        it.bookId == imported.bookId ||
                            (!it.partialHash.isNullOrBlank() && it.partialHash == imported.partialHash)
                    }
                    if (existing != null) {
                        val rec = LanTransferRecord(
                            fileName = file.safeFileName,
                            format = file.format.name,
                            sizeBytes = file.bytes.size.toLong(),
                            receivedAt = nowMs,
                            bookId = existing.bookId,
                            status = LanTransferStatus.DUPLICATE,
                        )
                        records.add(0, rec)
                        onRecordAdded(rec)
                        LanTransferUploadOutcome(200, rec, "书架已存在相同书籍：${existing.title}")
                    } else {
                        val targetFile = imported.localPath?.let { File(it) }
                        val coverUri = if (imported.format == BookFormat.EPUB && targetFile != null && targetFile.isFile) {
                            runCatching { coverExtractor(imported.bookId, targetFile) }.getOrNull()
                        } else {
                            null
                        }
                        val finalBook = imported.copy(coverUri = coverUri ?: imported.coverUri)
                        onBookImported(finalBook, true)
                        val rec = LanTransferRecord(
                            fileName = file.safeFileName,
                            format = file.format.name,
                            sizeBytes = file.bytes.size.toLong(),
                            receivedAt = nowMs,
                            bookId = finalBook.bookId,
                            status = LanTransferStatus.IMPORTED,
                        )
                        records.add(0, rec)
                        onRecordAdded(rec)
                        LanTransferUploadOutcome(201, rec, "已接收并入架：${finalBook.title}")
                    }
                }
                is SingleImportResult.Unsupported -> LanTransferUploadOutcome(400, null, result.reason)
                is SingleImportResult.Failed -> LanTransferUploadOutcome(500, null, result.reason)
            }
        } finally {
            tempFile.delete()
        }
    }

    private data class ReadHeadResult(
        val headText: String,
        val trailingBytes: ByteArray,
    )

    private fun readHttpHead(input: InputStream): ReadHeadResult? {
        val buf = ByteArrayOutputStream(4096)
        val tmp = ByteArray(2048)
        val marker = "\r\n\r\n".toByteArray(Charsets.US_ASCII)
        while (buf.size() < 64 * 1024) {
            val n = input.read(tmp)
            if (n <= 0) break
            buf.write(tmp, 0, n)
            val all = buf.toByteArray()
            val idx = LanTransferHttpCodec.indexOfBytes(all, marker, 0)
            if (idx >= 0) {
                val headText = String(all, 0, idx, Charsets.UTF_8)
                val trailing = all.copyOfRange(idx + marker.size, all.size)
                return ReadHeadResult(headText, trailing)
            }
        }
        return null
    }

    private fun readExactBody(input: InputStream, initial: ByteArray, expectedLength: Int): ByteArray? {
        if (expectedLength <= 0) return ByteArray(0)
        if (initial.size >= expectedLength) {
            return initial.copyOfRange(0, expectedLength)
        }
        val out = ByteArrayOutputStream(expectedLength)
        out.write(initial)
        val buf = ByteArray(16 * 1024)
        while (out.size() < expectedLength) {
            val remaining = expectedLength - out.size()
            val n = input.read(buf, 0, minOf(buf.size, remaining))
            if (n <= 0) return null
            out.write(buf, 0, n)
        }
        return out.toByteArray()
    }

    companion object {
        fun detectLanIpv4Address(): String {
            var best192: String? = null
            var best10: String? = null
            var best172: String? = null
            var otherNonLoopback: String? = null
            runCatching {
                val ifaces = NetworkInterface.getNetworkInterfaces() ?: return@runCatching
                while (ifaces.hasMoreElements()) {
                    val ni = ifaces.nextElement()
                    if (!ni.isUp || ni.isLoopback || ni.isVirtual) continue
                    val addrs = ni.inetAddresses
                    while (addrs.hasMoreElements()) {
                        val addr = addrs.nextElement()
                        if (addr !is Inet4Address || addr.isLoopbackAddress || addr.isLinkLocalAddress) continue
                        val host = addr.hostAddress.orEmpty()
                        when {
                            host.startsWith("192.168.") -> if (best192 == null) best192 = host
                            host.startsWith("10.") -> if (best10 == null) best10 = host
                            isPrivate172(host) -> if (best172 == null) best172 = host
                            else -> if (otherNonLoopback == null) otherNonLoopback = host
                        }
                    }
                }
            }
            return best192 ?: best10 ?: best172 ?: otherNonLoopback ?: "127.0.0.1"
        }

        private fun isPrivate172(host: String): Boolean {
            if (!host.startsWith("172.")) return false
            val second = host.split('.').getOrNull(1)?.toIntOrNull() ?: return false
            return second in 16..31
        }
    }
}
