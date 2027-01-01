// Moves and draws the particles with Metal. They live on the graphics chip: the processor only says what to do.
// Drawing: into a small light field, then background and bodies, then the beads.
import AppKit
import Metal
import QuartzCore

final class Renderer {
    static let format = MTLPixelFormat.bgra8Unorm
    let device: MTLDevice, queue: MTLCommandQueue
    private let blob, copy, scene, plain, bead: MTLRenderPipelineState
    private let count, starts, sort, force: MTLComputePipelineState
    private var pos, vel, nextPos, nextVel, sortedPos, sortedVel, cell, counts, start, cursor: MTLBuffer!
    private var particles = 0, field: [MTLTexture] = [], fieldOK = false, lastDraw = 0.0, u: [Float] = []
    private(set) var size = CGSize.zero, scale: CGFloat = 1
    var gpuTime = 0.0

    var only = -1           // for the tests too: just one of the four kernels
    var parts = 2           // for the tests: 0 draws nothing, 1 the background, 2 the beads too

    init?(floats: Bool = false) {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue(),
              let url = Bundle.main.url(forResource: "shaders", withExtension: "metal"),
              let source = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        device = d; queue = q
        do {
            let options = MTLCompileOptions()
            if floats { options.preprocessorMacros = ["REAL": "float" as NSString] }
            let lib = try d.makeLibrary(source: source, options: options)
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
            func kernel(_ n: String) throws -> MTLComputePipelineState { try d.makeComputePipelineState(function: lib.makeFunction(name: n)!) }
            count = try kernel("k_count"); starts = try kernel("k_starts"); sort = try kernel("k_sort"); force = try kernel("k_force")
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

    /// The particles were placed anew: copy them from sim.c. New memory, since the old may still be in use.
    func upload() {
        particles = Int(npart)
        let n = particles, cells = (Int(size.width) / 40 + 1) * (Int(size.height) / 30 + 1) + 1
        func make(_ bytes: Int) -> MTLBuffer { let b = device.makeBuffer(length: bytes, options: .storageModeShared)!; memset(b.contents(), 0, bytes); return b }
        pos = make(n * 16); vel = make(n * 8); nextPos = make(n * 16); nextVel = make(n * 8); sortedPos = make(n * 16); sortedVel = make(n * 8); cell = make(n * 4)
        counts = make(cells * 4); start = make(cells * 4); cursor = make(cells * 4)
        sim_state(pos.contents(), vel.contents().assumingMemoryBound(to: Float.self))
    }
    /// For the tests: what the graphics chip has now.
    func read() -> ([SimParticle], [Float]) {
        (Array(UnsafeBufferPointer(start: pos.contents().assumingMemoryBound(to: SimParticle.self), count: particles)),
         Array(UnsafeBufferPointer(start: vel.contents().assumingMemoryBound(to: Float.self), count: particles * 2)))
    }

    private func encode(_ steps: [SimStep], _ cmd: MTLCommandBuffer) {
        guard !steps.isEmpty, let e = cmd.makeComputeCommandEncoder() else { return }
        e.setBuffers([nil, pos, vel, sortedPos, sortedVel, cell, counts, start, cursor, nextPos, nextVel], offsets: [Int](repeating: 0, count: 11), range: 0..<11)
        let all = MTLSize(width: particles, height: 1, depth: 1), one = MTLSize(width: 1, height: 1, depth: 1)
        for var s in steps {
            e.setBuffer(pos, offset: 0, index: 1); e.setBuffer(vel, offset: 0, index: 2); e.setBuffer(nextPos, offset: 0, index: 9); e.setBuffer(nextVel, offset: 0, index: 10)
            e.setBytes(&s, length: MemoryLayout<SimStep>.stride, index: 0)
            for (k, n) in [(count, all), (starts, one), (sort, all), (force, all)] {
                e.setComputePipelineState(k)
                if only >= 0 && k !== [count, starts, sort, force][only] { continue }
                e.dispatchThreads(n, threadsPerThreadgroup: MTLSize(width: min(n.width, 128, k.maxTotalThreadsPerThreadgroup), height: 1, depth: 1))
            }
            swap(&pos, &nextPos); swap(&vel, &nextVel)
        }
        e.endEncoding()
    }
    /// Physics without drawing.
    func run(_ steps: [SimStep]) {
        guard let cmd = queue.makeCommandBuffer() else { return }
        encode(steps, cmd); cmd.commit(); cmd.waitUntilCompleted(); gpuTime = cmd.gpuEndTime - cmd.gpuStartTime
    }

    private func uniforms(_ s: Values) -> [Float] {
        let w = Float(size.width), h = Float(size.height)
        func rgb(_ c: UInt32) -> [Float] { [Float(c >> 16 & 255) / 255, Float(c >> 8 & 255) / 255, Float(c & 255) / 255, 0] }
        return [w, h, 1 / w, 1 / h, Float(scale), s[.size], s[.edge], s[.fill], s[.rim], s.switches[3] ? s[.loner] : 1, s.switches[2] ? 1 : 0, 0]
            + rgb(s.colors[8]) + s.colors[0..<8].flatMap(rgb)
    }

    /// Several pictures at once, so that the processor and the graphics chip wake up less often.
    /// steps: physics to do first. lags: how many seconds before the end of the last one each picture shows. fresh: look has changed
    func draw(to targets: [MTLTexture], look: Values, steps: [SimStep], lags: [Float], fresh: Bool = true, wait: Bool = false, present: (MTLCommandBuffer) -> Void = { _ in }) {
        guard field.count == 2, particles > 0, let cmd = queue.makeCommandBuffer() else { return }
        if fresh || u.isEmpty { u = uniforms(look) }
        encode(steps, cmd)
        let now = CACurrentMediaTime(), elapsed = (now - lastDraw) / Double(targets.count)
        lastDraw = now
        for (i, t) in targets.enumerated() { u[11] = lags[i]; picture(t, look, cmd, moved: i == 0, elapsed) }
        present(cmd)
        cmd.commit()
        if wait { cmd.waitUntilCompleted(); gpuTime = cmd.gpuEndTime - cmd.gpuStartTime }
    }
    private func picture(_ target: MTLTexture, _ look: Values, _ cmd: MTLCommandBuffer, moved: Bool, _ elapsed: Double) {
        let count = particles * 3
        func pass(_ t: MTLTexture, _ load: MTLLoadAction, _ body: (MTLRenderCommandEncoder) -> Void) {
            let d = MTLRenderPassDescriptor()
            d.colorAttachments[0].texture = t; d.colorAttachments[0].loadAction = load; d.colorAttachments[0].storeAction = .store
            d.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            guard let e = cmd.makeRenderCommandEncoder(descriptor: d) else { return }
            e.setVertexBuffer(pos, offset: 0, index: 0); e.setVertexBuffer(vel, offset: 0, index: 2)
            e.setVertexBytes(u, length: u.count * 4, index: 1); e.setFragmentBytes(u, length: u.count * 4, index: 1)
            body(e); e.endEncoding()
        }
        let membranes = look.switches[0]
        if membranes {
            let small = MTLViewport(originX: 0, originY: 0, width: size.width / 8, height: size.height / 8, znear: 0, zfar: 1)
            if !fieldOK || moved {
                pass(field[0], .clear) { $0.setViewport(small); $0.setRenderPipelineState(blob); $0.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: count) }
            }
            // the shown field follows it: 0.4 per 1/60 s
            let f = fieldOK ? Float(1 - pow(0.6, min(max(elapsed * 60, 0.25), 4))) : 1
            pass(field[1], fieldOK ? .load : .clear) {
                $0.setViewport(small); $0.setRenderPipelineState(copy); $0.setBlendColor(red: f, green: f, blue: f, alpha: f)
                $0.setFragmentTexture(field[0], index: 0); $0.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
        }
        fieldOK = membranes
        pass(target, .dontCare) {
            if parts == 0 { return }
            $0.setRenderPipelineState(membranes ? scene : plain); $0.setFragmentTexture(field[1], index: 0)
            $0.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            if parts == 1 { return }
            $0.setRenderPipelineState(bead); $0.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: count)
        }
    }
}
