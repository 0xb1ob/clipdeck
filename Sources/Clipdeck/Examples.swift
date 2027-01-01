import SwiftUI

/// Demo mode and tests populate isolated histories so sample clips stay out of the user's database.
enum Examples {
    @MainActor static func populate(_ history: History) throws {
        let design = try history.saveBoard("Design", color: 1)
        let work = try history.saveBoard("Work", color: 2)
        let now = Date()
        func add(_ payload: Payload, _ name: String, _ bundle: String, _ minutes: Int, _ board: String? = nil) throws {
            try history.save(payload, from: Origin(name: name, bundleID: bundle),
                             at: now.addingTimeInterval(-Double(minutes) * 60), pinTo: board)
        }
        try add(Payload(text: "A few ideas for the next release\n\n• Refine the app icon\n• Try the new color palette\n• Share a build on Friday"),
                "Notes", "com.apple.Notes", 0)
        if let cg = ImageRenderer(content: Landscape().frame(width: 800, height: 500)).cgImage,
           let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) {
            try add(Payload(formats: ["public.png": png]), "Preview", "com.apple.Preview", 3, design)
        }
        try add(Payload(text: "https://developer.apple.com/design/human-interface-guidelines"),
                "Safari", "com.apple.Safari", 9)
        try add(Payload(text: "func greet(_ name: String) {\n    let hello = \"Hello, \"\n    print(hello + name)\n}\n\ngreet(\"World\")"),
                "Xcode", "com.apple.dt.Xcode", 14, work)
        try add(Payload(text: "#7254E8"), "Digital Color Meter", "com.apple.DigitalColorMeter", 24)
        try add(Payload(files: [URL(fileURLWithPath: "/Users/Shared/Design review.pdf")]), "Finder", "com.apple.finder", 73)
        try add(Payload(text: "Do you have time for coffee tomorrow?"), "Messages", "com.apple.MobileSMS", 129)
        try add(Payload(text: "https://swift.org/"), "Safari", "com.apple.Safari", 135, work)
    }
}

struct Landscape: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 800, y: size.height / 500)
            let sky = Gradient(colors: [Color(rgb: 0x7479C5), Color(rgb: 0xF59899), Color(rgb: 0xFFCD88)])
            context.fill(Path(CGRect(x: 0, y: 0, width: 800, height: 500)),
                         with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: 340)))
            context.fill(Path(ellipseIn: CGRect(x: 476, y: 110, width: 144, height: 144)),
                         with: .color(Color(rgb: 0xFFF0B7)))
            func ridge(_ points: [Int], _ color: Int) {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: 500))
                for (index, y) in points.enumerated() {
                    path.addLine(to: CGPoint(x: CGFloat(index) * 800 / CGFloat(points.count - 1), y: CGFloat(y)))
                }
                path.addLine(to: CGPoint(x: 800, y: 500))
                path.closeSubpath()
                context.fill(path, with: .color(Color(rgb: color)))
            }
            ridge([262,224,256,247,201,224,169,196,250,262,238,215,247,221,203,205,192], 0xC97E94)
            ridge([201,187,160,198,219,242,266,238,262,294,307,295,310,273,248,261,222], 0x925F8B)
            ridge([336,315,299,271,253,261,280,312,296,309,320,302,276,247,215,204,166], 0x5C4C81)
            ridge([262,280,319,332,342,353,341,360,372,392,379,387,373,330,319,285,267], 0x3C3764)
            ridge([359,340,368,380,381,410,435,430,412,414,395,370,369,349,318,308,296], 0x252840)
        }
    }
}
