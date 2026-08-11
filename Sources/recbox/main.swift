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
                return "--output must be in WxH format with a lowercase x: \(raw)"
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

    /// `--output` の値 (`WxH`) をパースする。区切りは小文字 `x` のみ受け付ける。
    private static func parseOutputValue(_ raw: String) -> Result<OutputSize, ParsingError> {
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
      recbox [--display <name|index>] [--output <WxH>] [--dim <0.0-1.0>]
      recbox --list
      recbox --help
      recbox --version

    Options:
      --display <name|index>  Target display: partial name match (case-insensitive)
                               or the number shown by --list. Default: automatic selection.
      --output <WxH>          Physical pixel size of the recording area, e.g. 1920x1080.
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
            let message = "Error: \(error.errorDescription ?? String(describing: error))\n"
            FileHandle.standardError.write(Data(message.utf8))
            exit(1)
        }
    }
    let displays = DisplayResolver.enumerateDisplays(from: NSScreen.screens)
    switch DisplayResolver.select(from: displays, displayArgument: options.display) {
    case .success:
        // TODO(#6): 選択したディスプレイを使ったオーバーレイ描画。
        exit(0)
    case .failure(let error):
        let message = "Error: \(error.errorDescription ?? String(describing: error))\n"
        FileHandle.standardError.write(Data(message.utf8))
        exit(1)
    }

case .failure(let error):
    let message = "Error: \(error.errorDescription ?? String(describing: error))\n"
    FileHandle.standardError.write(Data(message.utf8))
    exit(1)
}
