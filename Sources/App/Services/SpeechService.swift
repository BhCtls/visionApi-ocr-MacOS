import AVFoundation
import Vapor
import Foundation

// Helper to provide thread-safe locking
private class AudioState: @unchecked Sendable {
    var audioData = Data()
    var finished = false
    private let lock = NSLock()
    
    func append(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        audioData.append(data)
    }
    
    func finish() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        if finished { return nil }
        finished = true
        return audioData
    }
    
    func isFinished() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return finished
    }
}

struct SpeechService {
    func synthesize(text: String, voice: String, rate: Float, volume: Float) async throws -> Data {
        let synthesizer = AVSpeechSynthesizer()
        let utterance = AVSpeechUtterance(string: text)
        
        // Voice selection mapping
        let identifier: String
        switch voice.lowercased() {
        case "tingting":
            identifier = "com.apple.voice.compact.zh-CN.Tingting"
        case "meijia":
            identifier = "com.apple.voice.compact.zh-CN.Meijia"
        case "samantha":
            identifier = "com.apple.voice.compact.en-US.Samantha"
        case "kyoko":
            identifier = "com.apple.voice.compact.ja-JP.Kyoko"
        case "otoya":
            identifier = "com.apple.voice.compact.ja-JP.Otoya"
        default:
            identifier = "com.apple.voice.compact.zh-CN.Tingting" // Default
        }
        
        if let avVoice = AVSpeechSynthesisVoice(identifier: identifier) {
            utterance.voice = avVoice
        }
        
        // In AVSpeechUtterance, normal is 0.5, speed 175 is approx 0.52-0.55
        // Let's scale it; user said 175 is fine from frontend.
        let defaultSpeechRate: Float = 0.5
        utterance.rate = rate / 175.0 * defaultSpeechRate
        utterance.volume = volume / 100.0 // volume is 0.0 to 1.0
        
        return try await withCheckedThrowingContinuation { continuation in
            let state = AudioState()
            
            // Create a Task for timeout since we don't have a reliable RunLoop
            Task {
                try? await Task.sleep(nanoseconds: 10 * 1_000_000_000) // 10 seconds
                if let data = state.finish() {
                    continuation.resume(returning: data)
                }
            }
            
            // Writing to a buffer using the buffer-based synthesizer logic
            synthesizer.write(utterance) { (buffer: AVAudioBuffer) in
                // Keep synthesizer alive
                _ = synthesizer
                
                if state.isFinished() { return }
                
                guard let pcmBuffer = buffer as? AVAudioPCMBuffer else { return }
                
                if pcmBuffer.frameLength == 0 {
                    // Done
                    if let data = state.finish() {
                        continuation.resume(returning: data)
                    }
                    return
                }
                
                // Simplified WAV frame collection
                if let channelData = pcmBuffer.floatChannelData {
                    let ptr = channelData[0]
                    let count = Int(pcmBuffer.frameLength) * MemoryLayout<Float>.size
                    state.append(Data(bytes: ptr, count: count))
                }
            }
        }
    }
    
    // Alternative approach: Read existing voices
    func listVoices() -> [String] {
        return AVSpeechSynthesisVoice.speechVoices().map { $0.identifier }
    }
}
