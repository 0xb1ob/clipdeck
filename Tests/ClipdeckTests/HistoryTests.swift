import XCTest
@testable import Clipdeck

final class HistoryTests: XCTestCase {
    func testClassification() {
        XCTAssertEqual(Kind.classify("https://example.org/space?q=42\n"), .link)
        XCTAssertEqual(Kind.classify("look https://example.org/"), .text)
        XCTAssertEqual(Kind.classify("#203aCF"), .color)
        XCTAssertEqual(Kind.classify("#cef"), .color)
        XCTAssertEqual(Kind.classify("#swift"), .text)
        XCTAssertEqual(Kind.classify("func hello() {}"), .code)
        XCTAssertEqual(Kind.classify("Some words"), .text)
        XCTAssertEqual(Payload(files: [URL(fileURLWithPath: "/tmp/foo")]).kind, .files)
        XCTAssertEqual(Payload(formats: ["public.png": Data([1, 2, 3])]).kind, .image)
    }

    func testDuplicateUpdatesSourceAndFormatsAndPreservesPin() throws {
        let db = try History()
        let board = try db.saveBoard("Project", color: 2)
        let first = try db.save(Payload(text: "first"), from: .unknown, pinTo: board)
        try db.save(Payload(text: "second"), from: .unknown)
        let edited = Payload(text: "first", formats: ["public.rtf": Data("content".utf8)])
        XCTAssertEqual(try db.save(edited, from: .local), first)
        XCTAssertEqual(try db.payload(for: first), edited)
        let clips = try db.clips()
        XCTAssertEqual(clips.count, 2)
        XCTAssertEqual(clips.first?.origin, .local)
        XCTAssertEqual(clips.first?.boardID, board)
        try db.removeBoard(board)
        XCTAssertNil(try db.clips().first?.boardID)
        XCTAssertTrue(try XCTUnwrap(db.clips().first).pinned)
        try db.clearUnpinned()
        XCTAssertEqual(try db.clips().map(\.id), [first])
        try db.pin([first], pinned: false)
        try db.clearUnpinned()
        XCTAssertTrue(try db.clips().isEmpty)
    }

    func testFullSearchAndEditTransaction() throws {
        let db = try History()
        let text = String(repeating: "a", count: 3000) + " Résumé '100%'"
        let id = try db.save(Payload(text: text), from: .local)
        try db.save(Payload(text: "Résumé '100%'"), from: .unknown)
        try db.save(Payload(text: "Résumé '100x'"), from: .local)
        try db.save(Payload(text: "Other '100%'"), from: .local)
        XCTAssertEqual(try db.clips(matching: "resume Clipdeck '100%'").map(\.id), [id])
        XCTAssertThrowsError(try db.save(Payload(text: "Other '100%'"), from: .local, replacing: id))
        XCTAssertEqual(try db.payload(for: id).text, text)
        try db.save(Payload(text: "updated"), from: .local, replacing: id)
        XCTAssertEqual(try db.payload(for: id).text, "updated")
        XCTAssertEqual(try db.clips().count, 4)
        try db.delete([id])
        XCTAssertThrowsError(try db.payload(for: id))
    }

    func testCountAgeAndByteBoundsNeverEvictPins() throws {
        let db = try History(retention: Retention(count: 1, days: 1))
        let now = Date()
        let pin = try db.save(Payload(text: "old"), from: .local, at: now.addingTimeInterval(-90000))
        try db.pin([pin])
        try db.save(Payload(text: "other"), from: .local, at: now.addingTimeInterval(-10))
        let newest = try db.save(Payload(text: "latest"), from: .local, at: now)
        XCTAssertEqual(try db.clips().map(\.id), [newest, pin])
        try db.prune(now: now.addingTimeInterval(90000))
        XCTAssertEqual(try db.clips().map(\.id), [pin])
        db.retention.bytes = 2
        try db.save(Payload(text: "too long"), from: .local)
        XCTAssertEqual(try db.clips().map(\.id), [pin])
    }

    func testRestartAndBoardRename() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let files = Payload(files: [URL(fileURLWithPath: "/tmp/name with space.txt"), URL(fileURLWithPath: "/tmp/a")])
        do {
            let db = try History(path: url.path)
            let id = try db.saveBoard("Desktop", color: 0)
            try db.save(files, from: .local, pinTo: id)
            try db.saveBoard("Work", color: 1, id: id)
            XCTAssertThrowsError(try db.saveBoard("work", color: 3))
        }
        let reopened = try History(path: url.path)
        XCTAssertEqual(try reopened.boards().first?.name, "Work")
        let clip = try XCTUnwrap(reopened.clips(matching: "space.txt /tmp/a").first)
        XCTAssertEqual(clip.boardID, try reopened.boards().first?.id)
        XCTAssertEqual(try reopened.payload(for: clip.id), files)
    }
}
