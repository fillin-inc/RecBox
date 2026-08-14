# recbox

macOS のディスプレイ上に、物理ピクセル換算で指定サイズ(既定は 16:9 最大)の録画領域を可視化する CLI ツール。

OBS ではディスプレイ全体をキャプチャし、`recbox` が示す領域だけをクロップして録画する。**`recbox` 自身は録画を行わない**。

```
4K ディスプレイ: 3840x2160

┌────────────────────────────────────────┐
│             半透明の暗幕               │
│       ┌──────────────────────┐         │
│       │   録画領域            │         │
│       │   1920x1080           │         │
│       └──────────────────────┘         │
│             半透明の暗幕               │
└────────────────────────────────────────┘
```

録画領域内は完全に透明で、背面のアプリを通常どおり操作できる。領域の境界は暗幕のエッジで示し、枠線は描画しない(枠線を領域の内側に描くと録画に映り込むため)。

**常駐しない**ことを最優先の設計制約としている。メニューバーにも Dock にも現れず、必要なときだけ起動し、Ctrl-C で確実に消える。設定の永続化も自動起動も行わない。

## 動作要件

- macOS 26.0 以降
- GUI セッション(SSH 越しやログイン画面では動作しない)
- 画面収録権限は**不要**(画面に描画するだけのため)

## インストール

### Release から入手する (推奨)

private リポジトリのため `gh` CLI を使う。

```sh
gh release download --repo fillin-inc/recbox --pattern 'recbox-*-macos-*.tar.gz' --dir "$TMPDIR"
tar -xzf "$TMPDIR"/recbox-*-macos-*.tar.gz -C "$TMPDIR"
install -m 755 "$TMPDIR/recbox" /usr/local/bin/recbox
```

配布バイナリは **Apple Silicon (arm64) 向けのみ**で、署名は ad-hoc(notarization していない)。そのため**ブラウザ経由でダウンロードすると quarantine 属性が付き、Gatekeeper に止められる**。上記の `gh release download` なら quarantine は付かない。ブラウザで取得した場合は展開後に属性を外す。

```sh
xattr -d com.apple.quarantine ./recbox
```

### ソースからビルドする

Xcode は不要で、CommandLineTools だけで完結する。

```sh
swift build -c release
install -m 755 .build/release/recbox /usr/local/bin/recbox
```

## 使い方

```
recbox [--display <name|index>] [--output <WxH|preset>] [--dim <0.0-1.0>]
recbox --list
recbox --help
recbox --version
```

| オプション | 既定値 | 説明 |
|---|---|---|
| `--display <name\|index>` | 自動選択 | 対象ディスプレイ。名前の部分一致(大文字小文字無視)または `--list` の番号 |
| `--output <WxH\|preset>` | auto | 録画領域の物理ピクセルサイズ。例 `1920x1080` / `4K` |
| `--dim <0.0-1.0>` | `0.5` | 領域外を覆う黒の不透明度 |
| `--list` | — | 接続中のディスプレイを一覧表示して終了 |
| `--help` | — | 使い方を表示して終了 |
| `--version` | — | バージョンを表示して終了 |

`--display` を省略すると、接続中のディスプレイのうち**物理ピクセル数が最大**のものが選ばれる。`--output` を省略すると、対象ディスプレイの横幅目一杯を 16:9 で確保する。

- `--output` の幅・高さは **2 以上の偶数**(コーデックの偶数要件)。アスペクト比は 16:9 に限らず任意
- `--output` にはプリセット名も指定できる(下表、**大文字小文字は無視**)
- `--dim` は **0.0 以上 1.0 以下**。範囲外は clamp せずエラーになる
- `--display <番号>` の番号は実行間で同じディスプレイを指す保証がないため、使う前に毎回 `--list` を実行する。安定した指定が要る場合は名前で指定する

### `--output` のプリセット

| プリセット | サイズ |
|---|---|
| `HD` / `720p` | 1280x720 |
| `FHD` / `1080p` | 1920x1080 |
| `QHD` / `1440p` | 2560x1440 |
| `4K` / `2160p` | 3840x2160 |
| `8K` / `4320p` | 7680x4320 |

`recbox --output 4K` は `recbox --output 3840x2160` と完全に同じ意味になる(対象ディスプレイに収まらなければ同じくエラー)。

`2K` は DCI 2K(2048x1080)と 2560x1440 のどちらを指すか用法が割れるため**あえて用意していない**。2560x1440 は `QHD` / `1440p`、2048x1080 は `WxH` で直接指定する。同様に `4K` は UHD(3840x2160)を指し、DCI 4K(4096x2160)は `WxH` で直接指定する。

起動すると、OBS のクロップフィルタにそのまま入力できる値が表示される。

```
$ recbox --output 1920x1080
Display:  LG UltraFine  3840x2160 (scale 2.0x)
Guide:    1920x1080 px, centered
OBS Crop  Left: 960  Top: 540  Right: 960  Bottom: 540
Output:   1920x1080

Ctrl-C to quit.
```

```
$ recbox --list
1. Built-in Retina Display   3024x1964  (1512x982 pt @2.0x)
2. LG UltraFine              3840x2160  (1920x1080 pt @2.0x)  [default]
```

Ctrl-C(SIGINT)または SIGTERM で終了する。プロセスが終了すればオーバーレイも必ず消える。

### exit code

| code | 条件 |
|---|---|
| 0 | 正常終了(Ctrl-C / SIGTERM による終了を含む) |
| 1 | 引数エラー、ディスプレイ解決失敗、指定サイズが対象ディスプレイに収まらない |

## OBS の設定手順

1. 設定 → 映像 → 基本解像度・出力解像度を `--output` と同じ値にする
2. ソースに「macOS スクリーンキャプチャ」を追加し、方式を「ディスプレイキャプチャ」、対象を `recbox` で指定したディスプレイにする
3. ソースを右クリック → フィルタ → 「クロップ/パッド」を追加し、`recbox` が表示した Left / Top / Right / Bottom を入力する
4. `recbox` を起動したまま OBS のプレビューを確認し、ガイドの内側と一致することを確認する

暗幕は録画領域の外側にしかないため、録画には映り込まない。

## 既知の制限

- GUI セッションが必要。SSH 越しやログイン画面では動作しない
- ターミナルを 1 タブ占有する(`&` でバックグラウンドに送ることは可能)
- ガイドは中央固定で、任意位置への移動はできない
- ディスプレイ 1 枚につき 1 プロセス。同時に複数のガイドを出すことはできない

## 開発

```sh
swift build                                          # デバッグビルド
swift test                                           # 自動テスト
swift format lint --strict --recursive Sources Tests # lint
swift format --in-place --recursive Sources Tests    # 自動整形
```

自動テストの対象は画面を必要としない純粋な計算(サイズ算出 / crop 値算出 / 引数パース)に限定している。ディスプレイ解決とオーバーレイ描画は [`docs/specs/recbox.md`](docs/specs/recbox.md) の「15. 手動テスト項目」を実機で確認する。

上記 3 コマンドは GitHub Actions([`.github/workflows/ci.yml`](.github/workflows/ci.yml))でも実行される。

### リリース

バージョンの正は `Sources/recbox/Version.swift` の `recboxVersion` で、**手で更新する**。

1. `Version.swift` を新しいバージョンに更新する PR を `main` にマージする
2. そのコミットに `v<version>` のタグを打って push する

```sh
git tag v0.1.0
git push origin v0.1.0
```

タグを push すると [`.github/workflows/release.yml`](.github/workflows/release.yml) が build → test → Release 作成まで行う。

- タグは `main` に含まれるコミットにのみ打つ(含まれないタグは workflow が検証して失敗する)
- `Version.swift` の値とタグが食い違う場合も、ビルド前に workflow が失敗する
- 成果物は `recbox-<tag>-macos-arm64.tar.gz` と SHA-256 チェックサム

- 詳細仕様: [`docs/specs/recbox.md`](docs/specs/recbox.md)
- エージェント向けガイドライン: [`AGENTS.md`](AGENTS.md)

## ライセンス

Copyright (c) 2026 株式会社フィルイン (fillin Inc.) All rights reserved.

社内利用限定のプロプライエタリソフトウェアです。詳細は [`LICENSE`](LICENSE) を参照してください。
