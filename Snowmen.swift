// What the snowmen do. Everything they do moves real snow of the simulation.

import Foundation

/// One animation. `SnowmanLayer` draws it.
enum Pose: CaseIterable {
    // passing the time
    case breathe, look, wave, hop, catchFlake, juggle, dance, sleep, cocoa, snowAngel, sneeze, guitar, yawn, hatTrick
    // getting around
    case walk, hurry, sneak, slip
    // clearing snow
    case push, toss, kick, blow, snowblower, bellySlide, sweep, spin, roll, eat, full, spit
    // fooling around
    case lift, throwBall, dodge, splat, dizzy, buried, digOut, shakeOff, angry, shakeFist, laugh, boo, scared, cry, hug, highFive
    // up to the windows and down again
    case ladder, rope, plungers, jetpack, balloon, pullUp, inCannon, shot, bounce, beckon, notice, dive, headfirst, umbrella, panic, flat, cheer
    // together
    case hold, shake

    static let pastimes: [Pose] = [.look, .wave, .hop, .catchFlake, .juggle, .dance, .sleep, .cocoa, .snowAngel, .sneeze, .guitar, .yawn, .hatTrick]
    static let framesPerSecond: Float = 8
    var length: Int {
        switch self {
        case .sleep, .hatTrick: 24
        case .breathe, .look, .catchFlake, .cocoa, .sneeze, .yawn, .flat, .inCannon: 16
        case .hop, .juggle, .dance, .snowAngel, .guitar, .slip, .toss, .dizzy, .digOut, .pullUp, .splat, .spit, .notice, .scared, .boo: 8
        default: 4
        }
    }
    /// Stops at the last picture instead of starting over.
    var playsOnce: Bool { [.slip, .digOut, .pullUp, .inCannon, .throwBall, .flat, .notice, .scared, .boo, .splat].contains(self) }
}

enum Method: CaseIterable { case push, toss, kick, blow, snowblower, bellySlide, sweep, spin, roll, eat }
enum Climb: CaseIterable { case ladder, rope, plungers, jetpack, balloon, cannon, trampoline }
enum Descent: CaseIterable { case climb, umbrella, jetpack, cushion, leap }

/// Snowmen follow a list of these.
enum Step {
    case walk(Float, Pose = .walk)
    case face(Float)
    case act(Pose, Float)
    /// Clears the way to the side he is facing.
    case clear(Method)
    /// Rolls a ball of this much snow, lifts it and throws it at someone.
    case grab(Float), lift, throwBall(at: Int)
    case approach(Int, Pose), scare(Int), meet(Int, Pose)
    /// Digs someone out, pushes along with him, steadies his ladder or shakes him off it.
    case rescue(Int), assist(Int), holdLadder(Int), shakeLadder(Int)
    case climb(UInt32, side: Float, Climb)
    /// Once across the whole window, from one side to the other.
    case clearWindow(UInt32, side: Float, with: Method)
    case goDown(UInt32, side: Float), descend(UInt32, side: Float, Descent)
    case callHelp(at: Float), leap(to: Float), fall(Pose)
    /// Pushes snow together for someone to jump into.
    case pile(Float)
    case leave
}

struct Snowman {
    static let height: Float = 57
    let id: Int
    /// Hat and scarf.
    let style: Int
    /// The window he was called for, until it is clear.
    var window: UInt32?
    var x: Float
    /// 1 to the right, -1 to the left.
    var facing: Float = 1
    /// Height of the feet above the bottom of the screen.
    var y: Float = 0
    var vx: Float = 0, vy: Float = 0
    /// The drift he stands on, `nil` while climbing or in the air.
    var place: UInt32? = Snow.groundID
    /// Where that window was, to move along with it.
    var windowX: Float?
    var pose = Pose.breathe, poseTime: Float = 0
    var script: [Step] = [], stepTime: Float = 0
    /// How deep he is stuck in the snow.
    var sunk: Float = 0
    /// Snow in his hands, his machine or his belly.
    var load: Float = 0
    var ball: Int?
    var phase = 0
    /// How often snowballs went back and forth.
    var feud = 0
    var prop: Prop?
    var isGone = false
    /// Snow that just fell on his head.
    var snowedOn: Float = 0
    /// How fast he is moving sideways.
    var speed: Float = 0
    /// The heap in front of his shovel.
    var heap: Float = 0
    /// Until then nobody bothers him again.
    var calm: Float = 0
    /// Someone already looks after his ladder.
    var isTended = false

    /// What he climbs on.
    struct Prop: Equatable { var climb: Climb; var x, bottom, top: Float; var facing: Float = 1 }

    var isIdle: Bool {
        guard id < 2, isAvailable, calm <= 0, case .act(let pose, _)? = script.first else { return false }
        return pose == .breathe || Pose.pastimes.contains(pose)
    }
    /// Drops his work when someone needs him.
    var canHelp: Bool {
        guard id < 2, place == Snow.groundID, sunk == 0, feud == 0 else { return false }
        switch script.first {
        case .clear: return true
        case .walk(_, let pose): return pose == .walk
        default: return isIdle
        }
    }
    /// On a ladder or rope someone at the bottom can reach.
    var isOnLadder: Bool {
        guard case .climb? = script.first, place == nil, let prop else { return false }
        return prop.climb == .ladder || prop.climb == .rope
    }
    var isClearing: Bool { if case .clear? = script.first { true } else { false } }
    /// Free to be teased or asked for help.
    var isAvailable: Bool { place == Snow.groundID && ball == nil && load == 0 && sunk == 0 && feud == 0 }
}

extension Snow {
    // MARK: Snow in the hand

    private func column(_ p: Drift, _ x: Float) -> Int { Int(((x - p.x) / Drift.columnWidth).rounded(.down)) }
    private func end(_ p: Drift) -> Float { p.x + Float(p.h.count) * Drift.columnWidth }

    func depth(at x: Float, on p: Drift) -> Float { p.h[max(0, min(p.h.count - 1, column(p, x)))] }
    func depth(at x: Float) -> Float { depth(at: x, on: ground) }

    private func sum(_ p: Drift, from x: Float, _ side: Float) -> Float {
        let c = max(0, min(p.h.count - 1, column(p, x)))
        return side < 0 ? p.h[...c].reduce(0, +) : p.h[c...].reduce(0, +)
    }

    /// Takes up to `most` out of the snow between two points.
    private func take(_ p: inout Drift, _ a: Float, _ b: Float, most: Float) -> Float {
        let from = max(0, column(p, min(a, b))), to = min(p.h.count - 1, column(p, max(a, b)))
        guard from <= to else { return 0 }
        let there = p.h[from...to].reduce(0, +)
        guard there > 0 else { return 0 }
        let share = min(1, most / there)
        for c in from...to { p.h[c] *= 1 - share }
        return there * share
    }

    /// Lets go of loose snow. `y` counts from the bottom of the screen.
    private func fling(_ snow: Float, x: Float, y: Float, vx: Float, vy: Float) {
        guard snow > 0.5 else { return }
        let n = max(4, min(24, Int((snow * 1.2).squareRoot())))
        chunks.append(Chunk(x: x - Float(n), y: height - y, vx: vx, vy: -vy, spin: vx * 0.012, h: dome(snow, n)))
    }

    /// Moves the snow behind the blade to the front of it. Returns the size of the heap and what fell over the end.
    private func shovel(_ p: inout Drift, blade x: Float, _ facing: Float, strength: Float) -> (heap: Float, spilled: Float) {
        let step = facing > 0 ? 1 : -1, blade = column(p, x)
        func isInside(_ c: Int) -> Bool { p.h.indices.contains(c) }
        var heap: Float = 0, taken: Float = 0
        for k in 1...60 where isInside(blade + k * step) { heap += p.h[blade + k * step] }
        for k in 0..<13 where isInside(blade - k * step) {
            let part = min(p.h[blade - k * step], max(0, strength - heap - taken))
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
        if taken > 0, isInside(c) {
            for k in 1...20 { if isInside(blade + k * step) { p.h[blade + k * step] += taken / 20 } }
            taken = 0
        }
        return (heap, taken)
    }

    // MARK: Every frame

    func stepSnowmen(_ dt: Float) {
        callClimber(dt)
        for i in snowmen.indices {
            let before = snowmen[i].x
            work(i, dt)
            snowmen[i].speed += ((snowmen[i].x - before) / dt - snowmen[i].speed) * 0.3
        }
        affect(dt)
        for man in snowmen where man.isGone { drop(man) }
        snowmen.removeAll { $0.isGone }
    }

    /// Someone who gets interrupted lets go of everything.
    private func drop(_ man: Snowman) {
        if let k = balls.firstIndex(where: { $0.id == man.ball }) { balls[k].isHeld = false; balls[k].on = nil; balls[k].thrower = man.id }
        fling(man.load, x: man.x + man.facing * 24, y: man.y + 12, vx: man.facing * 30, vy: 40)
    }

    func interrupt(_ i: Int, _ script: [Step]) {
        drop(snowmen[i])
        snowmen[i].ball = nil; snowmen[i].load = 0; snowmen[i].phase = 0
        snowmen[i].stepTime = 0
        // A climber goes on afterwards.
        snowmen[i].script = snowmen[i].place == Self.groundID && snowmen[i].id < 2 ? script : script + snowmen[i].script
    }

    private func index(_ id: Int) -> Int? { snowmen.firstIndex { $0.id == id } }

    private func work(_ i: Int, _ dt: Float) {
        var man = snowmen[i]
        defer { snowmen[i] = man }
        man.poseTime += dt; man.stepTime += dt
        if ![.buried, .headfirst, .digOut].contains(man.pose) { man.sunk = max(0, man.sunk - 120 * dt) }

        // Moves along with his window, unless it is torn away under his feet.
        if let place = man.place, place != Self.groundID {
            if let p = visible.contains(place) ? drifts[place] : nil, abs(p.vx) < 900, p.vy < 700 {
                let shift = p.x - (man.windowX ?? p.x)
                man.x += shift
                man.windowX = p.x
                // His ladder or rope stays at the window.
                if let x = man.prop?.x {
                    man.prop!.x = sideX(p, x + shift < p.x + Float(p.h.count) ? -1 : 1)
                    man.prop!.top = height - p.y
                }
                man.x = max(p.x + 8, min(end(p) - 8, man.x))
                man.y = height - p.y + depth(at: man.x, on: p)
            } else { startFalling(&man) }
        } else if man.place == Self.groundID {
            let goal = depth(at: man.x)
            man.y += max(-160 * dt, min(160 * dt, goal - man.y))
        }

        if man.script.isEmpty { man.script = man.id < 2 ? plan(man) : [.leave]; man.stepTime = 0 }
        guard let step = man.script.first else { return }
        let count = man.script.count
        if perform(step, &man, dt) {
            if !man.script.isEmpty, man.script.count >= count { man.script.removeFirst() }
            man.stepTime = 0; man.phase = 0
        }
    }

    private func set(_ man: inout Snowman, _ pose: Pose) {
        if man.pose != pose { man.pose = pose; man.poseTime = 0 }
    }

    private func startFalling(_ man: inout Snowman) {
        if let k = balls.firstIndex(where: { $0.id == man.ball }) { balls[k].isHeld = false; balls[k].on = nil }
        man.ball = nil; man.place = nil; man.windowX = nil; man.prop = nil; man.vx = 0; man.vy = 0; man.stepTime = 0
        man.script = [.fall(.panic), .act(.shakeFist, 1.5), .leave]
    }

    // MARK: What one does to the others

    private func affect(_ dt: Float) {
        for i in snowmen.indices {
            snowmen[i].calm -= dt
            snowmen[i].snowedOn = max(0, snowmen[i].snowedOn - 100 * dt)
            if snowmen[i].pose == .slip, snowmen[i].place == Self.groundID {
                snowmen[i].x = max(20, min(width - 20, snowmen[i].x + snowmen[i].vx * dt))
                snowmen[i].vx *= max(0, 1 - 2 * dt)
            }
        }
        for i in snowmen.indices {
            let man = snowmen[i]
            for j in snowmen.indices where j != i && snowmen[j].place == man.place && man.place != nil && snowmen[j].prop == nil {
                let ahead = (snowmen[j].x - man.x) * man.facing
                // The leaf blower blows others away too.
                if man.pose == .blow, ahead > 10, ahead < 130, snowmen[j].pose != .blow, snowmen[j].id < 2 {
                    snowmen[j].x = max(20, min(width - 20, snowmen[j].x + man.facing * 110 * (1 - ahead / 150) * dt))
                }
                // Whoever is in a rush bowls over whoever is in the way.
                if [.bellySlide, .hurry, .snowblower].contains(man.pose), man.place == Self.groundID, ahead > 0, ahead < 30, canTumble(snowmen[j]) {
                    interrupt(j, [.act(.slip, 1.1), .act(.dizzy, 1), .act(.shakeFist, 1.2)])
                    snowmen[j].vx = man.facing * 190; snowmen[j].calm = 8
                }
            }
            func nearest(_ reach: Float, _ isFree: (Snowman) -> Bool = { $0.canHelp }) -> Int? {
                snowmen.indices.filter { $0 != i && isFree(snowmen[$0]) && abs(snowmen[$0].x - man.x) < reach }.min { abs(snowmen[$0].x - man.x) < abs(snowmen[$1].x - man.x) }
            }
            if man.pose == .buried, man.poseTime > 0.4, !snowmen.contains(where: { if case .rescue(man.id)? = $0.script.last { true } else { false } }) {
                if let j = nearest(1200) { interrupt(j, [.act(.notice, 0.5), .rescue(man.id)]) }
            } else if man.id < 2, man.isClearing, man.pose == .push || man.pose == .sweep, man.place == Self.groundID, man.heap > 260, hands(man) == 0 {
                if let j = nearest(700, { $0.isIdle }), !snowmen[j].script.contains(where: { if case .assist = $0 { true } else { false } }) {
                    interrupt(j, [.act(.notice, 0.4), .assist(man.id), .act(.cheer, 1.5)])
                }
            } else if man.isOnLadder, !man.isTended, man.y > 30, man.prop!.top - man.y > 120, let j = nearest(900) {
                snowmen[i].isTended = true
                interrupt(j, Float.random(in: 0...1) < 0.3 ? [.shakeLadder(man.id), .act(.laugh, 2)] : [.act(.notice, 0.4), .holdLadder(man.id), .act(.cheer, 1.5)])
            }
        }
    }

    private func canTumble(_ man: Snowman) -> Bool {
        guard man.calm <= 0, man.sunk == 0, man.pose != .hurry, let step = man.script.first else { return false }
        if man.id < 2 { return true }
        switch step { case .walk, .leave: return true; default: return false }
    }

    /// How many push along with him.
    private func hands(_ man: Snowman) -> Float {
        Float(snowmen.filter { if case .assist(man.id)? = $0.script.first { $0.pose == .hold } else { false } }.count)
    }

    /// Down from the ladder. Once he has got over it, he tries again.
    private func shakeOff(_ i: Int, _ culprit: Int) {
        guard case .climb(let id, let side, _)? = snowmen[i].script.first, let p = drifts[id] else { return }
        let rest = snowmen[i].script
        startFalling(&snowmen[i])
        snowmen[i].script = [.fall(.panic)] + attack(snowmen[i], culprit, 350) + [.walk(sideX(p, side)), .face(-side)] + rest
    }

    // MARK: Ideas

    private var averageDepth: Float { ground.h.reduce(0, +) / Float(ground.h.count) }
    /// Hurry when there is a lot of snow.
    private var pace: Float { max(1, min(4.5, averageDepth / 1.8)) }

    private func plan(_ man: Snowman) -> [Step] {
        let side: Float = man.id == 0 ? -1 : 1, deep = averageDepth
        sinceMischief[man.id, default: 0] += 1
        // Half of the breaks end in mischief, unless there is too much to do.
        if let other = snowmen.first(where: { $0.id != man.id && $0.id < 2 }), other.isAvailable, deep < 7,
           sinceMischief[man.id]! > 1, Float.random(in: 0...1) < 0.5 {
            sinceMischief = [:]
            if let prank = mischief(man, other) { return prank }
        }
        if let spot = nextSpot(side, from: man.x) {
            let quick: [Method] = [.push, .snowblower, .bellySlide, .blow, .spin]
            let method = deep > 6 ? quick.randomElement()! : Bool.random() && Bool.random() ? .push : Method.allCases.randomElement()!
            var steps: [Step] = [.walk(spot), .face(side), .clear(method)]
            if deep < 5 { steps += [.walk((side < 0 ? 0 : width) - side * .random(in: 60...240)), .act(Pose.pastimes.randomElement()!, 3), .act(.breathe, 1)] }
            if Float.random(in: 0...1) < 0.06 { steps.insert(contentsOf: [.walk((man.x + spot) / 2), .act(.slip, 1.2), .act(.dizzy, 1)], at: 0) }
            return steps
        }
        return [.act(Pose.pastimes.randomElement()!, .random(in: 3...4)), .act(.breathe, 1.5)]
    }

    private func mischief(_ man: Snowman, _ other: Snowman) -> [Step]? {
        if averageDepth < 1 || Float.random(in: 0...1) < 0.25 {
            return [.approach(other.id, .sneak), .scare(other.id), .act(.laugh, 2.5)]
        }
        return attack(man, other.id, [150, 400, 900, 1400].randomElement()!)
    }

    /// Rolls a ball and throws it.
    func attack(_ man: Snowman, _ other: Int, _ snow: Float) -> [Step] {
        let half = width / 2
        return [.face(man.x < half ? 1 : -1), .grab(snow), .lift, .throwBall(at: other), .act(.laugh, 2.5)]
    }

    /// Average depth where work would begin.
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

    // MARK: Steps. Return whether the step is done.

    private func perform(_ step: Step, _ man: inout Snowman, _ dt: Float) -> Bool {
        let t = man.stepTime
        switch step {
        case .walk(let target, let pose):
            set(&man, pose)
            var target = target
            if let place = man.place, let p = drifts[place] { target = max(p.x + 8, min(end(p) - 8, target)) }   // the window may have moved
            return walk(&man, to: target, (pose == .sneak ? 34 : pose == .hurry ? 170 : 55 * pace) * dt)

        case .face(let side):
            man.facing = side
            return true

        case .act(let pose, let seconds):
            set(&man, pose)
            if pose == .digOut { man.sunk = max(0, man.sunk - man.sunk * 5 * dt) }
            return t > seconds

        case .clear(let method):
            return clear(method, &man, dt)

        case .grab(let snow):
            return grab(&man, snow, dt)

        case .lift:
            set(&man, .lift)
            guard let k = balls.firstIndex(where: { $0.id == man.ball }) else { return true }
            let u = min(1, t / 0.7), r = balls[k].radius
            balls[k].x = man.x + man.facing * (16 + r) * (1 - u)
            balls[k].y = height - man.y - (Snowman.height - 4) * u
            return t > 1.3

        case .throwBall(let id):
            guard let k = balls.firstIndex(where: { $0.id == man.ball }) else { return true }
            guard let j = index(id), snowmen[j].place != nil else { drop(man); man.ball = nil; return true }
            let goal = snowmen[j]
            man.facing = goal.x > man.x ? 1 : -1
            set(&man, .throwBall)
            guard t > 0.25 else { return false }
            let time = 0.4 + abs(goal.x - man.x) / 1000 + max(0, goal.y - man.y) / 550, drop = height - goal.y - 14 - balls[k].y
            // Most of the time the other one sees it coming, too late. Now and then he ducks.
            var aim = goal.x
            if goal.canHelp || goal.place != Self.groundID {
                let isDodging = goal.isAvailable && Float.random(in: 0...1) < 0.15
                interrupt(j, [.face(-man.facing)] + (isDodging ? [.act(.notice, max(0.1, time - 0.35)), .act(.dodge, 0.9), .act(.laugh, 2)] : [.act(.notice, time + 0.3)]))
            } else { aim += goal.speed * time }   // he is busy, so aim ahead of him
            balls[k].isHeld = false; balls[k].on = nil; balls[k].thrower = man.id
            balls[k].vx = (max(10, min(width - 10, aim)) - balls[k].x) / time
            balls[k].vy = drop / time - 450 * time
            man.ball = nil
            return true

        case .approach(let id, let pose):
            guard let j = index(id), snowmen[j].place == Self.groundID, t < 12 else { man.script = [.act(.look, 2)]; return false }
            set(&man, pose)
            let side: Float = man.x < snowmen[j].x ? -1 : 1
            if walk(&man, to: snowmen[j].x + side * 44, (pose == .sneak ? 90 : 110) * dt) { man.facing = -side; return true }
            return false

        case .scare(let id):
            set(&man, .boo)
            if man.phase == 0, let j = index(id), snowmen[j].isAvailable, abs(snowmen[j].x - man.x) < 80 {
                man.phase = 1
                interrupt(j, [.act(.scared, 1.2), .face(-man.facing), .act([.shakeFist, .cry, .angry].randomElement()!, 2)])
            }
            return t > 0.9

        case .meet(let id, let pose):
            guard let j = index(id), snowmen[j].place == Self.groundID, t < 14 else { return true }
            let side: Float = man.x < snowmen[j].x ? -1 : 1
            set(&man, .walk)
            guard walk(&man, to: snowmen[j].x + side * 40, 90 * dt) else { return false }
            man.facing = -side
            man.script = [.act(pose, 2.2), .act(.cheer, 1)]
            man.stepTime = 0
            interrupt(j, [.face(side), .act(pose, 2.2), .act(.cheer, 1)])
            snowmen[j].feud = 0; man.feud = 0
            return false

        case .rescue(let id):
            guard let j = index(id), snowmen[j].pose == .buried, t < 14 else { return true }
            let side: Float = man.x < snowmen[j].x ? -1 : 1
            if man.phase == 0 {
                set(&man, .hurry)
                if walk(&man, to: snowmen[j].x + side * 42, 230 * dt) { man.phase = 1; man.facing = -side }
                return false
            }
            set(&man, .toss)
            snowmen[j].sunk -= 26 * dt
            if Int(t * 2) != Int((t - dt) * 2) {
                fling(take(&ground, snowmen[j].x - 25, snowmen[j].x + 25, most: 60), x: man.x + side * 20, y: man.y + 40, vx: side * 200, vy: 260)
            }
            guard snowmen[j].sunk < 4 else { return false }
            let rest = Array(snowmen[j].script.dropFirst(3))   // buried, dig out, shake off
            snowmen[j].script = []
            interrupt(j, [.act(.shakeOff, 0.7), .face(side), .act(.highFive, 1.6)] + rest)
            man.script = [.act(.cheer, 0.7), .act(.highFive, 1.6)]
            man.stepTime = 0; man.phase = 0
            return false

        case .assist(let id):
            guard let j = index(id), snowmen[j].isClearing, t < 20 else { return true }
            let goal = snowmen[j].x - snowmen[j].facing * 32
            if man.phase == 0 {
                set(&man, .hurry)
                if walk(&man, to: goal, 190 * dt) { man.phase = 1 }
            } else {
                set(&man, .hold)
                man.facing = snowmen[j].facing; man.x = goal
            }
            return false

        case .holdLadder(let id), .shakeLadder(let id):
            guard let j = index(id), snowmen[j].isOnLadder, let prop = snowmen[j].prop, t < 20 else { return true }
            let side: Float = man.x < prop.x ? -1 : 1
            if man.phase == 0 {
                set(&man, .hurry)
                if walk(&man, to: prop.x + side * 26, 190 * dt) { man.phase = 1; man.stepTime = 0; man.facing = -side }
                return false
            }
            guard case .shakeLadder = step else { set(&man, .hold); return false }
            set(&man, .shake)
            snowmen[j].prop!.x += 4 * sinf(t * 38)
            guard t > 1.4 else { return false }
            shakeOff(j, man.id)
            return true

        case .climb(let id, let side, let climb):
            guard let p = visible.contains(id) ? drifts[id] : nil, abs(p.vx) < 900 else { startFalling(&man); return false }
            let top = height - p.y, foot = depth(at: man.x)
            if man.pose == .pullUp {
                let u = min(1, man.poseTime / 0.8), from = sideX(p, side), to = side < 0 ? p.x + 26 : end(p) - 26
                man.x = from + (to - from) * max(0, u * 2 - 1)
                man.y = top - 26 * (1 - min(1, u * 1.6))
                guard u >= 1 else { return false }
                man.place = id; man.windowX = p.x
                if climb == .jetpack || climb == .balloon || climb == .plungers { man.prop = nil }
                return true
            }
            if climb == .cannon || climb == .trampoline { return fly(climb, &man, p, id, side, dt) }
            man.place = nil
            // Nobody has ever steered a jetpack in a straight line.
            man.x = sideX(p, side) + (climb == .jetpack ? side * (14 + 13 * sinf(t * 5)) : 0); man.facing = -side
            // Plungers only stick to the window. Below it he needs a short ladder.
            let edge = height - p.bottom, needsLadder = climb == .plungers && edge > foot + 20
            man.prop = needsLadder ? .init(climb: .ladder, x: man.x, bottom: foot, top: edge + 15) : .init(climb: climb, x: man.x, bottom: foot, top: top)
            let pose: Pose = needsLadder && man.y < edge - 5 ? .ladder : [.ladder: .ladder, .rope: .rope, .plungers: .plungers, .jetpack: .jetpack][climb] ?? .balloon
            set(&man, pose)
            guard t > 0.6 else { return false }
            let speed: Float = climb == .jetpack ? 170 : pose == .plungers ? 60 : 80
            // Goes faster when someone holds the ladder.
            let isHeld = snowmen.contains { if case .holdLadder(man.id)? = $0.script.first { $0.pose == .hold } else { false } }
            man.y += max(speed, top / 9) * (isHeld ? 1.7 : 1) * dt
            if man.y >= top - 26 { set(&man, .pullUp) }
            return false

        case .clearWindow(let id, let side, let method):
            guard let p = visible.contains(id) ? drifts[id] : nil else { startFalling(&man); return false }
            func x(_ side: Float) -> Float { side < 0 ? p.x + 8 : end(p) - 8 }
            man.script = [.walk(x(side)), .face(-side), .clear(method), .walk(x(-side)), .act(.cheer, 1.5), .goDown(id, side: side)]
            man.stepTime = 0
            return false

        case .goDown(let id, let side):
            man.window = nil
            guard let p = visible.contains(id) ? drifts[id] : nil else { startFalling(&man); return false }
            man.script = wayDown(p, id, side, climbed: man.prop != nil)
            man.stepTime = 0
            return false

        case .descend(let id, let side, let way):
            guard let p = visible.contains(id) ? drifts[id] : nil else { startFalling(&man); return false }
            man.place = nil
            let floor = depth(at: man.x), top = height - p.y
            let goal = way == .climb ? sideX(p, side) : landing(p, side)
            man.x += max(-90 * dt, min(90 * dt, goal - man.x))
            if way != .climb { man.prop = nil } else if man.prop != nil { man.prop!.x = goal; man.prop!.top = top }
            switch way {
            case .climb:
                set(&man, man.prop?.climb == .rope ? .rope : .ladder)
                man.facing = -side
                man.y -= max(110, height / 8) * dt
            case .jetpack:
                set(&man, .jetpack); man.y -= max(130, top / 5) * dt
            default:
                set(&man, .umbrella)
                man.x += 14 * sinf(t * 2.4) * dt; man.y -= max(75, top / 9) * dt
            }
            guard man.y <= floor else { return false }
            man.y = floor; man.prop = nil; man.place = Self.groundID
            return true

        case .callHelp(let x):
            if man.phase == 0 {
                man.phase = 1; man.prop = nil
                // The two below can only help one at a time. The others jump anyway.
                if snowmen.contains(where: { $0.id != man.id && $0.id > 1 && $0.pose == .beckon }) { return true }
                for j in snowmen.indices where snowmen[j].id < 2 && snowmen[j].place == Self.groundID && snowmen[j].sunk == 0 {
                    snowmen[j].feud = 0
                    let from: Float = snowmen[j].id == 0 ? -1 : 1
                    // Goes far enough out to come back with a decent heap.
                    var start = x + from * 200
                    while start > 40, start < width - 40, abs(start - x) < 900, abs(sum(ground, from: start, 1) - sum(ground, from: x, 1)) < 600 { start += from * 40 }
                    interrupt(j, [.act(.notice, 1), .walk(max(20, min(width - 20, start)), .hurry), .face(-from), .pile(x), .act(.beckon, 20)])
                }
            }
            set(&man, .beckon)
            let isReady = snowAhead(of: x - 40, 1) > 11
            let isComing = snowmen.contains { man in man.script.contains { if case .pile = $0 { true } else { false } } }
            return t > 2 && (isReady && !isComing || !isComing && t > 4 || t > 30)

        case .leap(let x):
            let fall = (2 * (man.y + 30) / 900).squareRoot() + 0.26
            man.place = nil; man.prop = nil
            man.vy = 234; man.vx = (x - man.x) / fall
            man.facing = x > man.x ? 1 : -1
            for j in snowmen.indices where snowmen[j].id < 2 && snowmen[j].pose == .beckon { interrupt(j, [.act(.notice, fall), .act(.cheer, 2.5)]) }
            return true

        case .fall(let pose):
            set(&man, pose)
            man.place = nil
            man.vy -= 900 * dt
            man.x = max(20, min(width - 20, man.x + man.vx * dt)); man.y += man.vy * dt
            let floor = depth(at: man.x)
            guard man.y <= floor, man.vy < 0 else { return false }
            land(&man)
            return false

        case .pile(let x):
            set(&man, .push)
            let blade = man.x + man.facing * 31
            let heap = shovel(&ground, blade: blade, man.facing, strength: 900).heap
            man.x += man.facing * 130 * (1 - 0.4 * min(1, heap / 900)) * dt
            return (blade - x) * man.facing > -26 || t > 14

        case .leave:
            set(&man, .walk)
            let goal = man.x < width / 2 ? -Float(60) : width + 60
            man.isGone = walk(&man, to: goal, 75 * dt)
            return false
        }
    }

    /// Up to the window in one go, out of a cannon or off a trampoline.
    private func fly(_ climb: Climb, _ man: inout Snowman, _ p: Drift, _ id: UInt32, _ side: Float, _ dt: Float) -> Bool {
        let foot = depth(at: man.x), top = height - p.y, isCannon = climb == .cannon
        /// Speed that just reaches this height.
        func speed(_ h: Float) -> Float { (1800 * max(10, h)).squareRoot() }
        func launch() {
            let goal = side < 0 ? p.x + 70 : end(p) - 70
            // High above the window, but not out of the screen.
            let over = max(25, min(90, height - top - Snowman.height))
            man.vy = speed(top + over - man.y)
            man.vx = (goal - man.x) / (man.vy / 900 + (over / 450).squareRoot())
            man.phase = 9
            set(&man, isCannon ? .shot : .bounce)
        }
        if man.prop == nil {
            man.facing = -side; man.vx = 0
            man.prop = .init(climb: climb, x: man.x, bottom: foot, top: foot, facing: man.facing)
            if isCannon { set(&man, .inCannon) } else { man.y = foot + 22; man.vy = speed(40); man.place = nil; set(&man, .bounce) }
        }
        if isCannon, man.phase == 0 {
            set(&man, .inCannon)
            guard man.stepTime > 2.2 else { return false }
            let loose = take(&ground, man.x - 40, man.x + 40, most: 160)
            for k in 0..<8 { fling(loose / 8, x: man.x + Float(k - 4) * 8, y: foot + 8, vx: Float(k * 2 - 7) * 35, vy: .random(in: 100...260)) }
            man.place = nil; man.y += 40
            launch()
        }
        man.vy -= 900 * dt
        man.x += man.vx * dt; man.y += man.vy * dt
        if man.phase < 9 {   // still bouncing, higher every time
            if man.vy < 0, man.y <= foot + 22 {
                man.y = foot + 22; man.phase += 1
                if man.phase == 3 { launch() } else { man.vy = speed(top * (man.phase == 1 ? 0.25 : 0.55)) }
            }
            return false
        }
        man.x = side < 0 ? min(man.x, end(p) - 20) : max(man.x, p.x + 20)
        guard man.vy < 0, man.y <= top + depth(at: man.x, on: p) else { return false }
        man.place = id; man.windowX = p.x; man.prop = nil; man.vx = 0; man.vy = 0
        man.script.insert(contentsOf: isCannon ? [.act(.splat, 0.8), .act(.shakeOff, 0.7), .act(.cheer, 1.2)] : [.act(.cheer, 1.2)], at: 1)
        man.script.removeFirst()
        man.stepTime = 0; man.phase = 0
        return false
    }

    private func walk(_ man: inout Snowman, to target: Float, _ stride: Float) -> Bool {
        let way = target - man.x
        if abs(way) <= stride { man.x = target; return true }
        man.facing = way > 0 ? 1 : -1
        man.x += man.facing * stride
        return false
    }

    // MARK: Clearing

    private func clear(_ method: Method, _ man: inout Snowman, _ dt: Float) -> Bool {
        guard let place = man.place else { return true }
        var p = place == Self.groundID ? ground : drifts[place]!
        let isGround = place == Self.groundID, side = man.facing, t = man.stepTime
        // The ground goes on a little past the screen, so snow really leaves it.
        let edge = side < 0 ? (isGround ? -20 : p.x) : (isGround ? width + 20 : end(p))
        func past(_ reach: Float) -> Bool { (man.x + side * reach - edge) * side >= 0 }
        let hurry = isGround ? pace : 2, left = sum(p, from: man.x - side * 5, side)
        // On a window he always goes to the end: snow he threw ahead may still be in the air.
        var isDone = t > (isGround ? 30 : 120) || isGround && left + man.load < 15
        func fallsOff(_ snow: Float) {
            guard !isGround else { return }   // off the screen and gone
            man.load += snow
            if man.load > 60 { fling(man.load, x: edge + side * 14, y: height - p.y, vx: side * 50, vy: 0); man.load = 0 }
        }

        switch method {
        case .push, .bellySlide, .sweep:
            let (pose, reach, strength, speed): (Pose, Float, Float, Float) =
                method == .push ? (.push, 31, 1000, 45) : method == .sweep ? (.sweep, 30, 650, 60) : (.bellySlide, 34, 800, 95)
            set(&man, pose)
            let help = hands(man)   // two push more, and faster
            let (heap, spilled) = shovel(&p, blade: man.x + side * reach, side, strength: isGround ? strength * (1 + help) : .infinity)
            man.heap = heap
            fallsOff(spilled)
            man.x += side * speed * hurry * (1 - 0.5 * min(1, heap / strength)) * (1 + 0.7 * help) * dt
            isDone = isDone || past(reach)

        case .blow:
            set(&man, .blow)
            man.x += side * 30 * hurry * dt
            // The wind carries the snow along, from the far end to the near one.
            let share = min(1, 6 * dt)
            for k in stride(from: 64, through: 12, by: -1) {
                let c = column(p, man.x) + k * Int(side), to = c + 8 * Int(side)
                guard p.h.indices.contains(c) else { continue }
                let part = p.h[c] * share
                p.h[c] -= part
                if p.h.indices.contains(to) { p.h[to] += part } else { fallsOff(part) }
            }
            if Int(t * 10) != Int((t - dt) * 10) {
                let x = man.x + side * .random(in: 40...110)
                fling(take(&p, x - 6, x + 6, most: 14), x: x, y: man.y + 10, vx: side * .random(in: 200...330), vy: .random(in: 80...200))
            }
            isDone = isDone || past(30)

        case .snowblower:
            set(&man, .snowblower)
            man.x += side * 42 * hurry * dt
            man.load += take(&p, man.x + side * 14, man.x + side * 46, most: isGround ? 500 * hurry * dt + 6 : .infinity)
            if Int(t * 12) != Int((t - dt) * 12) {
                let shot = min(man.load, isGround ? 90 : 200)
                fling(shot, x: man.x + side * 30, y: man.y + 40, vx: side * .random(in: 260...380), vy: .random(in: 280...380))
                man.load -= shot
            }
            isDone = isDone || past(34)

        case .toss, .kick:
            let isToss = method == .toss, beat: Float = (isToss ? 1 : 0.5) / max(1, hurry * 0.6)
            set(&man, isToss ? .toss : .kick)
            let u = (t / beat).truncatingRemainder(dividingBy: 1)
            man.poseTime = u * Float(man.pose.length) / Pose.framesPerSecond   // the picture keeps time with the snow
            if u < 0.35 { man.load += take(&p, man.x + side * 8, man.x + side * 44, most: max(0, (isToss ? isGround ? 190 : 900 : 220) - man.load) * min(1, 12 * dt)) }
            else if man.load > 0, u > 0.5 {
                // Over the heap in front of him, not against it.
                let wall = stride(from: Float(20), through: 110, by: 10).map { depth(at: man.x + side * $0, on: p) }.max()!
                fling(man.load, x: man.x + side * 26, y: man.y + (isToss ? 45 : 10 + wall), vx: side * .random(in: 260...380), vy: isToss ? 330 : 210)
                man.load = 0
            }
            // Kicks again until the way is clear.
            let foot = column(p, man.x + side * 20)
            let isBlocked = !isToss && isGround && p.h.indices.contains(foot) && p.h[foot] > 2
            if u > 0.7, !isBlocked { man.x += side * (isToss ? 26 : 20) / (0.3 * beat) * dt }
            isDone = isDone || past(20)

        case .spin:
            set(&man, .spin)
            man.x += side * 62 * hurry * dt
            man.load += take(&p, man.x - 18, man.x + side * 30, most: isGround ? 600 * dt * hurry + 6 : .infinity)
            if Int(t * 14) != Int((t - dt) * 14) {
                let shot = min(man.load, isGround ? 60 : 200), way: Float = isGround && Int.random(in: 0..<4) == 0 ? -1 : 1
                fling(shot, x: man.x + side * way * 20, y: man.y + .random(in: 10...45), vx: side * way * .random(in: 150...380), vy: .random(in: 120...360))
                man.load -= shot
            }
            isDone = isDone || past(16)

        case .eat:
            if man.phase == 0 {
                set(&man, .eat)
                man.x += side * 26 * hurry * dt
                man.load += take(&p, man.x + side * 8, man.x + side * 34, most: 420 * dt * hurry)
                if man.load > 700 || t > 12 || past(20) || left < 15 { man.phase = 1; set(&man, .full) }
            } else if man.phase == 1 {
                if man.poseTime > 1.2 { man.phase = 2; set(&man, .spit) }
            } else if Int(t * 14) != Int((t - dt) * 14) {
                let shot = min(man.load, 60)
                fling(shot, x: man.x + side * 24, y: man.y + 32, vx: side * .random(in: 380...560), vy: .random(in: 180...300))
                man.load -= shot
            }
            isDone = man.phase == 2 && man.load < 1 || t > 30

        case .roll:
            if man.ball == nil { makeBall(&man) }
            set(&man, .roll)
            guard let k = balls.firstIndex(where: { $0.id == man.ball }) else { return true }
            rollAlong(k, &man, &p, 62 * hurry * dt)
            if (balls[k].x - edge) * side > (isGround ? balls[k].radius : 0) || t > 30 {
                balls[k].isHeld = false; balls[k].vx = side * 60; balls[k].on = nil; balls[k].thrower = man.id
                man.ball = nil
                isDone = true
            } else { isDone = false }
        }
        if place == Self.groundID { ground = p } else { drifts[place] = p }
        // The rest goes over the edge, not back onto the window.
        if isDone { fling(man.load, x: isGround ? man.x + side * 24 : edge + side * 30, y: man.y + 10, vx: side * 60, vy: 60); man.load = 0 }
        return isDone
    }

    private func makeBall(_ man: inout Snowman) {
        ballCount += 1
        balls.append(Ball(x: man.x + man.facing * 18, y: height - man.y, snow: 1, on: man.place, id: ballCount, isHeld: true))
        man.ball = ballCount
    }

    /// Pushes a ball ahead that takes along all the snow in its way.
    private func rollAlong(_ k: Int, _ man: inout Snowman, _ p: inout Drift, _ way: Float) {
        man.x += man.facing * way
        let r = balls[k].radius
        balls[k].x = man.x + man.facing * (15 + r)
        balls[k].y = p.y
        balls[k].angle += man.facing * way / max(r, 3)
        balls[k].snow += take(&p, man.x + man.facing * 8, balls[k].x + man.facing * r * 0.5, most: Ball.maxSnow - balls[k].snow)
    }

    private func grab(_ man: inout Snowman, _ snow: Float, _ dt: Float) -> Bool {
        if man.ball == nil { makeBall(&man) }
        set(&man, .roll)
        guard let k = balls.firstIndex(where: { $0.id == man.ball }) else { return true }
        rollAlong(k, &man, &ground, 75 * dt)
        // Turns around at the side of the screen.
        if (man.x + man.facing * 90 - width / 2) * man.facing > width / 2 { man.facing *= -1 }
        guard balls[k].snow >= snow || man.stepTime > 9 else { return false }
        if balls[k].snow < 60 {   // not enough snow for a ball
            fling(balls[k].snow, x: balls[k].x, y: man.y + 8, vx: 0, vy: 30)
            balls.remove(at: k); man.ball = nil
            man.script = [.act(.look, 2)] + man.script.dropFirst(4)   // grab, lift, throw, laugh
            man.stepTime = 0; man.feud = 0
            return false
        }
        return true
    }

    // MARK: Snowball fights

    /// Someone was hit by a ball. The bigger it is, the deeper he is stuck.
    func hit(_ i: Int, by ball: Ball) {
        let r = ball.radius
        var steps: [Step]
        if r > 20, snowmen[i].place != Self.groundID {   // knocked off the window
            startFalling(&snowmen[i])
            return
        }
        if r < 13 { steps = [.act(.splat, 1), .act(.shakeOff, 0.7)] }
        else if r < 20 { steps = [.act(.splat, 0.4), .act(.dizzy, 2.2), .act(.shakeOff, 0.7)] }
        else {
            steps = [.act(.buried, r > 26 ? 3.5 : 2.5), .act(.digOut, 1), .act(.shakeOff, 0.8)]
            snowmen[i].sunk = min(48, r * 1.75)
            snowmen[i].pose = .buried; snowmen[i].poseTime = 0
        }
        guard snowmen[i].place == Self.groundID, snowmen[i].id < 2, let thrower = ball.thrower.flatMap(index), snowmen[thrower].id < 2, thrower != i else {
            interrupt(i, steps + [.act(.shakeFist, 1.5)])
            return
        }
        let round = snowmen[thrower].feud + 1, other = snowmen[thrower].id
        if round < 4, Float.random(in: 0...1) < 0.8 {
            // Revenge, and a bigger ball than the one he got.
            steps += [.act(.angry, 1.6)] + attack(snowmen[i], other, min(1500, ball.snow * 1.4 + 80))
            snowmen[i].feud = round; snowmen[thrower].feud = round
        } else {
            steps += [.act(.cry, 3)]
            snowmen[i].feud = 0; snowmen[thrower].feud = 0
            interrupt(thrower, [.act(.laugh, 2), .act(.look, 1), .meet(snowmen[i].id, Bool.random() ? .hug : .highFive)])
        }
        interrupt(i, steps)
    }

    /// Snow fell on someone's head. A lot of it buries him, and he knows who did it.
    func bury(_ i: Int, under snow: Float) {
        let man = snowmen[i]
        guard man.place != nil, man.sunk == 0, man.prop == nil else { return }
        snowmen[i].snowedOn += snow
        if man.place == Self.groundID, snowmen[i].snowedOn > 260, man.calm <= 0 {
            var steps: [Step] = [.act(.buried, 9), .act(.digOut, 1), .act(.shakeOff, 0.8), .act(.angry, 1.4)]
            let above = snowmen.filter { $0.place != nil && $0.place != Self.groundID && abs($0.x - man.x) < 350 }
            if man.id < 2, let culprit = above.min(by: { abs($0.x - man.x) < abs($1.x - man.x) }), Float.random(in: 0...1) < 0.6 {
                steps += attack(man, culprit.id, Bool.random() ? 400 : 1000)
            }
            snowmen[i].sunk = min(44, 20 + snowmen[i].snowedOn / 20); snowmen[i].snowedOn = 0; snowmen[i].calm = 25
            interrupt(i, steps)
            set(&snowmen[i], .buried)
        } else if man.isAvailable || man.place != Self.groundID, ![.splat, .shakeOff, .shakeFist].contains(man.pose), snow > 90 {
            interrupt(i, [.act(.splat, 0.9), .act(.shakeOff, 0.7), .act(.shakeFist, 1.4)])
        }
    }

    // MARK: The climber

    private func sideX(_ p: Drift, _ side: Float) -> Float { side < 0 ? p.x - 20 : end(p) + 20 }
    private func landing(_ p: Drift, _ side: Float) -> Float { max(45, min(width - 45, sideX(p, side) + side * 55)) }

    /// Someone comes in from the side for every window that carries too much snow.
    private func callClimber(_ dt: Float) {
        climberPause -= dt
        guard climberPause <= 0 else { return }
        climberPause = .random(in: 0.5...1.5)   // one after the other, not all in step
        for id in visible where !snowmen.contains(where: { $0.window == id }) {
            let p = drifts[id]!
            let snow = balls.reduce(p.h.reduce(0, +)) { $1.on == id ? $0 + $1.snow : $0 }
            guard p.h.count > 80, snow > 7 * Float(p.h.count), height - p.y > 120, abs(p.vx) < 1 else { continue }
            let sides = [Float(-1), 1].filter {
                let x = sideX(p, $0)
                return x > 20 && x < width - 20 && p.exposed[$0 < 0 ? 12 : p.exposed.count - 13]
            }
            guard let side = sides.min(by: { abs(sideX(p, $0) - width / 2) > abs(sideX(p, $1) - width / 2) }) else { continue }
            sendClimber(to: id, side: side, Climb.allCases.randomElement()!)
            return
        }
    }

    /// What works on a window: everything that takes all the snow along.
    static let windowMethods: [Method] = [.push, .toss, .blow, .snowblower, .bellySlide, .sweep, .spin]

    func sendClimber(to id: UInt32, side: Float, _ climb: Climb, with method: Method = windowMethods.randomElement()!) {
        guard let p = drifts[id] else { return }
        climberCount += 1
        let x = sideX(p, side), from = x < width / 2 ? -Float(40) : width + 40
        var man = Snowman(id: 1 + climberCount, style: 2 + climberCount % 2, x: from)
        man.window = id
        // Cannon and trampoline need a little distance.
        let start = max(45, min(width - 45, x + side * (climb == .cannon ? 150 : climb == .trampoline ? 45 : 0)))
        man.script = [.walk(start), .face(-side), .act(.notice, 1), .climb(id, side: side, climb), .clearWindow(id, side: side, with: method)]
        snowmen.append(man)
    }

    /// `start` is the side he came up. He leaves on the other one, unless there is no room or his ladder is needed.
    private func wayDown(_ p: Drift, _ id: UInt32, _ start: Float, climbed: Bool) -> [Step] {
        let way = nextDescent ?? Descent.allCases.filter { $0 != .climb || climbed }.randomElement()!
        let far = sideX(p, -start), climbs = way == .climb && climbed
        let side = climbs || far < 20 || far > width - 20 ? start : -start
        let x = landing(p, side), steps: [Step] = [.walk(side < 0 ? p.x + 8 : end(p) - 8), .face(side)]
        switch way {
        case .climb where climbed, .umbrella, .jetpack: return steps + [.descend(id, side: side, way), .act(.cheer, 1), .leave]
        case .cushion: return steps + [.callHelp(at: x), .leap(to: x), .fall(.dive)]
        default: return steps + [.act(.look, 1.5), .leap(to: x), .fall(.dive)]
        }
    }

    /// Soft or not, depending on how much snow is there.
    private func land(_ man: inout Snowman) {
        let snow = snowAhead(of: man.x - 40, 1)
        man.y = depth(at: man.x); man.place = Self.groundID; man.stepTime = 0; man.phase = 0
        let rest = man.script.count > 1 ? Array(man.script.dropFirst()) : [.leave]
        // Whoever stands below is a soft landing, and flat afterwards. The rest find it funny.
        for j in snowmen.indices where snowmen[j].id != man.id && snowmen[j].place == Self.groundID && snowmen[j].sunk == 0 && snowmen[j].prop == nil {
            let way = snowmen[j].x - man.x
            if abs(way) < 34, snowmen[j].calm <= 0 {
                interrupt(j, [.act(.flat, 1.6), .act(.dizzy, 1.2), .act(.angry, 1)]); snowmen[j].calm = 8
            } else if abs(way) < 450, snow <= 6, snowmen[j].isIdle {
                interrupt(j, [.face(way > 0 ? -1 : 1), .act(.laugh, 2.2)])
            }
        }
        let loose = take(&ground, man.x - 24, man.x + 24, most: 220)
        for k in 0..<8 { fling(loose / 8, x: man.x + Float(k - 4) * 6, y: man.y + 6, vx: Float(k * 2 - 7) * 28, vy: .random(in: 120...300)) }
        if snow > 6 {
            man.sunk = 30
            set(&man, .headfirst)
            man.script = [.act(.headfirst, 2.2), .act(.digOut, 1), .act(.shakeOff, 0.8), .act(.cheer, 1.5)] + rest
        } else {
            man.script = [.act(.flat, 2), .act(.dizzy, 1.5)] + rest
        }
    }
}

// MARK: Self-test

func testSnowmen() {
    let isVerbose = CommandLine.arguments.contains("-v"), tick: Float = 1 / 30
    func total(_ s: Snow) -> Float {
        s.ground.h.reduce(0, +) + s.drifts.values.reduce(0) { $0 + $1.h.reduce(0, +) } + s.chunks.reduce(0) { $0 + $1.h.reduce(0, +) }
            + s.balls.reduce(0) { $0 + $1.snow } + s.snowmen.reduce(0) { $0 + $1.load }
    }
    func quiet() -> Snow {
        let s = Snow(width: 1700, height: 1100, top: 30)
        s.intensity = 0; s.climberPause = .infinity
        return s
    }
    func fill(_ p: inout Drift, _ depth: Float) { for i in 8..<(p.h.count - 8) { p.h[i] = depth } }
    let window = Window(id: 7, x: 500, y: 500, width: 700, height: 300)

    for method in Method.allCases {
        // In the middle nothing gets lost, and at the side everything goes.
        var s = quiet()
        fill(&s.ground, 5)
        s.snowmen[0].x = 900; s.snowmen[1].x = 1500
        s.snowmen[0].script = [.face(-1), .clear(method), .act(.breathe, 99)]
        s.snowmen[1].script = [.act(.breathe, 99)]
        let all = total(s), ahead = { s.ground.h[15..<215].reduce(0, +) }
        for _ in 0..<60 { s.step(tick) }
        precondition(abs(total(s) - all) < all * 0.03, "\(method) loses no snow on the way")
        s = quiet()
        fill(&s.ground, 5)
        s.snowmen[0].x = 380
        s.snowmen[0].script = [.face(-1), .clear(method), .act(.breathe, 99)]
        s.snowmen[1].script = [.act(.breathe, 99)]
        let before = ahead()
        for _ in 0..<(40 * 30) { s.step(tick) }
        if isVerbose { print("\(method): \(Int(100 * ahead() / before)) % left") }
        precondition(ahead() < before * 0.75, "\(method) clears the ground")
        precondition(s.balls.isEmpty && s.snowmen[0].load == 0 && !s.snowmen[0].isClearing, "\(method) ends")
    }

    // Every way up and every way down.
    for (k, climb) in (Climb.allCases + Climb.allCases).enumerated() {
        let s = quiet(), side: Float = k % 2 == 0 ? -1 : 1
        func step() { _ = s.update(windows: [window], dt: tick, exists: { _ in true }); s.step(tick) }
        step()
        fill(&s.drifts[7]!, 12); fill(&s.ground, 3)
        let before = s.drifts[7]!.h.reduce(0, +)
        s.nextDescent = Descent.allCases[(k + k / 7) % 5]
        let method = Snow.windowMethods[k % Snow.windowMethods.count]
        s.sendClimber(to: 7, side: side, climb, with: method)
        var from = Float.infinity, to = -Float.infinity, sweeps = 0, wasClearing = false
        var seconds: Float = 0, poses = Set<Pose>()
        while s.snowmen.count > 2, seconds < 240 {
            let man = s.snowmen[2]
            poses.insert(man.pose)
            if man.isClearing { from = min(from, man.x); to = max(to, man.x); sweeps += wasClearing ? 0 : 1 }
            wasClearing = man.isClearing
            step(); seconds += tick
        }
        if isVerbose { print("\(climb) up, \(method) from \(Int(from)) to \(Int(to)), \(s.nextDescent!) down: \(Int(seconds)) s, \(Int(100 * s.drifts[7]!.h.reduce(0, +) / before)) % left, \(poses.count) animations") }
        precondition(s.snowmen.count == 2, "the climber leaves again")
        precondition(s.drifts[7]!.h.reduce(0, +) < before * 0.2, "the climber clears the window")
        precondition(sweeps == 1 && from < 550 && to > 1150, "he goes once from one side to the other")
        precondition(!poses.isDisjoint(with: [.pullUp, .shot, .bounce]), "the climber was up there")
    }

    // Helpers pile up enough snow for a soft landing.
    var soft = 0
    for k in 0..<10 {
        let s = quiet()
        func step() { _ = s.update(windows: [window], dt: tick, exists: { _ in true }); s.step(tick) }
        step()
        fill(&s.drifts[7]!, 3); fill(&s.ground, 3)
        s.nextDescent = .cushion
        s.sendClimber(to: 7, side: k % 2 == 0 ? -1 : 1, .jetpack)
        var isSoft = false
        for _ in 0..<3600 where s.snowmen.count > 2 { step(); isSoft = isSoft || s.snowmen.last!.pose == .headfirst }
        soft += isSoft ? 1 : 0
    }
    if isVerbose { print("soft landings: \(soft) of 10") }
    precondition(soft > 3, "the cushion is soft")

    // Balls lying around get cleared away too.
    let littered = quiet()
    fill(&littered.ground, 4)
    littered.balls = [Ball(x: 300, y: 1100, snow: 800, on: Snow.groundID, id: 99)]
    for _ in 0..<(240 * 30) { littered.step(tick) }
    precondition(!littered.balls.contains { $0.id == 99 }, "no ball stays forever")

    // The window is closed while someone is on it.
    let s = quiet()
    _ = s.update(windows: [window], dt: tick, exists: { _ in true })
    fill(&s.drifts[7]!, 12)
    s.sendClimber(to: 7, side: -1, .jetpack)
    for _ in 0..<3000 where s.snowmen[2].place != 7 { _ = s.update(windows: [window], dt: tick, exists: { _ in true }); s.step(tick) }
    var poses = Set<Pose>()
    for _ in 0..<1800 where s.snowmen.count > 2 { _ = s.update(windows: [], dt: tick, exists: { _ in false }); s.step(tick); poses.insert(s.snowmen.last!.pose) }
    precondition(poses.contains(.panic) && s.snowmen.count == 2, "he falls when the window disappears")

    // The bigger the ball, the deeper he is stuck. No fight lasts forever.
    for (snow, reaction, least) in [(150, .splat, 0), (500, .dizzy, 0), (1500, .buried, 40)] as [(Float, Pose, Float)] {
        var isHit = false, deepest: Float = 0
        for _ in 0..<12 where !isHit {   // sometimes he dodges
            let s = quiet()
            fill(&s.ground, 6)
            s.snowmen[1].script = [.act(.breathe, 60)]
            s.snowmen[0].script = s.attack(s.snowmen[0], 1, snow)
            for _ in 0..<900 { s.step(tick); isHit = isHit || s.snowmen[1].pose == reaction; deepest = max(deepest, s.snowmen[1].sunk) }
        }
        precondition(isHit && deepest >= least, "a ball of \(snow) hits")
    }

    // Snowballs on a window go down with the snow.
    for (k, method) in Snow.windowMethods.enumerated() {
        let s = quiet(), side: Float = k % 2 == 0 ? -1 : 1
        func step() { _ = s.update(windows: [window], dt: tick, exists: { _ in true }); s.step(tick) }
        step(); fill(&s.drifts[7]!, 6)
        for (n, x) in [Float(510), 700, 760, 1000, 1188].enumerated() { s.balls.append(Ball(x: x, y: 500, snow: Float(150 + n * 200), on: 7, id: 90 + n)) }
        s.sendClimber(to: 7, side: side, .jetpack, with: method)
        for _ in 0..<(150 * 30) where s.snowmen.count > 2 { step() }
        let left = s.balls.filter { $0.on == 7 }.count
        if isVerbose { print("balls after \(method): \(left)") }
        precondition(left == 0 && s.snowmen.count == 2, "no ball stays on the window")
    }

    // Every way up and down fits the height of the window, high up, low down and with nothing below.
    for (k, climb) in Climb.allCases.enumerated() { for (n, y) in [Float(70), 350, 900].enumerated() {
        let s = quiet()
        var w = Window(id: 7, x: 500, y: y, width: 700, height: 120)
        func step() { _ = s.update(windows: [w], dt: tick, exists: { _ in true }); s.step(tick) }
        step(); fill(&s.drifts[7]!, 9)
        s.nextDescent = Descent.allCases[(k + n) % 5]
        s.sendClimber(to: 7, side: 1, climb)
        var seconds: Float = 0, arrival: Float = 0, highest: Float = 0
        while s.snowmen.count > 2, seconds < 200 {
            step(); seconds += tick
            guard s.snowmen.count > 2 else { break }
            let man = s.snowmen[2]
            highest = max(highest, man.y)
            precondition(man.pose != .plungers || man.y > 1100 - w.y - w.height - 12, "plungers stick to the window, not to the air")
            if man.place == 7 {
                if arrival == 0 { arrival = seconds }
                w = Window(id: 7, x: min(560, w.x + 1), y: y, width: 700, height: 120)   // someone moves the window
                if let prop = man.prop { precondition(abs(prop.x - s.drifts[7]!.x - 706) < 3, "the ladder stays at the window") }
            }
            precondition(![.umbrella, .dive].contains(man.pose) || man.prop == nil, "nobody takes the ladder along through the air")
        }
        if isVerbose { print("\(climb) to \(Int(1100 - y)), \(s.nextDescent!) down: up after \(Int(arrival)) s, done after \(Int(seconds)) s, highest \(Int(highest))") }
        precondition(arrival > 0 && s.snowmen.count == 2, "he gets up and down")
        precondition(highest + Snowman.height < 1130, "nobody flies out of the screen")
    } }

    // What one does reaches the others. `seen` holds every pose of everyone.
    do {
        // Balls hit, even when the other one is busy and on the move.
        var hits = 0
        for _ in 0..<20 {
            let s = quiet()
            fill(&s.ground, 5)
            for _ in 0..<90 { s.step(tick) }
            s.interrupt(0, s.attack(s.snowmen[0], 1, 400))
            var time: Float = 0
            while time < 16, ![.splat, .buried].contains(s.snowmen[1].pose) { s.step(tick); time += tick }
            hits += time < 16 ? 1 : 0
        }
        if isVerbose { print("balls that hit: \(hits) of 20") }
        precondition(hits > 9, "balls hit")

        func run(_ s: Snow, _ windows: [Window], _ seconds: Float, until isDone: () -> Bool = { false }) -> (time: Float, seen: [Int: Set<Pose>]) {
            var time: Float = 0, seen: [Int: Set<Pose>] = [:]
            while time < seconds, !isDone() {
                _ = s.update(windows: windows, dt: tick, exists: { _ in true }); s.step(tick); time += tick
                for man in s.snowmen { seen[man.id, default: []].insert(man.pose) }
            }
            return (time, seen)
        }
        func report(_ text: String) { if isVerbose { print(text) } }

        var s = quiet()
        fill(&s.ground, 3)
        _ = run(s, [], 0.2)
        s.bury(0, under: 500)
        precondition(s.snowmen[0].pose == .buried, "a lot of snow buries him")
        let rescue = run(s, [], 12) { s.snowmen[0].sunk == 0 }
        report("rescued after \(rescue.time) s")
        precondition(rescue.seen[1]!.contains(.toss) && rescue.time < 8.5, "the other one digs him out")

        // Pushing a big heap goes faster with two.
        var times: [Float] = []
        for isAlone in [true, false] {
            s = quiet()
            if isAlone { s.snowmen.removeLast() } else { s.snowmen[1].x = 1000; s.snowmen[1].script = [.act(.breathe, 60)] }
            fill(&s.ground, 5)
            s.snowmen[0].x = 900; s.snowmen[0].script = [.face(-1), .clear(.push), .act(.sleep, 99)]
            let push = run(s, [], 40) { s.snowmen[0].pose == .sleep }
            times.append(push.time)
            precondition(isAlone || push.seen[1]!.contains(.hold), "the other one pushes along")
        }
        report("pushing alone \(times[0]) s, together \(times[1]) s")
        precondition(times[1] < times[0] * 0.85, "two are faster")

        // The ladder: held it is faster, shaken he falls, takes revenge and tries again.
        times = []
        for help in 0..<3 {
            s = quiet()
            _ = run(s, [window], tick)
            fill(&s.drifts[7]!, 9); fill(&s.ground, 4)
            s.sendClimber(to: 7, side: -1, .ladder)
            s.snowmen[2].isTended = true
            s.snowmen[0].x = 400; s.snowmen[0].script = [.act(.sleep, 99)]; s.snowmen[1].script = [.act(.sleep, 99)]
            _ = run(s, [window], 60) { s.snowmen[2].y > 60 }
            if help > 0 { s.interrupt(0, [help == 1 ? .holdLadder(2) : .shakeLadder(2), .act(.sleep, 99)]) }
            let climb = run(s, [window], 90) { s.snowmen[2].place == 7 }
            times.append(climb.time)
            precondition(s.snowmen[2].place == 7, "he gets up in the end")
            precondition(help < 2 || climb.seen[2]!.isSuperset(of: [.panic, .throwBall]) && climb.seen[0]!.contains(.flat), "he falls on the culprit and gets even")
        }
        report("ladder alone \(times[0]) s, held \(times[1]) s, shaken \(times[2]) s")
        precondition(times[1] < times[0] * 0.85 && times[2] > times[0], "holding helps, shaking does not")

        // Bowled over by the belly slider, blown away by the leaf blower.
        for method in [Method.bellySlide, .blow] {
            s = quiet()
            fill(&s.ground, 3)
            s.snowmen[0].x = 800; s.snowmen[0].script = [.face(-1), .clear(method)]
            s.snowmen[1].x = 730; s.snowmen[1].script = [.act(.sleep, 99)]
            let seen = run(s, [], 3).seen[1]!
            report("\(method) moves the other by \(730 - s.snowmen[1].x)")
            precondition(s.snowmen[1].x < 700 && seen.contains(.slip) == (method == .bellySlide), "\(method) moves the other one")
        }

        // A big ball from below knocks him off the window, a small one does not.
        for snow in [Float(400), 1100] {
            var hits = 0
            for _ in 0..<6 {
                s = quiet()
                _ = run(s, [window], tick)
                fill(&s.ground, 8)
                s.sendClimber(to: 7, side: -1, .jetpack)
                s.snowmen[2].x = 600; s.snowmen[2].place = 7; s.snowmen[2].script = [.act(.sleep, 99)]
                s.snowmen[0].script = s.attack(s.snowmen[0], 2, snow); s.snowmen[1].script = [.act(.sleep, 99)]
                let seen = run(s, [window], 20) { [.splat, .panic].contains(s.snowmen[2].pose) }.seen[2]!
                if seen.contains(snow > 1000 ? .panic : .splat) { hits += 1 }
            }
            report("ball of \(snow) up to the window: \(hits) of 6")
            precondition(hits > 2, "the ball reaches him")
        }
    }

    // Many full windows at once: everyone gets a climber of their own.
    let many = quiet()
    var windows: [Window] = []
    for k in 0..<6 { windows.append(Window(id: UInt32(20 + k), x: Float(120 + k % 3 * 520), y: k < 3 ? 250 : 650, width: 400, height: 200)) }
    _ = many.update(windows: windows, dt: tick, exists: { _ in true }); many.step(tick)
    for w in windows { fill(&many.drifts[w.id]!, 12) }
    many.climberPause = 0
    var crowd = 0, crowdTime: Float = 0
    repeat {
        _ = many.update(windows: windows, dt: tick, exists: { _ in true }); many.step(tick); crowdTime += tick
        crowd = max(crowd, many.snowmen.count - 2)
        let called = many.snowmen.compactMap(\.window)
        precondition(Set(called).count == called.count, "one climber per window")
    } while (many.snowmen.count > 2 || windows.contains { w in many.drifts[w.id]!.h.reduce(0, +) > 7 * Float(many.drifts[w.id]!.h.count) }) && crowdTime < 300
    var most: Float = 0
    for w in windows { let h = many.drifts[w.id]!.h; most = max(most, h.reduce(0, +) / Float(h.count)) }
    if isVerbose { print("six windows: \(crowd) climbers at once, \(many.climberCount) in all, \(Int(crowdTime)) s, fullest window \(most)") }
    precondition(crowd >= 6 && many.snowmen.count == 2 && most < 7, "every window gets cleared")

    for intensity in [Float(0.4), 1, 3] {
        let s = Snow(width: 1700, height: 1100, top: 30)
        s.intensity = intensity
        var poses = Set<Pose>(), mean: Float = 0, bare = 0, climbers = 0, longestFight = 0, isBare = true
        for k in 0..<(900 * 30) {
            _ = k % 3 == 0 ? s.update(windows: [window], dt: 0.1, exists: { _ in true }) : false
            s.step(tick)
            for man in s.snowmen {
                poses.insert(man.pose); longestFight = max(longestFight, man.feud); climbers = max(climbers, man.id - 1)
                precondition(man.x > -70 && man.x < 1770 && man.y >= -1 && man.y < 1100, "snowmen stay on screen")
            }
            isBare = isBare && s.ground.h.max()! < 1.5
            precondition(!isBare || !s.snowmen.contains { $0.isClearing }, "nothing to clear while the ground is bare")
            if k >= 300 * 30 {
                mean += s.ground.h.reduce(0, +) / Float(s.ground.h.count) / 18000
                if s.ground.h.filter({ $0 < 0.4 }).count > 45 { bare += 1 }
            }
        }
        if isVerbose { print("intensity \(intensity): layer \(mean), bare spots \(Float(bare) / 18000), climbers \(climbers), longest fight \(longestFight), \(poses.count) of \(Pose.allCases.count) animations, missing \(Pose.allCases.filter { !poses.contains($0) })") }
        precondition(mean > 0.8 && mean < 14, "snowmen keep a thin layer")
        precondition(bare > 6000, "there are bare spots where they work")
        precondition(longestFight < 5, "fights end")
        precondition(climbers > 0, "a full window calls the climber")
    }
}
