import { z } from 'zod';
import { checkPassword, createDevice, isDevice } from './auth';
import { OWNER, type Env } from './env';
import {
  ProfileInput,
  SERVER_VERSION,
  ShareInput,
  TranscriptInput,
  createShare,
  deleteShare,
  deleteTranscript,
  ensureTables,
  listInbox,
  listShares,
  removeFromInbox,
  saveProfile,
  saveTranscript,
} from './extra';
import { SCHEMAS, ID } from './model';
import * as store from './store';

const MAX_BODY = 1_000_000;
const version = z.number().int().min(0);
const Pair = z.object({ password: z.string(), name: z.string().min(1).max(50) });
const Save = z.object({ baseVersion: version, data: z.unknown() });
const Decision = z.object({ approve: z.boolean(), baseVersion: version });

const error = (status: number, message: string) => Response.json({ error: message }, { status });
const done = () => new Response(null, { status: 204 });
const HEX32 = z.string().regex(/^[0-9a-f]{32}$/);

class HttpError extends Error {
  constructor(
    readonly status: number,
    message: string,
  ) {
    super(message);
  }
}

async function body<T>(request: Request, schema: z.ZodType<T>): Promise<T> {
  const text = await request.text();
  if (text.length > MAX_BODY) throw new HttpError(413, 'too large');
  let json: unknown;
  try {
    json = JSON.parse(text);
  } catch {
    throw new HttpError(400, 'invalid JSON');
  }
  return schema.parse(json);
}

/** iPad アプリ用の同期 API。/api/pair 以外は端末トークンが必要。 */
export async function api(request: Request, env: Env): Promise<Response> {
  try {
    return await route(request, env);
  } catch (e) {
    if (e instanceof HttpError) return error(e.status, e.message);
    if (e instanceof z.ZodError) return error(400, z.prettifyError(e));
    console.error(e);
    return error(500, 'internal error');
  }
}

async function route(request: Request, env: Env): Promise<Response> {
  const url = new URL(request.url);
  const parts = url.pathname.split('/').slice(2);
  const [name, id, sub] = parts;
  const method = request.method;
  if (parts.length > 3) return error(404, 'not found');

  if (method === 'POST' && name === 'pair' && !id) {
    const input = await body(request, Pair);
    const check = await checkPassword(env, request, input.password);
    if (check === 'ok') return Response.json(await createDevice(env, input.name));
    return error(check === 'locked' ? 429 : check === 'wrong' ? 401 : 503, check);
  }

  // アプリが、サーバーが古くないかを確かめる
  if (method === 'GET' && name === 'version' && !id) return Response.json({ version: SERVER_VERSION });

  if (!(await isDevice(env, request))) return error(401, 'unauthorized');

  if (name === 'changes' && method === 'GET' && !id) {
    const since = z.coerce.number().int().min(0).parse(url.searchParams.get('since') ?? 0);
    await ensureTables(env);
    return Response.json(await store.changes(env, since));
  }

  // クラスに見せるページ
  if (name === 'shares') {
    if (method === 'GET' && !id) return Response.json(await listShares(env));
    if (method === 'POST' && !id) return Response.json(await createShare(env, await body(request, ShareInput)));
    if (method === 'DELETE' && id && !sub) {
      await deleteShare(env, HEX32.parse(id));
      return done();
    }
  }

  // AI が読む文字起こし
  if (name === 'transcripts' && id && !sub) {
    ID.parse(id);
    if (method === 'PUT') {
      await saveTranscript(env, id, await body(request, TranscriptInput));
      return done();
    }
    if (method === 'DELETE') {
      await deleteTranscript(env, id);
      return done();
    }
  }

  // AI が読む時間割と辞書
  if (name === 'profile' && method === 'PUT' && !id) {
    await saveProfile(env, await body(request, ProfileInput));
    return done();
  }

  // AI が作ったカードや、時間割と辞書の直し
  if (name === 'inbox') {
    if (method === 'GET' && !id) return Response.json(await listInbox(env));
    if (method === 'DELETE' && id && !sub) {
      await removeFromInbox(env, HEX32.parse(id));
      return done();
    }
  }

  if (name === 'devices') {
    if (method === 'GET' && !id) {
      const { results } = await env.DB.prepare('SELECT id, name, created_at AS createdAt FROM devices').all();
      return Response.json(results);
    }
    if (method === 'DELETE' && id && !sub) {
      await env.DB.prepare('DELETE FROM devices WHERE id = ?').bind(id).run();
      return new Response(null, { status: 204 });
    }
  }

  // 接続中の AI の一覧と解除
  if (name === 'grants') {
    if (method === 'GET' && !id) {
      const { items } = await env.OAUTH_PROVIDER.listUserGrants(OWNER);
      return Response.json(
        items.map((g) => ({ id: g.id, clientName: g.metadata?.clientName, scope: g.scope, createdAt: g.createdAt })),
      );
    }
    if (method === 'DELETE' && id && !sub) {
      await env.OAUTH_PROVIDER.revokeGrant(id, OWNER);
      return new Response(null, { status: 204 });
    }
  }

  if ((name === 'minutes' || name === 'homework') && id) {
    ID.parse(id);
    if (method === 'PUT' && !sub) {
      const input = await body(request, Save);
      const data = SCHEMAS[name].parse(input.data);
      return Response.json(await store.save(env, name, id, input.baseVersion, data));
    }
    if (method === 'DELETE' && !sub) {
      const base = z.coerce.number().int().min(1).parse(url.searchParams.get('baseVersion'));
      if (await store.remove(env, name, id, base)) return new Response(null, { status: 204 });
      const current = await store.get(env, name, id);
      if (!current || current.deleted) return new Response(null, { status: 204 });
      return error(409, 'version conflict');
    }
    if (method === 'POST' && sub === 'delete-decision') {
      const input = await body(request, Decision);
      const current = await store.get(env, name, id);
      if (!current?.deleteRequested) return error(404, 'no delete request');
      if (!input.approve) await store.setDeleteRequested(env, name, id, false);
      else if (!(await store.remove(env, name, id, input.baseVersion))) return error(409, 'version conflict');
      return new Response(null, { status: 204 });
    }
  }

  return error(404, 'not found');
}
