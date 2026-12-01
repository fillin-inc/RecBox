import Testing

@testable import recframe

@Suite("Presets: 出力プリセット表")
struct OutputPresetsTests {
    @Test("全プリセットの幅と高さが 2 以上の偶数 (spec §5.4)")
    func allValuesAreEvenAndAtLeastTwo() {
        for preset in Presets.outputPresets {
            #expect(preset.width >= 2 && preset.width % 2 == 0, "\(preset.name) の幅")
            #expect(preset.height >= 2 && preset.height % 2 == 0, "\(preset.name) の高さ")
        }
    }

    @Test("名前が一意")
    func namesAreUnique() {
        let names = Presets.outputPresets.map(\.name)
        #expect(Set(names).count == names.count)
    }

    @Test("仕様の表どおり HD / FHD / QHD / 4K / 8K を持ち、4K は UHD、2K は持たない")
    func matchesSpecTable() {
        let table = Presets.outputPresets.map { "\($0.name) \($0.width)x\($0.height)" }
        #expect(
            table == [
                "HD 1280x720", "FHD 1920x1080", "QHD 2560x1440", "4K 3840x2160", "8K 7680x4320",
            ])
    }

    @Test("既定は FHD で、プリセット表に含まれる (spec §5.4)")
    func defaultIsFHD() {
        #expect(Presets.defaultOutputPreset.name == "FHD")
        #expect(Presets.outputPresets.contains(Presets.defaultOutputPreset))
    }
}

@Suite("Presets: 背景の暗さの段階表")
struct DimLevelsTests {
    @Test("0.0〜1.0 の範囲で昇順")
    func isAscendingWithinUnitRange() {
        let values = Presets.dimLevels.map(\.opacity)
        #expect(values.allSatisfy { $0 >= 0.0 && $0 <= 1.0 })
        #expect(values == values.sorted())
        #expect(Set(values).count == values.count)
    }

    @Test("仕様どおり 5 段階で、既定値 0.5 を含む")
    func containsDefault() {
        #expect(Presets.dimLevels.map(\.opacity) == [0.2, 0.35, 0.5, 0.65, 0.8])
        #expect(Presets.defaultDimLevel.opacity == 0.5)
        #expect(Presets.dimLevels.contains(Presets.defaultDimLevel))
    }

    @Test("百分率の表記")
    func percentText() {
        #expect(Presets.dimLevels.map(\.percentText) == ["20%", "35%", "50%", "65%", "80%"])
    }
}
