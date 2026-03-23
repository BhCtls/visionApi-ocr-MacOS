import Vapor
import Vision
import CoreImage

struct OCRService {
    enum OCRError: Error {
        case invalidImageData
        case recognitionFailed
    }

    func recognizeText(from data: Data, languages: [String], recognitionLevel: VNRequestTextRecognitionLevel = .accurate) async throws -> String {
        return try await Task.detached(priority: .userInitiated) {
            let requestHandler = VNImageRequestHandler(data: data, options: [:])

            let request = VNRecognizeTextRequest()
            request.recognitionLevel = recognitionLevel
            request.usesLanguageCorrection = true
            
            if languages.isEmpty {
                if #available(macOS 13.0, *) {
                    request.automaticallyDetectsLanguage = true
                }
            } else {
                request.recognitionLanguages = languages
            }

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
