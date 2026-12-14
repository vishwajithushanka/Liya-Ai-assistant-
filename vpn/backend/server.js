#!/usr/bin/env node
/**
 * Lia VPN agent — zero-dependency WireGuard control API.
 *
 * Modes
 *   MODE=node         (default) runs next to a WireGuard interface and creates
 *                     real peers on demand.
 *   MODE=coordinator  holds no tunnel itself; it proxies requests to the
 *                     agents of your nodes (one VPS per country).
 *
 * Run it with:  node server.js
 * Health check: curl http://127.0.0.1:8787/api/health
 *
 * Privacy: this process deliberately keeps no access log and stores only the
 * minimum needed to remove a peer again (hashed device id, public key, IP,
 * expiry). No source addresses, no DNS queries, no traffic history.
 */
'use strict';

const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { execFile } = require('node:child_process');

const VERSION = '1.0.0';
const env = process.env;

const CONFIG = {
  port: Number(env.PORT || 8787),
  host: env.HOST || '127.0.0.1',
  mode: (env.MODE || 'node').toLowerCase(),
  token: env.AGENT_TOKEN || '',
  origins: (env.ALLOWED_ORIGINS || '*').split(',').map((s) => s.trim()).filter(Boolean),
  iface: env.WG_IF || 'wg0',
  subnet: env.WG_SUBNET || '10.66.0.0/24',
  endpoint: env.WG_ENDPOINT || '',
  dns: (env.WG_DNS || '1.1.1.1,1.0.0.1').split(',').map((s) => s.trim()),
  mtuSaver: Number(env.MTU_SAVER || 1280),
  mtuDefault: Number(env.MTU_DEFAULT || 1420),
  publicKey: env.WG_PUBLIC_KEY || '',
  exitIp: env.WG_EXIT_IP || '',
  stateFile: env.STATE_FILE || path.join(__dirname, 'state', 'peers.json'),
  nodesFile: env.NODES_FILE || path.join(__dirname, 'nodes.json'),
  peerTtlMs: Number(env.PEER_TTL_HOURS || 24) * 3600 * 1000,
  rateLimit: Number(env.RATE_LIMIT || 80),
  dryRun: env.DRY_RUN === '1'
};

const startedAt = Date.now();

/* ------------------------------------------------------------------ *
 * small helpers
 * ------------------------------------------------------------------ */
const now = () => Date.now();
const sha256 = (s) => crypto.createHash('sha256').update(String(s)).digest('hex');

function json(res, status, body) {
  const payload = JSON.stringify(body);
  res.writeHead(status, {
    'content-type': 'application/json; charset=utf-8',
    'content-length': Buffer.byteLength(payload),
    'cache-control': 'no-store'
  });
  res.end(payload);
}

function applyCors(req, res) {
  const origin = req.headers.origin;
  const allow = !origin || CONFIG.origins.includes('*') || CONFIG.origins.includes(origin);
  res.setHeader('Access-Control-Allow-Origin', allow ? origin || '*' : 'null');
  res.setHeader('Vary', 'Origin');
  res.setHeader('Access-Control-Allow-Methods', 'GET,POST,OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'content-type,x-device-id,authorization');
  res.setHeader('Access-Control-Max-Age', '600');
  return allow;
}

function readBody(req, limit = 8192) {
  return new Promise((resolve, reject) => {
    let size = 0;
    const chunks = [];
    req.on('data', (c) => {
      size += c.length;
      if (size > limit) {
        reject(new Error('body too large'));
        req.destroy();
        return;
      }
      chunks.push(c);
    });
    req.on('end', () => {
      if (!chunks.length) return resolve({});
      try {
        resolve(JSON.parse(Buffer.concat(chunks).toString('utf8')));
      } catch (e) {
        reject(new Error('invalid JSON'));
      }
    });
    req.on('error', reject);
  });
}

/* ------------------------------------------------------------------ *
 * WireGuard keys (no `wg` binary needed)
 * ------------------------------------------------------------------ */
function newKeypair() {
  const { publicKey, privateKey } = crypto.generateKeyPairSync('x25519');
  // PKCS#8: 16-byte DER header + 32 raw bytes · SPKI: 12-byte header + 32 bytes
  const priv = privateKey.export({ format: 'der', type: 'pkcs8' }).subarray(16).toString('base64');
  const pub = publicKey.export({ format: 'der', type: 'spki' }).subarray(12).toString('base64');
  return { privateKey: priv, publicKey: pub };
}

/* ------------------------------------------------------------------ *
 * IP pool
 * ------------------------------------------------------------------ */
function parseSubnet(cidr) {
  const [base, bitsRaw] = String(cidr).split('/');
  const bits = Number(bitsRaw || 24);
  const parts = base.split('.').map(Number);
  const prefix = Math.floor(bits / 8);
  const hostBytes = 4 - prefix;
  const hostCount = Math.pow(2, hostBytes * 8);
  return { parts, prefix, hostCount, bits };
}

function ipForIndex(subnet, index) {
  const { parts } = parseSubnet(subnet);
  const base = (((parts[0] << 24) >>> 0) + (parts[1] << 16) + (parts[2] << 8) + parts[3]) >>> 0;
  const n = (base + index + 2) >>> 0; // .0 network, .1 server, clients from .2
  return [(n >>> 24) & 255, (n >>> 16) & 255, (n >>> 8) & 255, n & 255].join('.');
}

/* ------------------------------------------------------------------ *
 * Peer store
 * ------------------------------------------------------------------ */
const peers = new Map(); // deviceHash -> peer

function loadState() {
  try {
    const raw = JSON.parse(fs.readFileSync(CONFIG.stateFile, 'utf8'));
    (raw.peers || []).forEach((p) => {
      if (p && p.device && p.publicKey) peers.set(p.device, p);
    });
  } catch (e) {
    /* first run — no state yet */
  }
}

function saveState() {
  try {
    fs.mkdirSync(path.dirname(CONFIG.stateFile), { recursive: true });
    const payload = {
      savedAt: new Date().toISOString(),
      note: 'Minimal peer metadata only. No IPs, no DNS, no traffic history.',
      peers: Array.from(peers.values())
    };
    fs.writeFileSync(CONFIG.stateFile, JSON.stringify(payload, null, 2), { mode: 0o600 });
  } catch (e) {
    console.error('[state] cannot write:', e.message);
  }
}

function allocateIp() {
  const used = new Set(Array.from(peers.values()).map((p) => p.ip));
  const { hostCount } = parseSubnet(CONFIG.subnet);
  const max = Math.min(hostCount - 3, 4094);
  for (let i = 0; i < max; i++) {
    const ip = ipForIndex(CONFIG.subnet, i);
    if (!used.has(ip)) return ip;
  }
  throw new Error('address pool exhausted');
}

function peerFor(deviceHash) {
  return peers.get(deviceHash) || null;
}

/* ------------------------------------------------------------------ *
 * wg(8) bridge
 * ------------------------------------------------------------------ */
function run(cmd, args, timeout = 10000) {
  return new Promise((resolve, reject) => {
    execFile(cmd, args, { timeout }, (err, stdout, stderr) => {
      if (err) reject(new Error((stderr || err.message || '').trim() || 'command failed'));
      else resolve(stdout);
    });
  });
}

async function wg(args) {
  if (CONFIG.dryRun) return '';
  return run('wg', args);
}

async function wgAddPeer(publicKey, ip) {
  await wg(['set', CONFIG.iface, 'peer', publicKey, 'allowed-ips', ip + '/32', 'persistent-keepalive', '25']);
}

async function wgRemovePeer(publicKey) {
  await wg(['set', CONFIG.iface, 'peer', publicKey, 'remove']);
}

async function wgDump() {
  const out = await wg(['show', CONFIG.iface, 'dump']);
  const rows = out.trim().split('\n').filter(Boolean);
  const map = new Map();
  rows.slice(1).forEach((line) => {
    const c = line.split('\t');
    if (c.length < 8) return;
    map.set(c[0], { rx: Number(c[5]) || 0, tx: Number(c[6]) || 0, handshake: Number(c[4]) || 0 });
  });
  return map;
}

/* ------------------------------------------------------------------ *
 * Nodes
 * ------------------------------------------------------------------ */
let nodes = [];

function loadNodes() {
  try {
    const raw = JSON.parse(fs.readFileSync(CONFIG.nodesFile, 'utf8'));
    nodes = Array.isArray(raw) ? raw : raw.nodes || [];
  } catch (e) {
    nodes = [];
  }
  if (!nodes.length) {
    nodes = [{
      id: 'local',
      country: 'Local node',
      city: CONFIG.iface,
      flag: '🌐',
      endpoint: CONFIG.endpoint,
      publicKey: CONFIG.publicKey,
      exitIp: CONFIG.exitIp,
      maxMbps: 1000
    }];
  }
  nodes.forEach((n) => {
    if (n.endpoint && !n.endpoint.includes(':') && CONFIG.endpoint) n.endpoint = CONFIG.endpoint;
  });
}

function findNode(id) {
  if (!id || id === 'auto') {
    return nodes.slice().sort((a, b) => (a.ping || 999) - (b.ping || 999))[0];
  }
  return nodes.find((n) => n.id === id) || null;
}

function nodeClientConfig(peer, node, privateKey) {
  return [
    '# Lia VPN — ' + (node.country || '') + ' (' + (node.city || node.id) + ')',
    '# generated ' + new Date().toISOString() + ' · expires ' + new Date(peer.expiresAt).toISOString(),
    '[Interface]',
    'PrivateKey = ' + privateKey,
    'Address = ' + peer.ip + '/32',
    'DNS = ' + CONFIG.dns.join(', '),
    'MTU = ' + (peer.dataSaver ? CONFIG.mtuSaver : CONFIG.mtuDefault),
    '',
    '[Peer]',
    'PublicKey = ' + (node.publicKey || CONFIG.publicKey || '<node public key>'),
    'AllowedIPs = 0.0.0.0/0, ::/0',
    'Endpoint = ' + (node.endpoint || CONFIG.endpoint || '<node-ip>:51820'),
    'PersistentKeepalive = 25',
    ''
  ].join('\n');
}

/* ------------------------------------------------------------------ *
 * Response helpers
 * ------------------------------------------------------------------ */
function deviceHashOf(req) {
  const device = String(req.headers['x-device-id'] || '').slice(0, 128);
  if (!device) return null;
  return sha256(device + '|' + (CONFIG.token || 'lia-vpn'));
}

function authorized(req) {
  if (!CONFIG.token) return true;
  const header = req.headers.authorization || '';
  const bearer = header.replace(/^Bearer\s+/i, '');
  if (bearer.length !== CONFIG.token.length) return false;
  return crypto.timingSafeEqual(Buffer.from(bearer), Buffer.from(CONFIG.token));
}

/* ------------------------------------------------------------------ *
 * Rate limiting (in memory, resets every minute, no logging)
 * ------------------------------------------------------------------ */
const buckets = new Map();
function rateLimited(key) {
  if (!CONFIG.rateLimit) return false;
  const minute = Math.floor(now() / 60000);
  const entry = buckets.get(key);
  if (!entry || entry.minute !== minute) {
    buckets.set(key, { minute, count: 1 });
    if (buckets.size > 5000) buckets.clear();
    return false;
  }
  entry.count += 1;
  return entry.count > CONFIG.rateLimit;
}

/* ------------------------------------------------------------------ *
 * Handlers — node mode
 * ------------------------------------------------------------------ */
async function nodeHealth() {
  let wgPeers = null;
  let wgOk = false;
  try {
    const dump = await wgDump();
    wgPeers = dump.size;
    wgOk = true;
  } catch (e) {
    wgOk = false;
  }
  return {
    ok: true,
    mode: 'node',
    version: VERSION,
    iface: CONFIG.iface,
    dryRun: CONFIG.dryRun,
    wgAvailable: wgOk,
    livePeers: wgPeers,
    managedPeers: peers.size,
    publicKey: CONFIG.publicKey || null,
    exitIp: CONFIG.exitIp || null,
    nodes: nodes.length,
    uptimeSec: Math.round((now() - startedAt) / 1000)
  };
}

async function nodeConnect(req, body) {
  const device = deviceHashOf(req);
  if (!device) return { status: 400, body: { ok: false, error: 'missing x-device-id header' } };

  const node = findNode(body.node);
  if (!node) return { status: 404, body: { ok: false, error: 'unknown node' } };

  // one peer per device
  const existing = peerFor(device);
  if (existing) {
    try { await wgRemovePeer(existing.publicKey); } catch (e) { /* ignore */ }
    peers.delete(device);
  }

  const ip = allocateIp();
  const keys = newKeypair();
  const peer = {
    device,
    publicKey: keys.publicKey,
    ip,
    node: node.id,
    proto: body.protocol || 'wireguard',
    dataSaver: !!body.dataSaver,
    baseline: { rx: 0, tx: 0 },
    createdAt: now(),
    expiresAt: now() + CONFIG.peerTtlMs
  };
  // The private key is returned to the client once and never persisted.
  const clientConfig = nodeClientConfig(peer, node, keys.privateKey);

  try {
    await wgAddPeer(peer.publicKey, peer.ip);
  } catch (e) {
    return {
      status: 503,
      body: {
        ok: false,
        error: 'wg unavailable: ' + e.message,
        hint: 'run on the WireGuard node, or set DRY_RUN=1 to exercise the API'
      }
    };
  }

  peers.set(device, peer);
  saveState();

  return {
    status: 200,
    body: {
      ok: true,
      node: node.id,
      country: node.country,
      city: node.city,
      ip: peer.ip,
      exitIp: node.exitIp || CONFIG.exitIp || null,
      endpoint: node.endpoint || CONFIG.endpoint || null,
      protocol: peer.proto,
      mtu: peer.dataSaver ? CONFIG.mtuSaver : CONFIG.mtuDefault,
      expiresAt: peer.expiresAt,
      config: clientConfig
    }
  };
}

async function nodeDisconnect(req) {
  const device = deviceHashOf(req);
  if (!device) return { status: 400, body: { ok: false, error: 'missing x-device-id header' } };
  const peer = peerFor(device);
  if (!peer) return { status: 200, body: { ok: true, note: 'no active peer' } };
  try { await wgRemovePeer(peer.publicKey); } catch (e) { /* already gone */ }
  peers.delete(device);
  saveState();
  return { status: 200, body: { ok: true } };
}

const samples = new Map(); // device -> {t, rx, tx}

async function nodeUsage(req) {
  const device = deviceHashOf(req);
  if (!device) return { status: 400, body: { ok: false, error: 'missing x-device-id header' } };
  const peer = peerFor(device);
  if (!peer) return { status: 200, body: { ok: true, active: false, sessionMb: 0, downMbps: 0, upMbps: 0 } };

  let rx = 0;
  let tx = 0;
  if (!CONFIG.dryRun) {
    try {
      const dump = await wgDump();
      const row = dump.get(peer.publicKey);
      if (row) { rx = row.rx; tx = row.tx; }
    } catch (e) { /* interface down */ }
  }

  const base = peer.baseline || { rx: 0, tx: 0 };
  const sessionMb = Math.max(0, ((rx - base.rx) + (tx - base.tx)) / 1048576);

  const prev = samples.get(device);
  let downMbps = 0;
  let upMbps = 0;
  if (prev) {
    const dt = Math.max(0.2, (now() - prev.t) / 1000);
    downMbps = Math.max(0, ((rx - prev.rx) * 8) / dt / 1e6);
    upMbps = Math.max(0, ((tx - prev.tx) * 8) / dt / 1e6);
  }
  samples.set(device, { t: now(), rx, tx });

  return {
    status: 200,
    body: {
      ok: true,
      active: true,
      sessionMb: Number(sessionMb.toFixed(2)),
      downMbps: Number(downMbps.toFixed(1)),
      upMbps: Number(upMbps.toFixed(1)),
      node: peer.node,
      expiresAt: peer.expiresAt
    }
  };
}

/* ------------------------------------------------------------------ *
 * Handlers — coordinator mode
 * ------------------------------------------------------------------ */
function nodeBase(node) {
  return String(node.agent || '').replace(/\/+$/, '');
}

async function proxyTo(node, route, req, body) {
  const headers = {
    'content-type': 'application/json',
    'x-device-id': String(req.headers['x-device-id'] || '')
  };
  if (node.token) headers.authorization = 'Bearer ' + node.token;
  else if (CONFIG.token) headers.authorization = 'Bearer ' + CONFIG.token;

  const res = await fetch(nodeBase(node) + route, {
    method: body ? 'POST' : 'GET',
    headers,
    body: body ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(8000)
  });
  const data = await res.json().catch(() => ({}));
  return { status: res.status, body: data };
}

const deviceNode = new Map(); // device -> node id

async function coordConnect(req, body) {
  const device = deviceHashOf(req);
  if (!device) return { status: 400, body: { ok: false, error: 'missing x-device-id header' } };
  const node = findNode(body.node);
  if (!node) return { status: 404, body: { ok: false, error: 'unknown node' } };
  if (!nodeBase(node)) return { status: 500, body: { ok: false, error: 'node has no agent url' } };

  const out = await proxyTo(node, '/api/connect', req, body);
  if (out.status === 200 && out.body && out.body.ok) {
    deviceNode.set(device, node.id);
    out.body.country = out.body.country || node.country;
    out.body.city = out.body.city || node.city;
    out.body.exitIp = out.body.exitIp || node.exitIp || null;
  }
  return out;
}

async function coordForDevice(req, route, body) {
  const device = deviceHashOf(req);
  if (!device) return { status: 400, body: { ok: false, error: 'missing x-device-id header' } };
  const id = deviceNode.get(device);
  const node = id ? nodes.find((n) => n.id === id) : null;
  if (!node) return { status: 200, body: { ok: true, active: false, sessionMb: 0, downMbps: 0, upMbps: 0 } };
  return proxyTo(node, route, req, body);
}

async function coordHealth() {
  const checks = await Promise.all(nodes.map(async (n) => {
    try {
      const res = await fetch(nodeBase(n) + '/api/health', { signal: AbortSignal.timeout(2500) });
      const data = await res.json();
      return { id: n.id, country: n.country, ok: !!data.ok, peers: data.managedPeers, wg: data.wgAvailable };
    } catch (e) {
      return { id: n.id, country: n.country, ok: false };
    }
  }));
  return {
    ok: true,
    mode: 'coordinator',
    version: VERSION,
    nodes: checks,
    uptimeSec: Math.round((now() - startedAt) / 1000)
  };
}

/* ------------------------------------------------------------------ *
 * Static client (optional convenience: / serves vpn/index.html)
 * ------------------------------------------------------------------ */
const STATIC = {
  '/': path.join(__dirname, '..', 'index.html'),
  '/index.html': path.join(__dirname, '..', 'index.html'),
  '/README.md': path.join(__dirname, '..', 'README.md')
};

function serveStatic(req, res, pathname) {
  const file = STATIC[pathname];
  if (!file) return false;
  fs.readFile(file, (err, buf) => {
    if (err) { json(res, 404, { ok: false, error: 'not found' }); return; }
    const type = file.endsWith('.md') ? 'text/markdown; charset=utf-8' : 'text/html; charset=utf-8';
    res.writeHead(200, { 'content-type': type, 'cache-control': 'no-cache' });
    res.end(buf);
  });
  return true;
}

/* ------------------------------------------------------------------ *
 * Router
 * ------------------------------------------------------------------ */
async function handle(req, res) {
  const allowed = applyCors(req, res);
  if (!allowed) return json(res, 403, { ok: false, error: 'origin not allowed' });

  if (req.method === 'OPTIONS') {
    res.writeHead(204);
    return res.end();
  }

  const url = new URL(req.url, 'http://' + (req.headers.host || 'localhost'));
  const route = url.pathname;

  if ((req.method === 'GET' || req.method === 'HEAD') && route !== '/api/health') {
    if (serveStatic(req, res, route)) return;
  }

  if (rateLimited(req.socket.remoteAddress || 'unknown')) {
    return json(res, 429, { ok: false, error: 'slow down' });
  }

  const isApi = route.startsWith('/api/');
  if (!isApi) return json(res, 404, { ok: false, error: 'not found' });

  if (route === '/api/health' && req.method === 'GET') {
    return json(res, 200, CONFIG.mode === 'coordinator' ? await coordHealth() : await nodeHealth());
  }

  if (route === '/api/nodes' && req.method === 'GET') {
    return json(res, 200, {
      ok: true,
      mode: CONFIG.mode,
      nodes: nodes.map((n) => ({
        id: n.id, country: n.country, city: n.city, flag: n.flag,
        ping: n.ping || null, load: n.load || null, maxMbps: n.maxMbps || null,
        exitIp: n.exitIp || null
      }))
    });
  }

  // everything below needs auth (when AGENT_TOKEN is set)
  if (!authorized(req)) return json(res, 401, { ok: false, error: 'unauthorized' });

  try {
    if (route === '/api/connect' && req.method === 'POST') {
      const body = await readBody(req);
      const out = CONFIG.mode === 'coordinator' ? await coordConnect(req, body) : await nodeConnect(req, body);
      return json(res, out.status, out.body);
    }
    if (route === '/api/disconnect' && req.method === 'POST') {
      let out;
      if (CONFIG.mode === 'coordinator') {
        out = await coordForDevice(req, '/api/disconnect', {});
        const device = deviceHashOf(req);
        if (device) deviceNode.delete(device);
      } else {
        out = await nodeDisconnect(req);
      }
      return json(res, out.status, out.body);
    }
    if (route === '/api/usage' && req.method === 'GET') {
      const out = CONFIG.mode === 'coordinator'
        ? await coordForDevice(req, '/api/usage', null)
        : await nodeUsage(req);
      return json(res, out.status, out.body);
    }
    return json(res, 404, { ok: false, error: 'unknown endpoint' });
  } catch (e) {
    return json(res, 400, { ok: false, error: e.message });
  }
}

/* ------------------------------------------------------------------ *
 * Housekeeping
 * ------------------------------------------------------------------ */
async function sweep() {
  const ts = now();
  for (const [device, peer] of peers.entries()) {
    if (peer.expiresAt && peer.expiresAt < ts) {
      try { await wgRemovePeer(peer.publicKey); } catch (e) { /* ignore */ }
      peers.delete(device);
      samples.delete(device);
    }
  }
  saveState();
  if (buckets.size > 5000) buckets.clear();
  if (deviceNode.size > 20000) deviceNode.clear();
}

/* ------------------------------------------------------------------ *
 * Boot
 * ------------------------------------------------------------------ */
function boot() {
  loadState();
  loadNodes();

  const server = http.createServer((req, res) => {
    handle(req, res).catch((e) => {
      console.error('[error]', e.message);
      if (!res.headersSent) json(res, 500, { ok: false, error: 'internal error' });
    });
  });

  server.listen(CONFIG.port, CONFIG.host, () => {
    console.log('Lia VPN agent v' + VERSION + ' · mode=' + CONFIG.mode);
    console.log('listening on http://' + CONFIG.host + ':' + CONFIG.port);
    console.log('iface=' + CONFIG.iface + ' subnet=' + CONFIG.subnet + ' dryRun=' + CONFIG.dryRun +
                ' auth=' + (CONFIG.token ? 'token' : 'off'));
    console.log('nodes=' + nodes.map((n) => n.id).join(','));
    console.log('privacy: no access log, minimal peer metadata, TTL ' + Math.round(CONFIG.peerTtlMs / 3600000) + 'h');
  });

  setInterval(sweep, 10 * 60 * 1000).unref();

  const shutdown = () => {
    console.log('shutting down');
    saveState();
    server.close(() => process.exit(0));
  };
  process.on('SIGINT', shutdown);
  process.on('SIGTERM', shutdown);
}

if (require.main === module) boot();

module.exports = { newKeypair, parseSubnet, ipForIndex, nodeClientConfig };
