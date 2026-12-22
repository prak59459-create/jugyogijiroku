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
    ['add_homework', 'create_minutes', 'get_minutes', 'list_minutes', 'request_delete_minutes', 'search_minutes', 'update_minutes'],
  );
});

test('読み取りだけを許可すると書き込みツールは出ない', async () => {
  const { token } = await connect(['minutes:read']);
  const { tools } = await rpc(token, 'tools/list', {});
  assert.deepEqual(tools.map((t) => t.name).sort(), ['get_minutes', 'list_minutes', 'search_minutes']);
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
