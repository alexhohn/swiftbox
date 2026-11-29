#!/usr/bin/env swift
// Draws the SwiftBox app icon (1024×1024) with Core Graphics: a stylized white
// house on the teal brand color #0F766E. Writes the light, dark and tinted
// variants used by the iOS 18+ asset catalog (iOS 17 uses the light one).
//
// Usage: swift scripts/make-icon.swift SwiftBox/Resources/Assets.xcassets/AppIcon.appiconset

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let teal = CGColor(srgbRed: 0x0F / 255, green: 0x76 / 255, blue: 0x6E / 255, alpha: 1)
let tealLight = CGColor(srgbRed: 0x14 / 255, green: 0x9A / 255, blue: 0x8F / 255, alpha: 1)
let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

enum Variant: String, CaseIterable {
    case light = "AppIcon.png"
    case dark = "AppIcon-dark.png"
    case tinted = "AppIcon-tinted.png"
}

/// House outline: roof with a chimney, walls and a door, in a 1024 grid.
func housePath() -> (body: [CGPath], door: CGPath) {
    let roof = CGMutablePath()
    let roofTop = CGPoint(x: 512, y: 800)     // y grows upward in CG
    let eaveLeft = CGPoint(x: 212, y: 520)
    let eaveRight = CGPoint(x: 812, y: 520)
    // Roof (triangle with rounded feel through a thick join) + chimney.
    roof.move(to: eaveLeft)
    roof.addLine(to: roofTop)
    roof.addLine(to: CGPoint(x: 660, y: 662))
    roof.addLine(to: CGPoint(x: 660, y: 760))
    roof.addLine(to: CGPoint(x: 730, y: 760))
    roof.addLine(to: CGPoint(x: 730, y: 597))
    roof.addLine(to: eaveRight)
    roof.closeSubpath()
    // Walls, filled separately so the overlap with the roof stays solid.
    let walls = CGPath(roundedRect: CGRect(x: 292, y: 232, width: 440, height: 318), cornerWidth: 28, cornerHeight: 28, transform: nil)
    let body = [roof as CGPath, walls]
    let door = CGPath(roundedRect: CGRect(x: 462, y: 232, width: 100, height: 160), cornerWidth: 20, cornerHeight: 20, transform: nil)
    return (body, door)
}

func render(_ variant: Variant) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    // The App Store rejects a main icon with an alpha channel: the light
    // and tinted icons are opaque; only the dark one keeps transparency.
    let alpha: CGImageAlphaInfo = variant == .dark ? .premultipliedLast : .noneSkipLast
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: alpha.rawValue)!
    let full = CGRect(x: 0, y: 0, width: size, height: size)
    let (body, door) = housePath()

    switch variant {
    case .light:
        // Teal gradient background, white house, teal door.
        let gradient = CGGradient(colorsSpace: space, colors: [tealLight, teal] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: CGFloat(size)), end: CGPoint(x: 0, y: 0), options: [])
        ctx.setFillColor(white)
        for part in body { ctx.addPath(part); ctx.fillPath() }
        ctx.setFillColor(teal)
        ctx.addPath(door); ctx.fillPath()
    case .dark:
        // iOS dark icons: transparent background (the system adds a dark
        // one), glyph in the brand color.
        ctx.clear(full)
        ctx.setFillColor(tealLight)
        for part in body { ctx.addPath(part); ctx.fillPath() }
        ctx.setBlendMode(.clear)
        ctx.addPath(door); ctx.fillPath()
    case .tinted:
        // iOS tinted icons: grayscale glyph on black; the system applies the tint.
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.fill(full)
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        for part in body { ctx.addPath(part); ctx.fillPath() }
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.addPath(door); ctx.fillPath()
    }
    return ctx.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
}

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "AppIcon.appiconset", isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for variant in Variant.allCases {
    try writePNG(render(variant), to: output.appendingPathComponent(variant.rawValue))
}

let contents = """
{
  "images" : [
    { "filename" : "AppIcon.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ],
      "filename" : "AppIcon-dark.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "tinted" } ],
      "filename" : "AppIcon-tinted.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}

"""
try contents.write(to: output.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
print("Wrote \(Variant.allCases.count) icons to \(output.path)")
