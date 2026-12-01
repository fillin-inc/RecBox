<p align="center">
  <img src="packaging/AppIcon.png" width="128" height="128" alt="RecBox のアイコン">
</p>

# RecBox

macOS のディスプレイ上に、物理ピクセル換算で指定サイズ(既定は FHD)の録画領域を可視化するメニューバーアプリ。

OBS ではディスプレイ全体をキャプチャし、RecBox が示す領域だけをクロップして録画する。**RecBox 自身は録画を行わない**。

```
4K ディスプレイ: 3840x2160

┌────────────────────────────────────────┐
│             半透明の背景               │
│       ┌──────────────────────┐         │
│       │   録画領域            │         │
│       │   1920x1080           │         │
│       └──────────────────────┘         │
│             半透明の背景               │
└────────────────────────────────────────┘
```

録画領域内は完全に透明で、背面のアプリを通常どおり操作できる。領域の境界は背景のエッジで示し、枠線は描画しない(枠線を領域の内側に描くと録画に映り込むため)。

メニューバーにアイコンだけが出て、Dock にも Cmd-Tab にも現れない。設定の保存や自動起動は行わない。

## 動作要件

- macOS 26.0 以降(Apple Silicon)
- GUI セッション(SSH 越しやログイン画面では動作しない)
- 画面収録権限は**不要**(画面に描画するだけのため)

## 入手

private リポジトリのため `gh` CLI を使う。`gh` で取得すると quarantine 属性が付かず、追加の許可なしで起動できる。

```sh
dir=$(mktemp -d)
gh release download --repo fillin-inc/RecBox --pattern 'RecBox-*-macos-arm64.zip' --dir "$dir"
ditto -x -k "$dir"/RecBox-*-macos-arm64.zip /Applications
rm -rf "$dir"
```

配布する `RecBox.app` は **Apple Silicon (arm64) 向けのみ**で、署名は ad-hoc(notarization していない)。

### ブラウザで取得した場合

ブラウザで zip をダウンロードして展開すると quarantine 属性が付き、初回起動で止められる。次の手順で許可する。

1. `RecBox.app` を `/Applications` に置き、一度開く(「開けません」と止められる)
2. システム設定 → プライバシーとセキュリティ を開く
3. 下の方に出る `RecBox` についての項目で「このまま開く」を押す

「このまま開く」は、一度止められたあとにしか現れない。

### SHA-256 の確認

Release には zip と一緒に `.sha256` ファイルも添付されている。zip と同じディレクトリに取得して確認できる。

```sh
gh release download --repo fillin-inc/RecBox --pattern 'RecBox-*-macos-arm64.zip*' --dir .
shasum -a 256 -c RecBox-*-macos-arm64.zip.sha256
```

## 更新

1. 起動中の RecBox を、メニューの「RecBox を終了」で終了する
2. `/Applications/RecBox.app` を削除する
3. 新しい版を「入手」の手順で展開する

上書き展開すると古いファイルが残り、バンドルの署名と食い違うおそれがあるため、必ず削除してから展開する。

## 使い方

1. `RecBox.app` を起動する(Spotlight / Finder / Launchpad から)。メニューバーにアイコンが出る。録画範囲はまだ出ない
2. アイコンをクリックしてメニューを開き、ディスプレイ・出力サイズ・背景の暗さを選ぶ(既定のままでもよい)
3. メニューの「OBS クロップ値」と「出力サイズ」を OBS に入力する(下の「OBS の設定手順」)
4. 「録画範囲を表示」を選ぶと録画範囲が出る。録画する
5. 「録画範囲を隠す」で録画範囲の表示だけを消せる。アプリは起動したまま残り、再び「録画範囲を表示」で同じ設定に戻る
6. 「RecBox を終了」(⌘Q)でアプリを終了する。録画範囲の表示とアイコンも消える

| メニュー | 選択肢 | 既定値 |
|---|---|---|
| ディスプレイ | 自動(物理ピクセル数が最大のもの)/ 接続中のディスプレイ | 自動 |
| 出力サイズ | `HD` 1280x720 / `FHD` 1920x1080 / `QHD` 2560x1440 / `4K` 3840x2160 / `8K` 7680x4320 | `FHD` |
| 背景の暗さ | 20% / 35% / 50% / 65% / 80% | 50% |

- 対象ディスプレイに収まらないプリセットは選べない(グレーアウト)
- 設定は保存されない。起動のたびに既定値から始まる
- 「OBS クロップ値」(左 / 上 / 右 / 下)と「出力サイズ」の各行にある「コピー」ボタンは、メニューを開いたまま続けて押せる。値は録画範囲を表示する前から表示される
- 表示中に対象ディスプレイが外れると録画範囲が隠れ、アイコンとメニュー先頭の `⚠` 行で知らされる

メニューバーのアイコンが他の項目やノッチに隠れて見えないときは、`RecBox.app` をもう一度開くと、メニューバーのアイコンからメニューが開く(アイコンが隠れているときは、メニューが見えない位置に出るか、出ないことがある。その場合はアクティビティモニタなどで RecBox を終了する)。

## OBS の設定手順

1. 設定 → 映像 → 基本解像度・出力解像度を、RecBox のメニューの「出力サイズ」と同じ値にする
2. ソースに「macOS スクリーンキャプチャ」を追加し、方式を「ディスプレイキャプチャ」、対象を RecBox で選んだディスプレイにする
3. ソースを右クリック → フィルタ → 「クロップ/パッド」を追加し、RecBox のメニューの左 / 上 / 右 / 下をコピーして入力する
4. RecBox で「録画範囲を表示」し、OBS のプレビューがガイドの内側と一致することを確認する

背景は録画領域の外側にしかないため、録画には映り込まない。

## 既知の制限

- GUI セッションが必要。SSH 越しやログイン画面では動作しない
- ノッチ付きディスプレイなどでアイコンが隠れることがある(上記のとおり、アプリを再度開けばメニューを操作できる)
- ガイドは中央固定で、任意位置への移動はできない
- 同時に複数のディスプレイへガイドを出すことはできない
- クロップ値のコピーボタンはキーボード操作では選べない(マウス / トラックパッドで操作する)

## 開発

Xcode は不要で、CommandLineTools だけで完結する。

```sh
swift build                                          # デバッグビルド
swift test                                           # 自動テスト
swift format lint --strict --recursive Sources Tests # lint
swift format --in-place --recursive Sources Tests    # 自動整形
scripts/build-app.sh                                 # .build/RecBox.app を組み立てて ad-hoc 署名
```

`scripts/build-app.sh` は `swift build -c release` の成果物から `.build/RecBox.app` を作る。`swift build` に追加のフラグを渡したいときは環境変数 `SWIFT_BUILD_FLAGS` で渡す。

自動テストの対象は画面を必要としない純粋な計算(サイズ算出 / crop 値算出 / 状態遷移 / メニューの組み立て)に限定している。メニューバーのアイコンとメニュー、オーバーレイ描画、ディスプレイ解決は [`docs/specs/recbox.md`](docs/specs/recbox.md) の「17. 手動テスト項目」を実機で確認する。

アプリのアイコンは `packaging/AppIcon.png`(1024x1024)から `scripts/build-app.sh` が `.icns` を作って組み込む。アイコンを差し替えるときは、`packaging/AppIcon.png` を置き換えるか、`scripts/make-icon.swift` を直して `swift scripts/make-icon.swift` で作り直し、生成した PNG をコミットする(CI ではスクリプトを実行しない)。

`swift format lint` / `swift build -c release` / `swift test` / `scripts/build-app.sh` は GitHub Actions([`.github/workflows/ci.yml`](.github/workflows/ci.yml))でも実行される。

### リリース

バージョンの正は `Sources/recbox/Version.swift` の `recboxVersion` で、**手で更新する**。

1. `Version.swift` を新しいバージョンに更新する PR を `main` にマージする
2. そのコミットに `v<version>` のタグを打って push する

```sh
git tag v<version>
git push origin v<version>
```

タグを push すると [`.github/workflows/release.yml`](.github/workflows/release.yml) が test → `.app` の組み立て → zip 作成 → Release 作成まで行う。

- タグは `main` に含まれるコミットにのみ打つ(含まれないタグは workflow が検証して失敗する)
- `Version.swift` の値とタグが食い違う場合も、ビルド前に workflow が失敗する
- 成果物は `RecBox-<tag>-macos-arm64.zip`(`ditto -c -k --keepParent` で圧縮)と SHA-256 チェックサム

## 関連文書

- 変更履歴: [`CHANGELOG.md`](CHANGELOG.md)
- 詳細仕様: [`docs/specs/recbox.md`](docs/specs/recbox.md)
- エージェント向けガイドライン: [`AGENTS.md`](AGENTS.md)

## ライセンス

[MIT License](LICENSE) で公開しています。

Copyright (c) 2026 fillin Inc.
