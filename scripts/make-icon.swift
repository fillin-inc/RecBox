#!/usr/bin/env swift
// RecFrame.app の元の画像 packaging/AppIcon.png (1024x1024) を描く (docs/specs/recframe.md §14.2)。
//
// 使い方: swift scripts/make-icon.swift [出力先]
//   出力先を省略すると packaging/AppIcon.png に書き出す (リポジトリのルートから実行する)。
// アイコンの見た目を変えるときは、このスクリプトを直して PNG を作り直すか、
// packaging/AppIcon.png を差し替える。CI では実行せず、生成済みの PNG をコミットする。
import AppKit
import CoreGraphics

let canvas = 1024.0
// macOS 26 で灰色の枠に入れられないよう、余白を作らずキャンバス全体を角丸四角にする。
let cornerRadius = 230.0

func color(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double = 1) -> CGColor {
    CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}

func makeContext() -> CGContext {
    guard
        let context = CGContext(
            data: nil,
            width: Int(canvas),
            height: Int(canvas),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    else {
        fatalError("描画用のコンテキストを作れない")
    }
    return context
}

/// 四隅の丸い角 (四分円の弧) を実線で描く。
func strokeCorners(in context: CGContext, area: CGRect, radius: Double) {
    let centers: [(CGPoint, Double)] = [
        (CGPoint(x: area.minX + radius, y: area.maxY - radius), .pi / 2),
        (CGPoint(x: area.maxX - radius, y: area.maxY - radius), 0),
        (CGPoint(x: area.maxX - radius, y: area.minY + radius), -.pi / 2),
        (CGPoint(x: area.minX + radius, y: area.minY + radius), .pi),
    ]
    for (center, start) in centers {
        context.addArc(
            center: center, radius: radius, startAngle: start, endAngle: start + .pi / 2,
            clockwise: false)
        context.strokePath()
    }
}

/// 2 点の間 (直線) に、長さ length の線分を count 本、端との間も含めて等間隔に描く。
func strokeDashes(
    in context: CGContext, from start: CGPoint, to end: CGPoint, count: Int, length: Double
) {
    let span = hypot(end.x - start.x, end.y - start.y)
    let gap = (span - Double(count) * length) / Double(count + 1)
    let dx = (end.x - start.x) / span
    let dy = (end.y - start.y) / span
    for index in 0..<count {
        let begin = gap + Double(index) * (length + gap)
        context.move(to: CGPoint(x: start.x + dx * begin, y: start.y + dy * begin))
        context.addLine(
            to: CGPoint(x: start.x + dx * (begin + length), y: start.y + dy * (begin + length)))
        context.strokePath()
    }
}

func draw(in context: CGContext) {
    let full = CGRect(x: 0, y: 0, width: canvas, height: canvas)
    let background = CGPath(
        roundedRect: full, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    context.saveGState()
    context.addPath(background)
    context.clip()

    // 背景: 落ち着いた紺から青紫へのグラデーション (左上が明るい)。
    let gradient = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: [color(0.27, 0.35, 0.62), color(0.10, 0.12, 0.30)] as CFArray,
        locations: [0, 1]
    )!
    context.drawLinearGradient(
        gradient,
        start: CGPoint(x: 0, y: canvas),
        end: CGPoint(x: canvas, y: 0),
        options: []
    )

    // 録画範囲 (16:9)。外側を暗くし、内側はそのままにして「ここが録画される」ことを示す。
    let areaWidth = 704.0
    let areaHeight = areaWidth * 9 / 16
    let area = CGRect(
        x: (canvas - areaWidth) / 2, y: (canvas - areaHeight) / 2,
        width: areaWidth, height: areaHeight)

    let radius = 56.0
    context.setFillColor(color(0, 0, 0, 0.38))
    context.addRect(full)
    context.addPath(
        CGPath(roundedRect: area, cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.fillPath(using: .evenOdd)

    // 点線の四角 (メニューバーのアイコン rectangle.dashed と同じモチーフ)。
    // 小さいサイズでも消えないよう、線を太く、点線を粗くする。
    // 角は丸い実線、辺は等間隔の破線にして、四辺で見た目をそろえる。
    context.setStrokeColor(color(1, 1, 1))
    context.setLineWidth(44)
    context.setLineCap(.butt)
    strokeCorners(in: context, area: area, radius: radius)
    strokeDashes(
        in: context,
        from: CGPoint(x: area.minX + radius, y: area.maxY),
        to: CGPoint(x: area.maxX - radius, y: area.maxY), count: 4, length: 80)
    strokeDashes(
        in: context,
        from: CGPoint(x: area.minX + radius, y: area.minY),
        to: CGPoint(x: area.maxX - radius, y: area.minY), count: 4, length: 80)
    strokeDashes(
        in: context,
        from: CGPoint(x: area.minX, y: area.minY + radius),
        to: CGPoint(x: area.minX, y: area.maxY - radius), count: 2, length: 64)
    strokeDashes(
        in: context,
        from: CGPoint(x: area.maxX, y: area.minY + radius),
        to: CGPoint(x: area.maxX, y: area.maxY - radius), count: 2, length: 64)

    context.restoreGState()
}

let outputPath =
    CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "packaging/AppIcon.png"
let context = makeContext()
draw(in: context)

guard let image = context.makeImage() else {
    fatalError("画像を作れない")
}
let bitmap = NSBitmapImageRep(cgImage: image)
guard let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("PNG に変換できない")
}
do {
    try png.write(to: URL(fileURLWithPath: outputPath))
} catch {
    fatalError("\(outputPath) に書き込めない: \(error)")
}
print("wrote: \(outputPath) (\(Int(canvas))x\(Int(canvas)))")
