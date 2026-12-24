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

最初の公開で D1 と KV が自動で作られ、次からも同じものにつながる。`wrangler.jsonc` に ID が書き足されても、コミットしなくてよい。

```bash
npm run deploy
```

```bash
npm run db:init
```

12文字以上のパスワードを設定する。未設定の間は接続も端末登録もできない。

```bash
npx wrangler secret put OWNER_PASSWORD
```

## サーバーを新しくする

アプリの MCP の設定に「サーバーが古い」と出たら、新しいリポジトリの `server` フォルダで公開し直す。議事録や端末の登録は残る。足りない表は、最初の通信で自動で作られる。

```bash
npm install && npm run deploy
```

## AI の接続

コネクタの URL に `https://<公開先>/mcp` を指定し、表示される画面でパスワードを入力する。

AI が使える道具:

| 道具 | 内容 |
|---|---|
| `list_minutes`、`get_minutes`、`search_minutes` | 議事録を一覧・読む・探す |
| `get_transcript`、`search_transcripts` | 名前を伏せた文字起こしの全文を読む・探す（アプリで「文字起こしも AI に読ませる」を入れている時） |
| `get_timetable`、`get_glossary` | 時間割と、専門用語の辞書を読む |
| `create_minutes`、`update_minutes` | 議事録を書く・直す。AI が直した所は、アプリで紫になり、元に戻せる |
| `request_delete_minutes` | 議事録を消す。アプリで認めた時だけ消える |
| `add_homework` | 宿題を足す |
| `add_study_cards` | 暗記カードや小テストの問題を、アプリのカードに入れる |
| `update_timetable`、`add_glossary_terms` | 時間割の 1 コマを直す。辞書に言葉を足す |

カード、時間割、辞書は、アプリを次に開いて同期した時に入る。

## クラスに見せるページ

アプリの議事録の「渡す・印刷する」で作る。`https://<公開先>/s/<id>` を開き、パスワードを入れた人だけが読める。名前は伏せて置く。期間が過ぎると消える。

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
| GET `/api/version` | | `{version}`。トークンは要らない |
| GET・POST `/api/shares`、DELETE `/api/shares/:id` | `{title, body, password, days}` | クラスに見せるページの一覧・作成・取り消し。作ると `{id, path, expiresAt}` |
| PUT・DELETE `/api/transcripts/:id` | `{date, subject, text}` | AI が読む文字起こし |
| PUT `/api/profile` | `{timetable, glossary}` | AI が読む時間割と辞書 |
| GET `/api/inbox`、DELETE `/api/inbox/:id` | | AI が送ったカード・時間割の直し・辞書の言葉。アプリが取り込んだら消す |

`homework` も `minutes` と同じ形で扱う。データの形は `src/model.ts`。名前を伏せる処理はアプリが送信前に行う。
