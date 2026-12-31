import SwiftUI

@Observable final class FrameMeter: NSObject {
    var times: [Double] = []
    var fps = 0.0
    var jitter = 0.0
    var missed = 0
    private var link: CADisplayLink?
    private var previous = 0.0
    private var pending: [Double] = []
    func start() {
        stop()
        pending = []
        times = []
        previous = 0
        missed = 0
        let display = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link = display
        display.add(to: .main, forMode: .common)
    }
    func stop() {
        link?.invalidate()
        link = nil
    }
    @objc func frame(_ display: CADisplayLink) {
        defer { previous = display.timestamp }
        guard previous > 0 else { return }
        let dt = display.timestamp - previous
        if dt <= 0 { return }
        pending.append(dt * 1000)
        if pending.count > 180 { pending.removeFirst() }
        missed += max(0, Int((dt / max(display.duration, 0.001)).rounded()) - 1)
        guard display.timestamp.truncatingRemainder(dividingBy: 0.1) < dt else { return }
        times = pending
        let mean = times.reduce(0, +) / Double(times.count)
        fps = 1000 / mean
        jitter = sqrt(times.reduce(0) { $0 + pow($1 - mean, 2) } / Double(times.count))
    }
}

struct DisplayDiagnostics: View {
    let key: String
    @Environment(Reading.self) var reading
    @State private var meter = FrameMeter()
    @State private var pattern = 0
    @State private var open = false
    @State private var original: CGFloat?
    @State private var brightness: Double = 0.5
    @State private var gain = 1.0
    private let colors: [Color] = [
        Color(red: 1, green: 0, blue: 0), Color(red: 0, green: 1, blue: 0), Color(red: 0, green: 0, blue: 1), .white,
        .black, Color(white: 0.5),
    ]
    var body: some View {
        if key == "frames" {
            Text("Frame intervals • ms").bold()
            Graph(series: [meter.times])
            Stat("Refresh ceiling", "\(UIScreen.main.maximumFramesPerSecond) Hz")
            Stat("Observed", number(meter.fps) + " fps")
            Stat("Min / max", number(meter.times.min() ?? 0) + " / " + number(meter.times.max() ?? 0) + " ms")
            Stat("Jitter • σ", number(meter.jitter) + " ms")
            Stat("Estimated missed frames", "\(meter.missed)")
            Text("Measures display-link callbacks. Scheduling and power saving can reduce this rate.").font(.caption)
                .onAppear { meter.start() }.onDisappear { meter.stop() }
                .onChange(of: meter.times) { _, samples in
                    reading.put(.fps, meter.fps)
                    reading.put(.jitterMs, meter.jitter)
                    reading.put(.missedFrames, Double(meter.missed))
                    if samples.count >= 60 { reading.suggestion = .passed }
                }
        } else {
            Text(
                key == "hdr"
                    ? "Compare the upper HDR ramp with the lower SDR strip. Increase gain gradually. Actual brightness depends on headroom."
                    : "Inspect each pattern for stuck pixels, tint or bands. Tap to advance. Hold anywhere for half a second to exit."
            )
            surface.frame(height: 200).clipShape(RoundedRectangle(cornerRadius: 18))
            if key == "hdr" {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Stat("Current EDR headroom", number(UIScreen.main.currentEDRHeadroom) + "×")
                }
                Stat("Requested gain", number(gain) + "×")
                Slider(value: $gain, in: 1...max(1.01, UIScreen.main.potentialEDRHeadroom))
                Text("Hold anywhere to exit full screen.").font(.caption)
            } else {
                Button("Next pattern", action: next)
            }
            Button("Open full screen") { open = true }.primaryAction()
                .fullScreenCover(isPresented: $open) {
                    surface.ignoresSafeArea().contentShape(Rectangle())
                        .onTapGesture { next() }.onLongPressGesture(minimumDuration: 0.5) { open = false }
                        .statusBarHidden().persistentSystemOverlays(.hidden)
                }
            Stat("Screen brightness", "\(Int(brightness * 100))%")
            Slider(value: $brightness, in: 0.02...1) { editing in
                if editing && original == nil { original = UIScreen.main.brightness }
            }
            .onAppear {
                brightness = UIScreen.main.brightness
                if key == "hdr" && UIScreen.main.potentialEDRHeadroom <= 1 {
                    reading.unavailable("No extended display headroom available.")
                }
            }
            .onChange(of: brightness) { _, v in if original != nil { UIScreen.main.brightness = v } }
            .onDisappear {
                if !open, let original {
                    UIScreen.main.brightness = original
                    self.original = nil
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                if let original {
                    UIScreen.main.brightness = original
                    self.original = nil
                }
                open = false
            }
        }
    }
    func next() { pattern = (pattern + 1) % 6 }
    @ViewBuilder var surface: some View {
        if key == "hdr" {
            MetalSurface(
                hdr: true, value: Float(gain), failed: { reading.unavailable("Metal HDR output unavailable.") })
        } else if key == "pixel" {
            colors[pattern]
        } else {
            switch pattern {
            case 0, 1, 2: Color(white: [0.02, 0.05, 0.1][pattern])
            case 3: LinearGradient(colors: [.black, .white], startPoint: .leading, endPoint: .trailing)
            case 4: LinearGradient(colors: [.white, .black], startPoint: .top, endPoint: .bottom)
            default: RadialGradient(colors: [.white, .black], center: .center, startRadius: 0, endRadius: 240)
            }
        }
    }
}
