#!/usr/bin/env swift
// App Store screenshots with a black Dynamic Island but square corners:
// App Store Connect rounds the corners itself, so the black corners of
// `simctl io screenshot --mask=black` show in its preview.
//
// Takes two captures of the same screen, one plain and one with
// `--mask=black`, and copies into the plain one only the top-centre band of
// the masked one (middle third of the width, top 6 % of the height), where
// the island is. Corners come from the plain capture. Output: opaque sRGB PNG.
//
// Usage: swift scripts/island-only.swift plain.png masked.png output.png

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let arguments = CommandLine.arguments
guard arguments.count == 4 else {
    FileHandle.standardError.write(Data("usage: island-only.swift plain.png masked.png output.png\n".utf8))
    exit(64)
}

func load(_ path: String) -> CGImage {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        fatalError("Cannot read \(path)")
    }
    return image
}

let plain = load(arguments[1])
let masked = load(arguments[2])
guard plain.width == masked.width, plain.height == masked.height else {
    fatalError("Sizes differ: \(plain.width)×\(plain.height) vs \(masked.width)×\(masked.height)")
}
let width = plain.width, height = plain.height

// Opaque context: no alpha channel in the PNG.
guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
    fatalError("Cannot create context")
}
let full = CGRect(x: 0, y: 0, width: width, height: height)
context.draw(plain, in: full)

// Island band, in image pixels from the top; CG's origin is bottom-left.
let bandWidth = width / 3
let bandHeight = Int((Double(height) * 0.06).rounded())
let band = CGRect(x: (width - bandWidth) / 2, y: 0, width: bandWidth, height: bandHeight)
guard let islandPart = masked.cropping(to: band) else { fatalError("Cannot crop") }
context.draw(islandPart, in: CGRect(x: band.minX, y: CGFloat(height - bandHeight), width: band.width, height: band.height))

guard let output = context.makeImage(),
      let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: arguments[3]) as CFURL,
                                                        UTType.png.identifier as CFString, 1, nil) else {
    fatalError("Cannot write \(arguments[3])")
}
CGImageDestinationAddImage(destination, output, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("Cannot write \(arguments[3])") }
print("\(arguments[3]): \(width)×\(height), island band \(bandWidth)×\(bandHeight) px")
