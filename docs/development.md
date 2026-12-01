# 開発ガイド

RecFrame の開発に必要な手順をまとめます。設計の詳細は [`specs/recframe.md`](specs/recframe.md) を参照してください。

## 必要なもの

- macOS 26 以降
- Swift 6.2 以降(Command Line Tools に含まれるもの)。Xcode は不要です。

外部の Swift パッケージには依存していません。

## よく使うコマンド

```sh
swift build                                          # デバッグビルド
swift build -c release                               # リリースビルド
swift test                                           # 自動テスト
swift format lint --strict --recursive Sources Tests # lint
swift format --in-place --recursive Sources Tests    # 自動整形
scripts/build-app.sh                                 # .build/RecFrame.app を組み立てて ad-hoc 署名する
```

`scripts/build-app.sh` は、`swift build -c release` の成果物から `.build/RecFrame.app` を組み立てます。`swift build` に追加のフラグを渡したいときは、環境変数 `SWIFT_BUILD_FLAGS` で渡します。

```sh
SWIFT_BUILD_FLAGS="--build-system native" scripts/build-app.sh
```

lint・リリースビルド・テスト・`.app` の組み立ては、GitHub Actions([`.github/workflows/ci.yml`](../.github/workflows/ci.yml))でも実行します。

## テストの方針

自動テストの対象は、画面を必要としない純粋な計算に限っています。サイズと crop 値の計算、状態の遷移、メニューの組み立てなどです。

メニューバーのアイコンとメニュー、録画範囲の描画、ディスプレイの扱いは、自動テストでは確認できません。これらを変更したときは、仕様の「17. 手動テスト項目」を実機で確認してください。

## アプリのアイコン

`scripts/build-app.sh` は、`packaging/AppIcon.png`(1024×1024)から `.icns` を作って `.app` に組み込みます。

アイコンを差し替えるときは、次のどちらかを行い、生成した PNG をコミットします。CI ではアイコンのスクリプトを実行しません。

- `packaging/AppIcon.png` を別の画像に置き換える
- `scripts/make-icon.swift` を直して、`swift scripts/make-icon.swift` で作り直す

## リリース

バージョンは `Sources/recframe/Version.swift` の `recframeVersion` を唯一の正とし、手で更新します。

1. `recframeVersion` と [`CHANGELOG.md`](../CHANGELOG.md) を更新する PR を `main` にマージします。
2. そのコミットに `v<version>` のタグを打って push します。

```sh
git tag v<version>
git push origin v<version>
```

タグを push すると、[`.github/workflows/release.yml`](../.github/workflows/release.yml) がテスト、`.app` の組み立て、zip の作成、Release の作成までを行います。

- タグは `main` に含まれるコミットにだけ打てます。含まれないタグでは workflow が失敗します。
- `recframeVersion` とタグが一致しない場合も、ビルドの前に workflow が失敗します。
- 成果物は `RecFrame-<tag>-macos-arm64.zip`(`ditto -c -k --keepParent` で圧縮したもの)と、その SHA-256 です。
