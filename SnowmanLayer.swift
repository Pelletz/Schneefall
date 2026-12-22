import AppKit

/// Draws one snowman. Layers instead of Metal, so the small figures stay sharp on Retina screens.
final class SnowmanLayer: CALayer {
    private let shovel = CALayer(), load = CALayer()
    private static let box = CGSize(width: 48, height: 58)

    init(scarf: NSColor, topHat: Bool) {
        super.init()
        bounds = CGRect(origin: .zero, size: Self.box)
        anchorPoint = CGPoint(x: 0.5, y: 0)
        contents = Self.image(Self.box) { Self.body($0, scarf: scarf, topHat: topHat) }

        // The shovel turns around the hand.
        let size = CGSize(width: 40, height: 40)
        shovel.bounds = CGRect(origin: .zero, size: size)
        shovel.anchorPoint = CGPoint(x: 0.3, y: 0.75)
        shovel.position = CGPoint(x: 33, y: 24)
        shovel.contents = Self.image(size) { c in
            c.setLineCap(.round)
            c.setStrokeColor(NSColor(red: 0.55, green: 0.36, blue: 0.2, alpha: 1).cgColor)
            c.setLineWidth(2)
            c.move(to: CGPoint(x: 7, y: 36)); c.addLine(to: CGPoint(x: 26, y: 14)); c.strokePath()
            c.setFillColor(NSColor(red: 0.36, green: 0.45, blue: 0.56, alpha: 1).cgColor)
            c.move(to: CGPoint(x: 22, y: 12)); c.addLine(to: CGPoint(x: 29, y: 18))
            c.addLine(to: CGPoint(x: 37, y: 9)); c.addLine(to: CGPoint(x: 31, y: 4)); c.closePath(); c.fillPath()
        }
        load.frame = CGRect(x: 25, y: 7, width: 13, height: 10)
        load.contents = Self.image(load.bounds.size) { Self.ball($0, CGPoint(x: 6.5, y: 4), 4.5) }
        shovel.addSublayer(load)
        addSublayer(shovel)
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("not used") }

    /// `y` is the surface of the snow, counted from the bottom of the screen.
    func show(_ man: Snowman, y: CGFloat) {
        let phase = CGFloat(man.phase)
        func ease(_ from: CGFloat, _ to: CGFloat) -> CGFloat {
            let t = max(0, min(1, (phase - from) / (to - from)))
            return t * t * (3 - 2 * t)
        }
        let swing = ease(0.4, 0.65) - ease(0.78, 1)
        let walk = man.target != nil ? sin(CGFloat(man.x) / 5) : 0
        let lean = !man.isShovelling ? walk * 0.07 : -0.13 * ease(0, 0.3) + 0.2 * ease(0.4, 0.65) - 0.07 * ease(0.78, 1)
        position = CGPoint(x: CGFloat(man.x), y: y + abs(walk) * 2)
        setAffineTransform(CGAffineTransform(scaleX: CGFloat(man.facing), y: 1).rotated(by: lean))
        shovel.setAffineTransform(CGAffineTransform(rotationAngle: !man.isShovelling ? 1.1 : swing * 2.1))
        shovel.position.x = 33 + (!man.isShovelling ? 0 : 4 * (ease(0, 0.35) - ease(0.4, 0.6)))
        load.opacity = man.isShovelling && phase > 0.2 && phase < CGFloat(Snowman.throwPhase) ? 1 : 0
    }

    private static func body(_ c: CGContext, scarf: NSColor, topHat: Bool) {
        ball(c, CGPoint(x: 24, y: 12), 12)
        ball(c, CGPoint(x: 24, y: 27), 9)
        c.setLineCap(.round)
        c.setStrokeColor(NSColor(red: 0.42, green: 0.28, blue: 0.17, alpha: 1).cgColor)
        c.setLineWidth(1.6)
        c.move(to: CGPoint(x: 26, y: 29)); c.addLine(to: CGPoint(x: 33, y: 24)); c.strokePath()
        ball(c, CGPoint(x: 24, y: 40), 7.5)

        c.setFillColor(scarf.cgColor)
        c.addPath(CGPath(roundedRect: CGRect(x: 17, y: 32, width: 14, height: 4), cornerWidth: 2, cornerHeight: 2, transform: nil))
        c.addPath(CGPath(roundedRect: CGRect(x: 17.5, y: 24, width: 3.6, height: 10), cornerWidth: 1.4, cornerHeight: 1.4, transform: nil))
        c.fillPath()

        c.setFillColor(NSColor(white: 0.13, alpha: 1).cgColor)
        for (x, y, r) in [(24.5, 42, 1.1), (29, 42, 1.1), (29, 29, 0.9), (30, 14, 1.0), (29.5, 19, 1.0)] as [(CGFloat, CGFloat, CGFloat)] {
            c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }
        c.setFillColor(NSColor.systemOrange.cgColor)
        c.move(to: CGPoint(x: 27.5, y: 41)); c.addLine(to: CGPoint(x: 37, y: 38.5)); c.addLine(to: CGPoint(x: 27.5, y: 37.8))
        c.closePath(); c.fillPath()

        if topHat {
            c.setFillColor(NSColor(white: 0.16, alpha: 1).cgColor)
            c.fill([CGRect(x: 15, y: 45, width: 18, height: 2), CGRect(x: 18, y: 46, width: 12, height: 10)])
            c.setFillColor(scarf.cgColor)
            c.fill(CGRect(x: 18, y: 47, width: 12, height: 2.2))
        } else {
            c.setFillColor(scarf.cgColor)
            c.addArc(center: CGPoint(x: 24, y: 44), radius: 7.4, startAngle: 0, endAngle: .pi, clockwise: false)
            c.fillPath()
            c.setFillColor(NSColor.white.cgColor)
            c.addPath(CGPath(roundedRect: CGRect(x: 16, y: 43, width: 16, height: 3), cornerWidth: 1.5, cornerHeight: 1.5, transform: nil))
            c.fillPath()
            c.fillEllipse(in: CGRect(x: 21.5, y: 50, width: 5, height: 5))
        }
    }

    private static func ball(_ c: CGContext, _ center: CGPoint, _ r: CGFloat) {
        c.saveGState()
        c.addEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)); c.clip()
        let colors = [NSColor.white.cgColor, NSColor(red: 0.93, green: 0.96, blue: 1, alpha: 1).cgColor, NSColor(red: 0.62, green: 0.74, blue: 0.9, alpha: 1).cgColor]
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.5, 1])!
        c.drawRadialGradient(gradient, startCenter: CGPoint(x: center.x - r * 0.3, y: center.y + r * 0.35), startRadius: 0,
                             endCenter: center, endRadius: r * 1.12, options: .drawsAfterEndLocation)
        c.restoreGState()
    }

    private static func image(_ size: CGSize, draw: (CGContext) -> Void) -> CGImage {
        let scale: CGFloat = 3
        let c = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.scaleBy(x: scale, y: scale)
        draw(c)
        return c.makeImage()!
    }
}
