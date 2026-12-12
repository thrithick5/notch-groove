import AppKit

// Draws Needle's icon: a record on a dark, softly lit square.
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Needle-1024.png"
let side: CGFloat = 1024
let image = NSImage(size: NSSize(width: side, height: side))
image.lockFocus()

let rect = NSRect(x: 0, y: 0, width: side, height: side)
let plate = NSBezierPath(roundedRect: rect.insetBy(dx: side * 0.06, dy: side * 0.06),
                         xRadius: side * 0.22, yRadius: side * 0.22)

NSGradient(colors: [NSColor(calibratedRed: 0.16, green: 0.13, blue: 0.26, alpha: 1),
                    NSColor(calibratedRed: 0.05, green: 0.05, blue: 0.09, alpha: 1)])?
    .draw(in: plate, angle: -60)

// A glow behind the record.
NSGraphicsContext.saveGraphicsState()
let glow = NSShadow()
glow.shadowColor = NSColor(calibratedRed: 0.62, green: 0.45, blue: 1.0, alpha: 0.85)
glow.shadowBlurRadius = side * 0.09
glow.set()
let platter = NSBezierPath(ovalIn: NSRect(x: side * 0.19, y: side * 0.19, width: side * 0.62, height: side * 0.62))
NSColor(calibratedWhite: 0.04, alpha: 1).setFill()
platter.fill()
NSGraphicsContext.restoreGraphicsState()

// Vinyl.
let vinyl = NSBezierPath(ovalIn: NSRect(x: side * 0.19, y: side * 0.19, width: side * 0.62, height: side * 0.62))
NSGradient(colors: [NSColor(calibratedWhite: 0.20, alpha: 1), NSColor(calibratedWhite: 0.03, alpha: 1)])?
    .draw(in: vinyl, relativeCenterPosition: NSPoint(x: -0.3, y: 0.35))

// Grooves.
for i in 0..<22 {
    let inset = side * 0.055 + CGFloat(i) * side * 0.0115
    let groove = NSBezierPath(ovalIn: NSRect(x: side * 0.19 + inset, y: side * 0.19 + inset,
                                             width: side * 0.62 - inset * 2,
                                             height: side * 0.62 - inset * 2))
    NSColor(calibratedWhite: 1, alpha: i % 2 == 0 ? 0.055 : 0.025).setStroke()
    groove.lineWidth = side * 0.0035
    groove.stroke()
}

// A sheen across the record.
NSGraphicsContext.saveGraphicsState()
vinyl.addClip()
let sheen = NSGradient(colors: [NSColor(calibratedWhite: 1, alpha: 0.16),
                                NSColor(calibratedWhite: 1, alpha: 0)])!
sheen.draw(in: NSBezierPath(ovalIn: NSRect(x: side * 0.10, y: side * 0.44,
                                           width: side * 0.8, height: side * 0.42)),
           angle: 20)
NSGraphicsContext.restoreGraphicsState()

// Label.
let labelRect = NSRect(x: side * 0.40, y: side * 0.40, width: side * 0.20, height: side * 0.20)
let label = NSBezierPath(ovalIn: labelRect)
NSGradient(colors: [NSColor(calibratedRed: 1.0, green: 0.42, blue: 0.42, alpha: 1),
                    NSColor(calibratedRed: 0.55, green: 0.32, blue: 0.95, alpha: 1)])?
    .draw(in: label, angle: -45)

// Spindle.
let spindle = NSBezierPath(ovalIn: NSRect(x: side * 0.485, y: side * 0.485, width: side * 0.03, height: side * 0.03))
NSColor(calibratedWhite: 0.05, alpha: 1).setFill()
spindle.fill()

// Tonearm.
let arm = NSBezierPath()
arm.move(to: NSPoint(x: side * 0.80, y: side * 0.80))
arm.line(to: NSPoint(x: side * 0.67, y: side * 0.66))
arm.lineWidth = side * 0.018
arm.lineCapStyle = .round
NSColor(calibratedWhite: 0.86, alpha: 1).setStroke()
arm.stroke()

let pivot = NSBezierPath(ovalIn: NSRect(x: side * 0.775, y: side * 0.775, width: side * 0.06, height: side * 0.06))
NSGradient(colors: [NSColor(calibratedWhite: 0.92, alpha: 1), NSColor(calibratedWhite: 0.45, alpha: 1)])?
    .draw(in: pivot, angle: -60)

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("icon render failed\n".data(using: .utf8)!)
    exit(1)
}
try png.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
