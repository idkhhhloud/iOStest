import AVFoundation
import SwiftUI

struct CameraDiagnostics: View {
    let key: String
    @State private var controller = LensController()
    @State private var torch = 0.0
    @State private var exposure = 0.0
    @State private var sweep: Task<Void, Never>?
    @Environment(Reading.self) var reading
    @Environment(\.scenePhase) var phase
    var body: some View {
        Text(
            key == "torch"
                ? "Point the light away from eyes. Slide to test intensity or run a short sweep."
                : "Tap the preview to focus and meter exposure. Captures stay in memory.")
        CameraPreview(controller: controller)
            .aspectRatio(3 / 4, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 20))
        Text(controller.message).font(.callout)
        if controller.ready {
            if key == "torch" {
                Stat("Requested level", "\(Int(torch*100))%")
                Slider(value: $torch, in: 0...1).onChange(of: torch) { _, value in controller.light(Float(value)) }
                HStack {
                    Button("Sweep") {
                        sweep?.cancel()
                        sweep = Task {
                            for level in 0...20 {
                                guard !Task.isCancelled else { return }
                                torch = Double(level) / 20
                                try? await Task.sleep(for: .milliseconds(130))
                            }
                            if !Task.isCancelled { torch = 0 }
                        }
                    }
                    Button("Off") {
                        sweep?.cancel()
                        torch = 0
                        controller.light(0)
                    }
                }.buttonStyle(.bordered)
            } else {
                HStack {
                    Button("Lock AF / AE") { controller.configure(nil, lock: true) }
                    Button("Auto") { controller.configure(nil, lock: false) }
                }.buttonStyle(.bordered)
                if controller.evRange.lowerBound < controller.evRange.upperBound {
                    Stat("Exposure bias", number(exposure) + " EV")
                    Slider(value: $exposure, in: controller.evRange).onChange(of: exposure) { _, value in
                        controller.bias(Float(value))
                    }
                }
                Button(key == "flash" ? "Capture with flash" : "Test capture") {
                    controller.capture(flash: key == "flash")
                }
                .primaryAction().disabled(controller.busy)
                if let image = controller.image {
                    Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 14))
                }
                if key == "flash" {
                    Text("Check illumination of the captured image. Precise timing requires an external instrument.")
                        .font(.caption)
                }
            }
            DisclosureGroup("Supported formats") { Text(controller.formats).font(.caption.monospaced()) }
        }
        Spacer().frame(height: 1)
            .task {
                guard await AVCaptureDevice.requestAccess(for: .video) else {
                    reading.unavailable("Camera access denied.")
                    return
                }
                guard !Task.isCancelled else { return }
                controller.start(key, reading)
            }.onDisappear {
                sweep?.cancel()
                controller.stop()
            }
            .onChange(of: phase) { _, p in
                if p != .active {
                    sweep?.cancel()
                    torch = 0
                    controller.light(0)
                }
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: AVCaptureSession.wasInterruptedNotification, object: controller.session)
            ) { _ in
                sweep?.cancel()
                torch = 0
                controller.light(0)
                controller.message = "Capture interrupted. Wait for preview or reopen this test."
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: AVCaptureSession.runtimeErrorNotification, object: controller.session)
            ) { _ in
                reading.unavailable("Camera session stopped. Reopen the test.")
            }
    }
}

private final class PreviewSurface: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var video: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    var controller: LensController?
    @objc func tap(_ recognizer: UITapGestureRecognizer) {
        controller?.configure(
            video.captureDevicePointConverted(fromLayerPoint: recognizer.location(in: self)), lock: false)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let angle: CGFloat
        switch window?.windowScene?.interfaceOrientation {
        case .landscapeLeft: angle = 180
        case .landscapeRight: angle = 0
        default: angle = 90
        }
        if let link = video.connection, link.isVideoRotationAngleSupported(angle) { link.videoRotationAngle = angle }
    }
}
private struct CameraPreview: UIViewRepresentable {
    let controller: LensController
    func makeUIView(context: Context) -> PreviewSurface {
        let v = PreviewSurface()
        v.controller = controller
        v.video.session = controller.session
        v.video.videoGravity = .resizeAspectFill
        v.addGestureRecognizer(UITapGestureRecognizer(target: v, action: #selector(PreviewSurface.tap(_:))))
        return v
    }
    func updateUIView(_ view: PreviewSurface, context: Context) {}
}

@Observable private final class LensController: NSObject, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "AtomCheck.capture")
    private let output = AVCapturePhotoOutput()
    @ObservationIgnored private var lens: AVCaptureDevice?
    var ready = false
    var busy = false
    var message = "Preparing camera…"
    var formats = ""
    var evRange = 0.0...0.0
    var image: UIImage?

    func start(_ key: String, _ result: Reading) {
        queue.async { [self] in
            let type: AVCaptureDevice.DeviceType =
                key == "front"
                ? .builtInTrueDepthCamera : (key == "ultra" ? .builtInUltraWideCamera : .builtInWideAngleCamera)
            guard let device = AVCaptureDevice.default(type, for: .video, position: key == "front" ? .front : .back),
                let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input)
            else {
                DispatchQueue.main.async { result.unavailable("Requested camera unavailable.") }
                return
            }
            lens = device
            session.beginConfiguration()
            session.sessionPreset = .photo
            session.addInput(input)
            guard session.canAddOutput(output) else {
                session.commitConfiguration()
                DispatchQueue.main.async { result.unavailable("Photo capture is unavailable.") }
                return
            }
            session.addOutput(output)
            session.commitConfiguration()
            session.startRunning()
            let capabilities = Set(
                device.formats.map { format in
                    let d = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
                    let rate = format.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
                    let photos = format.supportedMaxPhotoDimensions.map { "\($0.width)×\($0.height)" }.joined(
                        separator: ", ")
                    return "\(d.width)×\(d.height) • \(Int(rate)) fps" + (format.isVideoHDRSupported ? " • HDR" : "")
                        + "\nPhoto: \(photos)"
                }
            ).sorted().joined(separator: "\n\n")
            let canUse =
                session.isRunning && (key != "torch" || device.isTorchAvailable)
                && (key != "flash" || device.isFlashAvailable)
            DispatchQueue.main.async {
                self.ready = canUse
                self.evRange = Double(device.minExposureTargetBias)...Double(device.maxExposureTargetBias)
                self.formats = capabilities
                self.message = device.localizedName
                if !canUse {
                    result.unavailable("Camera, flash or torch unavailable. Check temperature and other camera apps.")
                }
            }
        }
    }
    func set(_ body: @escaping (AVCaptureDevice) throws -> Void) {
        queue.async { [self] in
            guard let lens else { return }
            do {
                try lens.lockForConfiguration()
                defer { lens.unlockForConfiguration() }
                try body(lens)
            } catch { DispatchQueue.main.async { self.message = "Camera configuration unavailable." } }
        }
    }
    func light(_ value: Float) {
        set { lens in
            if value <= 0 {
                if lens.hasTorch { lens.torchMode = .off }
            } else if lens.isTorchAvailable {
                try lens.setTorchModeOn(level: min(value, 1))
            } else {
                DispatchQueue.main.async { self.message = "Torch temporarily unavailable." }
            }
        }
    }
    func bias(_ value: Float) { set { $0.setExposureTargetBias(value, completionHandler: nil) } }
    func configure(_ point: CGPoint?, lock: Bool) {
        set { lens in
            if let point {
                if lens.isFocusPointOfInterestSupported { lens.focusPointOfInterest = point }
                if lens.isExposurePointOfInterestSupported { lens.exposurePointOfInterest = point }
            }
            let focus: AVCaptureDevice.FocusMode = lock ? .locked : .continuousAutoFocus
            let exposure: AVCaptureDevice.ExposureMode = lock ? .locked : .continuousAutoExposure
            let af = lens.isFocusModeSupported(focus)
            let ae = lens.isExposureModeSupported(exposure)
            if af { lens.focusMode = focus }
            if ae { lens.exposureMode = exposure }
            let action = lock ? "locked" : "auto"
            DispatchQueue.main.async {
                self.message = "Focus: \(af ? action : "fixed") • Exposure: \(ae ? action : "unavailable")"
            }
        }
    }
    func capture(flash: Bool) {
        busy = true
        queue.async { [self] in
            let settings = AVCapturePhotoSettings()
            if flash {
                guard output.supportedFlashModes.contains(.on), lens?.isFlashAvailable == true else {
                    DispatchQueue.main.async {
                        self.message = "Flash not available."
                        self.busy = false
                    }
                    return
                }
                settings.flashMode = .on
            }
            output.capturePhoto(with: settings, delegate: self)
        }
    }
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let image = photo.fileDataRepresentation().flatMap { UIImage(data: $0) }
        let d = photo.resolvedSettings.photoDimensions
        let fired = photo.resolvedSettings.isFlashEnabled
        DispatchQueue.main.async {
            self.image = image
            self.message =
                image == nil
                ? "Photo processing failed" : "\(d.width) × \(d.height) • flash \(fired ? "enabled" : "off")"
        }
    }
    func photoOutput(
        _ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: Error?
    ) {
        DispatchQueue.main.async {
            self.busy = false
            if error != nil { self.message = "Capture interrupted." }
        }
    }
    func stop() {
        light(0)
        queue.async { [self] in
            if session.isRunning { session.stopRunning() }
            lens = nil
        }
    }
}
