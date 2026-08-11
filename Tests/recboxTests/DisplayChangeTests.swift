import CoreGraphics
import Testing

@testable import recbox

/// テスト用のディスプレイを組み立てるヘルパー。
///
/// 既定値は「内蔵 Retina 相当 (scale 2.0x)」。各テストは着目する項目だけを上書きする。
private func makeDisplay(
    displayID: CGDirectDisplayID,
    index: Int = 0,
    name: String = "Built-in Retina Display",
    pointWidth: CGFloat = 1512,
    pointHeight: CGFloat = 982,
    originX: CGFloat = 0,
    originY: CGFloat = 0,
    pixelWidth: Int = 3024,
    pixelHeight: Int = 1964
) -> DisplayInfo {
    DisplayInfo(
        displayID: displayID,
        index: index,
        name: name,
        frame: CGRect(x: originX, y: originY, width: pointWidth, height: pointHeight),
        pixelWidth: pixelWidth,
        pixelHeight: pixelHeight
    )
}

@Suite("DisplayResolver.reresolve: 対象の維持 (spec §10)")
struct DisplayReresolutionRetentionTests {
    @Test("同じ displayID が残っていれば、解像度が変わっても対象を維持する")
    func retainsTargetAcrossResolutionChange() {
        let before = makeDisplay(displayID: 1)
        let after = makeDisplay(
            displayID: 1, pointWidth: 1710, pointHeight: 1112, pixelWidth: 3420,
            pixelHeight: 2224)

        let outcome = DisplayResolver.reresolve(
            from: [after], targetDisplayID: before.displayID, wasExplicitlySpecified: false)

        #expect(outcome == .resolved(after))
    }

    @Test("auto 選択でも、より大きなディスプレイを後から挿して対象を変えない (spec §10)")
    func doesNotSwitchToLargerDisplayInsertedLater() {
        let builtIn = makeDisplay(displayID: 1)
        let external = makeDisplay(
            displayID: 2, index: 1, name: "LG UltraFine", pointWidth: 1920, pointHeight: 1080,
            pixelWidth: 3840, pixelHeight: 2160)

        let outcome = DisplayResolver.reresolve(
            from: [builtIn, external], targetDisplayID: builtIn.displayID,
            wasExplicitlySpecified: false)

        #expect(outcome == .resolved(builtIn))
    }

    @Test("--display 明示でも、対象が残っていれば維持する")
    func retainsExplicitTargetWhenStillConnected() {
        let builtIn = makeDisplay(displayID: 1)
        let external = makeDisplay(
            displayID: 2, index: 1, name: "LG UltraFine", pointWidth: 1920, pointHeight: 1080,
            pixelWidth: 3840, pixelHeight: 2160)

        let outcome = DisplayResolver.reresolve(
            from: [builtIn, external], targetDisplayID: builtIn.displayID,
            wasExplicitlySpecified: true)

        #expect(outcome == .resolved(builtIn))
    }

    @Test("番号が繰り上がっても displayID で同定するため、別のディスプレイに乗り換えない")
    func identifiesByDisplayIDNotIndex() {
        // 起動時は index 1 (--list の 2 番) だった対象が、前のディスプレイが外れて
        // index 0 に繰り上がったケース。番号で再解決すると別のディスプレイを指してしまう。
        let target = makeDisplay(
            displayID: 2, index: 0, name: "LG UltraFine", pointWidth: 1920, pointHeight: 1080,
            pixelWidth: 3840, pixelHeight: 2160)
        let other = makeDisplay(displayID: 3, index: 1, name: "Sony TV")

        let outcome = DisplayResolver.reresolve(
            from: [target, other], targetDisplayID: 2, wasExplicitlySpecified: true)

        #expect(outcome == .resolved(target))
    }
}

@Suite("DisplayResolver.reresolve: 対象が外れたとき (spec §10)")
struct DisplayReresolutionFallbackTests {
    @Test("auto 選択だった場合は §6.1 の規則で最大のディスプレイへフォールバックする")
    func fallsBackToLargestRemainingDisplay() {
        let builtIn = makeDisplay(displayID: 1)
        let large = makeDisplay(
            displayID: 3, index: 1, name: "LG UltraFine", pointWidth: 1920, pointHeight: 1080,
            pixelWidth: 3840, pixelHeight: 2160)

        // 対象だった displayID 2 が外れた構成。
        let outcome = DisplayResolver.reresolve(
            from: [builtIn, large], targetDisplayID: 2, wasExplicitlySpecified: false)

        #expect(outcome == .resolved(large))
    }

    @Test("フォールバック先が同点なら index が小さい方を選ぶ (§6.1 tie-break)")
    func fallbackTieBreaksByIndex() {
        let first = makeDisplay(
            displayID: 3, index: 0, name: "LG UltraFine (left)", pointWidth: 1920,
            pointHeight: 1080, pixelWidth: 3840, pixelHeight: 2160)
        let second = makeDisplay(
            displayID: 4, index: 1, name: "LG UltraFine (right)", pointWidth: 1920,
            pointHeight: 1080, originX: 1920, pixelWidth: 3840, pixelHeight: 2160)

        let outcome = DisplayResolver.reresolve(
            from: [second, first], targetDisplayID: 2, wasExplicitlySpecified: false)

        #expect(outcome == .resolved(first))
    }

    @Test("--display 明示だった場合はフォールバックせず targetLost を返す (spec §10)")
    func explicitTargetIsNotReplaced() {
        let remaining = makeDisplay(
            displayID: 3, name: "LG UltraFine", pointWidth: 1920, pointHeight: 1080,
            pixelWidth: 3840, pixelHeight: 2160)

        let outcome = DisplayResolver.reresolve(
            from: [remaining], targetDisplayID: 2, wasExplicitlySpecified: true)

        #expect(outcome == .targetLost)
    }

    @Test("ディスプレイが 1 枚も残らない場合は auto 選択でも noDisplays を返す")
    func noDisplaysForAutoSelection() {
        let outcome = DisplayResolver.reresolve(
            from: [], targetDisplayID: 1, wasExplicitlySpecified: false)

        #expect(outcome == .noDisplays)
    }

    @Test("ディスプレイが 1 枚も残らない場合は明示指定でも noDisplays を返す")
    func noDisplaysForExplicitSelection() {
        // 0 枚の判定は targetLost より優先する。どちらも exit 1 だが、メッセージは
        // 「1 枚も繋がっていない」の方が実態に即しているため。
        let outcome = DisplayResolver.reresolve(
            from: [], targetDisplayID: 1, wasExplicitlySpecified: true)

        #expect(outcome == .noDisplays)
    }
}

@Suite("GuideSnapshot: 再表示要否の判定 (spec §10)")
struct GuideSnapshotTests {
    /// 3024x1964 (scale 2.0x) 上に 1920x1080 を置いたときの基準スナップショット。
    private func baseline(
        display: DisplayInfo = makeDisplay(displayID: 1)
    ) -> GuideSnapshot {
        let size = GuideGeometry.Size(
            pixelWidth: 1920, pixelHeight: 1080, pointWidth: 960, pointHeight: 540)
        let crop = GuideGeometry.CropInsets(left: 552, right: 552, top: 442, bottom: 442)
        return GuideSnapshot(display: display, size: size, crop: crop)
    }

    @Test("全項目が同じなら等しい (出力を省略する)")
    func equalWhenNothingChanged() {
        #expect(baseline() == baseline())
    }

    @Test("crop 値と output サイズが同じでも、対象 displayID が変われば異なる (spec §10)")
    func differsWhenDisplayIDChanged() {
        // 同解像度の別ディスプレイへ auto フォールバックしたケース。crop 値だけで
        // 判定すると再表示されず、OBS のキャプチャ対象を変え損ねる。
        let other = makeDisplay(displayID: 2)

        #expect(baseline() != baseline(display: other))
    }

    @Test("crop 値と output サイズが同じでも、表示名が変われば異なる")
    func differsWhenDisplayNameChanged() {
        let renamed = makeDisplay(displayID: 1, name: "Sidecar Display")

        #expect(baseline() != baseline(display: renamed))
    }

    @Test("物理解像度が変われば異なる")
    func differsWhenPixelSizeChanged() {
        let changed = makeDisplay(displayID: 1, pixelWidth: 3456, pixelHeight: 2234)

        #expect(baseline() != baseline(display: changed))
    }

    @Test("物理解像度が同じでも、スケールが変われば異なる")
    func differsWhenScaleChanged() {
        // 「拡大表示」設定の変更で、物理ピクセル数は据え置きのままポイント数だけが
        // 変わるケース。ポイント ↔ 物理ピクセルの対応が変わるため再表示する。
        let scaled = makeDisplay(displayID: 1, pointWidth: 1728, pointHeight: 1122)

        #expect(baseline() != baseline(display: scaled))
    }

    @Test("crop 値が変われば異なる")
    func differsWhenCropChanged() {
        let display = makeDisplay(displayID: 1)
        let size = GuideGeometry.Size(
            pixelWidth: 1920, pixelHeight: 1080, pointWidth: 960, pointHeight: 540)
        let moved = GuideSnapshot(
            display: display,
            size: size,
            crop: GuideGeometry.CropInsets(left: 553, right: 551, top: 442, bottom: 442)
        )

        #expect(baseline() != moved)
    }

    @Test("output サイズが変われば異なる")
    func differsWhenOutputSizeChanged() {
        let display = makeDisplay(displayID: 1)
        let resized = GuideSnapshot(
            display: display,
            size: GuideGeometry.Size(
                pixelWidth: 1280, pixelHeight: 720, pointWidth: 640, pointHeight: 360),
            crop: GuideGeometry.CropInsets(left: 552, right: 552, top: 442, bottom: 442)
        )

        #expect(baseline() != resized)
    }
}
