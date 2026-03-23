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
        
        // Use Vision framework for better segmentation
        // macOS 14+ supports VNGenerateForegroundInstanceMaskRequest
        if #available(macOS 14.0, *) {
            let request = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(ciImage: ciImage, options: [:])
            
            do {
                try handler.perform([request])
                guard let result = request.results?.first as? VNInstanceMaskObservation else {
                    throw RemBgError.processingFailed
                }
                
                let mask = try result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler)
                let maskImage = CIImage(cvPixelBuffer: mask)
                
                // Use CIBlendWithMask which expects:
                // inputImage (Foreground)
                // inputBackgroundImage (Background)
                // inputMaskImage (Grayscale 0..1 mask where 1=allow foreground)
                let blendFilter = CIFilter(name: "CIBlendWithMask")
                blendFilter?.setValue(ciImage, forKey: kCIInputImageKey)
                // We want transparent background, so inputBackgroundImage is nil or transparent black (default).
                // Or if we need explicit transparent:
                // blendFilter?.setValue(CIImage(color: .clear), forKey: "inputBackgroundImage")
                blendFilter?.setValue(maskImage, forKey: "inputMaskImage")
                
                guard let resultImage = blendFilter?.outputImage else {
                    throw RemBgError.processingFailed
                }
                
                let context = CIContext()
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
            } catch {
                throw RemBgError.processingFailed
            }
        }
        
        // Fallback for macOS 12+ using VNGeneratePersonSegmentationRequest (only works well for people)
        if #available(macOS 12.0, *) {
             let request = VNGeneratePersonSegmentationRequest()
             request.qualityLevel = .balanced
             request.outputPixelFormat = kCVPixelFormatType_OneComponent8
             
             let handler = VNImageRequestHandler(ciImage: ciImage, options: [:])
             do {
                 try handler.perform([request])
                 guard let observation = request.results?.first as? VNPixelBufferObservation else {
                     throw RemBgError.processingFailed
                 }
                 
                 var maskImage = CIImage(cvPixelBuffer: observation.pixelBuffer)
                 
                 // Scale mask to original image size
                 let scaleX = ciImage.extent.width / maskImage.extent.width
                 let scaleY = ciImage.extent.height / maskImage.extent.height
                 maskImage = maskImage.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
                 
                 // Use CIBlendWithMask
                 let blendFilter = CIFilter(name: "CIBlendWithMask")
                 blendFilter?.setValue(ciImage, forKey: kCIInputImageKey)
                 blendFilter?.setValue(maskImage, forKey: "inputMaskImage")
                 
                 guard let resultImage = blendFilter?.outputImage else {
                     throw RemBgError.processingFailed
                 }
                 
                 let context = CIContext()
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
             } catch {
                 throw RemBgError.processingFailed
             }
        }

        // Fallback approach for older macOS using edge detection (as originally attempted)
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
