import Cocoa
let out = CommandLine.arguments[1]
let size = 1024.0
let img = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
  let bg = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 190, yRadius: 190)
  NSColor(srgbRed: 0x12/255, green: 0x14/255, blue: 0x18/255, alpha: 1).setFill(); bg.fill()
  let s = 15.0, ox = 242.0, oy = 242.0
  let p = NSBezierPath(); p.lineWidth = 48; p.lineCapStyle = .round
  func pt(_ x: Double, _ y: Double) -> NSPoint { NSPoint(x: ox + x * s, y: oy + y * s) }
  for (x, y) in [(10.0, 8.0), (10.0, 28.0), (26.0, 28.0)] { p.appendOval(in: NSRect(x: ox + (x - 4) * s, y: oy + (y - 4) * s, width: 8 * s, height: 8 * s)) }
  p.move(to: pt(10, 12)); p.line(to: pt(10, 24))
  p.move(to: pt(26, 24)); p.line(to: pt(26, 14)); p.curve(to: pt(20, 8), controlPoint1: pt(26, 10), controlPoint2: pt(24, 8)); p.line(to: pt(16, 8))
  NSColor(srgbRed: 0x32/255, green: 0xcb/255, blue: 0xcb/255, alpha: 1).setStroke(); p.stroke()
  return true
}
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
img.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
