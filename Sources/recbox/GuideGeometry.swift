import CoreGraphics
import Foundation

/// ディスプレイ 1 枚分の情報 (spec §13.2)。
///
/// `NSScreen` / `CGDisplay` から実際の値を組み立てる層 (#5) と、ここから先の
/// サイズ / crop 値算出 (画面を必要としない純粋な計算) を分離するための境界。
struct DisplayInfo: Equatable {
    /// 構成変更をまたいで対象ディスプレイを同定するための ID (spec §10)。
    let displayID: CGDirectDisplayID
    /// メニューに出す番号 - 1 (除外されなかったディスプレイを 0 から振った値)。
    let index: Int
    /// `NSScreen.localizedName`。
    let name: String
    /// `NSScreen.frame` (ポイント、グローバル座標)。
    let frame: CGRect
    /// `CGDisplayCopyDisplayMode` の `pixelWidth`。
    let pixelWidth: Int
    /// `CGDisplayCopyDisplayMode` の `pixelHeight`。
    let pixelHeight: Int

    /// ポイント → 物理ピクセルの X 方向スケール。
    var scaleX: CGFloat { CGFloat(pixelWidth) / frame.width }
    /// ポイント → 物理ピクセルの Y 方向スケール。
    var scaleY: CGFloat { CGFloat(pixelHeight) / frame.height }
}

/// 録画ガイドの出力サイズと OBS クロップ値を算出する純粋関数群 (spec §7 / §8)。
///
/// 画面を必要としない計算のみを扱い、`DisplayInfo` だけを入力に取る (spec §13.2)。
enum GuideGeometry {
    /// ガイドの出力サイズ。物理ピクセルとポイントの両方を保持する。
    struct Size: Equatable {
        /// 物理ピクセル単位の幅 (常に偶数)。
        let pixelWidth: Int
        /// 物理ピクセル単位の高さ (常に偶数)。
        let pixelHeight: Int
        /// ガイドウィンドウの描画に使うポイント単位の幅。
        let pointWidth: CGFloat
        /// ガイドウィンドウの描画に使うポイント単位の高さ。
        let pointHeight: CGFloat
    }

    /// OBS の Source Filter (Crop/Pad) に設定するクロップ値。すべて物理ピクセル単位 (spec §8)。
    struct CropInsets: Equatable {
        let left: Int
        let right: Int
        let top: Int
        let bottom: Int
    }

    /// `--output` 明示時に指定サイズが対象ディスプレイに収まらなかったときのエラー (spec §7.3)。
    struct SizeDoesNotFitError: Error, Equatable, LocalizedError {
        let displayName: String
        let requestedWidth: Int
        let requestedHeight: Int
        /// 対象ディスプレイの物理解像度を偶数に切り捨てた最大サイズ。
        let maxWidth: Int
        let maxHeight: Int

        var errorDescription: String? {
            "\(requestedWidth)x\(requestedHeight) does not fit on \"\(displayName)\""
                + " (max \(maxWidth)x\(maxHeight))."
        }
    }

    /// `--output` 省略時 (auto) のガイドサイズを算出する (spec §7.2)。
    ///
    /// auto の 16:9 は物理ピクセル上のアスペクト比として定義する。ポイント上で 16:9 を
    /// 作ってから X / Y 別々のスケールを掛けると `scaleX != scaleY` のディスプレイで
    /// 物理出力が 16:9 にならないため、先に物理ピクセルで出力サイズを確定し、その後
    /// ポイントへ逆換算する。
    ///
    /// 丸めは `floor` (切り捨て) を使う。`round` は切り上げ方向に振れるため、
    /// `rawW` / `rawH` が奇数のとき算出値が画面をはみ出しうる。auto は定義上必ず
    /// 画面に収まらなければならない。
    ///
    /// `rawW` / `rawH` は `min(pxW, pxH * 16 / 9)` の分岐によって一方が整数、
    /// もう一方が非整数の比になる。非整数側を先に Int 除算で丸めてから他方を
    /// 再計算すると (`rawH = rawW * 9 / 16` を Int 丸め後の `rawW` から求める等)
    /// 二重に切り捨てが効いて `floor` 1 回分より値が小さくなることがある
    /// (例: 3000x1000 で `rawW` を先に 1777 に丸めてから `rawH` を求めると 998 になり、
    /// 本来の 1000 より小さくなる)。分岐ごとに整数のまま確定する側と、
    /// 非負数の Int 除算が `floor` と等価であることを利用して安全に丸められる側を
    /// 分けて計算することで、この二重丸めを避ける。
    static func autoSize(for display: DisplayInfo) -> Size {
        let pxW = display.pixelWidth
        let pxH = display.pixelHeight

        // `pxW <= pxH * 16 / 9` を割り算を使わずに判定する (クロス乗算)。
        let isWidthConstrained = pxW * 9 <= pxH * 16

        let rawW: Int
        let rawH: Int
        if isWidthConstrained {
            // 幅基準: rawW = pxW (整数のまま確定)。rawH = pxW * 9 / 16 は非負数の
            // Int 除算が floor と等価なので、そのまま丸めてよい。
            rawW = pxW
            rawH = pxW * 9 / 16
        } else {
            // 高さ基準: rawH = pxH (整数のまま確定)。rawW = pxH * 16 / 9 も同様に
            // floor と等価な Int 除算で安全に丸められる。
            rawW = pxH * 16 / 9
            rawH = pxH
        }

        // pixelWidth / pixelHeight は非負なので、Int の除算は floor と等価。
        let outW = (rawW / 2) * 2
        let outH = (rawH / 2) * 2

        return Size(
            pixelWidth: outW,
            pixelHeight: outH,
            pointWidth: CGFloat(outW) / display.scaleX,
            pointHeight: CGFloat(outH) / display.scaleY
        )
    }

    /// `--output` 明示時のガイドサイズを算出する (spec §7.3)。
    ///
    /// 収まるかどうかは物理ピクセルで判定する (`outW <= pxW && outH <= pxH`)。
    /// 収まらない場合は `SizeDoesNotFitError` を投げる。エラーに含める最大サイズは、
    /// `--output` が任意アスペクトを許可する都合上 auto が算出する 16:9 の値ではなく、
    /// 対象ディスプレイの物理解像度を偶数に切り捨てた値とする。
    static func explicitSize(
        outputWidth: Int,
        outputHeight: Int,
        for display: DisplayInfo
    ) throws -> Size {
        guard outputWidth <= display.pixelWidth, outputHeight <= display.pixelHeight else {
            throw SizeDoesNotFitError(
                displayName: display.name,
                requestedWidth: outputWidth,
                requestedHeight: outputHeight,
                maxWidth: (display.pixelWidth / 2) * 2,
                maxHeight: (display.pixelHeight / 2) * 2
            )
        }
        return Size(
            pixelWidth: outputWidth,
            pixelHeight: outputHeight,
            pointWidth: CGFloat(outputWidth) / display.scaleX,
            pointHeight: CGFloat(outputHeight) / display.scaleY
        )
    }

    /// OBS のクロップ値を算出する (spec §8)。ガイドは常に対象ディスプレイの中央に配置する。
    ///
    /// crop の `top` は画面上端から、AppKit の `y` は画面下端から測るため、両者を
    /// 同じ値として扱わない。中央配置であっても、余白の物理ピクセル数が奇数なら
    /// 丸めた上端距離と下端距離は 1px 食い違う。そこで下端距離 (`bottomDistance`) を
    /// 先に丸め、`top` はその残差として算出することで、`left + right + outW == pxW` /
    /// `top + bottom + outH == pxH` の不変条件を常に満たす。
    static func cropInsets(for size: Size, on display: DisplayInfo) -> CropInsets {
        let frame = display.frame
        let guideX = frame.origin.x + (frame.width - size.pointWidth) / 2
        let guideY = frame.origin.y + (frame.height - size.pointHeight) / 2

        let leftDistance = Int(((guideX - frame.origin.x) * display.scaleX).rounded())
        let bottomDistance = Int(((guideY - frame.origin.y) * display.scaleY).rounded())

        return CropInsets(
            left: leftDistance,
            right: display.pixelWidth - leftDistance - size.pixelWidth,
            top: display.pixelHeight - bottomDistance - size.pixelHeight,
            bottom: bottomDistance
        )
    }
}
