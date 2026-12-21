//
//  OCRService.swift
//  iCantRecall
//
//  Created by Ibrahim Ibrahim on 20/12/2026.
//

import Foundation
import Vision

nonisolated struct OCRService {
    private var request: RecognizeTextRequest {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = [
            Locale.Language(identifier: "en-US"),
            Locale.Language(identifier: "en-AU")
        ]
        return request
    }

    func extractText(screenshot: CGImage) async throws -> String {
        let observations = try await request.perform(on: screenshot)
        return observations.map(\.transcript).joined(separator: "\n")
    }

    func extractText(from url: URL) async throws -> String {
        let observations = try await request.perform(on: url)
        return observations.map(\.transcript).joined(separator: "\n")
    }
}
