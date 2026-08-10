# recbox 実装仕様

## 1. 目的

macOS のディスプレイ上に、物理ピクセル換算で指定サイズ (既定は 16:9 最大) の録画領域を可視化する CLI ツール。

OBS ではディスプレイ全体をキャプチャし、本ツールが示す領域だけをクロップして録画する。本ツール自身は録画を行わない。

由来: `dotfiles` の `.hammerspoon/recording_guide.lua` (Lua 401 行) から録画機能とメニューバー常駐を除き、CLI として再実装したもの。

## 2. 設計方針

**常駐しないこと**が最優先の設計制約である。メニューバーにも Dock にも一切現れず、必要なときだけ起動し、Ctrl-C で確実に消える。

この制約から、以下がすべて不要になる。

- メニューバー (`NSStatusItem`)
- 設定の永続化 (`UserDefaults`)
- 自動起動 (`SMAppService` / LaunchAgent)
- 多重起動防止のグローバル状態管理

設定は起動引数で完結し、プロセスが死ねばオーバーレイも必ず消える。

## 3. スコープ外

- 録画機能 (OBS に一本化する)
- 常駐 / 自動起動 / メニューバー UI
- 仮想ディスプレイの作成、`CGVirtualDisplay` などの非公開 API
- 他アプリのウィンドウを自プロセス内に埋め込む機能
- ガイド領域のドラッグ移動 (常に中央固定)
- Developer ID 署名 / notarization / App Store 配布
- 複数ディスプレイへの同時表示

## 4. 動作概要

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

録画領域内は完全に透明で、背面のアプリを通常どおり操作できる。領域の境界は暗幕のエッジで示し、**枠線は描画しない**。

枠線を描かないのは、OBS が中央領域だけをクロップする以上、暗幕は録画に映り込まないが、枠線を領域の内側に描くと映り込むためである。

## 5. CLI インターフェース

### 5.1 書式

```
recbox [--display <name|index>] [--output <WxH>] [--dim <0.0-1.0>]
recbox --list
recbox --help
```

### 5.2 オプション

| オプション | 既定値 | 説明 |
|---|---|---|
| `--display <name\|index>` | 自動選択 | 対象ディスプレイ。名前の部分一致 (大文字小文字無視) または `--list` の番号 |
| `--output <WxH>` | auto | 録画領域の物理ピクセルサイズ。例 `1920x1080` |
| `--dim <0.0-1.0>` | `0.5` | 領域外を覆う黒の不透明度 |
| `--list` | — | 接続中のディスプレイを一覧表示して終了 |
| `--help` | — | 使い方を表示して終了 |

### 5.3 通常起動時の出力 (stdout)

```
$ recbox --output 1920x1080
Display:  LG UltraFine  3840x2160 (scale 2.0x)
Guide:    1920x1080 px, centered
OBS Crop  Left: 960  Top: 540  Right: 960  Bottom: 540
Output:   1920x1080

Ctrl-C to quit.
```

OBS のクロップフィルタにそのまま入力できる Left / Top / Right / Bottom を起動時に必ず表示する。

### 5.4 `--list` の出力 (stdout)

```
$ recbox --list
1. Built-in Retina Display   3024x1964  (1512x982 pt @2.0x)
2. LG UltraFine              3840x2160  (1920x1080 pt @2.0x)  [default]
```

`[default]` は引数省略時に選ばれるディスプレイを示す。

### 5.5 exit code

| code | 条件 |
|---|---|
| 0 | 正常終了 (Ctrl-C / SIGTERM による終了を含む) |
| 1 | 引数エラー、ディスプレイ解決失敗、指定サイズが対象ディスプレイに収まらない |

## 6. ディスプレイ選択

### 6.1 自動選択

引数省略時は、接続中のディスプレイのうち**物理ピクセル数が最大**のものを選ぶ。外部 4K が繋がっていればそれ、なければ内蔵が選ばれる。

### 6.2 明示指定

`--display` の値が数字のみなら `--list` の番号、それ以外は名前の部分一致として扱う。

**複数一致した場合はエラー終了する** (exit 1)。候補を stderr に列挙して `--list` を促す。曖昧なまま片方を選ぶと、意図しないディスプレイに出たことに気付けないため。

## 7. 出力サイズの算出

### 7.1 物理ピクセルの取得

`NSScreen.backingScaleFactor` だけでは「拡大表示」設定時に実解像度と一致しない。物理ピクセルは `CGDisplayCopyDisplayMode` の `pixelWidth` / `pixelHeight` から取得する。

```swift
let displayID = screen.deviceDescription[.init("NSScreenNumber")] as! NSNumber
let mode = CGDisplayCopyDisplayMode(CGDirectDisplayID(displayID.uint32Value))!
let (pxW, pxH) = (mode.pixelWidth, mode.pixelHeight)

let scaleX = CGFloat(pxW) / screen.frame.width   // ポイント → 物理ピクセル
let scaleY = CGFloat(pxH) / screen.frame.height
```

### 7.2 `--output` 省略時 (auto)

対象ディスプレイの横幅目一杯を 16:9 で確保する。極端に横長でないディスプレイでは高さがはみ出さないが、はみ出す場合のみ高さ基準に切り替える。コーデックの偶数要件に合わせて 2 の倍数に丸める。

```
wPt = frame.width
hPt = wPt * 9 / 16
if hPt > frame.height:
    hPt = frame.height
    wPt = hPt * 16 / 9
outW = round(wPt * scaleX / 2) * 2
outH = round(hPt * scaleY / 2) * 2
```

### 7.3 `--output` 明示時

指定された物理ピクセルサイズをポイントに逆換算する。

```
guideWpt = outW / scaleX
guideHpt = outH / scaleY
```

**ディスプレイに収まらない場合はエラー終了する** (exit 1)。crop 値が不正確になり、本ツールの目的を果たせないため。メッセージには対象ディスプレイで指定可能な最大サイズを含める。

```
Error: 3840x2160 does not fit on "Built-in Retina Display" (max 3024x1700).
       Run `recbox --list` to see available displays.
```

## 8. OBS クロップ値の算出

ガイドは常に対象ディスプレイの中央に配置する。

```
guideX = frame.x + (frame.width  - guideWpt) / 2
guideY = frame.y + (frame.height - guideHpt) / 2

left   = round((guideX - frame.x) * scaleX)
top    = round((guideY - frame.y) * scaleY)
right  = pxW - left - outW
bottom = pxH - top  - outH
```

OBS の Display Capture はメニューバーを含む画面全体を対象とするため、`visibleFrame` ではなく `frame` を使う。

## 9. オーバーレイの描画

### 9.1 ウィンドウ設定

```swift
let panel = NSPanel(
    contentRect: screen.frame,
    styleMask: [.borderless, .nonactivatingPanel],
    backing: .buffered,
    defer: false
)
panel.backgroundColor = .clear
panel.isOpaque = false
panel.hasShadow = false
panel.ignoresMouseEvents = true          // 背面アプリを通常操作できる
panel.level = .screenSaver
panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
```

### 9.2 暗幕

`CAShapeLayer` の even-odd fill rule で、画面全体の矩形から中央の録画領域を抜く。

```swift
let path = CGMutablePath()
path.addRect(CGRect(origin: .zero, size: screen.frame.size))
path.addRect(holeRect)
layer.path = path
layer.fillRule = .evenOdd
layer.fillColor = NSColor.black.withAlphaComponent(dim).cgColor
```

Lua 版は 4 枚の矩形で領域外を塗っていたが、even-odd fill のほうが境界に隙間や重なりが出ない。

### 9.3 アクティベーションポリシー

```swift
NSApp.setActivationPolicy(.prohibited)   // Dock にもメニューバーにも出さない
```

`.prohibited` ではキーウィンドウを持てないが、`ignoresMouseEvents = true` のオーバーレイなので支障はない。**実機で表示を確認すること**。表示できない場合は `.accessory` にフォールバックする (自前のステータスアイテムを作らなければメニューバーには出ない)。

## 10. ディスプレイ構成変更への追従

`NSApplication.didChangeScreenParametersNotification` を監視する。

- **解像度変更 / 再接続** — ガイドを再計算して描き直す
- **対象ディスプレイが外れた** — 残っているディスプレイのうち最大のものへ自動フォールバックする
- 上記いずれの場合も、**crop 値が変化したら stdout に再表示する**

```
Display changed: MacBook Pro Built-in Retina Display  3024x1964 (scale 2.0x)
OBS Crop  Left: 552  Top: 292  Right: 552  Bottom: 292
Output:   1920x1080
```

ディスプレイが 1 枚も残らない場合はエラー終了する (exit 1)。

## 11. 終了処理

Ctrl-C (SIGINT) と SIGTERM を受けて終了する。

`signal(SIGINT, handler)` だけでは NSApp の run loop にイベントが届かないため、`DispatchSourceSignal` で受けて `NSApp.terminate(nil)` を呼ぶ。

```swift
signal(SIGINT, SIG_IGN)
let src = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
src.setEventHandler { NSApp.terminate(nil) }
src.resume()
```

プロセスが終了すればウィンドウも消えるため、オーバーレイが画面に取り残される事故は起きない。

## 12. OBS 側の設定手順 (README に記載)

1. 設定 → 映像 → 基本解像度・出力解像度を `--output` と同じ値にする
2. ソースに「macOS スクリーンキャプチャ」を追加し、方式を「ディスプレイキャプチャ」、対象を `recbox` で指定したディスプレイにする
3. ソースを右クリック → フィルタ → 「クロップ/パッド」を追加し、`recbox` が表示した Left / Top / Right / Bottom を入力する
4. `recbox` を起動したまま OBS のプレビューを確認し、ガイドの内側と一致することを確認する

ガイドの暗幕は録画領域の外側にしかないため、録画には映り込まない。

## 13. 技術構成

| 項目 | 内容 |
|---|---|
| 言語 | Swift 6.2+ |
| フレームワーク | AppKit / CoreGraphics / QuartzCore (SwiftUI は使わない) |
| ビルド | Swift Package Manager (`swift build -c release`) |
| テスト | Swift Testing (`swift test`)。ツールチェーン同梱のため package 依存は増やさない |
| lint / format | `swift format` (ツールチェーン同梱)。設定は `.swift-format` |
| CI | GitHub Actions (`.github/workflows/ci.yml`) で lint → build → test |
| Xcode | **不要**。CommandLineTools のみで完結 |
| 対応 OS | macOS 26.0 以降 |
| 外部依存 | なし (引数パースも自前。テスト / lint もツールチェーン同梱のものだけを使う) |
| 成果物 | 単一実行ファイル `recbox` (約 120KB)。`.app` バンドルなし |
| 署名 | ad-hoc (Apple Silicon で自動付与される) |
| 必要な権限 | なし (画面に描画するだけで、画面収録権限は不要) |

SwiftUI を使わないのは、必要なのが「透明・クリック透過・全 Space 追従の `NSPanel` 1 枚」だけで、SwiftUI 経由だと AppKit へブリッジするコストのほうが大きいため。

### 13.1 Package.swift

```swift
// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "recbox",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "recbox", path: "Sources/recbox"),
        .testTarget(name: "recboxTests", dependencies: ["recbox"], path: "Tests/recboxTests"),
    ]
)
```

`.macOS(.v26)` は **swift-tools-version 6.2 以上でのみ指定できる** (5.9 / 6.0 では解決に失敗する)。自分と社内でしか使わないため下限を macOS 26 に固定し、OS バージョン分岐を持たない方針とする。

### 13.2 自動テストの方針

executable target を `.testTarget` の依存に直接指定し、`@testable import recbox` でテストする (SwiftPM は 5.5 以降 executable target のテストをサポートする)。ライブラリ target への分割は行わない — 分割しない方針 (§14) を優先する。

自動テストの対象は**画面を必要としない純粋な計算**に限定する。

- `GuideGeometry` — auto サイズ算出 (16:9 / 偶数丸め / 高さ基準への切り替え)、crop 値算出、収まらないサイズの判定
- `main.swift` の引数パース — `--output WxH` / `--dim` の妥当性、不正値のエラー

`DisplayResolver` と `OverlayPanel` は実ディスプレイと GUI セッションに依存するため自動テストの対象外とし、§15 の手動テスト項目でカバーする。ディスプレイ情報を引数として受け取る純粋関数と、`NSScreen` / `CGDisplay` に触れる薄い層を分けて書き、前者だけをテストする。

## 14. ディレクトリ構成

```
recbox/
├── Package.swift
├── README.md
├── LICENSE
├── .swift-format                # lint / format 設定
├── .github/workflows/ci.yml     # lint → build → test
├── docs/
│   └── specs/recbox.md          # 本仕様
├── Sources/recbox/
│   ├── main.swift               # 引数パース、エントリポイント
│   ├── DisplayResolver.swift    # ディスプレイ選択、物理ピクセル取得
│   ├── GuideGeometry.swift      # サイズ算出、crop 値算出
│   └── OverlayPanel.swift       # NSPanel + CAShapeLayer
└── Tests/recboxTests/
    ├── GuideGeometryTests.swift # サイズ算出 / crop 値算出
    └── ArgumentParsingTests.swift
```

`Sources/recbox` は 150〜200 行規模なので、これ以上は分割しない。

## 15. 手動テスト項目

自動テスト (§13.2) でカバーできない、実ディスプレイと GUI セッションに依存する項目を手動で確認する。

### 起動

- `recbox --help` / `--list` が正しく表示され、exit 0 で終了する
- `recbox` 単体で最大ディスプレイにガイドが出る
- Dock にアイコンが出ない
- メニューバーにアイコンが出ない

### ガイド

- 録画領域が指定どおりの 16:9 になっている
- 領域外だけが暗くなり、領域内には何も描画されない
- 背面アプリをクリック・スクロール・ドラッグできる
- Space を切り替えても表示され続ける
- 他アプリがフルスクリーンのときも表示される

### ディスプレイ

- `--display` の部分一致が効く
- `--display` が複数一致したときエラーになり、候補が表示される
- `--display 2` の番号指定が効く
- 収まらないサイズを指定するとエラーになり、最大サイズが表示される
- 起動中にディスプレイを抜くと、残ったディスプレイへフォールバックし crop 値が再表示される
- 起動中に解像度を変えると再描画され、crop 値が再表示される

### 終了

- Ctrl-C でオーバーレイが消え、プロセスが終了する
- `kill <pid>` (SIGTERM) でも同様に終了する

### OBS 連携

- 表示された crop 値を OBS に入力すると、録画範囲がガイドと一致する
- 出力が指定解像度になる
- 暗幕が録画に映り込まない
- 文字が十分に読める

## 16. 既知の制限

- GUI セッションが必要。SSH 越しやログイン画面では動作しない
- ターミナルを 1 タブ占有する (`&` でバックグラウンドに送ることは可能)
- ガイドは中央固定で、任意位置への移動はできない
- ディスプレイ 1 枚につき 1 プロセス。同時に複数のガイドを出すことはできない

## 17. 完了条件

- `swift build -c release` が Xcode なしで成功する
- `swift test` が通る (§13.2 の対象範囲)
- `swift format lint --strict --recursive Sources Tests` が無警告で通る
- GitHub Actions の CI が green になる
- 4K ディスプレイ上に指定サイズのガイドが表示される
- ガイド表示中に背面アプリを通常操作できる
- 起動時に OBS crop 値が表示される
- 表示された crop 値で OBS の録画範囲がガイドと一致する
- ディスプレイの抜き差しでクラッシュせず、フォールバックする
- Ctrl-C でオーバーレイが確実に消える
- Dock にもメニューバーにも一切現れない

## 18. 移行に関する決定事項

- **リポジトリ** — `fillin/recbox` (ローカル: `~/Project/fillin/recbox`)
- **既存 `fillin/recording-guide-app`** — 一旦そのまま残す。`recbox` が安定したら削除する。方針が真逆 (Xcode プロジェクト / メニューバー常駐 / UserDefaults 永続化) のため、そちらの spec は参照しない
- **`dotfiles` 側の後始末** — `recbox` 完成後に `.hammerspoon/recording_guide.lua` を削除し、`init.lua:158` の `require("recording_guide")` を除去する。手順は `dotfiles/docs/plans/add-recording-guide.md:236-237` にある
- **対応 OS の下限** — macOS 26.0。自分と社内でしか使わないため、OS バージョン分岐を持たない
