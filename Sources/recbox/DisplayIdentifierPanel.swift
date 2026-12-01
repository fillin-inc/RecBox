import AppKit

/// 「ディスプレイ」のサブメニューを開いている間、接続中の全ディスプレイの中央に番号を出す
/// 薄いブリッジ層 (spec §9.4)。
///
/// 実ディスプレイと GUI セッションに依存するため自動テストの対象外とする (spec §13.2)。
/// 番号の決め方は `MenuModel.displayNumber(of:)` に委ね、メニューの項目と必ず一致させる。
/// 録画範囲の表示 (`OverlayPanel`) とは独立していて、出し入れしても互いの表示に影響しない。
@MainActor
final class DisplayIdentifierPanel {
    /// 番号を出す四角の一辺 (ポイント)。
    private static let badgeSide: CGFloat = 220

    private var panels: [NSPanel] = []

    /// 番号を出していれば true。
    var isShown: Bool { !panels.isEmpty }

    /// `displays` の各ディスプレイの中央に番号を出す。すでに出していれば作り直す。
    func show(displays: [DisplayInfo]) {
        hide()
        panels = displays.map(Self.makePanel(for:))
        for panel in panels {
            panel.orderFrontRegardless()
        }
    }

    /// 番号を消す。出していなければ何もしない。
    func hide() {
        for panel in panels {
            panel.orderOut(nil)
        }
        panels = []
    }

    private static func makePanel(for display: DisplayInfo) -> NSPanel {
        let side = badgeSide
        let frame = CGRect(
            x: display.frame.midX - side / 2, y: display.frame.midY - side / 2,
            width: side, height: side)
        let panel = NSPanel(
            contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        // メニューや背面アプリの操作を妨げない。
        panel.ignoresMouseEvents = true
        // メニュー (`.popUpMenu`) より下、録画範囲のパネルと同じ段。同じ段では後から前面に出した
        // 側が上になるため、録画範囲の表示中でも番号が背景に隠れない (spec §9.4)。
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        // アクティブにならないメニューバーアプリでは、既定の true だと表示した瞬間に消える。
        panel.hidesOnDeactivate = false
        panel.isMovable = false

        let content = NSView(frame: CGRect(origin: .zero, size: frame.size))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.7).cgColor
        content.layer?.cornerRadius = 36
        content.layer?.masksToBounds = true

        let label = NSTextField(labelWithString: "\(MenuModel.displayNumber(of: display))")
        label.font = .systemFont(ofSize: 150, weight: .bold)
        label.textColor = .white
        label.alignment = .center
        label.sizeToFit()
        // 数字の高さに合わせた枠を、四角の中央に置く。
        label.frame = CGRect(
            x: 0, y: (side - label.frame.height) / 2, width: side, height: label.frame.height)
        label.autoresizingMask = [.width, .minYMargin, .maxYMargin]
        content.addSubview(label)

        panel.contentView = content
        return panel
    }
}
