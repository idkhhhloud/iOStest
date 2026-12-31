import SwiftUI

struct TestHost: View {
    let check: Check
    let guided: Bool
    let finish: (ResultEntry?) -> Void
    @Environment(\.scenePhase) private var phase
    @State private var reading = Reading()
    @State private var paused = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading) {
                    Text(check.category.title.uppercased()).font(.caption2.bold()).foregroundStyle(Color.aqua)
                    Text(check.title).font(.title2.bold())
                }
                Spacer()
                Button(guided ? "Pause" : "Close") { finish(nil) }
            }.padding()
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if paused {
                        Text("Test paused while AtomCheck was in the background.")
                        Button("Restart test") {
                            reading = Reading()
                            paused = false
                        }.primaryAction()
                    } else {
                        module
                    }
                    if let reason = reading.blocked {
                        Text(reason).foregroundStyle(.orange)
                        SettingsLink()
                    }
                    if let note = reading.note { Text(note).foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding()
            }
            Divider()
            VStack(spacing: 12) {
                Text(
                    reading.blocked != nil
                        ? "Unavailable • record as skipped"
                        : (reading.suggestion.map { "Measured result • confirm " + $0.rawValue }
                            ?? "Verify the behavior, then record your result.")
                )
                .font(.caption).foregroundStyle(.secondary)
                HStack {
                    ForEach([Status.passed, .failed, .skipped], id: \.self) { status in
                        Button {
                            finish(reading.entry(status))
                        } label: {
                            Label(status == .skipped ? "Skip" : status.rawValue, systemImage: status.icon)
                                .font(.subheadline.bold()).frame(maxWidth: .infinity)
                        }.buttonStyle(.bordered).tint(status.color)
                            .disabled(status != .skipped && (reading.blocked != nil || paused))
                    }
                }
            }.padding()
        }
        .environment(reading)
        .background(.black)
        .onChange(of: phase) { _, state in
            if state == .background { paused = true }
        }
    }

    @ViewBuilder var module: some View {
        switch check.category {
        case .display: DisplayDiagnostics(key: check.key)
        case .touch: TouchDiagnostics(key: check.key)
        case .motion: MotionDiagnostics(key: check.key)
        case .camera: CameraDiagnostics(key: check.key)
        case .audio: AudioDiagnostics(key: check.key)
        case .haptics: HapticsDiagnostics(key: check.key)
        case .security: BiometricsDiagnostics(key: check.key)
        case .radio: ConnectivityDiagnostics(key: check.key)
        case .compute: ComputeDiagnostics(key: check.key)
        case .device: DeviceDiagnostics(key: check.key)
        }
    }
}
