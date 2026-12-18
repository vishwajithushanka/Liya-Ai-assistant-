const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const { URL } = require('node:url');
const ROOT = __dirname;
const PORT = Number(process.env.PORT || 3000);
const KEY = process.env.CRICKET_API_KEY || '';
let cache = { at: 0, data: null };
const buckets = new Map();
function send(res, status, body, type = 'application/json; charset=utf-8') {
  res.writeHead(status, { 'Content-Type': type, 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', 'Referrer-Policy': 'strict-origin-when-cross-origin' });
  res.end(type.startsWith('application/json') ? JSON.stringify(body) : body);
}
function rateLimited(ip) {
  const now = Date.now(), entry = buckets.get(ip) || { start: now, count: 0 };
  if (now - entry.start > 60000) { entry.start = now; entry.count = 0; }
  entry.count++; buckets.set(ip, entry); return entry.count > 120;
}
async function matches() {
  if (!KEY) return { configured: false, data: [], message: 'CricketData API key is not configured on the server.' };
  if (cache.data && Date.now() - cache.at < 45000) return { configured: true, ...cache.data };
  const endpoint = new URL('https://api.cricapi.com/v1/currentMatches');
  endpoint.searchParams.set('apikey', KEY); endpoint.searchParams.set('offset', '0');
  const controller = new AbortController(), timeout = setTimeout(() => controller.abort(), 10000);
  try {
    const response = await fetch(endpoint, { signal: controller.signal, headers: { Accept: 'application/json' } });
    const json = await response.json();
    if (!response.ok || json.status === 'failure' || json.status === 'error') throw new Error(json.reason || json.message || `Provider returned ${response.status}`);
    cache = { at: Date.now(), data: { data: Array.isArray(json.data) ? json.data : [], provider: 'CricketData', lastUpdated: new Date().toISOString() } };
    return { configured: true, ...cache.data };
  } catch (error) {
    if (cache.data) return { configured: true, ...cache.data, stale: true, message: 'Provider temporarily unavailable; showing cached provider data.' };
    return { configured: true, data: [], error: true, message: error.name === 'AbortError' ? 'Cricket data provider timed out.' : `Cricket data provider unavailable: ${error.message}` };
  } finally { clearTimeout(timeout); }
}
const server = http.createServer(async (req, res) => {
  const ip = req.socket.remoteAddress || 'unknown';
  if (rateLimited(ip)) return send(res, 429, { error: 'Too many requests. Try again shortly.' });
  const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
  if (url.pathname === '/api/health') return send(res, 200, { ok: true, configured: Boolean(KEY), provider: KEY ? 'CricketData' : null });
  if (url.pathname === '/api/matches') {
    const result = await matches();
    return send(res, result.error ? 503 : 200, result);
  }
  if (url.pathname.startsWith('/api/')) return send(res, 404, { error: 'API endpoint not found.' });
  let target = url.pathname === '/' ? 'index.html' : decodeURIComponent(url.pathname).replace(/^\/+/, '');
  const full = path.resolve(ROOT, target);
  if (!full.startsWith(ROOT + path.sep) || !fs.existsSync(full) || !fs.statSync(full).isFile()) return send(res, 404, 'Not found', 'text/plain; charset=utf-8');
  const ext = path.extname(full);
  const types = { '.html': 'text/html; charset=utf-8', '.css': 'text/css; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.svg': 'image/svg+xml' };
  send(res, 200, fs.readFileSync(full), types[ext] || 'application/octet-stream');
});
server.listen(PORT, '0.0.0.0', () => console.log(`GlobeCast listening on http://0.0.0.0:${PORT} · cricket provider ${KEY ? 'configured' : 'not configured'}`));
