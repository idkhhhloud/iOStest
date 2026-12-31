import CoreBluetooth
import CoreLocation
import Network
import SwiftUI

#if ATOMCHECK_NFC
    import CoreNFC
#endif

struct ConnectivityDiagnostics: View {
    let key: String
    @State private var radio = RadioReader()
    @Environment(Reading.self) private var reading
    @State private var latency: Task<Void, Never>?
    @State private var samples: [Double] = []
    @State private var timing: [String: Double] = [:]
    @State private var attempts = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch key {
            case "path":
                Text("Active network path").font(.headline)
                ForEach(radio.path.keys.sorted(), id: \.self) { key in Stat(key, radio.path[key] ?? "—") }
                Text("A satisfied path means a route is available. Run HTTPS latency to test a public service.").font(
                    .footnote
                )
                .onAppear { radio.startPath() }
            case "latency":
                Text(
                    "Send five HTTPS requests to www.apple.com. The site receives your IP address. No diagnostic results are uploaded."
                )
                Button(latency == nil ? "Run network test" : "Cancel") {
                    if let latency {
                        latency.cancel()
                        self.latency = nil
                    } else {
                        latency = Task { await measure() }
                    }
                }.primaryAction()
                Stat("Responses / attempts", "\(samples.count) / \(attempts)")
                if !samples.isEmpty {
                    Graph(series: [samples])
                    Stat("Median", number(median) + " ms")
                    Stat("Variation • σ", number(sqrt(SampleBuffer.variance(samples))) + " ms")
                    Stat("Success", number(100 * Double(samples.count) / Double(max(1, attempts)), 0) + "%")
                    ForEach(timing.keys.sorted(), id: \.self) { key in Stat(key, number(timing[key] ?? 0) + " ms") }
                }
                Text(
                    "Includes server processing. Phase times are for the last request when available. A timeout does not establish a hardware fault."
                ).font(.caption)
            case "ble":
                Text("Scan for advertising Bluetooth LE devices nearby. Identifiers stay in this view.")
                Button(radio.scanning ? "Stop scanning" : "Scan for 15 seconds") {
                    if radio.scanning { radio.stopBLE() } else { radio.scan(reading) }
                }.primaryAction()
                Text(radio.bluetooth)
                ForEach(radio.devices.values.sorted { $0.rssi > $1.rssi }) { d in
                    VStack(alignment: .leading) {
                        Stat(d.name, "\(d.rssi) dBm")
                        ProgressView(value: min(1, max(0, Double(d.rssi + 100) / 70)))
                        Text(d.seen.formatted(date: .omitted, time: .standard) + "  " + d.services).font(.caption2)
                    }.panel()
                }
            case "gps":
                Text("Try outdoors. iOS combines available location sources. Coordinates are never saved.")
                Button("Check location") { radio.locate(reading) }.primaryAction()
                Text(radio.precision)
                if let p = radio.position {
                    Stat("Latitude", number(p.coordinate.latitude, 6))
                    Stat("Longitude", number(p.coordinate.longitude, 6))
                    Stat("Accuracy", number(p.horizontalAccuracy) + " m")
                    Stat(
                        "Altitude",
                        p.verticalAccuracy < 0 ? "—" : "\(number(p.altitude)) ± \(number(p.verticalAccuracy)) m")
                    Stat("Speed", p.speed < 0 ? "—" : number(p.speed) + " m/s")
                    Stat("Course", p.course < 0 ? "—" : number(p.course) + "°")
                    Stat("Fix", p.timestamp.formatted())
                }
            default:
                #if ATOMCHECK_NFC
                    Button("Read NDEF tag") { radio.readTag(reading) }.primaryAction()
                    Text(radio.tagStatus)
                #else
                    Text("NFC • Standard build").bold().onAppear {
                        reading.unavailable(
                            "Tag reading requires the NFC capability and a matching signed provisioning profile. This build omits it."
                        )
                    }
                #endif
            }
        }.onDisappear {
            radio.stop()
            latency?.cancel()
        }
    }
    var median: Double {
        let a = samples.sorted()
        guard !a.isEmpty else { return 0 }
        return (a[(a.count - 1) / 2] + a[a.count / 2]) / 2
    }
    func measure() async {
        samples = []
        attempts = 0
        timing = [:]
        reading.note = nil
        reading.suggestion = nil
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.timeoutIntervalForResource = 8
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        guard let url = URL(string: "https://www.apple.com/") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        for _ in 0..<5 {
            let start = CACurrentMediaTime()
            let probe = PhaseTimer()
            let response = try? await session.data(for: request, delegate: probe)
            guard !Task.isCancelled else { return }
            attempts += 1
            if let http = response?.1 as? HTTPURLResponse, (200..<400).contains(http.statusCode) {
                samples.append((CACurrentMediaTime() - start) * 1000)
                timing = probe.snapshot()
            }
        }
        reading.put(.successPercent, Double(samples.count) * 20)
        if !samples.isEmpty {
            reading.put(.medianMs, median)
            reading.put(.variationMs, sqrt(SampleBuffer.variance(samples)))
        }
        if samples.count == 5 { reading.suggestion = .passed } else { reading.note = "Some requests did not succeed." }
        latency = nil
    }
}

private final class PhaseTimer: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Double] = [:]
    func snapshot() -> [String: Double] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) { completionHandler(nil) }
    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        guard let m = metrics.transactionMetrics.last else { return }
        lock.lock()
        defer { lock.unlock() }
        func add(_ name: String, _ a: Date?, _ b: Date?) {
            if let a, let b { values[name] = b.timeIntervalSince(a) * 1000 }
        }
        add("DNS", m.domainLookupStartDate, m.domainLookupEndDate)
        add("Connect", m.connectStartDate, m.secureConnectionStartDate ?? m.connectEndDate)
        add("TLS", m.secureConnectionStartDate, m.secureConnectionEndDate)
        add("First byte", m.fetchStartDate, m.responseStartDate)
    }
}

private struct Advertisement: Identifiable {
    let id: UUID
    let name: String
    let rssi: Int
    let services: String
    var seen = Date()
}
@Observable private final class RadioReader: NSObject, CBCentralManagerDelegate, CLLocationManagerDelegate {
    private let monitor = NWPathMonitor()
    private var central: CBCentralManager?
    private var manager: CLLocationManager?
    private var reading: Reading?
    private var timer: Task<Void, Never>?
    var path: [String: String] = [:]
    var devices: [UUID: Advertisement] = [:]
    var scanning = false
    var bluetooth = ""
    var position: CLLocation?
    var precision = ""
    #if ATOMCHECK_NFC
        var session: NFCNDEFReaderSession?
        var tagStatus = ""
    #endif

    func startPath() {
        monitor.pathUpdateHandler = { [weak self] p in
            func yn(_ flag: Bool) -> String { flag ? "Yes" : "No" }
            let report = [
                "Status": p.status == .satisfied
                    ? "Satisfied" : (p.status == .requiresConnection ? "Requires connection" : "Unavailable"),
                "Wi-Fi": yn(p.usesInterfaceType(.wifi)), "Cellular": yn(p.usesInterfaceType(.cellular)),
                "Ethernet": yn(p.usesInterfaceType(.wiredEthernet)), "Expensive": yn(p.isExpensive),
                "Constrained": yn(p.isConstrained), "IPv4": yn(p.supportsIPv4), "IPv6": yn(p.supportsIPv6),
                "DNS": yn(p.supportsDNS),
            ]
            DispatchQueue.main.async { self?.path = report }
        }
        monitor.start(queue: DispatchQueue(label: "AtomCheck.path"))
    }
    func scan(_ result: Reading) {
        reading = result
        result.blocked = nil
        scanning = true
        devices = [:]
        bluetooth = "Checking Bluetooth…"
        central = CBCentralManager(delegate: self, queue: .main)
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard scanning else { return }
        switch central.state {
        case .unknown, .resetting: return
        case .poweredOn:
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
            bluetooth = "Scanning…"
            timer?.cancel()
            timer = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(15))
                if !Task.isCancelled { self?.stopBLE() }
            }
        default:
            stopBLE()
            bluetooth =
                central.state == .poweredOff
                ? "Bluetooth off"
                : (central.state == .unauthorized ? "Bluetooth permission denied" : "Bluetooth unsupported")
            reading?.unavailable(bluetooth)
        }
    }
    func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        guard scanning, RSSI.intValue != 127 else { return }
        let uuids = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let name =
            advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? "Device "
            + String(peripheral.identifier.uuidString.prefix(4))
        devices[peripheral.identifier] = Advertisement(
            id: peripheral.identifier, name: name, rssi: RSSI.intValue,
            services: uuids.map(\.uuidString).joined(separator: ", "))
    }
    func stopBLE() {
        timer?.cancel()
        if central?.isScanning == true { central?.stopScan() }
        scanning = false
        bluetooth = "Finished • \(devices.count) detected"
    }
    func locate(_ result: Reading) {
        reading = result
        result.blocked = nil
        let m = CLLocationManager()
        manager = m
        m.delegate = self
        m.desiredAccuracy = kCLLocationAccuracyBest
        if m.authorizationStatus == .notDetermined {
            m.requestWhenInUseAuthorization()
        } else {
            locationManagerDidChangeAuthorization(m)
        }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            reading?.blocked = nil
            precision = manager.accuracyAuthorization == .fullAccuracy ? "Precise enabled" : "Approximate only"
            manager.startUpdatingLocation()
        case .denied, .restricted: reading?.unavailable("Location permission denied or restricted.")
        default: break
        }
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let p = locations.last, p.horizontalAccuracy >= 0, abs(p.timestamp.timeIntervalSinceNow) < 15 else {
            return
        }
        position = p
        reading?.put(.accuracyMeters, p.horizontalAccuracy)
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        precision = error.localizedDescription
    }
    func stop() {
        monitor.cancel()
        stopBLE()
        manager?.stopUpdatingLocation()
        #if ATOMCHECK_NFC
            session?.invalidate()
        #endif
    }
}

#if ATOMCHECK_NFC
    extension RadioReader: NFCNDEFReaderSessionDelegate {
        func readTag(_ result: Reading) {
            reading = result
            guard NFCNDEFReaderSession.readingAvailable else {
                result.unavailable("NFC unavailable.")
                return
            }
            session = NFCNDEFReaderSession(delegate: self, queue: .main, invalidateAfterFirstRead: true)
            session?.alertMessage = "Hold the top of the phone near an NDEF tag."
            session?.begin()
        }
        func readerSession(_ session: NFCNDEFReaderSession, didInvalidateWithError error: Error) {
            if reading?.suggestion != .passed { tagStatus = error.localizedDescription }
            self.session = nil
        }
        func readerSession(_ session: NFCNDEFReaderSession, didDetectNDEFs messages: [NFCNDEFMessage]) {
            tagStatus = "Tag detected"
            reading?.suggestion = .passed
        }
    }
#endif
