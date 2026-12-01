/// recframe のバージョン。
///
/// この値を唯一の正とし、手で更新する (spec §19)。
/// リリース時は `.github/workflows/release.yml` が `v<recframeVersion>` とタグ名の一致を
/// ビルド前に検証するため、書式 (`^\d+\.\d+\.\d+$`) を崩さないこと。
/// 同 workflow は `^let recframeVersion = "..."` を sed で読み取るので、この宣言行の形も変えない。
let recframeVersion = "1.0.0"
