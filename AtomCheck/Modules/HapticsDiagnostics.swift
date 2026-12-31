import AVFAudio
import CoreHaptics
import SwiftUI

struct HapticsDiagnostics: View {
    let key: String
    @Environment(Reading.self) private var reading
    @State private var engine: CHHapticEngine?
    @State private var player: CHHapticPatternPlayer?
    @State private var strength = 0.6
    @State private var sharpness = 0.5
    @State private var volume: Float?
    @State private var up = false
    @State private var down = false
    @State private var orientation = "Waiting"
    @State private var status = ""
    private let session = AVAudioSession.sharedInstance()
    private let supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    var body: some View {
        Group {
            switch key {
            case "volume":
                Text(
                    "Press volume up and down away from the volume limits. Any system volume adjustment can trigger this indirect check."
                )
                Stat("Output", "\(Int((volume ?? 0)*100))%")
                Stat("Increase", up ? "Observed" : "Waiting")
                Stat("Decrease", down ? "Observed" : "Waiting")
                    .onAppear {
                        do {
                            try session.setCategory(.ambient)
                            try session.setActive(true)
                            volume = session.outputVolume
                        } catch { reading.unavailable("Audio session unavailable.") }
                    }.onReceive(session.publisher(for: \.outputVolume).receive(on: RunLoop.main)) { v in
                        if let volume {
                            up = up || v > volume
                            down = down || v < volume
                        }
                        volume = v
                    }.onDisappear { try? session.setActive(false, options: .notifyOthersOnDeactivation) }
            case "silent":
                Text(
                    "Move the Ring/Silent switch both ways. Confirm the system banner and the orange marking when silent. iOS keeps the switch state private."
                )
            case "rotation":
                Text(
                    "Disable orientation lock in Control Center. Rotate between portrait and landscape, then enable the lock and repeat. Confirm the display follows your settings."
                )
                Stat("Physical", orientation)
                GeometryReader { g in
                    Stat(
                        "Interface",
                        g.size.width > UIScreen.main.bounds.height
                            ? "Landscape"
                            : (UIScreen.main.bounds.width > UIScreen.main.bounds.height ? "Landscape" : "Portrait"))
                }.frame(height: 44)
                    .onAppear {
                        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
                        update()
                    }
                    .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) {
                        _ in update()
                    }
                    .onDisappear { UIDevice.current.endGeneratingDeviceOrientationNotifications() }
            default:
                if !supported {
                    Text("Haptics unsupported").onAppear { reading.unavailable("No compatible haptic actuator.") }
                } else if key == "impact" {
                    Text("Compare the feel of each preset. Check System Haptics in Settings if feedback is faint.")
                    ForEach(["Light", "Medium", "Heavy", "Soft", "Rigid"], id: \.self) { name in
                        Button(name) {
                            let styles: [String: UIImpactFeedbackGenerator.FeedbackStyle] = [
                                "Light": .light, "Medium": .medium, "Heavy": .heavy, "Soft": .soft, "Rigid": .rigid,
                            ]
                            UIImpactFeedbackGenerator(style: styles[name] ?? .medium).impactOccurred()
                        }.buttonStyle(.bordered)
                    }
                    Button("Selection") { UISelectionFeedbackGenerator().selectionChanged() }
                    Button("Success") { UINotificationFeedbackGenerator().notificationOccurred(.success) }
                    Button("Warning") { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
                    Button("Error") { UINotificationFeedbackGenerator().notificationOccurred(.error) }
                } else {
                    Stat("Intensity", number(strength))
                    Slider(value: $strength)
                    Stat("Sharpness", number(sharpness))
                    Slider(value: $sharpness)
                    Button("Transient pulse") { play(continuous: false) }
                    Button("Continuous • 2 s") { play(continuous: true) }
                    Button("Pulse sweep") { play(continuous: false, sweep: true) }
                    Button("Continuous sweep") { play(continuous: true, sweep: true) }
                    Button("Stop", role: .destructive) { stop() }
                    Text(status).font(.caption)
                }
            }
        }.onDisappear { stop() }
            .onReceive(
                NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification).receive(
                    on: RunLoop.main)
            ) { _ in stop() }
    }

    func update() {
        switch UIDevice.current.orientation {
        case .portrait: orientation = "Portrait"
        case .portraitUpsideDown: orientation = "Upside down"
        case .landscapeLeft, .landscapeRight: orientation = "Landscape"
        case .faceUp: orientation = "Face up"
        case .faceDown: orientation = "Face down"
        default: orientation = "Unknown"
        }
    }
    func play(continuous: Bool, sweep: Bool = false) {
        stop()
        do {
            let e = try CHHapticEngine()
            e.playsHapticsOnly = true
            e.isAutoShutdownEnabled = true
            e.stoppedHandler = { [weak e] _ in
                DispatchQueue.main.async {
                    if let e, engine === e {
                        engine = nil
                        player = nil
                        status = "Stopped. Tap a preset to restart."
                    }
                }
            }
            e.resetHandler = { [weak e] in
                DispatchQueue.main.async {
                    if let e, engine === e {
                        stop()
                        status = "Engine reset. Tap to retry."
                    }
                }
            }
            engine = e
            try e.start()
            var events: [CHHapticEvent] = []
            for i in 0..<(sweep ? 10 : 1) {
                let f = sweep ? Double(i + 1) / 10 : 1
                let params = [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(strength * f)),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(sharpness * f)),
                ]
                let start = Double(i) * 0.2
                if continuous {
                    events.append(
                        CHHapticEvent(
                            eventType: .hapticContinuous, parameters: params, relativeTime: start,
                            duration: sweep ? 0.2 : 2))
                } else {
                    events.append(CHHapticEvent(eventType: .hapticTransient, parameters: params, relativeTime: start))
                }
            }
            let pattern = try CHHapticPattern(events: events, parameters: [])
            player = try e.makePlayer(with: pattern)
            try player?.start(atTime: CHHapticTimeImmediate)
            status = "Pattern started"
        } catch {
            status = error.localizedDescription
            stop()
        }
    }
    func stop() {
        try? player?.stop(atTime: CHHapticTimeImmediate)
        engine?.stop(completionHandler: nil)
        player = nil
        engine = nil
    }
}
