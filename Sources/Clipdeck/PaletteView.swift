import SwiftUI
import Translation

struct PaletteView: View {
    @ObservedObject var palette: CommandPalette
    @FocusState private var focused: Bool
    @State private var hover: Int?

    private var title: String {
        switch palette.stage {
        case .commands: "AI Commands"
        case .languages: "Translate to"
        case .matches: "Similar clips"
        case .review, .working, .translationOptions, .translating:
            if palette.action == .translate { "Translate to " + CommandPalette.languageName(palette.target) }
            else { palette.action?.title ?? "AI Commands" }
        }
    }

    var body: some View {
        let rows = palette.rows
        VStack(spacing: 12) {
            header
            switch palette.stage {
            case .review: review
            case .working: progress
            case .translationOptions:
                VStack(spacing: 16) {
                    Image(systemName: "globe").font(.largeTitle).foregroundStyle(Color.mintLight)
                    Text("Choose how to translate").font(.title3.bold())
                    Text("Use Apple Intelligence now, or download language files for Apple Translate. Both process your text on this Mac.")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 370)
                    HStack(spacing: 14) {
                        Button("Download Languages…") { palette.requestLanguages() }
                        Button("Use Apple Intelligence  ↩") { palette.choose(0) }.buttonStyle(PrimaryButton())
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            case .translating(let id):
                if #available(macOS 15, *) {
                    progress.translationTask(target: Locale.Language(identifier: palette.target)) { session in
                        await palette.translate(using: session, id: id)
                    }.id(id)
                }
            case .commands, .languages, .matches:
                if palette.stage != .matches { input }
                choices(rows)
            }
            Divider()
            footer(hasChoices: rows.count > 0)
        }
        .padding(.horizontal, 19).padding(.top, 17).padding(.bottom, 14)
        .onChange(of: palette.stage, initial: true) { _, stage in
            hover = nil
            focused = stage == .commands || stage == .languages
        }
    }

    private var header: some View {
        HStack(spacing: 11) {
            if palette.stage == .commands {
                Image(systemName: "sparkles").font(.system(size: 20, weight: .medium))
                    .foregroundStyle(LinearGradient(colors: [.white, .lavender], startPoint: .top, endPoint: .bottom))
                    .frame(width: 38, height: 38)
                    .background(Color.lavender.opacity(0.14), in: RoundedRectangle(cornerRadius: 11))
            } else {
                ToolButton(icon: "chevron.left", hint: "Back  Esc") { palette.back() }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 17, weight: .semibold, design: .rounded)).lineLimit(1).help(title)
                HStack(spacing: 5) {
                    if let clip = palette.clips.first, palette.clips.count == 1 {
                        Image(systemName: clip.kind.symbol).foregroundStyle(clip.kind.tint)
                        Text(clip.kind == .files ? "File names only" : clip.kind.rawValue)
                        Text("·")
                        Text(clip.summary.isEmpty ? clip.detail : clip.summary).lineLimit(1).truncationMode(.tail)
                    } else {
                        Text("\(palette.clips.count) clips in shelf order")
                        if palette.clips.contains(where: { $0.kind == .files }) { Text("· File names only") }
                    }
                }.font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            if palette.stage == .review, let text = palette.instructionToSave { star(text) }
            ToolButton(icon: "xmark", hint: "Close commands") { palette.deck.controller?.closeDetail() }
        }.frame(height: 41)
    }

    private var input: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(palette.stage == .commands ? "Search commands or write an instruction…" : "Search languages",
                      text: $palette.query)
                .font(.system(size: 15)).textFieldStyle(.plain).focused($focused)
                .autocorrectionDisabled()
            if !palette.query.isEmpty {
                if let text = palette.instructionToSave { star(text) }
                ToolButton(icon: "xmark.circle.fill", hint: "Clear") { palette.query = ""; focused = true }
            }
        }
        .padding(.horizontal, 13).frame(height: 45)
        .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(focused ? Color.lavender.opacity(0.85) : .white.opacity(0.15)))
        .contentShape(Rectangle()).onTapGesture { focused = true }
    }

    private func star(_ text: String) -> some View {
        let saved = palette.saved.contains(text)
        return ToolButton(icon: saved ? "star.fill" : "star",
                          hint: saved ? "Remove saved instruction" : "Save instruction on this Mac  ⌘S",
                          color: saved ? Kind.files.tint : .lavender) { palette.toggleSaved(text) }
    }

    private func choices(_ rows: CommandPalette.Rows) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(0..<rows.count, id: \.self) { i in
                        HStack(spacing: 6) {
                            Button { palette.choose(i) } label: {
                                HStack(spacing: 11) {
                                    switch rows {
                                    case .commands(let commands): commandLabel(commands[i])
                                    case .languages(let languages):
                                        symbol("globe", .mintLight)
                                        Text(CommandPalette.languageName(languages[i]))
                                    case .matches(let matches): matchLabel(matches[i])
                                    case .none: EmptyView()
                                    }
                                    Spacer(minLength: 4)
                                    if palette.index == i {
                                        Image(systemName: "return").foregroundStyle(Color.lavender)
                                    }
                                }
                                .contentShape(Rectangle()).frame(height: 39)
                            }.buttonStyle(.plain)
                            if case .commands(let commands) = rows, case .custom(let text) = commands[i], palette.query.isEmpty {
                                star(text)
                            }
                        }
                        .font(.system(size: 14, weight: .medium)).lineLimit(1)
                        .padding(.horizontal, 10)
                        .background(Color.lavender.opacity(palette.index == i ? 0.17 : hover == i ? 0.07 : 0),
                                    in: RoundedRectangle(cornerRadius: 10))
                        .onHover { hover = $0 ? i : nil }
                        .accessibilityAddTraits(palette.index == i ? .isSelected : [])
                        .id(i)
                    }
                }
            }
            .overlay {
                if rows.count == 0 {
                    if palette.stage == .languages && palette.languages.isEmpty { ProgressView().controlSize(.small) }
                    else { Text(palette.stage == .matches ? "No similar clips found." : "No matching languages.").foregroundStyle(.secondary) }
                }
            }
            .onChange(of: palette.index) { _, i in proxy.scrollTo(i) }
            .onChange(of: palette.query) { _, _ in proxy.scrollTo(0, anchor: .top) }
            .onChange(of: palette.stage) { _, _ in proxy.scrollTo(0, anchor: .top) }
        }
    }

    private func symbol(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).font(.system(size: 14, weight: .medium)).foregroundStyle(color)
            .frame(width: 28, height: 28).background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
    }

    @ViewBuilder private func commandLabel(_ command: ClipCommand) -> some View {
        let issue = palette.issue(for: command)
        let color: Color = switch command {
        case .describe, .recognize: Kind.image.tint
        case .improve, .combine: Kind.text.tint
        case .translate, .tasks: .mintLight
        case .fileNames: Kind.files.tint
        case .rgb, .similar: Kind.color.tint
        default: .lavender
        }
        symbol(command.icon, color)
        if case .custom(let text) = command {
            if !palette.saved.contains(text) { Text("Ask").foregroundStyle(Color.lavender) }
            Text(text).help(text)
        } else {
            Text(command.title).foregroundStyle(.white.opacity(issue == nil ? 0.95 : 0.48))
        }
        if let issue { Image(systemName: "info.circle").foregroundStyle(.secondary).help(issue) }
    }

    @ViewBuilder private func matchLabel(_ clip: Clip) -> some View {
        if clip.kind == .image, let image = palette.deck.thumbnail(for: clip) {
            Image(nsImage: image).resizable().scaledToFit().frame(width: 48, height: 35)
        } else {
            symbol(clip.kind.symbol, clip.kind.tint)
        }
        Text(clip.summary.isEmpty ? clip.detail : clip.summary)
        Text(clip.origin.name).font(.caption).foregroundStyle(.secondary)
    }

    private var progress: some View {
        let status = switch palette.action {
        case .recognize: "Reading text in the image…"
        case .describe: "Writing an image description…"
        case .summarize: "Summarizing…"
        default: "Working on this Mac…"
        }
        return VStack(spacing: 16) {
            ProgressView().controlSize(.regular)
            Text(status).foregroundStyle(.secondary)
            Button("Cancel") { palette.back() }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var review: some View {
        TextEditor(text: $palette.result).scrollContentBackground(.hidden)
            .font(.system(size: 15, design: palette.action == .json ? .monospaced : .default))
            .lineSpacing(4).padding(12).accessibilityLabel("Editable result")
            .background(.black.opacity(0.19), in: RoundedRectangle(cornerRadius: 12))
    }

    private func footer(hasChoices: Bool) -> some View {
        HStack(spacing: 8) {
            if palette.stage == .review {
                Text(palette.error ?? "Review and edit before sharing.").foregroundStyle(.secondary)
                Spacer()
                if palette.deck.pasteOnReturn {
                    Button("Copy") { palette.deliver(copyOnly: true) }.disabled(!palette.canDeliver).help("Copy  ⌘C")
                }
                Button { palette.deliver(copyOnly: false) } label: {
                    HStack { Text(palette.deck.actionTitle); Text("⌘↩").opacity(0.7) }
                }.buttonStyle(PrimaryButton()).disabled(!palette.canDeliver)
            } else if let error = palette.error {
                Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                Text(error).lineLimit(2).help(error)
                Spacer(minLength: 0)
            } else {
                Image(systemName: "lock.fill").foregroundStyle(Color.mintLight)
                if palette.stage == .commands, let issue = palette.modelIssue {
                    Text(issue).lineLimit(2).help(issue)
                } else if palette.stage == .matches && palette.clips.first?.kind == .image {
                    Text("Closest of the 50 most recent other images")
                } else {
                    Text("Processed on this Mac")
                }
                Spacer()
                if hasChoices {
                    KeyCap("↑"); KeyCap("↓")
                    Text("Navigate")
                    KeyCap("↩").padding(.leading, 6)
                    Text(palette.stage == .matches ? "Show on shelf" : "Run")
                }
            }
        }.font(.system(size: 12)).foregroundStyle(.secondary).frame(height: 32)
    }
}
