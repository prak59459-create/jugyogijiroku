# 授業議事録アプリ 開発計画

## 1. 要件

### 最初の版 (v1)
- 録音: 画面ロック中・他アプリ使用中も継続、一時停止と再開、重要箇所の印、音声を保存
- 落ちた場合は直前まで復元。電池残量が少ない時は録音を優先
- 文字起こし: 録音中と授業後の両方、専門用語辞書、先生と生徒の区別
- 要約・議事録: 自動と手動、箇条書きと文章の混合、質疑応答・宿題・締切・テスト範囲の欄、科目別テンプレート
- AI の補足は区別して表示。名前は伏せる
- 検索: 全文検索。分類は日付
- 宿題一覧 (MCP の `add_homework` で足したものを見るため、v1 に含めた)
- MCP: AI から読み取り・作成・編集、削除は確認後
- 画面: 最初は今日の時間割、縦横両対応、ダークモード、ノート風、iPad のみ
- 保存: Markdown

### v1.1 以降
- カレンダー登録、締切通知、アプリロック、PDF / Markdown 出力
- バックアップと機種変更の移行、お気に入り、手書き、PDF 読み込み
- 写真と文字認識、端末間の同期、共有、MCP クライアント機能

## 2. 技術選定

| 項目 | 採用案 | 補足 |
|---|---|---|
| 画面 | SwiftUI (iPadOS 26) | 同じソースを Xcode と Swift Playground の両方の形式で開く |
| 録音 | AVAudioEngine、1つの CAF ファイルに書き足す | 異常終了してもそこまで読める。授業の後に AAC へ圧縮 |
| 文字起こし | SpeechTranscriber (ja-JP)、不可なら DictationTranscriber | 端末ごとに `isAvailable` を確認 |
| 話者区別 | v1 は手動で切り替え | 自動判定は後で検討 |
| 要約 (端末内) | GGUF を llama.cpp で動かす。標準は LFM3-1.7B (4bit、約 1GB) | LFM2.5-1.2B の Thinking と JP は、試したところ欄がほとんど埋まらなかった |
| 要約 (クラウド) | OpenAI API (任意、有料) | 利用者自身のキーをキーチェーンに保存 |
| MCP サーバー | Cloudflare Workers + D1 + OAuth | Streamable HTTP、無料枠 |
| 検索 | 端末内の全文検索 | |

## 3. 制約と判断が必要な点

1. **入れ方**: 端末内の AI を使う時は、Mac の Xcode から入れる。iPad の Swift Playground は、llama.cpp のようなコンパイル済みの部品を読み込めないとされている (未確認)。無料の Apple ID で入れたアプリは 7 日で期限が切れる。
2. **MCP (決定: Cloudflare)**: iPad のアプリは閉じている間サーバーになれないため、テキストだけを Cloudflare に複製する。「端末内だけに保存」「同じ Wi-Fi だけ」の条件は外れる。音声は送らない。
3. **Gemini API**: 規約上、利用は 18 歳以上で、18 歳未満が使う可能性のあるアプリには使えない。無料枠の内容は Google の改善に使われ、人が確認する場合がある。
4. **OpenAI API**: 料金ページに文字起こし・要約向けの無料枠はない。予算 0 円なら端末内モデルのみ。
5. **音質**: 端末を机の中や横に置くと「ほぼ正確」な文字起こしは難しい可能性がある。実測して置き方を決める。
6. **端末内の AI の質**: 1.7B のモデルは、質問の見落としや聞き間違いの残りがある。考える長さに上限がないと答えに進まないため、2,000 トークンで打ち切る。宿題の期限を取り違えることもあるため、書いた後に、先生が日付を言った所と照らし合わせて直す (`ScheduleCheck`)。
7. **端末**: iPad (A16)。50 分の授業の議事録づくりには約 1.5GB のメモリを使う (CPU での計測)。iPad (A16) のメモリは 6GB とされていて、足りる見込み。

## 4. ファイル構成

```
Minutes.xcodeproj    GGUF 入りで iPad に入れる
Minutes.swiftpm/     Swift Playground の形式
  Sources/
    App/             起動、全体の状態、録音後の処理の順番、設定、モデルのダウンロード
    Core/            日付、時間割、議事録、宿題、検索、名前を伏せる処理、保存、同期
    Audio/           録音ファイル、形式の変換、圧縮
    Recording/       録音と再生
    Transcription/   録音中と授業後の文字起こし
    Summarization/   llama.cpp と OpenAI
    Views/           画面
Llama/               llama.cpp の配布物の指定
Tests/
  MinutesCoreTests/  画面と録音以外の試験 (Mac で動く)
  Screens/           画面を操作する試験 (シミュレーターで動く)
server/
  src/               index.ts  mcp.ts  api.ts  store.ts  auth.ts  consent.ts  model.ts  env.ts
  test/e2e.mjs       wrangler.jsonc  schema.sql  README.md
```

### 端末のファイル
- `Documents/Minutes/` 議事録 (Markdown)
- `Documents/Recordings/` 授業ごとのフォルダに、音声、文字起こし、授業の情報
- 宿題、設定、同期の状態は `Application Support`、API キーと端末トークンはキーチェーン

### 同期
- 端末内の Markdown が正本。名前を伏せたテキストだけを送る
- 保存時に送信し、起動時と復帰時に AI の作成・編集を取り込む。通信できない分は後で再送
- 衝突したら両方を残す
- AI の削除依頼は保留し、アプリで承認したら削除する
- アプリの認証は端末ごとのトークン、AI の接続は OAuth。どちらもアプリから解除できる

### MCP ツール
`list_minutes` `get_minutes` `search_minutes` `create_minutes` `update_minutes` `request_delete_minutes` (アプリで承認すると削除) `add_homework`

## 5. 実機で確かめること

| 内容 | 完了条件 |
|---|---|
| 録音 | 画面ロックと他アプリへの移動をはさんで 50 分録音できる。強制終了後も直前まで再生できる |
| 文字起こし | 使う iPad で日本語の文字起こしが動く。普段の置き場所で録った授業が、読んで意味が通る |
| 議事録 | 機内モードで、50 分の授業の議事録がメモリ不足にならずに作れる |
| MCP | 接続した AI から一覧、本文、作成、編集ができ、削除は承認制になる |

## 参考
- https://developer.apple.com/forums/thread/697971
- https://developer.apple.com/forums/thread/807739
- https://github.com/ggml-org/llama.cpp
- https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF
- https://support.claude.com/en/articles/11175166
- https://ai.google.dev/gemini-api/terms
- https://developers.openai.com/api/docs/pricing
