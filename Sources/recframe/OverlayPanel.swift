import AppKit
import CoreGraphics
import QuartzCore

/// 背景を暗くするオーバーレイを 1 枚のディスプレイに表示する薄いブリッジ層 (spec §9)。
///
/// 実ディスプレイと GUI セッションに依存するため自動テストの対象外とする (spec §13.2)。
/// 位置とサイズの算出は `GuideGeometry` の純粋関数に委ね、この型は AppKit / CoreAnimation
/// への橋渡しだけを担う。
@MainActor
final class OverlayPanel {
    private let panel: NSPanel
    private let maskLayer = CAShapeLayer()

    /// 対象ディスプレイ全体を覆うパネルを生成する (spec §9.1)。表示は `show()` で行う。
    init(
        display: DisplayInfo,
        size: GuideGeometry.Size,
        crop: GuideGeometry.CropInsets,
        dim: Double
    ) {
        panel = NSPanel(
            contentRect: display.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        // 背面アプリをクリック・スクロール・ドラッグできるようにする。
        panel.ignoresMouseEvents = true
        // メニュー (`.popUpMenu`) の 1 段下。RecFrame 自身のメニューを背景の上に描かせるため
        // (spec §9.1)。通常のウィンドウ・メニューバーよりは上になる。
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        // NSPanel の `hidesOnDeactivate` は既定で true。アクティブにならないメニューバー
        // アプリ (spec §9.3) では他アプリを操作した瞬間にオーバーレイが消えてしまうため、
        // 明示的に切る。
        panel.hidesOnDeactivate = false
        // ガイドは中央固定で任意位置への移動はできない (spec §16)。
        panel.isMovable = false

        maskLayer.fillRule = .evenOdd
        maskLayer.fillColor = NSColor.black.withAlphaComponent(CGFloat(dim)).cgColor
        maskLayer.path = Self.maskPath(display: display, size: size, crop: crop)

        let contentView = NSView(frame: CGRect(origin: .zero, size: display.frame.size))
        contentView.wantsLayer = true
        // `contentView` の代入時に AppKit がフレームを合わせ直すため、レイヤーのフレームは
        // 代入後の `bounds` から与える。
        panel.contentView = contentView
        maskLayer.frame = contentView.bounds
        contentView.layer?.addSublayer(maskLayer)
    }

    /// オーバーレイを表示する (spec §9.1)。
    ///
    /// メニューバーアプリは通常アクティブにならず `makeKeyAndOrderFront(_:)` では前面に出ない
    /// ため、`orderFrontRegardless()` を使う。
    func show() {
        panel.orderFrontRegardless()
        // 画面に出た後のウィンドウは対象ディスプレイの backing scale を確定して持つ。手で
        // 生成した `CAShapeLayer` の `contentsScale` はこれに追随することを明示しておく。
        // 既定の 1.0 のままだと Retina で背景のエッジが 1 ポイント幅にアンチエイリアスされ、
        // crop 値が奇数のときに録画領域へ背景が 1px 混入しうるため (spec §9.2)。
        maskLayer.contentsScale = panel.backingScaleFactor
    }

    /// オーバーレイを隠す (spec §9.1)。パネルは破棄せず、次の `update(...)` で再利用する。
    func hide() {
        panel.orderOut(nil)
    }

    /// 設定変更・構成変更後の再計算結果を反映し、隠れていれば表示し直す (spec §5.9 / §10)。
    ///
    /// 背景のパスだけでなくパネルのフレームも毎回設定し直す。対象ディスプレイの解像度が
    /// 変わった場合はもちろん、ディスプレイの並べ替えでグローバル座標上の原点だけが動く
    /// 場合もあり、フレームを据え置くとオーバーレイが対象ディスプレイからずれるため。
    ///
    /// `CAShapeLayer` の `path` / `frame` 変更は既定で暗黙アニメーションが付く。ガイドの
    /// 境界が数百 ms かけて移動すると、その間に読み取った crop 値と画面上の枠が食い違うので
    /// 明示的に切る。
    func update(
        display: DisplayInfo,
        size: GuideGeometry.Size,
        crop: GuideGeometry.CropInsets,
        dim: Double
    ) {
        panel.setFrame(display.frame, display: true)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let contentView = panel.contentView {
            maskLayer.frame = contentView.bounds
        }
        maskLayer.fillColor = NSColor.black.withAlphaComponent(CGFloat(dim)).cgColor
        maskLayer.path = Self.maskPath(display: display, size: size, crop: crop)
        CATransaction.commit()
        // 対象ディスプレイが外れた直後は、パネルが表示先を失って画面から降りていることが
        // ある。フォールバック先で確実に見えるように出し直す。
        panel.orderFrontRegardless()
        maskLayer.contentsScale = panel.backingScaleFactor
    }

    /// 画面全体の矩形から録画領域を抜いた even-odd fill 用のパスを組み立てる (spec §9.2)。
    ///
    /// 穴 (`holeRect`) はウィンドウローカル座標で与え、値は spec §8 の crop 値から逆算する。
    /// §7 のポイント値から直接作らないのは、物理ピクセル数が奇数のディスプレイでガイド端が
    /// 半ピクセル位置に来て、背景のエッジと crop 境界が 0.5px ずれるためである。ずれると
    /// crop 領域に背景が混入し、録画の端に薄い暗線が出る。整数の crop 値から逆算すれば
    /// 定義上ずれない。
    ///
    /// `y` に `bottom` を使うのは AppKit が下原点だからで、spec §8 が `bottomDistance` を
    /// 丸めの基準に選んでいるのと同じ理由による。`top` を使うと余白が奇数ピクセルのときに
    /// 1px ずれる。
    private static func maskPath(
        display: DisplayInfo,
        size: GuideGeometry.Size,
        crop: GuideGeometry.CropInsets
    ) -> CGPath {
        let holeRect = CGRect(
            x: CGFloat(crop.left) / display.scaleX,
            y: CGFloat(crop.bottom) / display.scaleY,
            width: CGFloat(size.pixelWidth) / display.scaleX,
            height: CGFloat(size.pixelHeight) / display.scaleY
        )
        let path = CGMutablePath()
        path.addRect(CGRect(origin: .zero, size: display.frame.size))
        path.addRect(holeRect)
        return path
    }
}
