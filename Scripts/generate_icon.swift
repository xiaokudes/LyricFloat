import AppKit
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: generate_icon <output.png>\n", stderr)
    exit(2)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let size = NSSize(width: 1024, height: 1024)
let image = NSImage(size: size)

image.lockFocus()
guard let context = NSGraphicsContext.current?.cgContext else {
    fputs("Unable to create graphics context\n", stderr)
    exit(3)
}

context.setAllowsAntialiasing(true)
context.setShouldAntialias(true)

let outerRect = NSRect(x: 42, y: 42, width: 940, height: 940)
let outerPath = NSBezierPath(roundedRect: outerRect, xRadius: 228, yRadius: 228)
let gradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.28, green: 0.34, blue: 0.98, alpha: 1),
    NSColor(calibratedRed: 0.57, green: 0.26, blue: 0.93, alpha: 1),
    NSColor(calibratedRed: 0.95, green: 0.29, blue: 0.58, alpha: 1)
])!
gradient.draw(in: outerPath, angle: -45)

NSColor.white.withAlphaComponent(0.18).setStroke()
outerPath.lineWidth = 10
outerPath.stroke()

let glow = NSBezierPath(ovalIn: NSRect(x: 180, y: 510, width: 690, height: 390))
NSColor.white.withAlphaComponent(0.08).setFill()
glow.fill()

NSColor.white.setFill()

let beam = NSBezierPath(roundedRect: NSRect(x: 414, y: 644, width: 365, height: 72), xRadius: 34, yRadius: 34)
beam.transform(using: AffineTransform(rotationByDegrees: 9))
beam.fill()

let leftStem = NSBezierPath(roundedRect: NSRect(x: 407, y: 350, width: 70, height: 340), xRadius: 32, yRadius: 32)
leftStem.fill()

let rightStem = NSBezierPath(roundedRect: NSRect(x: 711, y: 420, width: 70, height: 280), xRadius: 32, yRadius: 32)
rightStem.fill()

let leftNote = NSBezierPath(ovalIn: NSRect(x: 282, y: 282, width: 210, height: 156))
leftNote.transform(using: AffineTransform(rotationByDegrees: -12))
leftNote.fill()

let rightNote = NSBezierPath(ovalIn: NSRect(x: 584, y: 350, width: 210, height: 156))
rightNote.transform(using: AffineTransform(rotationByDegrees: -12))
rightNote.fill()

image.unlockFocus()

guard
    let tiff = image.tiffRepresentation,
    let bitmap = NSBitmapImageRep(data: tiff),
    let png = bitmap.representation(using: .png, properties: [:])
else {
    fputs("Unable to encode icon\n", stderr)
    exit(4)
}

try png.write(to: outputURL, options: .atomic)
