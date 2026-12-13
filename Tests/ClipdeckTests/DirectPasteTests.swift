import AppKit
import Carbon.HIToolbox
import XCTest
@testable import Clipdeck

final class DirectPasteTests: XCTestCase {
    @MainActor
    func testPasteSelectedHistoryItemAfterDelayedFocusReturn() async throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        let suite = "app.clipdeck.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            board.releaseGlobally()
            defaults.removePersistentDomain(forName: suite)
        }
        let deck = Deck(history: try History(), clipboard: Clipboard(board), defaults: defaults)
        XCTAssertTrue(deck.pasteOnReturn)
        XCTAssertEqual(deck.actionTitle, "Paste")
        XCTAssertTrue(deck.saveText("selected", clip: nil))
        XCTAssertTrue(deck.saveText("newest", clip: nil))
        deck.move(1, extend: false)

        let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 50))
        editor.string = "before  after"
        editor.setSelectedRange(NSRange(location: 7, length: 0))
        deck.deliver(deck.selected)
        let request = DirectPaste(destination: 123, change: board.changeCount)
        var states: [DirectPaste.Focus] = [.clipdeck, .clipdeck, .returning, .ready, .returning, .ready, .ready]
        var activations = 0
        var pastes = 0
        // Substitute a private AppKit text view for cross-process keyboard delivery.
        let result = await request.send(
            focus: { states.isEmpty ? .changed : states.removeFirst() },
            currentChange: { board.changeCount }, access: { .keyboard },
            restore: { activations += 1 },
            post: { route in
                XCTAssertEqual(route, .keyboard)
                pastes += 1
                return editor.readSelection(from: board)
            }, pause: {}
        )
        XCTAssertTrue(states.isEmpty)
        XCTAssertEqual(result, .sent)
        XCTAssertEqual(activations, 1)
        XCTAssertEqual(pastes, 1)
        XCTAssertEqual(editor.string, "before selected after")
        deck.direct = false
        XCTAssertFalse(deck.pasteOnReturn)
        XCTAssertEqual(deck.actionTitle, "Copy")
    }

    @MainActor
    func testNeverPastesAfterSwitchNewCopyOrLossOfAccess() async {
        let request = DirectPaste(destination: 123, change: 5)
        let cases: [(DirectPaste.Focus, Int, Bool, DirectPaste.Result)] = [
            (.changed, 5, true, .cancelled),
            (.ready, 6, true, .cancelled),
            (.ready, 5, false, .accessRequired),
            (.returning, 5, true, .unavailable)
        ]
        for (focus, change, permitted, expected) in cases {
            let result = await request.send(
                focus: { focus }, currentChange: { change }, access: { permitted ? .keyboard : .unavailable },
                restore: { XCTFail("Must not activate another app") },
                post: { _ in XCTFail("Must not paste"); return true }, pause: {}
            )
            XCTAssertEqual(result, expected)
        }
    }

    @MainActor
    func testAccessibilityWithoutKeyboardPreflightDispatchesPasteMenuOnce() async {
        let request = DirectPaste(destination: 123, change: 5)
        var routes: [PasteAccess] = []
        let result = await request.send(
            focus: { .ready }, currentChange: { 5 },
            access: { PasteAccess.resolve(keyboard: false, accessibility: true) },
            restore: { XCTFail("The destination already has focus") },
            post: { routes.append($0); return true }, pause: {}
        )
        XCTAssertEqual(result, .sent)
        XCTAssertEqual(routes, [.menu])
        XCTAssertEqual(PasteAccess.resolve(keyboard: true, accessibility: true), .keyboard)
        XCTAssertEqual(PasteAccess.resolve(keyboard: true, accessibility: false), .keyboard)
        XCTAssertEqual(PasteAccess.resolve(keyboard: false, accessibility: false), .unavailable)
    }

    func testPasteMenuRequiresEnabledCommandV() {
        XCTAssertTrue(PasteMenu.matches(key: "V", modifiers: 0, enabled: true))
        XCTAssertTrue(PasteMenu.matches(key: "v", modifiers: 0, enabled: true))
        XCTAssertFalse(PasteMenu.matches(key: "C", modifiers: 0, enabled: true))
        XCTAssertFalse(PasteMenu.matches(key: "V", modifiers: 0, enabled: false))
        XCTAssertFalse(PasteMenu.matches(key: "V", modifiers: nil, enabled: true))
        for flags in [1, 2, 4, 8] {
            XCTAssertFalse(PasteMenu.matches(key: "V", modifiers: flags, enabled: true))
        }
    }

    func testShortcutIsCommandVWithoutHotkeyModifiers() throws {
        let (down, up) = try XCTUnwrap(DirectPaste.shortcut())
        XCTAssertEqual(down.type, .keyDown)
        XCTAssertEqual(up.type, .keyUp)
        for event in [down, up] {
            XCTAssertEqual(event.flags, .maskCommand)
            XCTAssertEqual(event.getIntegerValueField(.keyboardEventKeycode), Int64(kVK_ANSI_V))
        }
    }
}
