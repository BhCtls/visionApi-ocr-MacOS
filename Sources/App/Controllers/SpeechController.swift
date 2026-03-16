import Vapor

struct SpeechRequest: Content {
    var text: String
    var voice: String? = "tingting"
    var rate: Float? = 175.0
    var volume: Float? = 50.0
}

struct SpeechController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let say = routes.grouped("say")
        say.get(use: indexHandler)
        say.post(use: processSpeech)
    }
    
    @Sendable
    func indexHandler(_ req: Request) async throws -> Response {
        let html = """
        <!DOCTYPE html>
        <html lang="en">
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>Speech Synthesis</title>
            <style>
                body { font-family: system-ui, -apple-system, sans-serif; max-width: 800px; margin: 0 auto; padding: 2rem; background: #f5f5f7; color: #1d1d1f; }
                .card { background: white; padding: 2rem; border-radius: 18px; box-shadow: 0 4px 6px rgba(0,0,0,0.05); }
                h1 { text-align: center; margin-bottom: 2rem; }
                .input-group { margin-bottom: 1.5rem; }
                input, select { width: 100%; padding: 12px; border: 1px solid #d2d2d7; border-radius: 12px; font-size: 1rem; box-sizing: border-box; }
                button { background-color: #007aff; color: white; border: none; padding: 12px 24px; font-size: 1rem; border-radius: 980px; cursor: pointer; width: 100%; font-weight: 500; }
                button:disabled { background-color: #ccc; }
                .back-link { display: block; margin-bottom: 1rem; color: #007aff; text-decoration: none; font-weight: 500;}
                audio { width: 100%; margin-top: 1.5rem; display: none; }
            </style>
        </head>
        <body>
            <div class="card">
                <a href="/" class="back-link">← Back to Hub</a>
                <h1>Text to Speech</h1>
                <form id="speechForm">
                    <div class="input-group">
                        <input type="text" id="text" placeholder="Enter text to speak" required>
                    </div>
                    <div class="input-group">
                        <select id="voice">
                            <option value="tingting">Tingting (Chinese)</option>
                            <option value="meijia">Meijia (Chinese)</option>
                            <option value="kyoko">Kyoko (Japanese)</option>
                            <option value="otoya">Otoya (Japanese)</option>
                            <option value="samantha">Samantha (English)</option>
                        </select>
                    </div>
                    <div class="input-group">
                        <label>Speed: <span id="rateVal">175</span><br>
                        <input type="range" id="rate" value="175" min="50" max="300" step="1"></label>
                    </div>
                    <div class="input-group">
                        <label>Volume: <span id="volumeVal">50</span>%<br>
                        <input type="range" id="volume" value="50" min="0" max="100" step="1"></label>
                    </div>
                    <button type="submit" id="submitBtn">Speak</button>
                    <audio id="player" controls></audio>
                </form>
            </div>
            <script>
                const form = document.getElementById('speechForm');
                const btn = document.getElementById('submitBtn');
                const player = document.getElementById('player');
                
                const rateSlider = document.getElementById('rate');
                const rateVal = document.getElementById('rateVal');
                rateSlider.oninput = () => rateVal.textContent = rateSlider.value;

                const volumeSlider = document.getElementById('volume');
                const volumeVal = document.getElementById('volumeVal');
                volumeSlider.oninput = () => volumeVal.textContent = volumeSlider.value;
                
                form.addEventListener('submit', async (e) => {
                    e.preventDefault();
                    btn.disabled = true;
                    btn.textContent = 'Generating...';
                    
                    try {
                        const response = await fetch('/say', {
                            method: 'POST',
                            headers: {'Content-Type': 'application/json'},
                            body: JSON.stringify({
                                text: document.getElementById('text').value,
                                voice: document.getElementById('voice').value,
                                rate: parseFloat(document.getElementById('rate').value),
                                volume: parseFloat(document.getElementById('volume').value)
                            })
                        });
                        
                        if (!response.ok) throw new Error('Error');
                        const blob = await response.blob();
                        player.src = URL.createObjectURL(blob);
                        player.style.display = 'block';
                        player.play();
                    } catch (err) {
                        alert('Synthesis failed');
                    } finally {
                        btn.disabled = false;
                        btn.textContent = 'Speak';
                    }
                });
            </script>
        </body>
        </html>
        """
        return Response(status: .ok, headers: ["Content-Type": "text/html; charset=utf-8"], body: .init(string: html))
    }
    
    func processSpeech(req: Request) async throws -> Response {
        let speechRequest = try req.content.decode(SpeechRequest.self)
        let speechService = SpeechService()
        
        // This is a PCM buffer for now. 
        // Note: For standard client playback, we'd wrap it in a proper WAV header.
        // For development purpose, we'll try to provide the raw PCM
        let pcmData = try await speechService.synthesize(
            text: speechRequest.text, 
            voice: speechRequest.voice ?? "tingting", 
            rate: speechRequest.rate ?? 175.0, 
            volume: speechRequest.volume ?? 50.0
        )
        
        var headers = HTTPHeaders()
        headers.add(name: .contentType, value: "audio/wav") // Close enough for test
        return Response(status: .ok, headers: headers, body: .init(data: pcmData))
    }
}
