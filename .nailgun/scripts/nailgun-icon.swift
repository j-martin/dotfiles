#!/usr/bin/env swift
// Draws Nailgun's app icon, the menu bar's bolt on a rounded square, and writes it as an .icns file with `iconutil`;
// with `--ios`, the iOS app's icon instead: the bolt on a full square, an opaque 1024 pixels PNG, iOS rounding it.
// Usage: scripts/nailgun-icon.swift <out.icns> | scripts/nailgun-icon.swift --ios <out.png>
import AppKit

let sizes = [16, 32, 128, 256, 512]

/// Draws the icon on a `size` points square canvas, following the macOS grid: the rounded square takes 80% of it.
func draw(size: CGFloat) -> NSImage {
  return NSImage(size: NSSize(width: size, height: size), flipped: false) { canvas in
    let inset = canvas.width * 0.1
    let body = canvas.insetBy(dx: inset, dy: inset)
    let shape = NSBezierPath(roundedRect: body, xRadius: body.width * 0.225, yRadius: body.width * 0.225)
    NSGraphicsContext.current?.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.shadowOffset = NSSize(width: 0, height: -canvas.width * 0.01)
    shadow.shadowBlurRadius = canvas.width * 0.02
    shadow.set()
    NSColor.black.setFill()
    shape.fill()
    NSGraphicsContext.current?.restoreGraphicsState()
    return drawBolt(in: body, shape: shape)
  }
}

/// Draws the iOS icon on a `size` points square canvas: the bolt on the whole square, which iOS rounds itself.
func drawIOS(size: CGFloat) -> NSImage {
  return NSImage(size: NSSize(width: size, height: size), flipped: false) { canvas in
    let inset = canvas.width * 0.1
    return drawBolt(in: canvas.insetBy(dx: inset, dy: inset), shape: NSBezierPath(rect: canvas))
  }
}

/// Fills `shape` with the icon's gradient and draws the bolt centered on `body`.
func drawBolt(in body: NSRect, shape: NSBezierPath) -> Bool {
  NSGradient(
    starting: NSColor(calibratedRed: 0.17, green: 0.19, blue: 0.29, alpha: 1),
    ending: NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.12, alpha: 1))?
    .draw(in: shape, angle: -90)
  let configuration = NSImage.SymbolConfiguration(pointSize: body.height * 0.55, weight: .semibold)
    .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor(calibratedRed: 1, green: 0.8, blue: 0.2, alpha: 1)]))
  guard let bolt = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: nil)?
    .withSymbolConfiguration(configuration)
  else {
    return false
  }
  let boltSize = bolt.size
  bolt.draw(
    in: NSRect(
      x: body.midX - boltSize.width / 2, y: body.midY - boltSize.height / 2, width: boltSize.width,
      height: boltSize.height))
  return true
}

/// Writes `image` rendered at `pixels` pixels square as a PNG at `path`, without an alpha channel when `opaque`, as the
/// App Store wants an iOS icon.
func writePNG(_ image: NSImage, pixels: Int, to path: String, opaque: Bool = false) throws {
  guard
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
  else {
    throw CocoaError(.fileWriteUnknown)
  }
  bitmap.size = NSSize(width: pixels, height: pixels)
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
  image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
  NSGraphicsContext.restoreGraphicsState()
  guard let png = (opaque ? try flattened(bitmap) : bitmap).representation(using: .png, properties: [:]) else {
    throw CocoaError(.fileWriteUnknown)
  }
  try png.write(to: URL(fileURLWithPath: path))
}

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--ios" {
  try writePNG(drawIOS(size: 1024), pixels: 1024, to: CommandLine.arguments[2], opaque: true)
  exit(0)
}
/// Returns `bitmap` without its alpha channel: AppKit draws only into a bitmap that has one.
func flattened(_ bitmap: NSBitmapImageRep) throws -> NSBitmapImageRep {
  guard let image = bitmap.cgImage,
    let context = CGContext(
      data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
  else {
    throw CocoaError(.fileWriteUnknown)
  }
  context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
  guard let opaque = context.makeImage() else {
    throw CocoaError(.fileWriteUnknown)
  }
  return NSBitmapImageRep(cgImage: opaque)
}

guard CommandLine.arguments.count == 2 else {
  FileHandle.standardError.write(Data("Usage: nailgun-icon.swift <out.icns> | nailgun-icon.swift --ios <out.png>\n".utf8))
  exit(2)
}
let output = CommandLine.arguments[1]
let iconset = NSTemporaryDirectory() + "nailgun-\(UUID().uuidString).iconset"
try FileManager.default.createDirectory(atPath: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(atPath: iconset) }
for size in sizes {
  try writePNG(draw(size: CGFloat(size)), pixels: size, to: "\(iconset)/icon_\(size)x\(size).png")
  try writePNG(draw(size: CGFloat(size)), pixels: size * 2, to: "\(iconset)/icon_\(size)x\(size)@2x.png")
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["--convert", "icns", "--output", output, iconset]
try iconutil.run()
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
