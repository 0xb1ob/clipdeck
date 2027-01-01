import NaturalLanguage
import Vision

enum SimilarClips {
    // Compare the existing summaries, never send history to a generative model.
    static func find(_ seed: Clip, in clips: [Clip], history: History) async throws -> [Clip] {
        let others = clips.lazy.filter { $0.id != seed.id }
        if seed.kind == .image {
            // Read one image at a time on the history connection's owning actor.
            let original = try await printForImage(seed, history: history)
            var matches: [(Clip, Float)] = []
            for clip in others.filter({ $0.kind == .image }).prefix(50) {
                try Task.checkCancellation()
                guard let observation = try? await printForImage(clip, history: history) else { continue }
                var distance: Float = 0
                try original.computeDistance(&distance, to: observation)
                matches.append((clip, distance))
            }
            return matches.sorted { $0.1 < $1.1 }.prefix(8).map(\.0)
        }
        let words = tokens(seed.summary)
        let sample = String(seed.summary.prefix(512))
        let embedding = seed.kind == .text
            ? NLLanguageRecognizer.dominantLanguage(for: sample).flatMap { NLEmbedding.sentenceEmbedding(for: $0) }
            : nil
        var matches: [(Clip, Double)] = []
        for clip in others where clip.kind != .image {
            try Task.checkCancellation()
            let other = tokens(clip.summary)
            let shared = words.intersection(other).count
            var score = Double(shared) / Double(max(1, words.union(other).count))
            if let embedding, clip.kind == .text {
                let distance = embedding.distance(between: sample, and: String(clip.summary.prefix(512)))
                score = max(score, 1 - distance)
            }
            if score > 0.15 { matches.append((clip, score)) }
        }
        return matches.sorted { $0.1 > $1.1 }.prefix(8).map(\.0)
    }

    private static func tokens(_ string: String) -> Set<String> {
        Set(string.searchKey.split { !$0.isLetter && !$0.isNumber }.filter { $0.count > 1 }.map(String.init))
    }

    private static func printForImage(_ clip: Clip, history: History) async throws -> VNFeaturePrintObservation {
        let data = try await MainActor.run { try history.payload(for: clip.id).imageData }
        guard let data else { throw HistoryError.missing }
        let image = try LocalCommands.thumbnail(data, pixels: 512)
        let request = VNGenerateImageFeaturePrintRequest()
        try VNImageRequestHandler(cgImage: image).perform([request])
        guard let result = request.results?.first else { throw CommandError("Couldn’t compare this image.") }
        return result
    }
}
