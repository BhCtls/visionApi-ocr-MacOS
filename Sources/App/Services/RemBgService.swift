import Vision
import CoreImage
import AppKit
import Vapor

enum RemBgError: Error {
    case invalidImageData
    case processingFailed
}

struct RemBgService {
    func removeBackground(data: Data, onlyMaxInstance: Bool) async throws -> Data {
        guard let ciImage = CIImage(data: data) else {
            throw RemBgError.invalidImageData
        }
        
        // Fallback approach for macOS 12+ using edge detection
        // VNGenerateForegroundInstanceMaskRequest requires macOS 14, so we use a simpler method
        let context = CIContext(options: nil)
        
        // Create an edge-detected version to find the foreground
        let edgeFilter = CIFilter(name: "CIEdgeDetect")
        edgeFilter?.setValue(ciImage, forKey: kCIInputImageKey)
        
        guard let edgeImage = edgeFilter?.outputImage else {
            throw RemBgError.processingFailed
        }
        
        // Invert to make foreground white
        let invertFilter = CIFilter(name: "CIColorInvert")
        invertFilter?.setValue(edgeImage, forKey: kCIInputImageKey)
        
        guard let invertedImage = invertFilter?.outputImage else {
            throw RemBgError.processingFailed
        }
        
        // Simple threshold to create a binary mask
        let thresholdFilter = CIFilter(name: "CIThreshold")
        thresholdFilter?.setValue(invertedImage, forKey: kCIInputImageKey)
        thresholdFilter?.setValue(0.5, forKey: "inputThreshold")
        
        guard let maskImage = thresholdFilter?.outputImage else {
            throw RemBgError.processingFailed
        }
        
        // Apply mask to original image
        let blendFilter = CIFilter(name: "CIBlendWithAlphaMask")
        blendFilter?.setValue(ciImage, forKey: kCIInputImageKey)
        blendFilter?.setValue(maskImage, forKey: "inputMaskImage")
        
        guard let resultImage = blendFilter?.outputImage else {
            throw RemBgError.processingFailed
        }
        
        guard let cgImage = context.createCGImage(resultImage, from: resultImage.extent) else {
            throw RemBgError.processingFailed
        }
        
        let nsImage = NSImage(cgImage: cgImage, size: resultImage.extent.size)
        guard let tiffData = nsImage.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let pngData = bitmap.representation(using: .png, properties: [:]) else {
            throw RemBgError.processingFailed
        }
        
        return pngData
    }
}
