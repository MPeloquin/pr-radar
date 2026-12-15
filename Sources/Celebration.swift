import Cocoa

let turquoise = NSColor(srgbRed: 0x32 / 255, green: 0xcb / 255, blue: 0xcb / 255, alpha: 1)

/// A ring and a check that draw themselves as `progress` goes from 0 to 1. Without a color, it is a template image.
func checkImage(progress: CGFloat = 1, color: NSColor? = nil) -> NSImage {
    let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
        (color ?? .black).setStroke()
        let ringEnd = min(1, progress / 0.6)
        let ring = NSBezierPath()
        ring.lineWidth = 1.6
        ring.lineCapStyle = .round
        ring.appendArc(
            withCenter: NSPoint(x: 9, y: 9), radius: 7, startAngle: -90, endAngle: -90 + 359.9 * ringEnd)
        ring.stroke()

        let t = max(0, (progress - 0.6) / 0.4)
        guard t > 0 else { return true }
        let a = NSPoint(x: 5.8, y: 9.3), b = NSPoint(x: 8.1, y: 11.6), c = NSPoint(x: 12.3, y: 6.9)
        func mix(_ p: NSPoint, _ q: NSPoint, _ k: CGFloat) -> NSPoint {
            NSPoint(x: p.x + (q.x - p.x) * k, y: p.y + (q.y - p.y) * k)
        }
        let check = NSBezierPath()
        check.lineWidth = 1.8
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        check.move(to: a)
        check.line(to: mix(a, b, min(1, t / 0.35)))
        if t > 0.35 { check.line(to: mix(b, c, (t - 0.35) / 0.65)) }
        check.stroke()
        return true
    }
    img.isTemplate = color == nil
    return img
}

/// Confetti that falls from the menu bar icon, in a window that ignores clicks and never takes the focus.
final class Confetti {
    private var panel: NSPanel?

    func burst(from anchor: NSRect) {
        guard panel == nil, NSScreen.screens.contains(where: { $0.frame.intersects(anchor) }) else { return }
        let size = NSSize(width: 520, height: 420)
        let p = NSPanel(
            contentRect: NSRect(x: anchor.midX - size.width / 2, y: anchor.minY - size.height, width: size.width, height: size.height),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let view = NSView(frame: NSRect(origin: .zero, size: size))
        view.wantsLayer = true
        let emitter = CAEmitterLayer()
        emitter.frame = view.bounds
        emitter.emitterPosition = CGPoint(x: size.width / 2, y: size.height)
        emitter.emitterSize = CGSize(width: max(16, anchor.width * 0.6), height: 1)
        emitter.emitterShape = .line
        emitter.beginTime = CACurrentMediaTime()
        emitter.emitterCells = cells()
        view.layer?.addSublayer(emitter)
        p.contentView = view
        p.orderFrontRegardless()
        panel = p

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { emitter.birthRate = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
            p.orderOut(nil)
            self?.panel = nil
        }
    }

    private func cells() -> [CAEmitterCell] {
        let colors: [NSColor] = [
            turquoise,
            NSColor(srgbRed: 1, green: 0.34, blue: 0.36, alpha: 1),
            NSColor(srgbRed: 1, green: 0.78, blue: 0.3, alpha: 1),
            NSColor(srgbRed: 0.55, green: 0.48, blue: 1, alpha: 1),
        ]
        return colors.flatMap { color in
            [NSSize(width: 7, height: 4), NSSize(width: 5, height: 5)].map { size in
                let cell = CAEmitterCell()
                cell.contents = piece(size, color)
                cell.contentsScale = 2
                cell.birthRate = 55
                cell.lifetime = 2.6
                cell.lifetimeRange = 0.5
                cell.velocity = 210
                cell.velocityRange = 130
                cell.emissionLongitude = -.pi / 2
                cell.emissionRange = .pi * 0.42
                cell.yAcceleration = -130
                cell.spin = 3
                cell.spinRange = 8
                cell.scale = 1
                cell.scaleRange = 0.4
                cell.alphaSpeed = -0.4
                return cell
            }
        }
    }

    private func piece(_ size: NSSize, _ color: NSColor) -> CGImage? {
        let w = Int(size.width * 2), h = Int(size.height * 2)
        let ctx = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.setFillColor(color.cgColor)
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        if w == h { ctx?.fillEllipse(in: rect) } else { ctx?.fill(rect) }
        return ctx?.makeImage()
    }
}
