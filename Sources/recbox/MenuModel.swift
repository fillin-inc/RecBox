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
    /// 「暗幕を表示」の直下に出す、表示できない理由の行 (spec §5.8)。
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

    static let separator = MenuItemDescriptor(title: "", kind: .separator, isEnabled: false)
}

/// メニューバーのアイコンの種類 (spec §5.1)。
enum MenuBarIcon: Equatable {
    /// 暗幕を隠している。
    case hidden
    /// 暗幕を表示している。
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
        return items
    }

    /// メニューバーのアイコンの種類。優先順位は 通知 > 表示中 > 非表示 (spec §5.1)。
    static func icon(for state: AppState) -> MenuBarIcon {
        if state.notice != nil { return .notice }
        return state.isShown ? .shown : .hidden
    }

    // MARK: - 部品

    private static func versionItem() -> MenuItemDescriptor {
        MenuItemDescriptor(title: "RecBox \(recboxVersion)", isEnabled: false)
    }

    private static func noticeItem(_ notice: Notice) -> MenuItemDescriptor {
        MenuItemDescriptor(title: "⚠ \(notice.message)", kind: .notice, isEnabled: false)
    }

    /// 「暗幕を表示 / 隠す」と、表示できないときの理由行 (spec §5.2 / §5.8)。
    private static func toggleItems(for state: AppState) -> [MenuItemDescriptor] {
        if state.isShown {
            return [MenuItemDescriptor(title: "暗幕を隠す", action: .hideGuide)]
        }
        switch state.resolveGuide() {
        case .guide:
            return [MenuItemDescriptor(title: "暗幕を表示", action: .showGuide)]
        case .unavailable(let reason):
            return [
                MenuItemDescriptor(title: "暗幕を表示", isEnabled: false, action: .showGuide),
                MenuItemDescriptor(title: reason.message, kind: .reason, isEnabled: false),
            ]
        }
    }
}
