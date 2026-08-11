import AppKit
import CoreGraphics
import Foundation

/// 接続中ディスプレイの列挙 (spec §7.1) と、`--display` の値からの選択 (spec §6) を担う。
///
/// `[NSScreen]` → `[DisplayInfo]` の組み立て (テスト対象外) と、`[DisplayInfo]` + `--display`
/// の値から 1 枚を選ぶ純粋関数 (テスト対象) を分ける (spec §13.2)。
enum DisplayResolver {
    /// `--display` の値から対象ディスプレイを 1 枚に決められなかったときのエラー (spec §6.2)。
    enum SelectionError: Error, Equatable, LocalizedError {
        /// 接続中のディスプレイが 1 枚もない (spec §7.1 の nil 除外後を含む)。
        case noDisplays
        /// 名前がどのディスプレイの `name` にも部分一致しなかった。
        case nameNotFound(String)
        /// 名前が複数のディスプレイの `name` に部分一致した。
        case nameAmbiguous(String, matches: [String])
        /// 番号 (`--list` の番号) が接続中のディスプレイ数の範囲外だった。
        case indexOutOfRange(String, count: Int)

        var errorDescription: String? {
            switch self {
            case .noDisplays:
                return "no displays are connected"
            case .nameNotFound(let name):
                return
                    "no display matches \"\(name)\" (run --list to see connected displays)"
            case .nameAmbiguous(let name, let matches):
                return
                    "\"\(name)\" matches multiple displays: \(matches.joined(separator: ", ")) "
                    + "(run --list to disambiguate)"
            case .indexOutOfRange(let raw, let count):
                return
                    "display index \(raw) is out of range: \(count) display(s) connected "
                    + "(run --list to see connected displays)"
            }
        }
    }

    /// `[NSScreen]` から `[DisplayInfo]` を組み立てる (spec §7.1)。
    ///
    /// テスト対象外 (spec §13.2): `NSScreen` / `CGDisplay` に依存し、実ディスプレイと GUI
    /// セッションが必要なため。選択ロジックのテストは `DisplayInfo` を直接組み立てて行う。
    ///
    /// `CGDisplayCopyDisplayMode` は無効な display ID に対して nil を返す。`NSScreen.screens`
    /// を列挙してから問い合わせるまでの間にディスプレイが外れると nil になりうるため、
    /// 強制アンラップは使わずに該当ディスプレイを列挙結果から除外する。
    ///
    /// `--list` の番号は `NSScreen.screens` の並び順のうち、除外されなかったものだけを
    /// 1 から振り直す (`index` はその番号 - 1)。
    static func enumerateDisplays(from screens: [NSScreen]) -> [DisplayInfo] {
        var result: [DisplayInfo] = []
        for screen in screens {
            guard
                let number = screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber
            else { continue }
            let displayID = CGDirectDisplayID(number.uint32Value)
            guard let mode = CGDisplayCopyDisplayMode(displayID) else { continue }
            result.append(
                DisplayInfo(
                    displayID: displayID,
                    index: result.count,
                    name: screen.localizedName,
                    frame: screen.frame,
                    pixelWidth: mode.pixelWidth,
                    pixelHeight: mode.pixelHeight
                )
            )
        }
        return result
    }

    /// `[DisplayInfo]` と `--display` の値から 1 枚を選ぶ純粋関数 (spec §6)。テスト対象 (§13.2)。
    ///
    /// `displayArgument` が `nil` なら自動選択 (spec §6.1): 物理ピクセル数 (`pxW * pxH`) が
    /// 最大のものを選び、同点なら `index` (`--list` の番号 - 1) が小さいものを選ぶ。
    ///
    /// `displayArgument` が非 `nil` のとき、整数としてパースできる値は `--list` の番号
    /// (1 始まり) として、それ以外は名前の部分一致 (大文字小文字無視) として解決する
    /// (spec §6.2)。名前が複数一致 / 不一致、番号が範囲外の場合はエラーを返す。
    static func select(
        from displays: [DisplayInfo],
        displayArgument: String?
    ) -> Result<DisplayInfo, SelectionError> {
        guard !displays.isEmpty else { return .failure(.noDisplays) }

        guard let raw = displayArgument else {
            var best = displays[0]
            for display in displays.dropFirst() {
                let bestPixels = best.pixelWidth * best.pixelHeight
                let displayPixels = display.pixelWidth * display.pixelHeight
                if displayPixels > bestPixels
                    || (displayPixels == bestPixels && display.index < best.index)
                {
                    best = display
                }
            }
            return .success(best)
        }

        // `Int(raw)` は `+1` のような符号付き文字列も受理するが、spec §6.2 の「数字のみ」
        // は符号なしの数字だけを指すため、まず全文字が ASCII 数字であることを確認する。
        // 桁あふれで `Int(raw)` が nil になる場合も番号指定として扱い、名前検索に
        // フォールバックさせず範囲外エラーにする (`Int.max` を超える番号は必ず範囲外)。
        if raw.allSatisfy({ $0.isASCII && $0.isNumber }) {
            guard let number = Int(raw),
                let match = displays.first(where: { $0.index == number - 1 })
            else {
                return .failure(.indexOutOfRange(raw, count: displays.count))
            }
            return .success(match)
        }

        let needle = raw.lowercased()
        let matches = displays.filter { $0.name.lowercased().contains(needle) }
        switch matches.count {
        case 0:
            return .failure(.nameNotFound(raw))
        case 1:
            return .success(matches[0])
        default:
            return .failure(.nameAmbiguous(raw, matches: matches.map(\.name)))
        }
    }
}
