import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';

function xmlEscape(s) {
  return s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
}

export function startTempWebDavServer({
  host = '127.0.0.1',
  port = 18080,
  username,
  password,
  rootDir,
  logFile,
}) {
  fs.mkdirSync(rootDir, { recursive: true });
  if (logFile) {
    fs.writeFileSync(logFile, '', 'utf8');
  }

  const events = [];
  function logEvent(entry) {
    const line = `[${new Date().toISOString()}] ${entry.summary}`;
    events.push(entry);
    if (logFile) {
      fs.appendFileSync(logFile, line + '\n', 'utf8');
    }
    console.log(`  [WebDAV] ${line}`);
  }

  function resolveSafePath(urlPath) {
    const decoded = decodeURIComponent(urlPath.split('?')[0]);
    const cleanRel = decoded.replace(/^\/+/, '');
    const resolvedRoot = path.resolve(rootDir);
    const full = path.resolve(resolvedRoot, cleanRel);
    if (full !== resolvedRoot && !full.startsWith(resolvedRoot + path.sep)) {
      return null;
    }
    return { full, cleanRel };
  }

  function checkBasicAuth(req) {
    const auth = req.headers['authorization'] || '';
    if (!auth.startsWith('Basic ')) return false;
    const decoded = Buffer.from(auth.slice(6), 'base64').toString('utf8');
    return decoded === `${username}:${password}`;
  }

  const server = http.createServer((req, res) => {
    const chunks = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => {
      const bodyBuf = Buffer.concat(chunks);
      const method = (req.method || 'GET').toUpperCase();
      const rawUrl = req.url || '/';

      if (!checkBasicAuth(req)) {
        logEvent({ method, url: rawUrl, status: 401, summary: `${method} ${rawUrl} -> 401` });
        res.writeHead(401, {
          'WWW-Authenticate': 'Basic realm="OmniReaderSmoke"',
          'Content-Type': 'text/plain; charset=utf-8',
        });
        res.end('Unauthorized');
        return;
      }

      const resolved = resolveSafePath(rawUrl);
      if (!resolved) {
        logEvent({ method, url: rawUrl, status: 403, summary: `${method} ${rawUrl} -> 403` });
        res.writeHead(403);
        res.end('Forbidden');
        return;
      }

      const { full, cleanRel } = resolved;

      if (method === 'OPTIONS') {
        logEvent({ method, url: rawUrl, status: 200, summary: `${method} ${rawUrl} -> 200` });
        res.writeHead(200, {
          DAV: '1, 2',
          Allow: 'OPTIONS, GET, HEAD, PUT, DELETE, PROPFIND, MKCOL',
        });
        res.end();
        return;
      }

      if (method === 'PROPFIND') {
        const depth = (req.headers['depth'] || '1').toString();
        if (!fs.existsSync(full)) {
          logEvent({ method, url: rawUrl, status: 404, summary: `PROPFIND ${rawUrl} (Depth=${depth}) -> 404` });
          res.writeHead(404);
          res.end('Not Found');
          return;
        }
        const stat = fs.statSync(full);
        const hrefBase = '/' + cleanRel + (stat.isDirectory() && cleanRel && !cleanRel.endsWith('/') ? '/' : '');
        const entries = [{ href: hrefBase === '//' ? '/' : hrefBase, isDir: stat.isDirectory() }];
        if (stat.isDirectory() && depth !== '0') {
          for (const name of fs.readdirSync(full)) {
            const childFull = path.join(full, name);
            const childDir = fs.statSync(childFull).isDirectory();
            const base = hrefBase === '//' ? '/' : hrefBase;
            entries.push({
              href: `${base}${encodeURIComponent(name)}${childDir ? '/' : ''}`,
              isDir: childDir,
            });
          }
        }
        let xml = '<?xml version="1.0" encoding="utf-8"?><D:multistatus xmlns:D="DAV:">';
        for (const e of entries) {
          xml += `<D:response><D:href>${xmlEscape(e.href)}</D:href><D:propstat><D:prop><D:resourcetype>${e.isDir ? '<D:collection/>' : ''}</D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>`;
        }
        xml += '</D:multistatus>';
        logEvent({
          method,
          url: rawUrl,
          status: 207,
          summary: `PROPFIND ${rawUrl} (Depth=${depth}) -> 207 (${entries.length} entries)`,
        });
        res.writeHead(207, { 'Content-Type': 'application/xml; charset=utf-8' });
        res.end(xml);
        return;
      }

      if (method === 'MKCOL') {
        if (fs.existsSync(full)) {
          logEvent({ method, url: rawUrl, status: 405, summary: `MKCOL ${rawUrl} -> 405` });
          res.writeHead(405);
          res.end('Already exists');
          return;
        }
        if (!fs.existsSync(path.dirname(full))) {
          logEvent({ method, url: rawUrl, status: 409, summary: `MKCOL ${rawUrl} -> 409` });
          res.writeHead(409);
          res.end('Parent missing');
          return;
        }
        fs.mkdirSync(full);
        logEvent({ method, url: rawUrl, status: 201, summary: `MKCOL ${rawUrl} -> 201` });
        res.writeHead(201);
        res.end();
        return;
      }

      if (method === 'GET') {
        if (!fs.existsSync(full) || fs.statSync(full).isDirectory()) {
          logEvent({ method, url: rawUrl, status: 404, summary: `GET ${rawUrl} -> 404` });
          res.writeHead(404);
          res.end('Not Found');
          return;
        }
        const data = fs.readFileSync(full);
        let parsedJson = null;
        try {
          parsedJson = JSON.parse(data.toString('utf8'));
        } catch (_e) {}
        logEvent({
          method,
          url: rawUrl,
          status: 200,
          json: parsedJson,
          summary: `GET ${rawUrl} -> 200 (${data.length} bytes)`,
        });
        res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
        res.end(data);
        return;
      }

      if (method === 'PUT') {
        if (!fs.existsSync(path.dirname(full))) {
          logEvent({ method, url: rawUrl, status: 409, summary: `PUT ${rawUrl} -> 409` });
          res.writeHead(409);
          res.end('Parent missing');
          return;
        }
        const existed = fs.existsSync(full);
        fs.writeFileSync(full, bodyBuf);
        const status = existed ? 204 : 201;
        const bodyStr = bodyBuf.toString('utf8');
        let parsedJson = null;
        try {
          parsedJson = JSON.parse(bodyStr);
        } catch (_e) {}
        logEvent({
          method,
          url: rawUrl,
          status,
          json: parsedJson,
          summary: `PUT ${rawUrl} -> ${status} (${bodyBuf.length} bytes) platform=${parsedJson?.platform || '?'} ch=${parsedJson?.locator?.chapterIndex ?? '?'} updatedAt=${parsedJson?.updatedAt ?? '?'}`,
        });
        res.writeHead(status);
        res.end();
        return;
      }

      logEvent({ method, url: rawUrl, status: 405, summary: `${method} ${rawUrl} -> 405` });
      res.writeHead(405);
      res.end('Method Not Allowed');
    });
  });

  return new Promise((resolve, reject) => {
    server.on('error', reject);
    server.listen(port, host, () => {
      const addr = server.address();
      const actualPort = typeof addr === 'object' && addr ? addr.port : port;
      resolve({
        host,
        port: actualPort,
        baseUrl: `http://${host}:${actualPort}/`,
        getEvents: () => [...events],
        getPutEvents: () => events.filter((e) => e.method === 'PUT' && (e.status === 201 || e.status === 204)),
        getGetEvents: () => events.filter((e) => e.method === 'GET' && e.status === 200),
        close: () =>
          new Promise((resClose) => {
            server.close(() => resClose());
          }),
      });
    });
  });
}
