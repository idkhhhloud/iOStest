import SwiftUI
import UniformTypeIdentifiers

extension Session {
    var summary: String {
        "AtomCheck  •  \(model)  •  \(system)\n\(started.formatted())\n"
            + Status.allCases.map { "\($0.rawValue) \(count($0))" }.joined(separator: "   ")
    }
    @MainActor func pdf() -> Data {
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            var y: CGFloat = 0
            func line(_ text: String, _ size: CGFloat, bold: Bool = false) {
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size),
                    .foregroundColor: UIColor.black,
                ]
                let rect = CGRect(x: 36, y: y, width: 540, height: 700)
                let bounds = (text as NSString).boundingRect(
                    with: rect.size, options: .usesLineFragmentOrigin, attributes: attributes, context: nil)
                (text as NSString).draw(in: rect, withAttributes: attributes)
                y += ceil(bounds.height) + 5
            }
            func begin() {
                context.beginPage()
                y = 32
                line(summary, 14, bold: true)
                y += 8
            }
            begin()
            for check in Check.all {
                if y > 648 { begin() }
                line(check.category.title + " / " + check.title + "  ·  " + status(check).rawValue, 11, bold: true)
                guard let item = results[check.id] else { continue }
                let numbers = item.measurements.sorted { $0.key < $1.key }.map { $0.key + " " + number($0.value) }
                line(([item.verification] + numbers + [item.reason].compactMap { $0 }).joined(separator: "   "), 10)
            }
        }
    }
}

struct ReportsView: View {
    @Environment(SessionStore.self) private var store
    @State private var deleting: UUID?
    @State private var confirm = false
    var body: some View {
        List {
            Section {
                Button("Start new session", systemImage: "plus.circle") { store.newSession() }.disabled(
                    store.current.results.isEmpty)
            } footer: {
                Text("History stays on this iPhone. Starting a new session keeps your past results.")
            }
            ForEach(store.sessions) { session in
                NavigationLink {
                    ReportDetail(session: session)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(session.id == store.current.id ? "Current session" : session.started.formatted()).bold()
                        Text("\(session.completed) of \(Check.all.count) checked • \(session.count(.failed)) failed")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.swipeActions {
                    Button("Delete", role: .destructive) {
                        deleting = session.id
                        confirm = true
                    }
                }
            }
            Button("Clear all results", role: .destructive) {
                deleting = nil
                confirm = true
            }
        }.navigationTitle("Reports")
            .confirmationDialog(
                deleting == nil ? "Delete all history?" : "Delete this session?", isPresented: $confirm,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) { store.delete(deleting) }
            }
    }
}

struct ExportFile: Identifiable {
    let url: URL
    var id: URL { url }
}
struct ReportDetail: View {
    let session: Session
    @State private var file: ExportFile?
    @State private var problem: String?
    var body: some View {
        List {
            Section {
                Text(session.summary).font(.footnote)
                HStack {
                    Button("JSON") { export("json") }
                    Button("PDF") { export("pdf") }
                    ShareLink("Summary", item: session.summary)
                }.buttonStyle(.bordered)
                if let problem { Text(problem).foregroundStyle(.orange) }
            } footer: {
                Text("Exports omit locations, radio identifiers, photos, recordings and storage capacity.")
            }
            ForEach(Check.all) { check in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(check.title)
                        Spacer()
                        Badge(status: session.status(check))
                    }
                    if let result = session.results[check.id] {
                        Text(result.date.formatted() + " • " + result.verification).font(.caption).foregroundStyle(
                            .secondary)
                        if let reason = result.reason { Text(reason).font(.caption) }
                        ForEach(result.measurements.keys.sorted(), id: \.self) { key in
                            Stat(key, number(result.measurements[key] ?? 0))
                        }
                    }
                }
            }
        }.navigationTitle("Report")
            .sheet(item: $file) { ShareSheet(url: $0.url) }
    }
    func export(_ ext: String) {
        do {
            let url = URL.temporaryDirectory.appending(path: "AtomCheck-\(session.id).\(ext)")
            let data = try ext == "json" ? session.json() : session.pdf()
            try data.write(to: url, options: .atomic)
            file = ExportFile(url: url)
        } catch { problem = error.localizedDescription }
    }
}
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: url) }
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
