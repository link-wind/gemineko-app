import crypto from 'node:crypto';
import dns from 'node:dns/promises';
import http from 'node:http';
import https from 'node:https';
import net from 'node:net';

const PORT = Number(process.env.PORT || 8787);
const HOST = process.env.BIND_HOST || '0.0.0.0';
const RELAY_TOKEN = (process.env.RELAY_TOKEN || '').trim();
const UPSTREAM_TIMEOUT_MS = Number(process.env.UPSTREAM_TIMEOUT_MS || 25000);
const ALLOWED_PORTS = new Set(
  (process.env.ALLOWED_PORTS || '80,443')
    .split(',')
    .map((s) => Number(s.trim()))
    .filter((n) => Number.isInteger(n) && n > 0 && n <= 65535),
);

if (!RELAY_TOKEN) {
  console.error(
    '[gemineko-relay] 拒绝启动：必须设置环境变量 RELAY_TOKEN 防止开放代理滥用。',
  );
  process.exit(1);
}

const TOKEN_BUF = Buffer.from(RELAY_TOKEN, 'utf8');

const HOP_BY_HOP_HEADERS = new Set([
  'connection',
  'keep-alive',
  'proxy-authenticate',
  'proxy-authorization',
  'te',
  'trailers',
  'transfer-encoding',
  'upgrade',
  'host',
  'x-forwarded-for',
  'x-forwarded-host',
  'x-forwarded-proto',
  'x-real-ip',
  'cf-connecting-ip',
  'cf-ipcountry',
  'cf-ray',
  'cf-visitor',
]);

function verifyToken(req) {
  const raw = req.headers['x-relay-token'];
  const provided = typeof raw === 'string' ? raw.trim() : '';
  if (!provided) return false;
  const providedBuf = Buffer.from(provided, 'utf8');
  if (providedBuf.length !== TOKEN_BUF.length) return false;
  return crypto.timingSafeEqual(providedBuf, TOKEN_BUF);
}

function isPrivateIpv4(ip) {
  const parts = ip.split('.').map(Number);
  if (parts.length !== 4 || parts.some((n) => !Number.isInteger(n) || n < 0 || n > 255)) {
    return true;
  }
  const [a, b] = parts;
  if (a === 0 || a === 10 || a === 127) return true;
  if (a === 100 && b >= 64 && b <= 127) return true; // CGNAT 100.64.0.0/10
  if (a === 169 && b === 254) return true; // Link-local / cloud metadata
  if (a === 172 && b >= 16 && b <= 31) return true;
  if (a === 192 && b === 168) return true;
  if (a === 192 && b === 0 && (parts[2] === 0 || parts[2] === 2)) return true;
  if (a === 198 && (b === 18 || b === 19)) return true;
  if (a >= 224) return true; // Multicast & reserved
  return false;
}

function isPrivateIp(address) {
  const ip = address.toLowerCase();
  const ver = net.isIP(ip);
  if (ver === 4) return isPrivateIpv4(ip);
  if (ver !== 6) return true;

  if (ip === '::' || ip === '::1') return true;
  if (ip.startsWith('::ffff:')) {
    const mapped = ip.slice('::ffff:'.length);
    if (net.isIP(mapped) === 4) return isPrivateIpv4(mapped);
    return true;
  }
  if (ip.startsWith('fc') || ip.startsWith('fd')) return true; // ULA fc00::/7
  if (ip.startsWith('fe8') || ip.startsWith('fe9') || ip.startsWith('fea') || ip.startsWith('feb')) {
    return true; // Link-local fe80::/10
  }
  if (ip.startsWith('ff')) return true; // Multicast
  return false;
}

async function resolveSafeTarget(hostname) {
  const cleanHost = hostname.replace(/^\[|\]$/g, '');
  if (net.isIP(cleanHost)) {
    if (isPrivateIp(cleanHost)) {
      throw new Error('blocked_private_ip');
    }
    return { address: cleanHost, family: net.isIP(cleanHost) };
  }
  const records = await dns.lookup(cleanHost, { all: true, verbatim: true });
  if (!records.length) {
    throw new Error('dns_empty');
  }
  for (const rec of records) {
    if (isPrivateIp(rec.address)) {
      throw new Error('blocked_private_ip');
    }
  }
  const ipv4 = records.find((r) => r.family === 4);
  return ipv4 || records[0];
}

function sendJson(res, statusCode, body, extraHeaders = {}) {
  const payload = JSON.stringify(body);
  res.writeHead(statusCode, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(payload),
    'Cache-Control': 'no-store',
    ...extraHeaders,
  });
  res.end(payload);
}

const server = http.createServer(async (req, res) => {
  try {
    const reqUrl = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);
    const pathname = reqUrl.pathname.replace(/\/+$/, '') || '/';

    if (pathname === '/health' || pathname.endsWith('/health')) {
      if (!verifyToken(req)) {
        return sendJson(res, 401, { ok: false, error: 'unauthorized' }, { 'X-Relay-Error': 'auth' });
      }
      return sendJson(res, 200, { ok: true, service: 'gemineko-relay' });
    }

    if (pathname !== '/proxy' && !pathname.endsWith('/proxy')) {
      return sendJson(res, 404, { ok: false, error: 'not_found' });
    }

    if (!verifyToken(req)) {
      return sendJson(res, 401, { ok: false, error: 'unauthorized' }, { 'X-Relay-Error': 'auth' });
    }

    const rawTarget = (reqUrl.searchParams.get('url') || '').trim();
    if (!rawTarget) {
      return sendJson(res, 400, { ok: false, error: 'missing_url' });
    }

    let target;
    try {
      target = new URL(rawTarget);
    } catch {
      return sendJson(res, 400, { ok: false, error: 'invalid_url' });
    }

    if (
      (target.protocol !== 'http:' && target.protocol !== 'https:') ||
      !target.hostname ||
      target.username ||
      target.password
    ) {
      return sendJson(res, 403, { ok: false, error: 'forbidden_url' }, { 'X-Relay-Error': 'forbidden_target' });
    }

    const targetPort = target.port
      ? Number(target.port)
      : target.protocol === 'https:'
        ? 443
        : 80;
    if (!ALLOWED_PORTS.has(targetPort)) {
      return sendJson(res, 403, { ok: false, error: 'forbidden_port' }, { 'X-Relay-Error': 'forbidden_target' });
    }

    let resolved;
    try {
      resolved = await resolveSafeTarget(target.hostname);
    } catch (err) {
      if (err && err.message === 'blocked_private_ip') {
        return sendJson(
          res,
          403,
          { ok: false, error: 'forbidden_private_address' },
          { 'X-Relay-Error': 'forbidden_target' },
        );
      }
      return sendJson(res, 502, { ok: false, error: 'dns_failed' });
    }

    const upstreamHeaders = {};
    for (const [key, value] of Object.entries(req.headers)) {
      const lower = key.toLowerCase();
      if (HOP_BY_HOP_HEADERS.has(lower) || lower.startsWith('x-relay-')) {
        continue;
      }
      if (value !== undefined) {
        upstreamHeaders[key] = value;
      }
    }
    const relayReferer = req.headers['x-relay-referer'];
    if (typeof relayReferer === 'string' && relayReferer.trim()) {
      upstreamHeaders.referer = relayReferer.trim();
    }
    upstreamHeaders.host = target.host;

    const transport = target.protocol === 'https:' ? https : http;
    const upstreamReq = transport.request(
      {
        protocol: target.protocol,
        hostname: target.hostname,
        port: targetPort,
        path: `${target.pathname}${target.search}`,
        method: req.method || 'GET',
        headers: upstreamHeaders,
        servername: target.protocol === 'https:' ? target.hostname : undefined,
        lookup: (_hostname, _opts, cb) => cb(null, resolved.address, resolved.family),
        timeout: UPSTREAM_TIMEOUT_MS,
      },
      (upstreamRes) => {
        const outHeaders = {};
        for (const [key, value] of Object.entries(upstreamRes.headers)) {
          const lower = key.toLowerCase();
          if (HOP_BY_HOP_HEADERS.has(lower) || lower === 'set-cookie') {
            continue;
          }
          if (value !== undefined) {
            outHeaders[key] = value;
          }
        }
        res.writeHead(upstreamRes.statusCode || 502, outHeaders);
        upstreamRes.pipe(res);
      },
    );

    upstreamReq.on('timeout', () => {
      upstreamReq.destroy(new Error('upstream_timeout'));
    });

    upstreamReq.on('error', () => {
      if (!res.headersSent) {
        sendJson(res, 502, { ok: false, error: 'upstream_failed' });
      } else {
        res.destroy();
      }
    });

    req.on('aborted', () => upstreamReq.destroy());
    res.on('close', () => {
      if (!res.writableEnded) upstreamReq.destroy();
    });

    if (req.method === 'GET' || req.method === 'HEAD') {
      upstreamReq.end();
    } else {
      req.pipe(upstreamReq);
    }
  } catch {
    if (!res.headersSent) {
      sendJson(res, 500, { ok: false, error: 'internal_error' });
    }
  }
});

server.listen(PORT, HOST, () => {
  console.log(`[gemineko-relay] listening on http://${HOST}:${PORT}`);
});
