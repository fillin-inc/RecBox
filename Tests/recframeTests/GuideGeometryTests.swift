import CoreGraphics
import Testing

@testable import recframe

@Suite("GuideGeometry.explicitSize")
struct GuideGeometryExplicitSizeTests {
    @Test("収まるサイズはそのまま出力サイズとして返る")
    func fits() throws {
        let display = DisplayInfo(
            displayID: 1,
            index: 0,
            name: "Display",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            pixelWidth: 3024,
            pixelHeight: 1964
        )

        let size = try GuideGeometry.explicitSize(
            outputWidth: 1920, outputHeight: 1080, for: display)

        #expect(size.pixelWidth == 1920)
        #expect(size.pixelHeight == 1080)
        #expect(size.pointWidth == 960)
        #expect(size.pointHeight == 540)
    }

    @Test("画面を超えるとエラーになり、最大サイズを含む (spec §7.2 の例)")
    func doesNotFit() {
        let display = DisplayInfo(
            displayID: 1,
            index: 0,
            name: "Built-in Retina Display",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            pixelWidth: 3024,
            pixelHeight: 1964
        )
        let expectedError = GuideGeometry.SizeDoesNotFitError(
            displayName: "Built-in Retina Display",
            requestedWidth: 3840,
            requestedHeight: 2160,
            maxWidth: 3024,
            maxHeight: 1964
        )

        #expect(throws: expectedError) {
            try GuideGeometry.explicitSize(outputWidth: 3840, outputHeight: 2160, for: display)
        }
    }

    @Test("奇数解像度ディスプレイでは、エラーに含める最大サイズが偶数に切り捨てられる")
    func doesNotFitOddResolution() {
        let display = DisplayInfo(
            displayID: 2,
            index: 0,
            name: "Odd Resolution",
            frame: CGRect(x: 0, y: 0, width: 1921, height: 1081),
            pixelWidth: 1921,
            pixelHeight: 1081
        )
        let expectedError = GuideGeometry.SizeDoesNotFitError(
            displayName: "Odd Resolution",
            requestedWidth: 2000,
            requestedHeight: 1000,
            maxWidth: 1920,
            maxHeight: 1080
        )

        #expect(throws: expectedError) {
            try GuideGeometry.explicitSize(outputWidth: 2000, outputHeight: 1000, for: display)
        }
    }
}

@Suite("GuideGeometry.cropInsets")
struct GuideGeometryCropInsetsTests {
    @Test("中央配置され、不変条件 left+right+outW==pxW / top+bottom+outH==pxH を満たす")
    func centeredInvariant() throws {
        let display = DisplayInfo(
            displayID: 1,
            index: 0,
            name: "Display",
            frame: CGRect(x: 100, y: 200, width: 1512, height: 982),
            pixelWidth: 3024,
            pixelHeight: 1964
        )
        let size = try GuideGeometry.explicitSize(
            outputWidth: 1920, outputHeight: 1080, for: display)

        let insets = GuideGeometry.cropInsets(for: size, on: display)

        #expect(insets.left + insets.right + size.pixelWidth == display.pixelWidth)
        #expect(insets.top + insets.bottom + size.pixelHeight == display.pixelHeight)
        #expect(insets.left >= 0)
        #expect(insets.right >= 0)
        #expect(insets.top >= 0)
        #expect(insets.bottom >= 0)
    }

    @Test(
        """
        余白の物理ピクセル数が奇数のとき、bottom はガイド下端の丸め値と一致し、
        top はその残差として算出されるため bottom と 1px 食い違う
        """
    )
    func oddMarginResolvesBottomFirst() {
        // pixelWidth = 101 (奇数), pixelHeight = 151 (奇数)。
        // outW = outH = 50 とすると、左右の余白は 51 (奇数)、上下の余白は 101 (奇数) になる。
        let display = DisplayInfo(
            displayID: 2,
            index: 0,
            name: "Odd Margin",
            frame: CGRect(x: 0, y: 0, width: 101, height: 151),
            pixelWidth: 101,
            pixelHeight: 151
        )
        let size = GuideGeometry.Size(
            pixelWidth: 50, pixelHeight: 50, pointWidth: 50, pointHeight: 50)

        let insets = GuideGeometry.cropInsets(for: size, on: display)

        // guideY = (151 - 50) / 2 = 50.5 → bottomDistance = round(50.5) = 51 (先に丸める)。
        #expect(insets.bottom == 51)
        // top は残差として算出する: 151 - 51 - 50 = 50 (bottom と 1px 食い違う)。
        #expect(insets.top == 50)
        #expect(insets.top + insets.bottom + size.pixelHeight == display.pixelHeight)

        // guideX = (101 - 50) / 2 = 25.5 → leftDistance = round(25.5) = 26。
        #expect(insets.left == 26)
        #expect(insets.right == 25)
        #expect(insets.left + insets.right + size.pixelWidth == display.pixelWidth)
    }

    @Test(
        "奇数物理ピクセル + 非等方スケールの組み合わせでも不変条件が崩れない",
        arguments: [
            (pixelWidth: 2001, pixelHeight: 1001, frameWidth: 1000.5, frameHeight: 1001.0),
            (pixelWidth: 3841, pixelHeight: 2161, frameWidth: 1920.5, frameHeight: 2161.0),
            (pixelWidth: 1081, pixelHeight: 1921, frameWidth: 1081.0, frameHeight: 960.5),
        ] as [(pixelWidth: Int, pixelHeight: Int, frameWidth: CGFloat, frameHeight: CGFloat)]
    )
    func invariantHoldsAcrossVariousSizes(
        _ c: (pixelWidth: Int, pixelHeight: Int, frameWidth: CGFloat, frameHeight: CGFloat)
    ) throws {
        let display = DisplayInfo(
            displayID: 3,
            index: 0,
            name: "Case",
            frame: CGRect(x: 0, y: 0, width: c.frameWidth, height: c.frameHeight),
            pixelWidth: c.pixelWidth,
            pixelHeight: c.pixelHeight
        )
        let size = try GuideGeometry.explicitSize(
            outputWidth: 1000, outputHeight: 560, for: display)

        let insets = GuideGeometry.cropInsets(for: size, on: display)

        #expect(insets.left + insets.right + size.pixelWidth == display.pixelWidth)
        #expect(insets.top + insets.bottom + size.pixelHeight == display.pixelHeight)
    }
}
