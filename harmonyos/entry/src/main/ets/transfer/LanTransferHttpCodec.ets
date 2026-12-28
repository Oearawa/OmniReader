import {
  BookFormat,
  LanTransferRecord,
  sanitizeTransferFilename,
  utf8Encode,
} from 'core_model';

export const LAN_MAX_UPLOAD_BYTES: number = 200 * 1024 * 1024; // 200 MiB

export interface ParsedHttpRequestHead {
  method: string;
  rawTarget: string;
  path: string;
  queryParams: Record<string, string>;
  headers: Record<string, string>;
  contentLength: number;
}

export interface ParsedUploadedFile {
  rawFileName: string;
  safeFileName: string;
  format: BookFormat;
  bytes: Uint8Array;
}

export interface MultipartParseResult {
  ok: boolean;
  statusCode: number;
  message: string;
  file: ParsedUploadedFile | null;
}

export interface LanUploadOutcome {
  statusCode: number;
  record: LanTransferRecord | null;
  message: string;
}

export function utf8DecodeBytes(bytes: Uint8Array): string {
  let out = '';
  let i = 0;
  while (i < bytes.length) {
    const c = bytes[i++];
    if (c < 0x80) {
      out += String.fromCharCode(c);
    } else if ((c & 0xE0) === 0xC0 && i < bytes.length) {
      const c2 = bytes[i++];
      out += String.fromCharCode(((c & 0x1F) << 6) | (c2 & 0x3F));
    } else if ((c & 0xF0) === 0xE0 && i + 1 < bytes.length) {
      const c2 = bytes[i++];
      const c3 = bytes[i++];
      out += String.fromCharCode(((c & 0x0F) << 12) | ((c2 & 0x3F) << 6) | (c3 & 0x3F));
    } else if ((c & 0xF8) === 0xF0 && i + 2 < bytes.length) {
      const c2 = bytes[i++];
      const c3 = bytes[i++];
      const c4 = bytes[i++];
      const cp = ((c & 0x07) << 18) | ((c2 & 0x3F) << 12) | ((c3 & 0x3F) << 6) | (c4 & 0x3F);
      out += String.fromCodePoint(cp);
    } else {
      out += '\uFFFD';
    }
  }
  return out;
}

function safeDecodeUriComponent(raw: string): string {
  try {
    return decodeURIComponent(raw.replace(/\+/g, '%20'));
  } catch (_err) {
    return raw;
  }
}

export function indexOfSubarray(haystack: Uint8Array, needle: Uint8Array, fromIndex: number): number {
  if (needle.length === 0 || fromIndex < 0 || haystack.length < needle.length) {
    return -1;
  }
  const limit = haystack.length - needle.length;
  for (let i = fromIndex; i <= limit; i++) {
    let matched = true;
    for (let j = 0; j < needle.length; j++) {
      if (haystack[i + j] !== needle[j]) {
        matched = false;
        break;
      }
    }
    if (matched) {
      return i;
    }
  }
  return -1;
}

export function parseHttpRequestHead(rawHeadText: string): ParsedHttpRequestHead | null {
  const lines = rawHeadText.split('\r\n');
  if (lines.length === 0) {
    return null;
  }
  const reqParts = lines[0].trim().split(' ');
  if (reqParts.length < 2) {
    return null;
  }
  const method = reqParts[0].toUpperCase();
  const rawTarget = reqParts[1];
  const qIdx = rawTarget.indexOf('?');
  const path = qIdx >= 0 ? rawTarget.slice(0, qIdx) : rawTarget;
  const queryParams: Record<string, string> = {};
  if (qIdx >= 0 && qIdx + 1 < rawTarget.length) {
    const pairs = rawTarget.slice(qIdx + 1).split('&');
    for (let i = 0; i < pairs.length; i++) {
      const pair = pairs[i];
      const eq = pair.indexOf('=');
      if (eq > 0) {
        const k = safeDecodeUriComponent(pair.slice(0, eq));
        const v = safeDecodeUriComponent(pair.slice(eq + 1));
        queryParams[k] = v;
      }
    }
  }
  const headers: Record<string, string> = {};
  for (let i = 1; i < lines.length; i++) {
    const line = lines[i];
    if (line.trim().length === 0) continue;
    const colon = line.indexOf(':');
    if (colon > 0) {
      const k = line.slice(0, colon).trim().toLowerCase();
      const v = line.slice(colon + 1).trim();
      headers[k] = v;
    }
  }
  const clRaw = Number.parseInt(headers['content-length'] ?? '0', 10);
  const contentLength = !Number.isNaN(clRaw) && clRaw > 0 ? clRaw : 0;
  return {
    method,
    rawTarget,
    path,
    queryParams,
    headers,
    contentLength,
  };
}

export function extractMultipartBoundary(contentType: string | undefined): string | null {
  const ct = contentType ?? '';
  if (ct.toLowerCase().indexOf('multipart/form-data') < 0) {
    return null;
  }
  const m = /boundary\s*=\s*(?:"([^"]+)"|([^;\s]+))/i.exec(ct);
  if (m === null) {
    return null;
  }
  const val = (m[1] ?? m[2] ?? '').trim();
  return val.length > 0 ? val : null;
}

export function extractFilenameFromPartHeaders(partHeaderText: string): string | null {
  const lines = partHeaderText.split('\r\n');
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    if (!line.toLowerCase().startsWith('content-disposition:')) {
      continue;
    }
    const starMatch = /filename\*\s*=\s*utf-8'[^']*'([^;\r\n]+)/i.exec(line);
    if (starMatch !== null) {
      const decoded = safeDecodeUriComponent(starMatch[1].trim().replace(/^"|"$/g, ''));
      return decoded.length > 0 ? decoded : null;
    }
    const quotedMatch = /filename\s*=\s*"([^"]*)"/i.exec(line);
    if (quotedMatch !== null) {
      return quotedMatch[1].length > 0 ? quotedMatch[1] : null;
    }
    const bareMatch = /filename\s*=\s*([^;\r\n]+)/i.exec(line);
    if (bareMatch !== null) {
      const trimmed = bareMatch[1].trim();
      return trimmed.length > 0 ? trimmed : null;
    }
  }
  return null;
}

function validateAndWrapUpload(rawName: string, payload: Uint8Array): MultipartParseResult {
  const sanitized = sanitizeTransferFilename(rawName);
  if (!sanitized.valid || sanitized.format === null) {
    let msg = '文件名不合法';
    if (sanitized.reason === 'path_traversal') {
      msg = '非法路径穿越文件名已拦截';
    } else if (sanitized.reason === 'unsupported_extension') {
      msg = '仅支持 .epub / .txt / .pdf 格式';
    }
    return { ok: false, statusCode: 400, message: msg, file: null };
  }
  return {
    ok: true,
    statusCode: 200,
    message: 'OK',
    file: {
      rawFileName: rawName,
      safeFileName: sanitized.safeName,
      format: sanitized.format,
      bytes: payload,
    },
  };
}

export function parseMultipartFileUpload(bodyBytes: Uint8Array, boundary: string): MultipartParseResult {
  const delim = utf8Encode(`--${boundary}`);
  const headerEndMarker = utf8Encode('\r\n\r\n');
  const crlfDelim = utf8Encode(`\r\n--${boundary}`);

  let cursor = indexOfSubarray(bodyBytes, delim, 0);
  if (cursor < 0) {
    return { ok: false, statusCode: 400, message: '无效的 Multipart 分隔边界', file: null };
  }

  while (cursor >= 0) {
    let partStart = cursor + delim.length;
    if (
      partStart + 1 < bodyBytes.length &&
      bodyBytes[partStart] === 0x2D &&
      bodyBytes[partStart + 1] === 0x2D
    ) {
      break;
    }
    if (
      partStart + 1 < bodyBytes.length &&
      bodyBytes[partStart] === 0x0D &&
      bodyBytes[partStart + 1] === 0x0A
    ) {
      partStart += 2;
    }
    const headerEnd = indexOfSubarray(bodyBytes, headerEndMarker, partStart);
    if (headerEnd < 0) {
      break;
    }
    const partHeaderText = utf8DecodeBytes(bodyBytes.slice(partStart, headerEnd));
    const dataStart = headerEnd + headerEndMarker.length;
    const nextBoundaryPos = indexOfSubarray(bodyBytes, crlfDelim, dataStart);
    if (nextBoundaryPos < 0) {
      return { ok: false, statusCode: 400, message: '上传内容不完整，缺少结束边界', file: null };
    }
    const dataEnd = nextBoundaryPos;

    const extractedName = extractFilenameFromPartHeaders(partHeaderText);
    if (extractedName !== null) {
      const payload = bodyBytes.slice(dataStart, dataEnd);
      if (payload.length === 0) {
        return { ok: false, statusCode: 400, message: '上传文件为空', file: null };
      }
      return validateAndWrapUpload(extractedName, payload);
    }
    cursor = nextBoundaryPos >= 0 ? nextBoundaryPos + 2 : -1;
  }
  return { ok: false, statusCode: 400, message: '未在表单中找到上传文件字段', file: null };
}

export function parseLanUploadPayload(head: ParsedHttpRequestHead, bodyBytes: Uint8Array): MultipartParseResult {
  if (bodyBytes.length > LAN_MAX_UPLOAD_BYTES) {
    return { ok: false, statusCode: 413, message: '文件超过 200MB 体积上限', file: null };
  }
  const boundary = extractMultipartBoundary(head.headers['content-type']);
  if (boundary !== null) {
    return parseMultipartFileUpload(bodyBytes, boundary);
  }
  const xFile = head.headers['x-file-name'];
  const rawName = xFile !== undefined
    ? safeDecodeUriComponent(xFile)
    : (head.queryParams['filename'] ?? head.queryParams['name'] ?? '');
  if (rawName.trim().length === 0) {
    return { ok: false, statusCode: 400, message: '缺少文件名（请使用 multipart/form-data 或 X-File-Name 头）', file: null };
  }
  if (bodyBytes.length === 0) {
    return { ok: false, statusCode: 400, message: '上传内容为空', file: null };
  }
  return validateAndWrapUpload(rawName, bodyBytes);
}

function escapeJson(s: string): string {
  return s
    .replace(/\\/g, '\\\\')
    .replace(/"/g, '\\"')
    .replace(/\n/g, '\\n')
    .replace(/\r/g, '\\r')
    .replace(/\t/g, '\\t');
}

function escapeHtml(s: string): string {
  return s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
}

export function buildLanStatusJson(
  running: boolean,
  serverUrl: string,
  records: LanTransferRecord[],
): string {
  const parts: string[] = [];
  for (let i = 0; i < records.length; i++) {
    const r = records[i];
    parts.push(
      `{"fileName":"${escapeJson(r.fileName)}","format":"${escapeJson(r.format)}","sizeBytes":${r.sizeBytes},"receivedAt":${r.receivedAt},"bookId":"${escapeJson(r.bookId)}","status":"${r.status}"}`,
    );
  }
  return `{"running":${running},"serverUrl":"${escapeJson(serverUrl)}","maxUploadBytes":${LAN_MAX_UPLOAD_BYTES},"records":[${parts.join(',')}]}`;
}

export function buildLanUploadResultJson(outcome: LanUploadOutcome): string {
  const ok = outcome.statusCode >= 200 && outcome.statusCode < 300;
  if (outcome.record === null) {
    return `{"ok":${ok},"message":"${escapeJson(outcome.message)}"}`;
  }
  const r = outcome.record;
  return `{"ok":${ok},"message":"${escapeJson(outcome.message)}","record":{"fileName":"${escapeJson(r.fileName)}","format":"${escapeJson(r.format)}","sizeBytes":${r.sizeBytes},"receivedAt":${r.receivedAt},"bookId":"${escapeJson(r.bookId)}","status":"${r.status}"}}`;
}

export function buildLanHttpResponse(
  statusCode: number,
  contentType: string,
  bodyBytes: Uint8Array,
): Uint8Array {
  let reason = 'OK';
  if (statusCode === 201) reason = 'Created';
  else if (statusCode === 204) reason = 'No Content';
  else if (statusCode === 400) reason = 'Bad Request';
  else if (statusCode === 404) reason = 'Not Found';
  else if (statusCode === 413) reason = 'Payload Too Large';
  else if (statusCode === 500) reason = 'Internal Server Error';

  const headerText =
    `HTTP/1.1 ${statusCode} ${reason}\r\n` +
    `Content-Type: ${contentType}\r\n` +
    `Content-Length: ${bodyBytes.length}\r\n` +
    `Access-Control-Allow-Origin: *\r\n` +
    `Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n` +
    `Access-Control-Allow-Headers: Content-Type, X-File-Name\r\n` +
    `Connection: close\r\n\r\n`;
  const headerBytes = utf8Encode(headerText);
  const out = new Uint8Array(headerBytes.length + bodyBytes.length);
  out.set(headerBytes, 0);
  out.set(bodyBytes, headerBytes.length);
  return out;
}

export function renderLanUploadPageHtml(serverUrl: string): string {
  return `<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>OmniReader · Wi-Fi 传书</title>
<style>
  :root { --bg:#F5F6F8; --card:#FFFFFF; --text:#1F2124; --sub:#757B84; --accent:#1B88EE; --line:#E7E9EE; }
  * { box-sizing:border-box; }
  body { margin:0; font-family:-apple-system,BlinkMacSystemFont,"PingFang SC","HarmonyOS Sans",sans-serif; background:var(--bg); color:var(--text); }
  .wrap { max-width:680px; margin:0 auto; padding:28px 18px 48px; }
  .hdr { display:flex; align-items:center; justify-content:space-between; margin-bottom:20px; }
  .brand { font-size:22px; font-weight:700; }
  .pill { font-size:12px; color:#0E8A44; background:#E7F7EE; padding:5px 12px; border-radius:999px; font-weight:600; }
  .card { background:var(--card); border:1px solid var(--line); border-radius:16px; padding:22px; margin-bottom:16px; }
  .drop { border:1.5px dashed #C7D0DC; border-radius:14px; padding:34px 18px; text-align:center; cursor:pointer; background:#FAFBFC; }
  .drop.drag { border-color:var(--accent); background:#EDF5FF; }
  .btn { display:inline-block; background:var(--accent); color:#fff; border:none; border-radius:999px; padding:10px 22px; font-size:14px; font-weight:600; cursor:pointer; }
  .prog-wrap { margin-top:14px; display:none; }
  .prog-bar { height:8px; background:#EAEEF4; border-radius:999px; overflow:hidden; }
  .prog-fill { height:100%; width:0%; background:var(--accent); }
  .msg { margin-top:10px; font-size:13px; color:var(--sub); min-height:20px; }
  .item { display:flex; align-items:center; justify-content:space-between; padding:11px 0; border-top:1px solid var(--line); }
  .item:first-of-type { border-top:none; }
  .badge { font-size:11px; padding:3px 9px; border-radius:999px; background:#EDF5FF; color:var(--accent); }
</style>
</head>
<body>
<div class="wrap">
  <div class="hdr"><div class="brand">OmniReader Wi-Fi 传书</div><div class="pill">局域网连接中</div></div>
  <div class="card">
    <div id="drop" class="drop">
      <h3>拖拽电子书到此处，或点击选择文件</h3>
      <p>Drag &amp; drop .epub / .mobi / .azw3 / .fb2 / .txt / .pdf (max 200 MB) · ${escapeHtml(serverUrl)}</p>
      <button type="button" class="btn" id="pickBtn">选择电子书上传</button>
      <input id="fileInput" type="file" multiple accept=".epub,.mobi,.prc,.azw,.azw3,.fb2,.fb2.zip,.txt,.pdf" style="display:none" />
    </div>
    <div class="prog-wrap" id="progWrap"><div class="prog-bar"><div class="prog-fill" id="progFill"></div></div></div>
    <div class="msg" id="msg">支持批量上传 EPUB、MOBI、AZW3、FB2、TXT、PDF，上传后自动入架并去重。</div>
  </div>
  <div class="card">
    <div style="font-size:15px;font-weight:600;margin-bottom:10px;">本次已接收书籍</div>
    <div id="list"><div style="font-size:12px;color:#757B84;">暂无上传记录</div></div>
  </div>
</div>
<script>
const drop=document.getElementById('drop'),input=document.getElementById('fileInput'),pickBtn=document.getElementById('pickBtn'),msg=document.getElementById('msg'),progWrap=document.getElementById('progWrap'),progFill=document.getElementById('progFill'),listEl=document.getElementById('list');
pickBtn.onclick=()=>input.click();
drop.onclick=(e)=>{if(e.target!==pickBtn)input.click();};
drop.ondragover=(e)=>{e.preventDefault();drop.classList.add('drag');};
drop.ondragleave=()=>drop.classList.remove('drag');
drop.ondrop=(e)=>{e.preventDefault();drop.classList.remove('drag');uploadFiles(e.dataTransfer.files);};
input.onchange=()=>{uploadFiles(input.files);input.value='';};
function fmtSize(n){return n>=1048576?(n/1048576).toFixed(2)+' MB':n>=1024?(n/1024).toFixed(1)+' KB':n+' B';}
async function refreshList(){try{const r=await fetch('/api/status');const d=await r.json();const rows=d.records||[];if(!rows.length){listEl.innerHTML='<div style="font-size:12px;color:#757B84;">暂无上传记录</div>';return;}listEl.innerHTML=rows.map(x=>'<div class="item"><div><div style="font-size:14px;font-weight:500;">'+x.fileName.replace(/</g,'&lt;')+'</div><div style="font-size:12px;color:#757B84;">'+x.format+' · '+fmtSize(x.sizeBytes)+'</div></div><span class="badge">'+(x.status==='DUPLICATE'?'已在书架':'已入架')+'</span></div>').join('');}catch(_){}}
async function uploadFiles(files){const arr=Array.from(files||[]);if(!arr.length)return;progWrap.style.display='block';for(let i=0;i<arr.length;i++){const f=arr[i];msg.textContent='正在上传 ('+(i+1)+'/'+arr.length+')：'+f.name;await new Promise((resolve)=>{const fd=new FormData();fd.append('file',f,f.name);const xhr=new XMLHttpRequest();xhr.open('POST','/api/upload');xhr.upload.onprogress=(e)=>{if(e.lengthComputable)progFill.style.width=Math.round((e.loaded/e.total)*100)+'%';};xhr.onload=()=>{try{const j=JSON.parse(xhr.responseText||'{}');msg.textContent=j.message||'上传完成';}catch(_){msg.textContent='上传完成';}resolve();};xhr.onerror=()=>{msg.textContent='网络中断：'+f.name;resolve();};xhr.send(fd);});await refreshList();}progFill.style.width='100%';}
refreshList();
</script>
</body>
</html>`;
}
