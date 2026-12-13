import SwiftUI
import ServiceManagement
import ApplicationServices

struct DetailView: View {
    @ObservedObject var deck: Deck
    let page: Detail

    var body: some View {
        Group {
            switch page {
            case .welcome: Welcome(deck: deck)
            case .settings: SettingsView(deck: deck)
            case .preview(let clip, let payload): PreviewView(deck: deck, clip: clip, payload: payload)
            case .editor(let clip, let text): TextForm(deck: deck, clip: clip, text: text)
            case .board(let board, let ids):
                BoardForm(deck: deck, board: board, ids: ids, name: board?.name ?? "",
                          color: board?.color ?? (deck.boards.count % Color.boardColors.count))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            if let message = deck.message {
                Text(message).font(.callout).foregroundStyle(Color.ink).padding(9)
                    .background(Color.lavender, in: RoundedRectangle(cornerRadius: 9)).padding(8)
                    .onTapGesture { deck.message = nil }
            }
        }
        .background { ZStack { Backdrop(); Color.shell.opacity(0.91) } }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.18)))
        .preferredColorScheme(.dark).tint(.lavender)
    }
}

private struct Welcome: View {
    @ObservedObject var deck: Deck

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                RadialGradient(colors: [Color(rgb: 0x58437E).opacity(0.68), .clear], center: .center, startRadius: 4, endRadius: 239)
                HStack(spacing: -19) {
                    miniature(.text) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach([84, 74, 89, 43], id: \.self) { width in
                                Capsule().fill(Color.ink.opacity(0.26)).frame(width: CGFloat(width), height: 5)
                            }
                        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.white)
                    }.rotationEffect(.degrees(-13)).offset(y: 10)
                    miniature(.image) { Landscape() }.offset(y: -3).zIndex(1)
                    miniature(.code) {
                        Text("let sky =\n  \"Sunset\"\nprint(sky)").font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color.lavender).lineSpacing(5).frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color(rgb: 0x2B293A))
                    }.rotationEffect(.degrees(13)).offset(y: 10)
                }
            }.frame(height: 186)
            Text("Welcome to Clipdeck").font(.system(size: 27, weight: .bold, design: .rounded))
            Text("Keep a searchable history of what you copy,\nright here on your Mac.")
                .font(.system(size: 14)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .lineSpacing(3).padding(.top, 7)
            HStack(spacing: 6) {
                Text("Open your clipboard with")
                KeyCap("⇧ Shift"); KeyCap("⌘"); KeyCap("V")
            }.font(.system(size: 13, weight: .medium)).padding(.vertical, 19)
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "lock.shield").foregroundStyle(Color.mintLight).font(.system(size: 17))
                Text("History stays on this Mac. Clipdeck skips marked secrets and common password managers. Other sensitive copies may be saved. Pause anytime from the menu bar.")
                    .foregroundStyle(.white.opacity(0.7)).font(.system(size: 12)).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }.padding(13).frame(maxWidth: .infinity).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 32)
            Spacer()
            HStack {
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.plain).foregroundStyle(.secondary)
                Spacer()
                Button("Start Saving Copies") { deck.controller?.beginRecording() }
                    .buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
            }.padding(.horizontal, 34).padding(.bottom, 25)
        }
    }

    private func miniature<Content: View>(_ kind: Kind, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: kind.symbol)
                Text(kind.rawValue)
                Spacer()
                Image(systemName: "pin")
            }.font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Color.ink)
                .padding(.horizontal, 9).frame(height: 27).background(kind.tint)
            content()
        }.frame(width: 121, height: 103)
            .clipShape(RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(.white.opacity(0.2)))
            .shadow(color: .black.opacity(0.26), radius: 10, y: 7)
    }
}

private struct SettingsView: View {
    @ObservedObject var deck: Deck
    @State private var tab = 0
    @State private var launch = SMAppService.mainApp.status == .enabled
    @State private var launchApproval = SMAppService.mainApp.status == .requiresApproval

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Mark()
                Text("Clipdeck Settings").font(.system(size: 19, weight: .semibold, design: .rounded))
                Spacer()
                ToolButton(icon: "xmark", hint: "Close") { deck.controller?.closeDetail() }
            }
            Picker("Settings", selection: $tab) {
                Text("General").tag(0)
                Text("Privacy").tag(1)
                Text("Shortcuts").tag(2)
            }.pickerStyle(.segmented).labelsHidden()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch tab {
                    case 1: privacy
                    case 2: shortcuts
                    default: general
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(2)
            }
            Divider()
            HStack {
                Button("Quit Clipdeck") { NSApp.terminate(nil) }.buttonStyle(.plain).foregroundStyle(.secondary)
                Spacer()
                Button("Done") { deck.controller?.closeDetail() }.buttonStyle(PrimaryButton())
            }
        }.padding(24)
    }

    @ViewBuilder private var general: some View {
        section("Clipboard") {
            HStack {
                Text("Show Clipdeck")
                Spacer()
                Picker("", selection: $deck.shortcut) {
                    ForEach(Shortcut.allCases, id: \.self) { option in Text(option.rawValue).tag(option) }
                }.labelsHidden().frame(width: 166)
            }
            if deck.shortcutUnavailable {
                Text("This shortcut is in use. Choose another one.").foregroundStyle(.orange)
            }
            Toggle("Pause recording", isOn: $deck.paused)
            Toggle("Play a sound when a copy is saved", isOn: $deck.soundOnCopy).disabled(deck.demo)
            HStack {
                Text("Copy sound")
                Spacer()
                Picker("Copy sound", selection: $deck.copySound) {
                    ForEach(CopySound.allCases, id: \.self) { sound in
                        Text(sound.rawValue).tag(sound)
                    }
                }
                .labelsHidden().frame(width: 166)
                .onChange(of: deck.copySound) { _, sound in deck.controller?.playCopySound(sound) }
                Button("Preview", systemImage: "play.fill") {
                    deck.controller?.playCopySound(deck.copySound)
                }
            }
            .disabled(!deck.soundOnCopy || deck.demo)
            Toggle("Launch at login", isOn: Binding(get: { launch }, set: setLogin)).disabled(deck.demo)
            if launchApproval {
                Button("Review Login Items…") { SMAppService.openSystemSettingsLoginItems() }
            }
            if deck.denied {
                Text("Clipboard access is blocked. Allow Clipdeck under Paste from Other Apps in System Settings.")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
        section("Direct paste") {
            Toggle("Press Return to paste into the active window", isOn: $deck.direct).disabled(deck.demo)
            if deck.direct && deck.pasteAccess == .unavailable {
                Text("macOS hasn’t granted this build access. If Clipdeck is already on, remove the old entry and add the installed Clipdeck app again. Until then, press ⌘V after choosing a clip.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Open System Settings…") { deck.controller?.openPasteSettings() }
                    .buttonStyle(PrimaryButton()).disabled(deck.demo)
            } else {
                Text(deck.direct ? deck.pasteAccess.description : "Return copies a clip. Press ⌘V to paste it.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        if deck.demo { Text("Demo uses a private clipboard. Login and direct paste are disabled.").foregroundStyle(Color.lavender) }
    }

    private func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { deck.report(error.localizedDescription) }
        launch = SMAppService.mainApp.status == .enabled
        launchApproval = SMAppService.mainApp.status == .requiresApproval
    }

    @ViewBuilder private var privacy: some View {
        section("Local history") {
            HStack {
                Text("Keep up to")
                Spacer()
                Picker("Keep up to", selection: $deck.retention.count) {
                    ForEach([50, 100, 250, 500, 1000, 2500], id: \.self) { count in Text("\(count) clips").tag(count) }
                }.labelsHidden().frame(width: 148)
            }
            HStack {
                Text("Delete after")
                Spacer()
                Picker("Delete after", selection: $deck.retention.days) {
                    Text("No time limit").tag(0)
                    ForEach([1, 7, 14, 30, 90], id: \.self) { days in Text(days == 1 ? "1 day" : "\(days) days").tag(days) }
                }.labelsHidden().frame(width: 148)
            }
            Text("Changes apply immediately. Oldest clips expire first, up to 512 MB. Pinned clips stay until you remove them.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Clear Unpinned History…", role: .destructive) { deck.controller?.clear() }
        }
        section("Excluded apps") {
            Text("Marked secrets and common password managers are skipped automatically. Add any other apps to ignore while they're in front.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(deck.excluded, id: \.self) { id in
                HStack {
                    Text(id).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Remove") { deck.excluded.removeAll { $0 == id } }
                }
            }
            Button("Add Application…") { deck.controller?.chooseExcludedApp() }
        }
    }

    @ViewBuilder private var shortcuts: some View {
        let entries = [
            ("Show or hide Clipdeck", deck.shortcut.rawValue), ("Find clips", "⌘F"), ("Navigate", "←   →"),
            ("Change pinboard", "⌘←   ⌘→"), ("Select a range", "⇧←   ⇧→"), ("Preview", "Space"),
            (deck.actionTitle, "Return"), ("Plain text", "⇧Return"), ("Quick " + deck.actionTitle.lowercased(), "⌘1 – ⌘9"),
            ("Copy only", "⌘C"), ("Pin or unpin", "⌘P"), ("Edit text", "⌘E"), ("New text", "⌘N"),
            ("New pinboard", "⇧⌘N"), ("Open link or reveal file", "⌘O"), ("Delete selection", "⌫"),
            ("Pause or resume", "⌘T"), ("Settings", "⌘,"), ("Dismiss", "Esc")
        ]
        ForEach(entries, id: \.0) { item in
            HStack { Text(item.0); Spacer(); KeyCap(item.1) }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(title).font(.headline).foregroundStyle(Color.lavender)
            content()
        }.toggleStyle(.switch).controlSize(.small).padding(15).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct PreviewView: View {
    @ObservedObject var deck: Deck
    let clip: Clip
    let payload: Payload

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Label(clip.kind.rawValue, systemImage: clip.kind.symbol).font(.headline).foregroundStyle(clip.kind.tint)
                Text(clip.detail).foregroundStyle(.secondary)
                Spacer()
                SourceBadge(origin: clip.origin)
                Text(clip.date.formatted()).font(.caption).foregroundStyle(.secondary)
                ToolButton(icon: "xmark", hint: "Close preview") { deck.controller?.closeDetail() }
            }
            Group {
                if let data = payload.imageData, let image = NSImage(data: data) {
                    Image(nsImage: image).resizable().scaledToFit()
                } else if clip.kind == .color {
                    ClipBody(clip: clip, deck: deck)
                } else {
                    ScrollView {
                        Text(payload.plain).font(.system(size: 16, design: clip.kind == .code ? .monospaced : .default))
                            .textSelection(.enabled).lineSpacing(4).frame(maxWidth: .infinity, alignment: .leading).padding(17)
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.16))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            HStack {
                if clip.kind == .files || clip.kind == .link {
                    Button(clip.kind == .files ? "Show in Finder" : "Open Link") { deck.controller?.open(clip) }
                }
                if clip.kind != .files && clip.kind != .image { Button("Edit Text…") { deck.edit(clip) } }
                Spacer()
                Button(deck.actionTitle) { deck.deliver([clip]) }.buttonStyle(PrimaryButton())
            }
        }.padding(20)
    }
}

private struct TextForm: View {
    @ObservedObject var deck: Deck
    let clip: Clip?
    @State var text: String
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(clip == nil ? "New text clip" : "Edit text clip").font(.title2.bold())
            TextEditor(text: $text).font(.system(size: 14, design: clip?.kind == .code ? .monospaced : .default))
                .focused($focused).scrollContentBackground(.hidden).padding(9)
                .background(.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 10))
            HStack {
                Text("Saved as plain text").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { deck.controller?.closeDetail() }.buttonStyle(.plain)
                Button("Save") {
                    if deck.saveText(text, clip: clip) { deck.controller?.closeDetail() }
                }.buttonStyle(PrimaryButton()).keyboardShortcut("s").disabled(text.isEmpty)
            }
        }.padding(22).onAppear { focused = true }
    }
}

private struct BoardForm: View {
    @ObservedObject var deck: Deck
    let board: Board?
    let ids: [String]
    @State var name: String
    @State var color: Int
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(board == nil ? "New pinboard" : "Edit pinboard").font(.title2.bold())
            TextField("Pinboard name", text: $name).textFieldStyle(.roundedBorder)
                .controlSize(.large).focused($focused).onSubmit(save)
            HStack(spacing: 14) {
                ForEach(Color.boardColors.indices, id: \.self) { index in
                    Button { color = index } label: {
                        Circle().fill(Color.board(index)).frame(width: 24, height: 24)
                            .overlay { if color == index { Image(systemName: "checkmark").foregroundStyle(Color.ink) } }
                    }.buttonStyle(.plain).accessibilityLabel("Color \(index + 1)")
                }
            }
            Spacer()
            HStack {
                Spacer()
                Button("Cancel") { deck.controller?.closeDetail() }.buttonStyle(.plain)
                Button(board == nil ? "Create" : "Save", action: save).buttonStyle(PrimaryButton())
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(23).onAppear { focused = true }
    }

    private func save() {
        if deck.saveBoard(String(name.prefix(36)), color: color, board: board, ids: ids) { deck.controller?.closeDetail() }
    }
}
