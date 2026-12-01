import CoreGraphics
import Testing

@testable import recframe

// 内蔵 (3024x1964, 1512x982pt) / 外部 4K (3840x2160, 1920x1080pt) / 外部 FHD (1920x1080) の定義。
private func builtIn(id: CGDirectDisplayID = 1, index: Int = 0) -> DisplayInfo {
    DisplayInfo(
        displayID: id, index: index, name: "Built-in",
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        pixelWidth: 3024, pixelHeight: 1964)
}

private func uhd(id: CGDirectDisplayID = 2, index: Int = 1, name: String = "LG UltraFine")
    -> DisplayInfo
{
    DisplayInfo(
        displayID: id, index: index, name: name,
        frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080),
        pixelWidth: 3840, pixelHeight: 2160)
}

private func fhd(id: CGDirectDisplayID = 3, index: Int = 2) -> DisplayInfo {
    DisplayInfo(
        displayID: id, index: index, name: "Dell FHD",
        frame: CGRect(x: 3432, y: 0, width: 1920, height: 1080),
        pixelWidth: 1920, pixelHeight: 1080)
}

private let preset4K = Presets.outputPresets.first { $0.name == "4K" }!
private let presetFHD = Presets.outputPresets.first { $0.name == "FHD" }!

@Suite("AppState: ガイドの解決 (spec §5.8 / §11)")
struct AppStateGuideResolutionTests {
    @Test("既定 (ディスプレイ自動 / FHD) は最大のディスプレイの FHD サイズと crop 値を返す")
    func defaultResolvesFHDOnLargest() {
        let state = AppState(displays: [builtIn(), uhd()])
        guard case .guide(let guide) = state.resolveGuide() else {
            Issue.record("guide を解決できるはず")
            return
        }
        #expect(guide.display.displayID == 2)
        #expect(guide.size.pixelWidth == 1920 && guide.size.pixelHeight == 1080)
        #expect(guide.crop == GuideGeometry.cropInsets(for: guide.size, on: guide.display))
    }

    @Test("プリセットを選ぶとそのサイズで解決する")
    func presetResolves() {
        var state = AppState(displays: [uhd()])
        state.outputChoice = .preset(presetFHD)
        let guide = state.resolveGuide().guide
        #expect(guide?.size.pixelWidth == 1920 && guide?.size.pixelHeight == 1080)
    }

    @Test("§5.8: 選んだディスプレイが接続されていない")
    func displayDisconnected() {
        var state = AppState(displays: [builtIn()])
        state.displayChoice = .display(id: 2, name: "LG UltraFine")
        #expect(state.resolveGuide() == .unavailable(.displayDisconnected(name: "LG UltraFine")))
        #expect(
            GuideUnavailableReason.displayDisconnected(name: "LG UltraFine").message
                == "LG UltraFine が接続されていません")
    }

    @Test("§5.8: 選んだプリセットが対象ディスプレイに収まらない (最大は偶数に切り捨て)")
    func presetDoesNotFit() {
        var state = AppState(displays: [builtIn()])
        state.outputChoice = .preset(preset4K)
        let expected = GuideUnavailableReason.presetDoesNotFit(
            presetName: "4K", displayName: "Built-in", maxWidth: 3024, maxHeight: 1964)
        #expect(state.resolveGuide() == .unavailable(expected))
        #expect(expected.message == "4K は Built-in に収まりません (最大 3024x1964)")
    }

    @Test("§5.8: 奇数の解像度は偶数に切り捨てた最大サイズを示す")
    func maxSizeIsFlooredToEven() {
        let odd = DisplayInfo(
            displayID: 9, index: 0, name: "Odd",
            frame: CGRect(x: 0, y: 0, width: 1000, height: 600),
            pixelWidth: 1001, pixelHeight: 601)
        var state = AppState(displays: [odd])
        state.outputChoice = .preset(presetFHD)
        #expect(
            state.resolveGuide()
                == .unavailable(
                    .presetDoesNotFit(
                        presetName: "FHD", displayName: "Odd", maxWidth: 1000, maxHeight: 600)))
    }

    @Test("§5.8: ディスプレイが 1 枚もない (個別選択でも優先する)")
    func noDisplays() {
        var state = AppState(displays: [])
        #expect(state.resolveGuide() == .unavailable(.noDisplays))
        state.displayChoice = .display(id: 2, name: "LG UltraFine")
        #expect(state.resolveGuide() == .unavailable(.noDisplays))
        #expect(GuideUnavailableReason.noDisplays.message == "ディスプレイが見つかりません")
    }
}

@Suite("AppState: 利用者の操作")
struct AppStateUserActionTests {
    @Test("既定値は ディスプレイ自動 / FHD / 50% / 非表示 / 通知なし")
    func defaults() {
        let state = AppState(displays: [uhd()])
        #expect(state.displayChoice == .auto)
        #expect(state.outputChoice == .preset(Presets.defaultOutputPreset))
        #expect(Presets.defaultOutputPreset.name == "FHD")
        #expect(state.dim == Presets.defaultDimLevel)
        #expect(state.shownDisplayID == nil)
        #expect(state.notice == nil)
    }

    @Test("表示すると対象が固定され、隠すと nil に戻る")
    func showAndHide() {
        let shown = AppState(displays: [builtIn(), uhd()]).showing()
        #expect(shown.shownDisplayID == 2)
        #expect(shown.hiding().shownDisplayID == nil)
    }

    @Test("表示できない状態では表示しても何も起きない")
    func showWhenUnavailableDoesNothing() {
        var state = AppState(displays: [builtIn()])
        state.outputChoice = .preset(preset4K)
        #expect(state.showing() == state)
    }

    @Test("§6.2: 表示中により大きいディスプレイが増えても対象は変わらない")
    func autoTargetIsFixedWhileShown() {
        let shown = AppState(displays: [builtIn()]).showing()
        #expect(shown.shownDisplayID == 1)

        let changed = shown.applyingDisplayChange([builtIn(), uhd()])
        #expect(changed.shownDisplayID == 1)
        #expect(changed.resolveGuide().guide?.display.displayID == 1)
        #expect(changed.notice == nil)
    }

    @Test("§6.2: 隠している間は都度選び直し、表示中に自動を選び直すと固定し直す")
    func reselectingAutoRepicks() {
        var hidden = AppState(displays: [builtIn()])
        hidden = hidden.applyingDisplayChange([builtIn(), uhd()])
        #expect(hidden.resolveGuide().guide?.display.displayID == 2)

        let shown = AppState(displays: [builtIn()]).showing()
        var withLarger = shown
        withLarger.displays = [builtIn(), uhd()]
        #expect(withLarger.shownDisplayID == 1)
        let reselected = withLarger.selectingDisplay(.auto)
        #expect(reselected.shownDisplayID == 2)
    }

    @Test("個別のディスプレイを選ぶと、表示中は対象がそのディスプレイに移る")
    func selectingDisplayMovesShown() {
        let shown = AppState(displays: [builtIn(), uhd()]).showing()
        #expect(shown.shownDisplayID == 2)
        let moved = shown.selectingDisplay(.display(id: 1, name: "Built-in"))
        #expect(moved.displayChoice == .display(id: 1, name: "Built-in"))
        #expect(moved.shownDisplayID == 1)
        #expect(moved.notice == nil)
    }

    @Test("§5.9: 表示中に表示できない設定へ変えると隠れ、通知は出ない (ディスプレイ)")
    func switchingToUnfittingDisplayHides() {
        var state = AppState(displays: [builtIn(), uhd()])
        state.outputChoice = .preset(preset4K)
        let shown = state.showing()
        #expect(shown.shownDisplayID == 2)

        let next = shown.selectingDisplay(.display(id: 1, name: "Built-in"))
        #expect(next.shownDisplayID == nil)
        #expect(next.notice == nil)
        // 設定は勝手に変えない。
        #expect(next.outputChoice == .preset(preset4K))
        #expect(
            next.resolveGuide()
                == .unavailable(
                    .presetDoesNotFit(
                        presetName: "4K", displayName: "Built-in", maxWidth: 3024,
                        maxHeight: 1964)))
    }

    @Test("§5.9: 表示中に収まらないプリセットを選ぶと隠れ、通知は出ない")
    func selectingUnfittingPresetHides() {
        let shown = AppState(displays: [builtIn()]).showing()
        let next = shown.selectingOutput(.preset(preset4K))
        #expect(next.shownDisplayID == nil)
        #expect(next.notice == nil)
        #expect(next.outputChoice == .preset(preset4K))
    }

    @Test("§5.9: 表示中に収まるプリセットを選ぶと表示を続ける")
    func selectingFittingPresetKeepsShowing() {
        let shown = AppState(displays: [uhd()]).showing()
        let next = shown.selectingOutput(.preset(presetFHD))
        #expect(next.shownDisplayID == 2)
        #expect(next.resolveGuide().guide?.size.pixelWidth == 1920)
    }

    @Test("背景の暗さを選ぶと表示状態を保ったまま値だけ変わる")
    func selectingDim() {
        let shown = AppState(displays: [uhd()]).showing()
        let level = Presets.dimLevels[0]
        let next = shown.selectingDim(level)
        #expect(next.dim == level)
        #expect(next.shownDisplayID == 2)
    }

    @Test("displays に無い ID を選ぶ操作は状態を変えない")
    func unknownDisplayIDIsIgnored() {
        let hidden = AppState(displays: [builtIn()])
        #expect(hidden.selectingDisplay(.display(id: 99, name: "Ghost")) == hidden)
        let shown = hidden.showing()
        #expect(shown.selectingDisplay(.display(id: 99, name: "Ghost")) == shown)
    }

    @Test("§5.3: 外れている間は個別選択を保持し、接続し直すとそのまま表示できる")
    func choiceSurvivesDisconnect() {
        var state = AppState(displays: [builtIn(), uhd()])
        state = state.selectingDisplay(.display(id: 2, name: "LG UltraFine"))
        state = state.applyingDisplayChange([builtIn()])
        #expect(state.displayChoice == .display(id: 2, name: "LG UltraFine"))
        #expect(state.showing().shownDisplayID == nil)

        state = state.applyingDisplayChange([builtIn(), uhd()])
        #expect(state.showing().shownDisplayID == 2)
    }
}

@Suite("AppState: 構成変更 (spec §10)")
struct AppStateDisplayChangeTests {
    @Test("対象が外れた: 録画範囲を隠し、別のディスプレイへ移らず、通知する (自動選択でも)")
    func targetDisconnected() {
        let shown = AppState(displays: [builtIn(), uhd()]).showing()
        let next = shown.applyingDisplayChange([builtIn()])
        #expect(next.shownDisplayID == nil)
        #expect(next.notice?.kind == .displayDisconnected(name: "LG UltraFine"))
        #expect(next.notice?.message == "LG UltraFine が外れたため録画範囲を隠しました")
    }

    @Test("対象が外れた: 個別選択でも同じ")
    func explicitTargetDisconnected() {
        var state = AppState(displays: [builtIn(), uhd()])
        state = state.selectingDisplay(.display(id: 2, name: "LG UltraFine")).showing()
        let next = state.applyingDisplayChange([builtIn()])
        #expect(next.shownDisplayID == nil)
        #expect(next.notice?.kind == .displayDisconnected(name: "LG UltraFine"))
    }

    @Test("0 枚になった: 録画範囲を隠し、通知する")
    func allDisplaysGone() {
        let shown = AppState(displays: [uhd()]).showing()
        let next = shown.applyingDisplayChange([])
        #expect(next.shownDisplayID == nil)
        #expect(next.notice?.kind == .noDisplays)
        #expect(next.notice?.message == "ディスプレイが見つからないため録画範囲を隠しました")
    }

    @Test("収まらなくなった: 録画範囲を隠し、通知する")
    func presetNoLongerFits() {
        var state = AppState(displays: [uhd()])
        state.outputChoice = .preset(preset4K)
        let shown = state.showing()
        #expect(shown.shownDisplayID == 2)

        // 同じ ID のまま解像度が下がる。
        let next = shown.applyingDisplayChange(
            [uhd(), fhd()].filter { $0.displayID == 3 }.map {
                DisplayInfo(
                    displayID: 2, index: 1, name: "LG UltraFine", frame: $0.frame,
                    pixelWidth: $0.pixelWidth, pixelHeight: $0.pixelHeight)
            })
        #expect(next.shownDisplayID == nil)
        #expect(
            next.notice?.kind
                == .presetNoLongerFits(displayName: "LG UltraFine", presetName: "4K"))
        #expect(
            next.notice?.message
                == "LG UltraFine の解像度が変わり、4K が収まらなくなったため録画範囲を隠しました")
    }

    @Test("表示を続けられる: crop 値か出力サイズが変われば通知し、表示は続ける")
    func resolutionChangedKeepsShowing() {
        let shown = AppState(displays: [uhd()]).showing()
        let lowered = DisplayInfo(
            displayID: 2, index: 0, name: "LG UltraFine",
            frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080),
            pixelWidth: 2560, pixelHeight: 1440)
        let next = shown.applyingDisplayChange([lowered])
        #expect(next.shownDisplayID == 2)
        #expect(next.notice?.kind == .resolutionChanged(displayName: "LG UltraFine"))
        #expect(
            next.notice?.message
                == "LG UltraFine の解像度が変わりました。OBS のクロップ値を確認してください")
    }

    @Test("表示を続けられる: crop 値も出力サイズも同じなら通知しない")
    func sameGuideDoesNotNotify() {
        let shown = AppState(displays: [uhd()]).showing()
        // 位置だけが動く (frame の origin)。crop と出力サイズは変わらない。
        let moved = DisplayInfo(
            displayID: 2, index: 1, name: "LG UltraFine",
            frame: CGRect(x: 0, y: 500, width: 1920, height: 1080),
            pixelWidth: 3840, pixelHeight: 2160)
        let next = shown.applyingDisplayChange([moved])
        #expect(next.shownDisplayID == 2)
        #expect(next.notice == nil)
    }

    @Test("物理解像度と crop 値が同じで、ポイント寸法 (スケール) だけが変わっても通知しない")
    func scaleOnlyChangeDoesNotNotify() {
        // 3840x2160 を 1920x1080pt (scale 2) から 3840x2160pt (scale 1) に切り替える。
        // 出力サイズ (物理ピクセル) と crop 値 (全 0) は変わらず、ポイント寸法だけが変わる。
        let shown = AppState(displays: [uhd()]).showing()
        let scaled = DisplayInfo(
            displayID: 2, index: 1, name: "LG UltraFine",
            frame: CGRect(x: 1512, y: 0, width: 3840, height: 2160),
            pixelWidth: 3840, pixelHeight: 2160)
        let before = shown.resolveGuide().guide
        let next = shown.applyingDisplayChange([scaled])
        let after = next.resolveGuide().guide
        #expect(before?.size != after?.size)
        #expect(before?.crop == after?.crop)
        #expect(next.shownDisplayID == 2)
        #expect(next.notice == nil)
    }

    @Test("無関係なディスプレイの抜き差し・並べ替えでは通知せず表示を続ける")
    func unrelatedChangeDoesNothing() {
        let shown = AppState(displays: [uhd()]).showing()
        let next = shown.applyingDisplayChange([fhd(), uhd(index: 0)])
        #expect(next.shownDisplayID == 2)
        #expect(next.notice == nil)
        #expect(next.displays.count == 2)
    }

    @Test("隠している間の構成変更は一覧を更新するだけで通知しない")
    func hiddenChangeDoesNotNotify() {
        let hidden = AppState(displays: [uhd()])
        let next = hidden.applyingDisplayChange([])
        #expect(next.displays.isEmpty)
        #expect(next.notice == nil)
        #expect(next.shownDisplayID == nil)
    }

    @Test("通知が出ている間に別の通知が発生したら、新しいもので置き換える")
    func newNoticeReplacesOld() {
        var state = AppState(displays: [builtIn(), uhd()]).showing()
        state = state.applyingDisplayChange([builtIn()])
        #expect(state.notice?.kind == .displayDisconnected(name: "LG UltraFine"))

        state = state.applyingDisplayChange([builtIn(), uhd()]).showing()
        state = state.applyingDisplayChange([])
        #expect(state.notice?.kind == .noDisplays)
    }
}

@Suite("AppState: 通知の消去 (spec §5.7)")
struct AppStateNoticeTests {
    private func stateWithNotice() -> AppState {
        AppState(displays: [builtIn(), uhd()]).showing().applyingDisplayChange([builtIn()])
    }

    @Test("表示済みの通知は、メニューを閉じると消える")
    func shownNoticeClearsOnClose() {
        let state = stateWithNotice()
        #expect(state.notice != nil)
        let closed = state.menuOpened().menuClosed()
        #expect(closed.notice == nil)
    }

    @Test("未表示の通知は、メニューを閉じても消えない")
    func unshownNoticeSurvivesClose() {
        let state = stateWithNotice()
        // メニューを開かずに (または開いている最中に発生して) 閉じられた。
        #expect(state.menuClosed().notice == state.notice)
    }

    @Test("メニューを開いている最中に発生した通知は、その回の close では消えず、次の回で消える")
    func noticeArisingWhileOpenSurvivesThatClose() {
        var state = AppState(displays: [builtIn(), uhd()]).showing()
        state = state.menuOpened()
        state = state.applyingDisplayChange([builtIn()])
        state = state.menuClosed()
        #expect(state.notice != nil)

        state = state.menuOpened().menuClosed()
        #expect(state.notice == nil)
    }

    @Test("表示済みの通知が新しい通知に置き換わったら、新しい通知は未表示から始まる")
    func replacedNoticeStartsUnshown() {
        var state = stateWithNotice().menuOpened()
        state = state.applyingDisplayChange([builtIn(), uhd()]).showing()
        state = state.applyingDisplayChange([])
        #expect(state.notice?.wasShown == false)
        #expect(state.menuClosed().notice != nil)
    }

    @Test("通知が無いときのメニュー操作は状態を変えない")
    func noNoticeNoChange() {
        let state = AppState(displays: [uhd()])
        #expect(state.menuOpened() == state)
        #expect(state.menuClosed() == state)
    }
}
