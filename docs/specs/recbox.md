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
recbox [--display <name|index>] [--output <WxH|preset>] [--dim <0.0-1.0>]
recbox --list
recbox --help
recbox --version
```

### 5.2 オプション

| オプション | 既定値 | 説明 |
|---|---|---|
| `--display <name\|index>` | 自動選択 | 対象ディスプレイ。名前の部分一致 (大文字小文字無視) または `--list` の番号 |
| `--output <WxH\|preset>` | auto | 録画領域の物理ピクセルサイズ。例 `1920x1080` / `4K` (§5.2.2) |
| `--dim <0.0-1.0>` | `0.5` | 領域外を覆う黒の不透明度 |
| `--list` | — | 接続中のディスプレイを一覧表示して終了 |
| `--help` | — | 使い方を表示して終了 |
| `--version` | — | バージョンを表示して終了 (`recbox 0.1.0` 形式) |

### 5.2.1 引数パースの規約

自前パースのため、受理する形を最小限に絞る。判断に迷う入力は**すべてエラー (exit 1)** とし、暗黙の解釈を持ち込まない。

- 値はスペース区切りのみ (`--output 1920x1080`)。`--output=1920x1080` は受け付けない
- 短縮形 (`-o` / `-d` / `-h` 等) は持たない
- `WxH` の区切りは**小文字 `x` のみ**。`1920X1080` は受け付けない
- `--output` の W / H は **2 以上の偶数**。奇数・0・負値・非数値はエラー (コーデックの偶数要件は auto / 明示指定を問わず適用する)
- `--output` の値は**プリセット名 (§5.2.2) → `WxH` の順**に解決する。プリセット名は例外的に大文字小文字を無視する
- `--dim` は **0.0 以上 1.0 以下の有限値**。範囲外はエラーとし、clamp しない。`--dim 0` は暗幕が消えて境界が見えなくなるが、値としては許可する。`nan` / `inf` / `-inf` は明示的にエラーとする — 範囲判定を `!(v < 0 || v > 1)` の形で書くと NaN がすり抜けるため、`0...1` に含まれるかで判定する
- `--output` の W / H は `Int` に変換できる範囲のみ受理する。桁あふれする入力は引数エラーとする (Swift の `Int(_:)` は失敗して nil を返すため、これを握り潰さない)
- 同じオプションを複数回指定したらエラー (後勝ちにしない)
- 未知のオプション、および余分な位置引数はエラー
- `--help` / `--list` / `--version` は**単独指定のときのみ有効**。他のオプションと併記された場合、およびこれらを 2 つ以上同時に指定した場合はエラー
- `--version` は `Sources/recbox/Version.swift` の `recboxVersion` を `recbox <version>` の形式で stdout に出力して exit 0 で終了する。値は手で管理し、タグとの一致は release workflow が検証する (§19)

エラーメッセージは**すべて stderr** に出力して exit 1 で終了する。正常系の出力 (§5.3 / §5.4 / §10) は**すべて stdout** に出力する。

### 5.2.2 `--output` のプリセット名

よく使う解像度は名前でも指定できる。`3840x2160` のような桁数の多い値は打ち間違えても偶数要件を満たしていれば黙って通ってしまう (例: `3840x2610`) ため、名前指定はこの事故を原理的に防ぐ手段でもある。

| プリセット | サイズ (物理ピクセル) |
|---|---|
| `HD` / `720p` | 1280x720 |
| `FHD` / `1080p` | 1920x1080 |
| `QHD` / `1440p` | 2560x1440 |
| `4K` / `2160p` | 3840x2160 |
| `8K` / `4320p` | 7680x4320 |

- プリセットは**引数パースの時点で `WxH` に解決**し、それ以降はプリセットかどうかを区別しない。収まるかどうかの判定 (§7.3)、構成変更後の再計算 (§10)、`Output` 行の表示 (§5.3) はすべて直書きと完全に等価
- プリセット名は**大文字小文字を無視**する (`4K` / `4k` / `fhd` はすべて有効)。`--display` の名前一致 (§6.2) と揃える。`WxH` の区切りを小文字 `x` に限る規約 (§5.2.1) はプリセット名には適用しない — 数値の並びと違い、プリセット名は表記が割れるのが常態であり、`4k` を弾く実益がないため
- **通称名 (`HD` 系) と数値名 (`720p` 系) を必ず対で持つ。** `HD` を 1920x1080 のつもりで使う用法が世間にあるため、迷った利用者が曖昧さのない側を選べる逃げ道を常に残す。表を増やすときも対で増やす
- **`2K` は持たない。** DCI 2K (2048x1080) と 2560x1440 のどちらを指すか用法が割れており、「判断に迷う入力はすべてエラー」という §5.2.1 の方針に反する。2560x1440 は `QHD` / `1440p`、2048x1080 は `WxH` 直書きで指定する
- **`4K` は UHD (3840x2160) を指す。** DCI 4K (4096x2160) が必要なら `WxH` 直書きで指定する
- プリセットの値は**すべて偶数**であること。§5.2.1 の偶数要件はプリセット経由でも成立していなければならない (表を増やすときの不変条件)
- 表にない名前 (`5K` / `2K` / `VGA` 等) はエラー。`WxH` としてもパースできないため、エラーメッセージには**既知のプリセット名を列挙**して示す

```
$ recbox --output 2K
Error: --output must be WxH (e.g. 1920x1080) or a preset (HD, FHD, QHD, 4K, 8K, 720p, 1080p, 1440p, 2160p, 4320p): 2K
```

### 5.3 通常起動時の出力 (stdout)

```
$ recbox --output 1920x1080
Display:  LG UltraFine  3840x2160 (scale 2.0x)
Guide:    960x540 pt, centered
OBS Crop  Left: 960  Top: 540  Right: 960  Bottom: 540
Output:   1920x1080

Ctrl-C to quit.
```

OBS のクロップフィルタにそのまま入力できる Left / Top / Right / Bottom を起動時に必ず表示する。

- ディスプレイ名は `NSScreen.localizedName` を使う
- `Guide` 行は画面上の見え方を**ポイント**で示し、`Output` 行の**物理ピクセル**と対にする。両者の比がスケールの確認になる
- `scale 2.0x` は scaleX を小数第 1 位まで表示する。scaleX と scaleY が一致しない場合のみ `scale 2.0x/1.8x` の形式で両方を表示する
- 列の桁揃えは上の例に準じる。空白数を厳密には規定しない (自動テストの対象外)

### 5.4 `--list` の出力 (stdout)

```
$ recbox --list
1. Built-in Retina Display   3024x1964  (1512x982 pt @2.0x)
2. LG UltraFine              3840x2160  (1920x1080 pt @2.0x)  [default]
```

`[default]` は引数省略時に選ばれるディスプレイを示す。

番号は `NSScreen.screens` の並び順に 1 から振る。**この番号が同じディスプレイを指すことを実行間で保証しない** (ディスプレイの抜き差しや OS の都合で並び順は変わりうる)。`--display <番号>` を使う前には毎回 `--list` を実行する前提とする。安定した指定が必要な場合は名前指定を使う。

### 5.5 exit code

| code | 条件 |
|---|---|
| 0 | 正常終了 (Ctrl-C / SIGTERM による終了、`--help` / `--list` / `--version` を含む) |
| 1 | 起動時 — 引数エラー、ディスプレイ解決失敗、指定サイズが対象ディスプレイに収まらない |
| 1 | 起動後 — ディスプレイ構成変更に追従できない (§10)。`--display` 明示時に対象が外れた / `--output` 明示時に収まらなくなった / ディスプレイが 1 枚も残らない |

## 6. ディスプレイ選択

### 6.1 自動選択

引数省略時は、接続中のディスプレイのうち**物理ピクセル数 (`pxW * pxH`) が最大**のものを選ぶ。外部 4K が繋がっていればそれ、なければ内蔵が選ばれる。

同解像度のディスプレイが複数ある場合 (同型モニタ 2 枚など) は、**`--list` の番号が小さいもの**を選ぶ。ここは名前指定が必ず複数一致してしまう構成でもあるため、意図した側に出すには `--display <番号>` を使う。

### 6.2 明示指定

`--display` の値が数字のみなら `--list` の番号、それ以外は名前の部分一致として扱う。

いずれも次の場合はエラー終了する (exit 1)。

- **名前が複数のディスプレイに一致した** — 候補を stderr に列挙して `--list` を促す。曖昧なまま片方を選ぶと、意図しないディスプレイに出たことに気付けないため
- **名前がどのディスプレイにも一致しない**
- **番号が範囲外** — 接続中のディスプレイ数を stderr に示して `--list` を促す

## 7. 出力サイズの算出

### 7.1 物理ピクセルの取得

`NSScreen.backingScaleFactor` だけでは「拡大表示」設定時に実解像度と一致しない。物理ピクセルは `CGDisplayCopyDisplayMode` の `pixelWidth` / `pixelHeight` から取得する。

```swift
guard let number = screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber,
      let mode = CGDisplayCopyDisplayMode(CGDirectDisplayID(number.uint32Value))
else { return nil }   // この画面は列挙から除外する
let (pxW, pxH) = (mode.pixelWidth, mode.pixelHeight)

let scaleX = CGFloat(pxW) / screen.frame.width   // ポイント → 物理ピクセル
let scaleY = CGFloat(pxH) / screen.frame.height
```

`CGDisplayCopyDisplayMode` は無効な display ID に対して nil を返す。`NSScreen.screens` を列挙してから問い合わせるまでの間にディスプレイが外れると nil になるため、**強制アンラップで実装しない**。nil のディスプレイは列挙結果から除外し、除外後に 1 枚も残らなければ §10 と同じくエラー終了する (exit 1)。§10 の通知処理中は特に起こりやすく、ここを潰さないと §17 の「ディスプレイの抜き差しでクラッシュしない」を満たせない。

### 7.2 `--output` 省略時 (auto)

対象ディスプレイの横幅目一杯を 16:9 で確保する。極端に横長でないディスプレイでは高さがはみ出さないが、はみ出す場合のみ高さ基準に切り替える (下の `min` がこの切り替えを兼ねる)。コーデックの偶数要件に合わせて 2 の倍数に切り捨てる。

**auto の 16:9 は物理ピクセル上のアスペクト比として定義する。** ポイント上で 16:9 を作ってから X / Y 別々のスケールを掛けると、`scaleX != scaleY` のディスプレイで物理出力が 16:9 にならない (§5.3 はスケールが一致しない場合を明示的に想定している)。先に物理ピクセルで出力サイズを確定し、その後ポイントへ逆換算する。

```
rawW = min(pxW, pxH * 16 / 9)
rawH = rawW * 9 / 16

outW = floor(rawW / 2) * 2
outH = floor(rawH / 2) * 2

guideWpt = outW / scaleX
guideHpt = outH / scaleY
```

丸めは **`floor` (切り捨て) を使い、`round` は使わない**。`round` は切り上げ方向に振れるため、`rawW` / `rawH` が奇数のときに算出値が画面をはみ出し、§7.3 の「収まらない場合はエラー」と衝突する。auto は定義上必ず収まらなければならない。

切り捨てにより、算出結果は厳密な 16:9 から**最大 2px ずれる**。3024x1964 のディスプレイでは `rawH = 1701` → `outH = 1700` となり、3024:1700 は 16:9 (= 3024:1701) に対して 1px 小さい。OBS 側は基本解像度・出力解像度を本ツールが表示した値にそのまま合わせるため、実用上の問題は生じない。

### 7.3 `--output` 明示時

指定された物理ピクセルサイズをポイントに逆換算する。プリセット名 (§5.2.2) は引数パースの時点で `WxH` に解決済みのため、ここから先は区別しない。

```
guideWpt = outW / scaleX
guideHpt = outH / scaleY
```

**`--output` は任意のアスペクト比を許可する。** 16:9 は auto の既定であって制約ではない。縦長や正方形の録画領域が必要になることもあるため、比率の検査は行わない。

収まるかどうかは物理ピクセルで判定する (`outW <= pxW && outH <= pxH`)。**収まらない場合はエラー終了する** (exit 1)。crop 値が不正確になり、本ツールの目的を果たせないため。

メッセージに含める最大サイズは、任意アスペクトを許可する以上 auto が算出する 16:9 の値ではなく、**対象ディスプレイの物理解像度を偶数に切り捨てた値** (`floor(pxW/2)*2 x floor(pxH/2)*2`) とする。偶数に落とすのは、§5.2.1 で `--output` を偶数に限っているため、奇数解像度のディスプレイで「そのまま入力すると弾かれる max」を示さないようにするためである。

```
Error: 3840x2160 does not fit on "Built-in Retina Display" (max 3024x1964).
       Run `recbox --list` to see available displays.
```

## 8. OBS クロップ値の算出

ガイドは常に対象ディスプレイの中央に配置する。

```
guideX = frame.x + (frame.width  - guideWpt) / 2
guideY = frame.y + (frame.height - guideHpt) / 2

leftDistance   = round((guideX - frame.x) * scaleX)   // 画面左端からの距離
bottomDistance = round((guideY - frame.y) * scaleY)   // 画面下端からの距離 (AppKit は下原点)

left   = leftDistance
right  = pxW - leftDistance - outW
bottom = bottomDistance
top    = pxH - bottomDistance - outH
```

OBS の Display Capture はメニューバーを含む画面全体を対象とするため、`visibleFrame` ではなく `frame` を使う。

**crop の `top` は画面上端から、AppKit の `y` は画面下端から測るため、両者を同じ値として扱わない。** 中央配置であっても、余白の物理ピクセル数が奇数なら丸めた上端距離と下端距離は 1px 食い違う。そこで下端距離 (`bottomDistance`) を先に丸め、`top` はその残差として算出する。§9.2 の暗幕の穴も同じ `bottom` から作るため、暗幕の穴と OBS crop が常に同じ物理ピクセル範囲を指す。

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

表示には **`orderFrontRegardless()` を使う**。§9.3 の `.prohibited` ポリシーではアプリがキーウィンドウを持てず、`makeKeyAndOrderFront(_:)` では表示されない。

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

`holeRect` は**ウィンドウローカル座標**で与え、値は §8 の crop 値から逆算する。

```swift
let holeRect = CGRect(
    x: CGFloat(left) / scaleX,
    y: CGFloat(bottom) / scaleY,  // AppKit は下原点なので bottom を使う (§8)
    width: CGFloat(outW) / scaleX,
    height: CGFloat(outH) / scaleY
)
```

§7.3 のポイント値 (`guideWpt`) から直接作らないのは、物理ピクセル数が奇数のディスプレイでガイド端が半ピクセル位置に来て、暗幕のエッジと crop 境界が 0.5px ずれるためである。ずれると crop 領域に暗幕が混入し、録画の端に薄い暗線が出る。整数の crop 値から逆算すれば定義上ずれない。

`y` に `bottom` を使うのは AppKit が下原点だからで、§8 で `bottomDistance` を丸めの基準に選んでいるのと同じ理由による。`top` を使うと余白が奇数ピクセルのときに 1px ずれる。

### 9.3 アクティベーションポリシー

```swift
NSApp.setActivationPolicy(.prohibited)   // Dock にもメニューバーにも出さない
```

`.prohibited` ではキーウィンドウを持てないが、`ignoresMouseEvents = true` のオーバーレイなので支障はない。**実機で表示を確認すること**。表示できない場合は `.accessory` にフォールバックする (自前のステータスアイテムを作らなければメニューバーには出ない)。

## 10. ディスプレイ構成変更への追従

`NSApplication.didChangeScreenParametersNotification` を監視する。

対象ディスプレイは起動時に決めた `CGDirectDisplayID` で保持し、構成変更後も**同じ ID が存在する限り対象を維持する**。`--display` の番号や名前を再解決して別のディスプレイへ暗黙に乗り換えない — 番号は構成変更で変わりうるし、同名のディスプレイもありうるため、再解決すると「明示指定時はフォールバックしない」という下の規則を破ってしまう。auto 選択でも同じで、**より大きなディスプレイを後から挿しても対象は変えない**。対象の ID が消えたときだけ、下の規則で再選択する。

- **解像度変更 / 再接続** — ガイドを再計算して描き直す
- **対象ディスプレイが外れた** — 挙動は対象の選び方によって分ける
  - **auto 選択だった場合** — 残っているディスプレイのうち最大のもの (§6.1 の規則、tie-break 込み) へ自動フォールバックする
  - **`--display` で明示指定していた場合** — **フォールバックせず stderr にメッセージを出して exit 1** で終了する。指定したディスプレイに出すことがユーザーの意図であり、黙って別の画面へ移るのは §6.2 で「複数一致をエラーにする」理由と同じ事故 (意図しないディスプレイに出たことに気付けない) を招くため
- **`--output` を明示していて、変更後のディスプレイに収まらなくなった** — 起動時と同じくエラー終了する (exit 1)。crop 値が不正確になる条件は起動時と変わらないため
- 上記いずれの場合も、直前に表示した状態 (**対象 `displayID` / 表示名 / 物理解像度 / scaleX・scaleY / crop 値 / output サイズ**) を保持し、**いずれかが変化したら Display / OBS Crop / Output をまとめて再表示する**。全項目が同じときだけ出力を省略する。crop 値だけで比較しないのは、同解像度の別ディスプレイへ auto フォールバックした場合に crop 値が同じままでも、OBS 側でキャプチャ対象のディスプレイを変える必要があるため
- 通知は短時間に複数回発生し、途中の中間状態 (一時的にディスプレイが 0 枚に見える等) が観測されうる。**再計算は 100ms の debounce で集約する** — 保留中の再計算があれば置き換え、最後の通知から 100ms 後のスナップショットだけを反映する。これがないと、通常のモード変更や再接続の途中経過を「ディスプレイが 1 枚も残らない」と誤判定して終了しうる

```
Display changed: Built-in Retina Display  3024x1964 (scale 2.0x)
OBS Crop  Left: 552  Top: 292  Right: 552  Bottom: 292
Output:   1920x1080
```

ディスプレイが 1 枚も残らない場合はエラー終了する (exit 1)。判定は debounce 後の確定状態で行う。

## 11. 終了処理

Ctrl-C (SIGINT) と SIGTERM を受けて終了する。

`signal(SIGINT, handler)` だけでは NSApp の run loop にイベントが届かないため、`DispatchSourceSignal` で受けて `NSApp.terminate(nil)` を呼ぶ。

```swift
signal(SIGINT, SIG_IGN)
let src = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
src.setEventHandler { NSApp.terminate(nil) }
src.resume()
```

**SIGTERM も同じ手順で登録する** (`signal(SIGTERM, SIG_IGN)` + `DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)`)。生成した `DispatchSourceSignal` は解放されると停止するため、どちらもプロセス終了まで生存する場所に保持する。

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
| CI | GitHub Actions。`ci.yml` で lint → build → test、`release.yml` で `v*` タグから Release 発行 (§19) |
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

- `GuideGeometry` — auto サイズ算出 (16:9 / 偶数切り捨て / 高さ基準への切り替え)、crop 値算出、収まらないサイズの判定
- `DisplayResolver` の選択ロジック — §6.1 の tie-break、§6.2 の 3 種のエラー (複数一致 / 不一致 / 番号が範囲外)
- `main.swift` の引数パース — §5.2.1 の規約 (偶数要件、`--dim` の範囲と非有限値 (`nan` / `inf`)、`--output` の桁あふれ、重複指定、未知オプション、`--help` / `--list` / `--version` の単独指定)
- `--output` のプリセット表 (§5.2.2) — 各プリセットの解決結果、大文字小文字の無視、未知の名前のエラー化に加えて、**表そのものの不変条件** (全プリセットが 2 以上の偶数であること、名前が小文字化して一意であること) を押さえる。表は今後増えるため、追加時に規約を破ったことをテストで検出できるようにする
- `recboxVersion` の書式 — `^\d+\.\d+\.\d+$` に一致すること。手管理の値なので、タグを打つ前に typo を落とせるようテストで押さえる

`OverlayPanel` と、`NSScreen` / `CGDisplay` に触れる層は実ディスプレイと GUI セッションに依存するため自動テストの対象外とし、§15 の手動テスト項目でカバーする。ディスプレイ情報を引数として受け取る純粋関数と、OS API に触れる薄い層を分けて書き、前者だけをテストする。

境界としてディスプレイ 1 枚分の値を持つ struct を定義し、純粋関数はこれだけを入力に取る。

```swift
struct DisplayInfo {
    let displayID: CGDirectDisplayID   // 構成変更をまたいで対象を同定する (§10)
    let index: Int          // --list の番号 - 1
    let name: String        // NSScreen.localizedName
    let frame: CGRect       // NSScreen.frame (ポイント、グローバル座標)
    let pixelWidth: Int     // CGDisplayCopyDisplayMode の pixelWidth
    let pixelHeight: Int
    var scaleX: CGFloat { CGFloat(pixelWidth) / frame.width }
    var scaleY: CGFloat { CGFloat(pixelHeight) / frame.height }
}
```

`DisplayResolver` は `[NSScreen]` から `[DisplayInfo]` を組み立てる部分 (テスト対象外) と、`[DisplayInfo]` と `--display` の値から 1 枚を選ぶ部分 (テスト対象) に分ける。後者は §6.1 の tie-break と §6.2 の 3 種のエラーを含むため、テストの価値が高い。

## 14. ディレクトリ構成

```
recbox/
├── Package.swift
├── README.md
├── LICENSE
├── .swift-format                # lint / format 設定
├── .github/workflows/
│   ├── ci.yml                   # lint → build → test
│   └── release.yml              # v* タグで build → test → Release 作成
├── docs/
│   └── specs/recbox.md          # 本仕様
├── Sources/recbox/
│   ├── main.swift               # 引数パース、エントリポイント
│   ├── Version.swift            # recboxVersion (手で更新。タグと突き合わせる)
│   ├── DisplayResolver.swift    # ディスプレイ選択、物理ピクセル取得
│   ├── GuideGeometry.swift      # サイズ算出、crop 値算出
│   └── OverlayPanel.swift       # NSPanel + CAShapeLayer
└── Tests/recboxTests/
    ├── GuideGeometryTests.swift    # サイズ算出 / crop 値算出
    ├── DisplayResolverTests.swift  # 選択ロジック (tie-break / 3 種のエラー)
    ├── DisplayChangeTests.swift    # 構成変更後の対象再解決 / 再表示要否の判定 (§10)
    ├── ArgumentParsingTests.swift  # §5.2.1 の規約
    └── VersionTests.swift          # recboxVersion の書式
```

`Sources/recbox` は 150〜200 行規模なので、これ以上は分割しない。

## 15. 手動テスト項目

自動テスト (§13.2) でカバーできない、実ディスプレイと GUI セッションに依存する項目を手動で確認する。

### 起動

- `recbox --help` / `--list` / `--version` が正しく表示され、exit 0 で終了する
- `recbox` 単体で最大ディスプレイにガイドが出る
- Dock にアイコンが出ない
- メニューバーにアイコンが出ない

### ガイド

- 録画領域が指定どおりのサイズになっている (auto では偶数切り捨てにより厳密な 16:9 から最大 2px ずれる。§7.2 参照)
- 領域外だけが暗くなり、領域内には何も描画されない
- 背面アプリをクリック・スクロール・ドラッグできる
- Space を切り替えても表示され続ける
- 他アプリがフルスクリーンのときも表示される

### ディスプレイ

- `--display` の部分一致が効く
- `--display` が複数一致したときエラーになり、候補が表示される
- `--display 2` の番号指定が効く
- `--display` が範囲外の番号のときエラーになる
- 収まらないサイズを指定するとエラーになり、最大サイズ (物理解像度) が表示される
- 起動中にディスプレイを抜くと、**auto 選択時は**残ったディスプレイへフォールバックし crop 値が再表示される
- 起動中にディスプレイを抜くと、**`--display` 明示時は**フォールバックせずエラー終了する
- 起動中に解像度を変えると再描画され、crop 値が再表示される。変化がなければ何も出力されない (同じ crop 値が連続表示されない)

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
- `--version` が `Version.swift` の値を表示する
- GitHub Actions の CI が green になる
- 4K ディスプレイ上に指定サイズのガイドが表示される
- ガイド表示中に背面アプリを通常操作できる
- 起動時に OBS crop 値が表示される
- 表示された crop 値で OBS の録画範囲がガイドと一致する
- ディスプレイの抜き差しでクラッシュしない。auto 選択時に対象が外れた場合は §6.1 の規則どおりフォールバックし、`--display` 明示時に対象が外れた場合は stderr に理由を表示して exit 1 で終了する
- Ctrl-C でオーバーレイが確実に消える
- Dock にもメニューバーにも一切現れない

## 18. 移行に関する決定事項

- **リポジトリ** — `fillin-inc/recbox` (private。ローカル: `~/Project/fillin/recbox`)
- **既存 `fillin/recording-guide-app`** — 一旦そのまま残す。`recbox` が安定したら削除する。方針が真逆 (Xcode プロジェクト / メニューバー常駐 / UserDefaults 永続化) のため、そちらの spec は参照しない
- **`dotfiles` 側の後始末** — `recbox` 完成後に `.hammerspoon/recording_guide.lua` を削除し、`init.lua:158` の `require("recording_guide")` を除去する。手順は `dotfiles/docs/plans/add-recording-guide.md:236-237` にある
- **対応 OS の下限** — macOS 26.0。自分と社内でしか使わないため、OS バージョン分岐を持たない

## 19. 配布とバージョニング

- **配布経路** — GitHub Release。`main` 上のコミットに `v` 始まりのタグを打つと、`.github/workflows/release.yml` が build → test → Release 作成まで行う
- **タグの制約** — タグは `main` に含まれるコミットにのみ打つ。workflow 側で `git merge-base --is-ancestor` により検証し、含まれない場合は失敗させる
- **成果物** — `recbox-<tag>-macos-<arch>.tar.gz` (バイナリ + LICENSE + README) と SHA-256 チェックサム。runner が Apple Silicon のため **arm64 単一アーキテクチャ**であり、universal binary は作らない
- **署名** — ad-hoc のまま。Developer ID 署名 / notarization は §3 のスコープ外を維持する。このためブラウザ経由でダウンロードすると quarantine 属性が付いて Gatekeeper に止められる。`gh release download` で取得すれば quarantine は付かないため、こちらを既定の入手手順とする (README に記載)
- **バージョンの正** — `Sources/recbox/Version.swift` の `recboxVersion` を唯一の正とし、**手で更新する**。ビルド時に値を注入しないため、ローカルでビルドしたバイナリでも `--version` が実際の版を返す

  ```swift
  // Sources/recbox/Version.swift
  let recboxVersion = "0.1.0"
  ```

  Swift には Go の `-ldflags "-X main.version=..."` に相当する仕組みが無く (`swiftc -D` は Bool のコンパイル条件しか定義できない)、注入するにはビルド前のソース生成が要る。生成方式ではローカルビルドの版が不定になるため採らない。

- **タグとの整合** — release workflow は build の前に `Version.swift` の値とタグを突き合わせ、`v<recboxVersion>` がタグ名と一致しなければ**その場で失敗する**。手管理の値とタグがずれた Release が出ることを防ぐ
- **リリース手順** — 1. `Version.swift` を更新する PR を `main` にマージする → 2. そのコミットに `v<version>` のタグを打って push する
- **ブランチ** — リリースブランチは切らない。GitHub Flow のまま `main` にタグを打つ
