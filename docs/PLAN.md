# 授業議事録アプリ 開発計画

## 1. 要件

### 最初の版 (v1)
- 録音: 一時停止と再開、重要箇所の印、音声を保存。画面ロック中と他アプリ使用中は「ボイスメモ」で録り、後で取り込む
- 落ちた場合は直前まで復元。電池残量が少ない時は録音を優先
- 文字起こし: 録音中と授業後の両方、専門用語辞書、先生と生徒の区別
- 要約・議事録: 自動と手動、箇条書きと文章の混合、質疑応答・宿題・締切・テスト範囲の欄、科目別テンプレート
- AI の補足は区別して表示。名前は伏せる
- 検索: 全文検索。分類は日付
- 宿題一覧 (MCP の `add_homework` で足したものを見るため、v1 に含めた)
- MCP: AI から読み取り・作成・編集、削除は確認後
- 画面: 最初は今日の時間割、縦横両対応、ダークモード、ノート風、iPad のみ。見た目は 6 つの着せかえから選べる
- 保存: Markdown。アプリの外にも自動で写し、入れ直した時や機種変更の時に戻す
- 録音中と処理中は、自動ロックで画面を消さず、暗くして電池を節約する

### v1.1 以降
- カレンダー登録、締切通知、アプリロック、PDF / Markdown 出力
- お気に入り、手書き、PDF 読み込み
- 写真と文字認識、端末間の同期、共有、MCP クライアント機能

## 2. 技術選定

| 項目 | 採用案 | 補足 |
|---|---|---|
| 土台 | [LocalLLM](https://github.com/prak59459-create/LocalLLM) | GGUF を Swift と Metal だけで動かす部分と、Swift Playground での書き方を引き継ぐ |
| 画面 | SwiftUI (iPadOS 26) | iPad の Swift Playground で開く |
| 録音 | ボイスメモから取り込む。アプリでも録れる (AVAudioEngine、1つの CAF ファイルに書き足す) | 異常終了してもそこまで読める。授業の後に AAC へ圧縮 |
| 文字起こし (授業後) | GGUF の Haas-ja-v1.5 (8bit、約 0.7GB) を Swift と Accelerate で動かす | asr-ja-bench v2.0 の文字の誤りは 5.11% で、比べた公開モデルの中で最も少ない。用語は読みを付けて渡し、漢数字の日付やページは算用数字に揃える。入れるまでは下と同じ |
| 文字起こし (録音中) | SpeechTranscriber (ja-JP)、不可なら DictationTranscriber、それも動かなければ SFSpeechRecognizer | 端末ごとに `isAvailable` を確認 |
| 話者区別 | v1 は手動で切り替え | 自動判定は後で検討 |
| 要約 (端末内) | GGUF を LocalLLM の計算部分で動かす。標準は Ternary Bonsai 2 9B (重みは −1・0・+1 だけ、約 2GB)。軽い方として LFM3-1.7B (4bit、約 1GB) も選べる | 同じ 6 つの授業を書かせると、9B の方が、生徒の質問と答え、宿題の期限、用語の説明を多く正しく書いた。LFM2.5-1.2B の Thinking と JP は、試したところ欄がほとんど埋まらなかった |
| 要約 (クラウド) | OpenAI API (任意、有料)、Groq API (任意、無料の枠あり) | 利用者自身のキーをキーチェーンに保存。Groq の標準は `openai/gpt-oss-120b` |
| 途中の表示 | 考えたことと書きかけの文章を、届くたびに画面に出す | OpenAI は考えたことの要約だけを、Groq と端末内の AI は全文を出す |
| MCP サーバー | Cloudflare Workers + D1 + OAuth | Streamable HTTP、無料枠 |
| 検索 | 端末内の全文検索 | |
| 保存 | ふつうのファイル (Markdown、JSON、音声) を、アプリの中と「ファイル」のフォルダの両方に | データベースは、壊れると全部読めなくなるので使わない |
| 文字の入力 | アプリの中のキーボード。変換は Mozc の辞書を Swift で引く | Swift Playground では iPad のキーボードが出ないことがあるため |

## 3. 制約と判断が必要な点

1. **Swift Playground**: C や C++、コンパイル済みの部品は使えないので、計算もすべて Swift と Metal で書く。Info.plist に項目を足せず、裏での録音が許されない。アプリでの録音は、画面を消すか別のアプリに移ると止まり、戻ると続きから録る。画面が自動で消えないようにする設定 (`isIdleTimerDisabled`) は効かないという報告があるので、見えない動画も流す (`KeepAwake`)。コンパイルに使えるメモリは 1 つの部分 (モジュール) につき 1,024 MiB で、超えると理由を出さずに「Build failed」になる。アプリを 6 つの部分に分け、どれも 700 MiB を超えないことを CI で確かめる。
2. **MCP (決定: Cloudflare)**: iPad のアプリは閉じている間サーバーになれないため、テキストだけを Cloudflare に複製する。「端末内だけに保存」「同じ Wi-Fi だけ」の条件は外れる。音声は送らない。
3. **Gemini API**: 規約上、利用は 18 歳以上で、18 歳未満が使う可能性のあるアプリには使えない。無料枠の内容は Google の改善に使われ、人が確認する場合がある。
4. **OpenAI API と Groq API**: OpenAI の料金ページに文字起こし・要約向けの無料枠はない。Groq の無料の枠は、1 分に 8,000 トークン、1 日に 20 万トークンまで。送る文章に、前の返事と同じ長さ（頼む長さの方が短い時は、その長さ）を足した数が 8,000 を超えると断られる。50 分の授業は 7 千から 1 万 4 千トークンあるので、分けて読ませて要点を書き出させ、それを合わせて議事録を書かせる (`GroqWriter`)。考える量は medium にする。high は考えるだけで長さを使い切って書けず、low は授業にない宿題を書くことがあった。`qwen/qwen3.8-27b` の方が生徒の質問を多く拾えたが、無料の枠では 1 分に 1,000 トークンしか書けないので、標準にしない。Groq は規約上、18 歳以上でないと使えない。Groq の Whisper は 1 日 2 時間分までで、文字の誤りも端末内の Haas-ja-v1.5 より多い (7.12% と 5.11%) ので、音声は送らない。
5. **音質**: 端末を机の中や横に置くと「ほぼ正確」な文字起こしは難しい可能性がある。実測して置き方を決める。録音の圧縮は、32kbps だと文字の誤りが 2 割ほど増えたので、64kbps までの高いものにする。
6. **端末内の AI の質**: 9B のモデルは、考えさせると同じことを繰り返して答えに進まないので、考えさせずに、見出しごとの書き方を伝えて書かせる。中国の漢字が混ざることがあるので、日本の文字コードにない漢字は選ばせない。1.7B のモデルは、質問の見落としや聞き間違いの残りがある。考える長さに上限がないと答えに進まないため、2,000 トークンで打ち切る。どちらも、宿題の期限を取り違えることがあるため、書いた後に、先生が日付を言った所と照らし合わせて直す (`ScheduleCheck`)。
7. **端末**: iPad (A16)。50 分の授業の議事録づくりには、9B のモデルで約 0.8GB と、ファイルのまま読む重み 2GB、LFM3 で約 1.5GB、文字起こしには約 0.3GB のメモリを使う見込み。2 つのモデルは同時に開かない。iPad (A16) のメモリは 6GB とされている。残りが少なくなったら、iPadOS に終了させられる前に自分で止める。

## 4. ファイル構成

```
Minutes.swiftpm/     Swift Playground で開くアプリ
  Engine/            GGUF の読み込み、変換、計算 (LocalLLM から)。Haas/ は文字起こしのモデルの計算
  Core/              日付、時間割、議事録、宿題、検索、名前を伏せる処理、保存、同期
    Audio/           録音ファイル、形式の変換、圧縮、ボイスメモの取り込み
    Transcription/   録音中と授業後の文字起こし
    Summarization/   モデルのダウンロード、端末内の AI、OpenAI、Groq
  Typing/            かな漢字変換
  Model/             全体の状態、録音後の処理の順番、設定、外への保存、画面と電池
    Recording/       録音と再生
    Keyboard/        アプリの中のキーボード
  Art/               着せかえの色、字体、手描きの絵と、その動き
  Look/              着せかえの画面の部品。どの画面でも使うものと、デザインごとのもの
  Notebook/          授業のノートと勉強の画面
  Sources/           そのほかの画面と、起動
Tests/
  EngineTests/       計算の結果を llama.cpp、Haas-ASR と比べる (Linux と Mac で動く)
  TypingTests/       かな漢字変換の試験 (Linux と Mac で動く)
  MinutesCoreTests/  画面と録音以外の試験 (Mac で動く)
  LookTests/         着せかえの絵と部品の試験 (Mac で動く)
  Screens/           画面を操作する試験 (シミュレーターで動く)
  Fixtures/          EngineTests の正解と、その作り方
  ci/                Swift Playground と iPad の GPU で使えない書き方を見つける。画面の試験の準備、Groq の代わりに返事をするサーバー、外に保存したものや落ちた理由の確認
design/              着せかえの絵の元と、Art/Book の Swift に直す道具
server/
  src/               index.ts  mcp.ts  api.ts  store.ts  auth.ts  consent.ts  model.ts  env.ts
  test/e2e.mjs       wrangler.jsonc  schema.sql  README.md
```

### 端末のファイル
- `Documents/Minutes/` 議事録 (Markdown)
- `Documents/Recordings/` 授業ごとのフォルダに、音声、文字起こし、授業の情報
- 宿題、設定、同期の状態は `Application Support`、API キーと端末トークンはキーチェーン (使えない環境ではアプリの中のファイル)
- 選んだ保存先の `授業議事録/` に、`議事録/`、`録音/`、`データ/`、`モデル/`、`ゴミ箱/`。API キー、端末トークン、同期の状態は写さない。読めなくなったファイルは、ここから戻す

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
| 録音 | ボイスメモで録った 50 分の授業を取り込める。アプリで 50 分録音でき、強制終了後も直前まで再生できる |
| 画面 | 自動ロックを 15 分にしたまま、触らずに 50 分録音できる。その間は画面が暗くなる |
| 保存 | プロジェクトを消して入れ直し、同じ保存先を選ぶと元に戻る |
| 文字起こし | 使う iPad で Haas-ja-v1.5 が動き、50 分の授業が 10 分以内に終わる。普段の置き場所で録った授業が、読んで意味が通る |
| 議事録 | 機内モードで、50 分の授業の議事録がメモリ不足にならずに作れる |
| MCP | 接続した AI から一覧、本文、作成、編集ができ、削除は承認制になる |

## 参考
- https://developer.apple.com/forums/thread/697971
- https://developer.apple.com/forums/thread/698653
- https://developer.apple.com/forums/thread/807739
- https://developer.apple.com/forums/thread/826231
- https://github.com/ggml-org/llama.cpp
- https://huggingface.co/prism-ml/Ternary-Bonsai-2-9B-gguf
- https://github.com/PrismML-Eng/llama.cpp
- https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF
- https://huggingface.co/third-intelligence/Haas-ja-v1.5
- https://github.com/third-intelligence/Haas-ASR
- https://support.claude.com/en/articles/11175166
- https://ai.google.dev/gemini-api/terms
- https://developers.openai.com/api/docs/pricing
- https://console.groq.com/docs/rate-limits
- https://console.groq.com/docs/legal/services-agreement
