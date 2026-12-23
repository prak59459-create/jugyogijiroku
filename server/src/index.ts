import { AuthorizationError, OAuthProvider, type OAuthResourceContext } from '@cloudflare/workers-oauth-provider';
import { api } from './api';
import { authorize } from './consent';
import type { Env } from './env';
import { sharePage } from './extra';
import { mcp } from './mcp';

const SCOPES = ['minutes:read', 'minutes:write'];

const provider = (origin: string) =>
  new OAuthProvider<Env>({
    apiRoute: '/mcp',
    apiHandler: {
      fetch: (request, env, ctx) => mcp(request, env, (ctx as OAuthResourceContext<unknown>).auth.scope),
    },
    defaultHandler: {
      async fetch(request, env) {
        const { pathname } = new URL(request.url);
        if (pathname.startsWith('/api/')) return api(request, env);
        if (pathname.startsWith('/s/')) return sharePage(request, env);
        if (pathname !== '/authorize') return new Response('not found', { status: 404 });
        try {
          return await authorize(request, env);
        } catch (e) {
          if (e instanceof AuthorizationError) return new Response(e.message, { status: 400 });
          throw e;
        }
      },
    },
    authorizeEndpoint: '/authorize',
    tokenEndpoint: '/token',
    clientRegistrationEndpoint: '/register',
    clientIdMetadataDocumentEnabled: true,
    scopesSupported: [...SCOPES, 'offline_access'],
    requiredScopes: SCOPES,
    resourceMetadata: { resource: `${origin}/mcp`, resource_name: '授業議事録' },
  });

export default {
  fetch: (request, env, ctx) => provider(new URL(request.url).origin).fetch(request, env, ctx),
} satisfies ExportedHandler<Env>;
