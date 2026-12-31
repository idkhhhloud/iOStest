import SwiftUI

struct InfoView: View {
    private let limits: [(String, String)] = [
        (
            "Battery cycles, temperature, voltage & health",
            "Settings → Battery → Battery Health & Charging on iPhone 14. Cycle count may be unavailable. Charging state and percentage are estimates."
        ),
        (
            "Baseband RSRP, RSRQ & SINR",
            "In Phone, enter *3001#12345#* and tap Call for Field Test Mode. Carrier and iOS support vary."
        ),
        (
            "CPU & GPU diode temperatures",
            "The system exposes a thermal state. No per-core clock or temperature telemetry is available."
        ),
        (
            "Face ID mesh & enrollment data",
            "Authentication returns a result. TrueDepth camera capture is separate from protected Face ID data."
        ),
        (
            "Touch force, mute switch & rotation lock",
            "iPhone 14 has no 3D Touch sensor. Confirm the switch visually and check orientation lock in Control Center."
        ),
        ("Display nits & ambient light", "Use a calibrated light meter. EDR measures relative headroom."),
        (
            "Audio components",
            "Channels, receiver routes and available microphone sources may combine physical components. Confirm by listening."
        ),
        (
            "Wi-Fi signal, GPS satellites & identifiers",
            "See Wi-Fi settings and Settings → General → About. Location accuracy is an estimate. Bluetooth lists advertising devices only."
        ),
        (
            "Storage wear & system memory",
            "Only application memory headroom and file verification are available. File caches affect throughput."
        ),
        (
            "NFC",
            "The standard build omits the tag-reading entitlement. An enterprise certificate alone does not enable tag reading."
        ),
    ]
    var body: some View {
        List {
            Section("AtomCheck") {
                Stat("Device", Hardware.name)
                Stat("Tests", "\(Check.all.count)")
                Text(
                    "Start each check on demand. A pass confirms only the displayed measurement or your observation. Skipped tests count toward completion."
                )
                SettingsLink()
            }
            Section("Privacy") {
                Text(
                    "Session history is local. Only the HTTPS test contacts www.apple.com. Share reports explicitly from Reports. System services such as Location may use their own network connections."
                )
            }
            Section("Sandboxed by iOS") {
                ForEach(limits, id: \.0) { item in
                    DisclosureGroup(item.0) { Text(item.1).font(.subheadline).textSelection(.enabled) }
                }
            }
        }.navigationTitle("Info")
    }
}
