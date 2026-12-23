import type { Env } from './env';
import { sha256 } from './store';

const WINDOW_MS = 15 * 60 * 1000;
const MAX_ATTEMPTS = 5;
export const MIN_PASSWORD_LENGTH = 12;

export type PasswordCheck = 'ok' | 'wrong' | 'locked' | 'unconfigured';

/** IPv6 は1人で大量に使えるので、上位 64 ビットが同じものを1つに数える。 */
export function network(ip: string): string {
  if (!ip.includes(':')) return ip;
  const [head, tail] = ip.split('::').map((part) => part.split(':'));
  const zeros = tail ? Array(Math.max(0, 8 - head.length - tail.length)).fill('0') : [];
  return [...head, ...zeros, ...(tail ?? [])].slice(0, 4).join(':');
}

/** 同じ IP からの失敗は 15 分に 5 回まで。 */
export async function checkPassword(env: Env, request: Request, password: string): Promise<PasswordCheck> {
  if (!env.OWNER_PASSWORD || env.OWNER_PASSWORD.length < MIN_PASSWORD_LENGTH) return 'unconfigured';
  const ip = network(request.headers.get('CF-Connecting-IP') ?? 'unknown');
  const now = Date.now();
  // 並列の総当たりを防ぐため、照合より先に試行を記録する
  const [, , counted] = await env.DB.batch<{ n: number }>([
    env.DB.prepare('DELETE FROM auth_attempts WHERE at < ?').bind(now - WINDOW_MS),
    env.DB.prepare('INSERT INTO auth_attempts (ip, at) VALUES (?, ?)').bind(ip, now),
    env.DB.prepare('SELECT COUNT(*) AS n FROM auth_attempts WHERE ip = ?').bind(ip),
  ]);
  if (counted.results[0].n > MAX_ATTEMPTS) return 'locked';
  // ハッシュ同士を比べ、一致した文字数が時間に出ないようにする
  if ((await sha256(password)) !== (await sha256(env.OWNER_PASSWORD))) return 'wrong';
  await env.DB.prepare('DELETE FROM auth_attempts WHERE ip = ?').bind(ip).run();
  return 'ok';
}

export async function createDevice(env: Env, name: string) {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  const token = [...bytes].map((b) => b.toString(16).padStart(2, '0')).join('');
  const deviceId = crypto.randomUUID();
  await env.DB.prepare('INSERT INTO devices (id, name, token_hash, created_at) VALUES (?, ?, ?, ?)')
    .bind(deviceId, name, await sha256(token), Date.now())
    .run();
  return { deviceId, token };
}

export async function isDevice(env: Env, request: Request): Promise<boolean> {
  const token = request.headers.get('Authorization')?.match(/^Bearer ([0-9a-f]{64})$/)?.[1];
  if (!token) return false;
  return (await env.DB.prepare('SELECT 1 FROM devices WHERE token_hash = ?').bind(await sha256(token)).first()) !== null;
}
