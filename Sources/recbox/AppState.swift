import CoreGraphics
import Foundation

/// 対象ディスプレイの選択 (spec §5.3)。
enum DisplayChoice: Equatable {
    /// 最大のディスプレイを自動で選ぶ (spec §6.1)。
    case auto
    /// 個別のディスプレイ。`CGDirectDisplayID` で同定し、外れた後の表示用に名前を保持する (§5.3)。
    case display(id: CGDirectDisplayID, name: String)
}

/// 出力サイズの選択 (spec §5.4)。
///
/// 「自動」(ディスプレイに収まる最大の 16:9) は持たない。大きさが画面と同じになりやすく、
/// 録画範囲の外側がほとんど暗くならず表示中かどうかが分からないため (spec §5.4 / §22)。
enum OutputChoice: Equatable {
    case preset(OutputPreset)
}

/// 利用者の操作によらず状況が変わったときの通知 (spec §5.7 / §10)。
struct Notice: Equatable {
    enum Kind: Equatable {
        /// 表示中の対象ディスプレイが外れた。
        case displayDisconnected(name: String)
        /// 表示中にディスプレイが 1 枚も残らなくなった。
        case noDisplays
        /// 解像度・スケールが変わり、選択中のプリセットが収まらなくなった。
        case presetNoLongerFits(displayName: String, presetName: String)
        /// 解像度・スケールが変わったが表示は続けられる。crop 値か出力サイズが変わった。
        case resolutionChanged(displayName: String)
    }

    let kind: Kind
    /// この通知を載せたメニューが一度でも開かれたか。表示済みの通知だけが、
    /// メニューを閉じたときに消える (spec §5.7)。
    var wasShown: Bool = false

    /// メニューの先頭に出す文言 (`⚠` は付けない。spec §10)。
    var message: String {
        switch kind {
        case .displayDisconnected(let name):
            return "\(name) が外れたため録画範囲を隠しました"
        case .noDisplays:
            return "ディスプレイが見つからないため録画範囲を隠しました"
        case .presetNoLongerFits(let displayName, let presetName):
            return "\(displayName) の解像度が変わり、\(presetName) が収まらなくなったため録画範囲を隠しました"
        case .resolutionChanged(let displayName):
            return "\(displayName) の解像度が変わりました。OBS のクロップ値を確認してください"
        }
    }
}

/// 録画範囲を表示できない理由 (spec §5.8)。
enum GuideUnavailableReason: Equatable {
    /// 選んだディスプレイが接続されていない。
    case displayDisconnected(name: String)
    /// 選んだプリセットが対象ディスプレイに収まらない。最大サイズは物理解像度を偶数に切り捨てた値。
    case presetDoesNotFit(
        presetName: String, displayName: String, maxWidth: Int, maxHeight: Int)
    /// ディスプレイが 1 枚もない。
    case noDisplays

    /// 理由行の文言 (spec §5.8)。
    var message: String {
        switch self {
        case .displayDisconnected(let name):
            return "\(name) が接続されていません"
        case .presetDoesNotFit(let presetName, let displayName, let maxWidth, let maxHeight):
            return "\(presetName) は \(displayName) に収まりません (最大 \(maxWidth)x\(maxHeight))"
        case .noDisplays:
            return "ディスプレイが見つかりません"
        }
    }
}

/// 録画範囲を表示できるときの、対象ディスプレイ・出力サイズ・crop 値 (spec §11)。
struct ResolvedGuide: Equatable {
    let display: DisplayInfo
    let size: GuideGeometry.Size
    let crop: GuideGeometry.CropInsets
}

/// ガイドの解決結果 (spec §11)。
enum GuideResolution: Equatable {
    case guide(ResolvedGuide)
    case unavailable(GuideUnavailableReason)

    var guide: ResolvedGuide? {
        if case .guide(let guide) = self { return guide }
        return nil
    }
}

/// アプリの状態 (spec §11)。メニューと録画範囲の表示はここから導出する。
///
/// 状態遷移とガイドの解決はすべて純粋関数 (画面に触れない)。遷移は新しい `AppState` を返し、
/// 自身を変更しない。
struct AppState: Equatable {
    /// spec §7.1 の列挙結果。構成変更時だけ更新する。
    var displays: [DisplayInfo]
    var displayChoice: DisplayChoice = .auto
    var outputChoice: OutputChoice = .preset(Presets.defaultOutputPreset)
    var dim: DimLevel = Presets.defaultDimLevel
    /// 録画範囲の表示中だけ非 nil。表示した時点で確定した対象 (spec §6.2 / §10)。
    var shownDisplayID: CGDirectDisplayID?
    /// spec §5.7。表示済みのものはメニューを閉じたら nil になる。
    var notice: Notice?

    init(displays: [DisplayInfo]) {
        self.displays = displays
    }

    /// 録画範囲を表示中か。
    var isShown: Bool { shownDisplayID != nil }

    // MARK: - ガイドの解決 (spec §11 / §5.8)

    /// 現在の状態から、録画範囲を表示できるなら対象・出力サイズ・crop 値を、できないなら理由を返す。
    ///
    /// 対象ディスプレイは、表示中なら固定された `shownDisplayID` (spec §6.2)、隠している間は
    /// `displayChoice` から決める (「自動」は都度 §6.1 で選び直す)。
    func resolveGuide() -> GuideResolution {
        guard !displays.isEmpty else { return .unavailable(.noDisplays) }

        let target: DisplayInfo
        if let id = shownDisplayID, let shown = display(withID: id) {
            target = shown
        } else {
            switch displayChoice {
            case .auto:
                guard let picked = DisplayResolver.autoSelect(from: displays) else {
                    return .unavailable(.noDisplays)
                }
                target = picked
            case .display(let id, let name):
                guard let chosen = display(withID: id) else {
                    return .unavailable(.displayDisconnected(name: name))
                }
                target = chosen
            }
        }

        let size: GuideGeometry.Size
        switch outputChoice {
        case .preset(let preset):
            guard
                let fitted = try? GuideGeometry.explicitSize(
                    outputWidth: preset.width, outputHeight: preset.height, for: target)
            else {
                return .unavailable(
                    .presetDoesNotFit(
                        presetName: preset.name,
                        displayName: target.name,
                        maxWidth: (target.pixelWidth / 2) * 2,
                        maxHeight: (target.pixelHeight / 2) * 2))
            }
            size = fitted
        }

        return .guide(
            ResolvedGuide(
                display: target, size: size,
                crop: GuideGeometry.cropInsets(for: size, on: target)))
    }

    private func display(withID id: CGDirectDisplayID) -> DisplayInfo? {
        displays.first { $0.displayID == id }
    }

    // MARK: - 利用者の操作 (spec §5.3〜§5.5 / §5.9 / §6.2)

    /// 録画範囲を表示する。表示できない状態や、すでに表示中なら何もしない。
    /// 「自動」の対象はこの時点で決めて固定する (spec §6.2)。
    func showing() -> AppState {
        guard !isShown, let guide = resolveGuide().guide else { return self }
        var next = self
        next.shownDisplayID = guide.display.displayID
        return next
    }

    /// 録画範囲を隠す。通知は変えない。
    func hiding() -> AppState {
        var next = self
        next.shownDisplayID = nil
        return next
    }

    /// ディスプレイを選ぶ。`displays` に無い ID は無視する (spec §10)。
    /// 表示中は対象を選び直して固定し直し (spec §6.2)、表示できなければ通知なしで隠す (§5.9)。
    func selectingDisplay(_ choice: DisplayChoice) -> AppState {
        if case .display(let id, _) = choice, display(withID: id) == nil { return self }
        var next = self
        next.displayChoice = choice
        if next.isShown {
            // 隠している状態に戻して解決し直すことで、新しい選択から対象を選び直す。
            // 解決できなければ nil のまま (= 隠す)。
            next.shownDisplayID = nil
            next.shownDisplayID = next.resolveGuide().guide?.display.displayID
        }
        return next
    }

    /// 出力サイズを選ぶ。表示中に表示できなくなったら通知なしで隠す (spec §5.9)。
    func selectingOutput(_ choice: OutputChoice) -> AppState {
        var next = self
        next.outputChoice = choice
        if next.isShown, next.resolveGuide().guide == nil {
            next.shownDisplayID = nil
        }
        return next
    }

    /// 背景の暗さを選ぶ。表示可否には影響しない。
    func selectingDim(_ level: DimLevel) -> AppState {
        var next = self
        next.dim = level
        return next
    }

    // MARK: - 通知 (spec §5.7)

    /// メニューが開かれた。通知があれば表示済みにする。
    func menuOpened() -> AppState {
        guard var current = notice, !current.wasShown else { return self }
        current.wasShown = true
        var next = self
        next.notice = current
        return next
    }

    /// メニューが閉じられた。表示済みの通知だけを消す。未表示の通知 (メニューを開いている
    /// 最中に発生したもの) は残す。
    func menuClosed() -> AppState {
        guard let current = notice, current.wasShown else { return self }
        var next = self
        next.notice = nil
        return next
    }

    // MARK: - 構成変更 (spec §10)

    /// ディスプレイ構成の変更 (debounce 後の確定状態) を反映する。
    ///
    /// 録画範囲を隠している間は一覧を更新するだけで通知しない。表示中は spec §10 の表に従う。
    func applyingDisplayChange(_ newDisplays: [DisplayInfo]) -> AppState {
        var next = self
        next.displays = newDisplays
        // 個別選択のディスプレイが接続中なら、名前を最新に保つ。
        if case .display(let id, _) = displayChoice,
            let current = newDisplays.first(where: { $0.displayID == id })
        {
            next.displayChoice = .display(id: id, name: current.name)
        }

        guard let shownID = shownDisplayID else { return next }

        let oldGuide = resolveGuide().guide
        let oldName = display(withID: shownID)?.name ?? Self.choiceName(displayChoice)

        guard !newDisplays.isEmpty else {
            next.shownDisplayID = nil
            next.notice = Notice(kind: .noDisplays)
            return next
        }
        guard newDisplays.contains(where: { $0.displayID == shownID }) else {
            next.shownDisplayID = nil
            next.notice = Notice(kind: .displayDisconnected(name: oldName))
            return next
        }

        switch next.resolveGuide() {
        case .unavailable(let reason):
            next.shownDisplayID = nil
            switch reason {
            case .presetDoesNotFit(let presetName, let displayName, _, _):
                next.notice = Notice(
                    kind: .presetNoLongerFits(displayName: displayName, presetName: presetName))
            case .displayDisconnected(let name):
                next.notice = Notice(kind: .displayDisconnected(name: name))
            case .noDisplays:
                next.notice = Notice(kind: .noDisplays)
            }
        case .guide(let newGuide):
            // crop 値か物理ピクセルの出力サイズが変わったときだけ通知する。別のディスプレイの
            // 抜き差しや、ポイント寸法だけが変わる描き直しでは通知しない (`size` 全体は
            // ポイント寸法を含むため比べない)。
            if let oldGuide,
                oldGuide.crop != newGuide.crop
                    || oldGuide.size.pixelWidth != newGuide.size.pixelWidth
                    || oldGuide.size.pixelHeight != newGuide.size.pixelHeight
            {
                next.notice = Notice(kind: .resolutionChanged(displayName: newGuide.display.name))
            }
        }
        return next
    }

    private static func choiceName(_ choice: DisplayChoice) -> String {
        if case .display(_, let name) = choice { return name }
        return "ディスプレイ"
    }
}
