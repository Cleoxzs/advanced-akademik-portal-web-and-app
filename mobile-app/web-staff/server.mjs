import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const rootDir = path.resolve(__dirname, '..');

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.gif': 'image/gif',
  '.svg': 'image/svg+xml',
};

const server = http.createServer(async (req, res) => {
  const urlPath = (req.url || '/').split('?')[0];
  if (urlPath === '/api/scan-log' && req.method === 'POST') {
    let body = '';
    req.on('data', (chunk) => {
      if (body.length < 2048) body += chunk;
    });
    req.on('end', () => {
      if (body.trim()) console.log(`[scan-log ${new Date().toISOString()}] ${body.trim()}`);
      res.writeHead(204, { 'Cache-Control': 'no-store' });
      res.end();
    });
    return;
  }
  if (urlPath === '/api/server-time') {
    try {
      const upstream = await fetch('https://rmdgqiyysumitteomhye.supabase.co/rest/v1/school_settings?select=id', {
        method: 'HEAD',
      });
      const dateHeader = upstream.headers.get('date');
      const serverUtcMs = dateHeader ? Date.parse(dateHeader) + 500 : Date.now();
      res.writeHead(200, {
        'Content-Type': 'application/json; charset=utf-8',
        'Cache-Control': 'no-store',
      });
      res.end(JSON.stringify({ serverUtcMs }));
    } catch (_) {
      res.writeHead(200, {
        'Content-Type': 'application/json; charset=utf-8',
        'Cache-Control': 'no-store',
      });
      res.end(JSON.stringify({ serverUtcMs: Date.now() }));
    }
    return;
  }
  let filePath;
  if (urlPath === '/' || urlPath === '/index.html') {
    filePath = path.join(__dirname, 'index.html');
  } else if (urlPath.startsWith('/icon-app/')) {
    filePath = path.join(rootDir, decodeURIComponent(urlPath));
  } else {
    filePath = path.join(__dirname, decodeURIComponent(urlPath));
  }

  if (!filePath.startsWith(rootDir) || !fs.existsSync(filePath) || fs.statSync(filePath).isDirectory()) {
    res.writeHead(404);
    res.end('Not Found');
    return;
  }

  const ext = path.extname(filePath).toLowerCase();
  res.writeHead(200, {
    'Content-Type': MIME[ext] || 'application/octet-stream',
    'Cache-Control': 'no-store',
  });
  fs.createReadStream(filePath).pipe(res);
});

server.listen(8765, '0.0.0.0', () => {
  console.log('Web Admin & Layar QR berjalan di http://127.0.0.1:8765');
  try {
    const nets = os.networkInterfaces();
    Object.values(nets).flat().forEach((iface) => {
      if (iface && iface.family === 'IPv4' && !iface.internal) {
        console.log(`Akses LAN multi-gerbang: http://${iface.address}:8765`);
      }
    });
  } catch (_) {}
});
