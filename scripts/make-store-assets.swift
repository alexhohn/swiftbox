#!/usr/bin/env swift
// Draws the two optional App Store visuals introduced with iOS 27,
// "Header" (3840×1646, 21:9) and "Search Results" (3840×2560, 3:2), with Core
// Graphics and Core Text: teal gradient, app icon, name and tagline; the search
// visual adds two 6.9" screenshots in rounded iPhone frames.
// Output is opaque RGB (no alpha channel), as App Store Connect requires.
// Titles and screenshots stay inside an 8 % safe margin (the image can be cropped).
// Two languages are produced: French into docs/store-assets/, English (screenshots
// from docs/screenshots/en/6.3) into docs/store-assets/en/.
//
// Usage: swift scripts/make-store-assets.swift   (from the repository root)

import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconURL = root.appending(path: "SwiftBox/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
let storeURL = root.appending(path: "docs/store-assets")

/// One language: the name shown on the App Store listing, the tagline and the
/// two screenshots placed in the "Search Results" visual.
struct Locale {
    let name: String
    let tagline: [String]
    let bullets: [String]
    let shotsURL: URL
    let shots: (locations: String, items: String)
    let outURL: URL
}

let locales = [
    Locale(name: "SwiftBox",
           tagline: ["Ton inventaire Homebox,", "dans ta poche"],
           bullets: ["Objets, emplacements, étiquettes", "et photos, même hors ligne"],
           shotsURL: root.appending(path: "docs/screenshots"),
           shots: ("04-emplacements.png", "01-objets.png"),
           outURL: storeURL),
    Locale(name: "SwiftBox Inventory",
           tagline: ["Your Homebox inventory,", "in your pocket"],
           bullets: ["Items, locations, labels and", "photos, even offline"],
           shotsURL: root.appending(path: "docs/screenshots/en/6.3"),
           shots: ("04-locations.png", "01-items.png"),
           outURL: storeURL.appending(path: "en")),
]

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let tealLight = rgb(0x149A8F)
let teal = rgb(0x0F766E)
let tealDark = rgb(0x0A4F4A)

func loadImage(_ url: URL) -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        fatalError("Cannot read \(url.path)")
    }
    return image
}

/// Opaque RGB context: `noneSkipLast` has no alpha channel to export.
func makeContext(width: Int, height: Int) -> CGContext {
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
        fatalError("Cannot create context")
    }
    context.interpolationQuality = .high
    return context
}

func background(_ context: CGContext, _ size: CGSize) {
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [tealLight, teal, tealDark] as CFArray,
                              locations: [0, 0.5, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size.height), end: CGPoint(x: size.width, y: 0), options: [])
    // Soft light circles for depth.
    for (center, radius, alpha) in [(CGPoint(x: size.width * 0.15, y: size.height * 0.9), size.height * 0.7, 0.10),
                                    (CGPoint(x: size.width * 0.9, y: size.height * 0.1), size.height * 0.6, 0.07)] {
        let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [rgb(0xFFFFFF, alpha), rgb(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
        context.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }
}

func attributed(_ text: String, size: CGFloat, weight: CGFloat, alpha: CGFloat = 1) -> NSAttributedString {
    let descriptor = CTFontDescriptorCreateWithAttributes([
        kCTFontFamilyNameAttribute: ".AppleSystemUIFont",
        kCTFontTraitsAttribute: [kCTFontWeightTrait: weight],
    ] as CFDictionary)
    let font = CTFontCreateWithFontDescriptor(descriptor, size, nil)
    return NSAttributedString(string: text, attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): rgb(0xFFFFFF, alpha),
    ])
}

/// Draws one line of text; `x` is the left edge, or the centre when `centered`.
@discardableResult
func drawLine(_ context: CGContext, _ text: NSAttributedString, x: CGFloat, baseline: CGFloat, centered: Bool = false) -> CGFloat {
    let line = CTLineCreateWithAttributedString(text)
    let width = CTLineGetTypographicBounds(line, nil, nil, nil)
    context.textPosition = CGPoint(x: centered ? x - width / 2 : x, y: baseline)
    CTLineDraw(line, context)
    return width
}

/// Largest font size, at most `size`, at which every line fits in `maxWidth`.
func fittingSize(_ lines: [String], size: CGFloat, weight: CGFloat, maxWidth: CGFloat) -> CGFloat {
    var size = size
    while size > 40, lines.contains(where: {
        CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attributed($0, size: size, weight: weight)), nil, nil, nil) > maxWidth
    }) {
        size -= 2
    }
    return size
}

/// Splits `text` into lines no wider than `maxWidth` at the given font size.
func wrap(_ text: String, size: CGFloat, maxWidth: CGFloat) -> [String] {
    var lines: [String] = []
    var current = ""
    for word in text.split(separator: " ") {
        let candidate = current.isEmpty ? String(word) : current + " " + word
        let width = CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attributed(candidate, size: size, weight: 0.4)),
                                              nil, nil, nil)
        if width <= maxWidth || current.isEmpty {
            current = candidate
        } else {
            lines.append(current)
            current = String(word)
        }
    }
    if !current.isEmpty { lines.append(current) }
    return lines
}

func drawIcon(_ context: CGContext, _ icon: CGImage, in rect: CGRect) {
    let path = CGPath(roundedRect: rect, cornerWidth: rect.width * 0.225, cornerHeight: rect.width * 0.225, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -rect.width * 0.04), blur: rect.width * 0.12, color: rgb(0x000000, 0.35))
    context.addPath(path)
    context.setFillColor(teal)
    context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(path)
    context.clip()
    context.draw(icon, in: rect)
    context.restoreGState()
    context.addPath(path)
    context.setStrokeColor(rgb(0xFFFFFF, 0.25))
    context.setLineWidth(rect.width * 0.01)
    context.strokePath()
}

/// A screenshot inside a dark rounded iPhone frame, `height` tall.
func drawPhone(_ context: CGContext, _ shot: CGImage, centerX: CGFloat, bottom: CGFloat, height: CGFloat, angle: CGFloat = 0) {
    let aspect = CGFloat(shot.width) / CGFloat(shot.height)
    let bezel = height * 0.018
    let screenHeight = height - 2 * bezel
    let screen = CGSize(width: screenHeight * aspect, height: screenHeight)
    let frame = CGRect(x: -screen.width / 2 - bezel, y: 0, width: screen.width + 2 * bezel, height: height)
    let screenRect = frame.insetBy(dx: bezel, dy: bezel)
    let outerRadius = frame.width * 0.16
    let innerRadius = outerRadius - bezel

    context.saveGState()
    context.translateBy(x: centerX, y: bottom)
    context.rotate(by: angle)
    // Shadow and body.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -height * 0.02), blur: height * 0.06, color: rgb(0x000000, 0.45))
    context.addPath(CGPath(roundedRect: frame, cornerWidth: outerRadius, cornerHeight: outerRadius, transform: nil))
    context.setFillColor(rgb(0x111315))
    context.fillPath()
    context.restoreGState()
    // Thin metal edge.
    context.addPath(CGPath(roundedRect: frame.insetBy(dx: bezel * 0.15, dy: bezel * 0.15),
                           cornerWidth: outerRadius, cornerHeight: outerRadius, transform: nil))
    context.setStrokeColor(rgb(0x6B7280, 0.8))
    context.setLineWidth(bezel * 0.3)
    context.strokePath()
    // Screen.
    context.addPath(CGPath(roundedRect: screenRect, cornerWidth: innerRadius, cornerHeight: innerRadius, transform: nil))
    context.clip()
    context.draw(shot, in: screenRect)
    context.restoreGState()
}

func write(_ context: CGContext, _ filename: String, to outURL: URL) {
    guard let image = context.makeImage() else { fatalError("No image") }
    try? FileManager.default.createDirectory(at: outURL, withIntermediateDirectories: true)
    let url = outURL.appending(path: filename)
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fatalError("Cannot write \(url.path)")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Cannot write \(url.path)") }
    print("Wrote \(url.path) (\(image.width)×\(image.height))")
}

let icon = loadImage(iconURL)

for locale in locales {
    // MARK: Header, 3840×1646: icon, name and tagline centred.

    do {
        let size = CGSize(width: 3840, height: 1646)
        let context = makeContext(width: Int(size.width), height: Int(size.height))
        background(context, size)
        let iconSide: CGFloat = 400
        let titleSize: CGFloat = 230
        let gap: CGFloat = 90
        let title = attributed(locale.name, size: titleSize, weight: 0.4)
        let titleWidth = CTLineGetTypographicBounds(CTLineCreateWithAttributedString(title), nil, nil, nil)
        let groupWidth = iconSide + gap + titleWidth
        let left = (size.width - groupWidth) / 2
        let rowCenter = size.height * 0.58
        drawIcon(context, icon, in: CGRect(x: left, y: rowCenter - iconSide / 2, width: iconSide, height: iconSide))
        drawLine(context, title, x: left + iconSide + gap, baseline: rowCenter - titleSize * 0.33)
        drawLine(context, attributed(locale.tagline.joined(separator: " "), size: 120, weight: 0.23, alpha: 0.95),
                 x: size.width / 2, baseline: rowCenter - iconSide / 2 - 220, centered: true)
        write(context, "header-3840x1646.png", to: locale.outURL)
    }

    // MARK: Search results, 3840×2560: text on the left, two phones on the right.

    do {
        let size = CGSize(width: 3840, height: 2560)
        let context = makeContext(width: Int(size.width), height: Int(size.height))
        background(context, size)
        let margin = size.width * 0.08
        let left = margin + 60
        let iconSide: CGFloat = 360
        let top = size.height * 0.70
        // The right half holds the phones: the text column stops well before the
        // front phone's left edge (about x = 1840), and longer lines shrink to fit.
        let columnWidth = size.width * 0.345
        drawIcon(context, icon, in: CGRect(x: left, y: top, width: iconSide, height: iconSide))
        let titleSize: CGFloat = 250
        let titleLines = wrap(locale.name, size: titleSize, maxWidth: columnWidth)
        let titleLineHeight: CGFloat = 300
        for (index, line) in titleLines.enumerated() {
            drawLine(context, attributed(line, size: titleSize, weight: 0.4), x: left,
                     baseline: top - 300 - CGFloat(index) * titleLineHeight)
        }
        let titleBottom = top - 300 - CGFloat(titleLines.count - 1) * titleLineHeight
        let taglineBaseline = titleBottom - 260
        let taglineSize = fittingSize(locale.tagline, size: 130, weight: 0.23, maxWidth: columnWidth)
        let bulletSize = fittingSize(locale.bullets, size: 84, weight: 0, maxWidth: columnWidth)
        drawLine(context, attributed(locale.tagline[0], size: taglineSize, weight: 0.23, alpha: 0.95), x: left, baseline: taglineBaseline)
        drawLine(context, attributed(locale.tagline[1], size: taglineSize, weight: 0.23, alpha: 0.95), x: left, baseline: taglineBaseline - 170)
        drawLine(context, attributed(locale.bullets[0], size: bulletSize, weight: 0, alpha: 0.8), x: left, baseline: taglineBaseline - 400)
        drawLine(context, attributed(locale.bullets[1], size: bulletSize, weight: 0, alpha: 0.8), x: left, baseline: taglineBaseline - 520)

        let phoneHeight = size.height * 0.78
        let bottom = (size.height - phoneHeight) / 2
        drawPhone(context, loadImage(locale.shotsURL.appending(path: locale.shots.locations)),
                  centerX: size.width * 0.775, bottom: bottom - 10, height: phoneHeight, angle: -0.035)
        drawPhone(context, loadImage(locale.shotsURL.appending(path: locale.shots.items)),
                  centerX: size.width * 0.605, bottom: bottom + 10, height: phoneHeight, angle: 0.02)
        write(context, "search-3840x2560.png", to: locale.outURL)
    }
}
