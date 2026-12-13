import SwiftUI
import UniformTypeIdentifiers

extension Deck {
    static let dragType = UTType(exportedAs: "app.clipdeck.clip-id", conformingTo: .data)

    func dragProvider(for clip: Clip) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: Self.dragType.identifier, visibility: .ownProcess) { done in
            done(Data(clip.id.utf8), nil)
            return nil
        }
        guard let payload = try? history.payload(for: clip.id) else { return provider }
        if payload.files.count == 1, let url = payload.files.first {
            provider.registerObject(url as NSURL, visibility: .all)
            provider.suggestedName = url.lastPathComponent
        } else if let image = payload.imageData, let type = Payload.imageTypes.first(where: { payload.formats[$0] != nil }) {
            provider.registerDataRepresentation(forTypeIdentifier: type, visibility: .all) { done in
                done(image, nil)
                return nil
            }
        } else {
            if clip.kind == .link, let url = URL(string: payload.text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                provider.registerObject(url as NSURL, visibility: .all)
            }
            provider.registerObject(payload.plain as NSString, visibility: .all)
            for type in [UTType.rtf.identifier, UTType.html.identifier] {
                if let data = payload.formats[type] {
                    provider.registerDataRepresentation(forTypeIdentifier: type, visibility: .all) { done in
                        done(data, nil)
                        return nil
                    }
                }
            }
        }
        return provider
    }

    func acceptDrop(_ providers: [NSItemProvider], to collection: CollectionFilter) -> Bool {
        guard let provider = providers.first, collection != .history else { return false }
        provider.loadDataRepresentation(forTypeIdentifier: Self.dragType.identifier) { [weak self] data, _ in
            guard let data, let id = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor in
                guard let self, let clip = self.clips.first(where: { $0.id == id }) else { return }
                switch collection {
                case .history: break
                case .pinned:
                    if !clip.pinned { self.pin([id]) }
                case .board(let boardID): self.pin([id], to: boardID)
                }
            }
        }
        return true
    }
}

struct BoardDrop: ViewModifier {
    let deck: Deck
    let filter: CollectionFilter
    @State private var targeted = false

    @ViewBuilder func body(content: Content) -> some View {
        if filter == .history {
            content
        } else {
            content
                .overlay(Capsule().strokeBorder(Color.lavender.opacity(targeted ? 1 : 0), lineWidth: 1.5))
                .onDrop(of: [Deck.dragType], isTargeted: $targeted) { providers in
                    deck.acceptDrop(providers, to: filter)
                }
        }
    }
}
