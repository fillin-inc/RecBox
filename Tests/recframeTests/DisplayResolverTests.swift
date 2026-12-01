import CoreGraphics
import Testing

@testable import recframe

@Suite("DisplayResolver.autoSelect")
struct DisplayResolverAutoSelectionTests {
    @Test("物理ピクセル数が最大のディスプレイを選ぶ")
    func picksLargestPixelCount() {
        let small = DisplayInfo(
            displayID: 1, index: 0, name: "Built-in Retina Display",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            pixelWidth: 3024, pixelHeight: 1964)
        let large = DisplayInfo(
            displayID: 2, index: 1, name: "LG UltraFine",
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            pixelWidth: 3840, pixelHeight: 2160)

        let result = DisplayResolver.autoSelect(from: [small, large])

        #expect(result == large)
    }

    @Test("同解像度のディスプレイが複数あるとき、index が小さい方を選ぶ (spec §6.1 tie-break)")
    func tieBreaksByIndex() {
        let first = DisplayInfo(
            displayID: 1, index: 0, name: "LG UltraFine (left)",
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            pixelWidth: 3840, pixelHeight: 2160)
        let second = DisplayInfo(
            displayID: 2, index: 1, name: "LG UltraFine (right)",
            frame: CGRect(x: 1920, y: 0, width: 1920, height: 1080),
            pixelWidth: 3840, pixelHeight: 2160)

        // 入力の並び順が index の昇順と逆でも、index の小さい方が選ばれることを確認する。
        let result = DisplayResolver.autoSelect(from: [second, first])

        #expect(result == first)
    }

    @Test("接続中のディスプレイが 1 枚もないとき nil を返す")
    func noDisplaysConnected() {
        let result = DisplayResolver.autoSelect(from: [])

        #expect(result == nil)
    }
}
