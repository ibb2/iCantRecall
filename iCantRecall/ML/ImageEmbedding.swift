import CoreML
import Foundation

// Apple MobileCLIP-S0 image encoder, apple/coreml-mobileclip revision 3e0a7bfb.
actor ImageEmbedding {
    static let shared = ImageEmbedding()
    private var model: MLModel?

    func encode(_ image: CGImage) throws -> Data {
        try encode { try MLFeatureValue(cgImage: image, constraint: $0, options: nil) }
    }

    func encode(file: URL) throws -> Data {
        try encode { try MLFeatureValue(imageAt: file, constraint: $0, options: nil) }
    }

    private func encoder() throws -> MLModel {
        if let model { return model }
        guard let url = Bundle.main.url(forResource: "MobileCLIP", withExtension: "mlmodelc") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let config = MLModelConfiguration()
        config.computeUnits = .cpuAndNeuralEngine
        let encoder = try MLModel(contentsOf: url, configuration: config)
        model = encoder
        return encoder
    }

    private func encode(_ input: (MLImageConstraint) throws -> MLFeatureValue) throws -> Data {
        try Task.checkCancellation()
        let encoder = try encoder()
        return try autoreleasepool {
            guard let constraint = encoder.modelDescription.inputDescriptionsByName["image"]?.imageConstraint else {
                throw CocoaError(.coderInvalidValue)
            }
            let features = try MLDictionaryFeatureProvider(dictionary: ["image": input(constraint)])
            let output = try encoder.prediction(from: features)
            guard let array = output.featureValue(for: "final_emb_1")?.multiArrayValue, array.count == 512 else {
                throw CocoaError(.coderInvalidValue)
            }
            let values = MLShapedArray<Float>(array).scalars
            let norm = sqrt(values.reduce(Float.zero) { $0 + $1 * $1 })
            guard norm.isFinite, norm > 0 else { throw CocoaError(.coderInvalidValue) }
            return values.map { $0 / norm }.withUnsafeBytes { Data($0) }
        }
    }
}
