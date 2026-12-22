// The simulation. Coordinates are points, origin at the top left of the screen, y pointing down.
import Foundation

struct Flake {
    var x, y, vx, vy, r, phase: Float
    /// Falls in front of the windows, so the Dock and the ground get snow even below a large window.
    var isInFront = false
}

/// A piece of snow that broke off. It falls in the shape it had on the edge.
struct Chunk {
    /// Left end and bottom edge.
    var x, y, vx, vy: Float
    var angle: Float = 0
    var spin: Float = 0
    var h: [Float]
    let seed = Float.random(in: 0...500)
    var width: Float { Float(h.count) * Drift.columnWidth }
}

/// A snowball rolled up with the mouse. It grows on the way and bursts when it falls down.
struct Ball {
    static let maxSnow: Float = 1800
    /// Center, and bottom edge.
    var x, y: Float
    var vx: Float = 0, vy: Float = 0, angle: Float = 0
    /// In the same unit as `Drift.h`.
    var snow: Float
    /// The drift it lies on, `nil` while falling.
    var on: UInt32?
    var radius: Float { (snow * Drift.columnWidth / .pi).squareRoot() }
}

/// Pushes snow along the ground with a shovel until it falls off the side of the screen.
struct Snowman {
    /// Distance from the snowman to the blade.
    static let reach: Float = 31
    /// The most snow the shovel can move at once. The rest stays behind.
    static let strength: Float = 1000
    var x: Float
    /// 1 to the right, -1 to the left.
    var facing: Float = 1
    /// Where the snowman is walking. `nil` while standing or pushing.
    var target: Float?
    /// Whether to push once there, or just take a break.
    var wantsToPush = false
    var isPushing = false
    var rest: Float = 0
    /// Height of the feet above the bottom of the screen.
    var lift: Float = 0
    var blade: Float { x + facing * Self.reach }
}

struct Window {
    let id: UInt32
    let x, y, width, height: Float
}

/// The snow on one edge: one height per column.
struct Drift {
    static let columnWidth: Float = 2
    var x, y: Float
    var h: [Float]
    var limit: [Float]
    /// Columns no other window covers.
    var exposed: [Bool]
    /// Velocity of the window.
    var vx: Float = 0, vy: Float = 0
    /// Velocity of the snow itself. Friction pulls it towards the window's, inertia keeps it back.
    var snowVx: Float = 0
    var slip: Float { snowVx - vx }
    /// How far the snow has slid along the edge, so its texture slides with it.
    var travel: Float = 0
    /// Snow that slid past the ends and hangs in the air until it breaks off.
    var lips = (left: [Float](repeating: 0, count: Self.lip), right: [Float](repeating: 0, count: Self.lip))
    static let lip = 24
    /// Time until shaking can break off the next piece.
    var cooldown: Float = 0
    /// Snow the mouse pushed past the left or right end.
    var overhang: (left: Float, right: Float) = (0, 0)
    let maxHeight: Float
    let wave: Float
    /// Ground hidden by the Dock is a wall: no snow slides in there.
    var hasWalls = false
    /// Snow running off the ends falls down instead of melting away.
    var spills = false

    init(x: Float, y: Float, width: Float, maxHeight: Float, wave: Float) {
        self.x = x; self.y = y; self.maxHeight = maxHeight; self.wave = wave
        h = []; limit = []; exposed = []
        resize(Int(max(2, width / Self.columnWidth)), keepLeft: true)
    }

    mutating func resize(_ n: Int, keepLeft: Bool) {
        guard n != h.count else { return }
        let new = n - h.count
        if new > 0 {
            h.insert(contentsOf: repeatElement(0, count: new), at: keepLeft ? h.count : 0)
        } else if keepLeft { h.removeLast(-new) } else { h.removeFirst(-new) }
        exposed = Array(repeating: true, count: n)
        // Flatter towards the corners and slightly wavy in between, otherwise deep snow looks like a bar.
        limit = (0..<n).map { i in
            let margin = min(1, Float(min(i, n - 1 - i)) * Self.columnWidth / 28)
            let s = Float(i) * Self.columnWidth
            return maxHeight * margin.squareRoot() * (0.78 + 0.14 * sin(s / 61 + wave) + 0.08 * sin(s / 23 + 2 * wave))
        }
    }

    mutating func add(_ flake: Flake, at i: Int) {
        let area = Float.pi * flake.r * flake.r * 0.7 / Self.columnWidth
        for (j, part) in [(i - 1, Float(0.25)), (i, 0.5), (i + 1, 0.25)] where h.indices.contains(j) {
            h[j] += area * part * max(0, 1 - h[j] / max(limit[j], 0.01))
        }
    }

    /// Moves the snow against the window's motion. Thin layers stick, deep ones slide.
    mutating func slide(_ dt: Float) {
        let grip = 2600 * dt
        snowVx = abs(slip) <= grip ? vx : snowVx - (slip > 0 ? grip : -grip)
        guard abs(slip) > 1 else { return }
        travel += slip * dt
        var all = lips.left + h + lips.right
        let way = slip * dt / Self.columnWidth, steps = Int(abs(way) / 0.9) + 1, part = abs(way) / Float(steps)
        for _ in 0..<steps {
            var carry: Float = 0
            for k in all.indices {
                let i = way > 0 ? k : all.count - 1 - k
                let out = all[i] * min(1, all[i] / 5) * part
                all[i] += carry - out
                carry = out
            }
            // Past the lip there is no more room, so it gets thicker as a whole.
            for k in 0..<Self.lip { all[way > 0 ? all.count - 1 - k : k] += carry / Float(Self.lip) }
        }
        lips = (Array(all[..<Self.lip]), Array(all[(all.count - Self.lip)...]))
        h = Array(all[Self.lip..<(all.count - Self.lip)])
    }

    /// Snow slides down where it is too steep.
    mutating func settle() {
        let maxSlope: Float = 0.7
        func isWall(_ i: Int) -> Bool { hasWalls && exposed[i] != exposed[i - 1] }
        for i in 1..<h.count where !isWall(i) {
            let d = h[i] - h[i - 1]
            if abs(d) > maxSlope {
                let shift = (abs(d) - maxSlope) / 2 * (d > 0 ? 1 : -1)
                h[i] -= shift; h[i - 1] += shift
            }
        }
        // Small spikes sink in, and snow drops off at both ends.
        var left = h[0]
        for i in 1..<(h.count - 1) {
            let old = h[i]
            h[i] += 0.04 * ((isWall(i) ? old : left) - 2 * old + (isWall(i + 1) ? old : h[i + 1]))
            left = old
        }
        if spills { overhang.left += h[0]; overhang.right += h[h.count - 1] }
        if abs(slip) <= 1 || spills { h[0] = 0; h[h.count - 1] = 0 }
    }
}

final class Snow {
    let width, height: Float
    /// Bottom edge of the menu bar.
    let top: Float
    var intensity: Float = 1
    private(set) var flakes: [Flake] = []
    private(set) var chunks: [Chunk] = []
    private var mouse: (x: Float, y: Float, vx: Float, vy: Float)?
    private(set) var drifts: [UInt32: Drift] = [:]
    /// Drifts whose window is on screen right now.
    private(set) var visible: [UInt32] = []
    private(set) var ground: Drift
    var snowmen: [Snowman]
    var balls: [Ball] = []
    /// Ids next to the window ids.
    static let groundID: UInt32 = 0, dockID = UInt32.max
    private static let dockCorner: Float = 14
    private var time: Float = 0, remainder: Float = 0

    init(width: Float, height: Float, top: Float) {
        self.width = width; self.height = height; self.top = top
        ground = Drift(x: -30, y: height, width: width + 60, maxHeight: 30, wave: 1)
        ground.hasWalls = true
        snowmen = [0.25, 0.75].map { Snowman(x: width * $0) }
    }

    /// `windows` from front to back. `exists` tells closed windows from minimized ones or ones on another Space.
    /// Returns whether a window moved.
    func update(windows: [Window], dt: Float, exists: (UInt32) -> Bool) -> Bool {
        var moved = false
        visible = []
        for (order, f) in windows.enumerated() {
            let margin: Float = f.id == Self.dockID ? Self.dockCorner : 7   // rounded corners
            // A window right below the menu bar has no room for snow above it.
            guard f.y > top + 24, f.width > 80 else {
                if drifts[f.id] != nil { breakAll(f.id) }
                continue
            }
            let x = f.x + margin, columns = Int((f.width - 2 * margin) / Drift.columnWidth)
            var p = drifts[f.id] ?? Drift(x: x, y: f.y, width: f.width - 2 * margin, maxHeight: 17, wave: Float(f.id % 97))
            p.spills = f.id == Self.dockID
            let dx = x - p.x, dy = f.y - p.y
            if dx != 0 || dy != 0 || columns != p.h.count { moved = true }
            let resized = columns != p.h.count
            p.resize(columns, keepLeft: dx == 0)
            p.x = x; p.y = f.y
            let t = max(dt, 0.004)
            p.vx = resized ? 0 : max(-3000, min(3000, p.vx * 0.6 + dx / t * 0.4))
            p.vy = resized ? 0 : p.vy * 0.6 + dy / t * 0.4
            if resized { p.snowVx = 0 }
            let inFront = windows[..<order]
            for i in p.exposed.indices {
                let sx = p.x + Float(i) * Drift.columnWidth
                p.exposed[i] = !inFront.contains { sx >= $0.x && sx <= $0.x + $0.width && f.y > $0.y && f.y - 2 < $0.y + $0.height }
            }
            p.cooldown -= dt
            // Torn off sideways, or the window drops away underneath.
            if abs(p.slip) > 900 || p.vy > 700, p.cooldown <= 0 {
                p.cooldown = 0.1
                for _ in 0...(p.h.count / 250) { breakPiece(&p) }
            }
            drifts[f.id] = p
            visible.append(f.id)
        }
        for i in ground.exposed.indices { ground.exposed[i] = !isOnDock(ground.x + Float(i) * Drift.columnWidth) }
        let present = Set(windows.map(\.id))
        for id in drifts.keys where !present.contains(id) && !exists(id) {
            breakAll(id)
        }
        return moved
    }

    /// Breaks off a piece somewhere while shaking.
    private func breakPiece(_ p: inout Drift) {
        for _ in 0..<6 {
            let n = min(p.h.count, .random(in: 25...70)), a = Int.random(in: 0...(p.h.count - n))
            if detach(&p, a..<(a + n)) { return }
        }
    }

    /// The window is gone: all of its snow falls in pieces.
    private func breakAll(_ id: UInt32) {
        guard var p = drifts.removeValue(forKey: id) else { return }
        var a = 0
        while a < p.h.count {
            let b = min(p.h.count, a + .random(in: 40...110))
            detach(&p, a..<b)
            a = b
        }
    }

    @discardableResult
    private func detach(_ p: inout Drift, _ whole: Range<Int>) -> Bool {
        // Thin ends stay behind, otherwise the piece looks like a stick.
        guard let first = whole.first(where: { p.h[$0] > 2 }), let last = whole.last(where: { p.h[$0] > 2 }), last - first > 6 else { return false }
        let range = first..<(last + 1)
        let piece = Array(p.h[range])
        guard piece.reduce(0, +) > 1.2 * Float(piece.count), range.allSatisfy({ p.exposed[$0] }) else { return false }
        for i in range { p.h[i] = 0 }
        // One point below the edge, so the piece falls in front of its own window.
        chunks.append(Chunk(x: p.x + Float(range.lowerBound) * Drift.columnWidth, y: p.y + 1, vx: p.snowVx * 0.6,
                               vy: .random(in: 0...60), spin: .random(in: -0.35...0.35), h: piece))
        return true
    }

    /// Mouse position, once per frame. `nil` if it should not push. Returns whether snow was pushed.
    func update(mouse new: (x: Float, y: Float)?, dt: Float) -> Bool {
        guard let new else { mouse = nil; return false }
        let old = mouse ?? (new.x, new.y, 0, 0)
        mouse = (new.x, new.y, (new.x - old.x) / max(dt, 0.004), (new.y - old.y) / max(dt, 0.004))
        guard new.x != old.x || new.y != old.y else { return false }
        for i in chunks.indices {
            let b = chunks[i]
            if new.x > b.x - 8, new.x < b.x + b.width + 8, new.y > b.y - 30, new.y < b.y + 12 {
                chunks[i].vx = max(-500, min(500, mouse!.vx * 0.6))
                chunks[i].spin += mouse!.vx * 0.0006
            }
        }
        for i in balls.indices where balls[i].on == nil && hypot(new.x - balls[i].x, new.y - balls[i].y + balls[i].radius) < balls[i].radius + 10 {
            balls[i].vx = max(-500, min(500, mouse!.vx * 0.6))
        }
        var pushed = roll(Self.groundID, &ground, from: old.x, to: new.x, y: new.y)
        for id in visible where roll(id, &drifts[id]!, from: old.x, to: new.x, y: new.y) { pushed = true }
        return pushed
    }

    /// The mouse gathers snow into a ball and rolls it along.
    private func roll(_ id: UInt32, _ p: inout Drift, from: Float, to: Float, y: Float) -> Bool {
        guard y < p.y + 14 else { return false }
        let direction: Float = to < from ? -1 : 1, way = abs(to - from)
        var k = balls.indices.filter { balls[$0].on == id && abs(balls[$0].x - to) < balls[$0].radius + 14 + way }
            .min { abs(balls[$0].x - to) < abs(balls[$1].x - to) }
        if y > p.y - p.maxHeight * 2.5 {
            let radius: Float = 8, thin: Float = 2   // a thin layer always stays
            func index(_ x: Float) -> Int { Int(((x - p.x) / Drift.columnWidth).rounded(.down)) }
            let a = max(0, index(min(from, to) - radius)), b = min(p.h.count - 1, index(max(from, to) + radius))
            // Snow below the pointer stays.
            let remainder = max(thin, p.y - y - 6)
            let columns = a <= b ? (a...b).filter { p.exposed[$0] && p.h[$0] > remainder } : []
            let available = columns.reduce(0) { $0 + p.h[$1] - remainder }
            let amount = min(available, Ball.maxSnow - (k.map { balls[$0].snow } ?? 0))
            if amount > (k == nil ? 6 : 0.01) {
                for i in columns { p.h[i] -= (p.h[i] - remainder) * amount / available }
                if let k { balls[k].snow += amount } else {
                    balls.append(Ball(x: to, y: p.y, snow: amount, on: id))
                    k = balls.count - 1
                }
            }
        }
        guard let k, y > p.y - 2 * balls[k].radius - 10 else { return false }
        let r = balls[k].radius
        // Only pushes what is ahead of the pointer.
        guard (balls[k].x - to) * direction > -0.3 * r - way, abs(balls[k].x - to) < r + 6 + way, way > 0 else { return false }
        let shift = to + direction * r * 0.9 - balls[k].x
        if shift * direction > 0 { moveBall(k, by: direction * min(abs(shift), way + 3), &p) }
        balls[k].vx = max(-700, min(700, mouse!.vx))
        return true
    }

    /// Rolls a ball along a drift. It picks up the snow it rolls over.
    private func moveBall(_ k: Int, by way: Float, _ p: inout Drift) {
        balls[k].x += way
        let r = balls[k].radius
        balls[k].angle += way / max(r, 2)
        let from = min(balls[k].x, balls[k].x - way) - r * 0.4, to = max(balls[k].x, balls[k].x - way) + r * 0.4
        for c in max(0, Int((from - p.x) / Drift.columnWidth))..<max(0, min(p.h.count, Int((to - p.x) / Drift.columnWidth) + 1))
        where p.exposed[c] && p.h[c] > 2 && balls[k].snow < Ball.maxSnow {
            balls[k].snow += p.h[c] - 2
            p.h[c] = 2
        }
    }

    private func change<T>(_ id: UInt32, _ body: (inout Drift) -> T) -> T? {
        if id == Self.groundID { return body(&ground) }
        return visible.contains(id) ? body(&drifts[id]!) : nil
    }

    /// Whether any ball is moving.
    var isRolling: Bool { balls.contains { $0.on == nil || abs($0.vx) > 2 } }

    private func stepBalls(_ dt: Float) {
        var gone: [Int] = []
        for k in balls.indices {
            if let id = balls[k].on {
                let holds = change(id) { p in
                    let c = Int(((balls[k].x - p.x) / Drift.columnWidth).rounded(.down))
                    guard p.h.indices.contains(c), p.exposed[c], p.y - balls[k].y < 12 else { return false }
                    // The ball has inertia too: it stays back when the window is pulled away.
                    let slip = balls[k].vx - p.vx, grip = 900 * dt
                    balls[k].vx = abs(slip) <= grip ? p.vx : balls[k].vx - (slip > 0 ? grip : -grip)
                    let rolled = (balls[k].vx - p.vx) * dt
                    balls[k].x += p.vx * dt
                    if abs(rolled) > 0.01 { moveBall(k, by: rolled, &p) }
                    balls[k].y = p.y - min(2, p.h[c])
                    return true
                } ?? false
                if !holds { balls[k].on = nil; balls[k].vy = 0 }
                if id == Self.groundID || id == Self.dockID {
                    for man in snowmen where man.isPushing && isOnDock(man.x) == (id == Self.dockID) && abs(balls[k].x - man.blade) < balls[k].radius + 8 {
                        balls[k].x = man.blade + man.facing * (balls[k].radius + 2)
                        balls[k].vx = man.facing * 50
                    }
                }
            } else {
                let before = balls[k].y
                balls[k].vy = min(1000, balls[k].vy + 900 * dt)
                balls[k].x += balls[k].vx * dt; balls[k].y += balls[k].vy * dt
                balls[k].angle += balls[k].vx * dt / max(balls[k].radius, 2)
                for id in visible + [Self.groundID] {
                    let burst = change(id) { p -> Bool? in
                        let c = Int(((balls[k].x - p.x) / Drift.columnWidth).rounded(.down))
                        guard p.h.indices.contains(c), p.exposed[c], before <= p.y, balls[k].y >= p.y - p.h[c] else { return nil }
                        guard balls[k].vy > 200 else { balls[k].on = id; balls[k].vy = 0; balls[k].y = p.y; return false }
                        shatter(balls[k], on: &p, at: c)
                        return true
                    } ?? nil
                    guard let burst else { continue }
                    if burst { gone.append(k) }
                    break
                }
            }
            let b = balls[k]
            if b.y - 2 * b.radius > height || b.x < -b.radius - 25 || b.x > width + b.radius + 25 { gone.append(k) }
        }
        for k in Set(gone).sorted(by: >) { balls.remove(at: k) }
        // Balls bump into each other.
        for i in balls.indices { for j in balls.indices where j > i && balls[i].on != nil && balls[i].on == balls[j].on {
            let distance = balls[j].x - balls[i].x, overlap = 2 * (balls[i].radius * balls[j].radius).squareRoot() - abs(distance)
            guard overlap > 0 else { continue }
            let side: Float = distance < 0 ? -1 : 1
            balls[i].x -= side * overlap / 2; balls[j].x += side * overlap / 2
            if (balls[i].vx - balls[j].vx) * side > 0 { (balls[i].vx, balls[j].vx) = (balls[j].vx, balls[i].vx) }
        } }
    }

    /// The ball turns back into loose snow: a mound where it hit and crumbs flying off.
    private func shatter(_ b: Ball, on p: inout Drift, at c: Int) {
        let reach = max(3, Int(b.radius * 1.5 / Drift.columnWidth))
        let columns = ((c - reach)...(c + reach)).filter { p.h.indices.contains($0) && p.exposed[$0] }
        func weight(_ i: Int) -> Float { let u = Float(i - c) / Float(reach + 1); return 1 - u * u }
        let sum = columns.reduce(0) { $0 + weight($1) }
        for i in columns { p.h[i] += b.snow * 0.5 * weight(i) / sum }
        let surface = p.y - (columns.map { p.h[$0] }.max() ?? 0), n = max(3, min(14, Int(b.radius * 0.6)))
        for _ in 0..<n {
            let share = b.snow * 0.5 / Float(n), size = max(3, min(9, Int((share * 1.2).squareRoot()))), way = Float.random(in: -1...1)
            chunks.append(Chunk(x: b.x + way * b.radius - Float(size), y: surface - .random(in: 4...(6 + b.radius)), vx: b.vx * 0.4 + way * 150,
                                vy: .random(in: -240 ... -60), spin: way * 6, h: dome(share, size)))
        }
    }

    private func dome(_ snow: Float, _ n: Int) -> [Float] {
        let h = (0..<n).map { c in let u = (Float(c) + 0.5) / Float(n) * 2 - 1; return 1 - u * u }
        return h.map { $0 * snow / h.reduce(0, +) }
    }

    private func dropOverhang(_ p: inout Drift) {
        let gap: Float = p.spills ? 28 : 6
        if p.overhang.right > 50 { dropClump(p.overhang.right, x: p.x + Float(p.h.count) * Drift.columnWidth + gap, p.y, vx: 50); p.overhang.right = 0 }
        if p.overhang.left > 50 { dropClump(p.overhang.left, x: p.x - gap, p.y, vx: -50); p.overhang.left = 0 }
    }

    /// Overhanging snow breaks off once it reaches out too far or the sliding stops.
    private func dropLips(_ p: inout Drift) {
        let stopped = abs(p.slip) <= 1
        if p.lips.left[0] > 0.8 || stopped, p.lips.left.contains(where: { $0 > 0 }) {
            dropLip(p.lips.left, x: p.x - Float(Drift.lip) * Drift.columnWidth, p, spin: -0.7)
            p.lips.left = Array(repeating: 0, count: Drift.lip)
        }
        if p.lips.right[Drift.lip - 1] > 0.8 || stopped, p.lips.right.contains(where: { $0 > 0 }) {
            dropLip(p.lips.right, x: p.x + Float(p.h.count) * Drift.columnWidth, p, spin: 0.7)
            p.lips.right = Array(repeating: 0, count: Drift.lip)
        }
    }

    private func dropLip(_ h: [Float], x: Float, _ p: Drift, spin: Float) {
        guard h.reduce(0, +) > 8 else { return }
        chunks.append(Chunk(x: x, y: p.y + 1, vx: p.snowVx * 0.6, vy: 0, spin: spin, h: h))
    }

    var isSliding: Bool { visible.contains { abs(drifts[$0]!.slip) > 1 } }

    private func dropClump(_ amount: Float, x: Float, _ y: Float, vx: Float) {
        let n = max(6, Int((amount * 2).squareRoot())), tall = amount / Float(n) * 1.5
        let h = (0..<n).map { i in let u = (Float(i) + 0.5) / Float(n) * 2 - 1; return tall * (1 - u * u) }
        chunks.append(Chunk(x: vx > 0 ? x : x - Float(n) * Drift.columnWidth, y: y + 1, vx: vx, vy: 0, spin: vx * 0.02, h: h))
    }

    func step(_ dt: Float) {
        time += dt
        let wind = 14 * sin(time / 11) + 9 * sin(time / 4.3)
        remainder += dt * intensity * width * 0.022
        while remainder >= 1 {
            remainder -= 1
            let r = 0.9 + 2.1 * pow(Float.random(in: 0...1), 2)
            flakes.append(Flake(x: .random(in: -60...(width + 60)), y: -5, vx: wind, vy: 40, r: r, phase: .random(in: 0...6.28), isInFront: .random(in: 0...1) < 0.35))
        }
        var i = 0
        while i < flakes.count {
            var f = flakes[i]
            let drag = min(1, dt * 2.5), before = f.y
            f.vx += (wind * (0.6 + f.r * 0.3) + 13 * sin(time * 1.3 + f.phase) - f.vx) * drag
            f.vy += (28 + f.r * 24 - f.vy) * drag
            if let m = mouse, abs(f.x - m.x) < 26, abs(f.y - m.y) < 26 {
                f.vx += (max(-600, min(600, m.vx)) - f.vx) * 0.15
                f.vy += (max(-600, min(600, m.vy)) - f.vy) * 0.15
            }
            f.x += f.vx * dt; f.y += f.vy * dt
            if hasLanded(f, before) || f.y > height + 10 || f.x < -90 || f.x > width + 90 {
                flakes.swapAt(i, flakes.count - 1); flakes.removeLast()
            } else { flakes[i] = f; i += 1 }
        }
        let falling = chunks
        chunks = []
        for b in falling { fall(b, dt) }
        for id in visible {
            drifts[id]!.slide(dt)
            dropLips(&drifts[id]!)
            drifts[id]!.settle()
            dropOverhang(&drifts[id]!)
        }
        ground.settle()
        for i in snowmen.indices { work(i, dt) }
        stepBalls(dt)
    }

    /// Whether the Dock is what one would stand on at `x`.
    private func isOnDock(_ x: Float) -> Bool {
        guard visible.contains(Self.dockID), let p = drifts[Self.dockID] else { return false }
        return x >= p.x - Self.dockCorner && x <= p.x + Float(p.h.count) * Drift.columnWidth + Self.dockCorner
    }

    /// Depth of the snow on the ground or on the Dock.
    func depth(at x: Float) -> Float {
        let p = isOnDock(x) ? drifts[Self.dockID]! : ground
        return p.h[max(0, min(p.h.count - 1, Int((x - p.x) / Drift.columnWidth)))]
    }

    /// Height of the snow's surface above the bottom of the screen.
    private func surface(at x: Float) -> Float { depth(at: x) + (isOnDock(x) ? height - drifts[Self.dockID]!.y : 0) }

    private func work(_ i: Int, _ dt: Float) {
        var man = snowmen[i]
        defer {
            // Hops up to the Dock and down again.
            let goal = max(surface(at: man.x - 12), surface(at: man.x + 12))
            man.lift = goal > man.lift ? min(goal, man.lift + 260 * dt) : max(goal, man.lift - 340 * dt)
            snowmen[i] = man
        }
        // Each has one half of the screen and clears it towards the nearest side.
        let side: Float = i == 0 ? -1 : 1
        let depth = snowToEdge(from: 0, 1) / Float(ground.h.count)
        let pace = max(1, min(4.5, depth / 1.8))   // hurry when there is a lot of snow

        if man.isPushing {
            let heap = isOnDock(man.x) ? shovel(man, &drifts[Self.dockID]!) : shovel(man, &ground)
            man.x += side * 45 * pace * (1 - 0.5 * min(1, heap / Snowman.strength)) * dt
            let isOutside = man.blade < -20 || man.blade > width + 20
            if isOutside || snowToEdge(from: man.blade - side * 25, side) < 15 {
                man.isPushing = false
                man.wantsToPush = false
                man.rest = depth > 5 ? 0 : .random(in: 3...6)
                if isOutside { man.target = (side < 0 ? 0 : width) - side * .random(in: 60...200) }
            }
        } else if let target = man.target {
            let way = target - man.x, stride = 55 * pace * dt
            if abs(way) > stride {
                man.facing = way > 0 ? 1 : -1
                man.x += man.facing * stride
            } else {
                man.target = nil
                man.isPushing = man.wantsToPush
                if man.isPushing { man.facing = side }
            }
        } else {
            man.rest -= dt
            if man.rest <= 0, let spot = nextSpot(side, from: man.x) {
                man.target = spot
                man.wantsToPush = true
            }
        }
    }

    /// Moves the snow the blade has reached to the front of it. Returns how much lies there.
    private func shovel(_ man: Snowman, _ p: inout Drift) -> Float {
        let step = man.facing > 0 ? 1 : -1
        let blade = Int(((man.blade - p.x) / Drift.columnWidth).rounded(.down))
        func isInside(_ c: Int) -> Bool { p.h.indices.contains(c) && p.exposed[c] }
        var heap: Float = 0
        for k in 1...60 where isInside(blade + k * step) { heap += p.h[blade + k * step] }
        var taken: Float = 0
        for k in 0..<13 where isInside(blade - k * step) {
            let part = min(p.h[blade - k * step], max(0, Snowman.strength - heap - taken))
            p.h[blade - k * step] -= part
            taken += part
        }
        heap += taken
        // Pile it up in front, as wide as a heap of that size would be.
        var c = blade + step, u: Float = 0
        let tall = (heap / 1.6).squareRoot() + 1
        while taken > 0, isInside(c), u < 1 {
            let part = min(taken, max(0, tall * (1 - u * u) - p.h[c]))
            p.h[c] += part
            taken -= part
            c += step; u += 1 / (2.4 * tall)
        }
        if taken > 0, isInside(c) { for k in 1...20 where isInside(blade + k * step) { p.h[blade + k * step] += taken / 20 } }
        // Past the end of the Dock it falls down. Past the end of the ground it is off the screen and gone.
        else if p.spills { if step > 0 { p.overhang.right += taken } else { p.overhang.left += taken } }
        return heap
    }

    private func snowToEdge(from x: Float, _ side: Float) -> Float {
        func sum(_ p: Drift) -> Float {
            let c = max(0, min(p.h.count - 1, Int((x - p.x) / Drift.columnWidth)))
            return (side < 0 ? 0...c : c...(p.h.count - 1)).reduce(0) { $0 + (p.exposed[$1] ? p.h[$1] : 0) }
        }
        return sum(ground) + (isOnDock(x) ? sum(drifts[Self.dockID]!) : 0)
    }

    /// Average depth where the shovel would go in.
    func snowAhead(of x: Float, _ facing: Float) -> Float {
        stride(from: Float(10), through: 70, by: 5).reduce(0) { $0 + depth(at: x + facing * $1) } / 13
    }

    /// The deepest snow in this half of the screen. `nil` if none is worth the walk.
    private func nextSpot(_ side: Float, from x: Float) -> Float? {
        let edge = side < 0 ? 0 : width
        let spots = stride(from: Float(80), through: width / 2 + 30, by: 30).map { edge - side * $0 }
        func score(_ spot: Float) -> Float { snowAhead(of: spot, side) - abs(spot - x) * 0.002 }
        return spots.filter { snowAhead(of: $0, side) > 1.5 }.max { score($0) < score($1) }
    }

    private func fall(_ old: Chunk, _ dt: Float) {
        var b = old
        b.vy = min(1000, b.vy + 900 * dt)
        b.x += b.vx * dt; b.y += b.vy * dt; b.angle += b.spin * dt
        for id in visible where land(&b, on: &drifts[id]!, from: old.y) { return }
        if land(&b, on: &ground, from: old.y) { return }
        if b.y > height + 60 { return }
        chunks.append(b)
    }

    /// The part that hits the edge stays there. Parts sticking out break off and keep falling.
    private func land(_ b: inout Chunk, on p: inout Drift, from before: Float) -> Bool {
        guard before <= p.y, b.y >= p.y - p.maxHeight * 2 else { return false }
        let offset = Int(((b.x - p.x) / Drift.columnWidth).rounded())
        let hits = b.h.indices.filter { p.h.indices.contains($0 + offset) && p.exposed[$0 + offset] }
        guard hits.contains(where: { b.y >= p.y - p.h[$0 + offset] }) else { return false }
        for j in hits { p.h[j + offset] = min(p.maxHeight * 2, p.h[j + offset] + b.h[j]) }
        for part in [b.h.indices.lowerBound..<hits.first!, (hits.last! + 1)..<b.h.count] where part.count > 3 {
            var new = b
            new.h = Array(b.h[part])
            new.x = b.x + Float(part.lowerBound) * Drift.columnWidth
            new.y = max(b.y, p.y + 1)
            new.spin += part.lowerBound == 0 ? -0.8 : 0.8
            chunks.append(new)
        }
        return true
    }

    private func hasLanded(_ f: Flake, _ before: Float) -> Bool {
        func hit(_ p: Drift) -> Int? {
            guard before <= p.y, f.y >= p.y - p.maxHeight - 4 else { return nil }
            let i = Int(((f.x - p.x) / Drift.columnWidth).rounded(.down))
            return p.h.indices.contains(i) && p.exposed[i] && f.y >= p.y - p.h[i] ? i : nil
        }
        for id in visible where !f.isInFront || id == Self.dockID {
            if let p = drifts[id], let i = hit(p) { drifts[id]!.add(f, at: i); return true }
        }
        if let i = hit(ground) { ground.add(f, at: i); return true }
        return false
    }
}

/// `Snowfall --test`
func selfTest() {
    let s = Snow(width: 1000, height: 700, top: 30)
    s.snowmen = []
    let back = Window(id: 1, x: 100, y: 300, width: 400, height: 200)
    let front = Window(id: 2, x: 300, y: 200, width: 400, height: 300)
    let full = Window(id: 3, x: 0, y: 30, width: 1000, height: 670)
    func run(_ seconds: Float, _ f: [Window], present: Set<UInt32> = [1, 2, 3]) {
        for _ in 0..<Int(seconds * 60) { _ = s.update(windows: f, dt: 1 / 60, exists: present.contains); s.step(1 / 60) }
    }
    func amount(_ id: UInt32) -> Float { s.drifts[id]?.h.reduce(0, +) ?? 0 }
    s.intensity = 4
    run(60, [front, back, full])
    precondition(amount(2) > 300, "snow settles on the front window")
    precondition(s.drifts[3] == nil, "no snow on a window right below the menu bar")
    let h = s.drifts[1]!.h
    precondition(h[20..<80].reduce(0, +) > 50 && h[120...].reduce(0, +) < 5, "a covered edge stays free of snow")
    precondition(s.drifts[2]!.h.allSatisfy { $0 >= 0 && $0 < 20 }, "height stays limited")
    precondition(s.ground.h.reduce(0, +) > 100, "snow settles on the ground")

    let earlier = amount(2)
    run(0.1, [back, full])
    precondition(amount(2) == earlier, "a minimized window keeps its snow")
    let narrow = Window(id: 2, x: 400, y: 200, width: 300, height: 300)
    run(0.02, [narrow, back, full])
    precondition(s.drifts[2]!.h.count == 143 && s.drifts[2]!.limit.count == 143 && s.drifts[2]!.exposed.count == 143, "resizing")

    // Dragging: gently the snow stays on, hard it slides against the motion and falls off.
    var x: Float = 400
    func drag(_ speed: Float, _ seconds: Float) {
        for _ in 0..<Int(seconds * 60) {
            x += speed / 60
            _ = s.update(windows: [Window(id: 2, x: x, y: 200, width: 300, height: 300), back, full], dt: 1 / 60, exists: { _ in true })
            s.step(1 / 60)
        }
    }
    func center() -> Float { let h = s.drifts[2]!.h; return zip(h.indices, h).reduce(0) { $0 + Float($1.0) * $1.1 } / amount(2) }
    s.intensity = 0
    run(2, [narrow, back, full])
    let resting = amount(2)
    drag(60, 1)
    precondition(s.chunks.isEmpty && amount(2) > resting * 0.97, "gentle dragging keeps the snow on")
    let centerBefore = center()
    drag(500, 0.15)
    precondition(center() < centerBefore - 3, "snow slides against the motion")
    drag(1400, 0.25)
    precondition(amount(2) < resting * 0.8 && !s.chunks.isEmpty, "a hard pull throws snow off")
    s.intensity = 4
    run(40, [narrow, back, full])
    s.intensity = 0

    let calm = amount(2), flakes = s.flakes.count, groundBefore = s.ground.h.reduce(0, +)
    for i in 0..<30 {
        let f = Window(id: 2, x: 400 + (i % 10 < 5 ? 1 : -1) * Float(i % 5) * 40, y: 200, width: 300, height: 300)
        _ = s.update(windows: [f, back, full], dt: 1 / 60, exists: { _ in true })
        s.step(1 / 60)
    }
    precondition(amount(2) < calm * 0.6, "shaking throws off snow")
    precondition(!s.chunks.isEmpty && s.flakes.count <= flakes, "shaken snow falls as chunks, not as flakes")
    let pieces = s.chunks.count
    _ = s.update(windows: [back, full], dt: 1 / 60, exists: { $0 != 2 })
    precondition(s.drifts[2] == nil && s.chunks.count >= pieces, "a closed window drops its snow")
    run(3, [back, full], present: [1, 3])
    precondition(s.chunks.isEmpty && s.ground.h.reduce(0, +) > groundBefore, "chunks land")

    // Mouse: left to right across the edge of window 1
    let total = amount(1), middle = s.drifts[1]!.h[40..<60].reduce(0, +)
    func rolled() -> Float { s.balls.reduce(0) { $0 + $1.snow } }
    _ = s.update(mouse: (150, 297), dt: 1 / 60)
    for x in stride(from: Float(150), through: 250, by: 10) { _ = s.update(mouse: (x, 297), dt: 1 / 60) }
    precondition(s.balls.count == 1 && s.balls[0].radius > 6, "the mouse rolls a snowball")
    precondition(s.drifts[1]!.h[40..<60].reduce(0, +) < middle * 0.5, "the ball picks up the snow")
    precondition(abs(amount(1) + rolled() - total) < total * 0.01, "no snow is lost while rolling")
    let ball = s.balls[0]
    run(3, [back, full])
    precondition(s.balls.count == 1 && s.balls[0].vx == 0 && s.balls[0].x > ball.x, "the ball rolls on and stops")
    s.balls[0].x = 109; s.balls[0].vx = -100
    let before = s.ground.h.reduce(0, +)
    run(6, [back, full])
    precondition(s.balls.isEmpty && s.chunks.isEmpty, "the ball falls off and bursts")
    precondition(s.ground.h.reduce(0, +) > before + ball.snow * 0.8, "a burst ball is normal snow again")

    for intensity in [Float(0.4), 1, 3] {
        let s = Snow(width: 1700, height: 1100, top: 30)
        s.intensity = intensity
        let dock = Window(id: Snow.dockID, x: 700, y: 1040, width: 300, height: 60)
        func step() { _ = s.update(windows: [dock], dt: 1 / 30, exists: { _ in true }); s.step(1 / 30) }
        func onDock() -> Float { s.drifts[Snow.dockID]!.h.reduce(0, +) }
        func total() -> Float {
            let o = s.drifts[Snow.dockID]!.overhang
            return zip(s.ground.h, s.ground.exposed).reduce(0) { $0 + ($1.1 ? $1.0 : 0) } + onDock() + o.left + o.right + s.chunks.reduce(0) { $0 + $1.h.reduce(0, +) }
        }
        step()
        var pushes = 0, deliveries = 0, waiting = true
        let start = s.snowmen.map(\.x)
        for _ in 0..<(300 * 30) {
            let before = s.snowmen
            step()
            for (man, old) in zip(s.snowmen, before) {
                if man.isPushing, !old.isPushing {
                    pushes += 1
                    precondition(s.snowAhead(of: man.x, man.facing) > 0.8, "snowmen only push where there is snow")
                }
                if old.isPushing, !man.isPushing, man.target != nil { deliveries += 1 }
            }
            waiting = waiting && max(s.ground.h.max()!, s.drifts[Snow.dockID]!.h.max()!) < 1.5
            if waiting { precondition(s.snowmen.map(\.x) == start, "snowmen wait while the ground is bare") }
        }
        precondition(pushes > 3 && deliveries > 3, "snowmen push snow over the side")
        var mean: Float = 0, bare = 0, dockDepth: Float = 0
        for _ in 0..<1800 {
            step()
            mean += total() / Float(s.ground.h.count) / 1800
            dockDepth += onDock() / Float(s.drifts[Snow.dockID]!.h.count) / 1800
            if zip(s.ground.h, s.ground.exposed).filter({ $0.0 < 0.4 && $0.1 }).count > 45 { bare += 1 }
        }
        if CommandLine.arguments.contains("-v") { print("intensity", intensity, "layer", mean, "on the Dock", dockDepth, "bare spots", Float(bare) / 1800, "pushes", pushes, "deliveries", deliveries) }
        precondition(mean > 1 && mean < 12, "snowmen keep a thin layer")
        precondition(dockDepth > 0.5, "snow lies on the Dock")
        precondition(bare > 900, "there are bare spots where they work")
        precondition(s.snowmen.allSatisfy { $0.x > 0 && $0.x < 1700 }, "snowmen stay on screen")

        // Without new snow: nothing vanishes on the way, it only leaves at the sides.
        s.intensity = 0
        for _ in 0..<600 where !(s.flakes.isEmpty && s.chunks.isEmpty) { step() }
        for _ in 0..<(300 * 30) {
            let before = total()
            step()
            let nearSide = s.snowmen.contains { $0.isPushing && ($0.blade < 120 || $0.blade > 1580) } || s.ground.h[2] + s.ground.h[s.ground.h.count - 3] > 0.01
            if !nearSide, s.flakes.isEmpty { precondition(abs(total() - before) < 6, "pushed snow is moved, not deleted") }
        }
        precondition(s.snowmen.allSatisfy { !$0.isPushing && $0.target == nil }, "snowmen take a break once everything is clear")
    }
    print("Self-test passed")
}
