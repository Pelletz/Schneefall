import AppKit
import MetalKit

let shader = """
#include <metal_stdlib>
using namespace metal;
struct VertexOut { float4 pos [[position]]; float size [[point_size]]; float a; float depth; };
// Flake: x, y, radius, alpha
vertex VertexOut flakeV(uint i [[vertex_id]], constant float4 *v [[buffer(0)]], constant float4 &s [[buffer(1)]]) {
    float4 f = v[i];
    return { float4(f.x / s.x * 2 - 1, 1 - f.y / s.y * 2, 0, 1), (f.z * 2 + 2) * s.z, f.w, 0 };
}
fragment float4 flakeF(VertexOut p [[stage_in]], float2 uv [[point_coord]]) {
    float a = p.a * smoothstep(0.5, 0.18, length(uv - 0.5));
    return float4(0.97 * a, 0.985 * a, a, a);
}
// Snowball: x, y, radius, angle
vertex VertexOut ballV(uint i [[vertex_id]], constant float4 *v [[buffer(0)]], constant float4 &s [[buffer(1)]]) {
    float4 f = v[i];
    return { float4(f.x / s.x * 2 - 1, 1 - f.y / s.y * 2, 0, 1), (f.z * 2 + 4) * s.z, f.w, f.z };
}
// Snow surface, two float4 per vertex: x, y, alpha, depth below the surface | texture position u, v
struct SnowOut { float4 pos [[position]]; float a; float depth; float2 uv; };
vertex SnowOut driftV(uint i [[vertex_id]], constant float4 *v [[buffer(0)]], constant float4 &s [[buffer(1)]]) {
    float4 f = v[i * 2];
    return { float4(f.x / s.x * 2 - 1, 1 - f.y / s.y * 2, 0, 1), f.z, f.w, v[i * 2 + 1].xy };
}
static float hash(float2 p) {
    float3 q = fract(float3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
static float noise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3 - 2 * f);
    return mix(mix(hash(i), hash(i + float2(1, 0)), f.x), mix(hash(i + float2(0, 1)), hash(i + 1), f.x), f.y);
}
static float lumps(float2 p) { return noise(p * 0.11) * 0.6 + noise(p * 0.27) * 0.28 + noise(p * 0.6) * 0.12; }
fragment float4 driftF(SnowOut p [[stage_in]]) {
    // Lit from the upper left: lumps facing the light are bright, the others bluish.
    float light = (lumps(p.uv) - lumps(p.uv + float2(-1.6, 1.6))) * 2.6;
    float shade = saturate(0.30 + p.depth / 26 - light);
    float3 c = mix(float3(1, 1, 1), float3(0.66, 0.77, 0.93), shade * 0.85);
    c = mix(float3(1), c, smoothstep(0.0, 3.5, p.depth));          // bright crust
    c += (hash(floor(p.uv * 2)) - 0.5) * 0.07;                    // grain
    c += step(0.992, hash(floor(p.uv * 2) + 71)) * 0.25;               // glitter
    float a = p.a * smoothstep(-0.2, 0.9, p.depth + 1.1 - noise(p.uv * 0.8) * 1.3);   // fluffy rim
    return float4(saturate(c) * a, a);
}
fragment float4 ballF(VertexOut p [[stage_in]], float2 uv [[point_coord]]) {
    float r = p.depth;
    float2 q = (uv - 0.5) * (2 * r + 4) / r;                       // 1 at the rim
    float d = length(q);
    float3 n = float3(q, sqrt(saturate(1 - d * d)));
    float2 turned = float2(q.x * cos(p.a) + q.y * sin(p.a), q.y * cos(p.a) - q.x * sin(p.a));
    float2 t = turned * (1 + 0.35 * d * d) * r + 200;             // the texture rolls along, the light stays
    float bumps = (lumps(t * 1.6) - lumps(t * 1.6 + float2(-1.6, 1.6))) * 1.5;
    float light = dot(n, normalize(float3(-0.45, -0.65, 0.62)));
    float3 c = mix(float3(0.60, 0.70, 0.86), float3(1), saturate(0.42 + 0.62 * light + bumps));
    c += (hash(floor(t * 2)) - 0.5) * 0.06;
    float a = smoothstep(1 + 0.6 / r, 1 - 0.9 / r, d + (noise(turned * r * 0.5 + 90) - 0.5) * 0.6 / r);
    return float4(saturate(c) * a, a);
}
"""

private extension Window {
    init(id: UInt32, _ r: CGRect, in screen: CGRect) {
        self.init(id: id, x: Float(r.minX - screen.minX), y: Float(r.minY - screen.minY), width: Float(r.width), height: Float(r.height))
    }
}

/// Bounds of the Dock, in the same coordinates as the window list. Private function, but the only one that needs no permission.
let dockRect: () -> CGRect? = {
    typealias GetRect = @convention(c) (UnsafeMutablePointer<CGRect>) -> Void
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockGetRect") else { return { nil } }
    let get = unsafeBitCast(symbol, to: GetRect.self)
    return { var r = CGRect.zero; get(&r); return r.width > 80 ? r : nil }
}()

/// A transparent window over one screen that lets clicks through.
final class Stage: NSObject, MTKViewDelegate {
    let panel: NSPanel
    let snow: Snow
    private let screenRect: CGRect
    private let snowmen = [SnowmanLayer(topHat: true), SnowmanLayer(topHat: false)]
    private let queue: MTLCommandQueue
    private let flakePipeline, driftPipeline, ballPipeline: MTLRenderPipelineState
    private var lastFrame = CACurrentMediaTime(), lastPoll = 0.0, movingUntil = 0.0, fastUntil = 0.0

    init(_ screen: NSScreen, device: MTLDevice) throws {
        let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as! CGDirectDisplayID
        screenRect = CGDisplayBounds(displayID)
        snow = Snow(width: Float(screenRect.width), height: Float(screenRect.height),
                        top: Float(screen.frame.maxY - screen.visibleFrame.maxY))
        queue = device.makeCommandQueue()!
        let lib = try device.makeLibrary(source: shader, options: nil)
        func pipe(_ name: String) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: name + "V")
            d.fragmentFunction = lib.makeFunction(name: name + "F")
            let f = d.colorAttachments[0]!
            f.pixelFormat = .bgra8Unorm
            f.isBlendingEnabled = true
            f.sourceRGBBlendFactor = .one; f.sourceAlphaBlendFactor = .one
            f.destinationRGBBlendFactor = .oneMinusSourceAlpha; f.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor: d)
        }
        flakePipeline = try pipe("flake"); driftPipeline = try pipe("drift"); ballPipeline = try pipe("ball")

        panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(Int(CGWindowLevelForKey(.dockWindow)) + 1)   // above windows and the Dock, below menus
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        super.init()
        let view = MTKView(frame: CGRect(origin: .zero, size: screen.frame.size), device: device)
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.layer?.isOpaque = false
        (view.layer as? CAMetalLayer)?.maximumDrawableCount = 2   // saves a third of the memory
        view.preferredFramesPerSecond = 30
        view.delegate = self
        let content = NSView(frame: view.frame)
        content.wantsLayer = true
        content.addSubview(view)
        let figures = NSView(frame: view.frame)
        figures.wantsLayer = true
        snowmen.forEach { figures.layer!.addSublayer($0) }
        content.addSubview(figures)
        panel.contentView = content
        panel.setFrame(screen.frame, display: true)
        panel.orderFrontRegardless()
    }

    private func windows() -> [Window] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        let dock = isDockHere ? dockRect().map { [Window(id: Snow.dockID, $0, in: screenRect)] } ?? [] : []
        return dock + list.compactMap { w in
            guard w[kCGWindowLayer] as? Int == 0, (w[kCGWindowAlpha] as? Double ?? 1) > 0.1,
                  let id = w[kCGWindowNumber] as? UInt32, let b = w[kCGWindowBounds] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: b), r.width > 40, r.height > 40, r.intersects(screenRect) else { return nil }
            return Window(id: id, r, in: screenRect)
        }
    }

    /// The Dock takes away space at the bottom of the screen it is on, unless it hides itself.
    private var isDockHere: Bool { panel.screen.map { $0.visibleFrame.minY - $0.frame.minY > 5 } ?? false }

    /// Mouse position on this screen. While a button is down the user is dragging, not pushing.
    private func mouse() -> (x: Float, y: Float)? {
        guard NSEvent.pressedMouseButtons == 0, let position = CGEvent(source: nil)?.location, screenRect.contains(position) else { return nil }
        return (Float(position.x - screenRect.minX), Float(position.y - screenRect.minY))
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        // Poll the window list every frame only while something moves, otherwise ten times a second.
        if now < movingUntil || now - lastPoll > 0.1 {
            let moved = snow.update(windows: windows(), dt: Float(min(now - lastPoll, 0.1))) { id in
                !((CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [Any])?.isEmpty ?? true)
            }
            if moved { movingUntil = now + 0.4 }
            lastPoll = now
        }
        let dt = Float(min(now - lastFrame, 0.05))
        if snow.update(mouse: mouse(), dt: dt) || !snow.chunks.isEmpty || snow.isSliding || snow.isRolling { fastUntil = now + 0.4 }
        let rate = now < max(movingUntil, fastUntil) ? 60 : 30
        if view.preferredFramesPerSecond != rate { view.preferredFramesPerSecond = rate }   // setting it is expensive
        snow.step(dt)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (layer, man) in zip(snowmen, snow.snowmen) { layer.show(man, y: CGFloat(man.lift) - 1, dt: dt) }
        CATransaction.commit()
        lastFrame = now

        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let buffer = queue.makeCommandBuffer(), let enc = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var viewport = SIMD4<Float>(snow.width, snow.height, Float(view.drawableSize.width) / snow.width, 0)
        enc.setVertexBytes(&viewport, length: 16, index: 1)
        func render(_ v: [SIMD4<Float>], count: Int, _ pipe: MTLRenderPipelineState, _ type: MTLPrimitiveType) {
            guard !v.isEmpty, let b = view.device?.makeBuffer(bytes: v, length: v.count * 16) else { return }
            enc.setRenderPipelineState(pipe)
            enc.setVertexBuffer(b, offset: 0, index: 0)
            enc.drawPrimitives(type: type, vertexStart: 0, vertexCount: count)
        }
        var vertices: [SIMD4<Float>] = []
        for p in snow.visible.compactMap({ snow.drifts[$0] }) + [snow.ground] {
            // The snow leans back while it slides.
            let lean = max(-5, min(5, p.slip * 0.012)) / 15
            func add(_ h: [Float], _ exposed: [Bool]?, from first: Int) {
                triangles(h, exposed: exposed, seed: p.wave * 37 - p.travel + Float(first) * Drift.columnWidth, in: &vertices) { i, v in
                    SIMD2(p.x + Float(first + i) * Drift.columnWidth + lean * max(0, v), p.y - v)
                }
            }
            add(p.h, p.exposed, from: 0)
            if p.exposed.first! { add(p.lips.left + [p.h[0]], nil, from: -Drift.lip) }
            if p.exposed.last! { add([p.h.last!] + p.lips.right, nil, from: p.h.count - 1) }
        }
        for b in snow.chunks {
            // Rotated around its own center.
            let c = cos(b.angle), s = sin(b.angle), middle = b.width / 2, tall = (b.h.max() ?? 0) / 2
            triangles(b.h, exposed: nil, seed: b.seed, in: &vertices) { i, v in
                let u = Float(i) * Drift.columnWidth - middle, w = tall - v
                return SIMD2(b.x + middle + u * c - w * s, b.y - tall + u * s + w * c)
            }
        }
        render(vertices, count: vertices.count / 2, driftPipeline, .triangle)
        render(snow.balls.map { SIMD4($0.x, $0.y - $0.radius, $0.radius, $0.angle) }, count: snow.balls.count, ballPipeline, .point)
        render(snow.flakes.map { SIMD4($0.x, $0.y, $0.r, 0.55 + 0.15 * min($0.r, 3)) }, count: snow.flakes.count, flakePipeline, .point)
        enc.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    /// `position` turns a column and a height above the bottom edge into a point on the screen.
    private func triangles(_ h: [Float], exposed: [Bool]?, seed: Float, in v: inout [SIMD4<Float>], position: (Int, Float) -> SIMD2<Float>) {
        func vertex(_ i: Int, _ height: Float, _ alpha: Float, _ depth: Float) {
            v.append(SIMD4(lowHalf: position(i, height), highHalf: SIMD2(alpha, depth)))
            v.append(SIMD4(seed + Float(i) * Drift.columnWidth, height, 0, 0))
        }
        for i in 1..<h.count where (exposed.map { $0[i] && $0[i - 1] } ?? true) && h[i] + h[i - 1] > 0.3 {
            // Top edge fading out, then the body.
            for (top, topAlpha, bottom) in [(Float(0.8), Float(0), Float(0)), (0, 1, -1)] {
                func corner(_ c: Int, _ isTop: Bool) {
                    if isTop { vertex(c, h[c] + top, topAlpha, 0) }
                    else if bottom < 0 { vertex(c, -1, 1, h[c] + 1) }
                    else { vertex(c, h[c], 1, 0) }
                }
                corner(i - 1, true); corner(i, true); corner(i - 1, false)
                corner(i, true); corner(i, false); corner(i - 1, false)
            }
        }
    }
}

final class App: NSObject, NSApplicationDelegate {
    private var stages: [Stage] = []
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var intensity = UserDefaults.standard.object(forKey: "intensity") as? Float ?? 1

    func applicationDidFinishLaunching(_: Notification) {
        statusItem.button?.image = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "Snowfall")
        let menu = NSMenu()
        for (title, value) in [("Light Snow", 0.4), ("Snowfall", 1), ("Blizzard", 3)] as [(String, Float)] {
            let item = menu.addItem(withTitle: title, action: #selector(selectIntensity), keyEquivalent: "")
            item.target = self
            item.representedObject = value
            item.state = value == intensity ? .on : .off
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        statusItem.menu = menu
        NotificationCenter.default.addObserver(self, selector: #selector(rebuildStages), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        rebuildStages()
    }

    @objc private func selectIntensity(_ item: NSMenuItem) {
        intensity = item.representedObject as! Float
        UserDefaults.standard.set(intensity, forKey: "intensity")
        item.menu?.items.forEach { $0.state = $0 === item ? .on : .off }
        stages.forEach { $0.snow.intensity = intensity }
    }

    @objc private func rebuildStages() {
        stages.forEach { $0.panel.close() }
        guard let device = MTLCreateSystemDefaultDevice() else { fatalError("Metal is not available") }
        do { stages = try NSScreen.screens.map { try Stage($0, device: device) } } catch { fatalError("\(error)") }
        stages.forEach { $0.snow.intensity = intensity }
    }
}

if CommandLine.arguments.contains("--test") { selfTest(); exit(0) }
let app = NSApplication.shared
let appDelegate = App()
app.delegate = appDelegate
app.setActivationPolicy(.accessory)
app.run()
