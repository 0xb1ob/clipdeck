import XCTest
@testable import Clipdeck

final class DictationImportTests: XCTestCase {
    func testCreatesBoardOnceAndKeepsRepeatedDictationsSeparateFromCopies() throws {
        let history = try History()
        let stamp = Date()
        let item = DictationImport(id: UUID(), date: stamp, text: "Résumé 🌏\n第二行")
        let other = try history.saveBoard("Other", color: 0)
        let existing = try history.save(Payload(text: item.text), from: .local, pinTo: other)
        let first = try history.saveDictation(item)
        XCTAssertEqual(try history.saveDictation(item), first)
        let second = try history.saveDictation(.init(id: UUID(), date: stamp.addingTimeInterval(1), text: item.text))
        XCTAssertNotEqual(first, second)
        let boards = try history.boards()
        XCTAssertEqual(boards.map(\.name), ["Other", "Microphone"])
        let matches = try history.clips(matching: "Mikrofon resume")
        XCTAssertEqual(matches.map(\.id), [second, first])
        XCTAssertTrue(matches.allSatisfy { $0.pinned && $0.boardID == boards.last?.id && $0.origin == DictationImport.origin })
        XCTAssertEqual(try history.payload(for: first), Payload(text: item.text))
        XCTAssertEqual(try history.clips().first { $0.id == existing }?.boardID, other)
        try history.clearUnpinned()
        XCTAssertEqual(try history.clips().count, 3)
    }

    func testReusesAPreexistingBoardAndDoesNotPruneUnrelatedHistory() throws {
        let history = try History()
        let board = try history.saveBoard("microphone", color: 4)
        try history.save(Payload(text: "stay"), from: .unknown)
        history.retention = Retention(count: 0, days: 1, bytes: 0)
        try history.saveDictation(.init(id: UUID(), date: Date(), text: "First"))
        XCTAssertEqual(try history.clips().count, 2)
        XCTAssertEqual(try history.clips(matching: "First").first?.boardID, board)
        XCTAssertEqual(try history.boards(), [Board(id: board, name: "microphone", color: 4)])
        try history.removeBoard(board)
        try history.saveDictation(.init(id: UUID(), date: Date(), text: "Second"))
        XCTAssertEqual(try history.boards().map(\.name), ["Microphone"])
        XCTAssertTrue(try history.clips(matching: "First").first?.pinned == true)
    }

    func testAcceptsOnlyBoundedNonemptyBinaryInput() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        func read(_ data: Data) throws -> DictationImport {
            try data.write(to: url)
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            return try DictationImport.read(from: file)
        }
        let item = DictationImport(id: UUID(), date: Date(), text: String(repeating: "Hello🌏", count: 12000))
        let encoder = PropertyListEncoder()
        XCTAssertEqual(try read(encoder.encode(item)), item)
        XCTAssertThrowsError(try read(Data("example".utf8)))
        let limit = 1_048_576
        func record(_ characters: Int) -> DictationImport {
            DictationImport(id: item.id, date: item.date, text: String(repeating: "x", count: characters))
        }
        // Measure binary plist overhead with the same string length encoding as the boundary cases.
        let overhead = try encoder.encode(record(limit)).count - limit
        let largest = record(limit - overhead)
        let accepted = try encoder.encode(largest)
        XCTAssertEqual(accepted.count, limit)
        XCTAssertEqual(try read(accepted), largest)
        let oversized = try encoder.encode(record(limit - overhead + 1))
        XCTAssertEqual(oversized.count, limit + 1)
        XCTAssertThrowsError(try read(oversized)) { error in
            guard case HistoryError.tooLarge = error else { return XCTFail("Unexpected error \(error)") }
        }
        XCTAssertThrowsError(try read(encoder.encode(DictationImport(id: UUID(), date: Date(), text: " \n"))))
        encoder.outputFormat = .xml
        XCTAssertThrowsError(try read(encoder.encode(item)))
    }

    func testRespectsSetupPauseAndExclusion() throws {
        let name = "app.clipdeck.test.\(UUID())"
        let settings = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { settings.removePersistentDomain(forName: name) }
        XCTAssertFalse(DictationImport.allowed(settings))
        settings.set(true, forKey: "started")
        XCTAssertTrue(DictationImport.allowed(settings))
        settings.set(true, forKey: "paused")
        XCTAssertFalse(DictationImport.allowed(settings))
        settings.set(false, forKey: "paused")
        settings.set([DictationImport.origin.bundleID], forKey: "excluded")
        XCTAssertFalse(DictationImport.allowed(settings))
    }
}
