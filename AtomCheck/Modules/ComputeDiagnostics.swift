import CryptoKit
import MetalKit
import MetricKit
import SwiftUI
import os

@Observable final class MetricListener: NSObject, MXMetricManagerSubscriber {
    static let shared = MetricListener()
    var daily = "Awaiting daily payload"
    var diagnostic = "No diagnostic delivered"
    func register() {
        MXMetricManager.shared.add(self)
        didReceive(MXMetricManager.shared.pastPayloads)
        didReceive(MXMetricManager.shared.pastDiagnosticPayloads)
    }
    func didReceive(_ payloads: [MXMetricPayload]) {
        guard let p = payloads.last else { return }
        let date = p.timeStampEnd.formatted()
        DispatchQueue.main.async { self.daily = "Last report • " + date }
    }
    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        guard let p = payloads.last else { return }
        let message =
            "\(p.crashDiagnostics?.count ?? 0) crashes • \(p.hangDiagnostics?.count ?? 0) hangs • "
            + p.timeStampEnd.formatted()
        DispatchQueue.main.async { self.diagnostic = message }
    }
}

struct ComputeDiagnostics: View {
    let key: String
    @Environment(Reading.self) private var reading
    @State private var task: Task<Void, Never>?
    @State private var message = ""
    @State private var gpu = false
    @State private var frames: [Double] = []
    @State private var gpuTime = 0.0
    @State private var runID = UUID()
    @State private var thermal = Hardware.thermal
    var body: some View {
        Stat("System thermal state", thermal)
        if key == "thermal" {
            Text(
                "The system reports thermal pressure, not degrees. MetricKit reports concern AtomCheck only and can arrive much later."
            )
            Stat("MetricKit", MetricListener.shared.daily)
            Stat("Diagnostics", MetricListener.shared.diagnostic)
        } else {
            Text(detail)
            if key == "gpu" {
                if gpu {
                    MetalSurface(
                        hdr: false, value: 0,
                        failed: {
                            stop("Metal workload unavailable.")
                            reading.unavailable(message)
                        },
                        sampled: { fps, ms in
                            guard gpu else { return }
                            frames.append(fps)
                            gpuTime = ms
                            reading.put(.fps, frames.reduce(0, +) / Double(frames.count))
                        }
                    ).frame(height: 210).clipShape(RoundedRectangle(cornerRadius: 16))
                }
                if let fps = frames.last {
                    Graph(series: [frames])
                    Stat("Throughput", number(fps) + " fps")
                    Stat("Last GPU time", number(gpuTime) + " ms")
                }
            }
            if key == "memory" {
                Stat("App headroom estimate", Hardware.bytes(Int64(os_proc_available_memory())))
            }
            if task == nil {
                Button("Run check") { start() }.primaryAction()
            } else {
                HStack {
                    ProgressView()
                    Button("Stop", role: .destructive) { stop("Stopped by user.") }
                }
            }
        }
        Text(message).monospacedDigit()
            .onReceive(
                NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification).receive(
                    on: RunLoop.main)
            ) { _ in
                thermal = Hardware.thermal
                if task != nil && ProcessInfo.processInfo.thermalState != .nominal {
                    stop("Stopped to let the device cool.")
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) {
                _ in
                if task != nil { stop("Stopped after memory warning.") }
            }.onDisappear { stop("") }
    }
    var detail: String {
        switch key {
        case "cpu":
            "Count primes through 1,200,000 once on one worker and again across active cores. Compare results and measure SHA-256 throughput."
        case "gpu":
            "Run a 10-second fragment shader workload. FPS depends on screen refresh, view size and power settings."
        case "memory":
            "Write and verify up to 32 MiB in small blocks, limited to a fraction of estimated app headroom. A safe probe cannot identify the termination limit."
        default:
            "Write, synchronize and verify a temporary 16 MiB file. File caching affects throughput. Test data is removed on exit."
        }
    }
    func stop(_ text: String) {
        runID = UUID()
        task?.cancel()
        task = nil
        gpu = false
        message = text
    }
    func start() {
        reading.blocked = nil
        reading.suggestion = nil
        guard ProcessInfo.processInfo.thermalState == .nominal else {
            message = "Wait for nominal temperature."
            return
        }
        message = "Running…"
        let id = UUID()
        runID = id
        frames = []
        gpu = key == "gpu"
        task = Task {
            defer {
                if runID == id {
                    task = nil
                    gpu = false
                }
            }
            do {
                if key == "gpu" {
                    try await Task.sleep(for: .seconds(10))
                    guard runID == id else { return }
                    guard !frames.isEmpty else { throw ProbeError.unavailable }
                    message = "Average \(number(frames.reduce(0,+)/Double(frames.count))) fps"
                } else {
                    let result = try await Bench.run(key)
                    guard runID == id else { return }
                    for (metric, value) in result { reading.put(metric, value) }
                    message = result.sorted { $0.key.rawValue < $1.key.rawValue }.map {
                        $0.key.rawValue + "   " + number($0.value)
                    }.joined(separator: "\n")
                }
                reading.suggestion = .passed
            } catch {
                guard runID == id else { return }
                if case ProbeError.integrity = error {
                    message = "Verification mismatch. Repeat to confirm."
                    reading.suggestion = .failed
                } else {
                    message = "Probe unavailable or interrupted. Check temperature, free space and memory headroom."
                }
            }
        }
    }
}

private enum ProbeError: Error { case unavailable, integrity }

private enum Bench {
    static func check() throws {
        try Task.checkCancellation()
        guard ProcessInfo.processInfo.thermalState == .nominal else { throw ProbeError.unavailable }
    }
    static func primes(_ range: Range<Int>) throws -> Int {
        var count = 0
        for n in range {
            if n % 2048 == 0 { try check() }
            if n == 2 {
                count += 1
                continue
            }
            if n < 2 || n % 2 == 0 { continue }
            var d = 3
            while d * d <= n && n % d != 0 { d += 2 }
            if d * d > n { count += 1 }
        }
        return count
    }
    static func run(_ key: String) async throws -> [Metric: Double] {
        try check()
        if key == "memory" { return try memory() }
        if key == "disk" { return try disk() }
        let upper = 1_200_001
        let start = CACurrentMediaTime()
        let one = try primes(0..<upper)
        let single = CACurrentMediaTime()
        let workers = min(8, max(1, ProcessInfo.processInfo.activeProcessorCount))
        let many = try await withThrowingTaskGroup(of: Int.self) { group in
            for i in 0..<workers {
                let lower = i * upper / workers
                let end = (i + 1) * upper / workers
                group.addTask { try primes(lower..<end) }
            }
            var count = 0
            for try await part in group { count += part }
            return count
        }
        let multi = CACurrentMediaTime()
        guard one == many && one == 92938 else { throw ProbeError.integrity }
        let data = Data(repeating: 0x5A, count: 1_000_000)
        var hash = SHA256()
        for _ in 0..<32 {
            try check()
            hash.update(data: data)
        }
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest == "a7eaab091385998b0e71b6d73d8f98b9f15f524a8588d0dca1d8238571b8ee7d" else {
            throw ProbeError.integrity
        }
        return [
            .cpuSingleMs: (single - start) * 1000, .cpuMultiMs: (multi - single) * 1000,
            .hashMBps: 32 / max(0.000001, CACurrentMediaTime() - multi),
        ]
    }
    static func memory() throws -> [Metric: Double] {
        let mib = 1024 * 1024
        let limit = min(32, Int(os_proc_available_memory()) / (mib * 16))
        guard limit > 0 else { throw ProbeError.unavailable }
        var blocks: [Data] = []
        for i in 0..<limit {
            try check()
            guard os_proc_available_memory() > 64 * mib else { throw ProbeError.unavailable }
            blocks.append(Data(repeating: UInt8(i + 1), count: mib))
        }
        for (i, data) in blocks.enumerated() {
            try check()
            guard data.allSatisfy({ $0 == UInt8(i + 1) }) else { throw ProbeError.integrity }
        }
        return [.verifiedMiB: Double(limit)]
    }
    static func disk() throws -> [Metric: Double] {
        let dir = URL.temporaryDirectory
        let free = try dir.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity ?? 0
        guard free > 256 * 1024 * 1024 else { throw ProbeError.unavailable }
        let url = dir.appending(path: UUID().uuidString)
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw ProbeError.unavailable }
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try FileHandle(forUpdating: url)
        defer { try? file.close() }
        let block = Data(repeating: 0xA7, count: 1024 * 1024)
        let t = CACurrentMediaTime()
        for _ in 0..<16 {
            try check()
            try file.write(contentsOf: block)
        }
        try file.synchronize()
        try file.seek(toOffset: 0)
        let u = CACurrentMediaTime()
        for _ in 0..<16 {
            try check()
            guard try file.read(upToCount: block.count) == block else { throw ProbeError.integrity }
        }
        let mb = 16 * Double(block.count) / 1e6
        return [.writeMBps: mb / max(0.000001, u - t), .readMBps: mb / max(0.000001, CACurrentMediaTime() - u)]
    }
}
