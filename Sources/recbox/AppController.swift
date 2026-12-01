import AppKit

/// メニューバーのアイコン・メニュー・録画範囲の表示を、`AppState` から導出して動かす薄い層 (spec §11)。
///
/// `NSStatusItem` / `NSMenu` / `NSPanel` に触れるため自動テストの対象外とする (spec §13.2)。
/// 状態遷移・ガイドの解決・メニュー項目の記述はすべて `AppState` / `MenuModel` の純粋関数が
/// 担い、この型は結果を画面へ反映するだけにする。
@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var state: AppState
    private var statusItem: NSStatusItem?
    private var overlay: OverlayPanel?
    /// 「ディスプレイ」のサブメニューを開いている間だけ出す番号 (spec §9.4)。録画範囲の表示とは独立。
    private let identifierPanel = DisplayIdentifierPanel()
    /// ディスプレイのサブメニューの開閉を受ける delegate。`NSMenu.delegate` は弱参照で、
    /// サブメニューは開くたびに作り直されるため、ここで強参照を保ち、作り直しのたびに設定する。
    private let displaySubmenuDelegate = DisplaySubmenuDelegate()
    /// ステータスアイテムに付けるメニュー本体。開く直前に中身を作り直す (spec §11)。
    private let menu = NSMenu()
    /// メニューが開いている (トラッキング中の) 間だけ true。構成変更で閉じるかの判断に使う (spec §10)。
    private var isMenuOpen = false
    /// ディスプレイ構成変更の debounce 用タイマー。保留中の再計算があれば置き換える (spec §10)。
    private var displayChangeTimer: Timer?

    /// 構成変更の通知を集約する時間 (spec §10)。
    private static let displayChangeDebounce: TimeInterval = 0.1

    init(displays: [DisplayInfo]) {
        state = AppState(displays: displays)
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        displaySubmenuDelegate.onOpen = { [weak self] in self?.showDisplayIdentifiers() }
        displaySubmenuDelegate.onClose = { [weak self] in self?.identifierPanel.hide() }
    }

    // MARK: - NSApplicationDelegate

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.menu = menu
        statusItem = item
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenParametersDidChange(_:)),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        apply()
    }

    func applicationWillTerminate(_ notification: Notification) {
        displayChangeTimer?.invalidate()
        displayChangeTimer = nil
        identifierPanel.hide()
        NotificationCenter.default.removeObserver(self)
    }

    /// `RecBox.app` が起動中にもう一度開かれたとき、マウスカーソルの位置にメニューを出す (spec §5.11)。
    /// アイコンがメニューバーの項目の多さやノッチで隠れていても、全操作と終了ができるようにする。
    func applicationShouldHandleReopen(
        _ sender: NSApplication, hasVisibleWindows flag: Bool
    ) -> Bool {
        // `popUp` はメニューを閉じるまで戻らない。Apple Event の処理の中で止まらないよう、
        // 次の実行ループに回す。すでにメニューが開いているなら重ねて出さない。
        Task { @MainActor [weak self] in
            guard let self, !self.isMenuOpen else { return }
            // メニューバーアプリは通常アクティブでないため、前面にしないとメニューが
            // キー入力やクリックを受けられないことがある。
            NSApp.activate()
            // `in: nil` の `at:` はスクリーン座標で、`NSEvent.mouseLocation` と同じ系。
            self.menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
        // 既定の再オープン処理 (ウィンドウを開く等) は不要。
        return false
    }

    // MARK: - ディスプレイ構成の変更 (spec §10)

    /// 構成変更の通知は短時間に複数回届き、途中の中間状態が見えうる。最後の通知から 100ms
    /// 後に 1 回だけ反映するため、保留中のタイマーを置き換える。
    @objc private func screenParametersDidChange(_ notification: Notification) {
        displayChangeTimer?.invalidate()
        // メニューのトラッキング中 (イベントトラッキングのモード) でも発火するよう、
        // `.common` モードで登録する。
        let timer = Timer(timeInterval: Self.displayChangeDebounce, repeats: false) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.applyDisplayChange() }
        }
        RunLoop.main.add(timer, forMode: .common)
        displayChangeTimer = timer
    }

    /// debounce 後の確定状態でディスプレイ一覧を取り直し、状態へ反映する。
    private func applyDisplayChange() {
        displayChangeTimer = nil
        let displays = DisplayResolver.enumerateDisplays(from: NSScreen.screens)
        let next = state.applyingDisplayChange(displays)
        let changed = next != state
        state = next
        apply()
        // 一覧が変わると、出ている番号は古い一覧のままになる。一覧が同じなら、開いている
        // サブメニューの番号を消さない。
        if changed {
            identifierPanel.hide()
        }
        // 開いているメニューは古い状態で組まれている。そのままだと古い crop 値をコピーしたり、
        // 外れたディスプレイを選んだりできてしまうため閉じる。`menuDidClose` が呼ばれ、
        // 表示前の通知は残る (spec §5.7)。次に開くときに最新の状態で作り直される。
        if changed && isMenuOpen {
            menu.cancelTracking()
        }
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
    }

    /// メニューが開かれる直前に、現在の状態から作り直す (spec §11)。通知は表示済みにする (spec §5.7)。
    func menuNeedsUpdate(_ menu: NSMenu) {
        state = state.menuOpened()
        MenuBuilder.populate(
            menu, with: MenuModel.items(for: state), target: self,
            action: #selector(menuItemSelected(_:)),
            displaySubmenuDelegate: displaySubmenuDelegate)
    }

    /// ディスプレイのサブメニューが開いたとき、メニューの項目と同じ番号を全画面に出す (spec §5.3)。
    private func showDisplayIdentifiers() {
        identifierPanel.show(displays: state.displays)
    }

    /// 表示済みの通知を消す (spec §5.7)。選んだ項目の操作はこの後に届くため、メニューの中身は
    /// ここで触らず、アイコンだけを更新する。
    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
        // サブメニューの `menuDidClose` が親より先に (または親だけ) 届く保証はないため、
        // 親のメニューが閉じたときにも必ず消す (spec §9.4)。
        identifierPanel.hide()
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
            // 録画範囲の表示はプロセスとともに消える (spec §5.10)。
            NSApp.terminate(nil)
            return
        }
        apply()
    }

    // MARK: - 状態の反映 (spec §11)

    /// 現在の状態に、録画範囲の表示とメニューバーのアイコンを合わせる。状態を変えたら必ずここを通す。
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
            description = "RecBox (録画範囲を隠しています)"
        case .shown:
            symbol = "rectangle.inset.filled"
            description = "RecBox (録画範囲を表示しています)"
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

/// 「ディスプレイ」のサブメニューの開閉を、`AppController` のクロージャへ橋渡しする (spec §9.4)。
///
/// `AppController` は親メニューの delegate を兼ねるため、サブメニュー用は別の型にして
/// 親の `menuWillOpen` / `menuDidClose` と取り違えないようにする。
@MainActor
final class DisplaySubmenuDelegate: NSObject, NSMenuDelegate {
    var onOpen: () -> Void = {}
    var onClose: () -> Void = {}

    func menuWillOpen(_ menu: NSMenu) {
        onOpen()
    }

    func menuDidClose(_ menu: NSMenu) {
        onClose()
    }
}
