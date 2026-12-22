# 議事録 MCP サーバー

Cloudflare Workers + D1 + KV。持ち主1人用。音声は扱わない。

## ローカルで確認

```bash
npm install
```

```bash
npm run typecheck && npm test
```

## 公開

```bash
npx wrangler login
```

次の2つを実行し、表示された ID を `wrangler.jsonc` の `database_id` と `id` に書く。

```bash
npx wrangler d1 create minutes
```

```bash
npx wrangler kv namespace create OAUTH_KV
```

```bash
npm run db:init
```

```bash
npm run deploy
```

12文字以上のパスワードを設定する。未設定の間は接続も端末登録もできない。

```bash
npx wrangler secret put OWNER_PASSWORD
```

## AI の接続

コネクタの URL に `https://<公開先>/mcp` を指定し、表示される画面でパスワードを入力する。

## アプリ用 API

`/api/pair` 以外は `Authorization: Bearer <端末トークン>` が必要。

| メソッドとパス | 本文 | 内容 |
|---|---|---|
| POST `/api/pair` | `{password, name}` | 端末を登録し `{deviceId, token}` を返す |
| GET `/api/changes?since=0` | | `{changes, cursor, hasMore}`。`hasMore` の間は `cursor` を `since` にして続ける |
| PUT `/api/minutes/:id` | `{baseVersion, data}` | 保存。新規は `baseVersion: 0`。`conflict: true` なら別の `id` に保存された |
| DELETE `/api/minutes/:id?baseVersion=1` | | 削除 |
| POST `/api/minutes/:id/delete-decision` | `{approve, baseVersion}` | AI の削除依頼を承認または却下 |
| GET `/api/grants`、DELETE `/api/grants/:id` | | 接続中の AI の一覧と解除 |
| GET `/api/devices`、DELETE `/api/devices/:id` | | 登録端末の一覧と解除 |

`homework` も `minutes` と同じ形で扱う。データの形は `src/model.ts`。名前を伏せる処理はアプリが送信前に行う。
