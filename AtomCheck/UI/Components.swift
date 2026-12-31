import SwiftUI

extension Color {
    static let aqua = Color(red: 0.31, green: 0.91, blue: 0.96)
    static let surface = Color(red: 0.075, green: 0.08, blue: 0.095)
}
extension Status {
    var color: Color {
        switch self {
        case .passed: .green
        case .failed: .red
        case .skipped: .orange
        case .untested: .gray
        }
    }
    var icon: String {
        switch self {
        case .passed: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .skipped: "forward.end.fill"
        case .untested: "circle"
        }
    }
}
struct Badge: View {
    let status: Status
    var body: some View {
        Label(status.rawValue, systemImage: status.icon)
            .font(.caption2.bold()).foregroundStyle(status.color)
            .padding(.horizontal, 8).padding(.vertical, 5).background(status.color.opacity(0.12), in: Capsule())
    }
}
extension View {
    func panel() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading).background(
            Color.surface, in: RoundedRectangle(cornerRadius: 20))
    }
    func primaryAction() -> some View {
        buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large).foregroundStyle(.black)
    }
}
struct Stat: View {
    let label: String
    let value: String
    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }
    var body: some View {
        LabeledContent(label) {
            Text(value).monospacedDigit().multilineTextAlignment(.trailing).foregroundStyle(.white)
        }
        .font(.subheadline).foregroundStyle(.secondary)
    }
}
struct Graph: View {
    let series: [[Double]]
    var body: some View {
        Canvas { context, size in
            for i in 0...4 {
                let y = size.height * CGFloat(i) / 4
                var p = Path()
                p.move(to: CGPoint(x: 0, y: y))
                p.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(p, with: .color(.white.opacity(0.12)), lineWidth: 1)
            }
            let values = series.flatMap { $0 }
            let lo = values.min() ?? 0
            let range = max(0.0001, (values.max() ?? 1) - lo)
            for (i, samples) in series.enumerated() where samples.count > 1 {
                var path = Path()
                for (j, v) in samples.enumerated() {
                    let x = CGFloat(j) / CGFloat(samples.count - 1)
                    let y = 0.95 - 0.9 * (v - lo) / range
                    let point = CGPoint(x: size.width * x, y: size.height * y)
                    if j == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                context.stroke(path, with: .color([Color.aqua, .orange, .purple][i % 3]), lineWidth: 1.8)
            }
        }.frame(height: 146).drawingGroup()
    }
}
struct SettingsLink: View {
    var body: some View {
        if let url = URL(string: UIApplication.openSettingsURLString) { Link("Open app settings", destination: url) }
    }
}
func number(_ value: Double, _ digits: Int = 2) -> String {
    value.formatted(.number.precision(.fractionLength(digits)))
}
