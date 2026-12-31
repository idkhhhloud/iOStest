import LocalAuthentication
import SwiftUI

struct BiometricsDiagnostics: View {
    let key: String
    @Environment(Reading.self) private var reading
    @State private var context: LAContext?
    @State private var biometric = "Checking"
    @State private var owner = "Checking"
    @State private var message = ""
    @State private var duration: Double?
    var body: some View {
        Text(
            "Only the system prompt sees authentication data. Time includes user interaction. Device authentication may use Face ID or a passcode."
        )
        Stat("Biometrics", biometric)
        Stat("Device owner", owner)
        if let duration { Stat("Elapsed", number(duration, 0) + " ms") }
        Button(context == nil ? "Authenticate" : "Cancel") {
            if let context {
                context.invalidate()
                return
            }
            let request = LAContext()
            let policy: LAPolicy = key == "face" ? .deviceOwnerAuthenticationWithBiometrics : .deviceOwnerAuthentication
            var error: NSError?
            guard request.canEvaluatePolicy(policy, error: &error) else {
                reading.unavailable(error?.localizedDescription ?? "Authentication unavailable.")
                return
            }
            context = request
            reading.blocked = nil
            reading.suggestion = nil
            let start = CACurrentMediaTime()
            request.evaluatePolicy(policy, localizedReason: "Verify authentication for this diagnostic check.") {
                ok, error in
                DispatchQueue.main.async {
                    let ms = (CACurrentMediaTime() - start) * 1000
                    duration = ms
                    reading.put(.durationMs, ms)
                    context = nil
                    message = ok ? "Authenticated" : error?.localizedDescription ?? "Authentication interrupted."
                    if ok {
                        reading.suggestion = .passed
                    } else if let error = error as? LAError {
                        switch error.code {
                        case .biometryLockout, .biometryNotAvailable, .biometryNotEnrolled, .passcodeNotSet:
                            reading.unavailable(message)
                        case .userCancel, .appCancel, .systemCancel: message = "Cancelled. Retry or skip."
                        default: break
                        }
                    }
                }
            }
        }.primaryAction().disabled(reading.blocked != nil && context == nil)
        Text(message)
            .onAppear {
                let la = LAContext()
                var err: NSError?
                let available = la.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
                biometric =
                    available
                    ? (la.biometryType == .faceID ? "Face ID enrolled" : "Other biometric")
                    : err?.localizedDescription ?? "Unavailable"
                if key == "face" && (!available || la.biometryType != .faceID) {
                    reading.unavailable("Face ID unavailable or not enrolled.")
                }
                err = nil
                let supported = la.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err)
                owner = supported ? "Passcode configured" : err?.localizedDescription ?? "Unavailable"
                if key == "owner" && !supported { reading.unavailable(owner) }
            }.onDisappear { context?.invalidate() }
    }
}
