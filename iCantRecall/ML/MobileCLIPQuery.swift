import CoreML
import Foundation

// Paired with the S0 image encoder from apple/coreml-mobileclip (3e0a7bfb).
actor MobileCLIPQuery {
    static let shared = MobileCLIPQuery()
    private lazy var resources = Result {
        guard let url = Bundle.main.url(forResource: "MobileCLIPText", withExtension: "mlmodelc"),
              let merges = Bundle.main.url(forResource: "CLIPMerges", withExtension: "txt") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let config = MLModelConfiguration()
        config.computeUnits = .cpuAndNeuralEngine
        return try (MLModel(contentsOf: url, configuration: config), CLIPTokenizer(merges))
    }

    func vector(for query: String) throws -> Data {
        try Task.checkCancellation()
        let (model, tokenizer) = try resources.get()
        try Task.checkCancellation()
        let ids = try tokenizer.tokens(query)
        let input = MLMultiArray(MLShapedArray(scalars: ids, shape: [1, 77]))
        let features = try MLDictionaryFeatureProvider(dictionary: ["text": input])
        let output = try model.prediction(from: features)
        guard let array = output.featureValue(for: "final_emb_1")?.multiArrayValue, array.count == 512 else {
            throw CocoaError(.coderInvalidValue)
        }
        let values = MLShapedArray<Float>(array).scalars
        return values.withUnsafeBytes { Data($0) }
    }
}

// OpenAI CLIP byte pair encoding. CLIPMerges contains the first 48,894
// merge rules from clip/bpe_simple_vocab_16e6.txt.gz, in priority order.
nonisolated struct CLIPTokenizer {
    private let symbols: [String]
    private let vocabulary: [String: Int32]
    private let ranks: [String: Int]
    private let pattern = try! NSRegularExpression(pattern: #"'s|'t|'re|'ve|'m|'ll|'d|\p{L}+|\p{N}|[^\s\p{L}\p{N}]+"#)

    init(_ merges: URL) throws {
        let bytes = Array(33...126) + Array(161...172) + Array(174...255)
        let missing = (0...255).filter { !bytes.contains($0) }
        var table = (0...255).map { String(UnicodeScalar($0)!) }
        for (offset, byte) in missing.enumerated() {
            table[byte] = String(UnicodeScalar(256 + offset)!)
        }
        symbols = table
        let alphabet = (bytes + missing).map { table[$0] }
        let rules = try String(contentsOf: merges, encoding: .utf8).split(separator: "\n").map(String.init)
        guard rules.count == 48894 else { throw CocoaError(.fileReadCorruptFile) }
        ranks = Dictionary(uniqueKeysWithValues: rules.enumerated().map { ($1, $0) })
        let words = alphabet + alphabet.map { $0 + "</w>" } + rules.map { $0.replacingOccurrences(of: " ", with: "") }
        vocabulary = Dictionary(uniqueKeysWithValues: words.enumerated().map { ($1, Int32($0)) })
    }

    func tokens(_ query: String) throws -> [Int32] {
        let text = query.precomposedStringWithCanonicalMapping.lowercased()
        var ids: [Int32] = [49406]
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            try Task.checkCancellation()
            guard let range = Range(match.range, in: text) else { continue }
            var parts = text[range].utf8.prefix(512).map { symbols[Int($0)] }
            parts[parts.count - 1] += "</w>"
            while parts.count > 1 {
                let pairs = zip(parts, parts.dropFirst()).map { $0 + " " + $1 }
                guard let best = pairs.compactMap({ ranks[$0] }).min() else { break }
                var merged = [String]()
                var i = 0
                while i < parts.count {
                    if i < pairs.count, ranks[pairs[i]] == best {
                        merged.append(parts[i] + parts[i + 1])
                        i += 2
                    } else {
                        merged.append(parts[i])
                        i += 1
                    }
                }
                parts = merged
            }
            for part in parts {
                guard let id = vocabulary[part] else { throw CocoaError(.fileReadCorruptFile) }
                ids.append(id)
                if ids.count == 76 { break }
            }
            if ids.count == 76 { break }
        }
        ids.append(49407)
        return ids + Array(repeating: 0, count: 77 - ids.count)
    }
}
