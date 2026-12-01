import AppKit

/// メニューバーのアイコン・メニュー・暗幕を、`AppState` から導出して動かす薄い層 (spec §11)。
///
/// `NSStatusItem` / `NSMenu` / `NSPanel` に触れるため自動テストの対象外とする (spec §13.2)。
/// 状態遷移・ガイドの解決・メニュー項目の記述はすべて `AppState` / `MenuModel` の純粋関数が
/// 担い、この型は結果を画面へ反映するだけにする。
@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var state: AppState
    private var statusItem: NSStatusItem?
    private var overlay: OverlayPanel?
    /// ステータスアイテムに付けるメニュー本体。開く直前に中身を作り直す (spec §11)。
    private let menu = NSMenu()

    init(displays: [DisplayInfo]) {
        state = AppState(displays: displays)
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
    }

    // MARK: - NSApplicationDelegate

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.menu = menu
        statusItem = item
        apply()
    }

    // MARK: - NSMenuDelegate

    /// メニューが開かれる直前に、現在の状態から作り直す (spec §11)。通知は表示済みにする (spec §5.7)。
    func menuNeedsUpdate(_ menu: NSMenu) {
        state = state.menuOpened()
        MenuBuilder.populate(
            menu, with: MenuModel.items(for: state), target: self,
            action: #selector(menuItemSelected(_:)))
    }

    /// 表示済みの通知を消す (spec §5.7)。選んだ項目の操作はこの後に届くため、メニューの中身は
    /// ここで触らず、アイコンだけを更新する。
    func menuDidClose(_ menu: NSMenu) {
        state = state.menuClosed()
        apply()
    }

    // MARK: - 操作

    @objc private func menuItemSelected(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? MenuAction else { return }
        switch action {
        case .showGuide:
            state = state.showing()
        case .hideGuide:
            state = state.hiding()
        case .selectDisplay(let choice):
            state = state.selectingDisplay(choice)
        case .selectOutput(let choice):
            state = state.selectingOutput(choice)
        case .selectDim(let level):
            state = state.selectingDim(level)
        case .quit:
            // 暗幕はプロセスとともに消える (spec §5.10)。
            NSApp.terminate(nil)
            return
        }
        apply()
    }

    // MARK: - 状態の反映 (spec §11)

    /// 現在の状態に、暗幕とメニューバーのアイコンを合わせる。状態を変えたら必ずここを通す。
    private func apply() {
        applyOverlay()
        applyIcon()
    }

    private func applyOverlay() {
        guard state.isShown, let guide = state.resolveGuide().guide else {
            overlay?.hide()
            return
        }
        if let overlay {
            overlay.update(
                display: guide.display, size: guide.size, crop: guide.crop,
                dim: state.dim.opacity)
        } else {
            let panel = OverlayPanel(
                display: guide.display, size: guide.size, crop: guide.crop,
                dim: state.dim.opacity)
            panel.show()
            overlay = panel
        }
    }

    private func applyIcon() {
        guard let button = statusItem?.button else { return }
        let symbol: String
        let description: String
        switch MenuModel.icon(for: state) {
        case .hidden:
            symbol = "rectangle.dashed"
            description = "RecBox (暗幕を隠しています)"
        case .shown:
            symbol = "rectangle.inset.filled"
            description = "RecBox (暗幕を表示しています)"
        case .notice:
            symbol = "exclamationmark.triangle"
            description = "RecBox (通知があります)"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)
        image?.isTemplate = true
        button.image = image
        // シンボルが取れない場合でもアイコンが消えて操作できなくならないよう、文字で代える。
        button.title = image == nil ? "RecBox" : ""
        button.setAccessibilityLabel(description)
    }
}
