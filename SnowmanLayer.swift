import AppKit

/// A pixel-art snowman. Every pose is drawn once on a small grid and cached, the layer only swaps pictures.
final class SnowmanLayer: CALayer {
    enum Action: Hashable, CaseIterable {
        case breathe, look, wave, hop, catchFlake, juggle, dance, sleep, walk, push
        static let pastimes: [Action] = [.look, .wave, .hop, .catchFlake, .juggle, .dance, .sleep]
        /// Frames until the animation repeats.
        var length: Int {
            switch self {
            case .breathe, .look, .catchFlake: 16
            case .sleep: 24
            case .wave, .walk, .push: 4
            case .hop, .juggle, .dance: 8
            }
        }
    }
    private struct Key: Hashable { let action: Action, frame: Int }

    /// Size of one pixel in points.
    static let pixel: CGFloat = 2.5
    private static let framesPerSecond: Float = 8
    private let topHat: Bool
    private var pictures: [Key: CGImage] = [:]
    private var shown: Key?
    private var action = Action.breathe
    private var time: Float = 0
    /// When the current pastime ends.
    private var until: Float = 2

    init(topHat: Bool) {
        self.topHat = topHat
        super.init()
        let p = Self.pixel
        bounds = CGRect(x: 0, y: 0, width: CGFloat(Self.width) * p, height: CGFloat(Self.height) * p)
        anchorPoint = CGPoint(x: 20.5 / CGFloat(Self.width), y: 0)
        magnificationFilter = .nearest
    }

    override init(layer: Any) { topHat = false; super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("not used") }

    /// `y` is the surface of the snow, counted from the bottom of the screen.
    func show(_ man: Snowman, y: CGFloat, dt: Float) {
        time += dt
        if man.isPushing || man.target != nil {
            action = man.isPushing ? .push : .walk
            until = time
        } else if time >= until {
            // Something fun, then a moment of just standing there.
            action = action == .breathe ? Action.pastimes.randomElement()! : .breathe
            until = time + (action == .breathe ? 2 : Float(max(action.length, 24)) / Self.framesPerSecond)
        }
        let key = Key(action: action, frame: Int(time * Self.framesPerSecond) % action.length)
        if key != shown {
            shown = key
            if pictures[key] == nil { pictures[key] = Self.draw(action, key.frame, topHat: topHat).image }
            contents = pictures[key]
        }
        position = CGPoint(x: (CGFloat(man.x) / Self.pixel).rounded() * Self.pixel, y: (y * 2).rounded() / 2)
        setAffineTransform(CGAffineTransform(scaleX: CGFloat(man.facing), y: 1))
    }

    // MARK: Drawing. Coordinates are pixels, origin at the top left, looking to the right.

    private static let width = 41, height = 42

    static func draw(_ action: Action, _ f: Int, topHat: Bool) -> Pixels {
        var c = Pixels(width: width, height: height, accent: topHat ? 0xE8505B : 0x2FB5A8, accentDark: topHat ? 0xB93446 : 0x1F8A86)
        /// Offset of the whole figure and of the head on top of that.
        var x = 0, y = 0, headX = 0, headY = 0
        var eyes = "open", eyeX = 0, mouth = "smile"
        /// Hands, relative to the figure. `nil` leaves the arm out.
        var left: (Int, Int)? = (11, 36), right: (Int, Int)? = (30, 30)
        var shovel = "planted"

        switch action {
        case .breathe:
            headY = f % 8 < 4 ? 0 : 1
            if f == 11 { eyes = "closed" }
        case .look:
            eyeX = f < 6 ? -3 : f < 8 ? 0 : f < 14 ? 1 : 0
            headX = f < 6 ? -1 : 0
            if f == 7 || f == 14 { eyes = "closed" }
        case .wave:
            eyes = "happy"; mouth = "open"
            left = f % 2 == 0 ? (8, 25) : (10, 23)
            headY = f / 2
        case .hop:
            y = [0, 0, -3, -5, -6, -5, -3, 0][f]
            headY = [1, 2, 0, -1, -1, 0, 0, 2][f]
            eyes = "happy"; mouth = "open"
            left = y < 0 ? (9, 27) : (10, 35)
            right = y < 0 ? (31, 27) : (30, 35)
            shovel = "stuck"
        case .catchFlake:
            // A flake floats down, he catches it with his tongue.
            eyes = f < 11 ? "up" : "happy"
            mouth = f < 11 ? "tongue" : "smile"
            headY = f > 10 && f % 2 == 1 ? 1 : 0
        case .juggle:
            left = nil
            right = nil
            shovel = "stuck"
            eyes = "up"
        case .dance:
            x = [0, 1, 1, 0, 0, -1, -1, 0][f]
            headX = x
            headY = f % 2
            eyes = "happy"
            left = f < 4 ? (9, 28) : (10, 35)
            right = f < 4 ? (30, 35) : (31, 28)
            shovel = "stuck"
        case .sleep:
            eyes = "closed"; mouth = "none"
            headY = f % 12 < 6 ? 1 : 2
            headX = 1
        case .walk:
            y = f % 2 == 0 ? 0 : -1
            headX = [0, 1, 0, -1][f]
            left = (13, 35)
            right = (28, 34)
            shovel = "shoulder"
        case .push:
            x = f < 2 ? 0 : 1
            headX = 2
            headY = f % 2 == 0 ? 1 : 2
            eyes = "effort"
            left = nil
            right = nil
            shovel = "push"
        }

        if shovel == "shoulder" {
            c.line(28, 34 + y, 10, 20 + y, "B")
            c.stamp(["..mMM", ".mMMM", "mMMMm", "MMMm.", ".Mm.."], 7, 16 + y)
        }
        if shovel == "planted" || shovel == "stuck" {
            let at = shovel == "stuck" ? 35 : 31
            c.line(at, 24, at, 36, "B"); c.stamp(["BBB"], at - 1, 23)
            c.stamp(["mMMMm", "mMMMm", "mMMMm", ".mMm."], at - 2, 37)
        }

        c.stamp(body, 13 + x, 32 + y)
        if action == .push {
            c.line(25 + x, 32, 32 + x, 38, "B")
            c.stamp(["mM", "mM", "mM", "mM", "mM", "MM"], 32 + x, 36)
            c.mitten(25 + x, 31); c.mitten(28 + x, 34)
        }
        if let left { c.line(14 + x, 35 + y, left.0 + x, left.1 + y, "B"); c.mitten(left.0 + x - 1, left.1 + y - 1) }

        let hx = 14 + x + headX, hy = 23 + y + headY
        c.stamp(head, hx, hy)
        face(&c, hx, hy, eyes, eyeX, mouth)
        if topHat {
            c.stamp(["..HHHHHHH..", "..HhHHHHH..", "..HhHHHHH..", "..RRRRRRR..", "HHHHHHHHHHH"], hx + 1, hy - 3)
        } else {
            c.stamp(["....WWW....", "....WWL....", "...RRRRR...", ".RRRRRRRRR.", ".RDRRDRRDR.", "WWWWWWWWWWW", "LWLLWLLWLLW"], hx + 1, hy - 4)
        }
        // The scarf hides the neck, its end flutters.
        c.stamp(["RRRRRRRRRR", "DRRRDRRRDD"], 16 + x + headX / 2, 32 + y + max(0, headY - 1))
        let flutter = action == .walk || action == .push ? (f % 2 == 0 ? 2 : 3) : action == .breathe || action == .sleep ? 0 : f / 2 % 2
        c.stamp(["RR", "RD", "RR", "DR"], 16 + x - flutter, 34 + y + max(0, headY - 1) - (flutter > 1 ? 1 : 0))

        if let right { c.line(26 + x, 35 + y, right.0 + x, right.1 + y, "B"); c.mitten(right.0 + x - 1, right.1 + y - 1) }

        switch action {
        case .catchFlake where f < 11:
            c.stamp([".W.", "WWW", ".W."], hx + 7 + (f / 2 % 2), hy - 21 + f * 14 / 5)
        case .juggle:
            // Two snowballs, one always in the air.
            let up = f < 4
            c.line(14, 35, 10, up ? 30 : 32, "B"); c.mitten(9, up ? 29 : 31)
            c.line(26, 35, 30, up ? 32 : 30, "B"); c.mitten(29, up ? 31 : 29)
            for k in 0..<2 {
                let t = (f + k * 4) % 8
                c.stamp([".WW.", "WWWL", "WWLS", ".LS."], [8, 11, 16, 21, 26, 29, 29, 18][t], [26, 18, 12, 10, 12, 18, 27, 5][t] + (t == 7 ? 4 : 0))
            }
        case .sleep:
            let t = f % 12
            c.stamp(["WWW", ".W.", "WWW"], hx + 13 + t / 4, hy - t)
            if t > 5 { c.stamp(["WW", "WW"], hx + 12, hy + 6 - t) }
        case .push:
            if f % 2 == 0 { c.stamp(["C", "C"], hx + 1, hy + 2) }   // sweat
        default: break
        }
        return c
    }

    private static let head = [
        "....OOOOO....",
        "..OOWWWWWOO..",
        ".OWWWWWWWWWO.",
        "OWWWWWWWWWWWO",
        "OWWWWWWWWWWWO",
        "OWWWWWWWWWWWO",
        "OLWWWWWWWWWWO",
        "OLWWWWWWWWWWO",
        ".OLLWWWWWWWO.",
        "..OOLLLLLOO..",
        "....WWWWW....",
    ]
    private static let body = [
        "....OOOOOOO....",
        "..OOWWWWWWWOO..",
        ".OWWWWWWWWWWWO.",
        "OLWWWWWWWWWWWWO",
        "OLWWWWWWWEWWWWO",
        "OLLWWWWWWWWWWWO",
        "OSLLWWWWWEWWWLO",
        ".OSLLLWWWWWLLO.",
        "..OOSSLLLLLOO..",
        "....OOOOOOO....",
    ]

    private static func face(_ c: inout Pixels, _ x: Int, _ y: Int, _ eyes: String, _ eyeX: Int, _ mouth: String) {
        for eye in [5, 10] {
            let ex = x + eye + eyeX - 1
            switch eyes {
            case "open": c.stamp(["eE", "EE", "EE"], ex, y + 3)
            case "up": c.stamp(["Ee", "EE"], ex, y + 2)
            case "closed": c.stamp(["EE"], ex, y + 5)
            case "happy": c.stamp([".E.", "E.E"], ex - (eye == 5 ? 1 : 0), y + 4)
            default: c.stamp(eye == 5 ? ["E.", ".E", "E."] : [".E", "E.", ".E"], ex, y + 3)
            }
        }
        c.stamp(["PP"], x + 2 + max(-1, eyeX), y + 6)
        c.stamp(["P"], x + 11, y + 6)
        c.stamp(["NNN", ".n."], x + 7 + eyeX, y + 5)
        switch mouth {
        case "smile": c.stamp(["E..E", ".EE."], x + 6 + eyeX, y + 7)
        case "open": c.stamp(["EEE", ".T."], x + 7, y + 7)
        case "tongue": c.stamp(["EEE", "ETE", ".T."], x + 7, y + 7)
        default: break
        }
    }
}

/// A small canvas with a fixed palette.
struct Pixels {
    let width: Int, height: Int
    private var data: [UInt32]
    private var palette: [Character: UInt32] = [
        "O": 0x6B83B5, "W": 0xFFFFFF, "L": 0xDCE9FA, "S": 0xB5CCEB,   // outline, snow, two shades
        "E": 0x2B2D42, "e": 0xFFFFFF, "P": 0xFFB0C0, "T": 0xFF7D92, "C": 0x7FD0FF,   // eyes, blush, tongue, sweat
        "N": 0xFF9A3C, "n": 0xE57A1F, "H": 0x34364E, "h": 0x5A5E80,   // nose, hat
        "B": 0x8A5A3B, "M": 0xAAB6C8, "m": 0x76839B,   // wood, metal
    ]

    init(width: Int, height: Int, accent: UInt32, accentDark: UInt32) {
        self.width = width; self.height = height
        data = Array(repeating: 0, count: width * height)
        palette["R"] = accent; palette["D"] = accentDark
    }

    mutating func dot(_ x: Int, _ y: Int, _ color: Character) {
        guard x >= 0, y >= 0, x < width, y < height, let rgb = palette[color] else { return }
        data[y * width + x] = 0xFF000000 | rgb
    }

    mutating func stamp(_ rows: [String], _ x: Int, _ y: Int) {
        for (j, row) in rows.enumerated() { for (i, color) in row.enumerated() { dot(x + i, y + j, color) } }
    }

    mutating func line(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ color: Character) {
        let n = max(abs(x1 - x0), abs(y1 - y0), 1)
        for k in 0...n { dot(x0 + (x1 - x0) * k / n, y0 + (y1 - y0) * k / n, color) }
    }

    mutating func mitten(_ x: Int, _ y: Int) { stamp(["RRR", "RRR", "DRD"], x, y) }

    var image: CGImage {
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let bytes = data.withUnsafeBytes { Data($0) }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: info), provider: CGDataProvider(data: bytes as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
}
