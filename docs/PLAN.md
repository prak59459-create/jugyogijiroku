# 授業議事録アプリ 開発計画

## 1. 要件

### 最初の版 (v1)
- 録音: 画面ロック中・他アプリ使用中も継続、一時停止と再開、重要箇所の印、音声を保存
- 落ちた場合は直前まで復元。電池残量が少ない時は録音を優先
- 文字起こし: 録音中と授業後の両方、専門用語辞書、先生と生徒の区別
- 要約・議事録: 自動と手動、箇条書きと文章の混合、質疑応答・宿題・締切・テスト範囲の欄、科目別テンプレート
- AI の補足は区別して表示。名前は伏せる
- 検索: 全文検索。分類は日付
- MCP: AI から読み取り・作成・編集、削除は確認後
- 画面: 最初は今日の時間割、縦横両対応、ダークモード、ノート風、iPad のみ
- 保存: Markdown

### v1.1 以降
- 宿題一覧、カレンダー登録、締切通知、アプリロック、PDF / Markdown 出力
- バックアップと機種変更の移行、お気に入り、手書き、PDF 読み込み
- 写真と文字認識、端末間の同期、共有、MCP クライアント機能

## 2. 技術選定

| 項目 | 採用案 | 補足 |
|---|---|---|
| 画面 | SwiftUI (iPadOS 26) | `.swiftpm` の App プロジェクト |
| 録音 | AVAudioEngine、1分ごとに分割保存 | 異常終了しても確定済みの分は残る |
| 文字起こし | SpeechTranscriber (ja-JP)、不可なら DictationTranscriber | 端末ごとに `isAvailable` を確認 |
| 話者区別 | v1 は手動で切り替え | 自動判定は後で検討 |
| 要約 (端末内) | LFM2.5-1.2B (Thinking と JP を比較) | メモリ約 1GB |
| 要約 (クラウド) | OpenAI API (任意、有料) | 利用者自身のキーをキーチェーンに保存 |
| MCP サーバー | Cloudflare Workers + D1 + OAuth | Streamable HTTP、無料枠 |
| 検索 | 端末内の全文検索 | |

## 3. 制約と判断が必要な点

1. **バックグラウンド録音**: Swift Playgrounds の画面からは Background Modes を設定できない。Mac で `Package.swift` に Info.plist を追加して試し、動かなければ Xcode でビルドする。無料の Apple ID で Xcode から入れたアプリは 7 日で期限が切れる。
2. **MCP (決定: Cloudflare)**: iPad のアプリは閉じている間サーバーになれないため、テキストだけを Cloudflare に複製する。「端末内だけに保存」「同じ Wi-Fi だけ」の条件は外れる。音声は送らない。
3. **Gemini API**: 規約上、利用は 18 歳以上で、18 歳未満が使う可能性のあるアプリには使えない。無料枠の内容は Google の改善に使われ、人が確認する場合がある。
4. **OpenAI API**: 料金ページに文字起こし・要約向けの無料枠はない。予算 0 円なら端末内モデルのみ。
5. **音質**: 端末を机の中や横に置くと「ほぼ正確」な文字起こしは難しい可能性がある。実測して置き方を決める。
6. **未確認**: iPad の機種 (メモリと文字起こし対応に影響)、Playgrounds で LFM の実行ライブラリが動くか。

## 4. ファイル構成

```
Minutes.swiftpm/
  Package.swift
  App/MinutesApp.swift
  Models/          Lesson.swift  Minutes.swift  Timetable.swift  Homework.swift
  Recording/       Recorder.swift  SegmentStore.swift
  Transcription/   Transcriber.swift  Glossary.swift
  Summarization/   Summarizer.swift  LFMSummarizer.swift  OpenAISummarizer.swift  NameMasker.swift
  Storage/         MarkdownStore.swift  SearchIndex.swift
  Sync/            MCPSyncClient.swift
  Views/           TimetableView.swift  RecordingView.swift  MinutesView.swift  SearchView.swift  SettingsView.swift
server/
  src/             index.ts  mcp.ts  api.ts  store.ts  auth.ts  consent.ts  model.ts  env.ts
  test/e2e.mjs     wrangler.jsonc  schema.sql  README.md
```

### 同期
- 端末内の Markdown が正本。名前を伏せたテキストだけを送る
- 保存時に送信し、起動時と復帰時に AI の作成・編集を取り込む。通信できない分は後で再送
- 衝突したら両方を残す
- AI の削除依頼は保留し、アプリで承認したら削除する
- アプリの認証は端末ごとのトークン、AI の接続は OAuth。どちらもアプリから解除できる

### MCP ツール
`list_minutes` `get_minutes` `search_minutes` `create_minutes` `update_minutes` `request_delete_minutes` (アプリで承認すると削除) `add_homework`

## 5. 進め方と確認手順

| 段階 | 作業 | 完了条件 |
|---|---|---|
| 0 | 実機の検証 | 画面ロックと他アプリ移動で 50 分録音できる。文字起こし API が使える。LFM が落ちずに要約できる。机の位置での精度を確認 |
| 1 | 録音・時間割・保存 | 90 分録音でき、強制終了後も直前まで再生できる |
| 2 | 文字起こし・辞書 | 実際の教室の音声を読んで意味が通る |
| 3 | 要約・議事録テンプレート | 機内モードで議事録が作れる |
| 4 | 検索・MCP | 接続した AI から一覧・本文・作成・編集ができ、削除は承認制になる |
| 5 | v1.1 の機能 | 各機能を実機で確認 |

## 参考
- https://developer.apple.com/forums/thread/697971
- https://developer.apple.com/forums/thread/807739
- https://www.liquid.ai/blog/lfm2-5-1-2b-thinking-on-device-reasoning-under-1gb
- https://support.claude.com/en/articles/11175166
- https://ai.google.dev/gemini-api/terms
- https://developers.openai.com/api/docs/pricing
