import SwiftUI
import Carbon.HIToolbox
import ApplicationServices

private final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        animationBehavior = .none
        appearance = NSAppearance(named: .darkAqua)
        isRestorable = false
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var deck: Deck!
    private let shelf = FloatingPanel()
    private let detailPanel = FloatingPanel()
    private var detail: Detail?
    private var returnToShelf = false
    private var modal = false
    private var target: NSRunningApplication?
    private var lastExternal: NSRunningApplication?
    private var pendingPaste: Task<Void, Never>?
    private var fallbackNotice: Task<Void, Never>?
    private var status: NSStatusItem!
    private lazy var hotKey = HotKey { [weak self] in self?.toggle() }
    private var playingSound: NSSound?
    private var timer: Timer?
    private var monitor: Any?
    private var lastPruned = Date()
    private var sandboxBoard: NSPasteboard?
    private var focusAtEnd = false
    private var lastBundle = ""
    private var openMicrophoneOnLaunch = false

    private var started: Bool { deck.demo || deck.defaults.bool(forKey: "started") }
    private var screen: NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let demo = CommandLine.arguments.contains("--demo")
        do {
            let history: History
            if demo {
                sandboxBoard = .withUniqueName()
                history = try History()
                try Examples.populate(history)
            } else {
                history = try History.local()
            }
            let defaults = demo ? UserDefaults(suiteName: "app.clipdeck.demo")! : .standard
            if demo { defaults.removePersistentDomain(forName: "app.clipdeck.demo") }
            deck = Deck(history: history, clipboard: Clipboard(sandboxBoard ?? .general),
                        defaults: defaults, demo: demo)
            deck.controller = self
            deck.onDelivery = { [weak self] change, paste in
                self?.finishDelivery(change: change, paste: paste)
            }
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "Clipdeck couldn't open its history"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            NSApp.terminate(nil)
            return
        }

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = status.button {
            button.target = self
            button.action = #selector(statusClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        updateIcon()
        shelf.title = "Clipdeck"
        let shelfView = NSHostingView(rootView: Shelf(deck: deck))
        shelfView.sizingOptions = []
        shelf.contentView = shelfView
        shelf.delegate = self
        detailPanel.delegate = self
        detailPanel.isMovableByWindowBackground = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel]) { [weak self] event in
            self?.handle(event) == true ? nil : event
        }
        if started { start() } else { present(.welcome) }
        if demo { showShelf() }
        else if started && openMicrophoneOnLaunch { showMicrophone() }
        else if started && CommandLine.arguments.contains("--settings") { present(.settings) }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.contains(where: { $0.absoluteString == "clipdeck://pinboard/microphone" }) else { return }
        guard deck != nil else { openMicrophoneOnLaunch = true; return }
        if started && !deck.demo { showMicrophone() }
    }

    private func showMicrophone() {
        guard !detailPanel.isVisible, !modal else { return }
        showShelf(boardNamed: "Microphone")
    }

    @objc private func dictationImported(_ notification: Notification) {
        if shelf.isVisible { deck.refresh() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { toggle() }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        DistributedNotificationCenter.default().removeObserver(self)
        timer?.invalidate()
        if let monitor { NSEvent.removeMonitor(monitor) }
        sandboxBoard?.releaseGlobally()
    }

    func beginRecording() {
        deck.defaults.set(true, forKey: "started")
        dismissAll()
        start()
        showShelf()
    }

    private func start() {
        guard !deck.demo else { return }
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(dictationImported(_:)), name: DictationImport.changed, object: nil)
        deck.clipboard.discardPending()
        let front = NSWorkspace.shared.frontmostApplication
        lastBundle = front?.bundleIdentifier ?? ""
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier { lastExternal = front }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appSwitched), name: NSWorkspace.didActivateApplicationNotification, object: nil
        )
        registerShortcut()
        let timer = Timer(timeInterval: 0.35, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @objc private func appSwitched(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        if app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastExternal = app
            if app.processIdentifier != target?.processIdentifier { pendingPaste?.cancel() }
        }
        let bundle = app.bundleIdentifier ?? ""
        deck.clipboard.switchedApp(from: lastBundle, to: bundle)
        lastBundle = bundle
    }

    func registerShortcut() {
        guard started, !deck.demo else { return }
        deck.shortcutUnavailable = !hotKey.register(deck.shortcut)
    }

    func updateIcon() {
        let icon = deck.paused ? "pause.circle" : "rectangle.stack"
        status?.button?.image = NSImage(systemSymbolName: icon, accessibilityDescription: "Clipdeck")
        status?.button?.toolTip = deck.paused ? "Clipdeck • Paused" : "Clipdeck • Right-click for options"
    }

    @objc private func statusClicked() {
        guard NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true
        else { toggle(); return }
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        add(started ? "Show Clipdeck" : "Welcome to Clipdeck", #selector(toggle))
        if started {
            add(deck.paused ? "Resume Recording" : "Pause Recording", #selector(pause))
            menu.addItem(.separator())
            add("Settings…", #selector(settings))
            add("Clear Unpinned History…", #selector(clear))
        }
        menu.addItem(.separator())
        add("Quit Clipdeck", #selector(quit))
        if let button = status.button {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY - 4), in: button)
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func pause() { deck.paused.toggle() }
    @objc private func settings() { present(.settings) }

    func updatePermissions() {
        if deck.demo { return }
        let access = PasteAccess.current
        if deck.pasteAccess != access { deck.pasteAccess = access }
        if #available(macOS 15.4, *) {
            let denied = NSPasteboard.general.accessBehavior == .alwaysDeny
            if deck.denied != denied { deck.denied = denied }
        }
    }

    @objc private func tick() {
        if detailPanel.isVisible || shelf.isVisible { updatePermissions() }
        pollHistory(refresh: true)
    }

    private func pollHistory(refresh: Bool) {
        let pruning = Date().timeIntervalSince(lastPruned) > 900
        if pruning {
            deck.perform { try deck.history.prune() }
            lastPruned = Date()
        }
        var captured: String?
        if !deck.paused, deck.clipboard.hasChanged {
            let app = NSWorkspace.shared.frontmostApplication
            let origin = Origin(name: app?.localizedName ?? "Clipboard", bundleID: app?.bundleIdentifier ?? "")
            deck.perform { captured = try deck.capture(from: origin, playSound: playCopySound) }
        }
        let preferred = shelf.isVisible ? captured : nil
        if refresh && (pruning || preferred != nil) { deck.refresh(preferred: preferred) }
    }

    func playCopySound(_ choice: CopySound) {
        if playingSound?.name != choice.rawValue {
            playingSound?.stop()
            playingSound = NSSound(named: choice.rawValue)
        }
        guard let sound = playingSound else { return }
        sound.volume = 0.4
        sound.currentTime = 0
        if !sound.isPlaying { sound.play() }
    }

    @objc private func toggle() {
        if !started { present(.welcome) }
        else if shelf.isVisible || detailPanel.isVisible { dismissAll() }
        else { showShelf() }
    }

    private func showShelf(boardNamed name: String? = nil) {
        pendingPaste?.cancel()
        guard let area = screen?.visibleFrame else { return }
        let app = NSWorkspace.shared.frontmostApplication
        target = app?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? lastExternal : app
        if !deck.demo { pollHistory(refresh: false) }
        if deck.show(boardNamed: name), let name, deck.activeBoard == nil {
            deck.report("\(name) appears after your first saved dictation.")
        }
        displayShelf(in: area)
    }

    private func displayShelf(in area: NSRect) {
        updatePermissions()
        let width = min(1550, area.width - 36)
        let frame = NSRect(x: area.midX - width / 2, y: area.minY + 14, width: width, height: 350)
        shelf.setFrame(frame.integral, display: true)
        shelf.makeKeyAndOrderFront(nil)
        shelf.makeFirstResponder(nil)
        deck.searchFocused = false
    }

    func present(_ page: Detail) {
        pendingPaste?.cancel()
        guard let area = screen?.visibleFrame else { return }
        if detail == nil { returnToShelf = shelf.isVisible }
        if case .palette(let palette) = detail { palette.cancel() }
        detail = page
        shelf.orderOut(nil)
        updatePermissions()
        let size: CGSize
        switch page {
        case .welcome: size = CGSize(width: 484, height: 482)
        case .preview: size = CGSize(width: 690, height: 474)
        case .palette: size = CGSize(width: min(604, area.width - 24), height: min(494, area.height - 24))
        case .settings: size = CGSize(width: 524, height: 558)
        case .editor: size = CGSize(width: 564, height: 368)
        case .board: size = CGSize(width: 392, height: 242)
        }
        detailPanel.title = "Clipdeck"
        // AppKit owns the panel geometry. Do not let an unconstrained SwiftUI
        // measurement at zero width expand the first-run window vertically.
        let view = NSHostingView(rootView: DetailView(deck: deck, page: page)
            .frame(width: size.width, height: size.height))
        view.sizingOptions = []
        let rect = NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2,
                          width: size.width, height: size.height)
        detailPanel.setFrame(rect.integral, display: false)
        detailPanel.contentView = view
        detailPanel.makeKeyAndOrderFront(nil)
    }

    func closeDetail(shelfUpdated: Bool = false) {
        let show = returnToShelf
        dismissAll()
        guard show, let area = screen?.visibleFrame else { return }
        pendingPaste?.cancel()
        if !shelfUpdated { deck.refresh() }
        displayShelf(in: area)
    }

    private func dismissAll() {
        focusAtEnd = false
        returnToShelf = false
        if case .palette(let palette) = detail { palette.cancel() }
        detail = nil
        shelf.orderOut(nil)
        detailPanel.orderOut(nil)
        detailPanel.contentView = nil
    }

    func searchDidFocus() {
        guard focusAtEnd else { return }
        // macOS selects the entire field when it receives keyboard focus. Preserve
        // the character that opened search before the next key reaches the editor.
        DispatchQueue.main.async { [weak self] in self?.placeSearchCaret() }
    }

    private func placeSearchCaret() {
        guard focusAtEnd, let editor = shelf.firstResponder as? NSTextView else { return }
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        focusAtEnd = false
    }

    func windowDidResignKey(_ notification: Notification) {
        // A SwiftUI menu or an app-owned dialog can temporarily take key status.
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.modal, !self.shelf.isKeyWindow, !self.detailPanel.isKeyWindow else { return }
            if self.shelf.isVisible { self.shelf.orderOut(nil) }
            if case .preview = self.detail { self.dismissAll() }
        }
    }

    private func finishDelivery(change: Int, paste: Bool) {
        pendingPaste?.cancel()
        let destination = target
        dismissAll()
        guard paste else { return }
        guard let destination, !destination.isTerminated else { showCopyNotice(); return }
        let request = DirectPaste(destination: destination.processIdentifier, change: change)
        pendingPaste = Task { [weak self] in
            let result = await request.deliver(to: destination)
            guard !Task.isCancelled else { return }
            switch result {
            case .sent, .cancelled: break
            case .accessRequired, .unavailable: self?.showCopyNotice()
            }
        }
    }

    private func showCopyNotice() {
        // Leave keyboard focus with the destination, even if paste is unavailable.
        fallbackNotice?.cancel()
        status.length = NSStatusItem.variableLength
        status.button?.title = " Copied · ⌘V to paste"
        fallbackNotice = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.status.button?.title = ""
            self?.status.length = NSStatusItem.squareLength
        }
    }

    func openPasteSettings() {
        guard !deck.demo else { return }
        if PasteAccess.current == .unavailable {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
        if PasteAccess.current == .unavailable,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        updatePermissions()
    }

    func open(_ item: Clip) {
        deck.perform {
            let payload = try deck.history.payload(for: item.id)
            if item.kind == .files {
                dismissAll()
                NSWorkspace.shared.activateFileViewerSelecting(payload.files)
            } else if item.kind == .link, let url = URL(string: payload.text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                dismissAll()
                NSWorkspace.shared.open(url)
            }
        }
    }

    private func confirm(_ title: String, note: String, action: String) -> Bool {
        modal = true
        defer { modal = false }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = note
        alert.addButton(withTitle: action).hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        alert.window.level = .modalPanel
        return alert.runModal() == .alertFirstButtonReturn
    }

    func confirmDelete(_ clips: [Clip]) {
        guard !clips.isEmpty else { return }
        if clips.count > 1 || clips.contains(where: \.pinned) {
            guard confirm("Delete selected clips?", note: "This also removes them from pinboards.", action: "Delete") else { return }
        }
        deck.delete(clips.map(\.id))
    }

    func removeBoard(_ board: Board) {
        guard confirm("Delete “\(board.name)”?", note: "Its clips will stay in Pinned.", action: "Delete") else { return }
        deck.perform { try deck.history.removeBoard(board.id) }
        deck.refresh()
    }

    @objc func clear() {
        if confirm("Clear unpinned history?", note: "Pinned clips and the system clipboard will stay as they are.", action: "Clear History") {
            deck.clearHistory()
        }
    }

    func chooseExcludedApp() {
        modal = true
        defer { modal = false }
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.level = .modalPanel
        if panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier,
           !deck.excluded.contains(id) { deck.excluded.append(id) }
    }
}

extension AppDelegate {
    private func handle(_ event: NSEvent) -> Bool {
        guard !modal, shelf.isKeyWindow || detailPanel.isKeyWindow else { return false }
        if event.type == .scrollWheel {
            guard shelf.isKeyWindow, event.scrollingDeltaX == 0, event.scrollingDeltaY != 0,
                  let view = shelf.contentView else { return false }
            var current = view.hitTest(view.convert(event.locationInWindow, from: nil))
            while let element = current {
                if let scroll = element as? NSScrollView, let document = scroll.documentView,
                   document.frame.width > scroll.contentSize.width {
                    var point = scroll.contentView.bounds.origin
                    let speed: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 36
                    point.x -= event.scrollingDeltaY * speed
                    scroll.contentView.scroll(to: point)
                    scroll.reflectScrolledClipView(scroll.contentView)
                    return true
                }
                current = element.superview
            }
            return false
        }

        let code = Int(event.keyCode)
        let flags = event.modifierFlags.intersection([.command, .option, .shift, .control])
        // Key events delivered directly to a panel can bypass Carbon's global handler.
        if started, !deck.demo, deck.shortcut != .disabled, code == kVK_ANSI_V, flags == deck.shortcut.modifiers {
            dismissAll()
            return true
        }
        let command = flags.contains(.command)
        let shift = flags.contains(.shift)
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let field = NSApp.keyWindow?.firstResponder as? NSTextView
        if shelf.isKeyWindow { placeSearchCaret() }
        if command && key == "q" { quit(); return true }
        let enter = code == kVK_Return || code == kVK_ANSI_KeypadEnter
        if flags == .command && key == "k" {
            if case .preview(let clip, _) = detail { deck.openCommands([clip]); return true }
            if detail == nil { deck.openCommands(deck.selected); return true }
        }
        if case .palette(let palette) = detail {
            if field?.hasMarkedText() == true { return false }
            if code == kVK_Escape { palette.back(); return true }
            if flags == .command && key == "s", let instruction = palette.instructionToSave {
                palette.toggleSaved(instruction)
                return true
            }
            if palette.stage == .review {
                if enter && flags == .command { palette.deliver(copyOnly: false); return true }
                if key == "c" && flags == .command && (field?.selectedRange().length ?? 0) == 0 {
                    palette.deliver(copyOnly: true)
                    return true
                }
            } else if flags.isEmpty {
                if enter { palette.choose(palette.index); return true }
                if code == kVK_UpArrow || code == kVK_DownArrow {
                    palette.move(code == kVK_UpArrow ? -1 : 1)
                    return true
                }
            }
        }
        if let field, command {
            switch key {
            case "a": field.selectAll(nil); return true
            case "c": field.copy(nil); return true
            case "v": field.paste(nil); return true
            case "x": field.cut(nil); return true
            case "z":
                if shift { field.undoManager?.redo() } else { field.undoManager?.undo() }
                return true
            default: break
            }
        }

        if let detail {
            if code == kVK_Escape || (command && key == "w") {
                if case .welcome = detail { quit() } else { closeDetail() }
                return true
            }
            if case .preview(let item, _) = detail {
                if code == kVK_Space { closeDetail(); return true }
                if enter || (command && key == "c") {
                    deck.deliver([item], plain: shift, copyOnly: !enter)
                    return true
                }
            }
            return false
        }

        if code == kVK_Escape {
            if !deck.query.isEmpty || deck.searchFocused { deck.query = ""; deck.searchFocused = false; shelf.makeFirstResponder(nil) }
            else if deck.kind != nil { deck.kind = nil }
            else { dismissAll() }
            return true
        }
        if code == kVK_Tab {
            deck.searchFocused.toggle()
            if !deck.searchFocused { shelf.makeFirstResponder(nil) }
            return true
        }
        if enter {
            deck.deliver(deck.selected, plain: shift)
            return true
        }
        if command {
            if let number = Int(key), (1...9).contains(number), number <= deck.clips.count {
                deck.deliver([deck.clips[number - 1]], plain: shift)
                return true
            }
            switch code {
            case kVK_RightArrow: deck.switchBoard(1)
            case kVK_LeftArrow: deck.switchBoard(-1)
            case kVK_UpArrow: deck.select(deck.clips.first?.id)
            case kVK_DownArrow: deck.select(deck.clips.last?.id)
            case kVK_Delete where field == nil: confirmDelete(deck.selected)
            default:
                switch key {
                case "f": focusAtEnd = false; deck.searchFocused = true
                case "c": deck.deliver(deck.selected, copyOnly: true)
                case "p": deck.togglePin(deck.selected)
                case "e": if let clip = deck.focusedClip { deck.edit(clip) }
                case "t": pause()
                case "n": if shift { present(.board(nil, [])) } else { deck.edit(nil) }
                case ",": settings()
                case "o": if let clip = deck.focusedClip { open(clip) }
                case "w": dismissAll()
                default: return false
                }
            }
            return true
        }
        if code == kVK_DownArrow && field != nil {
            deck.searchFocused = false
            shelf.makeFirstResponder(nil)
            return true
        }
        if field != nil || flags.contains(.control) { return false }
        switch code {
        case kVK_RightArrow, kVK_LeftArrow:
            deck.move(code == kVK_RightArrow ? 1 : -1, extend: shift)
        case kVK_Space: deck.preview(deck.focusedClip)
        case kVK_Delete, kVK_ForwardDelete:
            if !deck.query.isEmpty { deck.query.removeLast() } else { confirmDelete(deck.selected) }
        default:
            guard let text = event.characters, !text.isEmpty,
                  text.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && $0.value < 0xF700 })
            else { return false }
            focusAtEnd = true
            deck.query.append(text)
            deck.searchFocused = true
        }
        return true
    }
}
