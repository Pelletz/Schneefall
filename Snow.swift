// The simulation. Coordinates are points, origin at the top left of the screen, y pointing down.
import Foundation

struct Flake {
    var x, y, vx, vy, r, phase: Float
}

/// A piece of snow that broke off. It falls in the shape it had on the edge.
struct Chunk {
    /// Left end and bottom edge.
    var x, y, vx, vy: Float
    var angle: Float = 0
    var spin: Float = 0
    var h: [Float]
    let seed = Float.random(in: 0...500)
    /// Thrown by a snowman: flies off the screen instead of landing.
    var isThrown = false
    var width: Float { Float(h.count) * Drift.columnWidth }
}

/// Clears the ground, one shovel after the other.
struct Snowman {
    static let throwPhase: Float = 0.62
    var x: Float
    /// 1 to the right, -1 to the left.
    var facing: Float = 1
    /// Where the next stretch starts. `nil` while there is nothing to clear.
    var target: Float?
    var shovelsLeft = 0
    /// Position in the current shovelling move, 0 to 1.
    var phase: Float = 0
    var load: Float = 0
    var isShovelling: Bool { shovelsLeft > 0 }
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
        for i in 1..<h.count {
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
            h[i] += 0.04 * (left - 2 * old + h[i + 1])
            left = old
        }
        if abs(slip) <= 1 { h[0] = 0; h[h.count - 1] = 0 }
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
    private var time: Float = 0, remainder: Float = 0

    init(width: Float, height: Float, top: Float) {
        self.width = width; self.height = height; self.top = top
        ground = Drift(x: -30, y: height, width: width + 60, maxHeight: 30, wave: 1)
        snowmen = [0.25, 0.75].map { Snowman(x: width * $0) }
    }

    /// `windows` from front to back. `exists` tells closed windows from minimized ones or ones on another Space.
    /// Returns whether a window moved.
    func update(windows: [Window], dt: Float, exists: (UInt32) -> Bool) -> Bool {
        var moved = false
        visible = []
        let margin: Float = 7   // rounded window corners
        for (order, f) in windows.enumerated() {
            // A window right below the menu bar has no room for snow above it.
            guard f.y > top + 24, f.width > 80 else {
                if drifts[f.id] != nil { breakAll(f.id) }
                continue
            }
            let x = f.x + margin, columns = Int((f.width - 2 * margin) / Drift.columnWidth)
            var p = drifts[f.id] ?? Drift(x: x, y: f.y, width: f.width - 2 * margin, maxHeight: 17, wave: Float(f.id % 97))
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
        var pushed = push(&ground, from: old.x, to: new.x, y: new.y)
        for id in visible where push(&drifts[id]!, from: old.x, to: new.x, y: new.y) { pushed = true }
        return pushed
    }

    private func push(_ p: inout Drift, from: Float, to: Float, y: Float) -> Bool {
        let radius: Float = 8
        guard y > p.y - p.maxHeight * 2.5, y < p.y + 6 else { return false }
        func index(_ x: Float) -> Int { Int(((x - p.x) / Drift.columnWidth).rounded(.down)) }
        let a = max(0, index(min(from, to) - radius)), b = min(p.h.count - 1, index(max(from, to) + radius))
        guard a <= b else { return false }
        // Snow below the pointer stays.
        let remainder = max(0, p.y - y - 6)
        var amount: Float = 0
        for i in a...b where p.exposed[i] && p.h[i] > remainder { amount += p.h[i] - remainder; p.h[i] = remainder }
        guard amount > 0.01 else { return false }
        let right: Float = to > from ? 1 : to < from ? 0 : 0.5
        // Pile it up ahead of the mouse. What goes past the end collects and drops as a clump.
        for (share, start, direction) in [(right, b + 1, 1), (1 - right, a - 1, -1)] where share > 0 {
            var leftover = amount * share, i = start, profile = p.maxHeight * 1.6
            while leftover > 0, i > 0, i < p.h.count - 1 {
                let part = min(leftover, max(0, profile - p.h[i]))
                p.h[i] += part; leftover -= part
                i += direction; profile = max(p.maxHeight, profile - 0.5)
            }
            if direction > 0 { p.overhang.right += leftover } else { p.overhang.left += leftover }
        }
        if p.overhang.right > 50 { dropClump(p.overhang.right, x: p.x + Float(p.h.count) * Drift.columnWidth + 6, p.y, vx: 50); p.overhang.right = 0 }
        if p.overhang.left > 50 { dropClump(p.overhang.left, x: p.x - 6, p.y, vx: -50); p.overhang.left = 0 }
        return true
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
            flakes.append(Flake(x: .random(in: -60...(width + 60)), y: -5, vx: wind, vy: 40, r: r, phase: .random(in: 0...6.28)))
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
        }
        ground.settle()
        for i in snowmen.indices { work(i, dt) }
    }

    func groundHeight(at x: Float) -> Float {
        ground.h[max(0, min(ground.h.count - 1, Int((x - ground.x) / Drift.columnWidth)))]
    }

    private func work(_ i: Int, _ dt: Float) {
        var man = snowmen[i]
        // The more snow, the faster they work. That keeps a thin layer without ever clearing everything.
        let pace = max(0.35, min(3, ground.h.reduce(0, +) / Float(ground.h.count) / 4))
        if !man.isShovelling {
            guard let target = man.target ?? nextSpot(for: i, from: man.x) else { return }
            man.target = target
            let way = target - man.x, stride = 45 * max(1, pace) * dt
            if abs(way) > stride {
                man.facing = way > 0 ? 1 : -1
                man.x += man.facing * stride
            } else {
                man.target = nil
                man.phase = 0
                man.facing = snowAhead(of: man.x, 1) > snowAhead(of: man.x, -1) ? 1 : -1
                if snowAhead(of: man.x, man.facing) > 2 { man.shovelsLeft = .random(in: 5...9) }
            }
        } else {
            let before = man.phase
            man.phase += dt * pace
            if man.phase < 0.4 {
                let near = man.x + man.facing * 6, far = man.x + man.facing * 38
                for c in ground.h.indices {
                    let x = ground.x + Float(c) * Drift.columnWidth
                    guard x > min(near, far), x < max(near, far) else { continue }
                    let taken = ground.h[c] * min(1, dt * pace * 14)
                    ground.h[c] -= taken; man.load += taken
                }
            }
            if before < Snowman.throwPhase, man.phase >= Snowman.throwPhase, man.load > 4 {
                let n = 9, tall = min(9, man.load / 9)
                let h = (0..<n).map { c in let u = (Float(c) + 0.5) / Float(n) * 2 - 1; return tall * (1 - u * u) }
                chunks.append(Chunk(x: man.x - man.facing * 10 - 9, y: height - 44, vx: -man.facing * 80, vy: -170, spin: -man.facing * 3, h: h, isThrown: true))
            }
            if man.phase > 0.8 { man.x += man.facing * 26 * dt * pace / 0.2 }
            if man.phase >= 1 {
                man.phase = 0; man.load = 0; man.shovelsLeft -= 1
                if man.x < 40 || man.x > width - 40 || snowAhead(of: man.x, man.facing) < 2 { man.shovelsLeft = 0 }
            }
        }
        snowmen[i] = man
    }

    /// Average depth where the next shovel would go in.
    func snowAhead(of x: Float, _ facing: Float) -> Float {
        stride(from: Float(8), through: 36, by: 4).reduce(0) { $0 + groundHeight(at: x + facing * $1) } / 8
    }

    /// Deep snow close by, away from the other snowman. `nil` if no snow is worth the walk.
    private func nextSpot(for i: Int, from x: Float) -> Float? {
        func score(_ spot: Float) -> Float { max(snowAhead(of: spot, 1), snowAhead(of: spot, -1)) - abs(spot - x) * 0.006 }
        return stride(from: Float(50), through: width - 50, by: 40).filter { spot in
            max(snowAhead(of: spot, 1), snowAhead(of: spot, -1)) > 4 && !snowmen.indices.contains {
                $0 != i && min(abs(snowmen[$0].x - spot), abs((snowmen[$0].target ?? snowmen[$0].x) - spot)) < width * 0.2
            }
        }.max { score($0) < score($1) }
    }

    private func fall(_ old: Chunk, _ dt: Float) {
        var b = old
        b.vy = min(1000, b.vy + 900 * dt)
        b.x += b.vx * dt; b.y += b.vy * dt; b.angle += b.spin * dt
        if !b.isThrown { for id in visible where land(&b, on: &drifts[id]!, from: old.y) { return } }
        if !b.isThrown, land(&b, on: &ground, from: old.y) { return }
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
        for id in visible {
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
    _ = s.update(mouse: (150, 297), dt: 1 / 60)
    for x in stride(from: Float(150), through: 250, by: 10) { _ = s.update(mouse: (x, 297), dt: 1 / 60) }
    precondition(s.drifts[1]!.h[40..<60].reduce(0, +) < middle * 0.1, "the mouse clears snow")
    precondition(abs(amount(1) - total) < total * 0.01, "pushed snow is not lost")
    for x in stride(from: Float(250), through: 90, by: -10) { _ = s.update(mouse: (x, 297), dt: 1 / 60) }
    precondition(!s.chunks.isEmpty, "snow pushed past the end falls")

    for intensity in [Float(0.4), 1, 3] {
        let s = Snow(width: 1700, height: 1100, top: 30)
        s.intensity = intensity
        var started = false, waiting = true
        let start = s.snowmen.map(\.x)
        for _ in 0..<(300 * 30) {
            let before = s.snowmen.map(\.isShovelling)
            s.step(1 / 30)
            for (man, was) in zip(s.snowmen, before) where man.isShovelling && !was {
                let ahead = s.snowAhead(of: man.x, man.facing)
                precondition(ahead > 1.8, "snowmen only shovel where there is snow")
                started = true
            }
            waiting = waiting && s.ground.h.max()! < 4
            if waiting { precondition(s.snowmen.map(\.x) == start, "snowmen wait while the ground is bare") }
        }
        precondition(started, "snowmen start once there is snow")
        var mean: Float = 0, bare = 0
        for _ in 0..<1800 {
            s.step(1 / 30)
            mean += s.ground.h.reduce(0, +) / Float(s.ground.h.count) / 1800
            if s.ground.h.filter({ $0 < 0.4 }).count > 20 { bare += 1 }
        }
        if CommandLine.arguments.contains("-v") { print("intensity", intensity, "layer", mean, "bare spots", Float(bare) / 1800) }
        precondition(mean > 1 && mean < 12, "snowmen keep a thin layer")
        precondition(bare > 1200, "there are bare spots where they work")
        precondition(s.snowmen.allSatisfy { $0.x > 0 && $0.x < 1700 }, "snowmen stay on screen")
    }
    print("Self-test passed")
}
