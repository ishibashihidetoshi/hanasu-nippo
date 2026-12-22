# 話すだけ日報（hanasu-nippo）

[![CI](https://github.com/ishibashihidetoshi/hanasu-nippo/actions/workflows/ci.yml/badge.svg)](https://github.com/ishibashihidetoshi/hanasu-nippo/actions/workflows/ci.yml)

**仕事終わりに60秒話すだけで、日報ができる iPhone / Android アプリです。**
「今日やったこと・売上と件数・次の予定・気づき」を話すと、AI が項目ごとに整理します。違うところはあとから直せて、言い忘れは「続けて話す」で付け足せます。LINE・メールで送ったり、PDF でまとめて書き出したりできます。

> App Store で公開中です（2026-12-18〜）：[App Store で見る](https://apps.apple.com/jp/app/id6848006512)

- [利用規約](https://hanasu-nippo.web.app/terms.html)
- [プライバシーポリシー](https://hanasu-nippo.web.app/privacy.html)

## スクリーンショット

| ホーム | 録音中 | 日報の確認と修正 | 一覧 |
| --- | --- | --- | --- |
| ![ホーム](docs/images/home.png) | ![録音中](docs/images/recording.png) | ![日報の確認と修正](docs/images/report.png) | ![一覧](docs/images/list.png) |

**デモ動画（約77秒）**：[docs/demo.mp4](docs/demo.mp4)　はじめる → 始め方ガイド → 録音 → 処理中 → 確認と修正（件数を直す・話した内容を見る） → 続けて話す（付け足し） → 保存完了 → LINE・メールで送る → ホーム → 日報一覧 → 通知

画像と動画は、iOS シミュレータで撮影用のテスト（`app/integration_test/`）を動かして自動で作っています。AWS・Claude・Firebase は偽物に差し替え、データはすべて架空です。

```bash
cd app
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/screenshots_test.dart -d <シミュレータ>
bash integration_test/record_demo.sh <シミュレータの UDID>
```

## 構成

```mermaid
flowchart LR
  App["Flutter アプリ<br/>（iOS / Android）"]
  Auth["Firebase Authentication<br/>（匿名 → Apple / Google 連携）"]
  APIGW["API Gateway<br/>（HTTP API）"]
  Api["Lambda<br/>FastAPI"]
  S3[("S3<br/>音声・文字起こし<br/>7日で自動削除")]
  Tr["Amazon Transcribe<br/>（日本語）"]
  EB["EventBridge<br/>文字起こし完了"]
  Proc["Lambda<br/>日報づくり"]
  DB[("DynamoDB<br/>日報・利用回数・端末")]
  Claude["Claude API<br/>（項目ごとに整理）"]
  FCM["Firebase Cloud Messaging<br/>（APNs 経由）"]
  SSM[("SSM パラメータストア<br/>SecureString")]

  App -- "ID トークン" --> APIGW --> Api
  App -. ログイン .-> Auth
  App -- "署名付きフォームで音声を直接アップロード（4MBまで）" --> S3
  Api --> S3
  Api --> Tr --> S3
  Tr --> EB --> Proc
  Api --> DB
  Proc --> Claude
  Proc --> DB
  Proc --> FCM -- "日報ができました" --> App
  Api -. 鍵 .-> SSM
  Proc -. 鍵 .-> SSM
```

録音 → アップロード → 文字起こし → 整理 → 保存までを AWS 側で進めるので、アプリの画面を閉じても日報はできあがります。できあがったら通知でお知らせします。

## 技術スタック

| 分野 | 使っているもの |
| --- | --- |
| アプリ | Flutter（Dart）、Riverpod、record、flutter_svg、pdf / printing、share_plus |
| ログイン | Firebase Authentication（匿名、Sign in with Apple、Google） |
| 通知 | Firebase Cloud Messaging（HTTP v1、Firebase Installation ID 宛て） |
| API | Python 3.12、FastAPI、Mangum、Pydantic |
| AI | Claude API（構造化出力。モデルはデプロイ時に切り替え可能） |
| AWS | Lambda（arm64）、API Gateway、S3、Transcribe、EventBridge、DynamoDB、SSM パラメータストア |
| インフラ | AWS SAM（infra/template.yaml） |
| 品質 | pytest、flutter test、flutter analyze、gitleaks、GitHub Actions |

## 工夫した点

- **匿名で始めて、あとから連携**：最初は登録もログインもいりません。機種変更に備えたくなったら Apple / Google と連携します。連携はユーザー ID を変えない「link」なので、それまでの日報がそのまま残ります。入れ直したあとは「連携済みのアカウントでログイン」（sign in）で以前の日報に戻れます。
- **利用回数はサーバー側で制限（1人1日10回）**：アプリ側で数えると、改造や API の直接呼び出しで抜けられます。お金がかかる処理（文字起こし・AI）の手前で、DynamoDB の条件付き更新で数えます。同時に押しても上限を超えません。
- **秘密情報は SSM SecureString に保存**：Claude の API キーと通知送信用の鍵は、コードにも設定ファイルにも置きません。読めるのは許可した Lambda だけです。
- **音声は7日で自動削除**：S3 のライフサイクルで、音声と文字起こしのファイルを7日で消します。「すべて削除」で日報・音声・ログイン情報もまとめて消せます。
- **他人の日報には 404 を返す**：403 ではなく 404 にして、「その ID の日報が存在する」こと自体を漏らしません。
- **通知には日報の内容を出さない**：通知はロック画面に出るので、文面は「日報ができました／タップして確認しましょう」だけです。
- **gitleaks で秘密情報の混入を検査**：手元の pre-commit フックと GitHub Actions の両方で、履歴まで含めて検査します。
- **安いモデルでも品質を確かめてから切り替え**：架空の日報5本で3つのモデルを比べ（`api/scripts/compare_models.py`）、日付や数字の正しさを保てることを確かめてから、1回あたりの費用が最も安いモデルにしています。

## ローカルでの動かし方

### API のテスト

```bash
cd api
python3.12 -m venv .venv && source .venv/bin/activate
pip install -r requirements-dev.txt
pytest -q
```

テストでは Claude・Transcribe・FCM・DynamoDB をすべて偽物に差し替えるので、AWS や外部の API は呼びません。

### アプリのテスト

```bash
cd app
cp lib/firebase_options.dart.example lib/firebase_options.dart   # 仮の設定（テストだけ通る）
flutter pub get
flutter analyze
flutter test
```

実機やシミュレータで動かすときは、自分の Firebase プロジェクトで `flutterfire configure` を実行して、本物の設定を作ってください（生成されるファイルはコミットしません）。

### AWS へのデプロイ

デプロイは手元から行います（GitHub に AWS の鍵は置きません）。先に、次の SSM パラメータ（SecureString）を作っておきます。値はここには書きません。

| パラメータ名 | 中身 |
| --- | --- |
| `/hanasu-nippo/claude-api-key` | Claude API のキー |
| `/hanasu-nippo/fcm-service-account` | 通知送信用のサービスアカウント（JSON） |

```bash
cd infra
sam build
sam deploy --stack-name hanasu-nippo --resolve-s3 --capabilities CAPABILITY_IAM \
  --parameter-overrides FirebaseProjectId=<自分の Firebase プロジェクト ID>
```

使う Claude のモデルは `ClaudeModel`、1日の上限回数は `DailyLimit` のパラメータで変えられます。

## 今後の予定

- Google Play での公開
- 利用規約・プライバシーポリシーの公開ページ
- 週・月のまとめ（売上の推移など）
- 話し方のくせに合わせた、聞き間違いの補正

## ディレクトリ

```
app/     Flutter アプリ
api/     FastAPI（Lambda で動く API と、日報づくりの処理）
infra/   AWS SAM のテンプレート
docs/    README で使う画像
```

テストやデモの例は、すべて架空の内容です。

## ライセンス

[MIT](LICENSE) © 2026 Hidetoshi Ishibashi

アプリに入れているフォント（Zen Kaku Gothic New、Shippori Mincho B1）は SIL Open Font License 1.1 です（[app/assets/fonts/](app/assets/fonts/)）。
