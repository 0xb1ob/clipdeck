import AppKit
import XCTest
@testable import Clipdeck

final class ClipboardTests: XCTestCase {
    func testExcludedAppSwitchAndReportedOrigin() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let clipboard = Clipboard(board)
        clipboard.policy.excluded = ["secret.app"]
        board.setString("hidden on switch", forType: .string)
        clipboard.switchedApp(from: "secret.app", to: "editor.app")
        XCTAssertNil(try clipboard.poll(from: .unknown))
        board.clearContents()
        board.setString("hidden by source", forType: .string)
        board.setString("secret.app", forType: .init("org.nspasteboard.source"))
        XCTAssertNil(try clipboard.poll(from: .unknown))
        board.clearContents()
        board.setString("save this", forType: .string)
        clipboard.switchedApp(from: "editor.app", to: "test.app")
        XCTAssertEqual(try clipboard.poll(from: .unknown)?.text, "save this")
    }

    func testSkipSensitivePausedStartupAndSelfWrites() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("already present", forType: .string)
        let clipboard = Clipboard(board)
        XCTAssertNil(try clipboard.poll(from: .unknown))
        for marker in CapturePolicy.skippedTypes {
            board.clearContents()
            board.setString("secret", forType: .string)
            board.setData(Data(), forType: .init(marker))
            XCTAssertNil(try clipboard.poll(from: .unknown))
        }
        clipboard.policy.excluded = ["example.private"]
        for app in ["com.1password.1password", "example.private", Origin.local.bundleID] {
            board.clearContents()
            board.setString("excluded", forType: .string)
            XCTAssertNil(try clipboard.poll(from: Origin(name: "Test", bundleID: app)))
            XCTAssertNil(try clipboard.poll(from: .unknown))
        }
        clipboard.paused = true
        board.clearContents()
        board.setString("paused", forType: .string)
        clipboard.paused = false
        XCTAssertNil(try clipboard.poll(from: .unknown))
        try clipboard.write([Payload(text: "self")], plain: false)
        XCTAssertNil(try clipboard.poll(from: .unknown))
    }

    func testPasteboardRoundTrip() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let reader = Clipboard(board)
        let writer = Clipboard(board)
        let rich = Payload(text: "styled", formats: ["public.html": Data("<b>styled</b>".utf8)])
        let files = Payload(files: [URL(fileURLWithPath: "/tmp/a b"), URL(fileURLWithPath: "/tmp/c")])
        let image = Payload(formats: ["public.png": Data([0, 3, 1, 2])])
        for sample in [rich, files, image] {
            try writer.write([sample], plain: false)
            XCTAssertEqual(try reader.poll(from: .unknown), sample)
        }
        try writer.write([rich], plain: true)
        XCTAssertEqual(try reader.poll(from: .unknown), Payload(text: "styled"))
        try writer.write([rich, Payload(text: "two")], plain: false)
        XCTAssertEqual(board.string(forType: .string), "styled\ntwo")
        XCTAssertThrowsError(try writer.write([rich, image], plain: false))
        XCTAssertEqual(board.string(forType: .string), "styled\ntwo")
    }
}
