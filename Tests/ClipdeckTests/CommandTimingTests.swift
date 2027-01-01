import AppKit
import XCTest
@testable import Clipdeck

// Simulate a synchronous provider that cannot stop as soon as its caller cancels.
private func waitForRelease(_ signal: XCTestExpectation) async {
    let gate = Task { await XCTWaiter.fulfillment(of: [signal], timeout: 10) }
    let result = await gate.value
    XCTAssertEqual(result, .completed)
}

final class CommandTimingTests: XCTestCase {
    func testCommandDeadlineCancelsAnUnresponsiveWorker() async throws {
        let started = expectation(description: "Worker started")
        let expired = expectation(description: "Timeout returned to caller")
        let cancelled = expectation(description: "Worker received cancellation")
        let release = XCTestExpectation(description: "Allow worker to finish")
        let finished = expectation(description: "Worker finished")
        let request = Task {
            do {
                _ = try await withCommandTimeout(.milliseconds(100)) {
                    await withTaskCancellationHandler {
                        started.fulfill()
                        await waitForRelease(release)
                        finished.fulfill()
                        return "Late response"
                    } onCancel: {
                        cancelled.fulfill()
                    }
                }
                XCTFail("An expired command must not return a result")
            } catch is CommandTimeout {
                expired.fulfill()
            }
        }
        await fulfillment(of: [started, expired, cancelled], timeout: 3)
        release.fulfill()
        try await request.value
        await fulfillment(of: [finished], timeout: 3)
    }

    @MainActor
    func testCancelDiscardsLateResponse() async throws {
        let fixture = try DeckFixture(demo: true)
        defer { fixture.close() }
        let initial = fixture.board.changeCount
        let started = expectation(description: "Command started")
        let release = XCTestExpectation(description: "Return stale result")
        let palette = CommandPalette(deck: fixture.deck, clips: fixture.deck.selected, modelIssue: nil, execute: { _, _ in
            started.fulfill()
            await waitForRelease(release)
            XCTAssertTrue(Task.isCancelled)
            return "Stale result"
        })
        palette.choose(0)
        let pending = try XCTUnwrap(palette.job)
        await fulfillment(of: [started], timeout: 3)
        palette.back()
        release.fulfill()
        await pending.value
        XCTAssertEqual(palette.stage, .commands)
        XCTAssertEqual(palette.result, "")
        XCTAssertNil(palette.error)
        XCTAssertEqual(fixture.board.changeCount, initial)
    }

    @MainActor
    func testMissingClipErrorClearsOnSuccessfulRetry() async throws {
        let fixture = try DeckFixture()
        defer { fixture.close() }
        let deck = fixture.deck
        let note = DictationImport(id: UUID(), date: Date(), text: "Send meeting notes")
        let id = try deck.history.saveDictation(note)
        deck.show()
        let palette = CommandPalette(deck: deck, clips: deck.selected, modelIssue: nil, execute: { _, _ in "Recovered" })
        deck.delete([id])
        palette.choose(0)
        let failed = try XCTUnwrap(palette.job)
        await failed.value
        XCTAssertEqual(palette.error, HistoryError.missing.localizedDescription)
        XCTAssertEqual(palette.stage, .commands)
        XCTAssertEqual(palette.result, "")

        try deck.history.saveDictation(note)
        palette.choose(0)
        let retry = try XCTUnwrap(palette.job)
        await retry.value
        XCTAssertNil(palette.error)
        XCTAssertEqual(palette.stage, .review)
        XCTAssertEqual(palette.result, "Recovered")
    }
}
