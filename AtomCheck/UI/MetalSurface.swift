import MetalKit
import SwiftUI

struct MetalSurface: UIViewRepresentable {
    let hdr: Bool
    let value: Float
    let failed: () -> Void
    var sampled: (Double, Double) -> Void = { _, _ in }

    final class Renderer: NSObject, MTKViewDelegate {
        var pipeline: MTLRenderPipelineState?
        var queue: MTLCommandQueue?
        var config: MetalSurface
        let start = CACurrentMediaTime()
        var last = CACurrentMediaTime()
        var count = 0
        let inFlight = DispatchSemaphore(value: 3)
        init(_ config: MetalSurface) { self.config = config }
        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
        func draw(in view: MTKView) {
            guard inFlight.wait(timeout: .now()) == .success else { return }
            guard let pipeline, let command = queue?.makeCommandBuffer(),
                let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
                let encoder = command.makeRenderCommandEncoder(descriptor: pass)
            else {
                inFlight.signal()
                return
            }
            encoder.setRenderPipelineState(pipeline)
            var arg = config.hdr ? config.value : Float(CACurrentMediaTime() - start)
            encoder.setFragmentBytes(&arg, length: MemoryLayout<Float>.size, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            command.present(drawable)
            command.addCompletedHandler { [weak self, inFlight] command in
                inFlight.signal()
                let elapsed = command.gpuEndTime - command.gpuStartTime
                let ok = command.status == .completed
                DispatchQueue.main.async {
                    guard let self else { return }
                    if !ok {
                        self.config.failed()
                        return
                    }
                    self.count += 1
                    let now = CACurrentMediaTime()
                    if now - self.last > 0.4 {
                        self.config.sampled(Double(self.count) / (now - self.last), elapsed * 1000)
                        self.last = now
                        self.count = 0
                    }
                }
            }
            command.commit()
        }
    }

    func makeCoordinator() -> Renderer { Renderer(self) }
    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        let renderer = context.coordinator
        view.isPaused = true
        guard let device = view.device, let library = device.makeDefaultLibrary(), let queue = device.makeCommandQueue()
        else {
            DispatchQueue.main.async { failed() }
            return view
        }
        view.colorPixelFormat = hdr ? .rgba16Float : .bgra8Unorm
        if hdr, let layer = view.layer as? CAMetalLayer {
            layer.wantsExtendedDynamicRangeContent = true
            layer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
        }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "screenVertex")
        desc.fragmentFunction = library.makeFunction(name: hdr ? "rampFragment" : "loadFragment")
        desc.colorAttachments[0].pixelFormat = view.colorPixelFormat
        do {
            renderer.pipeline = try device.makeRenderPipelineState(descriptor: desc)
            renderer.queue = queue
            view.delegate = renderer
            view.preferredFramesPerSecond = hdr ? 15 : UIScreen.main.maximumFramesPerSecond
            view.isPaused = false
        } catch { DispatchQueue.main.async { failed() } }
        return view
    }
    func updateUIView(_ view: MTKView, context: Context) { context.coordinator.config = self }
    static func dismantleUIView(_ view: MTKView, coordinator: Renderer) {
        view.isPaused = true
        view.delegate = nil
    }
}
