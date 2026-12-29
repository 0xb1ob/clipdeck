import Foundation

/// Version 1 of the local Mikrofon import. Only a binary property list on
/// stdin carries content. No launch argument, URL or notification contains it.
struct DictationImport: Codable, Equatable {
    let id: UUID
    let date: Date
    let text: String

    static let origin = Origin(name: "Mikrofon", bundleID: "local.mikrofon.dictation")
    static let changed = Notification.Name("app.clipdeck.mac.microphone.changed")
    static let maxBytes = 1024 * 1024

    static func allowed(_ settings: UserDefaults) -> Bool {
        settings.bool(forKey: "started") && !settings.bool(forKey: "paused")
            && !(settings.stringArray(forKey: "excluded") ?? []).contains(origin.bundleID)
    }

    static func read(from input: FileHandle) throws -> Self {
        var data = Data()
        while let chunk = try input.read(upToCount: 65536), !chunk.isEmpty {
            guard data.count + chunk.count <= maxBytes else { throw HistoryError.tooLarge }
            data.append(chunk)
        }
        guard data.starts(with: "bplist00".utf8) else { throw HistoryError.invalid }
        let item = try PropertyListDecoder().decode(Self.self, from: data)
        guard !item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              item.date.timeIntervalSinceReferenceDate.isFinite else { throw HistoryError.invalid }
        return item
    }

    static func receive() -> Int32 {
        do {
            let item = try read(from: .standardInput)
            guard allowed(.standard) else { return 2 }
            try History.local().saveDictation(item)
            // The shelf reads its own store again, even if the sender has exited.
            DistributedNotificationCenter.default().postNotificationName(
                changed, object: nil, userInfo: nil, deliverImmediately: true)
            return 0
        } catch {
            // Do not print input, database errors, or any clipboard contents.
            return 1
        }
    }
}
