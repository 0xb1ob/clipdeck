import SwiftUI
import XCTest
@testable import Clipdeck

final class PreviewTests: XCTestCase {
    /// Render the actual shelf with isolated data. Set CLIPDECK_PREVIEW to export the README image.
    @MainActor
    func testExampleShelf() async throws {
        let fixture = try DeckFixture(demo: true)
        defer { fixture.close() }
        let deck = fixture.deck
        XCTAssertEqual(Set(deck.clips.map(\.kind)), Set(Kind.allCases))
        let image = try XCTUnwrap(deck.clips.first { $0.kind == .image })
        XCTAssertNotNil(deck.thumbnail(for: image))
        let environment = ProcessInfo.processInfo.environment
        if let output = environment["CLIPDECK_PREVIEW"] {
            try await render(Shelf(deck: deck), width: 1550, height: 350, to: output)
        }
        if let output = environment["CLIPDECK_PALETTE_PREVIEW"] {
            let palette = CommandPalette(deck: deck, clips: deck.selected)
            let page = DetailView(deck: deck, page: .palette(palette))
            try await render(page, width: 604, height: 494, to: output)
        }
    }

    @MainActor
    private func render(_ content: some View, width: CGFloat, height: CGFloat, to output: String) async throws {
        _ = NSApplication.shared
        let view = NSHostingView(rootView: content.frame(width: width, height: height))
        view.sizingOptions = []
        let rect = NSRect(x: 0, y: 0, width: width, height: height)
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
