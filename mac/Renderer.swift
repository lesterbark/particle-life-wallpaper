// Draws the particles with Metal: into a small light field, then background and bodies, then the beads.
import AppKit
import Metal
import QuartzCore

final class Renderer {
    static let format = MTLPixelFormat.bgra8Unorm
    let device: MTLDevice, queue: MTLCommandQueue
    private let blob, copy, scene, plain, bead: MTLRenderPipelineState
    private var buffers: [MTLBuffer] = [], turn = 0, field: [MTLTexture] = [], fieldOK = false, lastDraw = 0.0
    private let free = DispatchSemaphore(value: 3)
    private(set) var size = CGSize.zero, scale: CGFloat = 1
    var gpuTime = 0.0

    init?() {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue(),
              let url = Bundle.main.url(forResource: "shaders", withExtension: "metal"),
              let source = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        device = d; queue = q
        do {
            let lib = try d.makeLibrary(source: source, options: nil)
            func make(_ vs: String, _ ps: String, _ f: MTLPixelFormat, _ src: MTLBlendFactor?, _ dst: MTLBlendFactor = .zero, _ srcA: MTLBlendFactor? = nil, _ dstA: MTLBlendFactor? = nil) throws -> MTLRenderPipelineState {
                let p = MTLRenderPipelineDescriptor()
                p.vertexFunction = lib.makeFunction(name: vs); p.fragmentFunction = lib.makeFunction(name: ps)
                let c = p.colorAttachments[0]!
                c.pixelFormat = f
                if let s = src {
                    c.isBlendingEnabled = true
                    c.sourceRGBBlendFactor = s; c.destinationRGBBlendFactor = dst
                    c.sourceAlphaBlendFactor = srcA ?? s; c.destinationAlphaBlendFactor = dstA ?? dst
                }
                return try d.makeRenderPipelineState(descriptor: p)
            }
            blob = try make("vs_blob", "ps_blob", .rgba16Float, .one, .one)
            copy = try make("vs_full", "ps_copy", .rgba16Float, .blendColor, .oneMinusBlendColor, .blendAlpha, .oneMinusBlendAlpha)
            scene = try make("vs_full", "ps_scene", Self.format, nil)
            plain = try make("vs_full", "ps_plain", Self.format, nil)
            bead = try make("vs_bead", "ps_bead", Self.format, .one, .oneMinusSourceAlpha)
        } catch { NSLog("Particle Wallpaper: %@", "\(error)"); return nil }
    }

    /// size in points
    func resize(_ s: CGSize, scale k: CGFloat) {
        size = s; scale = k; fieldOK = false
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: (Int(s.width) + 7) / 8, height: (Int(s.height) + 7) / 8, mipmapped: false)
        t.usage = [.renderTarget, .shaderRead]; t.storageMode = .private
        field = (0..<2).compactMap { _ in device.makeTexture(descriptor: t) }
    }

    private func uniforms(_ s: Values) -> [Float] {
        let w = Float(size.width), h = Float(size.height)
        func rgb(_ c: UInt32) -> [Float] { [Float(c >> 16 & 255) / 255, Float(c >> 8 & 255) / 255, Float(c & 255) / 255, 0] }
        return [w, h, 1 / w, 1 / h, Float(scale), s[.size], s[.edge], s[.fill], s[.rim], s.switches[3] ? s[.loner] : 1, s.switches[2] ? 1 : 0, 0]
            + rgb(s.colors[8]) + s.colors[0..<8].flatMap(rgb)
    }

    /// back: how much of the last physics step is still to come, 1...0. moved: there was one since the last drawing.
    func draw(to target: MTLTexture, look: Values, back: Float, moved: Bool, present: CAMetalDrawable? = nil, wait: Bool = false) {
        guard field.count == 2, npart > 0 else { return }
        free.wait()
        let bytes = (Int(npart) + 8) * 16
        if buffers.count < 3 || buffers[0].length < bytes { buffers = (0..<3).compactMap { _ in device.makeBuffer(length: bytes, options: .storageModeShared) } }
        guard buffers.count == 3, let cmd = queue.makeCommandBuffer() else { free.signal(); return }
        turn = (turn + 1) % 3
        let particles = buffers[turn], u = uniforms(look), count = Int(npart) * 3
        sim_export(particles.contents(), back)
        cmd.addCompletedHandler { [weak self] c in self?.gpuTime = c.gpuEndTime - c.gpuStartTime; self?.free.signal() }

        func pass(_ t: MTLTexture, _ load: MTLLoadAction, _ body: (MTLRenderCommandEncoder) -> Void) {
            let d = MTLRenderPassDescriptor()
            d.colorAttachments[0].texture = t; d.colorAttachments[0].loadAction = load; d.colorAttachments[0].storeAction = .store
            d.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            guard let e = cmd.makeRenderCommandEncoder(descriptor: d) else { return }
            e.setVertexBuffer(particles, offset: 0, index: 0)
            e.setVertexBytes(u, length: u.count * 4, index: 1); e.setFragmentBytes(u, length: u.count * 4, index: 1)
            body(e); e.endEncoding()
        }
        let now = CACurrentMediaTime(), membranes = look.switches[0]
        if membranes {
            let small = MTLViewport(originX: 0, originY: 0, width: size.width / 8, height: size.height / 8, znear: 0, zfar: 1)
            if !fieldOK || moved {
                pass(field[0], .clear) { $0.setViewport(small); $0.setRenderPipelineState(blob); $0.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: count) }
            }
            // the shown field follows it: 0.4 per 1/60 s
            let f = fieldOK ? Float(1 - pow(0.6, min(max((now - lastDraw) * 60, 0.25), 4))) : 1
            pass(field[1], fieldOK ? .load : .clear) {
                $0.setViewport(small); $0.setRenderPipelineState(copy); $0.setBlendColor(red: f, green: f, blue: f, alpha: f)
                $0.setFragmentTexture(field[0], index: 0); $0.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
        }
        fieldOK = membranes; lastDraw = now
        pass(target, .dontCare) {
            $0.setRenderPipelineState(membranes ? scene : plain); $0.setFragmentTexture(field[1], index: 0)
            $0.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            $0.setRenderPipelineState(bead); $0.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: count)
        }
        if let p = present { cmd.present(p) }
        cmd.commit()
        if wait { cmd.waitUntilCompleted() }
    }
}
