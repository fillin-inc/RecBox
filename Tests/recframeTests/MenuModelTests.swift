import CoreGraphics
import Testing

@testable import recframe

private func display(
    id: CGDirectDisplayID, index: Int, name: String, pixelWidth: Int, pixelHeight: Int
) -> DisplayInfo {
    DisplayInfo(
        displayID: id, index: index, name: name,
        frame: CGRect(x: 0, y: 0, width: pixelWidth / 2, height: pixelHeight / 2),
        pixelWidth: pixelWidth, pixelHeight: pixelHeight)
}

private let builtIn = display(
    id: 1, index: 0, name: "Built-in", pixelWidth: 3024, pixelHeight: 1964)
private let uhd = display(
    id: 2, index: 1, name: "LG UltraFine", pixelWidth: 3840, pixelHeight: 2160)

private func title(_ items: [MenuItemDescriptor]) -> [String] { items.map(\.title) }

private func item(_ title: String, in items: [MenuItemDescriptor]) -> MenuItemDescriptor? {
    items.first { $0.title == title }
}

@Suite struct MenuModelToggleTests {
    @Test func hiddenShowsEnabledShowItem() {
        let items = MenuModel.items(for: AppState(displays: [uhd]))
        let show = item("録画範囲を表示", in: items)
        #expect(show?.isEnabled == true)
        #expect(show?.action == .showGuide)
        #expect(item("録画範囲を隠す", in: items) == nil)
    }

    @Test func shownOffersHideInstead() {
        let state = AppState(displays: [uhd]).showing()
        let items = MenuModel.items(for: state)
        #expect(item("録画範囲を隠す", in: items)?.action == .hideGuide)
        #expect(item("録画範囲を表示", in: items) == nil)
    }

    @Test func unavailableDisablesShowAndAddsReasonRightBelow() {
        var state = AppState(displays: [builtIn])
        state.outputChoice = .preset(Presets.outputPresets.first { $0.name == "4K" }!)
        let items = MenuModel.items(for: state)
        let index = items.firstIndex { $0.title == "録画範囲を表示" }!
        #expect(items[index].isEnabled == false)
        #expect(items[index + 1].kind == .reason)
        #expect(items[index + 1].title == "4K は Built-in に収まりません (最大 3024x1964)")
        #expect(items[index + 1].isEnabled == false)
    }

    @Test func noReasonWhenAvailable() {
        let items = MenuModel.items(for: AppState(displays: [uhd]))
        #expect(items.allSatisfy { $0.kind != .reason })
    }

    @Test func noDisplaysGivesReason() {
        let items = MenuModel.items(for: AppState(displays: []))
        #expect(item("ディスプレイが見つかりません", in: items)?.kind == .reason)
        #expect(item("録画範囲を表示", in: items)?.isEnabled == false)
    }
}

@Suite struct MenuModelNoticeTests {
    @Test func noticeRowAppearsOnlyWithNotice() {
        var state = AppState(displays: [uhd])
        #expect(MenuModel.items(for: state).allSatisfy { $0.kind != .notice })

        state.notice = Notice(kind: .noDisplays)
        let notices = MenuModel.items(for: state).filter { $0.kind == .notice }
        #expect(title(notices) == ["⚠ ディスプレイが見つからないため録画範囲を隠しました"])
        #expect(notices.first?.isEnabled == false)
    }

    @Test func noticeRowComesBeforeToggle() {
        var state = AppState(displays: [uhd])
        state.notice = Notice(kind: .noDisplays)
        let items = MenuModel.items(for: state)
        let noticeIndex = items.firstIndex { $0.kind == .notice }!
        let toggleIndex = items.firstIndex { $0.title == "録画範囲を表示" }!
        #expect(noticeIndex < toggleIndex)
    }

    @Test func noticeAndReasonBothShown() {
        var state = AppState(displays: [])
        state.notice = Notice(kind: .noDisplays)
        let items = MenuModel.items(for: state)
        #expect(items.contains { $0.kind == .notice })
        #expect(items.contains { $0.kind == .reason })
    }
}

private func submenu(_ title: String, in items: [MenuItemDescriptor]) -> [MenuItemDescriptor] {
    guard let found = item(title, in: items), case .submenu(let children) = found.kind else {
        return []
    }
    return children
}

@Suite struct MenuModelSubmenuTests {
    @Test func displayMenuListsAutoAndNumberedDisplays() {
        let items = MenuModel.items(for: AppState(displays: [builtIn, uhd]))
        let children = submenu("ディスプレイ", in: items)
        #expect(
            title(children) == [
                "自動 (最大: 2: LG UltraFine)", "",
                "1: Built-in  3024x1964", "2: LG UltraFine  3840x2160",
            ])
        #expect(children[0].isChecked)
        #expect(children[2].action == .selectDisplay(.display(id: 1, name: "Built-in")))
    }

    @Test func onlyDisplaySubmenuIdentifiesDisplays() {
        let items = MenuModel.items(for: AppState(displays: [builtIn, uhd]))
        let flagged = items.filter(\.identifiesDisplays).map(\.title)
        #expect(flagged == ["ディスプレイ"])
    }

    @Test func displayNumberIsIndexPlusOneAndMatchesMenuItem() {
        #expect(MenuModel.displayNumber(of: builtIn) == 1)
        #expect(MenuModel.displayNumber(of: uhd) == 2)
        #expect(MenuModel.numberedName(uhd) == "2: LG UltraFine")
    }

    @Test func disconnectedItemHasNoNumber() {
        var state = AppState(displays: [uhd])
        state.displayChoice = .display(id: 9, name: "Dell")
        let last = submenu("ディスプレイ", in: MenuModel.items(for: state)).last!
        #expect(last.title == "Dell (未接続)")
    }

    @Test func selectedDisplayIsChecked() {
        var state = AppState(displays: [builtIn, uhd])
        state.displayChoice = .display(id: 1, name: "Built-in")
        let children = submenu("ディスプレイ", in: MenuModel.items(for: state))
        #expect(children[0].isChecked == false)
        #expect(children[2].isChecked)
        #expect(children[3].isChecked == false)
    }

    @Test func disconnectedSelectionShowsCheckedDisabledItemAtEnd() {
        var state = AppState(displays: [uhd])
        state.displayChoice = .display(id: 9, name: "Dell")
        let children = submenu("ディスプレイ", in: MenuModel.items(for: state))
        let last = children.last!
        #expect(last.title == "Dell (未接続)")
        #expect(last.isChecked)
        #expect(last.isEnabled == false)
        #expect(last.action == nil)
        #expect(children.first?.isChecked == false)
    }

    @Test func connectedSelectionHasNoDisconnectedItem() {
        var state = AppState(displays: [uhd])
        state.displayChoice = .display(id: 2, name: "LG UltraFine")
        let children = submenu("ディスプレイ", in: MenuModel.items(for: state))
        #expect(children.allSatisfy { !$0.title.hasSuffix("(未接続)") })
    }

    @Test func outputMenuDisablesPresetsThatDoNotFit() {
        let children = submenu("出力サイズ", in: MenuModel.items(for: AppState(displays: [uhd])))
        #expect(
            title(children) == [
                "HD  1280x720", "FHD  1920x1080", "QHD  2560x1440", "4K  3840x2160",
                "8K  7680x4320",
            ])
        // 起動時の既定は FHD にチェックが付く。
        #expect(children.filter(\.isChecked).map(\.title) == ["FHD  1920x1080"])
        let byName = Dictionary(uniqueKeysWithValues: children.map { ($0.title, $0) })
        #expect(byName["4K  3840x2160"]?.isEnabled == true)
        #expect(byName["8K  7680x4320"]?.isEnabled == false)
        #expect(byName["HD  1280x720"]?.isEnabled == true)
    }

    @Test func outputMenuFollowsTargetDisplay() {
        // 内蔵 (3024x1964) では 4K が収まらない。
        let children = submenu("出力サイズ", in: MenuModel.items(for: AppState(displays: [builtIn])))
        let fourK = children.first { $0.title.hasPrefix("4K") }
        #expect(fourK?.isEnabled == false)
        let qhd = children.first { $0.title.hasPrefix("QHD") }
        #expect(qhd?.isEnabled == true)
    }

    @Test func selectedPresetIsChecked() {
        var state = AppState(displays: [uhd])
        let fhd = Presets.outputPresets.first { $0.name == "FHD" }!
        state.outputChoice = .preset(fhd)
        let children = submenu("出力サイズ", in: MenuModel.items(for: state))
        #expect(children.first { $0.title.hasPrefix("FHD") }?.isChecked == true)
        #expect(children[0].isChecked == false)
    }

    @Test func dimMenuChecksCurrentLevel() {
        let children = submenu("背景の暗さ", in: MenuModel.items(for: AppState(displays: [uhd])))
        #expect(title(children) == ["20%", "35%", "50%", "65%", "80%"])
        #expect(children.map(\.isChecked) == [false, false, true, false, false])
    }
}

@Suite struct MenuModelValueTests {
    private func values(_ items: [MenuItemDescriptor]) -> [(String, String, String?)] {
        items.compactMap {
            if case .value(let label, let value, let copy) = $0.kind { return (label, value, copy) }
            return nil
        }
    }

    @Test func cropValuesAreCopyableWhileHidden() {
        var state = AppState(displays: [uhd])
        state.outputChoice = .preset(Presets.outputPresets.first { $0.name == "4K" }!)
        let rows = values(MenuModel.items(for: state))
        #expect(rows.map(\.0) == ["左", "上", "右", "下", "出力サイズ"])
        #expect(rows.map(\.1) == ["0", "0", "0", "0", "3840x2160"])
        #expect(rows.map(\.2) == ["0", "0", "0", "0", "3840x2160"])
    }

    @Test func cropValuesForDefaultOutput() {
        let rows = values(MenuModel.items(for: AppState(displays: [uhd])))
        #expect(rows.map(\.1) == ["960", "540", "960", "540", "1920x1080"])
    }

    @Test func unavailableShowsDashAndNoCopy() {
        var state = AppState(displays: [builtIn])
        state.outputChoice = .preset(Presets.outputPresets.first { $0.name == "4K" }!)
        let rows = values(MenuModel.items(for: state))
        #expect(rows.count == 5)
        #expect(rows.allSatisfy { $0.1 == "—" && $0.2 == nil })
    }

    @Test func noDisplaysShowsDashAndNoCopy() {
        let rows = values(MenuModel.items(for: AppState(displays: [])))
        #expect(rows.allSatisfy { $0.1 == "—" && $0.2 == nil })
    }
}

@Suite struct MenuModelLayoutTests {
    @Test func versionIsFirstDisabledItem() {
        let first = MenuModel.items(for: AppState(displays: [uhd])).first!
        #expect(first.title == "RecFrame \(recframeVersion)")
        #expect(first.isEnabled == false)
    }

    @Test func quitIsLast() {
        let last = MenuModel.items(for: AppState(displays: [uhd])).last!
        #expect(last.title == "RecFrame を終了")
        #expect(last.action == .quit)
    }

    @Test func iconFollowsPriority() {
        var state = AppState(displays: [uhd])
        #expect(MenuModel.icon(for: state) == .hidden)
        state = state.showing()
        #expect(MenuModel.icon(for: state) == .shown)
        state.notice = Notice(kind: .noDisplays)
        #expect(MenuModel.icon(for: state) == .notice)
        state.shownDisplayID = nil
        #expect(MenuModel.icon(for: state) == .notice)
    }
}
