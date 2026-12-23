import type { Env } from './env';
import { SCHEMAS, type Kind } from './model';

export interface StoredRecord {
  id: string;
  kind: Kind;
  data: Record<string, unknown>;
  version: number;
  seq: number;
  deleteRequested: boolean;
  deleted: boolean;
}

interface Row {
  id: string;
  kind: Kind;
  data: string;
  version: number;
  seq: number;
  delete_requested: number;
  deleted: number;
  by_ai?: number;
}

const NEXT_SEQ = '(SELECT IFNULL(MAX(seq), 0) + 1 FROM records)';

const toRecord = (row: Row): StoredRecord => ({
  id: row.id,
  kind: row.kind,
  data: JSON.parse(row.data),
  version: row.version,
  seq: row.seq,
  deleteRequested: row.delete_requested === 1,
  deleted: row.deleted === 1,
});

/** キーの順番を揃え、同じ内容が同じ文字列になるようにする。 */
export const encode = (kind: Kind, data: unknown): string => JSON.stringify(SCHEMAS[kind].parse(data));

export async function sha256(text: string): Promise<string> {
  const hash = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(hash)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

export async function get(env: Env, kind: Kind, id: string): Promise<StoredRecord | null> {
  const row = await env.DB.prepare('SELECT * FROM records WHERE id = ? AND kind = ?').bind(id, kind).first<Row>();
  return row ? toRecord(row) : null;
}

async function insert(env: Env, kind: Kind, id: string, json: string): Promise<boolean> {
  const result = await env.DB.prepare(
    `INSERT INTO records (id, kind, data, version, seq) VALUES (?, ?, ?, 1, ${NEXT_SEQ}) ON CONFLICT (id) DO NOTHING`,
  )
    .bind(id, kind, json)
    .run();
  return result.meta.changes > 0;
}

/** version が一致する時だけ上書きする。 */
export async function replace(env: Env, kind: Kind, id: string, version: number, json: string): Promise<boolean> {
  const result = await env.DB.prepare(
    `UPDATE records SET data = ?, version = version + 1, seq = ${NEXT_SEQ}
     WHERE id = ? AND kind = ? AND version = ? AND deleted = 0`,
  )
    .bind(json, id, kind, version)
    .run();
  return result.meta.changes > 0;
}

export interface SaveResult {
  id: string;
  version: number;
  conflict: boolean;
}

/**
 * アプリからの保存。baseVersion 0 は新規。
 * 衝突した場合は両方を残し、送られた内容を別の id で保存する。再送しても複製は増えない。
 */
export async function save(env: Env, kind: Kind, id: string, baseVersion: number, data: unknown): Promise<SaveResult> {
  const json = encode(kind, data);
  const written = baseVersion === 0 ? await insert(env, kind, id, json) : await replace(env, kind, id, baseVersion, json);
  if (written) return { id, version: baseVersion + 1, conflict: false };

  const current = await get(env, kind, id);
  if (current && !current.deleted && JSON.stringify(current.data) === json) {
    return { id, version: current.version, conflict: false };
  }

  const copyId = (await sha256(`${kind}\n${id}\n${json}`)).slice(0, 32);
  await insert(env, kind, copyId, encode(kind, { ...JSON.parse(json), conflictOf: id }));
  const copy = await get(env, kind, copyId);
  if (!copy) throw new Error('id is already used by another kind of record');
  return { id: copyId, version: copy.version, conflict: true };
}

export async function create(env: Env, kind: Kind, data: unknown): Promise<StoredRecord> {
  const id = crypto.randomUUID();
  await insert(env, kind, id, encode(kind, data));
  return (await get(env, kind, id))!;
}

/** 内容を消し、削除されたことだけを残す。 */
export async function remove(env: Env, kind: Kind, id: string, version: number): Promise<boolean> {
  const result = await env.DB.prepare(
    `UPDATE records SET data = '{}', deleted = 1, delete_requested = 0, version = version + 1, seq = ${NEXT_SEQ}
     WHERE id = ? AND kind = ? AND version = ? AND deleted = 0`,
  )
    .bind(id, kind, version)
    .run();
  return result.meta.changes > 0;
}

/** version は変えない。アプリ側の未送信の編集が衝突扱いにならないようにする。 */
export async function setDeleteRequested(env: Env, kind: Kind, id: string, requested: boolean): Promise<boolean> {
  const result = await env.DB.prepare(
    `UPDATE records SET delete_requested = ?, seq = ${NEXT_SEQ} WHERE id = ? AND kind = ? AND deleted = 0`,
  )
    .bind(requested ? 1 : 0, id, kind)
    .run();
  return result.meta.changes > 0;
}

export async function changes(env: Env, since: number, limit = 20) {
  // AI が MCP で書いた版には印を付ける。アプリはその変更を色で見せ、元に戻せるようにする。
  const { results } = await env.DB.prepare(
    `SELECT r.*, EXISTS (SELECT 1 FROM ai_edits a WHERE a.id = r.id AND a.version = r.version) AS by_ai
     FROM records r WHERE r.seq > ? ORDER BY r.seq LIMIT ?`,
  )
    .bind(since, limit + 1)
    .all<Row>();
  const page = results.slice(0, limit).map((row) => ({ ...toRecord(row), byAI: row.by_ai === 1 }));
  return { changes: page, cursor: page.at(-1)?.seq ?? since, hasMore: results.length > limit };
}

export interface MinutesFilter {
  query?: string;
  subject?: string;
  from?: string;
  to?: string;
  limit: number;
  offset: number;
}

export async function findMinutes(env: Env, filter: MinutesFilter): Promise<StoredRecord[]> {
  const where = ["kind = 'minutes'", 'deleted = 0'];
  const values: (string | number)[] = [];
  const add = (clause: string, ...bound: string[]) => {
    where.push(clause);
    values.push(...bound);
  };
  if (filter.subject) add("data ->> '$.subject' = ?", filter.subject);
  if (filter.from) add("data ->> '$.date' >= ?", filter.from);
  if (filter.to) add("data ->> '$.date' <= ?", filter.to);
  // D1 の LIKE はパターン長が短いので instr を使う
  if (filter.query) {
    add(
      "(instr(lower(data ->> '$.title'), lower(?)) > 0 OR instr(lower(data ->> '$.body'), lower(?)) > 0)",
      filter.query,
      filter.query,
    );
  }
  const { results } = await env.DB.prepare(
    `SELECT * FROM records WHERE ${where.join(' AND ')}
     ORDER BY data ->> '$.date' DESC, data ->> '$.period' DESC LIMIT ? OFFSET ?`,
  )
    .bind(...values, filter.limit, filter.offset)
    .all<Row>();
  return results.map(toRecord);
}

export async function homeworkFor(env: Env, minutesId: string): Promise<StoredRecord[]> {
  const { results } = await env.DB.prepare(
    "SELECT * FROM records WHERE kind = 'homework' AND deleted = 0 AND data ->> '$.minutesId' = ?",
  )
    .bind(minutesId)
    .all<Row>();
  return results.map(toRecord);
}
