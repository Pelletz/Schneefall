import AppKit

/// A pixel-art snowman. Every picture is drawn once on a small grid and cached, the layer only swaps them.
final class SnowmanLayer: CALayer {
    /// Size of one pixel in points.
    static let pixel: CGFloat = 2.5
    private struct Key: Hashable { let pose: Pose, frame, cut: Int }

    private let look: Int
    /// Ladder or rope, behind the snowman.
    private let prop = CALayer()
    private var pictures: [Key: CGImage] = [:]
    private var shown: Key?, shownProp: Snowman.Prop?

    init(style: Int, in parent: CALayer) {
        look = style
        super.init()
        bounds = CGRect(x: 0, y: 0, width: CGFloat(Pixels.width) * Self.pixel, height: CGFloat(Pixels.height) * Self.pixel)
        anchorPoint = CGPoint(x: (CGFloat(Pixels.left) + 20.5) / CGFloat(Pixels.width), y: 0)
        magnificationFilter = .nearest
        prop.magnificationFilter = .nearest
        prop.anchorPoint = CGPoint(x: 0.5, y: 0)
        parent.insertSublayer(prop, at: 0)
        parent.addSublayer(self)
    }

    override init(layer: Any) { look = 0; super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("not used") }

    func remove() { prop.removeFromSuperlayer(); removeFromSuperlayer() }

    func show(_ man: Snowman) {
        let count = Int(man.poseTime * Pose.framesPerSecond), p = Self.pixel
        let key = Key(pose: man.pose, frame: man.pose.playsOnce ? min(count, man.pose.length - 1) : count % man.pose.length, cut: Int(CGFloat(man.sunk) / p))
        if key != shown {
            shown = key
            if pictures.count > 300 { pictures = [:] }
            if pictures[key] == nil {
                var picture = Self.draw(key.pose, key.frame, style: look)
                picture.cut(key.cut)
                pictures[key] = picture.image
            }
            contents = pictures[key]
        }
        position = CGPoint(x: (CGFloat(man.x) / p).rounded() * p, y: ((CGFloat(man.y - man.sunk) - 1) * 2).rounded() / 2)
        setAffineTransform(CGAffineTransform(scaleX: CGFloat(man.facing), y: 1))
        show(man.prop)
    }

    private func show(_ new: Snowman.Prop?) {
        guard new != shownProp else { return }
        let rows = new.map { max(4, Int(($0.top - $0.bottom) / Float(Self.pixel))) } ?? 0
        let isNew = new?.climb != shownProp?.climb || abs(rows - Int(prop.bounds.height / Self.pixel)) > 2
        shownProp = new
        guard let new, ![.plungers, .jetpack, .balloon].contains(new.climb) else { prop.contents = nil; return }
        if new.climb == .cannon || new.climb == .trampoline {
            var picture = Pixels(style: 0)
            if new.climb == .cannon { Self.cannon(&picture) } else { Self.trampoline(&picture) }
            prop.contents = picture.image
            prop.bounds = bounds; prop.anchorPoint = anchorPoint
            prop.position = CGPoint(x: CGFloat(new.x), y: CGFloat(new.bottom) - 1)
            prop.setAffineTransform(CGAffineTransform(scaleX: CGFloat(new.facing), y: 1))
            return
        }
        prop.anchorPoint = CGPoint(x: 0.5, y: 0); prop.setAffineTransform(.identity)
        if isNew {
            let picture = Self.drawProp(new.climb, rows)
            prop.contents = picture.image
            prop.bounds = CGRect(x: 0, y: 0, width: CGFloat(picture.columns) * Self.pixel, height: CGFloat(picture.rows) * Self.pixel)
        }
        prop.position = CGPoint(x: (CGFloat(new.x) / Self.pixel).rounded() * Self.pixel, y: CGFloat(new.bottom))
    }

    private static func cannon(_ c: inout Pixels) {
        // Barrel, a little brighter on the upper side, then muzzle and wheel.
        for k in 0...16 { c.stamp([".HHHHHH.", "HHHHHHHH", "HHHHHHHH", "HHHHHHHH", "HHHHHHHH", "HHHHHHHH", ".HHHHHH."], 11 + k * 9 / 16, 34 - k) }
        for k in 0...16 { c.stamp(["hh"], 12 + k * 9 / 16, 35 - k) }
        c.stamp(["YYY.......", "YYYYYYY...", "...YYYYYYY", ".......YYY"], 18, 16)
        c.stamp([".BBBBB.", "BBwwwBB", "BwBwBwB", "BwwmwwB", "BwBwBwB", "BBwwwBB", ".BBBBB."], 14, 35)
    }

    private static func trampoline(_ c: inout Pixels) {
        c.stamp(["rrrrrrrrrrrrrrrrrrrrrrrrrrr", "rHHHHHHHHHHHHHHHHHHHHHHHHHr", ".mmmmmmmmmmmmmmmmmmmmmmmmm."], 7, 33)
        for x in [9, 19, 30] { c.stamp(["mM", "mM", "mM", "mM", "mM", "mM"], x, 36) }
    }

    static func drawProp(_ climb: Climb, _ rows: Int) -> Pixels {
        var c = Pixels(columns: 13, rows: rows + 3)
        for y in 0..<(rows + 3) {
            if climb == .ladder { c.stamp([y % 5 == 2 ? "BwwwwwwwwwB" : "B.........B"], 1, y) }
            else { c.stamp([y % 4 < 2 ? "w" : "B"], 6, y) }
        }
        if climb == .rope { c.stamp(["mM.M.Mm", ".mMMMm.", "...M..."], 3, 0) }
        return c
    }

    // MARK: Drawing. Coordinates are pixels, the snowman stands on row 41 around column 20 and looks to the right.

    /// What makes up a picture. Hands are relative to the figure, `nil` leaves the arm out.
    private struct Look {
        var x = 0, y = 0, headX = 0, headY = 0
        var eyes = "open", eyeX = 0, mouth = "smile"
        var left: (Int, Int)? = (11, 36), right: (Int, Int)? = (30, 30)
        var hatX = 0, hatY = 0, hasHat = true, isRed = false, showsFace = true, showsBody = true
        /// Quarter turns clockwise.
        var turns = 0
        /// Degrees clockwise.
        var tilt = 0.0
        var wide = 1.0, tall = 1.0
        var flutter = 0
    }

    static func draw(_ pose: Pose, _ f: Int, style: Int) -> Pixels {
        var c = Pixels(style: style), look = Look()
        let odd = f % 2 == 1
        /// Drawn over the figure once it is finished.
        var after: [(inout Pixels) -> Void] = []
        func shovelStuck(_ at: Int = 35) {
            c.line(at, 24, at, 36, "B"); c.stamp(["BBB"], at - 1, 23)
            c.stamp(["mMMMm", "mMMMm", "mMMMm", ".mMm."], at - 2, 37)
        }
        func over(_ rows: [String], _ x: Int, _ y: Int) { after.append { $0.stamp(rows, x, y) } }
        func overLine(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ color: Character) { after.append { $0.line(x0, y0, x1, y1, color) } }
        let star = [".Y.", "YYY", ".Y."], heart = ["T.T", "TTT", ".T."], bang = ["rr", "rr", "rr", "..", "rr"]
        let ball = [".WW.", "WWWL", "WWLS", ".LS."], note = [".EE", ".E.", "EE.", "EE."]

        switch pose {
        case .breathe:
            shovelStuck(31)
            look.headY = f % 8 < 4 ? 0 : 1
            if f == 11 { look.eyes = "closed" }
        case .look:
            shovelStuck(31)
            look.eyeX = f < 6 ? -3 : f < 8 ? 0 : f < 14 ? 1 : 0
            look.headX = f < 6 ? -1 : 0
            if f == 7 || f == 14 { look.eyes = "closed" }
        case .wave:
            shovelStuck(31)
            look.eyes = "happy"; look.mouth = "open"
            look.left = odd ? (10, 23) : (8, 25)
            look.headY = f / 2
        case .hop:
            shovelStuck()
            look.y = [0, 0, -3, -5, -6, -5, -3, 0][f]
            look.headY = [1, 2, 0, -1, -1, 0, 0, 2][f]
            look.eyes = "happy"; look.mouth = "open"
            look.left = look.y < 0 ? (9, 27) : (10, 35)
            look.right = look.y < 0 ? (31, 27) : (30, 35)
        case .catchFlake:
            // A flake floats down, he catches it with his tongue.
            shovelStuck(31)
            look.eyes = f < 11 ? "up" : "happy"
            look.mouth = f < 11 ? "tongue" : "smile"
            look.headY = f > 10 && odd ? 1 : 0
            if f < 11 { over([".W.", "WWW", ".W."], 21 + f / 2 % 2, 2 + f * 14 / 5) }
        case .juggle:
            shovelStuck()
            look.eyes = "up"
            look.left = (10, f < 4 ? 30 : 32); look.right = (30, f < 4 ? 32 : 30)
            for k in 0..<2 {
                let t = (f + k * 4) % 8
                over(ball, [8, 11, 16, 21, 26, 29, 29, 18][t], [26, 18, 12, 10, 12, 18, 27, 9][t])
            }
        case .dance:
            shovelStuck()
            look.x = [0, 1, 1, 0, 0, -1, -1, 0][f]
            look.headX = look.x
            look.headY = f % 2
            look.eyes = "happy"
            look.left = f < 4 ? (9, 28) : (10, 35)
            look.right = f < 4 ? (30, 35) : (31, 28)
            over(note, f < 4 ? 5 : 33, 16 - f % 4)
        case .sleep:
            shovelStuck(31)
            look.eyes = "closed"; look.mouth = "none"
            look.headY = f % 12 < 6 ? 1 : 2
            look.headX = 1
            let t = f % 12
            over(["WWW", ".W.", "WWW"], 28 + t / 4, 24 - t)
            if t > 5 { over(["WW", "WW"], 27, 30 - t) }
        case .cocoa:
            let sips = f > 7 && f < 13
            look.left = nil; look.right = (27, sips ? 30 : 34)
            look.eyes = sips ? "closed" : "happy"
            look.headY = sips ? -1 : 0
            over(["YYYY", "YYYYY", "YYY.Y", "YYYY"], 26, sips ? 27 : 31)
            over(odd ? ["u.", ".u", "u."] : [".u", "u.", ".u"], 28, sips ? 22 : 26)
        case .snowAngel:
            look.turns = 3
            look.eyes = "happy"
            look.left = nil   // it would lift him off the ground
            look.right = f < 4 ? (31, 27 + f) : (31, 35 - f)
        case .sneeze:
            look.left = (12, 35); look.right = (28, 35)
            if f < 8 {
                look.eyes = "closed"; look.mouth = f > 3 ? "o" : "none"; look.headY = -f / 4; look.headX = -f / 3
            } else {
                look.eyes = "effort"; look.mouth = "open"
                look.headX = f < 11 ? 3 : 1; look.headY = f < 11 ? 2 : 0; look.hatY = f < 11 ? -4 + (f - 8) : 0
                if f < 13 { let t = f - 8; for k in 0..<6 { over(["C"], 31 + t * 2 + k % 3 * 2, 30 + (k - 3) * (1 + t / 2)) } }
            }
        case .guitar:
            look.left = (15, 35 + (odd ? 1 : 0)); look.right = (30, 27)
            look.eyes = f < 4 ? "happy" : "closed"; look.headX = f % 4 < 2 ? 0 : 1; look.headY = f % 2
            overLine(20, 36, 31, 26, "B")
            over(["..BBB.", ".BwwwB", "BwwEwB", "BwwwB.", ".BBB.."], 13, 34)
            over(["RRR", "DRD"], 14, 34 + (odd ? 1 : 0)); over(["RRR", "DRD"], 29, 26)
            over(note, 33 + f / 4, 20 - f)
        case .yawn:
            shovelStuck()
            let wide = f > 3 && f < 12
            look.eyes = "closed"; look.mouth = wide ? "o" : "none"; look.headY = wide ? -1 : 0
            look.left = wide ? (10, 22) : (11, 36); look.right = wide ? (30, 22) : (30, 35)
            if f > 12 { look.eyes = "open" }
        case .hatTrick:
            // Takes off the hat, and out comes a bunny.
            let isOff = f > 2 && f < 21
            look.hasHat = !isOff
            look.eyes = f > 7 && f < 19 ? "happy" : "open"; look.eyeX = isOff ? 1 : 0
            look.right = isOff ? (31, 33) : (29, 26)
            if isOff {
                let up = f < 7 ? 0 : f < 11 ? f - 6 : f < 16 ? 5 : max(0, 20 - f)
                if up > 0 { over(Array(["W..W", "WPPW", "WWWW", "WEWE", "WWPW", "WWWW"].prefix(up + 1)), 30, 31 - up) }
                over(["HHHHHHHHH", ".HhHHHH.", ".RRRRRR.", ".HHHHHH."], 28, 31)
            }

        case .walk:
            look.y = odd ? -1 : 0
            look.headX = [0, 1, 0, -1][f]
            look.left = (13, 35); look.right = (28, 34); look.flutter = odd ? 3 : 2
            c.line(28, 34 + look.y, 10, 20 + look.y, "B")
            c.stamp(["..mMM", ".mMMM", "mMMMm", "MMMm.", ".Mm.."], 7, 16 + look.y)
        case .hurry:
            look.y = [0, -2, 0, -2][f]; look.headX = 2; look.eyes = "wide"; look.mouth = "o"; look.flutter = odd ? 4 : 3
            look.left = odd ? (12, 28) : (10, 36); look.right = odd ? (29, 36) : (31, 29)
            if odd { over(["uu", ".u"], 6, 40) } else { over(["u", "."], 8, 39) }
        case .sneak:
            look.y = f == 1 || f == 2 ? -2 : 0; look.headX = 2; look.headY = odd ? 2 : 1
            look.left = (15, 31 + f % 2); look.right = (29, 31 - f % 2)
            look.eyes = "sly"; look.eyeX = 1
        case .slip:
            // The feet go forward, he lands on his back and sits up again.
            look.tilt = [-15, -45, -75, -90, -90, -90, -90, -40][f]
            look.y = [0, -3, -5, 0, 0, 0, 0, 0][f]
            look.eyes = f < 4 ? "wide" : "dead"; look.mouth = "o"
            look.left = f < 2 ? (9, 24) : nil   // the arm below him would lift him off the ground
            look.right = [(32, 24), (32, 22), (33, 26), (33, 24), (32, 28), (33, 30), (32, 31), (31, 28)][f]
            if f < 2 { over(["W..", ".WW"], 28 + f * 3, 38 - f) }
            if f == 3 { over(["W...W", ".W.W."], 0, 38); over(["W...W", ".W.W."], 34, 38) }
            if f > 3 && f < 7 { over(star, 2 + (f - 4) * 4, 17); over(star, 12 - (f - 4) * 3, 20) }

        case .push:
            look.x = f < 2 ? 0 : 1; look.headX = 2; look.headY = odd ? 2 : 1; look.eyes = "effort"
            look.left = nil; look.right = nil; look.flutter = odd ? 3 : 2
            let x = look.x
            after.append { c in
                c.line(25 + x, 32, 32 + x, 38, "B")
                c.stamp(["mM", "mM", "mM", "mM", "mM", "MM"], 32 + x, 36)
                c.mitten(25 + x, 31); c.mitten(28 + x, 34)
            }
            if !odd { over(["C", "C"], 17 + x, 26) }
        case .toss:
            let isUp = f > 2 && f < 6
            look.left = nil; look.right = nil; look.eyes = isUp ? "open" : "effort"; look.headX = isUp ? 0 : 2; look.headY = isUp ? 0 : 1
            let tip = [(35, 40), (36, 39), (36, 35), (34, 24), (30, 17), (31, 19), (35, 30), (36, 38)][f]
            after.append { c in
                c.line(23, 34, tip.0, tip.1, "B"); c.stamp(["mMMm", "MMMM", "mMMm"], tip.0 - 1, tip.1 - 1)
                if f > 0 && f < 4 { c.stamp([".WW.", "WWWL"], tip.0 - 1, tip.1 - 3) }
                c.mitten(22, 33); c.mitten((23 + tip.0) / 2 - 1, (34 + tip.1) / 2 - 1)
            }
        case .kick:
            // Swings back, kicks, and the foot comes down again. The leg stays attached.
            look.eyes = "sly"
            look.x = [1, 0, -2, -1][f]; look.headX = [1, 0, -2, -1][f]; look.y = f == 2 ? -1 : 0
            look.left = [(8, 34), (9, 30), (7, 24), (8, 28)][f]; look.right = [(31, 26), (30, 28), (30, 32), (30, 30)][f]
            switch f {
            case 0: over(["HHH.", "HHHH"], 13, 40)
            case 2: over(["......HH", "......HH", "...WWHHH", "WWWWWHHH", "LLLL...."], 24, 34); over(["W.W", ".W.", "W.W"], 34, 33)
            case 3: over(["WW....", "LWWHH.", ".LLHHH"], 24, 38)
            default: over(["HHH.", "HHHH"], 24, 40)
            }
        case .blow:
            look.left = nil; look.right = (28, 34); look.eyes = "closed"; look.headX = -1; look.flutter = odd ? 4 : 3; look.hatX = -1
            over(["..rrrr..........", ".rrrrrrmmmm.....", "rrErrrrMMMMMmmmm", "rrrrrrrMMMMMMMMM", ".rrrr......mmmmm"], 22, 34)
            over(["RRR", "RRR"], 26, 32)
            for k in 0..<3 { over(["uuu"], 40 + (f * 3 + k * 5) % 12, 34 + k * 2) }
        case .snowblower:
            look.left = nil; look.right = nil; look.eyes = "happy"; look.headX = 1; look.headY = f % 2; look.x = -2
            over([".........mm...", ".......mMm....", "......rMm.....", "HH....rrr.....", "..Hrrrrrrrrr..", "..HrrrYrrrrrMM", "...rrrrrrrrrmM", "...EErrrrEEEmM", "..EMMEmmEMMEMM", "...EE....EE.MM"], 24, 32)
            over(["RRR", "RRR"], 23, 34)
            if odd { over(["u", "u"], 27, 32) } else { over(["uu"], 26, 31) }
        case .bellySlide:
            look.turns = 1; look.eyes = odd ? "happy" : "open"; look.mouth = "open"
            look.left = (13, 21); look.right = (27, 21); look.flutter = f % 2
        case .sweep:
            look.left = nil; look.right = nil; look.headX = odd ? 1 : 0; look.eyes = "happy"; look.mouth = "none"
            let foot = [28, 32, 36, 32][f]
            after.append { c in
                c.line(22, 26, foot, 37, "B"); c.stamp([".rr..", "YYYY.", "YwYwY", "YYwYY"], foot - 2, 38)
                c.mitten(22, 28); c.mitten((22 + foot) / 2 + 1, 33)
            }
            over(note, 30, 18 + f % 2)
        case .spin:
            look.showsFace = f != 2; look.eyeX = [0, 1, 0, -4][f]; look.eyes = "effort"
            look.left = odd ? (13, 33) : (6, 32); look.right = odd ? (27, 33) : (34, 32)
            for k in 0..<3 { let y = 24 + k * 6, w = 11 + k * 2; over([String(repeating: "u", count: 6)], 20 + [-w, -3, w - 5, 2][(f + k) % 4], y) }
        case .roll:
            look.headX = 2; look.headY = odd ? 2 : 1; look.x = odd ? 1 : 0; look.eyes = "sly"
            look.left = (24, 34); look.right = (27, odd ? 31 : 33); look.flutter = f % 2 + 1
        case .eat:
            look.headX = odd ? 5 : 3; look.headY = odd ? 6 : 3; look.eyes = "happy"; look.mouth = odd ? "full" : "o"
            look.left = (14, 37); look.right = (31, 37)
            if odd { over(["W.W", ".W."], 33, 33) }
        case .full:
            look.eyes = "closed"; look.mouth = "full"; look.wide = odd ? 1.35 : 1.3; look.left = (12, 35); look.right = (28, 35); look.isRed = true
        case .spit:
            look.eyes = "effort"; look.mouth = "o"; look.headX = 2; look.headY = odd ? 1 : 0; look.wide = 1.25 - Double(f) * 0.03
            look.left = (10, 32); look.right = nil
            for k in 0..<4 { over(["WW", "WL"], 31 + k * 3, 30 - k + (f + k) % 2) }

        case .lift:
            look.x = odd ? 1 : 0; look.eyes = "effort"; look.left = (12, 18); look.right = (28, 18); look.mouth = "teeth"
            over(["C", "C"], 12, 26 + f % 2)
        case .throwBall:
            look.eyes = "angry"; look.mouth = "open"
            look.headX = f < 1 ? -1 : 2; look.x = f < 1 ? -1 : 2
            look.left = f < 1 ? (10, 20) : (30, 27); look.right = f < 1 ? (26, 19) : (33, 29)
        case .dodge:
            look.tall = odd ? 0.5 : 0.55; look.wide = 1.2; look.eyes = "wide"; look.mouth = "o"; look.left = (13, 24); look.right = (27, 24)
        case .splat:
            look.left = (8, 29); look.right = (32, 29); look.eyes = "none"; look.mouth = f > 3 ? "o" : "none"; look.headX = f < 2 ? -3 : -1; look.hatY = f < 2 ? -2 : 0
            let slide = f / 3
            over([".WWWWWW.", "WWWWWWWW", "WWLWWWLW", "WWWWWWWW", ".WWLWWW.", "..W..W.."], 18 + (f < 2 ? -2 : 0), 25 + slide)
            if f < 3 { over(["W", ".", "W"], 30 + f * 2, 24 - f); over(["W"], 13 - f, 24 + f); over(["W"], 28, 20 - f) }
        case .dizzy:
            look.eyes = "dead"; look.mouth = "o"; look.headX = [0, 1, 2, 1, 0, -1, -2, -1][f]; look.headY = 1; look.left = (12, 37); look.right = (28, 37)
            for k in 0..<3 {
                let a = Double(f) / 8 * 2 * .pi + Double(k) * 2.1
                over(star, 19 + Int(cos(a) * 9), 16 + Int(sin(a) * 2.5))
            }
        case .buried:
            look.eyes = f == 0 ? "closed" : "wide"; look.mouth = "o"; look.hatY = odd ? -1 : 0; look.headX = [0, 1, 0, -1][f]
            look.left = odd ? (11, 17) : (9, 19); look.right = odd ? (31, 19) : (29, 17)
        case .digOut:
            look.eyes = "effort"; look.y = odd ? -2 : 0
            look.left = odd ? (9, 24) : (11, 34); look.right = odd ? (29, 34) : (31, 24)
            over(["W"], 10 + f, 28 - f); over(["WW"], 30 - f, 30 - f)
        case .shakeOff:
            look.x = odd ? 2 : -2; look.headX = odd ? -1 : 1; look.eyes = "closed"; look.mouth = "none"
            look.left = (9, 33); look.right = (31, 33); look.flutter = odd ? 3 : 0
            for k in 0..<6 { over(["W"], 20 + (k % 2 == 0 ? -1 : 1) * (10 + (f + k) % 4 * 2), 20 + k * 3) }
        case .hold:
            look.x = odd ? 1 : 0; look.headX = 2; look.eyes = "effort"; look.left = (33, 33); look.right = (34, 27); look.flutter = odd ? 1 : 0
        case .shake:
            look.x = [-3, 1, 4, 1][f]; look.headX = 1; look.eyes = "happy"; look.mouth = "open"; look.left = (34 - look.x, 32); look.right = (34 - look.x, 25); look.flutter = odd ? 3 : 1
        case .angry:
            look.eyes = "angry"; look.mouth = "teeth"; look.isRed = true; look.y = f == 0 ? -2 : 0; look.headX = odd ? 1 : 0
            look.left = (12, 36); look.right = (28, 36)
            over([".uu", "uuu", ".u."], 7 - f, 23 - f); over(["uu.", "uuu", ".u."], 31 + f, 23 - f)
        case .shakeFist:
            look.eyes = "angry"; look.mouth = "open"; look.isRed = true; look.left = (13, 36)
            look.right = odd ? (30, 20) : (32, 22)
            over(odd ? ["r.r", ".r.", "r.r"] : [".r.", "r.r", ".r."], 8, 18)
        case .laugh:
            look.eyes = "happy"; look.mouth = "open"; look.headY = odd ? 1 : -1; look.left = (15, 36); look.right = (33, 30)
            over(["C"], odd ? 12 : 13, 27 + f)
        case .boo:
            look.y = f < 3 ? -4 : 0; look.eyes = "wide"; look.mouth = "o"; look.left = (10, 19); look.right = (31, 19)
            if f < 6 { over(["r.r.r", "r.r.r", ".....", "r.r.r"], 33, 15) }
        case .scared:
            look.y = [-3, -8, -10, -8, -3, 0, 0, 0][f]; look.hatY = [-3, -8, -10, -9, -6, -3, -1, 0][f]
            look.eyes = "wide"; look.mouth = "o"; look.left = (12, 28); look.right = (28, 28); look.x = f > 4 ? (odd ? 1 : -1) : 0
            over(bang, 9, 12); over(bang, 31, 12)
        case .cry:
            look.eyes = "closed"; look.mouth = "frown"; look.headY = odd ? 2 : 1; look.left = (15, 32); look.right = (26, 32)
            for k in 0..<3 { over(["C", "C"], 16 - (f + k) % 4, 30 + (f + k * 2) % 4 * 2); over(["C", "C"], 28 + (f + k) % 4, 30 + (f + k * 2) % 4 * 2) }
        case .hug:
            look.eyes = "happy"; look.headX = 2; look.x = odd ? 1 : 0; look.left = (28, 33); look.right = (31, 32)
            over(heart, 27, 17 - f); over(heart, 31, 12 + f)
        case .highFive:
            look.eyes = "happy"; look.mouth = "open"; look.y = f == 1 ? -3 : 0; look.right = (28, 22)
            if f == 1 || f == 2 { over(star, 31, 16) }

        case .ladder:
            look.left = odd ? (15, 20) : (15, 26); look.right = odd ? (26, 26) : (26, 20)
            look.y = odd ? -1 : 0; look.eyes = "up"; look.headY = odd ? 0 : 1
        case .rope:
            look.left = odd ? (20, 14) : (20, 19); look.right = odd ? (20, 19) : (20, 14)
            look.x = [0, 1, 0, -1][f]; look.eyes = "effort"; look.headY = odd ? 1 : 0
        case .plungers:
            let up = odd ? 20 : 27, down = odd ? 32 : 25
            look.left = nil; look.right = nil; look.eyes = "up"
            after.append { c in
                c.line(26, 34, 26, up + 1, "B"); c.line(26, 35, 26, down + 1, "B")
                for y in [up, down] { c.stamp(["....r", "BBBrr", "....r"], 27, y); c.mitten(25, y) }
            }
        case .jetpack:
            c.stamp([".rrr.", "rrrrr", "rYYYr", "rrrrr", "rrrrr", ".mMm."], 8, 31)
            c.stamp(odd ? [".Y.", "YrY", ".r.", ".r."] : ["YYY", ".Y.", ".r."], 9, 37)
            look.left = (12, 35); look.right = (32, 26); look.eyes = "happy"; look.mouth = "open"; look.y = odd ? -1 : 0; look.flutter = 3
            c.stamp(["u.u", ".u."], 9, 41)
        case .balloon:
            look.right = (27, 21); look.eyes = "up"; look.x = [0, 1, 0, -1][f]
            overLine(27, 20, 26, 6, "u")
            over(["...vvvvv...", ".vvWWvvvvv.", ".vWWvvvvvv.", "vvWvvvvvvvv", "vvvvvvvvvvv", "vvvvvvvvvvv", ".vvvvvvvvT.", ".vvvvvvvTT.", "..vvvvvTT..", "....vTT....", ".....T....."], 21 + (f == 1 ? 1 : 0), -6)
        case .pullUp:
            look.left = (15, 20); look.right = (29, f < 4 ? 20 : 30); look.eyes = "effort"; look.mouth = "teeth"; look.y = f < 5 ? 0 : -1
        case .inCannon:
            // Peeks out of the barrel while the fuse burns down.
            look.showsBody = false; look.left = nil; look.right = nil
            look.x = 4; look.headY = f % 4 < 2 ? -17 : -16; look.eyes = f < 6 ? "open" : f < 12 ? "wide" : "closed"; look.mouth = f < 6 ? "smile" : "o"
            after.append { c in
                cannon(&c)
                let left = 10 - min(9, f * 2 / 3)
                for k in 0..<left { c.dot(11 - k, 38 - k / 3 + k % 2, "w") }
                c.stamp(odd ? ["Y.Y", ".r.", "Y.Y"] : [".Y.", "YrY", ".Y."], 10 - left, 36 - left / 3)
            }
        case .shot:
            look.turns = 1; look.eyes = "happy"; look.mouth = "open"; look.left = (13, 21); look.right = (27, 21); look.flutter = odd ? 1 : 0
            over(["uu.", "uuu", ".u."], 2 - f, 32); over([".u", "uu"], -5 + f, 37); over(["Y", "r"], 5 - f, 35 + f % 2)
        case .bounce:
            look.eyes = "happy"; look.mouth = "open"; look.left = odd ? (9, 22) : (8, 25); look.right = odd ? (31, 22) : (32, 25); look.hatY = odd ? -2 : -1
        case .beckon:
            look.left = odd ? (9, 20) : (12, 17); look.right = odd ? (28, 17) : (31, 20); look.mouth = "open"; look.y = f == 1 ? -2 : 0
        case .notice:
            look.eyes = f < 6 ? "wide" : "up"; look.mouth = "o"; look.y = f < 2 ? -3 : 0; look.left = (11, 33); look.right = (29, 33)
            over(bang, 20, 9 - (f < 2 ? 2 : 0))
        case .dive:
            look.turns = f; look.eyes = "happy"; look.mouth = "open"; look.left = (10, 24); look.right = (30, 24)
        case .headfirst:
            look.turns = 2; look.x = odd ? 1 : -1; look.eyes = "wide"; look.left = (8, 30); look.right = (32, 30)
        case .umbrella:
            look.right = (27, 24); look.eyes = "happy"; look.x = [0, 1, 0, -1][f]
            overLine(27, 26, 27, 10, "B")
            over([".........E.........", "......RRRDRRR......", "...RRRRRDDDRRRRR...", "..RRRRRRDDDRRRRRR..", ".RRRRRRRDDDRRRRRRR.", "R..RR..RR.RR..RR..R"], 18, 4)
        case .panic:
            look.eyes = "wide"; look.mouth = "o"; look.left = odd ? (8, 22) : (7, 32); look.right = odd ? (33, 32) : (32, 22); look.hatY = -3; look.turns = 0; look.x = odd ? 1 : -1
        case .flat:
            (look.wide, look.tall) = f < 10 ? (1.7, 0.25) : f < 12 ? (1.4, 0.5) : f < 14 ? (0.85, 1.2) : (1, 1)
            look.eyes = f < 12 ? "dead" : "wide"; look.mouth = "o"; look.right = (29, 35)
        case .cheer:
            look.eyes = "happy"; look.mouth = "open"; look.y = odd ? -3 : 0; look.left = (9, 21); look.right = (31, 21)
            for (k, color) in ["Y", "T", "C", "R"].enumerated() { over([color], 8 + k * 8, 10 + (f * 3 + k * 5) % 12) }
        }

        figure(&c, look)
        for draw in after { draw(&c) }
        return c
    }

    private static func figure(_ c: inout Pixels, _ l: Look) {
        let isPlain = l.turns == 0 && l.tilt == 0 && l.wide == 1 && l.tall == 1
        var own = c
        if !isPlain { own.clear() }
        let x = l.x, y = isPlain ? l.y : 0, hx = 14 + x + l.headX, hy = 23 + y + l.headY
        if l.showsBody { own.stamp(body, 13 + x, 32 + y) }
        if let left = l.left { own.line(14 + x, 35 + y, left.0 + x, left.1 + y, "B"); own.mitten(left.0 + x - 1, left.1 + y - 1) }
        own.stamp(head, hx, hy)
        if l.isRed { own.stamp(["TT.......TT", "TTT.....TTT", "TT.......TT"], hx + 1, hy + 5) }
        if l.showsFace { face(&own, hx, hy, l.eyes, l.eyeX, l.mouth) }
        if l.hasHat { hat(&own, hx + l.hatX, hy + l.hatY) }
        // The scarf hides the neck, its end flutters.
        guard l.showsBody else { c = own; return }
        let sink = max(0, min(3, l.headY - 1))
        own.stamp(["RRRRRRRRRR", "DRRRDRRRDD"], 16 + x + l.headX / 2, 32 + y + sink)
        own.stamp(["RR", "RD", "RR", "DR"], 16 + x - l.flutter, 34 + y + sink - (l.flutter > 1 ? 1 : 0))
        if let right = l.right { own.line(26 + x, 35 + y, right.0 + x, right.1 + y, "B"); own.mitten(right.0 + x - 1, right.1 + y - 1) }
        if isPlain { c = own } else { c.lay(own, turns: l.turns, tilt: l.tilt, wide: l.wide, tall: l.tall, y: l.y) }
    }

    private static func hat(_ c: inout Pixels, _ x: Int, _ y: Int) {
        switch c.style {
        case 0: c.stamp(["..HHHHHHH..", "..HhHHHHH..", "..HhHHHHH..", "..RRRRRRR..", "HHHHHHHHHHH"], x + 1, y - 3)
        case 1: c.stamp(["....WWW....", "....WWL....", "...RRRRR...", ".RRRRRRRRR.", ".RDRRDRRDR.", "WWWWWWWWWWW", "LWLLWLLWLLW"], x + 1, y - 4)
        case 2: // ear muffs
            c.stamp(["..DDDDDDD..", ".D.......D."], x + 1, y - 1)
            c.stamp(["RR", "RR", "RR", "DR"], x, y + 3); c.stamp(["RR", "RR", "RR", "RD"], x + 11, y + 3)
        default: // hard hat with a lamp
            c.stamp(["...RRRRR...", "..RRRRRRR..", ".RRDRRRYYR.", ".RRDRRRYYR.", "DRRRRRRRRRRD"], x + 1, y - 3)
        }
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
        for (isLeft, eye) in [(true, 5), (false, 10)] {
            let ex = x + eye + eyeX - 1
            switch eyes {
            case "open": c.stamp(["eE", "EE", "EE"], ex, y + 3)
            case "up": c.stamp(["Ee", "EE"], ex, y + 2)
            case "sly": c.stamp(["EE", "eE"], ex, y + 4)
            case "wide": c.stamp(["EEE", "EeE", "EEE"], ex - (isLeft ? 1 : 0), y + 3)
            case "closed": c.stamp(["EE"], ex, y + 5)
            case "happy": c.stamp([".E.", "E.E"], ex - (isLeft ? 1 : 0), y + 4)
            case "effort": c.stamp(isLeft ? ["E.", ".E", "E."] : [".E", "E.", ".E"], ex, y + 3)
            case "angry": c.stamp(isLeft ? ["E..", ".EE", ".EE"] : ["..E", "EE.", "EE."], ex - (isLeft ? 1 : 0), y + 3)
            case "dead": c.stamp(["E.E", ".E.", "E.E"], ex - (isLeft ? 1 : 0), y + 3)
            default: break
            }
        }
        c.stamp(["PP"], x + 2 + max(-1, eyeX), y + 6)
        c.stamp(["P"], x + 11, y + 6)
        c.stamp(["NNN", ".n."], x + 7 + eyeX, y + 5)
        switch mouth {
        case "smile": c.stamp(["E..E", ".EE."], x + 6 + eyeX, y + 7)
        case "open": c.stamp(["EEE", ".T."], x + 7, y + 7)
        case "tongue": c.stamp(["EEE", "ETE", ".T."], x + 7, y + 7)
        case "o": c.stamp([".E.", "ETE", ".E."], x + 7, y + 7)
        case "frown": c.stamp([".EE.", "E..E"], x + 6, y + 7)
        case "teeth": c.stamp(["EEEE", "EeeE"], x + 6, y + 7)
        case "full": c.stamp(["OWWWO", "OWEWO", ".OOO."], x + 6, y + 6)
        default: break
        }
    }
}

/// A small canvas with a fixed palette.
struct Pixels {
    /// Room around the snowman for everything he waves about.
    static let left = 14, above = 28, width = 72, height = 70
    let columns, rows: Int
    private let left, above: Int
    let style: Int
    private var data: [UInt32]
    private static let palette: [Character: UInt32] = [
        "O": 0x6B83B5, "W": 0xFFFFFF, "L": 0xDCE9FA, "S": 0xB5CCEB,   // outline, snow, two shades
        "E": 0x2B2D42, "e": 0xFFFFFF, "P": 0xFFB0C0, "T": 0xFF7D92, "C": 0x7FD0FF,   // eyes, blush, tongue, water
        "N": 0xFF9A3C, "n": 0xE57A1F, "H": 0x34364E, "h": 0x5A5E80,   // nose, hat
        "B": 0x8A5A3B, "M": 0xAAB6C8, "m": 0x76839B, "w": 0xD2A86E,   // wood, metal, rope
        "r": 0xE2483D, "Y": 0xFFD447, "v": 0xFF8FB8, "u": 0xE4EAF6,   // red, yellow, balloon, steam
    ]
    private static let accents: [(UInt32, UInt32)] = [(0xE8505B, 0xB93446), (0x2FB5A8, 0x1F8A86), (0x9A6BE0, 0x7448B8), (0xF59A2E, 0xCB7418)]

    /// The canvas of a snowman.
    init(style: Int) { self.init(columns: Self.width, rows: Self.height, left: Self.left, above: Self.above, style: style) }

    init(columns: Int, rows: Int, left: Int = 0, above: Int = 0, style: Int = 0) {
        self.columns = columns; self.rows = rows; self.left = left; self.above = above; self.style = style
        data = Array(repeating: 0, count: columns * rows)
    }

    mutating func clear() { data = Array(repeating: 0, count: data.count) }
    /// Removes rows at the bottom: they are under the snow.
    mutating func cut(_ n: Int) { for k in max(0, data.count - n * columns)..<data.count { data[k] = 0 } }

    mutating func dot(_ x: Int, _ y: Int, _ color: Character) {
        let x = x + left, y = y + above
        guard x >= 0, y >= 0, x < columns, y < rows else { return }
        let accent = Self.accents[style % Self.accents.count]
        guard let rgb = color == "R" ? accent.0 : color == "D" ? accent.1 : Self.palette[color] else { return }
        data[y * columns + x] = 0xFF000000 | rgb
    }

    /// Copies a figure onto this canvas, turned or squashed, with its lowest pixel on the ground.
    mutating func lay(_ other: Pixels, turns: Int, tilt: Double, wide: Double, tall: Double, y up: Int) {
        let cx = left + 20, cy = above + 30
        var spots: [(x: Int, y: Int, color: UInt32)] = []
        for y in 0..<rows { for x in 0..<columns {
            var sx = x - cx, sy = y - cy
            for _ in 0..<turns { (sx, sy) = (sy, -sx) }
            if tilt != 0 {
                let a = tilt * .pi / 180, dx = Double(sx), dy = Double(sy)
                sx = Int((dx * cos(a) + dy * sin(a)).rounded()); sy = Int((dy * cos(a) - dx * sin(a)).rounded())
            }
            if wide != 1 || tall != 1 { sx = Int((Double(sx) / wide).rounded()); sy = Int((Double(sy - 11) / tall).rounded()) + 11 }
            let ox = sx + cx, oy = sy + cy
            if ox >= 0, oy >= 0, ox < columns, oy < rows, other.data[oy * columns + ox] != 0 { spots.append((x, y, other.data[oy * columns + ox])) }
        } }
        let shift = rows - 1 - (spots.map(\.y).max() ?? rows - 1) + up
        for s in spots where s.y + shift >= 0 && s.y + shift < rows { data[(s.y + shift) * columns + s.x] = s.color }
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
        return CGImage(width: columns, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: columns * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: info), provider: CGDataProvider(data: bytes as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
}
