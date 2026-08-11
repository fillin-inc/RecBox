import CoreGraphics
import Testing

@testable import recbox

@Suite("DisplayResolver.select: auto 選択")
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

        let result = DisplayResolver.select(from: [small, large], displayArgument: nil)

        #expect(result == .success(large))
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
        let result = DisplayResolver.select(from: [second, first], displayArgument: nil)

        #expect(result == .success(first))
    }

    @Test("接続中のディスプレイが 1 枚もないときエラーになる")
    func noDisplaysConnected() {
        let result = DisplayResolver.select(from: [], displayArgument: nil)

        #expect(result == .failure(.noDisplays))
    }
}

@Suite("DisplayResolver.select: 明示指定 (番号)")
struct DisplayResolverIndexSelectionTests {
    @Test("番号は 1 始まりで index + 1 に対応する")
    func picksByOneBasedNumber() {
        let first = DisplayInfo(
            displayID: 1, index: 0, name: "Built-in Retina Display",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            pixelWidth: 3024, pixelHeight: 1964)
        let second = DisplayInfo(
            displayID: 2, index: 1, name: "LG UltraFine",
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            pixelWidth: 3840, pixelHeight: 2160)

        let result = DisplayResolver.select(from: [first, second], displayArgument: "2")

        #expect(result == .success(second))
    }

    @Test("番号が範囲外だとエラーになり、接続数を含む (spec §6.2)")
    func indexOutOfRange() {
        let first = DisplayInfo(
            displayID: 1, index: 0, name: "Built-in Retina Display",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            pixelWidth: 3024, pixelHeight: 1964)

        let result = DisplayResolver.select(from: [first], displayArgument: "2")

        #expect(result == .failure(.indexOutOfRange("2", count: 1)))
    }

    @Test("0 は 1 始まりの範囲外としてエラーになる")
    func indexZeroIsOutOfRange() {
        let first = DisplayInfo(
            displayID: 1, index: 0, name: "Built-in Retina Display",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            pixelWidth: 3024, pixelHeight: 1964)

        let result = DisplayResolver.select(from: [first], displayArgument: "0")

        #expect(result == .failure(.indexOutOfRange("0", count: 1)))
    }
}

@Suite("DisplayResolver.select: 明示指定 (名前)")
struct DisplayResolverNameSelectionTests {
    @Test("名前は大文字小文字を無視した部分一致で解決する")
    func picksByCaseInsensitivePartialMatch() {
        let first = DisplayInfo(
            displayID: 1, index: 0, name: "Built-in Retina Display",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            pixelWidth: 3024, pixelHeight: 1964)
        let second = DisplayInfo(
            displayID: 2, index: 1, name: "LG UltraFine",
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            pixelWidth: 3840, pixelHeight: 2160)

        let result = DisplayResolver.select(from: [first, second], displayArgument: "ultrafine")

        #expect(result == .success(second))
    }

    @Test("名前がどのディスプレイにも一致しないとエラーになる")
    func nameNotFound() {
        let first = DisplayInfo(
            displayID: 1, index: 0, name: "Built-in Retina Display",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            pixelWidth: 3024, pixelHeight: 1964)

        let result = DisplayResolver.select(from: [first], displayArgument: "Sony")

        #expect(result == .failure(.nameNotFound("Sony")))
    }

    @Test("名前が複数のディスプレイに一致するとエラーになり、候補を含む (spec §6.2)")
    func nameAmbiguous() {
        let first = DisplayInfo(
            displayID: 1, index: 0, name: "LG UltraFine (left)",
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            pixelWidth: 3840, pixelHeight: 2160)
        let second = DisplayInfo(
            displayID: 2, index: 1, name: "LG UltraFine (right)",
            frame: CGRect(x: 1920, y: 0, width: 1920, height: 1080),
            pixelWidth: 3840, pixelHeight: 2160)

        let result = DisplayResolver.select(from: [first, second], displayArgument: "LG")

        #expect(
            result
                == .failure(
                    .nameAmbiguous(
                        "LG", matches: ["LG UltraFine (left)", "LG UltraFine (right)"])))
    }
}
