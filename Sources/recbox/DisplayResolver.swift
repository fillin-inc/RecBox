import AppKit
import CoreGraphics
import Foundation

/// 接続中ディスプレイの列挙 (spec §7.1) と、自動選択 (spec §6.1) を担う。
///
/// `[NSScreen]` → `[DisplayInfo]` の組み立て (テスト対象外) と、`[DisplayInfo]` から 1 枚を
/// 選ぶ純粋関数 (テスト対象) を分ける (spec §13.2)。
enum DisplayResolver {
    /// `[NSScreen]` から `[DisplayInfo]` を組み立てる (spec §7.1)。
    ///
    /// テスト対象外 (spec §13.2): `NSScreen` / `CGDisplay` に依存し、実ディスプレイと GUI
    /// セッションが必要なため。選択ロジックのテストは `DisplayInfo` を直接組み立てて行う。
    ///
    /// `CGDisplayCopyDisplayMode` は無効な display ID に対して nil を返す。`NSScreen.screens`
    /// を列挙してから問い合わせるまでの間にディスプレイが外れると nil になりうるため、
    /// 強制アンラップは使わずに該当ディスプレイを列挙結果から除外する。
    ///
    /// `index` は `NSScreen.screens` の並び順のうち、除外されなかったものだけを 0 から振り直した値。
    /// メニューの番号表示 (`index + 1`) と、自動選択の tie-break に使う。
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

    /// 自動選択 (spec §6.1) の純粋関数。テスト対象 (§13.2)。
    ///
    /// 物理ピクセル数 (`pxW * pxH`) が最大のものを選び、同点なら `index` が小さいものを選ぶ。
    /// ディスプレイが 1 枚もなければ `nil`。`AppState` と `MenuModel` から使う。
    static func autoSelect(from displays: [DisplayInfo]) -> DisplayInfo? {
        guard var best = displays.first else { return nil }
        for display in displays.dropFirst() {
            let bestPixels = best.pixelWidth * best.pixelHeight
            let displayPixels = display.pixelWidth * display.pixelHeight
            if displayPixels > bestPixels
                || (displayPixels == bestPixels && display.index < best.index)
            {
                best = display
            }
        }
        return best
    }
}
