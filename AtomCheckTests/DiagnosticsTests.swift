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
            session.results[first.id] = ResultEntry(status: status, verification: "manual", date: Date(), measurements: [:])
            XCTAssertEqual(session.completed, 1)
            XCTAssertEqual(session.next, Check.all[1])
            XCTAssertEqual(session.count(status), 1)
        }
    }

    func testPersistence() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        var session = Session(model: "iPhone14,7", system: "17")
        session.results["display.frames"] = ResultEntry(status: .passed, verification: "manual", date: Date(), measurements: ["fps": 60])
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
        XCTAssertEqual(b.axes, [[2,3,4],[2,2,2]])
        XCTAssertEqual(SampleBuffer.variance(b.axes[0]), 2.0/3.0, accuracy: 0.001)
        XCTAssertEqual(SampleBuffer.variance(b.axes[1]), 0)
    }
}

extension DiagnosticsTests {
    func testReportContainsEveryCheckAndNoUnknownEntries() throws {
        var s = Session(model: "iPhone14,7", system: "17")
        s.results["unknown"] = ResultEntry(status: .passed, verification: "secret", date: Date(), measurements: [:])
        s.results["display.frames"] = ResultEntry(status: .skipped, verification: "manual", date: Date(), measurements: [:], reason: "Interrupted")
        let data = try s.json()
        let report = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String:Any])
        let rows = try XCTUnwrap(report["tests"] as? [[String:Any]])
        XCTAssertEqual(rows.count,Check.all.count)
        let counts = report["summary"] as? [String:Int]
        XCTAssertEqual(counts?["Skipped"],1)
        XCTAssertEqual(counts?["Untested"], Check.all.count-1)
        XCTAssertFalse(String(decoding: data,as: UTF8.self).contains("secret"))
    }
}
