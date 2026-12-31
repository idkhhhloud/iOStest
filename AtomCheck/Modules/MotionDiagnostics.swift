import CoreLocation
import CoreMotion
import SwiftUI

struct MotionDiagnostics: View {
    let key: String
    @State private var sensor = SensorReader()
    @Environment(Reading.self) var reading
    var body: some View {
        if key == "proximity" {
            Text("Cover the sensor near the earpiece, then uncover it. The screen may turn off while covered.")
            Text(sensor.near ? "Near" : "Far").font(.largeTitle.bold())
            Stat("State transitions", "\(sensor.transitions)")
            Button(sensor.active ? "Stop monitoring" : "Enable proximity") {
                if sensor.active { sensor.stop() } else { sensor.start(key, reading) }
            }.primaryAction()
        } else {
            Text(
                key == "baro"
                    ? "Change elevation to check relative altitude. Pressure and altitude use separate scales."
                    : "Rotate and tilt the phone slowly. Look for a continuous response on each axis.")
            Stat("Sample rate", number(sensor.rate, 1) + " Hz")
            if key != "baro" { Graph(series: sensor.axes) }
            if key == "mag" {
                Stat("Magnetic heading", sensor.heading)
                if sensor.interference {
                    Text("Low calibration accuracy or unusual field strength. Move away from magnets and metal.")
                        .foregroundStyle(.orange)
                }
            }
            ForEach(sensor.axes.indices, id: \.self) { i in
                let values = sensor.axes[i]
                let variance = SampleBuffer.variance(values)
                VStack(spacing: 8) {
                    HStack {
                        Circle().fill([Color.aqua, .orange, .purple][i % 3]).frame(width: 8, height: 8)
                        Text(sensor.names[i]).bold()
                        Spacer()
                        Text(number(values.last ?? 0, 3)).monospacedDigit()
                    }
                    if key == "baro" { Graph(series: [values]) }
                    Stat("Min / max", number(values.min() ?? 0, 3) + " / " + number(values.max() ?? 0, 3))
                    Stat("Mean", number(values.reduce(0, +) / Double(max(1, values.count)), 3))
                    Stat("Variance / σ", number(variance, 4) + " / " + number(sqrt(variance), 4))
                }.panel()
            }
            if sensor.axes.isEmpty && reading.blocked == nil { ProgressView("Waiting for samples…") }
        }
        Spacer().frame(height: 1).onAppear { if key != "proximity" { sensor.start(key, reading) } }.onDisappear {
            sensor.stop()
        }
    }
}

@Observable private final class SensorReader: NSObject, CLLocationManagerDelegate {
    private let manager = CMMotionManager()
    private let altimeter = CMAltimeter()
    private var compass: CLLocationManager?
    private var token: NSObjectProtocol?
    private var reading: Reading?
    private var buffer = SampleBuffer()
    private var count = 0
    private var first = 0.0
    private var published = 0.0
    var axes: [[Double]] = []
    var rate = 0.0
    var near = false
    var active = false
    var transitions = 0
    var heading = "Waiting"
    var interference = false
    var names: [String] = []

    func start(_ key: String, _ result: Reading) {
        active = true
        reading = result
        let unit = ["accel": "g", "gyro": "rad/s", "mag": "µT"][key] ?? ""
        names = ["X", "Y", "Z"].map { $0 + " • " + unit }
        let dt = 1.0 / 60
        switch key {
        case "accel" where manager.isAccelerometerAvailable:
            manager.accelerometerUpdateInterval = dt
            manager.startAccelerometerUpdates(to: .main) { [weak self] sample, _ in
                guard let s = sample else {
                    self?.unavailable()
                    return
                }
                let v = s.acceleration
                self?.add([v.x, v.y, v.z], s.timestamp)
            }
        case "gyro" where manager.isGyroAvailable:
            manager.gyroUpdateInterval = dt
            manager.startGyroUpdates(to: .main) { [weak self] sample, _ in
                guard let s = sample else {
                    self?.unavailable()
                    return
                }
                let v = s.rotationRate
                self?.add([v.x, v.y, v.z], s.timestamp)
            }
        case "attitude" where manager.isDeviceMotionAvailable:
            names = ["Roll °", "Pitch °", "Yaw °"]
            manager.deviceMotionUpdateInterval = dt
            manager.startDeviceMotionUpdates(to: .main) { [weak self] sample, _ in
                guard let s = sample else {
                    self?.unavailable()
                    return
                }
                let v = s.attitude
                self?.add([v.roll, v.pitch, v.yaw].map { $0 * 180 / .pi }, s.timestamp)
            }
        case "mag" where manager.isMagnetometerAvailable:
            if CLLocationManager.headingAvailable() {
                compass = CLLocationManager()
                compass?.delegate = self
                compass?.startUpdatingHeading()
            }
            manager.magnetometerUpdateInterval = dt
            manager.startMagnetometerUpdates(to: .main) { [weak self] sample, _ in
                guard let s = sample else {
                    self?.unavailable()
                    return
                }
                let v = s.magneticField
                self?.add([v.x, v.y, v.z], s.timestamp)
            }
        case "baro" where CMAltimeter.isRelativeAltitudeAvailable():
            names = ["Pressure • kPa", "Pressure • hPa", "Relative altitude • m"]
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] sample, _ in
                guard let s = sample else {
                    self?.unavailable()
                    return
                }
                let pressure = s.pressure.doubleValue
                self?.add([pressure, pressure * 10, s.relativeAltitude.doubleValue], s.timestamp)
            }
        case "proximity":
            let device = UIDevice.current
            device.isProximityMonitoringEnabled = true
            guard device.isProximityMonitoringEnabled else {
                unavailable()
                return
            }
            near = device.proximityState
            token = NotificationCenter.default.addObserver(
                forName: UIDevice.proximityStateDidChangeNotification, object: device, queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.near = device.proximityState
                self.transitions += 1
                if self.transitions >= 2 { result.suggestion = .passed }
            }
        default: unavailable()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading h: CLHeading) {
        heading =
            h.headingAccuracy < 0 ? "Uncalibrated" : "\(number(h.magneticHeading,1))° ± \(number(h.headingAccuracy,1))°"
        let field = sqrt(h.x * h.x + h.y * h.y + h.z * h.z)
        interference = h.headingAccuracy < 0 || h.headingAccuracy > 25 || field > 100
    }
    func add(_ values: [Double], _ time: Double) {
        guard active, values.allSatisfy(\.isFinite) else { return }
        count += 1
        if count == 1 { first = time }
        buffer.append(values)
        guard time - published >= 0.06 else { return }
        published = time
        axes = buffer.axes
        rate = Double(count - 1) / max(0.001, time - first)
        reading?.put(.sampleCount, Double(count))
        reading?.put(.samplesPerSecond, rate)
        if count >= 3 {
            reading?.suggestion = .passed
            reading?.note = "Samples received. Verify the values change as expected."
        }
    }
    func unavailable() {
        guard active else { return }
        reading?.unavailable("Sensor unavailable or permission denied.")
        stop()
    }
    func stop() {
        active = false
        manager.stopAccelerometerUpdates()
        manager.stopGyroUpdates()
        manager.stopDeviceMotionUpdates()
        manager.stopMagnetometerUpdates()
        altimeter.stopRelativeAltitudeUpdates()
        compass?.stopUpdatingHeading()
        if let token {
            NotificationCenter.default.removeObserver(token)
            self.token = nil
            UIDevice.current.isProximityMonitoringEnabled = false
        }
    }
}
