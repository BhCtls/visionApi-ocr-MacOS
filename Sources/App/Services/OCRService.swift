import Vapor
import Vision
import CoreImage

struct OCRService {
    enum OCRError: Error {
        case invalidImageData
        case recognitionFailed
    }

    func recognizeText(from data: Data, recognitionLevel: VNRequestTextRecognitionLevel = .accurate) async throws -> String {
        return try await Task.detached(priority: .userInitiated) {
            let requestHandler = VNImageRequestHandler(data: data, options: [:])

            let request = VNRecognizeTextRequest()
            request.recognitionLevel = recognitionLevel
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["zh-Hans", "en-US"] // Prefer Chinese and English

            do {
                try requestHandler.perform([request])
            } catch {
                throw OCRError.recognitionFailed
            }

            guard let observations = request.results else {
                return ""
            }

            let recognizedText = observations.compactMap { observation in
                return observation.topCandidates(1).first?.string
            }.joined(separator: "\n")

            return recognizedText
        }.value
    }
}
