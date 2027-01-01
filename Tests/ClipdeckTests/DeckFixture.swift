import AppKit
import XCTest
@testable import Clipdeck

@MainActor
final class DeckFixture {
    let deck: Deck
    let board: NSPasteboard
    private let suite: String

    init(demo: Bool = false) throws {
        let history = try History()
        if demo { try Examples.populate(history) }
        let suite = "app.clipdeck.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        self.suite = suite
        board = .withUniqueName()
        deck = Deck(history: history, clipboard: Clipboard(board), defaults: defaults, demo: demo)
    }

    func close() {
        deck.defaults.removePersistentDomain(forName: suite)
        board.releaseGlobally()
    }
}
