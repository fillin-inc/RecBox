import CoreGraphics

/// メニュー項目を選んだときの操作 (spec §5.2)。状態の変更は `AppState` の遷移関数が担い、
/// ここでは何を選んだかだけを表す。
enum MenuAction: Equatable, Sendable {
    case showGuide
    case hideGuide
    case selectDisplay(DisplayChoice)
    case selectOutput(OutputChoice)
    case selectDim(DimLevel)
    case quit
}

/// メニュー項目の種類 (spec §5.2 / §11)。
enum MenuItemKind: Equatable, Sendable {
    /// 通常の項目 (選べる項目も、無効のラベルもこれで表す)。
    case normal
    case separator
    /// サブメニューを持つ項目。
    case submenu([MenuItemDescriptor])
    /// 先頭の通知行 (spec §5.7)。タイトルに `⚠` を含む。
    case notice
    /// 「録画範囲を表示」の直下に出す、表示できない理由の行 (spec §5.8)。
    case reason
    /// 値の行 (spec §5.6)。埋め込みビューで描き、`copyText` が `nil` のときはコピーボタンを無効にする。
    case value(label: String, value: String, copyText: String?)
}

/// メニュー項目 1 件の記述 (spec §11)。状態は持たず、`MenuModel` が `AppState` から作る。
struct MenuItemDescriptor: Equatable, Sendable {
    var title: String
    var kind: MenuItemKind = .normal
    var isChecked = false
    var isEnabled = true
    /// 選んだときの操作。操作の無い項目は `nil`。
    var action: MenuAction?
    /// サブメニューを開いている間、各ディスプレイに番号を出すか (spec §5.3 / §9.4)。
    /// ディスプレイのサブメニューだけが `true`。
    var identifiesDisplays = false

    static let separator = MenuItemDescriptor(title: "", kind: .separator, isEnabled: false)
}

/// メニューバーのアイコンの種類 (spec §5.1)。
enum MenuBarIcon: Equatable {
    /// 録画範囲を隠している。
    case hidden
    /// 録画範囲を表示している。
    case shown
    /// 通知がある。
    case notice
}

/// `AppState` から、メニューに何をどう並べるかの記述を作る純粋関数群 (spec §5 / §11)。
///
/// `NSMenu` の生成はここに含めない (薄い層が記述から組み立てる)。
enum MenuModel {
    /// メニュー全体の項目 (spec §5.2)。
    static func items(for state: AppState) -> [MenuItemDescriptor] {
        var items: [MenuItemDescriptor] = []
        items.append(versionItem())
        items.append(.separator)
        if let notice = state.notice {
            items.append(noticeItem(notice))
        }
        items.append(contentsOf: toggleItems(for: state))
        items.append(.separator)
        items.append(displayMenu(for: state))
        items.append(outputMenu(for: state))
        items.append(dimMenu(for: state))
        items.append(.separator)
        items.append(contentsOf: valueItems(for: state))
        items.append(.separator)
        items.append(MenuItemDescriptor(title: "RecFrame を終了", action: .quit))
        return items
    }

    /// メニューバーのアイコンの種類。優先順位は 通知 > 表示中 > 非表示 (spec §5.1)。
    static func icon(for state: AppState) -> MenuBarIcon {
        if state.notice != nil { return .notice }
        return state.isShown ? .shown : .hidden
    }

    // MARK: - 部品

    private static func versionItem() -> MenuItemDescriptor {
        MenuItemDescriptor(title: "RecFrame \(recframeVersion)", isEnabled: false)
    }

    private static func noticeItem(_ notice: Notice) -> MenuItemDescriptor {
        MenuItemDescriptor(title: "⚠ \(notice.message)", kind: .notice, isEnabled: false)
    }

    /// 「録画範囲を表示 / 隠す」と、表示できないときの理由行 (spec §5.2 / §5.8)。
    private static func toggleItems(for state: AppState) -> [MenuItemDescriptor] {
        if state.isShown {
            return [MenuItemDescriptor(title: "録画範囲を隠す", action: .hideGuide)]
        }
        switch state.resolveGuide() {
        case .guide:
            return [MenuItemDescriptor(title: "録画範囲を表示", action: .showGuide)]
        case .unavailable(let reason):
            return [
                MenuItemDescriptor(title: "録画範囲を表示", isEnabled: false, action: .showGuide),
                MenuItemDescriptor(title: reason.message, kind: .reason, isEnabled: false),
            ]
        }
    }

    // MARK: - サブメニュー

    /// 現時点で録画範囲の対象になるディスプレイ。表示中は固定された対象、隠している間は選択から決める。
    /// 個別に選んだディスプレイが外れている場合や、ディスプレイが無い場合は `nil`。
    private static func targetDisplay(for state: AppState) -> DisplayInfo? {
        if let id = state.shownDisplayID,
            let shown = state.displays.first(where: { $0.displayID == id })
        {
            return shown
        }
        switch state.displayChoice {
        case .auto:
            return DisplayResolver.autoSelect(from: state.displays)
        case .display(let id, _):
            return state.displays.first { $0.displayID == id }
        }
    }

    /// ディスプレイのサブメニュー (spec §5.3)。
    private static func displayMenu(for state: AppState) -> MenuItemDescriptor {
        var children: [MenuItemDescriptor] = []

        let autoTitle: String
        if let largest = DisplayResolver.autoSelect(from: state.displays) {
            autoTitle = "自動 (最大: \(numberedName(largest)))"
        } else {
            autoTitle = "自動"
        }
        children.append(
            MenuItemDescriptor(
                title: autoTitle, isChecked: state.displayChoice == .auto,
                action: .selectDisplay(.auto)))
        children.append(.separator)

        var selectedIsConnected = false
        for display in state.displays {
            let choice = DisplayChoice.display(id: display.displayID, name: display.name)
            let isSelected: Bool
            if case .display(let id, _) = state.displayChoice, id == display.displayID {
                isSelected = true
                selectedIsConnected = true
            } else {
                isSelected = false
            }
            children.append(
                MenuItemDescriptor(
                    title:
                        "\(numberedName(display))  \(display.pixelWidth)x\(display.pixelHeight)",
                    isChecked: isSelected, action: .selectDisplay(choice)))
        }

        // 選んだディスプレイが外れている間は、選択の所在を見失わないよう末尾に残す (spec §5.3)。
        if case .display(_, let name) = state.displayChoice, !selectedIsConnected {
            children.append(
                MenuItemDescriptor(title: "\(name) (未接続)", isChecked: true, isEnabled: false))
        }
        return MenuItemDescriptor(
            title: "ディスプレイ", kind: .submenu(children), identifiesDisplays: true)
    }

    /// ディスプレイの識別番号 (1 始まり)。メニューの項目と、各画面に出す番号 (spec §5.3) で
    /// 同じ値を使う。
    static func displayNumber(of display: DisplayInfo) -> Int {
        display.index + 1
    }

    /// `<番号>: <名前>`。メニューの項目名に使う (spec §5.3)。
    static func numberedName(_ display: DisplayInfo) -> String {
        "\(displayNumber(of: display)): \(display.name)"
    }

    /// 出力サイズのサブメニュー (spec §5.4)。収まらないプリセットは無効にする。
    private static func outputMenu(for state: AppState) -> MenuItemDescriptor {
        let target = targetDisplay(for: state)
        var children: [MenuItemDescriptor] = []

        for preset in Presets.outputPresets {
            // 対象ディスプレイが決まらないときは収まるか判定できないため、無効にしない。
            let fits =
                target.map {
                    (try? GuideGeometry.explicitSize(
                        outputWidth: preset.width, outputHeight: preset.height, for: $0)) != nil
                } ?? true
            children.append(
                MenuItemDescriptor(
                    title: "\(preset.name)  \(preset.width)x\(preset.height)",
                    isChecked: state.outputChoice == .preset(preset), isEnabled: fits,
                    action: .selectOutput(.preset(preset))))
        }
        return MenuItemDescriptor(title: "出力サイズ", kind: .submenu(children))
    }

    /// 背景の暗さのサブメニュー (spec §5.5)。
    private static func dimMenu(for state: AppState) -> MenuItemDescriptor {
        let children = Presets.dimLevels.map { level in
            MenuItemDescriptor(
                title: level.percentText, isChecked: state.dim == level,
                action: .selectDim(level))
        }
        return MenuItemDescriptor(title: "背景の暗さ", kind: .submenu(children))
    }

    // MARK: - クロップ値

    /// OBS クロップ値 4 つと出力サイズの行 (spec §5.6)。録画範囲を隠している間も値を出す。
    /// 表示できないときは `—` とし、コピーできない (`copyText` が `nil`)。
    private static func valueItems(for state: AppState) -> [MenuItemDescriptor] {
        let guide = state.resolveGuide().guide
        func row(_ label: String, _ value: Int?) -> MenuItemDescriptor {
            let text = value.map(String.init)
            return MenuItemDescriptor(
                title: label, kind: .value(label: label, value: text ?? "—", copyText: text),
                isEnabled: false)
        }
        let sizeText = guide.map { "\($0.size.pixelWidth)x\($0.size.pixelHeight)" }
        return [
            MenuItemDescriptor(title: "OBS クロップ値", isEnabled: false),
            row("左", guide?.crop.left),
            row("上", guide?.crop.top),
            row("右", guide?.crop.right),
            row("下", guide?.crop.bottom),
            MenuItemDescriptor(
                title: "出力サイズ",
                kind: .value(label: "出力サイズ", value: sizeText ?? "—", copyText: sizeText),
                isEnabled: false),
        ]
    }
}
