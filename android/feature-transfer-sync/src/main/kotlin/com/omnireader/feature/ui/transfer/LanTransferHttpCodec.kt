package com.omnireader.feature.ui.transfer

import com.omnireader.core.model.BookFormat
import com.omnireader.core.model.LanTransferRecord
import com.omnireader.core.model.LanTransferStatus
import com.omnireader.core.model.OpdsAndLanAlgorithms
import java.io.ByteArrayOutputStream
import java.net.URLDecoder

data class ParsedHttpRequestHead(
    val method: String,
    val rawTarget: String,
    val path: String,
    val queryParams: Map<String, String>,
    val headers: Map<String, String>,
    val contentLength: Long,
)

data class ParsedUploadedFile(
    val rawFileName: String,
    val safeFileName: String,
    val format: BookFormat,
    val bytes: ByteArray,
)

sealed class MultipartParseOutcome {
    data class Success(val file: ParsedUploadedFile) : MultipartParseOutcome()
    data class Rejected(val statusCode: Int, val message: String) : MultipartParseOutcome()
}

data class LanTransferUploadOutcome(
    val statusCode: Int,
    val record: LanTransferRecord?,
    val message: String,
)

/**
 * Pure JVM HTTP/1.1 + Multipart/form-data codec and WeRead-style responsive upload web page
 * for zero-dependency LAN Wi-Fi book transfer.
 */
object LanTransferHttpCodec {
    const val MAX_UPLOAD_BYTES: Long = 200L * 1024L * 1024L // 200 MiB

    fun parseRequestHead(rawHeadText: String): ParsedHttpRequestHead? {
        val lines = rawHeadText.split("\r\n")
        if (lines.isEmpty()) return null
        val reqParts = lines[0].trim().split(' ')
        if (reqParts.size < 2) return null
        val method = reqParts[0].uppercase()
        val rawTarget = reqParts[1]
        val qIdx = rawTarget.indexOf('?')
        val path = if (qIdx >= 0) rawTarget.substring(0, qIdx) else rawTarget
        val queryParams = linkedMapOf<String, String>()
        if (qIdx >= 0 && qIdx + 1 < rawTarget.length) {
            val query = rawTarget.substring(qIdx + 1)
            for (pair in query.split('&')) {
                if (pair.isEmpty()) continue
                val eq = pair.indexOf('=')
                if (eq > 0) {
                    val k = urlDecodeUtf8(pair.substring(0, eq))
                    val v = urlDecodeUtf8(pair.substring(eq + 1))
                    queryParams[k] = v
                }
            }
        }
        val headers = linkedMapOf<String, String>()
        for (i in 1 until lines.size) {
            val line = lines[i]
            if (line.isBlank()) continue
            val colon = line.indexOf(':')
            if (colon > 0) {
                val k = line.substring(0, colon).trim().lowercase()
                val v = line.substring(colon + 1).trim()
                headers[k] = v
            }
        }
        val contentLength = headers["content-length"]?.toLongOrNull()?.coerceAtLeast(0L) ?: 0L
        return ParsedHttpRequestHead(
            method = method,
            rawTarget = rawTarget,
            path = path,
            queryParams = queryParams,
            headers = headers,
            contentLength = contentLength,
        )
    }

    fun extractMultipartBoundary(contentType: String?): String? {
        val ct = contentType.orEmpty()
        if (!ct.lowercase().contains("multipart/form-data")) return null
        val match = Regex("boundary\\s*=\\s*(?:\"([^\"]+)\"|([^;\\s]+))", RegexOption.IGNORE_CASE).find(ct)
            ?: return null
        val boundary = match.groupValues[1].ifEmpty { match.groupValues[2] }.trim()
        return boundary.ifEmpty { null }
    }

    fun parseUploadPayload(head: ParsedHttpRequestHead, bodyBytes: ByteArray): MultipartParseOutcome {
        if (bodyBytes.size.toLong() > MAX_UPLOAD_BYTES) {
            return MultipartParseOutcome.Rejected(413, "文件超过 200MB 体积上限")
        }
        val contentType = head.headers["content-type"].orEmpty()
        val boundary = extractMultipartBoundary(contentType)
        if (boundary != null) {
            return parseMultipartFileUpload(bodyBytes, boundary)
        }
        val rawName = head.headers["x-file-name"]?.let { urlDecodeUtf8(it) }
            ?: head.queryParams["filename"]
            ?: head.queryParams["name"]
            ?: ""
        if (rawName.isBlank()) {
            return MultipartParseOutcome.Rejected(400, "缺少文件名（请使用 multipart/form-data 或 X-File-Name 头）")
        }
        if (bodyBytes.isEmpty()) {
            return MultipartParseOutcome.Rejected(400, "上传内容为空")
        }
        return validateAndWrapFile(rawName, bodyBytes)
    }

    /**
     * Byte-accurate multipart/form-data parser preserving binary payloads without UTF-8 re-encoding corruption.
     */
    fun parseMultipartFileUpload(bodyBytes: ByteArray, boundary: String): MultipartParseOutcome {
        val delim = "--$boundary".toByteArray(Charsets.US_ASCII)
        val headerEndMarker = "\r\n\r\n".toByteArray(Charsets.US_ASCII)
        val crlfDelim = "\r\n--$boundary".toByteArray(Charsets.US_ASCII)

        var cursor = indexOfBytes(bodyBytes, delim, 0)
        if (cursor < 0) {
            return MultipartParseOutcome.Rejected(400, "无效的 Multipart 分隔边界")
        }
        while (cursor >= 0) {
            var partStart = cursor + delim.size
            // Closing boundary "--boundary--"
            if (partStart + 1 < bodyBytes.size &&
                bodyBytes[partStart] == '-'.code.toByte() &&
                bodyBytes[partStart + 1] == '-'.code.toByte()
            ) {
                break
            }
            if (partStart + 1 < bodyBytes.size &&
                bodyBytes[partStart] == '\r'.code.toByte() &&
                bodyBytes[partStart + 1] == '\n'.code.toByte()
            ) {
                partStart += 2
            }
            val headerEnd = indexOfBytes(bodyBytes, headerEndMarker, partStart)
            if (headerEnd < 0) break
            val partHeaderText = String(bodyBytes, partStart, headerEnd - partStart, Charsets.UTF_8)
            val dataStart = headerEnd + headerEndMarker.size
            val nextBoundaryPos = indexOfBytes(bodyBytes, crlfDelim, dataStart)
            if (nextBoundaryPos < 0) {
                return MultipartParseOutcome.Rejected(400, "上传内容不完整，缺少结束边界")
            }
            val dataEnd = nextBoundaryPos

            val extractedFileName = extractFilenameFromPartHeaders(partHeaderText)
            if (extractedFileName != null) {
                val payload = bodyBytes.copyOfRange(dataStart, dataEnd)
                if (payload.isEmpty()) {
                    return MultipartParseOutcome.Rejected(400, "上传文件为空")
                }
                return validateAndWrapFile(extractedFileName, payload)
            }
            cursor = if (nextBoundaryPos >= 0) nextBoundaryPos + 2 else -1
        }
        return MultipartParseOutcome.Rejected(400, "未在表单中找到上传文件字段")
    }

    private fun validateAndWrapFile(rawName: String, bytes: ByteArray): MultipartParseOutcome {
        val sanitized = OpdsAndLanAlgorithms.sanitizeTransferFilename(rawName)
        val fmt = sanitized.format
        if (!sanitized.valid || fmt == null) {
            val msg = when (sanitized.reason) {
                "path_traversal" -> "非法路径穿越文件名已拦截"
                "unsupported_extension" -> "仅支持 .epub / .mobi / .azw3 / .fb2 / .txt / .pdf 格式"
                else -> "文件名不合法"
            }
            return MultipartParseOutcome.Rejected(400, msg)
        }
        return MultipartParseOutcome.Success(
            ParsedUploadedFile(
                rawFileName = rawName,
                safeFileName = sanitized.safeName,
                format = fmt,
                bytes = bytes,
            ),
        )
    }

    internal fun extractFilenameFromPartHeaders(partHeaderText: String): String? {
        for (line in partHeaderText.split("\r\n")) {
            if (!line.lowercase().startsWith("content-disposition:")) continue
            // RFC 5987 filename*=UTF-8'lang'...
            val starMatch = Regex("filename\\*\\s*=\\s*utf-8'[^']*'([^;\\r\\n]+)", RegexOption.IGNORE_CASE).find(line)
            if (starMatch != null) {
                return urlDecodeUtf8(starMatch.groupValues[1].trim().trim('"')).ifEmpty { null }
            }
            val quotedMatch = Regex("filename\\s*=\\s*\"([^\"]*)\"", RegexOption.IGNORE_CASE).find(line)
            if (quotedMatch != null) {
                return quotedMatch.groupValues[1].ifEmpty { null }
            }
            val bareMatch = Regex("filename\\s*=\\s*([^;\\r\\n]+)", RegexOption.IGNORE_CASE).find(line)
            if (bareMatch != null) {
                return bareMatch.groupValues[1].trim()
            }
        }
        return null
    }

    fun buildStatusJson(running: Boolean, serverUrl: String, records: List<LanTransferRecord>): String {
        val sb = StringBuilder()
        sb.append("{\"running\":").append(running)
        sb.append(",\"serverUrl\":\"").append(escapeJson(serverUrl)).append("\"")
        sb.append(",\"maxUploadBytes\":").append(MAX_UPLOAD_BYTES)
        sb.append(",\"records\":[")
        records.forEachIndexed { idx, rec ->
            if (idx > 0) sb.append(',')
            sb.append('{')
            sb.append("\"fileName\":\"").append(escapeJson(rec.fileName)).append("\",")
            sb.append("\"format\":\"").append(escapeJson(rec.format)).append("\",")
            sb.append("\"sizeBytes\":").append(rec.sizeBytes).append(',')
            sb.append("\"receivedAt\":").append(rec.receivedAt).append(',')
            sb.append("\"bookId\":\"").append(escapeJson(rec.bookId)).append("\",")
            sb.append("\"status\":\"").append(rec.status.name).append("\"")
            sb.append('}')
        }
        sb.append("]}")
        return sb.toString()
    }

    fun buildUploadResultJson(outcome: LanTransferUploadOutcome): String {
        val ok = outcome.statusCode in 200..299
        val sb = StringBuilder()
        sb.append("{\"ok\":").append(ok)
        sb.append(",\"message\":\"").append(escapeJson(outcome.message)).append("\"")
        val rec = outcome.record
        if (rec != null) {
            sb.append(",\"record\":{")
            sb.append("\"fileName\":\"").append(escapeJson(rec.fileName)).append("\",")
            sb.append("\"format\":\"").append(escapeJson(rec.format)).append("\",")
            sb.append("\"sizeBytes\":").append(rec.sizeBytes).append(',')
            sb.append("\"receivedAt\":").append(rec.receivedAt).append(',')
            sb.append("\"bookId\":\"").append(escapeJson(rec.bookId)).append("\",")
            sb.append("\"status\":\"").append(rec.status.name).append("\"")
            sb.append('}')
        }
        sb.append('}')
        return sb.toString()
    }

    fun buildHttpResponse(
        statusCode: Int,
        contentType: String,
        bodyBytes: ByteArray,
    ): ByteArray {
        val reason = when (statusCode) {
            200 -> "OK"
            201 -> "Created"
            204 -> "No Content"
            400 -> "Bad Request"
            404 -> "Not Found"
            405 -> "Method Not Allowed"
            413 -> "Payload Too Large"
            500 -> "Internal Server Error"
            else -> "OK"
        }
        val header = buildString {
            append("HTTP/1.1 ").append(statusCode).append(' ').append(reason).append("\r\n")
            append("Content-Type: ").append(contentType).append("\r\n")
            append("Content-Length: ").append(bodyBytes.size).append("\r\n")
            append("Access-Control-Allow-Origin: *\r\n")
            append("Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n")
            append("Access-Control-Allow-Headers: Content-Type, X-File-Name\r\n")
            append("Connection: close\r\n\r\n")
        }.toByteArray(Charsets.US_ASCII)
        val out = ByteArrayOutputStream(header.size + bodyBytes.size)
        out.write(header)
        out.write(bodyBytes)
        return out.toByteArray()
    }

    fun renderUploadPageHtml(serverUrl: String): String = """<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>OmniReader · Wi-Fi 传书</title>
<style>
  :root { --bg:#F5F6F8; --card:#FFFFFF; --text:#1F2124; --sub:#757B84; --accent:#1B88EE; --line:#E7E9EE; }
  * { box-sizing:border-box; }
  body { margin:0; font-family:-apple-system,BlinkMacSystemFont,"PingFang SC","Microsoft YaHei",sans-serif; background:var(--bg); color:var(--text); }
  .wrap { max-width:680px; margin:0 auto; padding:28px 18px 48px; }
  .hdr { display:flex; align-items:center; justify-content:space-between; margin-bottom:20px; }
  .brand { font-size:22px; font-weight:700; letter-spacing:-0.3px; }
  .pill { font-size:12px; color:#0E8A44; background:#E7F7EE; padding:5px 12px; border-radius:999px; font-weight:600; }
  .card { background:var(--card); border:1px solid var(--line); border-radius:16px; padding:22px; margin-bottom:16px; }
  .drop { border:1.5px dashed #C7D0DC; border-radius:14px; padding:34px 18px; text-align:center; cursor:pointer; transition:.15s; background:#FAFBFC; }
  .drop.drag { border-color:var(--accent); background:#EDF5FF; }
  .drop h3 { margin:0 0 6px; font-size:16px; }
  .drop p { margin:0 0 16px; font-size:13px; color:var(--sub); }
  .btn { display:inline-block; background:var(--accent); color:#fff; border:none; border-radius:999px; padding:10px 22px; font-size:14px; font-weight:600; cursor:pointer; }
  .prog-wrap { margin-top:14px; display:none; }
  .prog-bar { height:8px; background:#EAEEF4; border-radius:999px; overflow:hidden; }
  .prog-fill { height:100%; width:0%; background:var(--accent); transition:width .12s; }
  .msg { margin-top:10px; font-size:13px; color:var(--sub); min-height:20px; }
  .list-title { font-size:15px; font-weight:600; margin:0 0 12px; }
  .item { display:flex; align-items:center; justify-content:space-between; padding:11px 0; border-top:1px solid var(--line); gap:10px; }
  .item:first-of-type { border-top:none; }
  .name { font-size:14px; font-weight:500; word-break:break-all; }
  .meta { font-size:12px; color:var(--sub); margin-top:2px; }
  .badge { font-size:11px; padding:3px 9px; border-radius:999px; background:#EDF5FF; color:var(--accent); white-space:nowrap; }
</style>
</head>
<body>
<div class="wrap">
  <div class="hdr">
    <div class="brand">OmniReader Wi-Fi 传书</div>
    <div class="pill">局域网连接中</div>
  </div>
  <div class="card">
    <div id="drop" class="drop">
      <h3>拖拽电子书到此处，或点击选择文件</h3>
      <p>Drag &amp; drop .epub / .mobi / .azw3 / .fb2 / .txt / .pdf files (max 200 MB) · ${escapeHtml(serverUrl)}</p>
      <button type="button" class="btn" id="pickBtn">选择电子书上传</button>
      <input id="fileInput" type="file" multiple accept=".epub,.mobi,.prc,.azw,.azw3,.fb2,.fb2.zip,.txt,.pdf" style="display:none" />
    </div>
    <div class="prog-wrap" id="progWrap">
      <div class="prog-bar"><div class="prog-fill" id="progFill"></div></div>
    </div>
    <div class="msg" id="msg">支持批量上传 EPUB、MOBI、AZW3、FB2、TXT、PDF，上传后自动入架并去重。</div>
  </div>
  <div class="card">
    <div class="list-title">本次已接收书籍</div>
    <div id="list"><div class="meta">暂无上传记录</div></div>
  </div>
</div>
<script>
const drop = document.getElementById('drop');
const input = document.getElementById('fileInput');
const pickBtn = document.getElementById('pickBtn');
const msg = document.getElementById('msg');
const progWrap = document.getElementById('progWrap');
const progFill = document.getElementById('progFill');
const listEl = document.getElementById('list');

pickBtn.onclick = () => input.click();
drop.onclick = (e) => { if (e.target !== pickBtn) input.click(); };
drop.ondragover = (e) => { e.preventDefault(); drop.classList.add('drag'); };
drop.ondragleave = () => drop.classList.remove('drag');
drop.ondrop = (e) => { e.preventDefault(); drop.classList.remove('drag'); uploadFiles(e.dataTransfer.files); };
input.onchange = () => { uploadFiles(input.files); input.value = ''; };

function fmtSize(n) {
  if (n >= 1048576) return (n / 1048576).toFixed(2) + ' MB';
  if (n >= 1024) return (n / 1024).toFixed(1) + ' KB';
  return n + ' B';
}

async function refreshList() {
  try {
    const res = await fetch('/api/status');
    const data = await res.json();
    const rows = data.records || [];
    if (!rows.length) { listEl.innerHTML = '<div class="meta">暂无上传记录</div>'; return; }
    listEl.innerHTML = rows.map(r => '<div class="item"><div><div class="name">' +
      r.fileName.replace(/</g,'&lt;') + '</div><div class="meta">' + r.format + ' · ' + fmtSize(r.sizeBytes) +
      '</div></div><span class="badge">' + (r.status === 'DUPLICATE' ? '已在书架' : '已入架') + '</span></div>').join('');
  } catch (_) {}
}

async function uploadFiles(files) {
  const arr = Array.from(files || []);
  if (!arr.length) return;
  progWrap.style.display = 'block';
  for (let i = 0; i < arr.length; i++) {
    const f = arr[i];
    msg.textContent = '正在上传 (' + (i + 1) + '/' + arr.length + ')：' + f.name;
    await new Promise((resolve) => {
      const fd = new FormData();
      fd.append('file', f, f.name);
      const xhr = new XMLHttpRequest();
      xhr.open('POST', '/api/upload');
      xhr.upload.onprogress = (e) => {
        if (e.lengthComputable) progFill.style.width = Math.round((e.loaded / e.total) * 100) + '%';
      };
      xhr.onload = () => {
        try {
          const j = JSON.parse(xhr.responseText || '{}');
          msg.textContent = j.message || (xhr.status < 300 ? '上传成功：' + f.name : '上传失败');
        } catch (_) {
          msg.textContent = xhr.status < 300 ? '上传成功：' + f.name : '上传失败';
        }
        resolve();
      };
      xhr.onerror = () => { msg.textContent = '网络中断：' + f.name; resolve(); };
      xhr.send(fd);
    });
    await refreshList();
  }
  progFill.style.width = '100%';
}
refreshList();
</script>
</body>
</html>"""

    fun indexOfBytes(haystack: ByteArray, needle: ByteArray, fromIndex: Int): Int {
        if (needle.isEmpty() || fromIndex < 0 || haystack.size < needle.size) return -1
        val limit = haystack.size - needle.size
        outer@ for (i in fromIndex..limit) {
            for (j in needle.indices) {
                if (haystack[i + j] != needle[j]) continue@outer
            }
            return i
        }
        return -1
    }

    private fun urlDecodeUtf8(raw: String): String =
        runCatching { URLDecoder.decode(raw, Charsets.UTF_8.name()) }.getOrDefault(raw)

    private fun escapeJson(s: String): String = buildString(s.length + 8) {
        for (ch in s) {
            when (ch) {
                '\\' -> append("\\\\")
                '"' -> append("\\\"")
                '\n' -> append("\\n")
                '\r' -> append("\\r")
                '\t' -> append("\\t")
                else -> append(ch)
            }
        }
    }

    private fun escapeHtml(s: String): String =
        s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;")
}
