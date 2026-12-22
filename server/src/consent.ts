import { type ConsentDescription } from '@cloudflare/workers-oauth-provider';
import { checkPassword, type PasswordCheck } from './auth';
import { OWNER, type Env } from './env';

const escape = (value: string) => value.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

const SCOPE_LABELS: Record<string, string> = {
  'minutes:read': '議事録を読む・検索する',
  'minutes:write': '議事録と宿題を作成・編集する（削除はアプリで承認）',
};

const ERRORS: Record<Exclude<PasswordCheck, 'ok'>, [number, string]> = {
  wrong: [401, 'パスワードが違います。前の画面に戻ってやり直してください。'],
  locked: [429, '試行回数が多すぎます。15分後にやり直してください。'],
  unconfigured: [503, 'サーバーの OWNER_PASSWORD が未設定か短すぎます。'],
};

function page(body: string): string {
  return `<!doctype html><html lang="ja"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>接続の許可</title><style>body{font:16px/1.7 system-ui,sans-serif;max-width:30rem;margin:2rem auto;padding:0 1rem}
input[type=password]{display:block;width:100%;padding:.5rem;font:inherit}button{font:inherit;padding:.5rem 1.5rem;margin-right:.5rem}</style>${body}</html>`;
}

function form(details: ConsentDescription, handle: string): string {
  const name = escape(details.clientName);
  const scopes = details.scope
    .filter((s) => s in SCOPE_LABELS)
    .map((s) => `<label><input type="checkbox" name="scope" value="${s}" checked> ${SCOPE_LABELS[s]}</label><br>`)
    .join('');
  return page(`<h1>${name} の接続を許可しますか？</h1>
<p>${details.clientDomain ? `提供元: <strong>${escape(details.clientDomain)}</strong>` : 'アプリ名は確認されていません。'}<br>
接続先: <strong>${escape(details.redirectHost)}</strong></p>
${details.redirectIsLoopback ? '<p><strong>このパソコン上のアプリにアクセスを渡します。自分で接続を始めた場合だけ続けてください。</strong></p>' : ''}
<form method="post">
<input type="hidden" name="handle" value="${escape(handle)}">
<p>${scopes}</p>
<p><label>パスワード<input type="password" name="password" autocomplete="current-password"></label></p>
<p><button name="decision" value="approve">許可</button><button name="decision" value="deny">拒否</button></p>
</form>`);
}

export async function authorize(request: Request, env: Env): Promise<Response> {
  const oauth = env.OAUTH_PROVIDER;

  if (request.method === 'GET') {
    const authRequest = await oauth.parseAuthRequest(request);
    // scope を指定しないクライアントには全部を提示する
    if (authRequest.scope.length === 0) authRequest.scope = Object.keys(SCOPE_LABELS);
    const details = await oauth.describeConsent(authRequest);
    const consent = await oauth.beginConsent(authRequest);
    consent.headers.set('Content-Type', 'text/html; charset=utf-8');
    return new Response(form(details, consent.handle), { headers: consent.headers });
  }
  if (request.method !== 'POST') return new Response(null, { status: 405 });

  const data = await request.formData();
  const handle = String(data.get('handle'));
  if (data.get('decision') !== 'approve') {
    const denied = await oauth.denyConsent(request, handle);
    return new Response(null, { status: 302, headers: denied.headers });
  }

  const check = await checkPassword(env, request, String(data.get('password') ?? ''));
  if (check !== 'ok') {
    const [status, message] = ERRORS[check];
    return new Response(page(`<p>${message}</p>`), { status, headers: { 'Content-Type': 'text/html; charset=utf-8' } });
  }

  const scope = data.getAll('scope').map(String).filter((s) => s in SCOPE_LABELS);
  const approved = await oauth.approveConsent(request, handle, { scope });
  const client = await oauth.lookupClient(approved.request.clientId);
  const { redirectTo } = await oauth.completeAuthorization({
    request: approved.request,
    userId: OWNER,
    metadata: { clientName: client?.clientName ?? approved.request.clientId },
    scope,
    props: { userId: OWNER },
  });
  approved.headers.set('Location', redirectTo);
  return new Response(null, { status: 302, headers: approved.headers });
}
