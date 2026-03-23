import Vapor

struct AestheticsRequest: Content {
    var image: File
}

struct AestheticsController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let aesthetics = routes.grouped("aesthetics")
        aesthetics.get(use: indexHandler)
        aesthetics.post(use: processScore)
    }
    
    @Sendable
    func indexHandler(_ req: Request) async throws -> Response {
        let html = """
        <!DOCTYPE html>
        <html lang="en">
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>Image Aesthetics Scoring</title>
            <style>
                body { font-family: system-ui, -apple-system, sans-serif; max-width: 800px; margin: 0 auto; padding: 2rem; background: #f5f5f7; color: #1d1d1f; }
                .card { background: white; padding: 2rem; border-radius: 18px; box-shadow: 0 4px 6px rgba(0,0,0,0.05); }
                h1 { text-align: center; margin-bottom: 2rem; }
                .back-link { display: block; margin-bottom: 1rem; color: #007aff; text-decoration: none; font-weight: 500;}
                .custom-file-upload { border: 2px dashed #ccc; display: block; padding: 2rem; text-align: center; cursor: pointer; border-radius: 12px; transition: all 0.3s; margin-bottom: 1.5rem; }
                .custom-file-upload:hover { border-color: #007aff; background: #f0f8ff; }
                input[type="file"] { display: none; }
                button { background-color: #007aff; color: white; border: none; padding: 12px 24px; font-size: 1rem; border-radius: 980px; cursor: pointer; width: 100%; font-weight: 500; }
                button:disabled { background-color: #ccc; }
                #preview { max-width: 100%; border-radius: 8px; margin-top: 1rem; display: none; }
                .result-container { text-align: center; margin-top: 2rem; font-size: 1.2rem; }
                .score-value { font-weight: bold; font-size: 2rem; color: #007aff; display: block; margin: 0.5rem 0;}
            </style>
        </head>
        <body>
            <div class="card">
                <a href="/" class="back-link">← Back to Hub</a>
                <h1>Image Aesthetics Scoring</h1>
                <form id="aestheticsForm">
                    <label class="custom-file-upload">
                        Click to Select Image
                        <input type="file" id="imageInput" accept="image/*" required>
                    </label>
                    <div style="text-align: center;">
                        <img id="preview">
                    </div>
                    <button type="submit" id="submitBtn">Calculate Score</button>
                </form>
                <div id="result" class="result-container" style="display: none;">
                    <div>Overall Score: <span id="scoreValue" class="score-value"></span></div>
                    <div>Type: <span id="isUtilityValue" style="font-weight: bold;"></span></div>
                </div>
            </div>
            <script>
                const fileInput = document.getElementById('imageInput');
                const preview = document.getElementById('preview');
                const resultDiv = document.getElementById('result');
                const scoreSpan = document.getElementById('scoreValue');
                const utilitySpan = document.getElementById('isUtilityValue');
                const btn = document.getElementById('submitBtn');
                
                fileInput.addEventListener('change', function(e) {
                    if (e.target.files && e.target.files[0]) {
                        const reader = new FileReader();
                        reader.onload = function(e) {
                            preview.src = e.target.result;
                            preview.style.display = 'inline-block';
                        }
                        reader.readAsDataURL(e.target.files[0]);
                    }
                });

                document.getElementById('aestheticsForm').addEventListener('submit', async (e) => {
                    e.preventDefault();
                    if (!fileInput.files[0]) return;

                    const formData = new FormData();
                    formData.append('image', fileInput.files[0]);
                    
                    btn.disabled = true;
                    btn.textContent = 'Analyzing...';
                    resultDiv.style.display = 'none';

                    try {
                        const response = await fetch('/aesthetics', {
                            method: 'POST',
                            body: formData
                        });
                        
                        if (!response.ok) {
                            const errorText = await response.text();
                            throw new Error('Analysis failed: ' + errorText);
                        }
                        
                        const data = await response.json();
                        scoreSpan.textContent = data.overallScore.toFixed(3);
                        utilitySpan.textContent = data.isUtility ? 'Utility (Document/Screenshot)' : 'Artistic/Personal';
                        resultDiv.style.display = 'block';
                    } catch (err) {
                        alert('Error: ' + err.message);
                        console.error(err);
                    } finally {
                        btn.disabled = false;
                        btn.textContent = 'Calculate Score';
                    }
                });
            </script>
        </body>
        </html>
        """
        return Response(status: .ok, headers: ["Content-Type": "text/html; charset=utf-8"], body: .init(string: html))
    }
    
    @Sendable
    func processScore(req: Request) async throws -> AestheticsService.ScoreResult {
        // Decode multipart
        let fileData: Data
        
        // Try decoding as multipart first
        if let aestheticsRequest = try? req.content.decode(AestheticsRequest.self) {
            fileData = Data(buffer: aestheticsRequest.image.data)
        } else if let bodyBuffer = req.body.data {
            // Fallback: use raw body if provided (e.g. from curl --data-binary)
             fileData = Data(buffer: bodyBuffer)
        } else {
             throw Abort(.badRequest, reason: "Missing image data. Use multipart/form-data with 'image' field.")
        }
        
        // Validate image data (basic check)
        guard !fileData.isEmpty else {
             throw Abort(.badRequest, reason: "Image data is empty.")
        }
        
        let service = AestheticsService()
        return try await service.calculateScores(data: fileData)
    }
}
