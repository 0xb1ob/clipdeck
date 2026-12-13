import SwiftUI
import XCTest
@testable import Clipdeck

final class PreviewTests: XCTestCase {
    /// Render the actual shelf with isolated data. Set CLIPDECK_PREVIEW to export the README image.
    @MainActor
    func testExampleShelf() async throws {
        let history = try History()
        try Examples.populate(history)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let suite = "app.clipdeck.preview.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let deck = Deck(history: history, clipboard: Clipboard(board), defaults: defaults, demo: true)
        XCTAssertEqual(Set(deck.clips.map(\.kind)), Set(Kind.allCases))
        let image = try XCTUnwrap(deck.clips.first { $0.kind == .image })
        XCTAssertNotNil(deck.thumbnail(for: image))
        guard let output = ProcessInfo.processInfo.environment["CLIPDECK_PREVIEW"] else { return }
        _ = NSApplication.shared
        let view = NSHostingView(rootView: Shelf(deck: deck))
        let rect = NSRect(x: 0, y: 0, width: 1550, height: 350)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.contentView = view
        view.frame = rect
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        view.displayIfNeeded()
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: output))
    }
}
