# AGENTS.md

このファイルは AI コーディングエージェント(Claude Code / Codex / Antigravity CLI / GitHub Copilot 等)向けの汎用ガイドラインです。

## 言語

- エージェントの応答は日本語で行う。
- 日本語プロジェクトでは、コミットメッセージ・PR タイトル / 本文・ドキュメントなど成果物も日本語で統一する。

## リポジトリ概要

`recframe`(成果物は `RecFrame.app`)— macOS のディスプレイ上に、物理ピクセル換算で指定サイズ(既定は FHD)の録画領域を可視化するメニューバーアプリ。

OBS ではディスプレイ全体をキャプチャし、本アプリが示す領域だけをクロップして録画する。本アプリ自身は録画を行わない。

メニューバーにだけアイコンを出し(`LSUIElement`、Dock にも Cmd-Tab にも現れない)、ディスプレイ・出力サイズ・背景の暗さはメニューから選ぶ。「RecFrame を終了」で録画範囲の表示とアイコンが確実に消えることを重視する。設定の永続化・自動起動・CLI インターフェースは持たない(CLI 版は v0.2.0 まで)。

詳細仕様は `docs/specs/recframe.md` を参照する。

## 技術スタック

- 言語: Swift 6.2+
- フレームワーク: AppKit / CoreGraphics / QuartzCore(SwiftUI は使わない)
- ビルドシステム: Swift Package Manager(Xcode 不要、CommandLineTools のみで完結)
- 対応 OS: macOS 26.0 以降
- テスト: Swift Testing(`swift test`)
- lint / format: `swift format`(設定は `.swift-format`)
- CI: GitHub Actions(`.github/workflows/ci.yml`、`macos-26` runner で lint → build → test → .app の組み立て)。`release.yml` が `v*` タグから Release を発行
- 外部依存: なし(テスト / lint もツールチェーン同梱のものだけを使い、package 依存は増やさない)
- 成果物: `RecFrame.app`(`scripts/build-app.sh` が `.build/RecFrame.app` に組み立てる。中の実行ファイルは 1 つ、ad-hoc 署名)。配布は `v*` タグ push で `release.yml` が zip を GitHub Release に添付する
- ライセンス: MIT(`LICENSE` を参照)

## ビルド・開発コマンド

```sh
swift build -c release                               # リリースビルド(Xcode なしで成功すること)
swift build                                          # デバッグビルド
swift test                                           # 自動テスト
swift format lint --strict --recursive Sources Tests # lint
swift format --in-place --recursive Sources Tests    # 自動整形
scripts/build-app.sh                                 # .build/RecFrame.app を組み立てて ad-hoc 署名(追加ビルドフラグは環境変数 SWIFT_BUILD_FLAGS)
```

- 自動テストの対象は**画面を必要としない純粋な計算**に限定する(サイズ算出 / crop 値算出 / 状態遷移 / メニューの組み立て)。`NSScreen` / `CGDisplay` / `NSPanel` に触れる層は自動テストの対象外とし、ディスプレイ情報を引数で受け取る純粋関数と薄いブリッジ層に分けて書く。詳細は `docs/specs/recframe.md` の「§14.3 自動テストの方針」を参照する。
- executable target を `.testTarget` の依存に直接指定し、`@testable import recframe` でテストする。ライブラリ target への分割は行わない。

## コミット指針

- **Conventional Commits** 形式を使用する。
  - `feat:` — 新機能
  - `fix:` — バグ修正
  - `docs:` — ドキュメント
  - `refactor:` — リファクタリング
  - `chore:` — その他の変更
- コミットメッセージは日本語をデフォルトとする。
- コミット粒度は細かくて良い。PR は squash-and-merge で単一コミットに丸められる前提のため、PR 単位で成立していれば良い。
- 必要な場合は `Co-authored-by` トレーラーを末尾に付与する(使用するエージェントに応じた値を設定する)。

## PR 作成ルール

- PR タイトルも **Conventional Commits** 形式に寄せる(squash-and-merge 後のコミットメッセージがそのまま PR タイトルになるため)。
- issue 駆動の PR は本文に `Closes #N`(または `Fixes #N`)を必ず含め、マージ時に自動で close されるようにする。
- マージ方式は **squash-and-merge** をデフォルトとする。
- **1 PR = 1 目的**。1 つの PR で複数の論点を混ぜない。

### umbrella 型 issue の PR オーケストレーション

親 issue に複数の子 issue(sub-issues)がぶら下がる **umbrella 型**の構成では、次の手順で PR をスタックして作業を進める。

1. 親 issue に対応する**親 PR** を先に用意する(base = `main`)。
2. 各子 issue に対応する**子 PR** は、**親 PR の feature ブランチを base に向けて**作成する(`main` には直接向けない)。子 issue の起票時に「base は main」と指示されていても、親 PR が open な間は親ブランチを base にする。
3. 子 PR を**親 PR に順次マージ**しながら作業を進める(親 PR の差分が umbrella の全体像を常に表す状態を維持する)。
4. すべての子 PR がマージされたら、最終的に親 PR を `main` にマージする。

これにより、レビュアーは親 PR で umbrella の全体像を、各子 PR で 1 目的単位の差分を、それぞれ独立した粒度で確認できる。

## Git 運用ルール

- ブランチモデルは **GitHub Flow** を採用する(`main` は常時デプロイ可能に保ち、機能開発はブランチ + PR で進める)。
- 何らかの変更を加える場合は**必ず**ブランチを切ってから作業を開始する(`main` 上での直接コミット・直接 push は禁止)。
- ブランチ命名規則は Conventional prefix + slug とする。
  - `feat/` — 新機能追加
  - `fix/` — バグ修正
  - `docs/` — ドキュメント更新
  - `refactor/` — リファクタリング
  - `chore/` — その他の変更
- issue ベースで開発する場合はブランチ名に issue 番号を含める(例: `feat/136-agents-base-md`)。issue が無い ad-hoc な作業では issue 番号を省略して `<type>/<slug>` とする。

## 品質ゲート

- プロジェクト独自の lint / test / format コマンド(例: `make lint` / `pnpm check` / `vp check`)が存在する場合は、コミット前 / PR 化前に必ず実行する。
- 本リポジトリでは以下 3 つの成功をコミット前 / PR 化前の必須条件とする(CI と同じ内容)。

  ```sh
  swift format lint --strict --recursive Sources Tests
  swift build -c release
  swift test
  ```

- GUI 挙動(オーバーレイ表示・クリック透過・メニューバーのアイコンとメニュー・Dock 非表示)は CI では検証できないため、描画まわりを変更した場合は `docs/specs/recframe.md` の「§17 手動テスト項目」を実機で確認し、確認結果を PR 本文に書く。

## GitHub 参照

- GitHub 関連の操作(issue / PR / checks / releases の取得・作成・更新など)は **`gh` CLI を優先利用する**。Web UI 経由の手動操作や、生の REST / GraphQL 呼び出しより `gh` コマンドを先に検討する。
- issue / PR の URL を与えられた場合も `gh` 経由で情報取得する。

## セキュリティ

- API キー、トークンなどの機密情報をコミットしない。
- `.env` ファイルや認証情報は `.gitignore` に追加する。
- スキル / プロンプト内で機密情報を扱う場合は環境変数を使用する。
