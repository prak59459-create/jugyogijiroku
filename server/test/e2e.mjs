// wrangler dev を起動し、OAuth・MCP・同期を通しで確認する。
import { spawn, execFileSync } from 'node:child_process';
import { createHash, randomBytes } from 'node:crypto';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';

const PORT = 8799;
const BASE = `http://127.0.0.1:${PORT}`;
const PASSWORD = 'test-password-1234';
const REDIRECT = 'https://client.example/callback';
const state = mkdtempSync(join(tmpdir(), 'minutes-'));
let server;
let log = '';

before(async () => {
  execFileSync('npx', ['wrangler', 'd1', 'execute', 'DB', '--local', '--persist-to', state, '--file=schema.sql'], { stdio: 'ignore' });
  server = spawn(
    'npx',
    ['wrangler', 'dev', '--port', String(PORT), '--persist-to', state, '--var', `OWNER_PASSWORD:${PASSWORD}`],
    { detached: true },
  );
  server.stdout.on('data', (d) => (log += d));
  server.stderr.on('data', (d) => (log += d));
  for (let i = 0; i < 120; i++) {
    try {
      await fetch(BASE);
      return;
    } catch {
      await new Promise((r) => setTimeout(r, 500));
    }
  }
  throw new Error(`wrangler dev did not start\n${log}`);
});

after(() => {
  process.kill(-server.pid);
  rmSync(state, { recursive: true, force: true });
});

const json = (method, body, token) => ({
  method,
  headers: { 'Content-Type': 'application/json', ...(token && { Authorization: `Bearer ${token}` }) },
  body: body && JSON.stringify(body),
});

async function connect(scopes, password = PASSWORD) {
  const client = await (
    await fetch(`${BASE}/register`, json('POST', { client_name: 'Test <AI>', redirect_uris: [REDIRECT], token_endpoint_auth_method: 'none' }))
  ).json();
  const verifier = randomBytes(32).toString('base64url');
  const query = new URLSearchParams({
    response_type: 'code',
    client_id: client.client_id,
    redirect_uri: REDIRECT,
    state: 's',
    scope: 'minutes:read minutes:write',
    code_challenge: createHash('sha256').update(verifier).digest('base64url'),
    code_challenge_method: 'S256',
    resource: `${BASE}/mcp`,
  });
  const page = await fetch(`${BASE}/authorize?${query}`);
  const html = await page.text();
  assert.equal(page.status, 200, html);
  assert.ok(html.includes('Test &#60;AI&#62;'), 'client name must be escaped');
  const form = new URLSearchParams({ handle: html.match(/name="handle" value="([^"]+)"/)[1], decision: 'approve', password });
  for (const s of scopes) form.append('scope', s);
  const approved = await fetch(`${BASE}/authorize?${query}`, {
    method: 'POST',
    redirect: 'manual',
    headers: { Cookie: page.headers.getSetCookie().map((c) => c.split(';')[0]).join('; '), Origin: BASE },
    body: form,
  });
  if (approved.status !== 302) return { status: approved.status };
  const code = new URL(approved.headers.get('location')).searchParams.get('code');
  const token = await fetch(`${BASE}/token`, {
    method: 'POST',
    body: new URLSearchParams({
      grant_type: 'authorization_code',
      code,
      client_id: client.client_id,
      redirect_uri: REDIRECT,
      code_verifier: verifier,
      resource: `${BASE}/mcp`,
    }),
  });
  const body = await token.json();
  assert.equal(token.status, 200, JSON.stringify(body));
  return { status: 200, token: body.access_token };
}

async function rpc(token, method, params) {
  const response = await fetch(`${BASE}/mcp`, {
    ...json('POST', { jsonrpc: '2.0', id: 1, method, params }, token),
    headers: {
      'Content-Type': 'application/json',
      Accept: 'application/json, text/event-stream',
      'MCP-Protocol-Version': '2025-06-18',
      Authorization: `Bearer ${token}`,
    },
  });
  const text = await response.text();
  assert.equal(response.status, 200, text);
  const data = text.startsWith('{') ? text : text.split('\n').find((l) => l.startsWith('data:')).slice(5);
  return JSON.parse(data).result;
}

const call = async (token, name, args) => {
  const result = await rpc(token, 'tools/call', { name, arguments: args });
  const text = result.content[0].text;
  return { error: result.isError === true, value: text.startsWith('{') || text.startsWith('[') ? JSON.parse(text) : text };
};

let device;
let ai;
const app = async (method, path, body) => {
  const response = await fetch(`${BASE}/api/${path}`, json(method, body, device));
  return { status: response.status, value: response.status === 204 ? null : await response.json() };
};

test('認証なしは拒否する', async () => {
  assert.equal((await fetch(`${BASE}/mcp`, json('POST', {}))).status, 401);
  assert.equal((await fetch(`${BASE}/api/changes`)).status, 401);
  assert.equal((await fetch(`${BASE}/api/pair`, json('POST', { password: 'x', name: 'iPad' }))).status, 401);
});

test('端末を登録し、AI を接続する', async () => {
  const paired = await (await fetch(`${BASE}/api/pair`, json('POST', { password: PASSWORD, name: 'iPad' }))).json();
  device = paired.token;
  ai = (await connect(['minutes:read', 'minutes:write'])).token;
  const { tools } = await rpc(ai, 'tools/list', {});
  assert.deepEqual(
    tools.map((t) => t.name).sort(),
    [
      'add_glossary_terms', 'add_homework', 'add_study_cards', 'create_minutes', 'get_glossary', 'get_minutes', 'get_timetable',
      'get_transcript', 'list_minutes', 'request_delete_minutes', 'search_minutes', 'search_transcripts', 'update_minutes', 'update_timetable',
    ],
  );
});

test('読み取りだけを許可すると書き込みツールは出ない', async () => {
  const { token } = await connect(['minutes:read']);
  const { tools } = await rpc(token, 'tools/list', {});
  assert.deepEqual(tools.map((t) => t.name).sort(), [
    'get_glossary', 'get_minutes', 'get_timetable', 'get_transcript', 'list_minutes', 'search_minutes', 'search_transcripts',
  ]);
});

const lesson = { date: '2027-04-10', period: 2, subject: '理科', title: '光の性質', body: '反射と屈折を学んだ。' };

test('アプリの保存を AI が読み、編集が同期される', async () => {
  assert.deepEqual((await app('PUT', 'minutes/m1', { baseVersion: 0, data: lesson })).value, { id: 'm1', version: 1, conflict: false });
  assert.equal((await call(ai, 'search_minutes', { query: '屈折' })).value[0].id, 'm1');
  assert.equal((await call(ai, 'list_minutes', { subject: '理科' })).value.length, 1);
  assert.equal((await call(ai, 'update_minutes', { id: 'm1', version: 1, title: '光' })).value.version, 2);
  assert.equal((await call(ai, 'update_minutes', { id: 'm1', version: 1, title: '古い' })).error, true);
  const got = (await call(ai, 'get_minutes', { id: 'm1' })).value;
  assert.equal(got.title, '光');
  assert.equal(got.body, lesson.body);
});

test('衝突したら両方を残し、再送しても増えない', async () => {
  const mine = { baseVersion: 1, data: { ...lesson, body: '手で直した本文' } };
  const first = (await app('PUT', 'minutes/m1', mine)).value;
  assert.equal(first.conflict, true);
  assert.deepEqual((await app('PUT', 'minutes/m1', mine)).value, first);
  assert.equal((await call(ai, 'list_minutes', {})).value.length, 2);
  // 保存の応答を失って再送した場合は衝突にしない
  const again = await app('PUT', 'minutes/m2', { baseVersion: 0, data: lesson });
  assert.deepEqual((await app('PUT', 'minutes/m2', { baseVersion: 0, data: lesson })).value, again.value);
});

test('AI の削除はアプリの承認後に実行される', async () => {
  await call(ai, 'request_delete_minutes', { id: 'm1' });
  assert.equal((await call(ai, 'get_minutes', { id: 'm1' })).error, false);
  const pending = (await app('GET', 'changes?since=0')).value.changes.find((c) => c.id === 'm1');
  assert.equal(pending.deleteRequested, true);
  assert.equal((await app('POST', 'minutes/m1/delete-decision', { approve: true, baseVersion: 1 })).status, 409);
  assert.equal((await app('POST', 'minutes/m1/delete-decision', { approve: true, baseVersion: pending.version })).status, 204);
  assert.equal((await call(ai, 'get_minutes', { id: 'm1' })).error, true);
  const gone = (await app('GET', `changes?since=${pending.seq}`)).value.changes.find((c) => c.id === 'm1');
  assert.deepEqual([gone.deleted, gone.data], [true, {}]);
});

test('宿題を追加すると変更に出る', async () => {
  const added = (await call(ai, 'add_homework', { subject: '理科', text: 'ワーク p.10', minutesId: 'm2', due: '2027-04-17' })).value;
  assert.equal((await call(ai, 'get_minutes', { id: 'm2' })).value.homework[0].id, added.id);
  assert.ok((await app('GET', 'changes?since=0')).value.changes.some((c) => c.id === added.id && c.kind === 'homework'));
});

test('不正な入力は 400', async () => {
  assert.equal((await app('PUT', 'minutes/m3', { baseVersion: 0, data: { date: 'x' } })).status, 400);
  assert.equal((await app('GET', 'changes?since=-1')).status, 400);
});

test('サーバーの版は登録なしで分かる', async () => {
  assert.deepEqual(await (await fetch(`${BASE}/api/version`)).json(), { version: 2 });
});

test('AI が直した版には印が付く', async () => {
  await app('PUT', 'minutes/m5', { baseVersion: 0, data: lesson });
  const mine = (await app('GET', 'changes?since=0')).value.changes.find((c) => c.id === 'm5');
  assert.equal(mine.byAI, false);
  await call(ai, 'update_minutes', { id: 'm5', version: 1, body: 'AI が直した本文' });
  const edited = (await app('GET', `changes?since=${mine.seq}`)).value.changes.find((c) => c.id === 'm5');
  assert.deepEqual([edited.byAI, edited.data.body], [true, 'AI が直した本文']);
});

test('文字起こしを AI が読める', async () => {
  const text = '[00:00] 今日は光の屈折です。\n' + '[00:10] 入射角と屈折角。\n'.repeat(30);
  assert.equal((await app('PUT', 'transcripts/m5', { date: '2027-04-10', subject: '理科', text })).status, 204);
  const first = (await call(ai, 'get_transcript', { id: 'm5', limit: 100 })).value;
  assert.deepEqual([first.length, first.text, first.hasMore], [text.length, text.slice(0, 100), true]);
  const rest = (await call(ai, 'get_transcript', { id: 'm5', offset: 100, limit: 50000 })).value;
  assert.equal(first.text + rest.text, text);
  assert.deepEqual((await call(ai, 'search_transcripts', { query: '屈折です' })).value, [
    { id: 'm5', date: '2027-04-10', subject: '理科', snippet: text.slice(0, text.indexOf('屈折です') + 4 + 120) },
  ]);
  const late = '前の話。'.repeat(50) + 'DNAの話です。' + '後の話。'.repeat(50);
  await app('PUT', 'transcripts/m6', { date: '2027-04-11', subject: '理科', text: late });
  const at = late.indexOf('DNA');
  assert.equal((await call(ai, 'search_transcripts', { query: 'dna' })).value[0].snippet, late.slice(at - 60, at + 3 + 120));
  assert.equal((await app('DELETE', 'transcripts/m6')).status, 204);
  assert.equal((await call(ai, 'get_transcript', { id: 'nothing' })).error, true);
  assert.equal((await app('DELETE', 'transcripts/m5')).status, 204);
  assert.equal((await call(ai, 'get_transcript', { id: 'm5' })).error, true);
});

test('AI がカード、時間割、辞書をアプリに届ける', async () => {
  const timetable = { periods: [{ number: 1, start: '08:50', end: '09:40' }], days: { 月: ['国語'] } };
  assert.equal((await app('PUT', 'profile', { timetable, glossary: [{ term: '屈折' }] })).status, 204);
  assert.deepEqual((await call(ai, 'get_timetable', {})).value, timetable);
  assert.deepEqual((await call(ai, 'get_glossary', {})).value, [{ term: '屈折' }]);
  await call(ai, 'add_study_cards', { subject: '理科', minutesId: 'm5', cards: [{ front: '屈折とは', back: '光が曲がること' }] });
  await call(ai, 'update_timetable', { weekday: '月', period: 2, subject: '数学' });
  await call(ai, 'add_glossary_terms', { terms: [{ term: '焦点', reading: 'しょうてん' }] });
  assert.equal((await call(ai, 'update_timetable', { weekday: '日', period: 2, subject: '数学' })).error, true);
  const { value: inbox } = await app('GET', 'inbox');
  assert.deepEqual(inbox.map((i) => i.kind), ['cards', 'timetable', 'glossary']);
  assert.equal(inbox[0].data.cards[0].back, '光が曲がること');
  for (const item of inbox) assert.equal((await app('DELETE', `inbox/${item.id}`)).status, 204);
  assert.deepEqual((await app('GET', 'inbox')).value, []);
});

test('クラスに見せるページはパスワードを入れた人だけが読める', async () => {
  const body = '## 要点\n- 光は**屈折**する\n<script>alert(1)</script>\n| 用語 | 意味 |\n| --- | --- |\n| 焦点 | 集まる点 |';
  const { value: share } = await app('POST', 'shares', { title: '理科 4月10日', body, password: 'class-123' });
  assert.match(share.path, /^\/s\/[0-9a-f]{32}$/);
  const form = await fetch(`${BASE}${share.path}`);
  const formHtml = await form.text();
  assert.equal(form.status, 200);
  assert.ok(!formHtml.includes('屈折') && formHtml.includes('type="password"'));
  assert.match(form.headers.get('content-security-policy'), /default-src 'none'/);
  const post = (password) => fetch(`${BASE}${share.path}`, { method: 'POST', body: new URLSearchParams({ password }) });
  assert.equal((await post('wrong')).status, 401);
  const shown = await post('class-123');
  const html = await shown.text();
  assert.equal(shown.status, 200);
  assert.ok(html.includes('<strong>屈折</strong>') && html.includes('<td>焦点</td>'));
  assert.ok(html.includes('&lt;script&gt;') && !html.includes('<script>'));
  // 同じ Wi-Fi のクラス全員が見ても止まらない。間違いが続くと止まる。
  for (let i = 0; i < 30; i++) assert.equal((await post('class-123')).status, 200);
  const failed = [];
  for (let i = 0; i < 20; i++) failed.push((await post('wrong')).status);
  assert.deepEqual([failed.filter((s) => s === 401).length, failed.at(-1), (await post('class-123')).status], [19, 429, 429]);
  assert.equal((await app('GET', 'shares')).value[0].id, share.id);
  assert.equal((await app('DELETE', `shares/${share.id}`)).status, 204);
  assert.equal((await fetch(`${BASE}${share.path}`)).status, 404);
  assert.equal((await fetch(`${BASE}/s/not-a-page`)).status, 404);
});

test('アプリから AI の接続を解除できる', async () => {
  const { value: grants } = await app('GET', 'grants');
  assert.ok(grants.length >= 2);
  for (const g of grants) assert.equal((await app('DELETE', `grants/${g.id}`)).status, 204);
  assert.equal((await fetch(`${BASE}/mcp`, json('POST', {}, ai))).status, 401);
});

test('端末の登録を解除できる', async () => {
  const { value: devices } = await app('GET', 'devices');
  assert.equal((await app('DELETE', `devices/${devices[0].id}`)).status, 204);
  assert.equal((await app('GET', 'changes')).status, 401);
});

test('IPv6 のアドレスを変えながら試しても止まる', async () => {
  const attempt = async (ip) => {
    const request = json('POST', { password: 'wrong', name: 'iPad' });
    return (await fetch(`${BASE}/api/pair`, { ...request, headers: { ...request.headers, 'CF-Connecting-IP': ip } })).status;
  };
  const statuses = [];
  for (const ip of ['2001:db8::1', '2001:db8::2', '2001:db8:0:0:a::1', '2001:db8::b:c:d:e', '2001:db8:0:0:1:2:3:4', '2001:db8::3']) {
    statuses.push(await attempt(ip));
  }
  assert.deepEqual(statuses, [401, 401, 401, 401, 401, 429]);
  assert.equal(await attempt('2001:db8:0:1::1'), 401);
});

test('パスワードの失敗が続くと止まる', async () => {
  const statuses = [];
  for (let i = 0; i < 6; i++) statuses.push((await connect(['minutes:read'], 'wrong')).status);
  assert.deepEqual(statuses, [401, 401, 401, 401, 401, 429]);
});
