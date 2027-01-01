import AppKit
import SwiftUI

enum Shortcut: String, CaseIterable {
    case shift = "⇧⌘V", option = "⌥⌘V", control = "⌃⌘V", both = "⌃⌥V", disabled = "Menu bar only"
}

enum CopySound: String, CaseIterable {
    case basso = "Basso", blow = "Blow", bottle = "Bottle", frog = "Frog", funk = "Funk"
    case glass = "Glass", hero = "Hero", morse = "Morse", ping = "Ping", pop = "Pop"
    case purr = "Purr", sosumi = "Sosumi", submarine = "Submarine", tink = "Tink"
}

enum Detail {
    case welcome
    case settings
    case preview(Clip, Payload)
    case palette(CommandPalette)
    case editor(Clip?, String)
    case board(Board?, [String])
}

@MainActor
final class Deck: ObservableObject {
    let history: History
    let clipboard: Clipboard
    let defaults: UserDefaults
    let demo: Bool
    weak var controller: AppDelegate?
    var onDelivery: ((_ change: Int, _ paste: Bool) -> Void)?

    @Published private(set) var boards: [Board] = []
    @Published private(set) var clips: [Clip] = []
    @Published private(set) var collection = CollectionFilter.history
    @Published private(set) var selection = Set<String>()
    @Published private(set) var focus: String?
    private var anchor: String?
    @Published private var filters: (query: String, kind: Kind?) = ("", nil)
    var query: String {
        get { filters.query }
        set { if query != newValue { filters.query = newValue; refresh(reset: true) } }
    }
    var kind: Kind? {
        get { filters.kind }
        set { if kind != newValue { filters.kind = newValue; refresh(reset: true) } }
    }
    @Published var searchFocused = false
    @Published var paused: Bool {
        didSet {
            clipboard.paused = paused
            defaults.set(paused, forKey: "paused")
            controller?.updateIcon()
        }
    }
    @Published var excluded: [String] {
        didSet {
            defaults.set(excluded, forKey: "excluded")
            clipboard.policy.excluded = Set(excluded)
        }
    }
    @Published var retention: Retention {
        didSet {
            defaults.set(retention.days, forKey: "days")
            defaults.set(retention.count, forKey: "count")
            history.retention = retention
            perform { try history.prune() }
            refresh()
        }
    }
    @Published var shortcut: Shortcut {
        didSet {
            defaults.set(shortcut.rawValue, forKey: "shortcut")
            controller?.registerShortcut()
        }
    }
    @Published var shortcutUnavailable = false
    @Published var pasteAccess = PasteAccess.unavailable
    @Published var denied = false
    @Published var direct: Bool { didSet { defaults.set(direct, forKey: "direct") } }
    @Published var soundOnCopy: Bool { didSet { defaults.set(soundOnCopy, forKey: "soundOnCopy") } }
    @Published var copySound: CopySound { didSet { defaults.set(copySound.rawValue, forKey: "copySound") } }
    @Published var message: String?
    private var messageTask: Task<Void, Never>?
    private let thumbnails = NSCache<NSString, NSImage>()

    init(history: History, clipboard: Clipboard, defaults: UserDefaults, demo: Bool = false) {
        self.history = history
        self.clipboard = clipboard
        self.defaults = defaults
        self.demo = demo
        let initial = Retention()
        defaults.register(defaults: ["count": initial.count, "days": initial.days, "direct": true, "soundOnCopy": true])
        retention = Retention(count: defaults.integer(forKey: "count"), days: defaults.integer(forKey: "days"))
        paused = defaults.bool(forKey: "paused")
        direct = defaults.bool(forKey: "direct")
        soundOnCopy = defaults.bool(forKey: "soundOnCopy")
        copySound = CopySound(rawValue: defaults.string(forKey: "copySound") ?? "") ?? .frog
        shortcut = Shortcut(rawValue: defaults.string(forKey: "shortcut") ?? "") ?? .shift
        excluded = defaults.stringArray(forKey: "excluded") ?? []
        history.retention = retention
        clipboard.policy.excluded = Set(excluded)
        clipboard.paused = paused
        thumbnails.countLimit = 32
        perform { try history.prune() }
        refresh(reset: true)
    }

    // Preserve paste intent even when access still needs to be requested.
    var pasteOnReturn: Bool { direct && !demo }
    var actionTitle: String { pasteOnReturn ? "Paste" : "Copy" }
    var focusedClip: Clip? { clips.first { $0.id == focus } }
    var selected: [Clip] { clips.filter { selection.contains($0.id) } }
    var activeBoard: String? {
        if case .board(let id) = collection { return id }
        return nil
    }

    func report(_ text: String) {
        messageTask?.cancel()
        message = text
        messageTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self?.message = nil }
        }
    }

    @discardableResult
    func perform(_ operation: () throws -> Void) -> Bool {
        do { try operation(); return true }
        catch { report(error.localizedDescription); return false }
    }

    func capture(from origin: Origin, playSound: (CopySound) -> Void) throws -> String? {
        guard !demo, let payload = try clipboard.poll(from: origin) else { return nil }
        let id = try history.save(payload, from: origin)
        if soundOnCopy { playSound(copySound) }
        return id
    }

    @discardableResult
    func refresh(reset: Bool = false, preferred: String? = nil, boardNamed name: String? = nil) -> Bool {
        perform {
            let oldIndex = clips.firstIndex { $0.id == focus } ?? 0
            boards = try history.boards()
            if let name {
                let board = boards.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
                collection = board.map { .board($0.id) } ?? .history
            } else if let id = activeBoard, !boards.contains(where: { $0.id == id }) {
                collection = .pinned
            }
            clips = try history.clips(matching: query).filter { collection.includes($0) && (kind == nil || kind == $0.kind) }
            if let preferred, clips.contains(where: { $0.id == preferred }) { select(preferred); return }
            let visible = Set(clips.map(\.id))
            selection.formIntersection(visible)
            if reset || selection.isEmpty {
                let next = reset ? 0 : min(oldIndex, clips.count - 1)
                select(clips.isEmpty ? nil : clips[next].id)
            } else if let focus, !selection.contains(focus) {
                self.focus = selected.first?.id
                anchor = self.focus
            }
        }
    }

    @discardableResult
    func show(_ next: CollectionFilter = .history, boardNamed name: String? = nil) -> Bool {
        collection = next
        searchFocused = false
        filters = ("", nil)
        return refresh(reset: true, boardNamed: name)
    }

    @discardableResult
    func clearFilters(preferred: String? = nil) -> Bool {
        filters = ("", nil)
        return refresh(reset: true, preferred: preferred)
    }

    func switchBoard(_ delta: Int) {
        let all = [CollectionFilter.history, .pinned] + boards.map { .board($0.id) }
        let current = all.firstIndex(of: collection) ?? 0
        show(all[(current + delta + all.count) % all.count])
    }

    func select(_ id: String?, modifiers: NSEvent.ModifierFlags = []) {
        guard let id else { selection = []; focus = nil; anchor = nil; return }
        if modifiers.contains(.shift), let a = clips.firstIndex(where: { $0.id == anchor }),
           let b = clips.firstIndex(where: { $0.id == id }) {
            selection = Set(clips[min(a, b)...max(a, b)].map(\.id))
        } else if modifiers.contains(.command) {
            if selection.contains(id), selection.count > 1 {
                selection.remove(id)
                focus = selected.first?.id
                anchor = focus
                return
            }
            selection.insert(id)
            anchor = id
        } else {
            selection = [id]
            anchor = id
        }
        focus = id
    }

    func move(_ delta: Int, extend: Bool) {
        guard !clips.isEmpty else { return }
        let current = clips.firstIndex { $0.id == focus } ?? 0
        let index = min(max(0, current + delta), clips.count - 1)
        select(clips[index].id, modifiers: extend ? .shift : [])
    }

    func pin(_ ids: [String], to board: String? = nil, pinned: Bool = true) {
        perform { try history.pin(ids, to: board, pinned: pinned) }
        refresh()
    }

    func togglePin(_ items: [Clip]) {
        let shouldPin = !items.allSatisfy(\.pinned)
        let targets = shouldPin ? items.filter { !$0.pinned } : items
        pin(targets.map(\.id), pinned: shouldPin)
    }

    func delete(_ ids: [String]) {
        perform { try history.delete(ids) }
        for id in ids { thumbnails.removeObject(forKey: id as NSString) }
        refresh()
    }

    func clearHistory() {
        perform { try history.clearUnpinned() }
        thumbnails.removeAllObjects()
        refresh()
    }

    @discardableResult
    func saveBoard(_ name: String, color: Int, board: Board?, ids: [String]) -> Bool {
        perform {
            let id = try history.saveBoard(name, color: color, id: board?.id ?? UUID().uuidString)
            try history.pin(ids, to: id)
            let refreshed = show(.board(id))
            controller?.closeDetail(shelfUpdated: refreshed)
        }
    }

    @discardableResult
    func saveText(_ text: String, clip: Clip?) -> Bool {
        perform {
            let id = try history.save(Payload(text: text), from: .local, replacing: clip?.id, pinTo: activeBoard)
            if collection == .pinned, clip == nil { try history.pin([id]) }
            let refreshed = clearFilters(preferred: id)
            controller?.closeDetail(shelfUpdated: refreshed)
        }
    }

    func preview(_ item: Clip?) {
        guard let item else { return }
        perform { controller?.present(.preview(item, try history.payload(for: item.id))) }
    }

    func openCommands(_ items: [Clip]) {
        guard !items.isEmpty else { return }
        controller?.present(.palette(CommandPalette(deck: self, clips: items)))
    }

    func edit(_ item: Clip?) {
        guard let item else { controller?.present(.editor(nil, "")); return }
        guard item.kind.isEditable else { NSSound.beep(); return }
        perform { controller?.present(.editor(item, try history.payload(for: item.id).text)) }
    }

    func thumbnail(for clip: Clip) -> NSImage? {
        let key = clip.id as NSString
        if let cached = thumbnails.object(forKey: key) { return cached }
        guard let data = try? history.payload(for: clip.id).imageData,
              let cg = Payload.thumbnail(data, pixels: 640) else { return nil }
        let image = NSImage(cgImage: cg, size: .zero)
        thumbnails.setObject(image, forKey: key)
        return image
    }

    func deliver(_ items: [Clip], plain: Bool = false, copyOnly: Bool = false) {
        guard !items.isEmpty else { return }
        perform {
            try deliverPayloads(items.map { try history.payload(for: $0.id) }, plain: plain, copyOnly: copyOnly)
        }
    }

    func deliverPayloads(_ payloads: [Payload], plain: Bool, copyOnly: Bool) throws {
        let change = try clipboard.write(payloads, plain: plain)
        if demo { report("Demo copy saved to a private clipboard."); return }
        onDelivery?(change, pasteOnReturn && !copyOnly)
    }
}
