import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// macOS can authorize Accessibility while the keyboard-event preflight still
/// says no. Use only the API macOS has actually authorized.
enum PasteAccess: Equatable {
    case keyboard, menu, unavailable

    static var current: Self {
        resolve(keyboard: CGPreflightPostEventAccess(), accessibility: AXIsProcessTrusted())
    }

    static func resolve(keyboard: Bool, accessibility: @autoclosure () -> Bool) -> Self {
        if keyboard { return .keyboard }
        return accessibility() ? .menu : .unavailable
    }

    var description: String {
        switch self {
        case .keyboard: "Ready to paste with ⌘V."
        case .menu: "Ready to use the active app’s Paste menu command."
        case .unavailable: "Direct paste is unavailable."
        }
    }
}

/// A request belongs to the app in front when the shelf opened and to exactly
/// one clipboard revision. A later copy or a switch to another app invalidates it.
struct DirectPaste {
    let destination: pid_t
    let change: Int

    enum Focus { case clipdeck, returning, ready, changed }
    enum Result: Equatable { case sent, accessRequired, cancelled, unavailable }

    @MainActor
    func send(
        focus: () -> Focus,
        currentChange: () -> Int,
        access: () -> PasteAccess,
        restore: () -> Void,
        post: (PasteAccess) -> Bool,
        pause: () async throws -> Void = { try await Task.sleep(for: .milliseconds(20)) }
    ) async -> Result {
        var restored = false
        // Let the panel resign key before delivering the shortcut. Require two
        // consecutive ready samples, and never re-send after a successful post.
        var settled = false
        for _ in 0..<25 {
            do { try await pause() } catch { return .cancelled }
            guard !Task.isCancelled, currentChange() == change else { return .cancelled }
            switch focus() {
            case .changed:
                return .cancelled
            case .clipdeck:
                if !restored { restore(); restored = true }
                settled = false
            case .returning:
                settled = false
            case .ready:
                guard settled else { settled = true; continue }
                let route = access()
                guard route != .unavailable else { return .accessRequired }
                return post(route) ? .sent : .unavailable
            }
        }
        return .unavailable
    }

    @MainActor
    func deliver(to app: NSRunningApplication) async -> Result {
        await send(
            focus: {
                guard !app.isTerminated, app.processIdentifier == destination else { return .changed }
                guard let front = NSWorkspace.shared.frontmostApplication else { return .returning }
                if front.processIdentifier == ProcessInfo.processInfo.processIdentifier { return .clipdeck }
                guard front.processIdentifier == destination else { return .changed }
                return app.isActive ? .ready : .returning
            },
            currentChange: { NSPasteboard.general.changeCount },
            access: { PasteAccess.current },
            restore: { _ = app.activate(options: []) },
            post: { route in
                func stillCurrent() -> Bool {
                    !Task.isCancelled && !app.isTerminated &&
                    NSWorkspace.shared.frontmostApplication?.processIdentifier == destination &&
                    NSPasteboard.general.changeCount == change
                }
                switch route {
                case .keyboard:
                    guard let (down, up) = Self.shortcut(), stillCurrent() else { return false }
                    down.post(tap: .cghidEventTap)
                    up.post(tap: .cghidEventTap)
                    return true
                case .menu:
                    guard let item = PasteMenu.command(in: destination), stillCurrent() else { return false }
                    return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
                case .unavailable:
                    return false
                }
            }
        )
    }

    static func shortcut() -> (CGEvent, CGEvent)? {
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
        else { return nil }
        down.flags = .maskCommand
        up.flags = .maskCommand
        return (down, up)
    }
}

enum PasteMenu {
    // In AX, zero modifiers means Command alone. Match the key equivalent
    // instead of an English title, excluding Paste and Match Style, etc.
    static func matches(key: String?, modifiers: Int?, enabled: Bool) -> Bool {
        enabled && modifiers == 0 && key?.lowercased() == "v"
    }

    static func command(in pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        guard let bar = attribute(app, kAXMenuBarAttribute),
              CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        let deadline = ProcessInfo.processInfo.systemUptime + 0.4
        for top in children(bar as! AXUIElement) {
            guard ProcessInfo.processInfo.systemUptime < deadline else { break }
            guard let menu = children(top).first else { continue }
            for item in children(menu) {
                guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
                guard let key = attribute(item, kAXMenuItemCmdCharAttribute) as? String,
                      key.lowercased() == "v" else { continue }
                let modifiers = attribute(item, kAXMenuItemCmdModifiersAttribute) as? Int
                let enabled = attribute(item, kAXEnabledAttribute) as? Bool ?? false
                if matches(key: key, modifiers: modifiers, enabled: enabled) { return item }
            }
        }
        return nil
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
        return result
    }
}
