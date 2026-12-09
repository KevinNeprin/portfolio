'use strict';

const http = require('http');
const fs = require('fs');
const path = require('path');
const { exec } = require('child_process');

const { collectSnapshot } = require('./src/metrics');
const { buildRecommendations } = require('./src/recommendations');
const { terminateProcess } = require('./src/actions');

const HOST = '127.0.0.1';
const PORT = Number(process.env.PORT) || 4317;
const PUBLIC_DIR = path.join(__dirname, 'public');

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.ico': 'image/x-icon',
};

function sendJSON(res, status, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
  });
  res.end(body);
}

async function handleApi(req, res) {
  if (req.method === 'GET' && req.url === '/api/snapshot') {
    const snapshot = await collectSnapshot();
    snapshot.recommendations = buildRecommendations(snapshot);
    return sendJSON(res, 200, snapshot);
  }

  const killMatch = req.url.match(/^\/api\/process\/(\d+)\/terminate$/);
  if (req.method === 'POST' && killMatch) {
    try {
      const result = await terminateProcess(Number(killMatch[1]));
      return sendJSON(res, 200, result);
    } catch (err) {
      return sendJSON(res, err.status || 500, { error: err.message });
    }
  }

  return sendJSON(res, 404, { error: 'Не найдено' });
}

function serveStatic(req, res) {
  let pathname = '/';
  try {
    pathname = decodeURIComponent(new URL(req.url, 'http://localhost').pathname);
  } catch {
    pathname = '/';
  }
  if (pathname === '/') pathname = '/index.html';

  const filePath = path.join(PUBLIC_DIR, path.normalize(pathname));
  if (!filePath.startsWith(PUBLIC_DIR)) {
    res.writeHead(403);
    res.end('Forbidden');
    return;
  }

  fs.readFile(filePath, (err, data) => {
    if (err) {
      res.writeHead(404);
      res.end('Not found');
      return;
    }
    res.writeHead(200, {
      'Content-Type': MIME[path.extname(filePath)] || 'application/octet-stream',
      'Cache-Control': 'no-cache',
    });
    res.end(data);
  });
}

const server = http.createServer((req, res) => {
  if (req.url.startsWith('/api/')) {
    handleApi(req, res).catch((err) => sendJSON(res, 500, { error: String(err) }));
  } else {
    serveStatic(req, res);
  }
});

server.listen(PORT, HOST, () => {
  const url = `http://${HOST}:${PORT}`;
  console.log(`\n  helpmac запущен: ${url}\n`);
  console.log('  Автоматический мониторинг работает в браузере. Ctrl+C — остановить.\n');
  if (process.env.OPEN_BROWSER !== '0') {
    exec(`open "${url}"`);
  }
});
