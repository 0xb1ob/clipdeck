import NaturalLanguage
import XCTest
@testable import Clipdeck

final class CommandTests: XCTestCase {
    private let english = "The Barcelona office will host the next design workshop on Friday. Marta García will present the latest findings from the Spanish market. Remote participants should join the online meeting by ten."
    private let spanish = "El próximo taller de diseño tendrá lugar el viernes en la oficina de Barcelona. Marta García presentará los resultados del mercado español."

    func testSummaryRetriesAWrongLanguageOnce() async throws {
        let source = try XCTUnwrap(SummaryLanguage(payloads: [Payload(text: english)], parts: [english]))
        var prompts: [String] = []
        let summary = try await source.summarize { instruction in
            prompts.append(instruction)
            return prompts.count == 1 ? spanish : "The next design workshop takes place in Barcelona on Friday."
        }
        XCTAssertEqual(prompts.count, 2)
        XCTAssertNotEqual(prompts.first, prompts.last)
        XCTAssertTrue(prompts.allSatisfy { $0.contains("English") })
        XCTAssertEqual(NLLanguageRecognizer.dominantLanguage(for: summary), .english)
    }

    func testSummaryRejectsRepeatedLanguageSwitch() async throws {
        let source = try XCTUnwrap(SummaryLanguage(payloads: [Payload(text: spanish)], parts: [spanish]))
        var requests = 0
        do {
            _ = try await source.summarize { instruction in
                XCTAssertTrue(instruction.contains("Spanish"))
                requests += 1
                return english
            }
            XCTFail("A mistranslation should not reach the review panel")
        } catch let error as CommandError {
            XCTAssertTrue(error.message.contains("Spanish"))
        }
        XCTAssertEqual(requests, 2)
    }

    func testSummaryLanguageSkipsAmbiguousInputsAndFileNames() async throws {
        let file = Payload(files: [URL(fileURLWithPath: "/tmp/Read our new design guidelines.pdf")])
        let name = LocalCommands.text(file)
        XCTAssertNil(SummaryLanguage(payloads: [file], parts: [name]))
        XCTAssertNil(SummaryLanguage(payloads: [Payload(text: "42")], parts: ["42"]))
        XCTAssertNil(SummaryLanguage(payloads: [Payload(text: english), Payload(text: spanish)], parts: [english, spanish]))
        let source = try XCTUnwrap(SummaryLanguage(payloads: [file, Payload(text: spanish)], parts: [name, spanish]))
        var requests = 0
        let result = try await source.summarize { _ in
            requests += 1
            return spanish
        }
        XCTAssertEqual(result, spanish)
        XCTAssertEqual(requests, 1)
    }

    func testCancellingCommandCancelsWorkerBeforeDeadline() async throws {
        let started = expectation(description: "Worker started")
        let cancelled = expectation(description: "Worker stopped")
        let task = Task {
            try await withCommandTimeout(.seconds(5)) {
                try await withTaskCancellationHandler {
                    started.fulfill()
                    try await Task.sleep(for: .seconds(10))
                    return "Late response"
                } onCancel: {
                    cancelled.fulfill()
                }
            }
        }
        await fulfillment(of: [started], timeout: 1)
        task.cancel()
        await fulfillment(of: [cancelled], timeout: 1)
        do {
            _ = try await task.value
            XCTFail("Cancelled work must not reach the review panel")
        } catch is CancellationError {}
    }

    @MainActor
    func testTranslateStartsAtFirstLanguageWithOrWithoutFiltering() async throws {
        guard #available(macOS 15, *) else { throw XCTSkip("Translation requires macOS 15.") }
        let fixture = try DeckFixture(demo: true)
        defer { fixture.close() }
        let deck = fixture.deck
        let palette = CommandPalette(deck: deck, clips: deck.selected, modelIssue: nil,
                                     loadLanguages: { ["fr", "en", "es"] })
        for query in ["", "translate"] {
            palette.query = query
            let row = try XCTUnwrap(palette.commands.firstIndex(of: .translate))
            if query.isEmpty { XCTAssertGreaterThan(row, 0) }
            palette.choose(row)
            let job = try XCTUnwrap(palette.job)
            await job.value
            XCTAssertEqual(palette.stage, .languages)
            XCTAssertEqual(palette.index, 0)
            XCTAssertEqual(palette.query, "")
            guard case .languages(let languages) = palette.rows else { return XCTFail("Missing languages") }
            XCTAssertEqual(Set(languages), ["fr", "en", "es"])
            palette.choose(palette.index)
            XCTAssertEqual(palette.target, try XCTUnwrap(languages.first))
            XCTAssertEqual(palette.stage, .working)
            palette.back()
            XCTAssertEqual(palette.stage, .commands)
        }
    }

    @MainActor
    func testRunOnSelectionReviewEditAndCopyOnly() async throws {
        let fixture = try DeckFixture()
        defer { fixture.close() }
        let deck = fixture.deck
        let board = fixture.board
        var pasteRequests: [Bool] = []
        deck.onDelivery = { _, paste in pasteRequests.append(paste) }
        let longNote = String(repeating: "x", count: 2100) + " last word"
        XCTAssertTrue(deck.saveText("Unselected", clip: nil))
        XCTAssertTrue(deck.saveText("Short note", clip: nil))
        XCTAssertTrue(deck.saveText(longNote, clip: nil))
        deck.move(1, extend: true)
        let original = deck.clips
        let palette = CommandPalette(deck: deck, clips: deck.selected, modelIssue: nil, execute: { command, payloads in
            XCTAssertEqual(command, .summarize)
            XCTAssertEqual(payloads.map(\.text), [longNote, "Short note"])
            return "Summary"
        })
        palette.query = "summ"
        XCTAssertEqual(palette.commands.first, .summarize)
        let change = board.changeCount
        palette.choose(0)
        let job = try XCTUnwrap(palette.job)
        deck.select(original.last?.id)
        palette.deliver(copyOnly: false)
        await job.value
        XCTAssertEqual(palette.stage, .review)
        XCTAssertEqual(palette.result, "Summary")
        XCTAssertEqual(board.changeCount, change)
        palette.result = "  "
        palette.deliver(copyOnly: true)
        XCTAssertEqual(board.changeCount, change)
        XCTAssertTrue(pasteRequests.isEmpty)
        palette.result = "My revision"
        palette.deliver(copyOnly: true)
        XCTAssertEqual(board.string(forType: .string), "My revision")
        XCTAssertFalse(deck.clipboard.hasChanged)
        XCTAssertEqual(pasteRequests, [false])
        palette.deliver(copyOnly: false)
        XCTAssertEqual(pasteRequests, [false, true])
        XCTAssertEqual(try deck.history.clips(), original)
    }

    @MainActor
    func testSavedInstructionAndUnavailableModel() async throws {
        let fixture = try DeckFixture(demo: true)
        defer { fixture.close() }
        let deck = fixture.deck
        let palette = CommandPalette(deck: deck, clips: deck.selected, modelIssue: nil)
        let prompt = "Rewrite as a haiku"
        palette.query = prompt
        XCTAssertEqual(palette.commands, [.custom(prompt)])
        palette.toggleSaved(prompt)
        XCTAssertEqual(palette.commands, [.custom(prompt)])
        let second = CommandPalette(deck: deck, clips: deck.selected, modelIssue: "Offline model unavailable")
        XCTAssertEqual(second.saved, [prompt])
        second.query = "haiku"
        second.choose(0)
        XCTAssertEqual(second.error, "Offline model unavailable")
        XCTAssertEqual(second.stage, .commands)
        second.toggleSaved(prompt)
        XCTAssertTrue(CommandPalette(deck: deck, clips: deck.selected, modelIssue: nil).saved.isEmpty)
        second.query = ""
        var expected: [ClipCommand] = [.similar, .improve, .summarize, .tasks, .json]
        if #available(macOS 15, *) { expected.insert(.translate, at: 0) }
        XCTAssertEqual(second.commands, expected)
        second.move(-1)
        XCTAssertEqual(second.index, expected.count - 1)
        second.move(1)
        XCTAssertEqual(second.index, 0)
    }

    @MainActor
    func testLocalToolsAndSimilarResults() async throws {
        let fixture = try DeckFixture(demo: true)
        defer { fixture.close() }
        let deck = fixture.deck
        let name = try await LocalCommands.run(.fileNames, payloads: [Payload(files: [
            URL(fileURLWithPath: "/private/should-not-be-opened/Notes.pdf")
        ])])
        XCTAssertEqual(name, "Notes.pdf")
        let colors = try await LocalCommands.run(.rgb, payloads: [Payload(text: "#FFF"), Payload(text: "#7254E8")])
        XCTAssertEqual(colors, "rgb(255, 255, 255)\nrgb(114, 84, 232)")
        let combined = try await LocalCommands.run(.combine, payloads: [Payload(text: "A"), Payload(text: "B")])
        XCTAssertEqual(combined, "A\nB")
        let seed = try XCTUnwrap(deck.clips.first { $0.kind == .link })
        let id = try deck.history.save(Payload(text: seed.summary + "/color"), from: .local)
        let palette = CommandPalette(deck: deck, clips: [seed], modelIssue: nil)
        palette.query = "similar"
        palette.choose(0)
        let job = try XCTUnwrap(palette.job)
        await job.value
        XCTAssertEqual(palette.stage, .matches)
        XCTAssertEqual(palette.matches.first?.id, id)
        XCTAssertFalse(palette.matches.contains(seed))
        palette.choose(0)
        XCTAssertEqual(deck.focus, id)
    }

    func testOutputValidation() async throws {
        XCTAssertEqual(try LocalCommands.validatedJSON("```json\n{\"a\":1}\n```"), "{\"a\":1}")
        XCTAssertThrowsError(try LocalCommands.validatedJSON("{broken}"))
        do {
            _ = try await LocalCommands.run(.summarize, payloads: [Payload(text: String(repeating: "a", count: 66000))])
            XCTFail("Expected input size guard")
        } catch {
            XCTAssertEqual(error.localizedDescription, CommandError.tooLarge.message)
        }
    }

    func testOnDeviceIntegration() async throws {
        guard ProcessInfo.processInfo.environment["CLIPDECK_TEST_MODEL"] == "1" else { throw XCTSkip("Opt-in model test") }
        XCTAssertNil(LocalCommands.modelIssue)
        for (source, expected) in [(english, NLLanguage.english), (spanish, .spanish)] {
            let summary = try await LocalCommands.run(.summarize, payloads: [Payload(text: source)])
            XCTAssertEqual(NLLanguageRecognizer.dominantLanguage(for: summary), expected)
        }
        let note = Payload(text: "Send the new build on Friday and check the launch icon.")
        let text = try await LocalCommands.run(.custom("Summarize in one sentence."), payloads: [note])
        XCTAssertFalse(text.isEmpty)
        if LocalCommands.supportsImages {
            let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            let data = Payload(formats: ["public.png": try Data(contentsOf: root.appendingPathComponent("Docs/Clipdeck.png"))])
            let ocr = try await LocalCommands.run(.recognize, payloads: [data])
            XCTAssertTrue(ocr.contains("Clipdeck"))
            let caption = try await LocalCommands.run(.describe, payloads: [data])
            XCTAssertFalse(caption.isEmpty)
            let mixed = try await LocalCommands.run(.summarize, payloads: [data, note])
            XCTAssertFalse(mixed.isEmpty)
        }
    }
}
