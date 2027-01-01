import SwiftUI

struct Shelf: View {
    @ObservedObject var deck: Deck
    @FocusState private var editing: Bool
    @State private var hoveringFilter = false

    var body: some View {
        GeometryReader { size in
            let width = size.size.width
            VStack(spacing: 0) {
                header(width)
                    .frame(height: 62)
                    .padding(.horizontal, 20)
                if deck.clips.isEmpty {
                    empty.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    cards(width: width, height: size.size.height - 119)
                }
                footer(width).frame(height: 57).padding(.horizontal, 21)
            }
        }
        .background { ZStack { Backdrop(); Color.shell.opacity(0.77) } }
        .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous).strokeBorder(.white.opacity(0.18)))
        .preferredColorScheme(.dark).tint(.lavender)
        .onChange(of: deck.searchFocused) { _, value in editing = value }
        .onChange(of: editing) { _, value in
            deck.searchFocused = value
            if value { deck.controller?.searchDidFocus() }
        }
    }

    private func header(_ width: CGFloat) -> some View {
        HStack(spacing: 12) {
            if width > 840 {
                HStack(spacing: 7) {
                    Mark()
                    Text("Clipdeck").font(.system(size: 18, weight: .semibold, design: .rounded))
                }
                Divider().frame(height: 20).padding(.horizontal, 4)
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        tab("History", icon: "clock.arrow.circlepath", filter: .history)
                        tab("Pinned", icon: "pin.fill", filter: .pinned)
                        ForEach(deck.boards) { board in
                            tab(board.name, color: .board(board.color), filter: .board(board.id))
                                .contextMenu {
                                    Button("Edit Pinboard…") { deck.controller?.present(.board(board, [])) }
                                    Button("Delete Pinboard…", role: .destructive) { deck.controller?.removeBoard(board) }
                                }
                        }
                        ToolButton(icon: "plus", hint: "New pinboard  ⇧⌘N") { deck.controller?.present(.board(nil, [])) }
                    }.padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
                .onChange(of: deck.collection) { _, new in withAnimation { proxy.scrollTo(new) } }
            }
            .frame(maxWidth: .infinity)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search clips", text: $deck.query)
                    .textFieldStyle(.plain).focused($editing).font(.system(size: 13))
                    .onSubmit { editing = false }
                if !deck.query.isEmpty {
                    Button { deck.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("Clear search")
                } else if !editing && width > 890 { KeyCap("⌘F") }
            }
            .padding(.horizontal, 10).frame(width: min(280, width * 0.21), height: 32)
            .background(.black.opacity(0.19), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(editing ? Color.lavender : .white.opacity(0.13)))
            .contentShape(Rectangle()).onTapGesture { editing = true }

            HStack(spacing: 5) {
                Menu {
                    Picker("Content type", selection: $deck.kind) {
                        Text("All Types").tag(nil as Kind?)
                        ForEach(Kind.allCases) { kind in
                            Label(kind.rawValue, systemImage: kind.symbol).tag(Optional(kind))
                        }
                    }.pickerStyle(.inline)
                } label: {
                    Image(systemName: deck.kind?.symbol ?? "line.3.horizontal.decrease.circle")
                        .font(.system(size: 17)).foregroundStyle(deck.kind?.tint ?? .white.opacity(0.78))
                        .frame(width: 30, height: 30)
                        .background(.white.opacity(hoveringFilter || deck.kind != nil ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 8))
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .onHover { hoveringFilter = $0 }.help("Filter by type")
                ToolButton(icon: "square.and.pencil", hint: "New text clip  ⌘N") { deck.edit(nil) }
                ToolButton(icon: "gearshape", hint: "Settings  ⌘,") { deck.controller?.present(.settings) }
            }
        }
    }

    private func tab(_ name: String, icon: String? = nil, color: Color? = nil, filter: CollectionFilter) -> some View {
        let active = deck.collection == filter
        return Button { deck.show(filter) } label: {
            HStack(spacing: 7) {
                if let icon { Image(systemName: icon).font(.system(size: 12, weight: .medium)) }
                if let color { Circle().fill(color).frame(width: 8, height: 8) }
                Text(name).lineLimit(1).font(.system(size: 13, weight: .medium))
            }.foregroundStyle(active ? Color.lavender : .white.opacity(0.78))
                .padding(.horizontal, 12).frame(height: 31)
                .background(active ? Color.lavender.opacity(0.15) : .clear, in: Capsule())
                .contentShape(Capsule())
        }.buttonStyle(.plain).modifier(BoardDrop(deck: deck, filter: filter)).id(filter)
    }

    private func cards(width: CGFloat, height: CGFloat) -> some View {
        let count = max(2, Int((width - 30) / 252))
        let cardWidth = min(286, (width - 30) / CGFloat(count) - 14)
        return ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 4) {
                    ForEach(Array(deck.clips.enumerated()), id: \.element.id) { index, clip in
                        Card(deck: deck, clip: clip, number: index + 1)
                            .frame(width: cardWidth, height: height - 10)
                            .padding(5).id(clip.id)
                    }
                }.padding(.horizontal, 17)
            }
            .scrollIndicators(.hidden)
            .onChange(of: deck.focus) { _, new in
                if let new {
                    withAnimation(.easeOut(duration: 0.14)) { proxy.scrollTo(new) }
                }
            }
        }.frame(height: height)
    }

    private var empty: some View {
        let filtering = !deck.query.isEmpty || deck.kind != nil
        let history = deck.collection == .history
        let title = filtering ? "No matching clips" : history ?
            (deck.paused ? "Recording is paused" : "Ready for your first copy") :
            (deck.activeBoard == nil ? "No pinned clips yet" : "This pinboard is empty")
        let hint = history ? "Copy some text, a link, an image, or a file with ⌘C. Open Clipdeck again with " +
            (deck.shortcut == .disabled || deck.shortcutUnavailable ? "the menu bar icon." : deck.shortcut.rawValue + ".") :
            (deck.activeBoard == nil ? "Click the pin on a card to keep it here." : "Drag a card here from History or right-click it and choose Move to Pinboard.")
        return VStack(spacing: 11) {
            Image(systemName: filtering ? "magnifyingglass" : history ? "square.stack.3d.up" : "pin")
                .font(.system(size: 30, weight: .light)).foregroundStyle(Color.lavender)
            Text(title).font(.system(size: 18, weight: .semibold))
            if filtering {
                Button("Clear search and filters") { deck.clearFilters() }.buttonStyle(.link)
            } else if deck.paused && history {
                Button("Resume Recording") { deck.paused = false }.buttonStyle(PrimaryButton())
            } else {
                Text(hint).foregroundStyle(.secondary)
                if !history {
                    Button("Go to History") { deck.show() }.buttonStyle(.link)
                }
            }
        }
        .multilineTextAlignment(.center).padding()
    }

    private func hint(_ key: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) { KeyCap(key); Text(title).foregroundStyle(.white.opacity(0.7)) }
        }.buttonStyle(.plain)
    }

    private func footer(_ width: CGFloat) -> some View {
        HStack(spacing: 15) {
            Button { deck.paused.toggle() } label: {
                HStack(spacing: 7) {
                    Image(systemName: deck.paused ? "play.circle.fill" : "pause.circle")
                        .font(.system(size: 15)).foregroundStyle(deck.paused ? .orange : Color.mintLight)
                    Text(deck.paused ? "Paused" : deck.demo ? "Demo" : "\(deck.clips.count) " + (deck.clips.count == 1 ? "clip" : "clips"))
                        .monospacedDigit()
                }
            }.buttonStyle(.plain).help(deck.paused ? "Resume recording  ⌘T" : "Pause recording  ⌘T")
            if let message = deck.message {
                Text(message).lineLimit(2).foregroundStyle(Color.lavender).help(message)
            } else if deck.denied || deck.shortcutUnavailable {
                Button(deck.denied ? "Clipboard access denied · Settings" : "Shortcut unavailable · Settings") {
                    deck.controller?.present(.settings)
                }.buttonStyle(.link).foregroundStyle(.orange)
            } else if deck.selection.count > 1 {
                Text("\(deck.selection.count) selected").foregroundStyle(Color.lavender)
            } else if let filter = deck.kind {
                Button { deck.kind = nil } label: {
                    Label(filter.rawValue, systemImage: "xmark.circle.fill")
                }.buttonStyle(.plain).foregroundStyle(filter.tint)
            } else if let clip = deck.focusedClip, width > 960 {
                Divider().frame(height: 14)
                Text(clip.detail).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let clip = deck.focusedClip {
                if width > 1230 && deck.message == nil {
                    HStack(spacing: 4) { KeyCap("←"); KeyCap("→"); Text("Navigate").foregroundStyle(.secondary) }
                }
                Button { deck.openCommands(deck.selected) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                        if width > 720 { Text("Commands"); KeyCap("⌘K") }
                    }.foregroundStyle(Color.lavender)
                }.buttonStyle(.plain).help("AI Commands  ⌘K").accessibilityLabel("AI Commands")
                if width > 860 {
                    hint("Space", "Preview") { deck.preview(clip) }
                    hint("⌘P", deck.selected.allSatisfy(\.pinned) ? "Unpin" : "Pin") { deck.togglePin(deck.selected) }
                }
                if deck.pasteOnReturn && deck.pasteAccess == .unavailable && width > 740 {
                    Button("Enable paste…") { deck.controller?.openPasteSettings() }.buttonStyle(.link)
                } else if width > 950 {
                    hint("⌘C", "Copy") { deck.deliver(deck.selected, copyOnly: true) }
                }
                Button { deck.deliver(deck.selected) } label: {
                    HStack(spacing: 12) { Text(deck.actionTitle); Image(systemName: "return") }
                }.buttonStyle(PrimaryButton())
            }
        }.font(.system(size: 12)).lineLimit(1)
    }
}

private struct Card: View {
    @ObservedObject var deck: Deck
    let clip: Clip
    let number: Int
    @State private var hovering = false

    private var selected: Bool { deck.selection.contains(clip.id) }
    private var contextClips: [Clip] { selected ? deck.selected : [clip] }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: clip.kind.symbol).font(.system(size: 14, weight: .semibold))
                Text(clip.kind == .files && clip.detail == "1 file" ? "File" : clip.kind.rawValue)
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                TimelineView(.periodic(from: .now, by: 30)) { time in
                    Text(age(time.date)).font(.system(size: 11.5, weight: .medium)).opacity(0.68)
                }.help(clip.date.formatted())
                Button { deck.togglePin([clip]) } label: {
                    Image(systemName: clip.pinned ? "pin.fill" : "pin")
                        .font(.system(size: 13, weight: .medium)).opacity(clip.pinned || hovering ? 1 : 0.5)
                        .frame(width: 22, height: 26).contentShape(Rectangle())
                }.buttonStyle(.plain).help(clip.pinned ? "Unpin" : "Keep in Pinned")
            }.padding(.leading, 14).padding(.trailing, 9).frame(height: 42).background(clip.kind.tint)
            ClipBody(clip: clip, deck: deck)
            HStack {
                SourceBadge(origin: clip.origin).foregroundStyle(Color.ink.opacity(0.76))
                Spacer()
                if let board = deck.boards.first(where: { $0.id == clip.boardID }) {
                    Circle().fill(Color.board(board.color)).frame(width: 8, height: 8).help(board.name)
                }
                if number <= 9 { KeyCap("⌘\(number)", dark: false) }
            }.padding(.horizontal, 12).frame(height: 36)
                .overlay(alignment: .top) { Divider().overlay(Color.ink.opacity(0.08)) }
        }
        .foregroundStyle(Color.ink).background(Color(rgb: 0xFAFAFC))
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 19, style: .continuous).inset(by: -3.5)
                .stroke(selected ? Color.lavender : .white.opacity(hovering ? 0.35 : 0), lineWidth: 2.5)
                .allowsHitTesting(false)
        }
        .contentShape(RoundedRectangle(cornerRadius: 15))
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) {
            deck.deliver(contextClips, plain: NSEvent.modifierFlags.contains(.shift))
        }
        .onTapGesture {
            deck.searchFocused = false
            deck.select(clip.id, modifiers: NSEvent.modifierFlags)
        }
        .onDrag { deck.dragProvider(for: clip) }
        .contextMenu { actions }
    }

    private func age(_ now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(clip.date)))
        switch seconds {
        case 0..<60: return "Now"
        case 60..<3600: return "\(seconds / 60)m"
        case 3600..<86400: return "\(seconds / 3600)h"
        case 86400..<604800: return "\(seconds / 86400)d"
        default: return clip.date.formatted(.dateTime.month(.abbreviated).day())
        }
    }

    @ViewBuilder private var actions: some View {
        let items = contextClips
        let ids = items.map(\.id)
        if deck.pasteOnReturn { Button("Paste") { deck.deliver(items) } }
        Button("Copy") { deck.deliver(items, copyOnly: true) }
        Button("AI Commands…", systemImage: "sparkles") { deck.openCommands(items) }
        if !items.contains(where: { $0.kind == .image }) {
            Button("\(deck.actionTitle) as Plain Text") { deck.deliver(items, plain: true) }
        }
        Divider()
        Button(items.allSatisfy(\.pinned) ? "Unpin" : "Pin") { deck.togglePin(items) }
        Menu("Move to Pinboard") {
            Button("Pinned") { deck.pin(ids) }
            ForEach(deck.boards) { board in
                Button(board.name) { deck.pin(ids, to: board.id) }
            }
            Divider()
            Button("New Pinboard…") { deck.controller?.present(.board(nil, ids)) }
        }
        if items.count == 1 {
            Divider()
            Button("Preview") { deck.preview(clip) }
            if clip.kind.isEditable {
                Button("Edit Text…") { deck.edit(clip) }
            }
            if let title = clip.kind.openTitle {
                Button(title) { deck.controller?.open(clip) }
            }
        }
        Divider()
        Button("Delete", role: .destructive) { deck.controller?.confirmDelete(items) }
    }
}
