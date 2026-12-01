import AppKit

/// `MenuModel` の項目記述から `NSMenu` を組み立てる薄いブリッジ層 (spec §11)。
///
/// `NSMenu` / `NSMenuItem` に触れるため自動テストの対象外とする (spec §13.2)。
/// 何を並べるかの判断は `MenuModel` が担い、この型は記述を AppKit の部品に写すだけにする。
@MainActor
enum MenuBuilder {
    /// `menu` の中身を `items` で作り直す。選べる項目は `target` の `action` を呼び、
    /// 選んだ操作は `NSMenuItem.representedObject` に `MenuAction` で載せる。
    ///
    /// メニューは開くたびに作り直されサブメニューも新しくなるため、`identifiesDisplays` の
    /// サブメニューには作るたびに `displaySubmenuDelegate` を設定する。`NSMenu.delegate` は
    /// 弱参照なので、呼び出し側が delegate を強参照で保つ。
    static func populate(
        _ menu: NSMenu, with items: [MenuItemDescriptor], target: AnyObject, action: Selector,
        displaySubmenuDelegate: NSMenuDelegate? = nil
    ) {
        menu.removeAllItems()
        // 項目の有効 / 無効は記述のとおりにする (responder chain に探させない)。
        menu.autoenablesItems = false
        for descriptor in items {
            menu.addItem(
                makeItem(
                    descriptor, target: target, action: action,
                    displaySubmenuDelegate: displaySubmenuDelegate))
        }
    }

    private static func makeItem(
        _ descriptor: MenuItemDescriptor, target: AnyObject, action: Selector,
        displaySubmenuDelegate: NSMenuDelegate?
    ) -> NSMenuItem {
        switch descriptor.kind {
        case .separator:
            return .separator()
        case .submenu(let children):
            let item = NSMenuItem(title: descriptor.title, action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: descriptor.title)
            populate(
                submenu, with: children, target: target, action: action,
                displaySubmenuDelegate: displaySubmenuDelegate)
            if descriptor.identifiesDisplays {
                submenu.delegate = displaySubmenuDelegate
            }
            item.submenu = submenu
            item.isEnabled = descriptor.isEnabled
            return item
        case .value(let label, let value, let copyText):
            let item = NSMenuItem(title: descriptor.title, action: nil, keyEquivalent: "")
            item.view = CopyValueRowView(label: label, value: value, copyText: copyText)
            // 無効な項目の埋め込みビューはマウスイベントを受けないおそれがあるため、
            // 項目自体は有効にし、コピーの可否はビューのボタン側で制御する (spec §5.6)。
            item.isEnabled = true
            return item
        case .normal, .notice, .reason:
            let item = NSMenuItem(title: descriptor.title, action: nil, keyEquivalent: "")
            item.isEnabled = descriptor.isEnabled
            item.state = descriptor.isChecked ? .on : .off
            if let menuAction = descriptor.action, descriptor.isEnabled {
                item.target = target
                item.action = action
                item.representedObject = menuAction
                if menuAction == .quit {
                    // ⌘Q (spec §5.10)。修飾キーの既定は ⌘。
                    item.keyEquivalent = "q"
                }
            }
            return item
        }
    }
}

/// 値と「コピー」ボタンを並べた、メニューに埋め込む行 (spec §5.6)。
///
/// 埋め込みビューのボタンはクリックしてもメニューを閉じないため、メニューを開いたまま
/// 4 つの値を続けてコピーできる。
@MainActor
final class CopyValueRowView: NSView {
    private static let idleTitle = "コピー"
    private static let copiedTitle = "✓"
    private static let copiedDuration: TimeInterval = 1

    private let copyText: String?
    private let button = NSButton()
    /// 連続して押したときに、古い予約が新しい「✓」を早く戻さないための世代。
    private var generation = 0

    init(label: String, value: String, copyText: String?) {
        self.copyText = copyText
        super.init(frame: NSRect(x: 0, y: 0, width: 260, height: 24))

        let labelField = NSTextField(labelWithString: label)
        labelField.frame = NSRect(x: 14, y: 3, width: 76, height: 17)
        labelField.autoresizingMask = [.maxXMargin]
        addSubview(labelField)

        let valueField = NSTextField(labelWithString: value)
        valueField.font = .monospacedDigitSystemFont(
            ofSize: NSFont.systemFontSize, weight: .regular)
        valueField.frame = NSRect(x: 92, y: 3, width: 90, height: 17)
        valueField.autoresizingMask = [.maxXMargin]
        addSubview(valueField)

        button.title = Self.idleTitle
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        button.frame = NSRect(x: 188, y: 2, width: 60, height: 20)
        button.autoresizingMask = [.minXMargin]
        button.isEnabled = copyText != nil
        button.target = self
        button.action = #selector(copyPressed)
        addSubview(button)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) は使わない")
    }

    // ボタン以外の場所のクリックでメニューが閉じたり、項目が選ばれたりしないようにする。
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}

    @objc private func copyPressed() {
        guard let copyText else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(copyText, forType: .string)

        button.title = Self.copiedTitle
        generation += 1
        let expected = generation
        // メニューの表示中は run loop がイベント追跡モードで回り、既定モードの `Timer` は
        // 発火しない。`DispatchQueue.main` のブロックはどのモードでも実行される (spec §5.6)。
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.copiedDuration) {
            [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == expected else { return }
                self.button.title = Self.idleTitle
            }
        }
    }
}
