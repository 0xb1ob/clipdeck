import AppKit
import XCTest
@testable import Clipdeck

final class DeckTests: XCTestCase {
    @MainActor
    private func withDeck(_ test: (Deck, NSPasteboard) throws -> Void) throws {
        let suite = "app.clipdeck.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let board = NSPasteboard.withUniqueName()
        defer {
            defaults.removePersistentDomain(forName: suite)
            board.releaseGlobally()
        }
        let deck = Deck(history: try History(), clipboard: Clipboard(board), defaults: defaults)
        try test(deck, board)
    }

    @MainActor
    func testSearchScopeRangeSelectionAndDelivery() async throws {
        try withDeck { deck, board in
            for string in ["first", "#BBE", "third", "fourth"] {
                XCTAssertTrue(deck.saveText(string, clip: nil))
            }
            XCTAssertEqual(deck.focusedClip?.summary, "fourth")
            deck.move(2, extend: true)
            XCTAssertEqual(deck.selected.map(\.summary), ["fourth", "third", "#BBE"])
            deck.move(-1, extend: true)
            XCTAssertEqual(deck.selected.map(\.summary), ["fourth", "third"])
            deck.deliver(deck.selected)
            XCTAssertEqual(board.string(forType: .string), "fourth\nthird")
            XCTAssertFalse(deck.clipboard.hasChanged)
            deck.query = "third"
            XCTAssertEqual(deck.focusedClip?.summary, "third")
            deck.kind = .color
            XCTAssertTrue(deck.selection.isEmpty)
            deck.query = ""
            XCTAssertEqual(deck.focusedClip?.summary, "#BBE")
            deck.togglePin(deck.selected)
            deck.show(.pinned)
            XCTAssertEqual(deck.clips.count, 1)
            deck.togglePin(deck.selected)
            XCTAssertNil(deck.focusedClip)
            deck.switchBoard(-1)
            XCTAssertEqual(deck.clips.count, 4)
        }
    }

    @MainActor
    func testCaptureEditPinAndClear() async throws {
        try withDeck { deck, board in
            board.clearContents()
            board.setString("hello", forType: .string)
            let clip = try XCTUnwrap(deck.clipboard.poll(from: .unknown))
            let id = try deck.history.save(clip, from: .unknown)
            deck.show()
            XCTAssertTrue(deck.saveBoard("My board", color: 1, board: nil, ids: [id]))
            XCTAssertEqual(deck.focusedClip?.boardID, deck.boards.first?.id)
            XCTAssertTrue(deck.saveText("goodbye", clip: deck.focusedClip))
            deck.show()
            XCTAssertEqual(deck.clips.count, 1)
            XCTAssertEqual(deck.focusedClip?.id, id)
            XCTAssertTrue(deck.saveText("extra", clip: nil))
            deck.clearHistory()
            XCTAssertEqual(deck.clips.map(\.summary), ["goodbye"])
            deck.deliver(deck.selected, plain: true)
            XCTAssertEqual(board.string(forType: .string), "goodbye")
            deck.delete([id])
            XCTAssertNil(deck.focus)
            XCTAssertTrue(deck.selection.isEmpty)
        }
    }

    @MainActor
    func testPreferenceChangesAffectCapture() async throws {
        try withDeck { deck, board in
            deck.paused = true
            board.clearContents()
            board.setString("private", forType: .string)
            deck.paused = false
            XCTAssertFalse(deck.clipboard.hasChanged)
            deck.excluded = ["private.app"]
            board.clearContents()
            board.setString("private", forType: .string)
            XCTAssertNil(try deck.clipboard.poll(from: Origin(name: "private", bundleID: "private.app")))
            XCTAssertEqual(deck.defaults.stringArray(forKey: "excluded"), ["private.app"])
            deck.retention.count = 1
            XCTAssertTrue(deck.saveText("one", clip: nil))
            XCTAssertTrue(deck.saveText("two", clip: nil))
            XCTAssertEqual(deck.clips.map(\.summary), ["two"])
        }
    }
}
