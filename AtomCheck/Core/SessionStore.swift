import SwiftUI

@Observable final class SessionStore {
    private var archive: Archive
    private let file: URL
    var warning: String?
    private var writeAllowed = true
    var current: Session { archive.sessions[0] }
    var sessions: [Session] { archive.sessions }

    static func fresh() -> Session {
        Session(model: Hardware.identifier, system: ProcessInfo.processInfo.operatingSystemVersionString)
    }
    init(file: URL = URL.applicationSupportDirectory.appending(path: "AtomCheck/history.json")) {
        self.file = file
        archive = Archive(Self.fresh())
        if FileManager.default.fileExists(atPath: file.path) {
            do { archive = try Archive.load(from: file) } catch {
                let backup = file.deletingLastPathComponent().appending(path: UUID().uuidString + ".backup")
                do {
                    try FileManager.default.moveItem(at: file, to: backup)
                    warning = "Previous history was unreadable. A backup was preserved."
                } catch {
                    writeAllowed = false
                    warning = "History unavailable. New results are temporary."
                }
            }
        }
    }
    func save() {
        guard writeAllowed else { return }
        do { try archive.save(to: file) } catch { warning = "Could not save history. " + error.localizedDescription }
    }
    func record(_ check: Check, _ entry: ResultEntry) {
        archive.sessions[0].results[check.id] = entry
        save()
    }
    func newSession() {
        if !current.results.isEmpty {
            archive.sessions.insert(Self.fresh(), at: 0)
            save()
        }
    }
    func delete(_ id: UUID?) {
        let deletingCurrent = id == current.id
        archive.sessions.removeAll { id == nil || $0.id == id }
        if archive.sessions.isEmpty || deletingCurrent {
            archive.sessions.insert(Self.fresh(), at: 0)
        }
        save()
    }

}

// Keep sensitive previews and route/location details out of this allowlist.
enum Metric: String, CaseIterable {
    case fps, jitterMs, missedFrames, coveragePercent, maxTouches, sampleCount, samplesPerSecond
    case dBFS, durationMs, medianMs, variationMs, successPercent, accuracyMeters
    case cpuSingleMs, cpuMultiMs, hashMBps, verifiedMiB, readMBps, writeMBps, batteryPercent
}

@Observable final class Reading {
    private(set) var metrics: [String: Double] = [:]
    var blocked: String?
    var suggestion: Status?
    var note: String?
    func put(_ key: Metric, _ number: Double) {
        if number.isFinite { metrics[key.rawValue] = number }
    }
    func unavailable(_ message: String) {
        suggestion = nil
        blocked = message
    }
    func entry(_ status: Status) -> ResultEntry {
        ResultEntry(
            status: status, verification: suggestion == status ? "measured, confirmed" : "manual",
            date: Date(), measurements: metrics, reason: blocked ?? note)
    }
}
