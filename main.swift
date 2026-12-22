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
// Drift: x, y, alpha, depth below the surface
vertex VertexOut driftV(uint i [[vertex_id]], constant float4 *v [[buffer(0)]], constant float4 &s [[buffer(1)]]) {
    float4 f = v[i];
    return { float4(f.x / s.x * 2 - 1, 1 - f.y / s.y * 2, 0, 1), 1, f.z, f.w };
}
fragment float4 driftF(VertexOut p [[stage_in]]) {
    float3 c = mix(float3(0.98, 0.99, 1), float3(0.74, 0.83, 0.95), saturate(p.depth / 20));
    return float4(c * p.a, p.a);
}
"""

/// A transparent window over one screen that lets clicks through.
final class Stage: NSObject, MTKViewDelegate {
    let panel: NSPanel
    let snow: Snow
    private let screenRect: CGRect
    private let queue: MTLCommandQueue
    private let flakePipeline, driftPipeline: MTLRenderPipelineState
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
        flakePipeline = try pipe("flake"); driftPipeline = try pipe("drift")

        panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating   // above windows, below the Dock and menus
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
        // Snow is soft: 1x instead of Retina resolution saves three quarters of the memory.
        view.autoResizeDrawable = false
        view.drawableSize = screen.frame.size
        view.preferredFramesPerSecond = 30
        view.delegate = self
        panel.contentView = view
        panel.setFrame(screen.frame, display: true)
        panel.orderFrontRegardless()
    }

    private func windows() -> [Window] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return list.compactMap { w in
            guard w[kCGWindowLayer] as? Int == 0, (w[kCGWindowAlpha] as? Double ?? 1) > 0.1,
                  let id = w[kCGWindowNumber] as? UInt32, let b = w[kCGWindowBounds] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: b), r.width > 40, r.height > 40, r.intersects(screenRect) else { return nil }
            return Window(id: id, x: Float(r.minX - screenRect.minX), y: Float(r.minY - screenRect.minY), width: Float(r.width), height: Float(r.height))
        }
    }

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
        if snow.update(mouse: mouse(), dt: dt) || !snow.chunks.isEmpty { fastUntil = now + 0.4 }
        let rate = now < max(movingUntil, fastUntil) ? 60 : 30
        if view.preferredFramesPerSecond != rate { view.preferredFramesPerSecond = rate }   // setting it is expensive
        snow.step(dt)
        lastFrame = now

        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let buffer = queue.makeCommandBuffer(), let enc = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var viewport = SIMD4<Float>(snow.width, snow.height, Float(view.drawableSize.width) / snow.width, 0)
        enc.setVertexBytes(&viewport, length: 16, index: 1)
        func render(_ v: [SIMD4<Float>], _ pipe: MTLRenderPipelineState, _ type: MTLPrimitiveType) {
            guard !v.isEmpty, let b = view.device?.makeBuffer(bytes: v, length: v.count * 16) else { return }
            enc.setRenderPipelineState(pipe)
            enc.setVertexBuffer(b, offset: 0, index: 0)
            enc.drawPrimitives(type: type, vertexStart: 0, vertexCount: v.count)
        }
        var vertices: [SIMD4<Float>] = []
        for p in snow.visible.compactMap({ snow.drifts[$0] }) + [snow.ground] {
            triangles(p.h, exposed: p.exposed, in: &vertices) { i, v in SIMD2(p.x + Float(i) * Drift.columnWidth, p.y - v) }
        }
        for b in snow.chunks {
            // Rotated around its own center.
            let c = cos(b.angle), s = sin(b.angle), middle = b.width / 2, tall = (b.h.max() ?? 0) / 2
            triangles(b.h, exposed: nil, in: &vertices) { i, v in
                let u = Float(i) * Drift.columnWidth - middle, w = tall - v
                return SIMD2(b.x + middle + u * c - w * s, b.y - tall + u * s + w * c)
            }
        }
        render(vertices, driftPipeline, .triangle)
        render(snow.flakes.map { SIMD4($0.x, $0.y, $0.r, 0.55 + 0.15 * min($0.r, 3)) }, flakePipeline, .point)
        enc.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    /// `position` turns a column and a height above the bottom edge into a point on the screen.
    private func triangles(_ h: [Float], exposed: [Bool]?, in v: inout [SIMD4<Float>], position: (Int, Float) -> SIMD2<Float>) {
        func vertex(_ i: Int, _ height: Float, _ alpha: Float, _ depth: Float) -> SIMD4<Float> { SIMD4(lowHalf: position(i, height), highHalf: SIMD2(alpha, depth)) }
        for i in 1..<h.count where (exposed.map { $0[i] && $0[i - 1] } ?? true) && h[i] + h[i - 1] > 0.3 {
            let a = h[i - 1], b = h[i]
            func band(_ lo: SIMD4<Float>, _ ro: SIMD4<Float>, _ lu: SIMD4<Float>, _ ru: SIMD4<Float>) { v += [lo, ro, lu, ro, ru, lu] }
            band(vertex(i - 1, a + 0.8, 0, 0), vertex(i, b + 0.8, 0, 0), vertex(i - 1, a, 1, 0), vertex(i, b, 1, 0))   // soft top edge
            band(vertex(i - 1, a, 1, 0), vertex(i, b, 1, 0), vertex(i - 1, -1, 1, a), vertex(i, -1, 1, b))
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
