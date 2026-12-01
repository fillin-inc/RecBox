import Foundation

/// 出力サイズのプリセット 1 件 (spec §5.4)。サイズは物理ピクセル。
struct OutputPreset: Equatable {
    /// メニューに出す名前。表の中で一意。
    let name: String
    let width: Int
    let height: Int
}

/// 背景の暗さ 1 段階 (spec §5.5)。
struct DimLevel: Equatable {
    /// 背景の不透明度 (0.0〜1.0)。
    let opacity: Double

    /// メニューに出す百分率の表記 (例: `50%`)。
    var percentText: String {
        "\(Int((opacity * 100).rounded()))%"
    }
}

/// 出力プリセット表と背景の暗さの段階表 (spec §5.4 / §5.5)。画面に依存しない定数。
enum Presets {
    /// 出力サイズのプリセット (spec §5.4)。メニューに並べる順。
    ///
    /// 不変条件: すべての値が 2 以上の偶数 (コーデックの偶数要件)、名前が一意。
    /// `4K` は UHD (3840x2160) を指し、DCI 4K は持たない。`2K` は用法が割れているため持たない。
    static let outputPresets: [OutputPreset] = [
        OutputPreset(name: "HD", width: 1280, height: 720),
        OutputPreset(name: "FHD", width: 1920, height: 1080),
        OutputPreset(name: "QHD", width: 2560, height: 1440),
        OutputPreset(name: "4K", width: 3840, height: 2160),
        OutputPreset(name: "8K", width: 7680, height: 4320),
    ]

    /// 出力サイズの既定 (FHD)。`outputPresets` に含まれる (spec §5.4)。
    static let defaultOutputPreset = OutputPreset(name: "FHD", width: 1920, height: 1080)

    /// 背景の暗さの段階 (spec §5.5)。昇順。
    static let dimLevels: [DimLevel] = [
        DimLevel(opacity: 0.2),
        DimLevel(opacity: 0.35),
        DimLevel(opacity: 0.5),
        DimLevel(opacity: 0.65),
        DimLevel(opacity: 0.8),
    ]

    /// 背景の暗さの既定値 (50%)。`dimLevels` に含まれる。
    static let defaultDimLevel = DimLevel(opacity: 0.5)
}
