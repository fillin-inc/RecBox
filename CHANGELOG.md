# 変更履歴

このプロジェクトの主な変更を記録します。

書式は [Keep a Changelog](https://keepachangelog.com/ja/1.1.0/) に従い、バージョン番号は [Semantic Versioning](https://semver.org/lang/ja/) に従います。

## [Unreleased]

### 変更

- アプリ名を `RecBox` から `RecFrame` に変更しました。他社の登録商標「RECBOX」と名前が重なるためです。
  - アプリは `RecFrame.app`、Release の zip は `RecFrame-<tag>-macos-arm64.zip` になります。
  - バンドル ID は `com.fillin-inc.RecFrame` になります。
  - リポジトリ名を `fillin-inc/RecFrame` に変更しました。
  - 以前の `RecBox.app` は、「アプリケーション」フォルダから削除してください。

## [1.0.0] - 2026-12-01

CLI の `recbox` を、メニューバーに常駐する Mac アプリ `RecBox.app` に作り替えました。CLI は提供しなくなります。

### 追加

- メニューバーアプリ `RecBox.app` を追加しました。
  - Dock と Cmd-Tab には出ません。
  - 起動直後はアイコンだけを出し、メニューの「録画範囲を表示」で表示します。
- メニューから次の設定を変えられるようにしました。
  - ディスプレイ: 「自動」または個別のディスプレイ
  - 出力サイズ: HD / FHD / QHD / 4K / 8K。既定は FHD です。
  - 背景の暗さ: 5 段階
  - 録画範囲を表示している間に変えると、その場で反映します。
- OBS のクロップ値 4 つを、メニューの中のボタンで 1 つずつコピーできるようにしました。コピーしてもメニューは閉じません。
- 「ディスプレイ」のサブメニューを開いている間は、各画面に番号を出すようにしました。メニューの項目と画面の対応が分かります。
- ディスプレイの抜き差しや解像度の変更に追従するようにしました。
  - 録画範囲を表示しているディスプレイが外れたときや、選んだサイズが収まらなくなったときは、表示を隠します。
  - そのときは、メニューバーのアイコンとメニューの通知の行で知らせます。
- 起動中にもう一度アプリを開くと、メニューバーのアイコンからメニューを開くようにしました。
- アプリのアイコンを追加しました。
- `scripts/build-app.sh` を追加しました。Xcode なしで `RecBox.app` を組み立て、ad-hoc 署名します。
- Release に、`RecBox.app` の zip (`RecBox-<tag>-macos-arm64.zip`) と SHA-256 を添付するようにしました。

### 変更

- ライセンスを MIT License に変更しました。
- 出力サイズの既定を、「ディスプレイに収まる最大の 16:9」から FHD に変えました。
- リポジトリ名を `fillin-inc/RecBox` に変更しました。

### 削除

- CLI の `recbox` と、そのオプションを削除しました。
  - 削除したオプション: `--display` / `--output` / `--dim` / `--list` / `--help` / `--version`
  - v0.2.0 以前の Release は残します。
- 出力サイズの「自動」を削除しました。

## [0.2.0] - 2026-08-14

### 追加

- `--output` にプリセット名 (HD / FHD / QHD / 4K / 8K など) を指定できるようにしました。

## [0.1.0] - 2026-08-14

最初のリリースです。

### 追加

- 録画範囲を可視化する CLI `recbox` を追加しました。
  - 指定したディスプレイに、物理ピクセル換算で指定サイズの録画範囲を表示します。範囲の外側は暗くします。
  - OBS のクロップ値を出力します。
- 次のオプションを追加しました。
  - `--display`: ディスプレイを選ぶ
  - `--list`: ディスプレイの一覧を表示する
  - `--output`: 出力サイズを幅と高さで指定する
  - `--dim`: 背景の暗さを指定する
  - `--help` / `--version`
- ディスプレイ構成の変更に追従するようにしました。
- Ctrl-C で確実に表示を消すようにしました。

[Unreleased]: https://github.com/fillin-inc/RecFrame/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/fillin-inc/RecFrame/compare/v0.2.0...v1.0.0
[0.2.0]: https://github.com/fillin-inc/RecFrame/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/fillin-inc/RecFrame/releases/tag/v0.1.0
