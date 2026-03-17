import Vapor
import ConsoleKit

struct TestChuniPicCommand: Command {
    struct Signature: CommandSignature { }

    var help: String { "Tests ChuniPicService with images from chunipic/testSet/" }

    func run(using context: CommandContext, signature: Signature) throws {
        let app = context.application
        let directory = app.directory.workingDirectory + "chunipic/testSet/"
        
        context.console.print("📂 Searching for images in: \(directory)")
        
        // Setup Service
        let ocrService = OCRService()
        let chuniPicService = ChuniPicService(ocrService: ocrService)
        
        // Load Music Data
        let musicPath = app.directory.workingDirectory + "chunipic/chusanMusic"
        var musicList: [ChuniMusic] = []
        do {
            musicList = try chuniPicService.loadMusicData(path: musicPath)
            context.console.print("🎵 Loaded \(musicList.count) songs from database.")
        } catch {
            context.console.print("⚠️ Failed to load music data from \(musicPath): \(error)")
        }
        
        do {
            let fileManager = FileManager.default
            // Check if directory exists
            var isDir: ObjCBool = false
            if !fileManager.fileExists(atPath: directory, isDirectory: &isDir) || !isDir.boolValue {
                context.console.error("❌ Directory not found: \(directory)")
                return
            }

            let files = try fileManager.contentsOfDirectory(atPath: directory)
            let imageFiles = files.filter { 
                let lower = $0.lowercased()
                return lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") || lower.hasSuffix(".png") 
            }.sorted()
            
            context.console.print("Found \(imageFiles.count) images.")
            
            for file in imageFiles {
                let path = directory + file
                context.console.print("--------------------------------------------------")
                context.console.print("🖼 Processing: \(file)...")
                
                guard let data = fileManager.contents(atPath: path) else {
                    context.console.error("❌ Failed to read file data.")
                    continue
                }
                
                // Run async task synchronously for CLI
                // We must use a Task because processImage is async
                let result = try app.eventLoopGroup.next().makeFutureWithTask {
                    try await chuniPicService.analyzeImage(data: data, musicList: musicList)
                }.wait()
                
                context.console.print("📝 DEBUG OCR INFO: \n\(result.ocrText)")
                if let score = result.score {
                    context.console.print("🏆 SCORE: \(score)")
                } else {
                    context.console.print("🏆 SCORE: Not Found")
                }
                
                if let song = result.song {
                    context.console.print("🎵 SONG: \(song.name)")
                    context.console.print("   Artist: \(song.artistName)")
                    context.console.print("   ID: \(song.musicId)")
                    
                    if let diff = result.difficulty, let levelInfo = song.levels[diff] {
                        context.console.print("   Difficulty: \(diff) (Level: \(levelInfo.level).\(levelInfo.levelDecimal))")
                    } else {
                         context.console.print("   Difficulty: Not Found or Disabled")
                    }
                    
                    if let rating = result.ratingStr {
                         context.console.print("🌟 RATING: \(rating)")
                    } else {
                         context.console.print("🌟 RATING: Could not calculate")
                    }
                } else {
                    context.console.print("❌ SONG NOT IDENTIFIED")
                }
            }
            
        } catch {
            context.console.error("❌ Error: \(error)")
        }
    }
}
