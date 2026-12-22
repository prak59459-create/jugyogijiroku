# 授業議事録

授業を録音し、文字起こしと議事録を iPad の中で作るアプリ。議事録は ChatGPT、Claude、Manus から MCP で読み書きできる。

## iPad に入れる

iPadOS 26 以降の iPad と、Xcode 26 以降を入れた Mac が必要。

1. Mac でこのリポジトリを取得し、`Minutes.xcodeproj` を開く。
2. Xcode の Settings > Accounts に Apple ID を登録する。
3. 左の一覧の一番上の Minutes > TARGETS の Minutes > Signing & Capabilities で Team を選ぶ。Bundle Identifier が使えないと出たら、別の名前に変える。
4. iPad を Mac につなぎ、iPad の 設定 > プライバシーとセキュリティ > デベロッパモード をオンにする。
5. Xcode の上の欄で iPad を選び、実行ボタンを押す。初回は iPad の 設定 > 一般 > VPNとデバイス管理 で自分の Apple ID を信頼する。
6. アプリの 設定 > モデルを入れる を押す（約 1GB）。ダウンロードが終われば、圏外でも議事録を作れる。

無料の Apple ID で入れたアプリは 7 日で開けなくなる。手順 4 と 5 をもう一度行えば、データを残したまま使える。

llama.cpp の配布物にシミュレーター版がないため、`Minutes.xcodeproj` のアプリはシミュレーターでは動かない。`Minutes.swiftpm` は Swift Playground の形式の同じアプリで、端末内の AI だけが入らない。

## 使う

1. アプリの 設定 > 時間割 を登録する。
2. 「今日」の画面で、授業の「録音」を押す。画面を消しても、別のアプリを使っても録音は続き、授業の終わりの 3 分後に止まる。
3. アプリを開いておくと、文字起こしと議事録を順番に作る。

AI から読み書きする時は、[server](server/README.md) を Cloudflare に公開し、アプリの 設定 >「ChatGPT、Claude、Manus から読む (MCP)」でつなぐ。

## 構成

| 場所 | 内容 |
|---|---|
| `Minutes.swiftpm/Sources` | アプリ |
| `Minutes.xcodeproj` | GGUF を動かす部品を入れて iPad に入れるためのプロジェクト |
| `Llama` | llama.cpp の配布物の指定 |
| `server` | MCP サーバー (Cloudflare Workers) |
| `Tests` | 保存、同期、議事録づくりの試験と、画面の試験 |
| [`docs/PLAN.md`](docs/PLAN.md) | 要件と計画 |

Mac での試験:

```bash
swift test
```

## 使っているもの

- [llama.cpp](https://github.com/ggml-org/llama.cpp)（MIT License）
- [LFM3-1.7B](https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF)（LFM Open License v1.0）。アプリには含めず、利用者がダウンロードする。
