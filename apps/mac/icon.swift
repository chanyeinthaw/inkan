// Draws an SVG as a Mac app's icon: 1024 points, with the round corners and the room around that macOS icons have.
//
//   swift icon.swift icon.svg icon.png
import AppKit

let image = NSImage(contentsOfFile: CommandLine.arguments[1])!
let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
let square = NSRect(x: 100, y: 100, width: 824, height: 824)
NSBezierPath(roundedRect: square, xRadius: 186, yRadius: 186).addClip()
image.draw(in: square)
NSGraphicsContext.current!.flushGraphics()
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
