import SwiftUI
import UniformTypeIdentifiers

extension Color {
    init(rgb: Int) {
        self.init(.sRGB, red: Double((rgb >> 16) & 255) / 255,
                  green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }

    static let lavender = Color(rgb: 0xC4B7FF)
    static let ink = Color(rgb: 0x1C1C26)
    static let shell = Color(rgb: 0x19191F)
    static let mintLight = Color(rgb: 0x75E5B6)
    static let boardColors = [0xB6A0FF, 0xFF9578, 0x77DDB1, 0x82BCFF, 0xFFD172, 0xF59BC5].map { Color(rgb: $0) }

    static func board(_ index: Int) -> Color { boardColors[index % boardColors.count] }
}

extension Kind {
    var tint: Color {
        switch self {
        case .text: Color(rgb: 0xACD3FF)
        case .link: Color(rgb: 0x94E6C8)
        case .image: Color(rgb: 0xFFB199)
        case .color: Color(rgb: 0xF6B1D8)
        case .code: Color(rgb: 0xC7B8FF)
        case .files: Color(rgb: 0xFFDA87)
        }
    }
}

struct Mark: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4).fill(Color(rgb: 0x7860E6))
                .frame(width: 18, height: 22).rotationEffect(.degrees(-20)).offset(x: -4, y: -1)
            RoundedRectangle(cornerRadius: 4).fill(Color(rgb: 0xAB97FF))
                .frame(width: 18, height: 22).rotationEffect(.degrees(-3)).offset(x: 0, y: -2)
            RoundedRectangle(cornerRadius: 4)
                .fill(LinearGradient(colors: [.white, .lavender], startPoint: .top, endPoint: .bottom))
                .frame(width: 17, height: 21).overlay {
                    VStack(alignment: .leading, spacing: 3) {
                        Capsule().frame(width: 10, height: 2)
                        Capsule().frame(width: 7, height: 2)
                    }.foregroundStyle(Color(rgb: 0x6B54C2)).offset(y: -2)
                }
                .rotationEffect(.degrees(14)).offset(x: 5, y: 2)
        }.frame(width: 30, height: 30).accessibilityHidden(true)
    }
}

struct KeyCap: View {
    let key: String
    let dark: Bool
    init(_ key: String, dark: Bool = true) { self.key = key; self.dark = dark }

    var body: some View {
        Text(key)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(dark ? .white.opacity(0.84) : .ink.opacity(0.70))
            .padding(.horizontal, 5).frame(minWidth: 19, minHeight: 18)
            .background((dark ? Color.white : .ink).opacity(0.075), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder((dark ? Color.white : .ink).opacity(0.09)))
    }
}

struct ToolButton: View {
    let icon: String
    let hint: String
    var color = Color.white.opacity(0.78)
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium))
                .foregroundStyle(color).frame(width: 30, height: 30)
                .background(.white.opacity(hover ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }.help(hint).accessibilityLabel(hint)
    }
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color(rgb: 0x271F42)).padding(.horizontal, 15).frame(height: 31)
            .background(Color.lavender.opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.35),
                        in: RoundedRectangle(cornerRadius: 9))
    }
}

struct Backdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.appearance = NSAppearance(named: .darkAqua)
        return effect
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct SourceBadge: View {
    let origin: Origin
    private static let icons = NSCache<NSString, NSImage>()

    private var icon: NSImage? {
        if origin.bundleID.isEmpty { return nil }
        if origin == .local { return NSApp.applicationIconImage }
        if let cached = Self.icons.object(forKey: origin.bundleID as NSString) { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: origin.bundleID) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        Self.icons.setObject(image, forKey: origin.bundleID as NSString)
        return image
    }

    var body: some View {
        HStack(spacing: 5) {
            if let icon { Image(nsImage: icon).resizable().frame(width: 17, height: 17) }
            else { Image(systemName: "app.dashed").frame(width: 17) }
            Text(origin.name).lineLimit(1).truncationMode(.tail)
        }.font(.system(size: 11.5, weight: .medium))
    }
}

struct Swatch {
    let hex: String
    let color: Color
    let ink: Color
    let rgb: String
    init(_ value: String) {
        let raw = value.trimmingCharacters(in: .whitespacesAndNewlines).dropFirst().uppercased()
        let full = raw.count == 3 ? raw.map { String(repeating: $0, count: 2) }.joined() : raw
        let n = Int(full, radix: 16) ?? 0
        let r = n >> 16, g = (n >> 8) & 255, b = n & 255
        color = Color(rgb: n)
        ink = (r * 299 + g * 587 + b * 114) > 148_000 ? .ink : .white
        rgb = "rgb(\(r), \(g), \(b))"
        hex = "#" + full
    }
}

struct ClipBody: View {
    let clip: Clip
    let deck: Deck
    @State private var thumbnail: NSImage?

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                switch clip.kind {
                case .text:
                    let short = clip.summary.count < 54
                    Text(clip.summary.trimmingCharacters(in: .whitespacesAndNewlines))
                        .font(.system(size: short ? 18 : 14.5, weight: short ? .medium : .regular))
                        .lineSpacing(3).lineLimit(5).padding(.horizontal, 15).padding(.vertical, 12)
                case .link:
                    let value = clip.summary.trimmingCharacters(in: .whitespacesAndNewlines)
                    let host = URL(string: value)?.host ?? "Link"
                    ZStack(alignment: .leading) {
                        LinearGradient(colors: [Color(rgb: 0xF4FFFA), Color(rgb: 0xD4F3E8)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                        Image(systemName: "globe").font(.system(size: 124, weight: .ultraLight))
                            .foregroundStyle(Color(rgb: 0x198265).opacity(0.10))
                            .rotationEffect(.degrees(18)).offset(x: geo.size.width - 88, y: 17)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(host.hasPrefix("www.") ? String(host.dropFirst(4)) : host)
                                .font(.system(size: 19, weight: .semibold)).lineLimit(1)
                            Text(value).font(.system(size: 12)).lineSpacing(2)
                                .lineLimit(3).foregroundStyle(Color.ink.opacity(0.68))
                        }.padding(15)
                    }
                case .image:
                    if let thumbnail {
                        Image(nsImage: thumbnail).resizable().scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                    } else {
                        Image(systemName: "photo").font(.title)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .task(id: clip.id) { thumbnail = deck.thumbnail(for: clip) }
                    }
                case .files:
                    let name = String(clip.summary.split(separator: "\n").first ?? "")
                    let type = UTType(filenameExtension: (name as NSString).pathExtension) ?? .data
                    VStack(spacing: 5) {
                        Image(nsImage: NSWorkspace.shared.icon(for: type)).resizable().frame(width: 54, height: 54)
                        Text(name).lineLimit(1).truncationMode(.middle).font(.system(size: 13, weight: .medium))
                        if clip.detail != "1 file" { Text(clip.detail).font(.caption).opacity(0.65) }
                    }.padding(.horizontal, 12).frame(width: geo.size.width, height: geo.size.height)
                case .color:
                    let swatch = Swatch(clip.summary)
                    swatch.color.overlay {
                        VStack(spacing: 5) {
                            Text(swatch.hex).font(.system(size: 25, weight: .semibold, design: .rounded))
                            Text(swatch.rgb).font(.system(size: 12, design: .monospaced)).opacity(0.85)
                        }.foregroundStyle(swatch.ink)
                    }
                case .code:
                    Color(rgb: 0x252435).overlay(alignment: .topLeading) {
                        Text(highlight(clip.summary)).font(.system(size: 12.5, design: .monospaced))
                            .lineSpacing(3).lineLimit(6).foregroundStyle(Color(rgb: 0xF1EDFF))
                            .padding(.horizontal, 14).padding(.vertical, 12)
                    }
                }
            }.frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading).clipped()
        }
    }

    private func highlight(_ code: String) -> AttributedString {
        var result = AttributedString(code.prefix(500))
        let pattern = #""[^"\n]*"|'[^'\n]*'|\b(func|let|var|return|const|import|from|async|await|export|if|in|def|class|struct|true|false|null|function|git|npm|brew)\b"#
        let original = String(result.characters)
        guard let re = try? NSRegularExpression(pattern: pattern) else { return result }
        for match in re.matches(in: original, range: NSRange(original.startIndex..., in: original)) {
            guard let range = Range(match.range, in: original),
                  let attrRange = Range(range, in: result) else { continue }
            result[attrRange].foregroundColor = match.range(at: 1).location == NSNotFound ? .mintLight : .lavender
        }
        return result
    }
}
