import AVFAudio
import SwiftUI

struct AudioDiagnostics: View {
    let key: String
    @Environment(Reading.self) private var reading
    @State private var audio = SoundCheck()
    @State private var frequency = 440.0
    @State private var source = ""
    @Environment(\.scenePhase) var phase
    var body: some View {
        Text("Start at low system volume. Remove headphones before tone tests. A route change stops the test.")
            .foregroundStyle(.orange)
        Stat("Output", audio.output)
        Stat("Input", audio.input)
        Stat("Format", audio.format)
        if key == "mic" {
            Text(
                "Speak near the selected microphone. A source may combine several capsules. The last three seconds stay in memory for playback."
            )
            if !audio.sources.isEmpty {
                Picker("Input source", selection: $source) {
                    Text("Automatic").tag("")
                    ForEach(audio.sources, id: \.self) { Text($0).tag($0) }
                }.disabled(audio.running)
            }
            Graph(series: [audio.wave])
            Stat("RMS", number(audio.rms, 1) + " dBFS")
            ProgressView(value: min(1, max(0, (audio.rms + 80) / 80)))
            Stat("Peak", audio.peak >= -0.1 ? "Clipping" : number(audio.peak, 1) + " dBFS")
            Button(audio.running ? "Stop" : "Monitor microphone") {
                if audio.running {
                    audio.stop()
                    return
                }
                Task {
                    guard await AVAudioApplication.requestRecordPermission() else {
                        reading.unavailable("Microphone permission denied.")
                        return
                    }
                    if audio.visible && phase != .background { audio.record(source, reading) }
                }
            }.primaryAction()
            if !audio.running && !audio.samples.isEmpty {
                Button("Play recent sample") { audio.play(.sample, frequency: 0) }
            }
        } else if key == "route" {
            Text(
                "Connect and disconnect an accessory. Check that the active output follows it. Bluetooth profiles may change during recording."
            )
            Button("Refresh route") { audio.refresh() }
        } else {
            if key == "sweep" {
                Stat("Test tone", "\(Int(frequency)) Hz")
                Slider(value: $frequency, in: 20...20000)
                Button("Play selected frequency") { audio.play(.center, frequency: frequency) }
                Button("Sweep 20 Hz to 20 kHz • 8 s") { audio.play(.sweep, frequency: 20) }
                Text("Limited by the route’s sample rate and speaker response. Stop if uncomfortable.").font(.caption)
            } else if key == "phase" {
                Button("In phase") { audio.play(.center, frequency: 440) }
                Button("Inverted right channel") { audio.play(.inverted, frequency: 440) }
            } else {
                Text(
                    "Rotate into landscape and compare channels. iOS chooses the physical drivers. Test receiver and speaker routes with accessories disconnected."
                )
                HStack {
                    Button("Left") { audio.play(.left, frequency: 440) }
                    Button("Right") { audio.play(.right, frequency: 440) }
                }
                Button("Receiver route") { audio.play(.receiver, frequency: 440) }
                Button("Loudspeaker route") { audio.play(.speaker, frequency: 440) }
            }
            Button("Stop playback", role: .destructive) { audio.stop() }.buttonStyle(.bordered)
        }
        Text(audio.message).font(.callout).foregroundStyle(.secondary)
            .onAppear {
                audio.visible = true
                audio.refresh()
            }
            .onDisappear {
                audio.visible = false
                audio.stop()
            }
            .onChange(of: phase) { _, state in if state != .active { audio.stop() } }
            .onReceive(
                NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(
                    on: RunLoop.main)
            ) { event in
                let raw = event.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
                if let reason = AVAudioSession.RouteChangeReason(rawValue: raw),
                    [.newDeviceAvailable, .oldDeviceUnavailable, .noSuitableRouteForCategory].contains(reason)
                {
                    audio.stop()
                }
                audio.refresh()
            }
            .onReceive(
                NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification).receive(
                    on: RunLoop.main)
            ) { _ in audio.stop() }
            .onReceive(
                NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereResetNotification).receive(
                    on: RunLoop.main)
            ) { _ in
                audio.stop()
                audio.refresh()
            }
    }
}

private enum Signal { case left, right, receiver, speaker, center, inverted, sweep, sample }

@Observable private final class SoundCheck {
    let session = AVAudioSession.sharedInstance()
    var visible = false
    var output = ""
    var input = ""
    var format = ""
    var message = ""
    var wave: [Double] = []
    var rms = -100.0
    var peak = -100.0
    var running = false
    var sources: [String] = []
    @ObservationIgnored var samples: [Float] = []
    @ObservationIgnored var recordedRate = 48000.0
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var listening = false
    private var token = UUID()
    private var active = false

    func refresh() {
        let route = session.currentRoute
        output = route.outputs.map { $0.portName + " • " + $0.portType.rawValue }.joined(separator: ", ")
        input = route.inputs.first?.portName ?? "Inactive"
        format =
            "\(Int(session.sampleRate)) Hz • \(session.outputNumberOfChannels) out / \(session.inputNumberOfChannels) in"
    }

    func record(_ source: String, _ result: Reading) {
        stop()
        do {
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
            try session.setActive(true)
            active = true
            if let mic = session.availableInputs?.first(where: { $0.portType == .builtInMic }) {
                try session.setPreferredInput(mic)
                sources = mic.dataSources?.map(\.dataSourceName) ?? []
                try mic.setPreferredDataSource(mic.dataSources?.first { $0.dataSourceName == source })
            }
            let e = AVAudioEngine()
            engine = e
            let node = e.inputNode
            let fmt = node.outputFormat(forBus: 0)
            guard fmt.sampleRate > 0, fmt.channelCount > 0 else {
                stop()
                result.unavailable("No active input.")
                return
            }
            recordedRate = fmt.sampleRate
            samples = []
            let id = token
            node.installTap(onBus: 0, bufferSize: 2048, format: nil) { [weak self] buffer, _ in
                guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
                let chunk = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
                DispatchQueue.main.async {
                    guard let self, self.token == id else { return }
                    self.samples.append(contentsOf: chunk)
                    let overflow = self.samples.count - Int(self.recordedRate * 3)
                    if overflow > 0 { self.samples.removeFirst(overflow) }
                    let power = chunk.reduce(0.0) { $0 + Double($1 * $1) } / Double(chunk.count)
                    self.rms = 10 * log10(max(1e-10, power))
                    self.peak = 20 * log10(max(1e-5, Double(chunk.map { abs($0) }.max() ?? 0)))
                    self.wave = stride(from: 0, to: chunk.count, by: max(1, chunk.count / 220)).map {
                        Double(chunk[$0])
                    }
                    result.put(.dBFS, self.rms)
                }
            }
            listening = true
            try e.start()
            running = true
            message =
                "Monitoring • "
                + (session.currentRoute.inputs.first?.selectedDataSource?.dataSourceName ?? "system source")
            refresh()
        } catch {
            stop()
            message = error.localizedDescription
        }
    }

    func play(_ mode: Signal, frequency: Double) {
        stop()
        do {
            if mode == .receiver || mode == .speaker {
                try session.setCategory(.playAndRecord, mode: .default)
            } else {
                try session.setCategory(.playback, mode: .default)
            }
            try session.setActive(true)
            active = true
            if mode == .receiver || mode == .speaker {
                try session.overrideOutputAudioPort(mode == .speaker ? .speaker : .none)
            }
            refresh()
            if mode == .receiver && session.currentRoute.outputs.first?.portType != .builtInReceiver {
                stop()
                message = "Receiver unavailable on this route."
                return
            }
            let rate = mode == .sample ? recordedRate : session.sampleRate
            guard rate >= 8000, let fmt = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else {
                stop()
                return
            }
            let n = mode == .sample ? samples.count : Int(rate * (mode == .sweep ? 8 : 2))
            guard n > 0, let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n)),
                let channels = buf.floatChannelData
            else {
                stop()
                return
            }
            buf.frameLength = AVAudioFrameCount(n)
            var phase = 0.0
            for i in 0..<n {
                let hz = mode == .sweep ? 20 * pow(1000, Double(i) / Double(n)) : frequency
                phase += 2 * Double.pi * min(rate * 0.45, hz) / rate
                let envelope = min(1, Double(min(i, n - i)) / max(1, rate * 0.015))
                let sample = mode == .sample ? samples[i] * 0.65 : Float(0.065 * sin(phase) * envelope)
                channels[0][i] = mode == .right ? 0 : sample
                channels[1][i] = mode == .left ? 0 : (mode == .inverted ? -sample : sample)
            }
            let e = AVAudioEngine()
            let p = AVAudioPlayerNode()
            engine = e
            player = p
            e.attach(p)
            e.connect(p, to: e.mainMixerNode, format: fmt)
            try e.start()
            let id = token
            p.scheduleBuffer(buf, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                DispatchQueue.main.async { if self?.token == id { self?.stop() } }
            }
            p.play()
            running = true
            message = session.outputNumberOfChannels < 2 ? "Mono route • stereo isolation unavailable" : "Playing"
        } catch {
            stop()
            message = error.localizedDescription
        }
    }
    func stop() {
        token = UUID()
        if listening {
            engine?.inputNode.removeTap(onBus: 0)
            listening = false
        }
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
        if active {
            if session.category == .playAndRecord { try? session.overrideOutputAudioPort(.none) }
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            active = false
        }
        running = false
        message = ""
    }
}
