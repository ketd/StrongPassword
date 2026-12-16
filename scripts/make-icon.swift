import AppKit
import Foundation

guard CommandLine.arguments.count == 3 else {
    FileHandle.standardError.write(Data("usage: make-icon.swift <artwork.png> <output.png>\n".utf8))
    exit(64)
}

let artwork = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])
let side = 1024

// A fixed pixel canvas keeps the 512 pt @2x representation independent of display scale.
guard let source = CGImageSourceCreateWithURL(artwork as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
      let space = CGColorSpace(name: CGColorSpace.sRGB),
      let canvas = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                             bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
else {
    FileHandle.standardError.write(Data("Cannot load app icon artwork or create the canvas.\n".utf8))
    exit(65)
}

// Use the housing bounds in the original artwork, excluding its transparent border.
let housing = CGRect(x: 75, y: 72, width: 1101, height: 1110)
guard image.width == 1254, image.height == 1254, let face = image.cropping(to: housing) else {
    FileHandle.standardError.write(Data("Check the housing bounds for the supplied icon artwork.\n".utf8))
    exit(65)
}

// The .icns format includes the transparent margins and a subtle contact shadow.
let frame = CGRect(x: 100, y: 100, width: 824, height: 824)
let outline = CGPath(roundedRect: frame, cornerWidth: 234, cornerHeight: 234, transform: nil)
canvas.saveGState()
canvas.setShadow(offset: CGSize(width: 0, height: -12), blur: 20, color: CGColor(gray: 0, alpha: 0.23))
canvas.addPath(outline)
canvas.setFillColor(CGColor(gray: 0.84, alpha: 1))
canvas.fillPath()
canvas.restoreGState()

canvas.addPath(outline)
canvas.clip()
canvas.interpolationQuality = .high
canvas.draw(face, in: frame)

guard let icon = canvas.makeImage(),
      let png = NSBitmapImageRep(cgImage: icon).representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("Cannot encode the app icon.\n".utf8))
    exit(65)
}
try png.write(to: output, options: .atomic)
