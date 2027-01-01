import Foundation
import CryptoKit
import ImageIO

struct Origin: Equatable {
    var name: String
    var bundleID: String

    static let local = Origin(name: "Clipdeck", bundleID: "app.clipdeck.mac")
    static let unknown = Origin(name: "Clipboard", bundleID: "")
}

enum Kind: String, CaseIterable, Identifiable {
    case text = "Text", link = "Link", image = "Image", files = "Files", color = "Color", code = "Code"
    var id: Self { self }
    var isEditable: Bool { self != .files && self != .image }

    var openTitle: String? {
        switch self {
        case .link: "Open Link"
        case .files: "Show in Finder"
        default: nil
        }
    }

    var symbol: String {
        switch self {
        case .text: "text.alignleft"
        case .link: "link"
        case .image: "photo"
        case .files: "doc.on.doc"
        case .color: "paintpalette"
        case .code: "chevron.left.forwardslash.chevron.right"
        }
    }

    static func classify(_ text: String) -> Kind {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if [4, 7].contains(value.utf8.count), value.first == "#",
           value.dropFirst().allSatisfy(\.isHexDigit) { return .color }
        if value.utf8.count < 16_384, !value.contains(where: \.isWhitespace),
           let url = URL(string: value), let scheme = url.scheme?.lowercased(),
           ["http", "https"].contains(scheme), url.host?.isEmpty == false { return .link }
        let sample = String(value.prefix(1200))
        if sample.range(of: #"(?m)^(?:\s*(?:func|struct|import|class|def|const|let|var|function|async|export|return|SELECT|git|npm|curl|sudo|brew)\s+|#!\/|\s*<\w+[^>]*>)|=>|\{\s*"[^"]+"\s*:"#, options: .regularExpression) != nil
            || (sample.contains("\n") && sample.contains("{") && sample.contains("}")) {
            return .code
        }
        return .text
    }
}

struct Payload: Codable, Equatable {
    var text: String = ""
    var files: [URL] = []
    // Only the original image or supplementary text representations are kept here.
    var formats: [String: Data] = [:]

    static let imageTypes = ["public.png", "public.jpeg", "public.tiff", "com.compuserve.gif", "public.heic"]
    static let maxBytes = 32 * 1024 * 1024

    var imageRepresentation: (type: String, data: Data)? {
        for type in Self.imageTypes {
            if let data = formats[type] { return (type, data) }
        }
        return nil
    }

    var imageData: Data? { imageRepresentation?.data }

    static func thumbnail(_ data: Data, pixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
            kCGImageSourceCreateThumbnailWithTransform: true
        ] as CFDictionary)
    }

    var kind: Kind {
        if !files.isEmpty { return .files }
        if imageData != nil { return .image }
        return Kind.classify(text)
    }

    var plain: String {
        files.isEmpty ? text : files.map(\.path).joined(separator: "\n")
    }

    var detail: String {
        if !files.isEmpty { return files.count == 1 ? "1 file" : "\(files.count) files" }
        if let data = imageData {
            if let source = CGImageSourceCreateWithData(data as CFData, nil),
               let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
               let width = props[kCGImagePropertyPixelWidth as String] as? Int,
               let height = props[kCGImagePropertyPixelHeight as String] as? Int {
                return "\(width) × \(height)"
            }
            return ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
        }
        let count = text.count
        return count == 1 ? "1 character" : "\(count.formatted()) characters"
    }

    // The same text copied with different formatting should promote the existing card.
    var digest: Data {
        var hash = SHA256()
        if !files.isEmpty {
            hash.update(data: Data("files\0".utf8))
            for url in files { hash.update(data: Data((url.absoluteString + "\0").utf8)) }
        } else if let data = imageData {
            hash.update(data: Data("image\0".utf8))
            hash.update(data: data)
        } else {
            hash.update(data: Data("text\0".utf8))
            hash.update(data: Data(text.utf8))
        }
        return Data(hash.finalize())
    }
}

struct Clip: Identifiable, Equatable {
    let id: String
    let kind: Kind
    let summary: String
    let detail: String
    let date: Date
    let origin: Origin
    let pinned: Bool
    let boardID: String?
}

struct Board: Identifiable, Equatable {
    let id: String
    let name: String
    let color: Int
}

enum CollectionFilter: Hashable {
    case history, pinned, board(String)

    func includes(_ clip: Clip) -> Bool {
        switch self {
        case .history: true
        case .pinned: clip.pinned
        case .board(let id): clip.boardID == id
        }
    }
}

struct Retention {
    var count = 500
    var days = 0
    var bytes = 512 * 1024 * 1024
}

extension String {
    var searchKey: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }
}
