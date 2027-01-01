import SwiftUI
import Translation

@MainActor
final class CommandPalette: ObservableObject {
    enum Stage: Equatable {
        case commands, languages, working, translationOptions, translating(UUID), review, matches
    }

    enum Rows {
        case commands([ClipCommand]), languages([String]), matches([Clip]), none

        var count: Int {
            switch self {
            case .commands(let commands): commands.count
            case .languages(let languages): languages.count
            case .matches(let matches): matches.count
            case .none: 0
            }
        }
    }

    let deck: Deck
    let clips: [Clip]
    let modelIssue: String?
    @Published private(set) var stage = Stage.commands
    @Published private(set) var action: ClipCommand?
    @Published private(set) var saved: [String]
    @Published private(set) var error: String?
    @Published private(set) var matches: [Clip] = []
    @Published private(set) var languages: [String] = []
    @Published private(set) var target = ""
    @Published var result = ""
    @Published var index = 0
    @Published var query = "" {
        didSet {
            if oldValue != query { index = 0; error = nil }
        }
    }
    private(set) var job: Task<Void, Never>?
    private let loadLanguages: () async -> [String]
    private let execute: (ClipCommand, [Payload]) async throws -> String
    private static let savedKey = "savedInstructions"

    init(deck: Deck, clips: [Clip], modelIssue: String? = LocalCommands.modelIssue,
         loadLanguages: @escaping () async -> [String] = CommandPalette.supportedLanguages,
         execute: @escaping (ClipCommand, [Payload]) async throws -> String = LocalCommands.run) {
        self.deck = deck
        self.clips = clips
        self.modelIssue = modelIssue
        self.loadLanguages = loadLanguages
        self.execute = execute
        saved = deck.defaults.stringArray(forKey: Self.savedKey) ?? []
    }

    var commands: [ClipCommand] {
        let input = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let suggestions = ClipCommand.suggestions(for: clips)
        let options = saved.map(ClipCommand.custom) + suggestions
        if !input.isEmpty {
            var filtered = options.filter { $0.title.localizedCaseInsensitiveContains(input) }
            if !saved.contains(input) { filtered.append(.custom(input)) }
            return filtered
        }
        var enabled: [ClipCommand] = [], disabled: [ClipCommand] = []
        for command in options {
            if issue(for: command) == nil { enabled.append(command) }
            else { disabled.append(command) }
        }
        return enabled + disabled
    }

    func issue(for command: ClipCommand) -> String? {
        if command.instruction != nil, let modelIssue { return modelIssue }
        if command == .describe && !LocalCommands.supportsImages { return "Image descriptions require macOS 27." }
        return nil
    }

    func toggleSaved(_ text: String) {
        if saved.contains(text) { saved.removeAll { $0 == text } }
        else {
            guard !text.isEmpty, text.utf8.count <= 4096 else {
                error = "Save a shorter instruction (up to 4 KB)."
                return
            }
            saved.insert(text, at: 0)
        }
        deck.defaults.set(saved, forKey: Self.savedKey)
        index = 0
        error = nil
    }

    var instructionToSave: String? {
        if stage == .review, case .custom(let text) = action { return text }
        let input = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return stage == .commands && !input.isEmpty ? input : nil
    }

    static func languageName(_ identifier: String) -> String {
        Locale.current.localizedString(forIdentifier: identifier) ?? identifier
    }

    private static func supportedLanguages() async -> [String] {
        guard #available(macOS 15, *) else { return [] }
        return await LanguageAvailability().supportedLanguages.map(\.minimalIdentifier)
    }

    private var filteredLanguages: [String] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines).searchKey
        if term.isEmpty { return languages }
        var leading: [String] = [], other: [String] = []
        for id in languages {
            let name = Self.languageName(id).searchKey
            if name.hasPrefix(term) || id.searchKey == term { leading.append(id) }
            else if name.contains(term) { other.append(id) }
        }
        return leading + other
    }

    var rows: Rows {
        switch stage {
        case .commands: .commands(commands)
        case .languages: .languages(filteredLanguages)
        case .matches: .matches(matches)
        default: .none
        }
    }

    func move(_ delta: Int) {
        let size = rows.count
        if size > 0 { index = (index + delta + size) % size }
    }

    func choose(_ row: Int) {
        if stage == .translationOptions { translateWithModel(); return }
        let choices = rows
        guard (0..<choices.count).contains(row) else { return }
        index = row
        error = nil
        switch choices {
        case .commands(let commands):
            let command = commands[row]
            if let issue = issue(for: command) { error = issue; return }
            action = command
            if command == .translate {
                query = ""
                index = 0
                stage = .languages
                job = Task {
                    let supported = await loadLanguages()
                    guard !Task.isCancelled else { return }
                    languages = supported.sorted { Self.languageName($0) < Self.languageName($1) }
                    if languages.isEmpty { showCommands(error: "Translation languages are unavailable.") }
                }
            } else {
                start(command)
            }
        case .languages(let languages):
            target = languages[row]
            start(.translate)
        case .matches(let matches):
            let id = matches[row].id
            guard deck.show() else { return }
            guard deck.clips.contains(where: { $0.id == id }) else {
                showCommands(error: HistoryError.missing.localizedDescription)
                return
            }
            deck.select(id)
            deck.controller?.closeDetail(shelfUpdated: true)
        case .none: break
        }
    }

    private func loadSelection() async throws -> [Payload] {
        // Strip rich representations as we go, so a selection of small text
        // snippets with large HTML/RTF variants stays small in memory.
        guard clips.count <= 32 else { throw CommandError.tooLarge }
        var payloads: [Payload] = []
        var bytes = 0
        for clip in clips {
            try Task.checkCancellation()
            var payload = try deck.history.payload(for: clip.id)
            if let image = payload.imageData { bytes += image.count }
            else {
                payload.formats.removeAll()
                bytes += LocalCommands.text(payload).utf8.count
            }
            guard bytes <= 64 * 1024 * 1024 else { throw CommandError.tooLarge }
            payloads.append(payload)
            await Task.yield()
        }
        return payloads
    }

    private func start(_ command: ClipCommand, source: Payload? = nil) {
        job?.cancel()
        stage = .working
        job = Task {
            do {
                try Task.checkCancellation()
                if command == .similar, let seed = clips.first {
                    let found = try await SimilarClips.find(seed, in: deck.history.clips(), history: deck.history)
                    try Task.checkCancellation()
                    matches = found
                    index = 0
                    stage = .matches
                    return
                }
                let payloads: [Payload]
                if let source { payloads = [source] }
                else { payloads = try await loadSelection() }
                let output = try await execute(command, payloads)
                try Task.checkCancellation()
                guard !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw CommandError.noText }
                result = output
                if command == .translate, #available(macOS 15, *) {
                    let language = Locale.Language(identifier: target)
                    let status = try? await LanguageAvailability().status(for: output, to: language)
                    try Task.checkCancellation()
                    if status == .unsupported {
                        stage = .languages
                        error = "Choose a different language. Apple Translate doesn’t support this pair."
                        return
                    }
                    if status == .supported && LocalCommands.canTranslate(to: target) {
                        stage = .translationOptions
                    } else {
                        stage = .translating(UUID())
                    }
                } else {
                    stage = .review
                }
            } catch {
                if !Task.isCancelled { showCommands(error: error.localizedDescription) }
            }
        }
    }

    func requestLanguages() {
        if stage == .translationOptions { stage = .translating(UUID()) }
    }

    private func translateWithModel() {
        let name = Locale(identifier: "en").localizedString(forIdentifier: target) ?? target
        let instruction = "Translate the entire text into \(name). Preserve names, numbers and line breaks."
        start(.custom(instruction), source: Payload(text: result))
    }

    @available(macOS 15, *)
    func translate(using session: TranslationSession, id: UUID) async {
        guard stage == .translating(id) else { return }
        do {
            let response = try await session.translate(result)
            guard !Task.isCancelled, stage == .translating(id) else { return }
            result = response.targetText
            stage = .review
        } catch {
            if !Task.isCancelled, stage == .translating(id) {
                showCommands(error: "Translation couldn’t finish. Check the language pair and downloaded languages in System Settings.")
            }
        }
    }

    private func showCommands(error message: String? = nil) {
        if action == .translate { query = "" }
        index = 0
        result = ""
        stage = .commands
        error = message
    }

    func cancel() {
        job?.cancel()
        job = nil
    }

    func back() {
        cancel()
        if stage == .commands { deck.controller?.closeDetail(); return }
        showCommands()
    }

    var canDeliver: Bool {
        stage == .review && !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func deliver(copyOnly: Bool) {
        guard canDeliver else { return }
        deck.perform { try deck.deliverPayloads([Payload(text: result)], plain: true, copyOnly: copyOnly) }
    }
}
