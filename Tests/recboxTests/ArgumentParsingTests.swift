import Testing

@testable import recbox

@Suite("ArgumentParser.parse: 正常系")
struct ArgumentParserSuccessTests {
    @Test("引数なしはすべて既定値で成功する")
    func noArguments() {
        let result = ArgumentParser.parse([])
        #expect(result == .success(ArgumentParser.Options()))
    }

    @Test("--display はスペース区切りの値をそのまま受理する")
    func displayOption() {
        let result = ArgumentParser.parse(["--display", "LG UltraFine"])
        var expected = ArgumentParser.Options()
        expected.display = "LG UltraFine"
        #expect(result == .success(expected))
    }

    @Test("--output は WxH (小文字 x) を受理する")
    func outputOption() {
        let result = ArgumentParser.parse(["--output", "1920x1080"])
        var expected = ArgumentParser.Options()
        expected.outputSize = ArgumentParser.OutputSize(width: 1920, height: 1080)
        #expect(result == .success(expected))
    }

    @Test("--dim 0 は境界値として通る")
    func dimLowerBound() {
        let result = ArgumentParser.parse(["--dim", "0"])
        var expected = ArgumentParser.Options()
        expected.dim = 0
        #expect(result == .success(expected))
    }

    @Test("--dim 1 は境界値として通る")
    func dimUpperBound() {
        let result = ArgumentParser.parse(["--dim", "1"])
        var expected = ArgumentParser.Options()
        expected.dim = 1
        #expect(result == .success(expected))
    }

    @Test("--display / --output / --dim は併記できる")
    func combinedOptions() {
        let result = ArgumentParser.parse([
            "--display", "1", "--output", "1920x1080", "--dim", "0.2",
        ])
        var expected = ArgumentParser.Options()
        expected.display = "1"
        expected.outputSize = ArgumentParser.OutputSize(width: 1920, height: 1080)
        expected.dim = 0.2
        #expect(result == .success(expected))
    }

    @Test("--help 単独指定は成功する")
    func helpAlone() {
        let result = ArgumentParser.parse(["--help"])
        var expected = ArgumentParser.Options()
        expected.showHelp = true
        #expect(result == .success(expected))
    }

    @Test("--list 単独指定は成功する")
    func listAlone() {
        let result = ArgumentParser.parse(["--list"])
        var expected = ArgumentParser.Options()
        expected.showList = true
        #expect(result == .success(expected))
    }

    @Test("--version 単独指定は成功する")
    func versionAlone() {
        let result = ArgumentParser.parse(["--version"])
        var expected = ArgumentParser.Options()
        expected.showVersion = true
        #expect(result == .success(expected))
    }
}

@Suite("ArgumentParser.parse: --output の規約 (spec §5.2.1)")
struct ArgumentParserOutputTests {
    @Test("--output=1920x1080 (イコール形式) は未知オプションとしてエラーになる")
    func equalsFormIsRejected() {
        let result = ArgumentParser.parse(["--output=1920x1080"])
        #expect(result == .failure(.unknownOption("--output=1920x1080")))
    }

    @Test("-o (短縮形) は未知オプションとしてエラーになる")
    func shortFormIsRejected() {
        let result = ArgumentParser.parse(["-o", "1920x1080"])
        #expect(result == .failure(.unknownOption("-o")))
    }

    @Test("大文字 X 区切りはエラーになる")
    func uppercaseSeparatorIsRejected() {
        let result = ArgumentParser.parse(["--output", "1920X1080"])
        #expect(result == .failure(.invalidOutputFormat("1920X1080")))
    }

    @Test("区切りがないとエラーになる")
    func missingSeparatorIsRejected() {
        let result = ArgumentParser.parse(["--output", "19201080"])
        #expect(result == .failure(.invalidOutputFormat("19201080")))
    }

    @Test("幅が奇数だとエラーになる")
    func oddWidthIsRejected() {
        let result = ArgumentParser.parse(["--output", "1919x1080"])
        #expect(result == .failure(.invalidOutputDimension("1919x1080")))
    }

    @Test("高さが奇数だとエラーになる")
    func oddHeightIsRejected() {
        let result = ArgumentParser.parse(["--output", "1920x1081"])
        #expect(result == .failure(.invalidOutputDimension("1920x1081")))
    }

    @Test("幅が 0 だとエラーになる")
    func zeroWidthIsRejected() {
        let result = ArgumentParser.parse(["--output", "0x1080"])
        #expect(result == .failure(.invalidOutputDimension("0x1080")))
    }

    @Test("負値だとエラーになる")
    func negativeValueIsRejected() {
        let result = ArgumentParser.parse(["--output", "-2x1080"])
        #expect(result == .failure(.invalidOutputDimension("-2x1080")))
    }

    @Test("非数値だとエラーになる")
    func nonNumericValueIsRejected() {
        let result = ArgumentParser.parse(["--output", "abcx1080"])
        #expect(result == .failure(.invalidOutputValue("abcx1080")))
    }

    @Test("Int の桁あふれはエラーになる (nil を握り潰さない)")
    func overflowValueIsRejected() {
        let raw = "99999999999999999999x1080"
        let result = ArgumentParser.parse(["--output", raw])
        #expect(result == .failure(.invalidOutputValue(raw)))
    }

    @Test("2 は最小の有効な偶数として通る")
    func minimumEvenValueIsAccepted() {
        let result = ArgumentParser.parse(["--output", "2x2"])
        var expected = ArgumentParser.Options()
        expected.outputSize = ArgumentParser.OutputSize(width: 2, height: 2)
        #expect(result == .success(expected))
    }
}

@Suite("ArgumentParser.parse: --output のプリセット名 (spec §5.2.2)")
struct ArgumentParserOutputPresetTests {
    @Test(
        "各プリセットは仕様の解像度に解決される",
        arguments: [
            ("HD", 1280, 720),
            ("FHD", 1920, 1080),
            ("QHD", 2560, 1440),
            ("4K", 3840, 2160),
            ("8K", 7680, 4320),
            ("720p", 1280, 720),
            ("1080p", 1920, 1080),
            ("1440p", 2560, 1440),
            ("2160p", 3840, 2160),
            ("4320p", 7680, 4320),
        ]
    )
    func presetResolvesToSpecifiedSize(name: String, width: Int, height: Int) {
        let result = ArgumentParser.parse(["--output", name])
        var expected = ArgumentParser.Options()
        expected.outputSize = ArgumentParser.OutputSize(width: width, height: height)
        #expect(result == .success(expected))
    }

    @Test(
        "プリセット名は大文字小文字を無視する",
        arguments: ["4K", "4k", "FHD", "fhd", "Fhd", "1080P", "1080p"]
    )
    func presetIsCaseInsensitive(name: String) {
        let result = ArgumentParser.parse(["--output", name])
        // 大文字小文字だけが違う入力は、正規表記と同じサイズに解決されなければならない。
        let canonical = ArgumentParser.outputPresets.first {
            $0.name.lowercased() == name.lowercased()
        }
        #expect(canonical != nil)
        var expected = ArgumentParser.Options()
        expected.outputSize = canonical?.size
        #expect(result == .success(expected))
    }

    @Test("プリセット名と WxH 直書きは完全に同じ結果になる")
    func presetIsEquivalentToExplicitSize() {
        #expect(
            ArgumentParser.parse(["--output", "4K"])
                == ArgumentParser.parse(["--output", "3840x2160"])
        )
    }

    @Test(
        "表にない名前はエラーになる (2K は用法が割れるため意図的に持たない)",
        arguments: ["2K", "5K", "VGA", "4KK", "1080i"]
    )
    func unknownPresetIsRejected(name: String) {
        let result = ArgumentParser.parse(["--output", name])
        #expect(result == .failure(.invalidOutputFormat(name)))
    }

    @Test("未知の名前のエラーメッセージは既知のプリセット名を列挙する")
    func unknownPresetErrorListsKnownPresets() {
        let message = ArgumentParser.ParsingError.invalidOutputFormat("2K").errorDescription
        for preset in ArgumentParser.outputPresets {
            #expect(message?.contains(preset.name) == true)
        }
    }

    @Test("すべてのプリセットは 2 以上の偶数である (spec §5.2.1 の偶数要件)")
    func allPresetsAreEvenAndPositive() {
        for preset in ArgumentParser.outputPresets {
            #expect(preset.size.width >= 2)
            #expect(preset.size.height >= 2)
            #expect(preset.size.width.isMultiple(of: 2))
            #expect(preset.size.height.isMultiple(of: 2))
        }
    }

    @Test("プリセット名は小文字化しても一意である (大文字小文字無視の照合が曖昧にならない)")
    func presetNamesAreUniqueWhenLowercased() {
        let names = ArgumentParser.outputPresets.map { $0.name.lowercased() }
        #expect(names.count == Set(names).count)
    }

    @Test("プリセット名に x は含まれない (WxH パースと取り違えない)")
    func presetNamesDoNotContainSeparator() {
        for preset in ArgumentParser.outputPresets {
            #expect(!preset.name.lowercased().contains("x"))
        }
    }
}

@Suite("ArgumentParser.parse: --dim の規約 (spec §5.2.1)")
struct ArgumentParserDimTests {
    @Test("nan はエラーになる (NaN は範囲比較をすり抜けない)")
    func nanIsRejected() {
        let result = ArgumentParser.parse(["--dim", "nan"])
        #expect(result == .failure(.invalidDim("nan")))
    }

    @Test("inf はエラーになる")
    func infIsRejected() {
        let result = ArgumentParser.parse(["--dim", "inf"])
        #expect(result == .failure(.invalidDim("inf")))
    }

    @Test("-inf はエラーになる")
    func negativeInfIsRejected() {
        let result = ArgumentParser.parse(["--dim", "-inf"])
        #expect(result == .failure(.invalidDim("-inf")))
    }

    @Test("-0.1 (下限未満) はエラーになる")
    func belowLowerBoundIsRejected() {
        let result = ArgumentParser.parse(["--dim", "-0.1"])
        #expect(result == .failure(.invalidDim("-0.1")))
    }

    @Test("1.1 (上限超過) はエラーになる")
    func aboveUpperBoundIsRejected() {
        let result = ArgumentParser.parse(["--dim", "1.1"])
        #expect(result == .failure(.invalidDim("1.1")))
    }

    @Test("非数値はエラーになる")
    func nonNumericIsRejected() {
        let result = ArgumentParser.parse(["--dim", "not-a-number"])
        #expect(result == .failure(.invalidDim("not-a-number")))
    }
}

@Suite("ArgumentParser.parse: 重複指定・未知オプション・余分な位置引数")
struct ArgumentParserMiscErrorTests {
    @Test("--dim の重複指定はエラーになる (後勝ちにしない)")
    func duplicateDimIsRejected() {
        let result = ArgumentParser.parse(["--dim", "0.5", "--dim", "0.6"])
        #expect(result == .failure(.duplicateOption("--dim")))
    }

    @Test("--output の重複指定はエラーになる")
    func duplicateOutputIsRejected() {
        let result = ArgumentParser.parse(["--output", "1920x1080", "--output", "1280x720"])
        #expect(result == .failure(.duplicateOption("--output")))
    }

    @Test("--display の重複指定はエラーになる")
    func duplicateDisplayIsRejected() {
        let result = ArgumentParser.parse(["--display", "1", "--display", "2"])
        #expect(result == .failure(.duplicateOption("--display")))
    }

    @Test("未知のオプションはエラーになる")
    func unknownOptionIsRejected() {
        let result = ArgumentParser.parse(["--unknown"])
        #expect(result == .failure(.unknownOption("--unknown")))
    }

    @Test("余分な位置引数はエラーになる")
    func extraPositionalArgumentIsRejected() {
        let result = ArgumentParser.parse(["extra"])
        #expect(result == .failure(.unexpectedArgument("extra")))
    }

    @Test("有効なオプションの後の余分な位置引数もエラーになる")
    func extraPositionalArgumentAfterOptionIsRejected() {
        let result = ArgumentParser.parse(["--display", "1", "extra"])
        #expect(result == .failure(.unexpectedArgument("extra")))
    }

    @Test("値を伴わない --dim はエラーになる")
    func missingValueIsRejected() {
        let result = ArgumentParser.parse(["--dim"])
        #expect(result == .failure(.missingValue(option: "--dim")))
    }

    @Test("--display の値省略時に後続の --help を値として飲み込まない")
    func displayDoesNotSwallowHelpAsValue() {
        let result = ArgumentParser.parse(["--display", "--help"])
        #expect(result == .failure(.missingValue(option: "--display")))
    }

    @Test("--display の値省略時に後続の未知オプションを値として飲み込まない")
    func displayDoesNotSwallowUnknownOptionAsValue() {
        let result = ArgumentParser.parse(["--display", "--unknown"])
        #expect(result == .failure(.missingValue(option: "--display")))
    }

    @Test("--output の値省略時に後続の --list を値として飲み込まない")
    func outputDoesNotSwallowListAsValue() {
        let result = ArgumentParser.parse(["--output", "--list"])
        #expect(result == .failure(.missingValue(option: "--output")))
    }

    @Test("--dim の値省略時に後続の --version を値として飲み込まない")
    func dimDoesNotSwallowVersionAsValue() {
        let result = ArgumentParser.parse(["--dim", "--version"])
        #expect(result == .failure(.missingValue(option: "--dim")))
    }

    @Test("--display の値省略時に後続の短縮形 (-h 等) を値として飲み込まない")
    func displayDoesNotSwallowShortFormAsValue() {
        let result = ArgumentParser.parse(["--display", "-h"])
        #expect(result == .failure(.missingValue(option: "--display")))
    }

    @Test("--display に空文字を渡すとエラーになる")
    func displayEmptyValueIsRejected() {
        let result = ArgumentParser.parse(["--display", ""])
        #expect(result == .failure(.missingValue(option: "--display")))
    }
}

@Suite("ArgumentParser.parse: --help / --list / --version の単独指定 (spec §5.2.1)")
struct ArgumentParserExclusiveOptionTests {
    @Test("--help --list は 2 つ同時指定としてエラーになる")
    func helpAndListTogetherIsRejected() {
        let result = ArgumentParser.parse(["--help", "--list"])
        #expect(result == .failure(.exclusiveOptionMustBeAlone("--list")))
    }

    @Test("--help --help は同一フラグの重複としてもエラーになる")
    func helpTwiceIsRejected() {
        let result = ArgumentParser.parse(["--help", "--help"])
        #expect(result == .failure(.exclusiveOptionMustBeAlone("--help")))
    }

    @Test("--version --list --help の 3 つ同時指定もエラーになる")
    func allThreeTogetherIsRejected() {
        let result = ArgumentParser.parse(["--version", "--list", "--help"])
        #expect(result == .failure(.exclusiveOptionMustBeAlone("--list")))
    }

    @Test("--help が他のオプションと併記されるとエラーになる (--help が先)")
    func helpBeforeOtherOptionIsRejected() {
        let result = ArgumentParser.parse(["--help", "--dim", "0.5"])
        #expect(result == .failure(.exclusiveOptionMustBeAlone("--dim")))
    }

    @Test("--help が他のオプションと併記されるとエラーになる (--help が後)")
    func helpAfterOtherOptionIsRejected() {
        let result = ArgumentParser.parse(["--dim", "0.5", "--help"])
        #expect(result == .failure(.exclusiveOptionMustBeAlone("--help")))
    }

    @Test("--list が --output と併記されるとエラーになる")
    func listWithOutputIsRejected() {
        let result = ArgumentParser.parse(["--list", "--output", "1920x1080"])
        #expect(result == .failure(.exclusiveOptionMustBeAlone("--output")))
    }

    @Test("--version が --display と併記されるとエラーになる")
    func versionWithDisplayIsRejected() {
        let result = ArgumentParser.parse(["--version", "--display", "1"])
        #expect(result == .failure(.exclusiveOptionMustBeAlone("--display")))
    }
}
