import AVFoundation
import Vapor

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
            var audioData = Data()
            
            // Writing to a buffer using the buffer-based synthesizer logic
            // AVSpeechSynthesizer.write sends output to a buffer which we can collect.
            
            synthesizer.write(utterance) { (buffer: AVAudioBuffer) in
                guard let pcmBuffer = buffer as? AVAudioPCMBuffer else { return }
                
                if pcmBuffer.frameLength == 0 {
                    // Done
                    continuation.resume(returning: audioData)
                    return
                }
                
                // Simplified WAV frame collection
                // In a real production app, we should write the proper WAV header.
                // For now, we'll return the raw data or a slightly simplified format.
                if let channelData = pcmBuffer.floatChannelData?[0] {
                    let size = Int(pcmBuffer.frameLength) * MemoryLayout<Float>.size
                    audioData.append(Data(bytes: channelData, count: size))
                }
            }
        }
    }
    
    // Alternative approach: Read existing voices
    func listVoices() -> [String] {
        return AVSpeechSynthesisVoice.speechVoices().map { $0.identifier }
    }
}
