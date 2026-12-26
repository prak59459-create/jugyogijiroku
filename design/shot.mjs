// 使い方: node shot.mjs <ページ> <出す画像> [幅] [高さ] [倍率] [待つミリ秒] [#後ろ]
import { createRequire } from 'module'; import http from 'http'; import fs from 'fs'; import path from 'path';
const require = createRequire(import.meta.url); const { chromium } = require('/opt/node-tools/node_modules/playwright');
const [, , page, out, w = 1180, h = 820, k = 1, wait = 300] = process.argv;
const root = process.env.ROOT ?? path.dirname(new URL(import.meta.url).pathname);
const types = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.png': 'image/png', '.ttf': 'font/ttf', '.css': 'text/css', '.json': 'application/json' };
const server = http.createServer((q, r) => { const u = decodeURIComponent(q.url.split('?')[0]), f = u.startsWith('/fonts/') ? path.join(process.env.FONTS ?? root, path.basename(u)) : u.startsWith('/try/') ? path.join(process.env.TRY ?? root, path.basename(u)) : path.join(root, u); fs.readFile(f, (e, b) => { if (e) { r.writeHead(404); return r.end(); } r.writeHead(200, { 'content-type': types[path.extname(f)] ?? 'application/octet-stream' }); r.end(b); }); }).listen(0);
await new Promise((d) => server.on('listening', d));
const browser = await chromium.launch(); const tab = await browser.newPage({ viewport: { width: +w, height: +h }, deviceScaleFactor: +k });
tab.on('console', (m) => console.log(m.text())); let broken = null; const fail = new Promise((d) => (broken = d));
tab.on('pageerror', (e) => { console.log('エラー', e.message, e.stack?.split('\n')[1] ?? ''); broken(); });
await tab.goto(`http://localhost:${server.address().port}/${page}`); await Promise.race([tab.waitForFunction('window.ready === true', null, { timeout: 20000 }).catch(() => console.log('ready にならない')), fail]); await tab.waitForTimeout(+wait);
await tab.screenshot({ path: out }); await browser.close(); server.close();
