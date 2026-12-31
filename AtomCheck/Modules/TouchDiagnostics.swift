import SwiftUI

struct TouchDiagnostics: View {
    let key: String
    @Environment(Reading.self) var reading
    @State private var open = false
    @State private var summary = TouchStats()
    var body: some View {
        Text(
            key == "multi"
                ? "Place five or more fingers on the screen, then pinch or swipe. Pressure is shown only on force-capable displays."
                : "Swipe across every cell. The dashed line marks safe areas. Edge gestures may be intercepted by iOS. Unreachable cells never automatically fail the test."
        )
        Button("Start touch surface") { open = true }.primaryAction()
            .fullScreenCover(isPresented: $open) {
                ZStack {
                    TouchPad(stats: $summary).ignoresSafeArea()
                    VStack {
                        Spacer()
                        Text(summary.description).font(.caption.monospacedDigit()).multilineTextAlignment(.center)
                            .padding(10).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                            .allowsHitTesting(false)
                        Spacer()
                        HStack {
                            Spacer()
                            Button("Done") { open = false }.primaryAction()
                        }.padding()
                    }
                }.statusBarHidden().persistentSystemOverlays(.hidden)
            }
            .onChange(of: open) { _, shown in
                if !shown {
                    reading.put(.maxTouches, Double(summary.maxCount))
                    reading.put(.coveragePercent, summary.coverage)
                }
            }
        Text(summary.description).panel()
        Text(
            "The Done button covers part of the grid. Swipe through it from a neighboring cell, or rotate to repeat. Rotation resets the grid."
        ).font(.caption)
    }
}
private struct TouchStats {
    var coverage = 0.0
    var count = 0
    var maxCount = 0
    var velocity = 0.0
    var radius = 0.0
    var pressure = "Unsupported"
    var gesture = "Ready"
    var description: String {
        "\(number(coverage, 1))% covered  •  \(count) touches  •  peak \(maxCount)\n\(gesture)  ·  \(Int(velocity)) pt/s  ·  radius \(Int(radius)) pt\nPressure: \(pressure)"
    }
}
private struct TouchPad: UIViewRepresentable {
    @Binding var stats: TouchStats
    func makeUIView(context: Context) -> Pad {
        let pad = Pad()
        pad.backgroundColor = .black
        pad.isMultipleTouchEnabled = true
        pad.output = { stats = $0 }
        return pad
    }
    func updateUIView(_ uiView: Pad, context: Context) {}
}
private final class Pad: UIView {
    var output: ((TouchStats) -> Void)?
    var stats = TouchStats()
    private var cells = Set<Int>()
    private var traces: [ObjectIdentifier: [CGPoint]] = [:]
    private var stamps: [ObjectIdentifier: Double] = [:]
    private var previousSize = CGSize.zero
    private var columns = 1, rows = 1
    private var w: CGFloat { bounds.width / CGFloat(columns) }
    private var h: CGFloat { bounds.height / CGFloat(rows) }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != previousSize else { return }
        previousSize = bounds.size
        columns = max(1, Int(bounds.width / 32))
        rows = max(1, Int(bounds.height / 32))
        cells.removeAll()
        traces.removeAll()
        stamps.removeAll()
        stats = TouchStats()
        setNeedsDisplay()
        DispatchQueue.main.async { [weak self] in if let self { self.output?(self.stats) } }
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { change(touches) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { change(touches) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { change(touches, end: true) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { change(touches, end: true) }
    private func change(_ touches: Set<UITouch>, end: Bool = false) {
        guard w > 0, h > 0 else { return }
        for t in touches {
            let id = ObjectIdentifier(t)
            let p = t.location(in: self)
            var points = traces[id] ?? []
            let old = points.last ?? p
            let distance = hypot(p.x - old.x, p.y - old.y)
            let steps = max(1, Int(ceil(distance / 4)))
            for j in 0...steps {
                let fraction = CGFloat(j) / CGFloat(steps)
                let x = old.x + (p.x - old.x) * fraction
                let y = old.y + (p.y - old.y) * fraction
                if bounds.contains(CGPoint(x: x, y: y)) { cells.insert(Int(y / h) * columns + Int(x / w)) }
            }
            if let last = stamps[id], t.timestamp > last && !end { stats.velocity = distance / (t.timestamp - last) }
            stats.radius = t.majorRadius
            if traitCollection.forceTouchCapability == .available && t.maximumPossibleForce > 0 {
                stats.pressure = number(t.force / t.maximumPossibleForce)
            }
            stamps[id] = t.timestamp
            points.append(p)
            traces[id] = Array(points.suffix(40))
            if end {
                traces[id] = nil
                stamps[id] = nil
            }
        }
        stats.count = traces.count
        stats.gesture =
            traces.count > 1
            ? "Multi-touch" : (traces.isEmpty ? "Released" : (stats.velocity > 100 ? "Swipe" : "Contact"))
        stats.maxCount = max(stats.maxCount, stats.count)
        stats.coverage = 100 * Double(cells.count) / Double(columns * rows)
        setNeedsDisplay()
        output?(stats)
    }
    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        for i in 0..<(columns * rows) {
            ctx.setFillColor(
                (cells.contains(i) ? UIColor.systemTeal.withAlphaComponent(0.52) : UIColor.secondarySystemBackground)
                    .cgColor)
            ctx.fill(
                CGRect(x: CGFloat(i % columns) * w, y: CGFloat(i / columns) * h, width: w, height: h).insetBy(
                    dx: 1, dy: 1))
        }
        ctx.setStrokeColor(UIColor.orange.cgColor)
        ctx.setLineDash(phase: 0, lengths: [6, 4])
        ctx.stroke(safeAreaLayoutGuide.layoutFrame.insetBy(dx: 2, dy: 2), width: 2)
        ctx.setLineDash(phase: 0, lengths: [])
        for (id, path) in traces {
            let color = [UIColor.systemMint, .systemPink, .systemIndigo, .systemYellow, .white][
                Int(id.hashValue.magnitude % 5)]
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(4)
            ctx.addLines(between: path)
            ctx.strokePath()
            if let p = path.last { ctx.strokeEllipse(in: CGRect(x: p.x - 24, y: p.y - 24, width: 48, height: 48)) }
        }
    }
}
