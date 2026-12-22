import type { OAuthHelpers } from '@cloudflare/workers-oauth-provider';

export interface Env {
  DB: D1Database;
  OAUTH_KV: KVNamespace;
  OAUTH_PROVIDER: OAuthHelpers;
  OWNER_PASSWORD?: string;
}

/** このサーバーは持ち主1人だけが使う。 */
export const OWNER = 'owner';
