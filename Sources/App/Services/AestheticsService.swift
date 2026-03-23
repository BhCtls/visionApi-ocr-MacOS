import Vapor
import Vision

struct AestheticsService {
    struct ScoreResult: Content {
        /// Overall aesthetic score ranging from -1.0 (low quality) to 1.0 (high quality).
        /// Based on factors such as blur, exposure, color balance, composition, and subject matter.
        let overallScore: Float
        /// Whether the image is a utility image (e.g. screenshot, receipt, document)
        /// rather than an artistic or personal photo.
        let isUtility: Bool
    }
    
    enum ServiceError: Error {
        case notSupported
        case processingFailed
    }
    
    func calculateScores(data: Data) async throws -> ScoreResult {
        // Feature only available on macOS 15+
        if #available(macOS 15.0, *) {
            let request = CalculateImageAestheticsScoresRequest()
            let observation = try await request.perform(on: data)
            
            return ScoreResult(
                overallScore: observation.overallScore,
                isUtility: observation.isUtility
            )
        } else {
            throw Abort(.notImplemented, reason: "Aesthetics scoring requires macOS 15.0 or later.")
        }
    }
}
