# 授業議事録

授業の録音から、文字起こしと議事録を iPad の中で作るアプリ。iPad の Swift Playground だけで動く。議事録は ChatGPT、Claude、Manus から MCP で読み書きできる。

## iPad に入れる

iPadOS 26 以降の iPad、App Store の最新の Swift Playground（4.7 以降）、3GB の空き容量が必要。

1. iPad の Safari でこのページを開き、Code > Download ZIP を押す。
2. 「ファイル」アプリの「ダウンロード」で ZIP をタップして展開し、中の `Minutes.swiftpm` をタップする。
3. Swift Playground で ▶︎ を押す。最初はビルドに数分かかる。
4. アプリの 設定 > モデルを入れる を押す（約 1GB）。終われば、圏外でも議事録を作れる。

マイクや音声認識を断ってしまった時は、iPad の 設定 > アプリ > Playgrounds でオンにする。

文字は、アプリの中のキーボード（ローマ字、フリック、英数字）で打つ。Swift Playground では、iPad のキーボードが出ないことがあるため。iPad のキーボードを使う時は、アプリの 設定 > キーボード でオフにする。

## 使う

1. アプリの 設定 > 時間割 を登録する。
2. 授業を録音する。
   - **ボイスメモで録る**: 画面を消しても録音が続く。授業の後に、ボイスメモの録音で 共有 >「"ファイル"に保存」をし、アプリの「今日」で「ボイスメモの録音を取り込む」を押す。どの授業かは、録音の時刻と時間割から自動で入る。
   - **アプリで録る**: 「今日」で授業の「録音」を押す。録音しながら文字が出て、授業の終わりの 3 分後に止まる。画面を消したり、ほかのアプリに移ったりしている間は録音できない。Swift Playground のアプリには、裏での録音が許されないため。
3. アプリを開いておくと、文字起こしと議事録を順番に作る。

AI から読み書きする時は、[server](server/README.md) を Cloudflare に公開し、アプリの 設定 >「ChatGPT、Claude、Manus から読む (MCP)」でつなぐ。

## 構成

| 場所 | 内容 |
|---|---|
| `Minutes.swiftpm` | アプリ（Swift Playground で開く） |
| `Minutes.swiftpm/Sources/Engine` | GGUF のモデルを動かす部分。[LocalLLM](https://github.com/prak59459-create/LocalLLM) から写し、LFM3 に対応させた |
| `Minutes.swiftpm/Sources/Typing`、`Keyboard` | かな漢字変換と、アプリの中のキーボード |
| `Tools` | 変換の辞書を作るスクリプト |
| `server` | MCP サーバー (Cloudflare Workers) |
| `Tests` | 試験。GitHub Actions で動く |
| [`docs/PLAN.md`](docs/PLAN.md) | 要件と計画 |

## 使っているもの

- [LocalLLM](https://github.com/prak59459-create/LocalLLM): GGUF のモデルを Swift と Metal だけで動かす部分
- [LFM3-1.7B](https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF)（LFM Open License v1.0）: 議事録を書くモデル。アプリには含めず、利用者がダウンロードする
- [Mozc](https://github.com/google/mozc) の辞書（BSD 3-Clause ほか。[全文](Minutes.swiftpm/Sources/Resources/kana-license.txt)）: キーボードの変換に使う形に作り直したもの
