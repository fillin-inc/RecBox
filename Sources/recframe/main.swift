import AppKit

// メニューバーアプリのエントリポイント (spec §9.3 / §12)。
// 起動時のディスプレイ一覧を状態の初期値にし、録画範囲の表示は利用者がメニューから表示するまで出さない。
let app = NSApplication.shared
// Dock と Cmd-Tab に出さず、メニューバーのアイコンは出す。`Info.plist` が読まれない
// `swift run` 等でも効かせるため、コードでも指定する。
app.setActivationPolicy(.accessory)

let controller = AppController(
    displays: DisplayResolver.enumerateDisplays(from: NSScreen.screens))
// `NSApplication.delegate` は弱参照のため、`app.run()` を抜けるまで強参照で寿命を延ばす。
app.delegate = controller
withExtendedLifetime(controller) {
    app.run()
}
