# 授業議事録

授業の録音から、文字起こしと議事録を iPad の中で作るアプリ。iPad の Swift Playground だけで動く。議事録は ChatGPT、Claude、Manus から MCP で読み書きできる。

## iPad に入れる

iPadOS 26 以降の iPad、App Store の最新の Swift Playground（4.7 以降）、5GB の空き容量が必要。

1. iPad の Safari でこのページを開き、Code > Download ZIP を押す。
2. 「ファイル」アプリの「ダウンロード」で ZIP をタップして展開し、中の `Minutes.swiftpm` をタップする。
3. Swift Playground で ▶︎ を押す。最初はビルドに数分かかる。
4. アプリの「今日」で「保存先を選ぶ」を押し、「このiPad内」を選んで「開く」を押す。
5. 「今日」に出る 2 つの「モデルを入れる」を押す。文字起こしのモデル（約 0.7GB）と、議事録を作るモデル（約 2GB）が入り、圏外でも使えるようになる。

初めて録音する時に、マイクと音声認識を使ってよいか聞かれるので、どちらも許可する。断ってしまった時は、iPad の 設定 > アプリ > Playgrounds でオンにする。

文字は、アプリの中のキーボード（ローマ字、フリック、英数字）で打つ。Swift Playground では、iPad のキーボードが出ないことがあるため。iPad のキーボードを使う時は、アプリの 設定 > キーボード でオフにする。

## 使う

1. アプリの 設定 > 時間割 を登録する。
2. 授業を録音する。
   - **ボイスメモで録る**: 画面を消しても録音が続く。授業の後に、ボイスメモの録音で 共有 >「"ファイル"に保存」をし、アプリの「今日」で「ボイスメモの録音を取り込む」を押す。どの授業かは、録音の時刻と時間割から自動で入る。
   - **アプリで録る**: 「今日」で授業の「録音」を押す。録音しながら文字が出て、授業の終わりの 3 分後に止まる。電源ボタンで画面を消したり、ほかのアプリに移ったりしている間は録音できない。Swift Playground のアプリには、裏での録音が許されないため。
3. アプリを開いておくと、文字起こしと議事録を順番に作る。作っている授業を「議事録」で開くと、文字になった所、AI が考えていること、書きかけの議事録が、その場で見える。考えたことは、書き終えた後も議事録のいちばん下で読める。
4. 文字起こしのモデルを入れる前の授業は、「その他」の「文字起こしをやり直す」と「議事録を作り直す」で作り直せる。

AI から読み書きする時は、[server](server/README.md) を Cloudflare に公開し、アプリの 設定 >「ChatGPT、Claude、Manus から読む (MCP)」でつなぐ。

### 議事録を書く AI

ふだんは、iPad の中のモデルが書く。アプリの 設定 > 端末内の AI のモデル で選べる。

- **Ternary Bonsai 2 9B**: 標準のモデル。90 億個の重みを 2GB に収めたもので、正確に書ける。
- **LFM3-1.7B**: 軽いモデル（約 1GB）。速いが、質問の見落としや聞き間違いが残りやすい。

アプリの 設定 > 外の AI でキーを入れると、次の AI にも書かせられる。送るのは名前を伏せた文字だけで、音声は送らない。

- **Groq**: [キーを作る](https://console.groq.com/keys)と、無料の枠で使える。1 分に送れる長さが決まっているので、50 分の授業は 2 つから 5 つに分けて読ませ、数分かかる。Groq の規約で、使えるのは 18 歳以上。
- **OpenAI**: [キーを作る](https://platform.openai.com/api-keys)。使った分の料金がかかる。

「録音の後の議事録を … で作る」をオンにすると、いつもその AI が書く。オフのままでも、議事録の「その他」の「議事録を作り直す」で選べる。

### 画面と電池

録音や処理の間は、自動ロックの時間が過ぎても画面が消えないようにしている。代わりに、録音中は 1 分、処理中は 3 分触らないと、画面を真っ暗にして電池を節約する。暗い間は録音だけを続け、文字起こしは授業の後にまとめて行う。触ると戻る。

- 暗くしたくない時は、アプリの 設定 > 電池 でオフにする。文字起こしと議事録を充電中だけにすることもできる。
- それでも自動ロックで消える時は、iPad の 設定 > 画面表示と明るさ > 自動ロック を「なし」にするか、ボイスメモで録る。

### データの保存

データは、アプリの中と、選んだ保存先の「授業議事録」フォルダの両方に、変わるたびに自動で保存する。中身は Markdown、音声、JSON のふつうのファイル。

- アプリを入れ直した時は、同じ保存先を選ぶと元に戻る。
- 新しい iPad では、「授業議事録」フォルダを AirDrop などで移し、それがある所を保存先に選ぶ。
- 消したものは、30 日の間「ゴミ箱」に残る。
- iPad そのものをなくした時にも残すには、保存先に iCloud Drive のフォルダを選ぶ。
- 設定 > データの保存 の「元に戻せるか確かめる」を押すと、写しを別の場所に戻し、今のデータと比べる。30 日ごとに自動でも行う。
- 音声は大きいので、設定 > 容量 で、日数がたったら自動で消すようにもできる。初めは消さない。

### うまく動かない時

設定 > うまく動かない時 に、次のものがある。

- 文字起こしと議事録づくりにかかった時間とメモリ。最後まで動かなかった時は、次から自動で軽いやり方に変わる。
- 触らずに置いても画面が消えないかの試験（5 分、20 分、50 分）
- 動作の記録の書き出し。授業の中身、題名、名前、API キーは入らない。

## 構成

| 場所 | 内容 |
|---|---|
| `Minutes.swiftpm` | アプリ（Swift Playground で開く） |
| `Minutes.swiftpm/Sources/Engine` | GGUF のモデルを動かす部分。[LocalLLM](https://github.com/prak59459-create/LocalLLM) から写し、LFM3 と Ternary Bonsai に対応させた。`Haas` は文字起こしのモデルの計算 |
| `Minutes.swiftpm/Sources/Typing`、`Keyboard` | かな漢字変換と、アプリの中のキーボード |
| `Tools` | 変換の辞書を作るスクリプト |
| `server` | MCP サーバー (Cloudflare Workers) |
| `Tests` | 試験。GitHub Actions で動く |
| [`docs/PLAN.md`](docs/PLAN.md) | 要件と計画 |
| [`docs/IDEAS.md`](docs/IDEAS.md) | 追加と修正の案と、その進み具合 |
| `version.json` | 新しい版が出たことをアプリに知らせる。出すたびに `AppVersion.build` と一緒に増やす |

## 使っているもの

- [LocalLLM](https://github.com/prak59459-create/LocalLLM): GGUF のモデルを Swift と Metal だけで動かす部分
- [Ternary Bonsai 2 9B](https://huggingface.co/prism-ml/Ternary-Bonsai-2-9B-gguf)（Apache License 2.0）: 議事録を書く標準のモデル。アプリには含めず、利用者がダウンロードする
- [PrismML の llama.cpp](https://github.com/PrismML-Eng/llama.cpp)（MIT License）: 上のモデルの重みの並びと計算の手順を、Swift と Metal で書き直した
- [LFM3-1.7B](https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF)（LFM Open License v1.0）: 議事録を書く軽いモデル。アプリには含めず、利用者がダウンロードする
- [Haas-ja-v1.5](https://huggingface.co/third-intelligence/Haas-ja-v1.5-GGUF)（Apache License 2.0）: 録音を文字にするモデル。アプリには含めず、利用者がダウンロードする
- [Haas-ASR](https://github.com/third-intelligence/Haas-ASR)（Apache License 2.0。[全文](Minutes.swiftpm/Sources/Resources/haas-license.txt)）: 上のモデルを動かす公式のプログラム。用語を扱う部分を Swift で短く書き直した
- [Mozc](https://github.com/google/mozc) の辞書（BSD 3-Clause ほか。[全文](Minutes.swiftpm/Sources/Resources/kana-license.txt)）: キーボードの変換に使う形に作り直したもの
- [FLEURS](https://huggingface.co/datasets/google/fleurs)（CC BY 4.0）: 試験に使う音声
