import CoreML
import Foundation
import NaturalLanguage

// All stored state is immutable and predictionLock serializes access to MLModel.
nonisolated final class TranscriptEmbedding: @unchecked Sendable {
    static let shared = TranscriptEmbedding()
    private let model: MLModel
    private let vocabulary: [String: Int32]
    private let predictionLock = NSLock()

    private init?() {
        guard let url = Bundle.main.url(forResource: "MiniLM", withExtension: "mlmodelc"),
              let vocab = Bundle.main.url(forResource: "MiniLMVocabulary", withExtension: "txt") else {
            return nil
        }
        do {
            let config = MLModelConfiguration()
            config.computeUnits = .cpuAndNeuralEngine
            model = try MLModel(contentsOf: url, configuration: config)
            let words = try String(contentsOf: vocab, encoding: .utf8).split(separator: "\n")
            vocabulary = Dictionary(uniqueKeysWithValues: words.enumerated().map { (String($1), Int32($0)) })
        } catch {
            print("Could not load MiniLM: \(error)")
            return nil
        }
    }

    // Uncased WordPiece. Keep code identifiers searchable as individual words.
    private func tokens(_ text: String) -> [Int32] {
        let normalized = text.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
        var ids: [Int32] = []
        for word in normalized.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            if let id = vocabulary[String(word)] {
                ids.append(id)
                continue
            }
            guard word.count <= 100 else { continue }
            let initial = ids.count
            var start = word.startIndex
            while start < word.endIndex {
                let prefix = start == word.startIndex ? "" : "##"
                var end = word.endIndex
                while start < end {
                    if let id = vocabulary[prefix + word[start..<end]] {
                        ids.append(id)
                        break
                    }
                    end = word.index(before: end)
                }
                if end == start {
                    ids.removeSubrange(initial...)
                    ids.append(100) // [UNK]
                    break
                }
                start = end
            }
        }
        return ids
    }

    struct Query {
        let vector: Data
        let expandedTerms: String?
    }

    // A short query may name a concept differently from the UI. Only reward a
    // neighbouring word when the other terms also occur in the same capture.
    private func expandedTerms(for text: String) -> String? {
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        guard (2...6).contains(words.count), let model = NLEmbedding.wordEmbedding(for: .english) else {
            return nil
        }
        var expanded = false
        let clauses = words.map { word in
            let literal = "\"\(word)\""
            guard word.count >= 4,
                  let (other, distance) = model.neighbors(for: String(word), maximumCount: 1).first,
                  distance <= 0.70, other.allSatisfy(\.isLetter) else { return literal }
            expanded = true
            return "(\(literal) OR \"\(other)\")"
        }
        return expanded ? clauses.joined(separator: " AND ") : nil
    }

    func query(for text: String) -> Query? {
        do {
            guard let vector = try encode(tokens(text).prefix(254)) else { return nil }
            return Query(vector: vector, expandedTerms: expandedTerms(for: text))
        } catch {
            print("Could not encode search: \(error)")
            return nil
        }
    }

    private func encode(_ tokens: ArraySlice<Int32>) throws -> Data? {
        guard !tokens.isEmpty else { return nil }
        return try autoreleasepool {
            let ids = [Int32(101)] + tokens + [102] // [CLS] ... [SEP]
            let padding = [Int32](repeating: 0, count: 256 - ids.count)
            let mask = [Int32](repeating: 1, count: ids.count) + padding
            func input(_ values: [Int32]) -> MLMultiArray {
                MLMultiArray(MLShapedArray(scalars: values, shape: [1, 256]))
            }
            let features = try MLDictionaryFeatureProvider(dictionary: [
                "input_ids": input(Array(ids) + padding),
                "attention_mask": input(mask),
                "token_type_ids": input(Array(repeating: 0, count: 256))
            ])
            let prediction = try predictionLock.withLock { try model.prediction(from: features) }
            guard let output = prediction.featureValue(for: "div_1")?.multiArrayValue,
                  output.count == 384 else { return nil }
            let values = MLShapedArray<Float>(converting: output).scalars
            guard values.allSatisfy(\.isFinite), values.contains(where: { $0 != 0 }) else { return nil }
            return values.withUnsafeBytes { Data($0) }
        }
    }

    func passages(in transcript: String) throws -> [Data] {
        let ids = tokens(transcript)
        var vectors: [Data] = []
        var start = 0
        while start < ids.count {
            try Task.checkCancellation()
            let end = min(start + 64, ids.count)
            if let vector = try encode(ids[start..<end]) { vectors.append(vector) }
            if end == ids.count { break }
            start = end - 12
        }
        return vectors
    }
}
