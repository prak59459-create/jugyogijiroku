import { z } from 'zod';
import { network } from './auth';
import type { Env } from './env';
import { DATE } from './model';

/** アプリが知らない機能を使おうとした時に、サーバーが古いと分かるようにする。 */
export const SERVER_VERSION = 2;

const TABLES = [
  `CREATE TABLE IF NOT EXISTS shares (
    id TEXT PRIMARY KEY, title TEXT NOT NULL, body TEXT NOT NULL, salt TEXT NOT NULL, hash TEXT NOT NULL,
    created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL)`,
  `CREATE TABLE IF NOT EXISTS transcripts (
    id TEXT PRIMARY KEY, date TEXT NOT NULL, subject TEXT NOT NULL, text TEXT NOT NULL, updated_at INTEGER NOT NULL)`,
  `CREATE TABLE IF NOT EXISTS profile (name TEXT PRIMARY KEY, data TEXT NOT NULL, updated_at INTEGER NOT NULL)`,
  `CREATE TABLE IF NOT EXISTS inbox (id TEXT PRIMARY KEY, kind TEXT NOT NULL, data TEXT NOT NULL, created_at INTEGER NOT NULL)`,
  `CREATE TABLE IF NOT EXISTS ai_edits (id TEXT NOT NULL, version INTEGER NOT NULL, PRIMARY KEY (id, version))`,
];

let ready = false;

/** 前の版のサーバーから更新した時も、足りない表を作る。 */
export async function ensureTables(env: Env): Promise<void> {
  if (ready) return;
  await env.DB.batch(TABLES.map((sql) => env.DB.prepare(sql)));
  ready = true;
}

const hex = (bytes: Uint8Array) => [...bytes].map((b) => b.toString(16).padStart(2, '0')).join('');
const randomId = () => hex(crypto.getRandomValues(new Uint8Array(16)));

/**
 * 無料の枠では、1 回の通信で CPU を 10 ミリ秒しか使えない。公開したサーバーで測ると、2 万回でも超える時があった。
 * 回数を変えると、前に作ったページのパスワードが合わなくなる。
 */
const ITERATIONS = 5_000;

async function hashPassword(password: string, salt: string): Promise<string> {
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(password), 'PBKDF2', false, ['deriveBits']);
  const bits = await crypto.subtle.deriveBits(
    { name: 'PBKDF2', hash: 'SHA-256', salt: new TextEncoder().encode(salt), iterations: ITERATIONS },
    key,
    256,
  );
  return hex(new Uint8Array(bits));
}

// MARK: クラスに見せるページ

export const ShareInput = z.object({
  title: z.string().min(1).max(200),
  body: z.string().min(1).max(200_000),
  password: z.string().min(4).max(100),
  days: z.number().int().min(1).max(365).default(14),
});

export async function createShare(env: Env, input: z.infer<typeof ShareInput>) {
  await ensureTables(env);
  const id = randomId();
  const salt = randomId();
  const now = Date.now();
  const expiresAt = now + input.days * 86_400_000;
  await env.DB.prepare('INSERT INTO shares (id, title, body, salt, hash, created_at, expires_at) VALUES (?, ?, ?, ?, ?, ?, ?)')
    .bind(id, input.title, input.body, salt, await hashPassword(input.password, salt), now, expiresAt)
    .run();
  return { id, path: `/s/${id}`, expiresAt };
}

export async function listShares(env: Env) {
  await ensureTables(env);
  await env.DB.prepare('DELETE FROM shares WHERE expires_at < ?').bind(Date.now()).run();
  const { results } = await env.DB.prepare(
    'SELECT id, title, created_at AS createdAt, expires_at AS expiresAt FROM shares ORDER BY created_at DESC',
  ).all();
  return results;
}

export async function deleteShare(env: Env, id: string) {
  await ensureTables(env);
  await env.DB.prepare('DELETE FROM shares WHERE id = ?').bind(id).run();
}

interface ShareRow {
  id: string;
  title: string;
  body: string;
  salt: string;
  hash: string;
  expires_at: number;
}

const WINDOW_MS = 15 * 60 * 1000;
/** 学校の Wi-Fi では、クラスの全員が同じ IP に見える。打ち間違いが重なっても止まらないようにする。 */
const MAX_SHARE_ATTEMPTS = 20;

/** /s/:id。パスワードを入れた人にだけ、議事録を見せる。 */
export async function sharePage(request: Request, env: Env): Promise<Response> {
  const id = new URL(request.url).pathname.slice('/s/'.length);
  if (!/^[0-9a-f]{32}$/.test(id)) return page(404, '見つかりません', '<p>このページはありません。</p>');
  await ensureTables(env);
  const row = await env.DB.prepare('SELECT * FROM shares WHERE id = ?').bind(id).first<ShareRow>();
  if (!row || row.expires_at < Date.now()) return page(404, '見つかりません', '<p>このページはないか、期限が切れました。</p>');
  if (request.method === 'GET') return page(200, row.title, form(''));
  if (request.method !== 'POST') return new Response('method not allowed', { status: 405 });

  const text = await request.text();
  if (text.length > 1000) return page(413, row.title, form('長すぎます。'));
  const password = new URLSearchParams(text).get('password') ?? '';
  const ip = `share:${network(request.headers.get('CF-Connecting-IP') ?? 'unknown')}`;
  const now = Date.now();
  const [, added, counted] = await env.DB.batch<{ n: number }>([
    env.DB.prepare('DELETE FROM auth_attempts WHERE at < ?').bind(now - WINDOW_MS),
    env.DB.prepare('INSERT INTO auth_attempts (ip, at) VALUES (?, ?)').bind(ip, now),
    env.DB.prepare('SELECT COUNT(*) AS n FROM auth_attempts WHERE ip = ?').bind(ip),
  ]);
  if (counted.results[0].n > MAX_SHARE_ATTEMPTS) return page(429, row.title, form('失敗が続いたため、15分ほど待ってください。'));
  if ((await hashPassword(password, row.salt)) !== row.hash) return page(401, row.title, form('パスワードが違います。'));
  // 正しく入れた人の分は、失敗に数えない
  await env.DB.prepare('DELETE FROM auth_attempts WHERE rowid = ?').bind(added.meta.last_row_id).run();
  return page(200, row.title, `<article>${renderMarkdown(row.body)}</article>`);
}

const form = (message: string) => `
<form method="post">
  <p>見るには、もらったパスワードを入れてください。</p>
  ${message ? `<p class="error">${escape(message)}</p>` : ''}
  <input type="password" name="password" autocomplete="current-password" required autofocus>
  <button type="submit">見る</button>
</form>`;

function page(status: number, title: string, body: string): Response {
  const html = `<!doctype html>
<html lang="ja"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex, nofollow">
<title>${escape(title)}</title>
<style>
:root { color-scheme: light dark; --ink: #222; --paper: #fdfcf7; --line: #c9dbef; --margin: #ec9aa5; }
@media (prefers-color-scheme: dark) { :root { --ink: #e6e6e6; --paper: #1c1c1e; --line: #2c3d52; --margin: #7a3a44; } }
body { margin: 0; background: var(--paper); color: var(--ink); font: 17px/1.8 -apple-system, "Hiragino Sans", sans-serif; }
main { max-width: 760px; margin: 0 auto; padding: 24px 20px 48px 56px; border-left: 2px solid var(--margin);
  background-image: linear-gradient(transparent calc(1.8em - 1px), var(--line) 1px); background-size: 100% 1.8em; }
h1 { font-size: 1.5em; line-height: 1.4; } h2 { font-size: 1.2em; margin-top: 1.6em; } h3, h4 { font-size: 1.05em; }
table { border-collapse: collapse; margin: 1em 0; } td, th { border: 1px solid var(--line); padding: 4px 10px; }
.error { color: #d33; } input, button { font: inherit; padding: 8px 12px; }
</style></head>
<body><main><h1>${escape(title)}</h1>${body}</main></body></html>`;
  return new Response(html, {
    status,
    headers: {
      'Content-Type': 'text/html; charset=utf-8',
      'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'",
      'X-Robots-Tag': 'noindex, nofollow',
      'Referrer-Policy': 'no-referrer',
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
    },
  });
}

const ESCAPES: Record<string, string> = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
export const escape = (text: string) => text.replace(/[&<>"']/g, (c) => ESCAPES[c]);
const inline = (text: string) => escape(text).replace(/\*\*(.+?)\*\*/g, '<strong>$1</strong>');

/** 議事録の Markdown を HTML にする。文字はすべて逃がす。 */
export function renderMarkdown(markdown: string): string {
  const out: string[] = [];
  let list: 'ul' | 'ol' | null = null;
  let table: string[][] = [];
  const open = (kind: 'ul' | 'ol') => {
    if (list === kind) return;
    close();
    out.push(`<${kind}>`);
    list = kind;
  };
  const close = () => {
    if (list) out.push(`</${list}>`);
    list = null;
  };
  const flush = () => {
    if (!table.length) return;
    const [head, ...rows] = table;
    out.push(
      `<table><tr>${head.map((c) => `<th>${inline(c)}</th>`).join('')}</tr>` +
        rows.map((r) => `<tr>${r.map((c) => `<td>${inline(c)}</td>`).join('')}</tr>`).join('') +
        '</table>',
    );
    table = [];
  };
  for (const raw of markdown.split('\n')) {
    const line = raw.trim();
    if (/^\|.*\|$/.test(line) && line.length >= 3) {
      close();
      const cells = line.slice(1, -1).split('|').map((c) => c.trim());
      if (!cells.every((c) => /^:?-+:?$/.test(c))) table.push(cells);
      continue;
    }
    flush();
    if (!line) {
      close();
      continue;
    }
    let m: RegExpMatchArray | null;
    if ((m = line.match(/^(#{1,4})\s+(.*)$/))) {
      close();
      const level = Math.min(m[1].length + 1, 4);
      out.push(`<h${level}>${inline(m[2])}</h${level}>`);
    } else if ((m = line.match(/^[-*]\s*\[([ xX])\]\s*(.*)$/))) {
      open('ul');
      out.push(`<li>${m[1] === ' ' ? '☐' : '☑'} ${inline(m[2])}</li>`);
    } else if ((m = line.match(/^(?:[-*]\s+|・\s*)(.*)$/))) {
      open('ul');
      out.push(`<li>${inline(m[1])}</li>`);
    } else if ((m = line.match(/^\d+[.)]\s+(.*)$/))) {
      open('ol');
      out.push(`<li>${inline(m[1])}</li>`);
    } else {
      close();
      out.push(`<p>${inline(line)}</p>`);
    }
  }
  close();
  flush();
  return out.join('\n');
}

// MARK: 文字起こし

export const TranscriptInput = z.object({
  date: DATE,
  subject: z.string().max(50),
  text: z.string().max(600_000),
});

export async function saveTranscript(env: Env, id: string, input: z.infer<typeof TranscriptInput>) {
  await ensureTables(env);
  await env.DB.prepare(
    `INSERT INTO transcripts (id, date, subject, text, updated_at) VALUES (?, ?, ?, ?, ?)
     ON CONFLICT (id) DO UPDATE SET date = excluded.date, subject = excluded.subject, text = excluded.text, updated_at = excluded.updated_at`,
  )
    .bind(id, input.date, input.subject, input.text, Date.now())
    .run();
}

export async function deleteTranscript(env: Env, id: string) {
  await ensureTables(env);
  await env.DB.prepare('DELETE FROM transcripts WHERE id = ?').bind(id).run();
}

export async function getTranscript(env: Env, id: string) {
  await ensureTables(env);
  return env.DB.prepare('SELECT id, date, subject, text FROM transcripts WHERE id = ?')
    .bind(id)
    .first<{ id: string; date: string; subject: string; text: string }>();
}

export async function searchTranscripts(env: Env, query: string, limit: number) {
  await ensureTables(env);
  // 全文を受け取ると無料の枠の CPU を使い切るので、前後の文だけを取り出す
  const { results } = await env.DB.prepare(
    `SELECT id, date, subject, substr(text, max(place - 60, 1), place + ?2 - max(place - 60, 1)) AS snippet
     FROM (SELECT id, date, subject, text, instr(lower(text), lower(?1)) AS place FROM transcripts)
     WHERE place > 0 ORDER BY date DESC LIMIT ?3`,
  )
    .bind(query, [...query].length + 120, limit)
    .all<{ id: string; date: string; subject: string; snippet: string }>();
  return results;
}

// MARK: 時間割と辞書（アプリが送ったものを AI が読む）

export const ProfileInput = z.object({
  timetable: z.unknown().optional(),
  glossary: z.unknown().optional(),
});

export async function saveProfile(env: Env, input: z.infer<typeof ProfileInput>) {
  await ensureTables(env);
  const now = Date.now();
  const writes = Object.entries(input)
    .filter(([, value]) => value !== undefined)
    .map(([name, value]) =>
      env.DB.prepare(
        'INSERT INTO profile (name, data, updated_at) VALUES (?, ?, ?) ON CONFLICT (name) DO UPDATE SET data = excluded.data, updated_at = excluded.updated_at',
      ).bind(name, JSON.stringify(value), now),
    );
  if (writes.length) await env.DB.batch(writes);
}

export async function getProfile(env: Env, name: 'timetable' | 'glossary'): Promise<unknown> {
  await ensureTables(env);
  const row = await env.DB.prepare('SELECT data FROM profile WHERE name = ?').bind(name).first<{ data: string }>();
  return row ? JSON.parse(row.data) : null;
}

// MARK: AI からアプリへの届け物（カード、時間割の変更、辞書の言葉）

export type InboxKind = 'cards' | 'timetable' | 'glossary';

export async function addToInbox(env: Env, kind: InboxKind, data: unknown) {
  await ensureTables(env);
  const id = randomId();
  await env.DB.prepare('INSERT INTO inbox (id, kind, data, created_at) VALUES (?, ?, ?, ?)')
    .bind(id, kind, JSON.stringify(data), Date.now())
    .run();
  return id;
}

export async function listInbox(env: Env) {
  await ensureTables(env);
  const { results } = await env.DB.prepare('SELECT id, kind, data, created_at AS createdAt FROM inbox ORDER BY created_at').all<{
    id: string;
    kind: InboxKind;
    data: string;
    createdAt: number;
  }>();
  return results.map((r) => ({ ...r, data: JSON.parse(r.data) }));
}

export async function removeFromInbox(env: Env, id: string) {
  await ensureTables(env);
  await env.DB.prepare('DELETE FROM inbox WHERE id = ?').bind(id).run();
}

// MARK: AI が直した記録

export async function markAIEdit(env: Env, id: string, version: number) {
  await ensureTables(env);
  await env.DB.prepare('INSERT OR IGNORE INTO ai_edits (id, version) VALUES (?, ?)').bind(id, version).run();
}
