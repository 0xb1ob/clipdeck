import AppKit

@main
enum ClipdeckApp {
    @MainActor static func main() {
        // A direct import must never start the shelf or touch a pasteboard.
        if CommandLine.arguments.dropFirst().first == "--import-mikrofon" {
            exit(DictationImport.receive())
        }
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}
