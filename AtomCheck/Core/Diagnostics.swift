import Foundation

enum Category: String, CaseIterable, Identifiable {
    case display, touch, motion, camera, audio, haptics, security, radio, compute, device
    var id: Self { self }
    var title: String {
        switch self {
        case .display: "Display & optics"
        case .touch: "Touch & digitizer"
        case .motion: "Motion & environment"
        case .camera: "Cameras & torch"
        case .audio: "Audio & microphones"
        case .haptics: "Haptics & controls"
        case .security: "Biometrics & security"
        case .radio: "Radios & location"
        case .compute: "Compute & thermal"
        case .device: "Device & battery"
        }
    }
    var icon: String {
        switch self {
        case .display: "sun.max"
        case .touch: "hand.tap"
        case .motion: "gyroscope"
        case .camera: "camera"
        case .audio: "waveform"
        case .haptics: "iphone.radiowaves.left.and.right"
        case .security: "faceid"
        case .radio: "antenna.radiowaves.left.and.right"
        case .compute: "cpu"
        case .device: "battery.75"
        }
    }
    var checks: [Check] {
        let items: [(String, String)]
        switch self {
        case .display:
            items = [
                ("pixel", "Dead pixels"), ("uniform", "OLED uniformity & gradients"), ("hdr", "HDR brightness ramp"),
                ("frames", "Frame pacing"),
            ]
        case .touch:
            items = [("grid", "Touch coverage"), ("multi", "Multi-touch & gestures"), ("edges", "Screen boundaries")]
        case .motion:
            items = [
                ("accel", "Accelerometer"), ("gyro", "Gyroscope"), ("mag", "Magnetometer & compass"),
                ("baro", "Pressure & altitude"), ("attitude", "Roll, pitch & yaw"), ("proximity", "Proximity"),
            ]
        case .camera:
            items = [
                ("wide", "Rear wide"), ("ultra", "Rear ultra-wide"), ("front", "Front TrueDepth"),
                ("torch", "Torch brightness"), ("flash", "Flash sync"),
            ]
        case .audio:
            items = [
                ("stereo", "Stereo & receiver"), ("sweep", "Frequency sweep"), ("phase", "Channel phase"),
                ("mic", "Microphone inputs"), ("route", "Audio route"),
            ]
        case .haptics:
            items = [
                ("engine", "Haptic engine"), ("impact", "Impact presets"), ("volume", "Volume buttons"),
                ("silent", "Ring / silent switch"), ("rotation", "Rotation"),
            ]
        case .security: items = [("face", "Face ID"), ("owner", "Device authentication")]
        case .radio:
            items = [
                ("path", "Network interfaces"), ("latency", "HTTPS latency"), ("ble", "Bluetooth LE"),
                ("nfc", "NFC tag reader"), ("gps", "Location accuracy"),
            ]
        case .compute:
            items = [
                ("cpu", "CPU throughput"), ("gpu", "Metal workload"), ("memory", "Memory integrity"),
                ("disk", "Storage read / write"), ("thermal", "Thermal state & MetricKit"),
            ]
        case .device: items = [("spec", "Device information"), ("battery", "Battery & charging")]
        }
        return items.map { Check(category: self, key: $0.0, title: $0.1) }
    }
}

struct Check: Identifiable, Hashable {
    let category: Category
    let key: String
    let title: String
    var id: String { category.rawValue + "." + key }
    static let all = Category.allCases.flatMap(\.checks)
}

enum Status: String, Codable, CaseIterable {
    case passed = "Pass"
    case failed = "Fail"
    case skipped = "Skipped"
    case untested = "Untested"
}

struct ResultEntry: Codable {
    let status: Status
    let verification: String
    let date: Date
    let measurements: [String: Double]
    var reason: String?
}

struct Session: Identifiable, Codable {
    var id = UUID()
    var started = Date()
    let model: String
    let system: String
    var results: [String: ResultEntry] = [:]

    func status(_ check: Check) -> Status { results[check.id]?.status ?? .untested }
    func count(_ status: Status) -> Int { Check.all.filter { self.status($0) == status }.count }
    var completed: Int { Check.all.count - count(.untested) }
    var next: Check? { Check.all.first { status($0) == .untested } }
}

struct Archive: Codable {
    let schemaVersion: Int
    var sessions: [Session]

    init(_ first: Session) {
        schemaVersion = 1
        sessions = [first]
    }

    func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }

    static func load(from url: URL) throws -> Archive {
        let archive = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        guard archive.schemaVersion == 1, !archive.sessions.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        return archive
    }
}

extension Session {
    struct Export: Encodable {
        struct Row: Encodable {
            let id: String
            let title: String
            let status: Status
            let result: ResultEntry?
        }

        let schemaVersion = 1
        let model: String
        let system: String
        let started: Date
        let summary: [String: Int]
        let tests: [Row]
    }
    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let totals = Dictionary(uniqueKeysWithValues: Status.allCases.map { ($0.rawValue, count($0)) })
        let tests = Check.all.map { Export.Row(id: $0.id, title: $0.title, status: status($0), result: results[$0.id]) }
        return try encoder.encode(Export(model: model, system: system, started: started, summary: totals, tests: tests))
    }
}
