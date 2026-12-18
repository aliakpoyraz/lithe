#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Lithe'nin uygulama ve menü çubuğu ikonu. Kaynak bu kod; PNG'ler onun çıktısı.
//
// İşaret: tek çizgiyle, elle yazılmış küçük harf ℓ — yuvarlak uç, yuvarlak
// birleşim, tek kalınlık. Bütün ölçüler 1024'lük tuvalde SVG koordinatlarında
// (y aşağı doğru artar); bağlam bir kez ters çevrildiği için sayılar tasarım
// dosyasındakilerle birebir aynı.
//
// Kullanım (depo kökünden):  swift scripts/make-icon.swift
// AppIcon.appiconset ve MenuBarIcon.imageset içindeki PNG'lerin hepsini yeniden yazar.

let catalog = "Lithe/Resources/Assets.xcassets"
let appIconSizes = [16, 32, 64, 128, 256, 512, 1024]
/// Menü çubuğu ikonu 18 punto: 1x, 2x, 3x.
let menuBarSizes = [(18, "1x"), (36, "2x"), (54, "3x")]

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        colorSpace: sRGB,
        components: [
            CGFloat((hex >> 16) & 0xFF) / 255,
            CGFloat((hex >> 8) & 0xFF) / 255,
            CGFloat(hex & 0xFF) / 255,
            alpha,
        ]
    )!
}

// MARK: Geometri

/// ℓ: tek bir yol. Üstte ilmek, gövde aşağı iner, sağa kıvrılıp biter.
func letterPath() -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 378, y: 632))
    path.addCurve(to: CGPoint(x: 588, y: 330), control1: CGPoint(x: 486, y: 560), control2: CGPoint(x: 588, y: 444))
    path.addCurve(to: CGPoint(x: 516, y: 232), control1: CGPoint(x: 588, y: 268), control2: CGPoint(x: 556, y: 232))
    path.addCurve(to: CGPoint(x: 446, y: 336), control1: CGPoint(x: 474, y: 232), control2: CGPoint(x: 446, y: 270))
    path.addLine(to: CGPoint(x: 446, y: 686))
    path.addCurve(to: CGPoint(x: 532, y: 786), control1: CGPoint(x: 446, y: 748), control2: CGPoint(x: 482, y: 786))
    path.addCurve(to: CGPoint(x: 630, y: 730), control1: CGPoint(x: 572, y: 786), control2: CGPoint(x: 604, y: 764))
    return path
}

/// macOS ikon şablonu: 1024'lük tuvalin ortasında 824'lük süper elips (n = 5).
/// Yuvarlak köşeli dikdörtgen değil: onun köşesi dairesel yaydır ve düz kenara
/// geçişte kırılır; süper elipsin eğriliği sürekli değişir, sistem ikonlarının
/// yanında aynı aileden görünür.
func superellipse(origin: CGFloat = 100, size: CGFloat = 824, n: CGFloat = 5, steps: Int = 720) -> CGPath {
    let a = size / 2
    let center = origin + a
    let path = CGMutablePath()
    for i in 0..<steps {
        let t = 2 * CGFloat.pi * CGFloat(i) / CGFloat(steps)
        let c = cos(t), s = sin(t)
        let point = CGPoint(
            x: center + a * copysign(pow(abs(c), 2 / n), c),
            y: center + a * copysign(pow(abs(s), 2 / n), s)
        )
        if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
    }
    path.closeSubpath()
    return path
}

// MARK: Çizim

func makeContext(_ size: Int) -> CGContext {
    CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
}

/// Bağlamı SVG düzenine çevirir: `units` birimlik tuval, y aşağı.
func flip(_ context: CGContext, size: Int, units: CGFloat) {
    let scale = CGFloat(size) / units
    context.translateBy(x: 0, y: CGFloat(size))
    context.scaleBy(x: scale, y: -scale)
}

/// Gölgeler CTM'den etkilenmez, aygıt pikseliyle ve y yukarı verilir.
/// SVG'deki stdDeviation σ için Core Graphics bulanıklığı ≈ 2σ.
func setShadow(_ context: CGContext, scale: CGFloat, dy: CGFloat, deviation: CGFloat, color shadow: CGColor) {
    context.setShadow(offset: CGSize(width: 0, height: -dy * scale), blur: 2 * deviation * scale, color: shadow)
}

/// Bir şekli dikey gradyanla doldurur; altına isteğe bağlı gölge düşer.
func fill(
    _ context: CGContext, _ shape: CGPath, top: (y: CGFloat, color: CGColor), bottom: (y: CGFloat, color: CGColor),
    shadow: (() -> Void)?
) {
    if let shadow {
        // Gölgeyi şeklin dolu hâli düşürür; gradyan hemen üstüne aynı şekle boyanır.
        context.saveGState()
        shadow()
        context.addPath(shape)
        context.setFillColor(top.color)
        context.fillPath()
        context.restoreGState()
    }
    context.saveGState()
    context.addPath(shape)
    context.clip()
    let gradient = CGGradient(colorsSpace: sRGB, colors: [top.color, bottom.color] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(
        gradient, start: CGPoint(x: 0, y: top.y), end: CGPoint(x: 0, y: bottom.y),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    context.restoreGState()
}

func appIcon(_ size: Int) -> CGImage {
    let context = makeContext(size)
    let scale = CGFloat(size) / 1024
    flip(context, size: size, units: 1024)

    // Zemin: açık, hafif yeşile çalan gri; altında yumuşak gölge.
    let plate = superellipse()
    fill(context, plate, top: (100, color(0xFBFDFC)), bottom: (924, color(0xDCE8E5))) {
        setShadow(context, scale: scale, dy: 14, deviation: 16, color: color(0x000000, 0.26))
    }

    context.saveGState()
    context.addPath(plate)
    context.clip()

    // ℓ: yukarıdan aşağı açık yeşilden koyu deniz yeşiline.
    var nudge = CGAffineTransform(translationX: 4, y: -4)
    let letter = letterPath().copy(using: &nudge)!
        .copy(strokingWithWidth: 74, lineCap: .round, lineJoin: .round, miterLimit: 10)
    fill(context, letter, top: (232, color(0x1BBF8F)), bottom: (786, color(0x0A6F72))) {
        setShadow(context, scale: scale, dy: 10, deviation: 12, color: color(0x0A5A55, 0.22))
    }

    // İç kenarda ince beyaz ışık: kırpıldığı için 6'lık çizginin içteki yarısı kalır.
    context.addPath(plate)
    context.setStrokeColor(color(0xFFFFFF, 0.9))
    context.setLineWidth(6)
    context.strokePath()
    context.restoreGState()

    return context.makeImage()!
}

/// Menü çubuğu şablonu: siyah, zeminsiz. macOS şablon görüntüyü kendisi boyar
/// (açık çubukta siyah, koyuda beyaz); renkli bir PNG koyu çubukta kaybolur.
/// Aynı ℓ, ama kalın: 18 punto yükseklikte ince çizgi silinir.
func menuBarIcon(_ size: Int) -> CGImage {
    let context = makeContext(size)
    flip(context, size: size, units: 36)
    context.translateBy(x: -6.4, y: -7.3)
    context.scaleBy(x: 0.0487, y: 0.0487)
    context.addPath(letterPath())
    context.setStrokeColor(color(0x000000))
    context.setLineWidth(66)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.strokePath()
    return context.makeImage()!
}

// MARK: Sürücü

func write(_ image: CGImage, to path: String) throws {
    let bitmap = NSBitmapImageRep(cgImage: image)
    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    try data.write(to: URL(fileURLWithPath: path))
    print(path)
}

for size in appIconSizes {
    try write(appIcon(size), to: "\(catalog)/AppIcon.appiconset/icon_\(size).png")
}
for (size, scale) in menuBarSizes {
    try write(menuBarIcon(size), to: "\(catalog)/MenuBarIcon.imageset/menubar_\(scale).png")
}
