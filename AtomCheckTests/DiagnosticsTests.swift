import XCTest

@testable import AtomCheck

final class DiagnosticsTests: XCTestCase {
    func testChecklist() {
        XCTAssertEqual(Category.allCases.count, 10)
        XCTAssertEqual(Set(Check.all.map(\.id)).count, Check.all.count)
        var session = Session(model: "iPhone14,7", system: "17")
        let first = Check.all[0]
        XCTAssertEqual(session.completed, 0)
        XCTAssertEqual(session.next, first)
        for status in [Status.skipped, .failed, .passed] {
            session.results[first.id] = ResultEntry(
                status: status, verification: "manual", date: Date(), measurements: [:])
            XCTAssertEqual(session.completed, 1)
            XCTAssertEqual(session.next, Check.all[1])
            XCTAssertEqual(session.count(status), 1)
        }
    }

    func testPersistence() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        var session = Session(model: "iPhone14,7", system: "17")
        session.results["display.frames"] = ResultEntry(
            status: .passed, verification: "manual", date: Date(), measurements: ["fps": 60])
        try Archive(session).save(to: url)
        let restored = try Archive.load(from: url).sessions[0]
        XCTAssertEqual(restored.id, session.id)
        XCTAssertEqual(restored.results["display.frames"]?.measurements["fps"], 60)
        try Data("{}".utf8).write(to: url)
        XCTAssertThrowsError(try Archive.load(from: url))
    }
}

extension DiagnosticsTests {
    func testRollingSignal() {
        var b = SampleBuffer(capacity: 3)
        for i in 0...4 { b.append([Double(i), 2]) }
        b.append([.nan, 1])
        b.append([1])
        XCTAssertEqual(b.axes, [[2, 3, 4], [2, 2, 2]])
        XCTAssertEqual(SampleBuffer.variance(b.axes[0]), 2.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(SampleBuffer.variance(b.axes[1]), 0)
    }
}

extension DiagnosticsTests {
    func testReportContainsEveryCheckAndNoUnknownEntries() throws {
        var s = Session(model: "iPhone14,7", system: "17")
        s.results["unknown"] = ResultEntry(status: .passed, verification: "secret", date: Date(), measurements: [:])
        s.results["display.frames"] = ResultEntry(
            status: .skipped, verification: "manual", date: Date(), measurements: [:], reason: "Interrupted")
        let data = try s.json()
        let report = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let rows = try XCTUnwrap(report["tests"] as? [[String: Any]])
        XCTAssertEqual(rows.count, Check.all.count)
        let counts = report["summary"] as? [String: Int]
        XCTAssertEqual(counts?["Skipped"], 1)
        XCTAssertEqual(counts?["Untested"], Check.all.count - 1)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("secret"))
    }
}

#if canImport(UIKit)
    import UIKit
    import SwiftUI

    extension DiagnosticsTests {
        @MainActor
        func testSessionLifecycleAndRendering() throws {
            let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: folder) }
            let file = folder.appending(path: "test.json")
            let store = SessionStore(file: file)
            let first = store.current.id
            let reading = Reading()
            reading.put(.fps, 59.9)
            reading.put(.jitterMs, .nan)
            XCTAssertEqual(reading.metrics.count, 1)
            let check = try XCTUnwrap(Check.all.first { $0.id == "display.frames" })
            store.record(check, reading.entry(.passed))
            let restored = SessionStore(file: file)
            XCTAssertEqual(restored.current.status(check), .passed)
            let pdf = restored.current.pdf()
            let provider = try XCTUnwrap(CGDataProvider(data: pdf as CFData))
            let report = try XCTUnwrap(CGPDFDocument(provider))
            XCTAssertGreaterThan(report.numberOfPages, 1)
            restored.newSession()
            XCTAssertEqual(restored.sessions.count, 2)
            XCTAssertNotEqual(restored.current.id, first)
            restored.delete(first)
            XCTAssertEqual(restored.sessions.count, 1)
            restored.delete(nil)
            XCTAssertEqual(SessionStore(file: file).current.completed, 0)

            let host = UIHostingController(rootView: Dashboard().environment(restored))
            host.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            host.view.layoutIfNeeded()
            XCTAssertEqual(host.view.bounds.size.width, 390)
        }
    }
#endif
