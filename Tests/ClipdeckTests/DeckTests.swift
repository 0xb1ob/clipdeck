import AppKit
import Combine
import XCTest
@testable import Clipdeck

final class DeckTests: XCTestCase {
    @MainActor
    private func withDeck(_ test: (Deck, NSPasteboard) throws -> Void) throws {
        let fixture = try DeckFixture()
        defer { fixture.close() }
        try test(fixture.deck, fixture.board)
    }

    @MainActor
    func testSoundFollowsEachSuccessfulCopy() async throws {
        try withDeck { deck, board in
            let source = Clipboard(board)
            let history = deck.history
            var sounds = 0
            func play(_ sound: CopySound) {
                XCTAssertEqual(try? history.clips().first?.summary, "hello")
                XCTAssertEqual(sound, .frog)
                sounds += 1
            }
            XCTAssertTrue(deck.soundOnCopy)
            for count in 1...2 {
                try source.write([Payload(text: "hello")], plain: false)
                XCTAssertNotNil(try deck.capture(from: .unknown, playSound: play))
                XCTAssertNil(try deck.capture(from: .unknown, playSound: play))
                XCTAssertEqual(sounds, count)
            }
            deck.show()
            XCTAssertEqual(deck.clips.count, 1)
            deck.deliver(deck.selected)
            XCTAssertNil(try deck.capture(from: .unknown, playSound: play))
            deck.paused = true
            try source.write([Payload(text: "paused")], plain: false)
            XCTAssertNil(try deck.capture(from: .unknown, playSound: play))
            deck.paused = false
            deck.excluded = ["private.app"]
            try source.write([Payload(text: "excluded")], plain: false)
            let excluded = Origin(name: "Private", bundleID: "private.app")
            XCTAssertNil(try deck.capture(from: excluded, playSound: play))
            XCTAssertEqual(sounds, 2)
        }
    }

    @MainActor
    func testMutingCopiesPersistsWithoutDisablingCapture() async throws {
        try withDeck { deck, board in
            deck.copySound = .pop
            deck.soundOnCopy = false
            let reopened = Deck(history: deck.history, clipboard: Clipboard(board), defaults: deck.defaults)
            XCTAssertFalse(reopened.soundOnCopy)
            XCTAssertEqual(reopened.copySound, .pop)
            try Clipboard(board).write([Payload(text: "quiet")], plain: false)
            let id = try reopened.capture(from: .unknown) { _ in XCTFail("Muted copy played a sound") }
            XCTAssertEqual(try reopened.history.payload(for: XCTUnwrap(id)).text, "quiet")
            reopened.soundOnCopy = true
            var played: [CopySound] = []
            try Clipboard(board).write([Payload(text: "first")], plain: false)
            _ = try reopened.capture(from: .unknown) { played.append($0) }
            reopened.copySound = .glass
            try Clipboard(board).write([Payload(text: "second")], plain: false)
            _ = try reopened.capture(from: .unknown) { played.append($0) }
            XCTAssertEqual(played, [.pop, .glass])
        }
    }

    @MainActor
    func testCopySoundOptionsAndInvalidPreferenceFallback() async throws {
        for choice in CopySound.allCases {
            let sound = try XCTUnwrap(NSSound(named: choice.rawValue), choice.rawValue)
            XCTAssertGreaterThan(sound.duration, 0)
        }
        try withDeck { deck, board in
            deck.defaults.set("Unknown sound", forKey: "copySound")
            let reopened = Deck(history: deck.history, clipboard: Clipboard(board), defaults: deck.defaults)
            XCTAssertEqual(reopened.copySound, .frog)
        }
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
    func testSwitchAndSavePublishOnlyTheFinalListWhenClearingBothFilters() async throws {
        try withDeck { deck, _ in
            // Keep an existing pin ahead of the saved clip so selecting the first row would be wrong.
            let pin = try deck.history.save(Payload(text: "later"), from: .local, at: Date().addingTimeInterval(3600))
            try deck.history.pin([pin])
            try deck.history.save(Payload(text: "#BBE"), from: .local)
            deck.query = "BBE"
            deck.kind = .color
            XCTAssertEqual(deck.focusedClip?.summary, "#BBE")

            var updates: [[String]] = []
            let observer = deck.$clips.dropFirst().sink { updates.append($0.map(\.summary)) }
            defer { observer.cancel() }
            deck.show(.pinned)
            XCTAssertEqual(updates, [["later"]])
            XCTAssertEqual(deck.focus, pin)
            XCTAssertEqual(deck.query, "")
            XCTAssertNil(deck.kind)

            deck.query = "later"
            deck.kind = .text
            updates.removeAll()
            XCTAssertTrue(deck.saveText("new entry", clip: nil))
            XCTAssertEqual(updates, [["later", "new entry"]])
            XCTAssertEqual(deck.focusedClip?.summary, "new entry")
            XCTAssertEqual(deck.query, "")
            XCTAssertNil(deck.kind)
        }
    }

    @MainActor
    func testOpenBoardByNameUsesFreshBoardsAndClearsFiltersOnce() async throws {
        try withDeck { deck, _ in
            deck.query = "no matches"
            deck.kind = .image
            try deck.history.save(Payload(text: "unrelated"), from: .local)
            let board = try deck.history.saveBoard("microphone", color: 1)
            let id = try deck.history.save(Payload(text: "dictated"), from: .local, pinTo: board)
            XCTAssertTrue(deck.boards.isEmpty)
            var changes = 0
            let observation = deck.$clips.dropFirst().sink { _ in changes += 1 }
            defer { observation.cancel() }
            XCTAssertTrue(deck.show(boardNamed: "Microphone"))
            XCTAssertEqual(changes, 1)
            XCTAssertEqual(deck.collection, .board(board))
            XCTAssertEqual(deck.clips.map(\.id), [id])
            try deck.history.removeBoard(board)
            XCTAssertTrue(deck.show(boardNamed: "Microphone"))
            XCTAssertEqual(deck.collection, .history)
            XCTAssertEqual(deck.clips.count, 2)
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
            let created = try XCTUnwrap(deck.boards.first { $0.name == "My board" })
            XCTAssertEqual(deck.collection, .board(created.id))
            XCTAssertEqual(deck.focusedClip?.id, id)
            XCTAssertEqual(deck.focusedClip?.boardID, created.id)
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
