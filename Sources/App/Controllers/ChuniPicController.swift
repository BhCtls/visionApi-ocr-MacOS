import Vapor

struct ChuniPicController: RouteCollection {
    let chuniPicService: ChuniPicService
    let musicList: [ChuniMusic]

    init(app: Application) {
        let ocrService = OCRService()
        self.chuniPicService = ChuniPicService(ocrService: ocrService)
        
        // Load music data once during initialization
        let musicPath = app.directory.workingDirectory + "chunipic/chusanMusic"
        do {
            self.musicList = try chuniPicService.loadMusicData(path: musicPath)
            app.logger.info("🎵 Loaded \(self.musicList.count) songs for ChuniPicController")
        } catch {
            app.logger.error("⚠️ Failed to load music data from \(musicPath): \(error)")
            self.musicList = []
        }
    }

    func boot(routes: RoutesBuilder) throws {
        let chuniRoutes = routes.grouped("chunipic")
        chuniRoutes.get(use: indexHandler)
        chuniRoutes.post("analyze", use: analyzeHandler)
    }

    @Sendable
    func indexHandler(_ req: Request) async throws -> Response {
        let html = """
        <!DOCTYPE html>
        <html lang="en">
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>ChuniPic Analyzer</title>
            <style>
                body { font-family: system-ui, -apple-system, sans-serif; max-width: 800px; margin: 0 auto; padding: 2rem; background: #f5f5f7; color: #1d1d1f; }
                h1 { font-weight: 600; text-align: center; margin-bottom: 2rem; }
                .card { background: white; padding: 2rem; border-radius: 18px; box-shadow: 0 4px 6px rgba(0,0,0,0.05); }
                .back-link { display: block; margin-bottom: 1rem; color: #007aff; text-decoration: none; font-weight: 500; }
                .input-group { margin-bottom: 1.5rem; text-align: center; }
                input[type="file"] { display: none; }
                .custom-file-upload { 
                    border: 2px dashed #ccc; display: inline-block; padding: 2rem; cursor: pointer; border-radius: 12px; width: 100%; box-sizing: border-box; transition: all 0.3s;
                }
                .custom-file-upload:hover { border-color: #007aff; background: #f0f8ff; }
                button { 
                    background-color: #007aff; color: white; border: none; padding: 12px 24px; font-size: 1rem; border-radius: 980px; cursor: pointer; width: 100%; font-weight: 500; transition: background 0.2s;
                }
                button:hover { background-color: #0062cc; }
                button:disabled { background-color: #ccc; cursor: not-allowed; }
                #preview-container { margin-top: 1rem; text-align: center; display: none; }
                #preview { max-width: 100%; max-height: 300px; border-radius: 8px; box-shadow: 0 2px 4px rgba(0,0,0,0.1); margin-bottom: 1.5rem; }
                
                #result-container { margin-top: 2rem; display: none; animation: fadeIn 0.5s; }
                .result-card { background: #f9f9f9; padding: 1.5rem; border-radius: 12px; border: 1px solid #e5e5e5; }
                .result-row { display: flex; justify-content: space-between; margin-bottom: 0.8rem; border-bottom: 1px solid #eee; padding-bottom: 0.5rem; }
                .result-row:last-child { border-bottom: none; margin-bottom: 0; }
                .label { font-weight: 600; color: #666; }
                .value { font-weight: 500; color: #333; }
                .score-value { font-size: 1.5rem; color: #007aff; font-weight: 700; }
                .rating-value { font-size: 1.2rem; color: #ff9500; font-weight: 700; }
                
                @keyframes fadeIn { from { opacity: 0; transform: translateY(10px); } to { opacity: 1; transform: translateY(0); } }
                .loading { text-align: center; color: #888; display: none; margin-top: 1rem; }
            </style>
        </head>
        <body>
            <div class="card">
                <a href="/" class="back-link">← Back to Hub</a>
                <h1>ChuniPic Analyzer</h1>

                <form id="uploadForm">
                    <div class="input-group">
                        <label for="imageInput" class="custom-file-upload">
                            Click to Select Game Screenshot
                        </label>
                        <input type="file" id="imageInput" name="image" accept="image/png, image/jpeg, image/heic">
                    </div>
                    
                    <div id="preview-container">
                        <img id="preview">
                    </div>

                    <button type="submit" id="submitBtn" disabled>Analyze Image</button>
                    
                    <div class="loading" id="loading">Processing image... Please wait...</div>
                </form>

                <div id="result-container">
                    <div class="result-card">
                        <div class="result-row">
                            <span class="label">SONG</span>
                            <span class="value" id="songName">-</span>
                        </div>
                        <div class="result-row">
                             <span class="label">ID</span>
                             <span class="value" id="songId">-</span>
                        </div>
                        <div class="result-row">
                            <span class="label">ARTIST</span>
                            <span class="value" id="artistName">-</span>
                        </div>
                        <div class="result-row">
                            <span class="label">DIFFICULTY</span>
                            <span class="value" id="difficulty">-</span>
                        </div>
                        <div class="result-row">
                            <span class="label">SCORE</span>
                            <span class="value score-value" id="score">-</span>
                        </div>
                        <div class="result-row">
                            <span class="label">RATING</span>
                            <span class="value rating-value" id="rating">-</span>
                        </div>
                    </div>
                </div>
            </div>

            <script>
                const fileInput = document.getElementById('imageInput');
                const preview = document.getElementById('preview');
                const previewContainer = document.getElementById('preview-container');
                const btn = document.getElementById('submitBtn');
                const label = document.querySelector('.custom-file-upload');
                const form = document.getElementById('uploadForm');
                const loading = document.getElementById('loading');
                const resultContainer = document.getElementById('result-container');

                fileInput.addEventListener('change', function() {
                    const file = this.files[0];
                    if (file) {
                        label.textContent = file.name;
                        const reader = new FileReader();
                        reader.onload = function(e) {
                            preview.src = e.target.result;
                            previewContainer.style.display = 'block';
                            btn.disabled = false;
                        }
                        reader.readAsDataURL(file);
                    }
                });

                form.addEventListener('submit', async (e) => {
                    e.preventDefault();
                    if (!fileInput.files[0]) return;

                    btn.disabled = true;
                    loading.style.display = 'block';
                    resultContainer.style.display = 'none';

                    const formData = new FormData();
                    formData.append('image', fileInput.files[0]);

                    try {
                        const response = await fetch('/chunipic/analyze', {
                            method: 'POST',
                            body: formData
                        });

                        if (!response.ok) throw new Error('Analysis failed');

                        const data = await response.json();
                        
                        document.getElementById('songName').textContent = data.song?.name || "Unknown";
                        document.getElementById('songId').textContent = data.song?.id || "-";
                        document.getElementById('artistName').textContent = data.song?.artist || "-";
                        
                        let diffText = (data.difficulty?.id ?? "") + " " + (data.difficulty?.level ? `(Level: ${data.difficulty.level})` : "");
                        document.getElementById('difficulty').textContent = diffText || "Unknown";
                        
                        document.getElementById('score').textContent = data.score?.toLocaleString() || "Not Found";
                        document.getElementById('rating').textContent = data.rating || "N/A";

                        resultContainer.style.display = 'block';
                    } catch (err) {
                        alert('Error: ' + err.message);
                    } finally {
                        btn.disabled = false;
                        loading.style.display = 'none';
                    }
                });
            </script>
        </body>
        </html>
        """
        
        return Response(status: .ok, headers: ["Content-Type": "text/html"], body: .init(string: html))
    }

    @Sendable
    func analyzeHandler(_ req: Request) async throws -> ChuniResponse {
        struct Input: Content {
            var image: File
        }
        // Increase limit for this request if needed, though app wide is set
        let input = try req.content.decode(Input.self)
        
        let data = Data(buffer: input.image.data)
        
        // Analyze
        let result = try await chuniPicService.analyzeImage(data: data, musicList: self.musicList)
        
        // Extract Level Info
        var levelStr: String? = nil
        let s = result.song
        if let d = result.difficulty, let song = s, let info = song.levels[d] {
             levelStr = "\(info.level).\(info.levelDecimal)"
        }
        
        // Map to Response
        return ChuniResponse(
            score: result.score,
            song: result.song.map { 
                ChuniResponse.SongInfo(id: $0.musicId, name: $0.name, artist: $0.artistName) 
            },
            difficulty: result.difficulty.map { diff in
                 ChuniResponse.DiffInfo(id: diff, level: levelStr)
            },
            rating: result.ratingStr
        )
    }
}

struct ChuniResponse: Content {
    let score: Int?
    let song: SongInfo?
    let difficulty: DiffInfo?
    let rating: String?
    
    struct SongInfo: Content {
        let id: Int
        let name: String
        let artist: String
    }
    
    struct DiffInfo: Content {
        let id: String
        let level: String?
    }
}
