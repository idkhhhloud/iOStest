import Darwin
import SwiftUI

enum Hardware {
    static let identifier: String = {
        var sys = utsname()
        uname(&sys)
        let size = MemoryLayout.size(ofValue: sys.machine)
        return withUnsafePointer(to: &sys.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: size) { String(cString: $0) }
        }
    }()
    static var name: String {
        #if targetEnvironment(simulator)
            return "iOS Simulator"
        #else
            return [
                "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus", "iPhone15,2": "iPhone 14 Pro",
                "iPhone15,3": "iPhone 14 Pro Max",
            ][identifier] ?? identifier
        #endif
    }
    static var thermal: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: "Nominal"
        case .fair: "Fair"
        case .serious: "Serious"
        case .critical: "Critical"
        @unknown default: "Unknown"
        }
    }
    static func bytes(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }
    @MainActor static var level: String {
        let value = UIDevice.current.batteryLevel
        return value < 0 ? "Unknown" : "\(Int((value * 100).rounded()))%"
    }
    @MainActor static var charging: String {
        switch UIDevice.current.batteryState {
        case .charging: "Charging"
        case .full: "Full"
        case .unplugged: "Unplugged"
        default: "Unknown"
        }
    }
}

struct LiveSummary: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            HStack {
                tile("Battery", Hardware.level, "battery.75")
                tile("Thermal", Hardware.thermal, "thermometer.medium")
                tile("RAM", Hardware.bytes(Int64(ProcessInfo.processInfo.physicalMemory)), "memorychip")
            }
        }
    }
    func tile(_ title: String, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon).foregroundStyle(Color.aqua)
            Text(value).font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.65)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }.panel()
    }
}

struct DeviceDiagnostics: View {
    let key: String
    @Environment(Reading.self) private var reading
    @State private var storage: [(String, String)] = []
    var body: some View {
        let process = ProcessInfo.processInfo
        if key == "battery" {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                VStack(spacing: 14) {
                    Text(Hardware.level).font(.system(size: 54, weight: .semibold, design: .rounded))
                    Stat("Power source", Hardware.charging)
                    Stat("Low Power Mode", process.isLowPowerModeEnabled ? "On" : "Off")
                    Stat("Thermal state", Hardware.thermal)
                }.panel().onChange(of: UIDevice.current.batteryLevel, initial: true) { _, level in
                    if level >= 0 {
                        reading.put(.batteryPercent, Double(level * 100).rounded())
                    } else {
                        reading.unavailable("Battery readings unavailable on this device.")
                    }
                }
            }
            Text(
                "Connect and disconnect power to verify the charging state. iOS may report battery levels in 5% steps.")
        } else {
            let screen = UIScreen.main
            VStack(spacing: 12) {
                Stat("Model", Hardware.name)
                Stat("Identifier", Hardware.identifier)
                if Hardware.identifier == "iPhone14,7" { Stat("Chip • model specification", "A15 Bionic") }
                Stat("iOS", UIDevice.current.systemVersion)
                Stat("Physical memory", Hardware.bytes(Int64(process.physicalMemory)))
                Stat("Active / total CPUs", "\(process.activeProcessorCount) / \(process.processorCount)")
                Stat("Native pixels", "\(Int(screen.nativeBounds.width)) × \(Int(screen.nativeBounds.height))")
                Stat("Scale / native", "\(number(screen.scale)) / \(number(screen.nativeScale))")
                Stat("Maximum refresh", "\(screen.maximumFramesPerSecond) Hz")
            }.panel()
            VStack(spacing: 12) {
                ForEach(storage, id: \.0) { Stat($0.0, $0.1) }
            }.panel().task {
                storage = await Task.detached(priority: .utility) { Self.diskInfo() }.value
            }
            Text("Volume estimates include shared system storage. iOS keeps other apps’ data private.").font(.caption)
        }
    }
    nonisolated static func diskInfo() -> [(String, String)] {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        guard let v = try? home.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]),
            let total = v.volumeTotalCapacity, let free = v.volumeAvailableCapacity
        else { return [("Storage", "Unavailable")] }
        var size: Int64 = 0
        if let files = FileManager.default.enumerator(at: home, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let url as URL in files {
                size += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }
        return [
            ("Total", Hardware.bytes(Int64(total))), ("Available", Hardware.bytes(Int64(free))),
            ("In use", Hardware.bytes(Int64(total - free))), ("App data", Hardware.bytes(size)),
        ]
    }
}
