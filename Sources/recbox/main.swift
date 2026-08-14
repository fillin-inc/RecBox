import AppKit
import Foundation

/// コマンドライン引数のパースを担う名前空間 (spec §5.2.1)。
///
/// 自前パースのため、受理する形を最小限に絞る。判断に迷う入力はすべてエラーにし、
/// 暗黙の解釈を持ち込まない。曖昧な解釈を許すと、意図しない設定で録画してしまう
/// 事故につながるため。
enum ArgumentParser {
    /// `--output` の値 (`WxH`)。W / H はいずれも 2 以上の偶数。
    struct OutputSize: Equatable {
        let width: Int
        let height: Int
    }

    /// `--output` に名前で指定できる解像度 (spec §5.2.2)。
    struct OutputPreset: Equatable {
        /// `--help` / エラーメッセージに出す表記。照合時は小文字化して比較する。
        let name: String
        let size: OutputSize
    }

    /// `--output` のプリセット表 (spec §5.2.2)。
    ///
    /// 通称名と数値名を必ず対で持つ。`HD` を 1920x1080 のつもりで使う用法が世間にあるため、
    /// 迷った利用者が曖昧さのない側 (`720p` / `1080p`) を選べる逃げ道を常に残す。
    ///
    /// `2K` は意図的に持たない。DCI 2K (2048x1080) と 2560x1440 のどちらを指すか用法が
    /// 割れており、「判断に迷う入力はすべてエラー」という spec §5.2.1 の方針に反するため。
    /// 同じ理由で `4K` は UHD (3840x2160) に固定し、DCI 4K (4096x2160) は `WxH` 直書きに委ねる。
    ///
    /// 辞書ではなく配列で持つのは、`--help` とエラーメッセージに出す並び順を仕様どおりに
    /// 固定するため (辞書は順序を保証しない)。要素数が 2 桁の表では線形探索で十分速い。
    static let outputPresets: [OutputPreset] = [
        OutputPreset(name: "HD", size: OutputSize(width: 1280, height: 720)),
        OutputPreset(name: "FHD", size: OutputSize(width: 1920, height: 1080)),
        OutputPreset(name: "QHD", size: OutputSize(width: 2560, height: 1440)),
        OutputPreset(name: "4K", size: OutputSize(width: 3840, height: 2160)),
        OutputPreset(name: "8K", size: OutputSize(width: 7680, height: 4320)),
        OutputPreset(name: "720p", size: OutputSize(width: 1280, height: 720)),
        OutputPreset(name: "1080p", size: OutputSize(width: 1920, height: 1080)),
        OutputPreset(name: "1440p", size: OutputSize(width: 2560, height: 1440)),
        OutputPreset(name: "2160p", size: OutputSize(width: 3840, height: 2160)),
        OutputPreset(name: "4320p", size: OutputSize(width: 7680, height: 4320)),
    ]

    /// プリセット名を `--help` / エラーメッセージ用にカンマ区切りで並べる (spec §5.2.2)。
    static var outputPresetNames: String {
        outputPresets.map(\.name).joined(separator: ", ")
    }

    /// パースに成功したときのオプション値。
    struct Options: Equatable {
        var display: String?
        var outputSize: OutputSize?
        var dim: Double = 0.5
        var showHelp = false
        var showList = false
        var showVersion = false
    }

    /// パースに失敗したときのエラー。すべて stderr に出力して exit 1 で終了する (spec §5.2.1)。
    enum ParsingError: Error, Equatable, LocalizedError {
        case unknownOption(String)
        case missingValue(option: String)
        case duplicateOption(String)
        case invalidOutputFormat(String)
        case invalidOutputValue(String)
        case invalidOutputDimension(String)
        case invalidDim(String)
        case unexpectedArgument(String)
        case exclusiveOptionMustBeAlone(String)

        var errorDescription: String? {
            switch self {
            case .unknownOption(let token):
                return "unknown option: \(token)"
            case .missingValue(let option):
                return "\(option) requires a value"
            case .duplicateOption(let option):
                return "\(option) specified more than once"
            case .invalidOutputFormat(let raw):
                return
                    "--output must be WxH (e.g. 1920x1080) or a preset "
                    + "(\(ArgumentParser.outputPresetNames)): \(raw)"
            case .invalidOutputValue(let raw):
                return "--output width and height must be integers: \(raw)"
            case .invalidOutputDimension(let raw):
                return "--output width and height must be even numbers of 2 or more: \(raw)"
            case .invalidDim(let raw):
                return "--dim must be a finite number between 0.0 and 1.0: \(raw)"
            case .unexpectedArgument(let token):
                return "unexpected argument: \(token)"
            case .exclusiveOptionMustBeAlone(let token):
                return "\(token) must be specified alone"
            }
        }
    }

    /// `CommandLine.arguments` の先頭 (実行ファイル名) を除いた引数配列をパースする。
    ///
    /// 値はスペース区切りのみ受け付け (`--output=1920x1080` は不可)、短縮形は持たない。
    /// 同じオプションの重複指定、未知のオプション、余分な位置引数はすべてエラーにする。
    /// `--help` / `--list` / `--version` は単独指定のときのみ有効で、他のオプションと
    /// 併記した場合や 2 つ以上同時に指定した場合もエラーにする。
    static func parse(_ arguments: [String]) -> Result<Options, ParsingError> {
        var options = Options()
        var seenDisplay = false
        var seenOutput = false
        var seenDim = false
        var seenExclusive = false
        var seenOther = false

        var index = 0
        while index < arguments.count {
            let token = arguments[index]

            switch token {
            case "--help", "--list", "--version":
                guard !seenExclusive, !seenOther else {
                    return .failure(.exclusiveOptionMustBeAlone(token))
                }
                seenExclusive = true
                switch token {
                case "--help": options.showHelp = true
                case "--list": options.showList = true
                default: options.showVersion = true
                }
                index += 1

            case "--display":
                guard !seenExclusive else { return .failure(.exclusiveOptionMustBeAlone(token)) }
                guard !seenDisplay else { return .failure(.duplicateOption(token)) }
                // ディスプレイ名 / 番号は負値も短縮形も空文字も取りえないため、単一の `-`
                // から始まる値や空文字はすべて拒否する (`--output` / `--dim` は負値の
                // 範囲チェックに委ねる必要があるため `--` (2 文字) のみを拒否する
                // 非対称な扱いになる)。
                guard index + 1 < arguments.count, !arguments[index + 1].isEmpty,
                    !arguments[index + 1].hasPrefix("-")
                else {
                    return .failure(.missingValue(option: token))
                }
                options.display = arguments[index + 1]
                seenDisplay = true
                seenOther = true
                index += 2

            case "--output":
                guard !seenExclusive else { return .failure(.exclusiveOptionMustBeAlone(token)) }
                guard !seenOutput else { return .failure(.duplicateOption(token)) }
                guard index + 1 < arguments.count, !looksLikeOptionToken(arguments[index + 1])
                else {
                    return .failure(.missingValue(option: token))
                }
                switch parseOutputValue(arguments[index + 1]) {
                case .success(let size):
                    options.outputSize = size
                case .failure(let error):
                    return .failure(error)
                }
                seenOutput = true
                seenOther = true
                index += 2

            case "--dim":
                guard !seenExclusive else { return .failure(.exclusiveOptionMustBeAlone(token)) }
                guard !seenDim else { return .failure(.duplicateOption(token)) }
                guard index + 1 < arguments.count, !looksLikeOptionToken(arguments[index + 1])
                else {
                    return .failure(.missingValue(option: token))
                }
                let raw = arguments[index + 1]
                // `!(v < 0 || v > 1)` の形で書くと NaN がすり抜けるため (spec §5.2.1)、
                // `0...1` に含まれるかで判定する。`.isFinite` で inf / -inf も明示的に弾く。
                guard let value = Double(raw), value.isFinite, (0...1).contains(value) else {
                    return .failure(.invalidDim(raw))
                }
                options.dim = value
                seenDim = true
                seenOther = true
                index += 2

            default:
                guard !seenExclusive else { return .failure(.exclusiveOptionMustBeAlone(token)) }
                if token.hasPrefix("-") {
                    return .failure(.unknownOption(token))
                }
                return .failure(.unexpectedArgument(token))
            }
        }

        return .success(options)
    }

    /// `--display` / `--output` / `--dim` の値として、`--` で始まるトークン (既知・未知を
    /// 問わない) は受理しない。値を省略したまま次のオプションを書いた場合
    /// (`--display --help` / `--display --unknown` 等) にそれを表示名 / サイズ / 不透明度
    /// として飲み込んでしまうと、`--help` などの単独指定規約 (spec §5.2.1) や未知オプション
    /// のエラー化を暗黙に破って成功扱いになってしまうため。負値 (`-0.1` 等) は単一の `-`
    /// なのでこの対象に含めず、従来どおり値として受理したうえで範囲チェックに委ねる。
    private static func looksLikeOptionToken(_ token: String) -> Bool {
        token.hasPrefix("--")
    }

    /// `--output` の値をパースする (spec §5.2.2 → §5.2.1)。
    ///
    /// プリセット名 → `WxH` の順に解決する。プリセット名に `x` を含むものは無く、`WxH` 形式は
    /// プリセット名のいずれとも一致しないため、この順序で取り違えは起きない。プリセット名の
    /// 照合だけは大文字小文字を無視する (`WxH` の区切りを小文字 `x` に限る規約は据え置く)。
    private static func parseOutputValue(_ raw: String) -> Result<OutputSize, ParsingError> {
        let normalized = raw.lowercased()
        if let preset = outputPresets.first(where: { $0.name.lowercased() == normalized }) {
            return .success(preset.size)
        }

        let parts = raw.split(separator: "x", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else {
            return .failure(.invalidOutputFormat(raw))
        }
        // `Int(_:)` は桁あふれ時に nil を返す。この nil を握り潰さずエラーにする (spec §5.2.1)。
        guard let width = Int(parts[0]), let height = Int(parts[1]) else {
            return .failure(.invalidOutputValue(raw))
        }
        guard width >= 2, width.isMultiple(of: 2), height >= 2, height.isMultiple(of: 2) else {
            return .failure(.invalidOutputDimension(raw))
        }
        return .success(OutputSize(width: width, height: height))
    }
}

/// `--help` (spec §5.1 / §5.2) の本文。
private let helpText = """
    Usage:
      recbox [--display <name|index>] [--output <WxH|preset>] [--dim <0.0-1.0>]
      recbox --list
      recbox --help
      recbox --version

    Options:
      --display <name|index>  Target display: partial name match (case-insensitive)
                               or the number shown by --list. Default: automatic selection.
      --output <WxH|preset>   Physical pixel size of the recording area, e.g. 1920x1080.
                               Presets (case-insensitive):
                                 HD / 720p    1280x720     QHD / 1440p  2560x1440
                                 FHD / 1080p  1920x1080    4K / 2160p   3840x2160
                                 8K / 4320p   7680x4320
                               Default: auto (largest 16:9 that fits the display).
      --dim <0.0-1.0>         Opacity of the mask outside the recording area. Default: 0.5.
      --list                  List connected displays and exit.
      --help                  Show this help and exit.
      --version               Show version and exit (format: `recbox 0.1.0`).
    """

/// `scaleX` / `scaleY` を `--list` / 通常起動時の出力用に整形する (spec §5.3 / §5.4)。
///
/// 小数第 1 位まで表示する。丸めた結果 `scaleX` と `scaleY` が一致する場合は 1 つだけ、
/// 一致しない場合は `2.0x/1.8x` の形式で両方を表示する。
private func formatScale(_ display: DisplayInfo) -> String {
    let x = String(format: "%.1f", display.scaleX)
    let y = String(format: "%.1f", display.scaleY)
    return x == y ? "\(x)x" : "\(x)x/\(y)x"
}

/// ポイント値を表示用に整形する (spec §5.3)。
///
/// 小数第 1 位まで丸め、整数になる場合は小数部を出さない。ポイント値は物理ピクセルを
/// スケールで割った値なので、`scaleX != scaleY` のディスプレイなどでは整数にならない。
private func formatPoints(_ value: CGFloat) -> String {
    let rounded = (value * 10).rounded() / 10
    if rounded == rounded.rounded() {
        return String(Int(rounded.rounded()))
    }
    return String(format: "%.1f", rounded)
}

/// 通常起動時の Display / Guide / OBS Crop / Output を stdout に表示する (spec §5.3)。
///
/// OBS のクロップフィルタにそのまま入力できる Left / Top / Right / Bottom を必ず含める。
/// 列の桁揃え・空白数は自動テストの対象外のため厳密には規定しない。
private func printStartupSummary(
    display: DisplayInfo,
    size: GuideGeometry.Size,
    crop: GuideGeometry.CropInsets
) {
    print(
        "Display:  \(display.name)  \(display.pixelWidth)x\(display.pixelHeight) "
            + "(scale \(formatScale(display)))"
    )
    print(
        "Guide:    \(formatPoints(size.pointWidth))x\(formatPoints(size.pointHeight)) pt, centered"
    )
    print(
        "OBS Crop  Left: \(crop.left)  Top: \(crop.top)  "
            + "Right: \(crop.right)  Bottom: \(crop.bottom)"
    )
    print("Output:   \(size.pixelWidth)x\(size.pixelHeight)")
    print("")
    print("Ctrl-C to quit.")
    // この後 run loop に入ったまま戻らないため、stdout がパイプ / ファイルへ
    // リダイレクトされている場合 (`recbox > log.txt &` 等) はブロックバッファリングにより
    // 終了時まで 1 文字も出力されない。crop 値は起動時に必ず見える必要があるため明示的に
    // フラッシュする。
    fflush(stdout)
}

/// SIGINT / SIGTERM を受ける `DispatchSourceSignal` の保持先 (spec §11)。
///
/// `DispatchSourceSignal` は解放されると停止するため、プロセス終了まで生存する場所に
/// 保持する必要がある。
private var terminationSignalSources: [DispatchSourceSignal] = []

/// Ctrl-C (SIGINT) と SIGTERM を受けて `NSApp.terminate(nil)` を呼ぶ (spec §11)。
///
/// `signal(SIGINT, handler)` だけでは NSApp の run loop にイベントが届かないため、
/// デフォルト動作を `SIG_IGN` で無効化したうえで `DispatchSourceSignal` で受け直す。
/// プロセスが終了すればウィンドウも消えるため、オーバーレイが画面に取り残される事故は
/// 起きない。
@MainActor
private func installTerminationHandlers() {
    for signalNumber in [SIGINT, SIGTERM] {
        signal(signalNumber, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)
        source.setEventHandler {
            // `queue: .main` で受けているため、この時点で必ずメインスレッド上にいる。
            MainActor.assumeIsolated { NSApp.terminate(nil) }
        }
        source.resume()
        terminationSignalSources.append(source)
    }
}

/// エラーメッセージを stderr に 1 行で出力する (spec §5.2.1 / §7.3)。
private func printError(_ message: String) {
    FileHandle.standardError.write(Data("Error: \(message)\n".utf8))
}

/// `--list` の出力を stdout に表示する (spec §5.4)。列の桁揃え・空白数は自動テストの
/// 対象外のため厳密には規定しない。
private func printDisplayList(_ displays: [DisplayInfo], defaultDisplay: DisplayInfo) {
    let nameWidth = displays.map(\.name.count).max() ?? 0
    for display in displays {
        let number = display.index + 1
        let name = display.name.padding(toLength: nameWidth, withPad: " ", startingAt: 0)
        let pointWidth = Int(display.frame.width.rounded())
        let pointHeight = Int(display.frame.height.rounded())
        var line =
            "\(number). \(name)   \(display.pixelWidth)x\(display.pixelHeight)"
            + "  (\(pointWidth)x\(pointHeight) pt @\(formatScale(display)))"
        if display.displayID == defaultDisplay.displayID {
            line += "  [default]"
        }
        print(line)
    }
}

/// `--output` が対象ディスプレイに収まらないときのエラーを stderr に出力する (spec §7.3)。
///
/// 起動時と、ディスプレイ構成変更後の再計算時 (spec §10) の両方から使う。エラー表示は
/// 2 行構成で、1 行目のインデントに合わせて代替ディスプレイの確認手段を案内する。
private func printSizeDoesNotFitError(_ error: Error) {
    printError((error as? LocalizedError)?.errorDescription ?? "\(error)")
    FileHandle.standardError.write(
        Data("       Run `recbox --list` to see available displays.\n".utf8)
    )
}

/// 直前に表示したガイドの状態 (spec §10)。再表示するかどうかの判定に使う。テスト対象 (§13.2)。
///
/// crop 値だけで比較してはならない。同解像度の別ディスプレイへ auto フォールバックした
/// 場合、crop 値は同じままでも OBS 側でキャプチャ対象のディスプレイを変える必要がある
/// ため、対象 `displayID` と表示名も比較対象に含める。物理解像度とスケールを含めるのは、
/// crop 値と output サイズが同じでも「拡大表示」設定の変更でポイント ↔ 物理ピクセルの
/// 対応が変わりうるため。ここに挙げた全項目が同じときだけ出力を省略する。
struct GuideSnapshot: Equatable {
    let displayID: CGDirectDisplayID
    let displayName: String
    let pixelWidth: Int
    let pixelHeight: Int
    let scaleX: CGFloat
    let scaleY: CGFloat
    let crop: GuideGeometry.CropInsets
    let outputPixelWidth: Int
    let outputPixelHeight: Int

    init(display: DisplayInfo, size: GuideGeometry.Size, crop: GuideGeometry.CropInsets) {
        self.displayID = display.displayID
        self.displayName = display.name
        self.pixelWidth = display.pixelWidth
        self.pixelHeight = display.pixelHeight
        self.scaleX = display.scaleX
        self.scaleY = display.scaleY
        self.crop = crop
        self.outputPixelWidth = size.pixelWidth
        self.outputPixelHeight = size.pixelHeight
    }
}

/// ディスプレイ構成変更後の Display / OBS Crop / Output を stdout に表示する (spec §10)。
///
/// 起動時 (§5.3) と違って `Guide` 行は出さず、OBS 側の設定に必要な 3 行だけをまとめて
/// 再表示する。
private func printDisplayChangeSummary(
    display: DisplayInfo,
    size: GuideGeometry.Size,
    crop: GuideGeometry.CropInsets
) {
    print(
        "Display changed: \(display.name)  \(display.pixelWidth)x\(display.pixelHeight) "
            + "(scale \(formatScale(display)))"
    )
    print(
        "OBS Crop  Left: \(crop.left)  Top: \(crop.top)  "
            + "Right: \(crop.right)  Bottom: \(crop.bottom)"
    )
    print("Output:   \(size.pixelWidth)x\(size.pixelHeight)")
    // 起動後の出力は run loop の中から行うため、stdout がパイプ / ファイルへ
    // リダイレクトされていると終了時までバッファに溜まったままになる。crop 値は
    // 変わった時点で見える必要があるため明示的にフラッシュする (spec §5.3 と同じ理由)。
    fflush(stdout)
}

/// ディスプレイ構成変更を監視してガイドを再計算する薄いブリッジ層 (spec §10)。
///
/// `NSScreen` / `NSApplication` に触れるため自動テストの対象外 (spec §13.2)。対象の再解決
/// (`DisplayResolver.reresolve`) と再表示要否の判定 (`GuideSnapshot`) は純粋関数側に置き、
/// この型は通知監視・debounce・描画更新・エラー終了だけを担う。
@MainActor
private final class DisplayChangeWatcher {
    /// debounce の待ち時間 (spec §10)。
    ///
    /// 通知は 1 回の構成変更で複数回発生し、途中の中間状態 (一時的にディスプレイが 0 枚に
    /// 見える等) が観測されうる。これがないと通常のモード変更や再接続の途中経過を
    /// 「ディスプレイが 1 枚も残らない」と誤判定して終了しうる。
    private static let debounceInterval: DispatchTimeInterval = .milliseconds(100)

    private let overlay: OverlayPanel
    private let requestedOutput: ArgumentParser.OutputSize?
    private let wasExplicitlySpecified: Bool
    private var targetDisplayID: CGDirectDisplayID
    private var snapshot: GuideSnapshot
    private var pendingRecalculation: DispatchWorkItem?
    /// `addObserver(forName:object:queue:using:)` が返すトークン。解除できるように保持する。
    private var observer: NSObjectProtocol?

    init(
        overlay: OverlayPanel,
        display: DisplayInfo,
        size: GuideGeometry.Size,
        crop: GuideGeometry.CropInsets,
        requestedOutput: ArgumentParser.OutputSize?,
        wasExplicitlySpecified: Bool
    ) {
        self.overlay = overlay
        self.requestedOutput = requestedOutput
        self.wasExplicitlySpecified = wasExplicitlySpecified
        self.targetDisplayID = display.displayID
        self.snapshot = GuideSnapshot(display: display, size: size, crop: crop)
    }

    /// 構成変更通知の監視を開始する。
    func start() {
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // `queue: .main` で受けているため、この時点で必ずメインスレッド上にいる。
            MainActor.assumeIsolated { self?.scheduleRecalculation() }
        }
    }

    /// 再計算を debounce して予約する (spec §10)。
    ///
    /// 保留中の再計算があれば置き換え、最後の通知から `debounceInterval` 後の
    /// スナップショットだけを反映する。
    private func scheduleRecalculation() {
        pendingRecalculation?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.recalculate() }
        }
        pendingRecalculation = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.debounceInterval, execute: work)
    }

    /// debounce 後の確定状態でガイドを再計算し、変化があれば再表示する (spec §10)。
    private func recalculate() {
        pendingRecalculation = nil

        let displays = DisplayResolver.enumerateDisplays(from: NSScreen.screens)
        let display: DisplayInfo
        switch DisplayResolver.reresolve(
            from: displays,
            targetDisplayID: targetDisplayID,
            wasExplicitlySpecified: wasExplicitlySpecified
        ) {
        case .resolved(let resolved):
            display = resolved
        case .targetLost:
            printError(
                "display \"\(snapshot.displayName)\" specified by --display is no longer connected"
            )
            exit(1)
        case .noDisplays:
            printError(
                DisplayResolver.SelectionError.noDisplays.errorDescription
                    ?? "no displays are connected"
            )
            exit(1)
        }

        let size: GuideGeometry.Size
        if let requested = requestedOutput {
            do {
                size = try GuideGeometry.explicitSize(
                    outputWidth: requested.width,
                    outputHeight: requested.height,
                    for: display
                )
            } catch {
                printSizeDoesNotFitError(error)
                exit(1)
            }
        } else {
            size = GuideGeometry.autoSize(for: display)
        }
        let crop = GuideGeometry.cropInsets(for: size, on: display)

        targetDisplayID = display.displayID
        // ディスプレイの並べ替えのように、再表示条件 (`GuideSnapshot`) には現れないが
        // パネルの位置には影響する変化もあるため、描画の更新は毎回行う。
        overlay.update(display: display, size: size, crop: crop)

        let updated = GuideSnapshot(display: display, size: size, crop: crop)
        guard updated != snapshot else { return }
        snapshot = updated
        printDisplayChangeSummary(display: display, size: size, crop: crop)
    }
}

/// `DisplayChangeWatcher` の保持先 (spec §10)。
///
/// 解放されると通知の監視と保留中の再計算が止まるため、プロセス終了まで生存する場所に
/// 保持する必要がある。
private var displayChangeWatcher: DisplayChangeWatcher?

switch ArgumentParser.parse(Array(CommandLine.arguments.dropFirst())) {
case .success(let options):
    if options.showHelp {
        print(helpText)
        exit(0)
    }
    if options.showVersion {
        print("recbox \(recboxVersion)")
        exit(0)
    }
    if options.showList {
        let displays = DisplayResolver.enumerateDisplays(from: NSScreen.screens)
        switch DisplayResolver.select(from: displays, displayArgument: nil) {
        case .success(let defaultDisplay):
            printDisplayList(displays, defaultDisplay: defaultDisplay)
            exit(0)
        case .failure(let error):
            printError(error.errorDescription ?? String(describing: error))
            exit(1)
        }
    }
    let displays = DisplayResolver.enumerateDisplays(from: NSScreen.screens)
    switch DisplayResolver.select(from: displays, displayArgument: options.display) {
    case .success(let display):
        let size: GuideGeometry.Size
        if let requested = options.outputSize {
            do {
                size = try GuideGeometry.explicitSize(
                    outputWidth: requested.width,
                    outputHeight: requested.height,
                    for: display
                )
            } catch {
                printSizeDoesNotFitError(error)
                exit(1)
            }
        } else {
            size = GuideGeometry.autoSize(for: display)
        }
        let crop = GuideGeometry.cropInsets(for: size, on: display)
        printStartupSummary(display: display, size: size, crop: crop)

        let app = NSApplication.shared
        // Dock にもメニューバーにも出さない (spec §9.3)。
        app.setActivationPolicy(.prohibited)
        let overlay = OverlayPanel(display: display, size: size, crop: crop, dim: options.dim)
        overlay.show()
        if !overlay.isVisible {
            // `.prohibited` で表示できない環境向けのフォールバック (spec §9.3)。自前の
            // ステータスアイテムを作らない限り `.accessory` でもメニューバーには出ない。
            app.setActivationPolicy(.accessory)
            overlay.show()
        }
        installTerminationHandlers()
        // ディスプレイ構成変更への追従 (spec §10)。`--display` の有無で対象が外れたときの
        // 挙動が変わるため、明示指定だったかどうかをそのまま渡す。
        let watcher = DisplayChangeWatcher(
            overlay: overlay,
            display: display,
            size: size,
            crop: crop,
            requestedOutput: options.outputSize,
            wasExplicitlySpecified: options.display != nil
        )
        watcher.start()
        displayChangeWatcher = watcher
        // `overlay` は最適化ビルドでは最後の参照 (可視性判定) の直後に解放されうる。
        // `NSPanel` の所有者がいなくなると run loop の途中でオーバーレイが消えるため、
        // `app.run()` を抜けるまで寿命を明示的に延ばす。
        withExtendedLifetime(overlay) {
            app.run()
        }
        exit(0)
    case .failure(let error):
        printError(error.errorDescription ?? String(describing: error))
        exit(1)
    }

case .failure(let error):
    printError(error.errorDescription ?? String(describing: error))
    exit(1)
}
