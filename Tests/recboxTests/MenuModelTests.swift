import CoreGraphics
import Testing

@testable import recbox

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
        let show = item("暗幕を表示", in: items)
        #expect(show?.isEnabled == true)
        #expect(show?.action == .showGuide)
        #expect(item("暗幕を隠す", in: items) == nil)
    }

    @Test func shownOffersHideInstead() {
        let state = AppState(displays: [uhd]).showing()
        let items = MenuModel.items(for: state)
        #expect(item("暗幕を隠す", in: items)?.action == .hideGuide)
        #expect(item("暗幕を表示", in: items) == nil)
    }

    @Test func unavailableDisablesShowAndAddsReasonRightBelow() {
        var state = AppState(displays: [builtIn])
        state.outputChoice = .preset(Presets.outputPresets.first { $0.name == "4K" }!)
        let items = MenuModel.items(for: state)
        let index = items.firstIndex { $0.title == "暗幕を表示" }!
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
        #expect(item("暗幕を表示", in: items)?.isEnabled == false)
    }
}

@Suite struct MenuModelNoticeTests {
    @Test func noticeRowAppearsOnlyWithNotice() {
        var state = AppState(displays: [uhd])
        #expect(MenuModel.items(for: state).allSatisfy { $0.kind != .notice })

        state.notice = Notice(kind: .noDisplays)
        let notices = MenuModel.items(for: state).filter { $0.kind == .notice }
        #expect(title(notices) == ["⚠ ディスプレイが見つからないため暗幕を隠しました"])
        #expect(notices.first?.isEnabled == false)
    }

    @Test func noticeRowComesBeforeToggle() {
        var state = AppState(displays: [uhd])
        state.notice = Notice(kind: .noDisplays)
        let items = MenuModel.items(for: state)
        let noticeIndex = items.firstIndex { $0.kind == .notice }!
        let toggleIndex = items.firstIndex { $0.title == "暗幕を表示" }!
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
