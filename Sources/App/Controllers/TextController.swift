import Vapor

struct TextRequest: Content {
    var text: String
}

struct TextController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let textGroup = routes.grouped("text")
        textGroup.get(use: indexHandler)
        textGroup.post(use: processText)
    }
    
    @Sendable
    func indexHandler(_ req: Request) async throws -> Response {
        let html = """
        <!DOCTYPE html>
        <html lang="en">
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>Text Analysis</title>
            <style>
                body { font-family: system-ui, -apple-system, sans-serif; max-width: 800px; margin: 0 auto; padding: 2rem; background: #f5f5f7; color: #1d1d1f; }
                .card { background: white; padding: 2rem; border-radius: 18px; box-shadow: 0 4px 6px rgba(0,0,0,0.05); }
                h1 { text-align: center; margin-bottom: 2rem; }
                .back-link { display: block; margin-bottom: 1rem; color: #007aff; text-decoration: none; font-weight: 500;}
                textarea { width: 100%; height: 150px; padding: 12px; border: 1px solid #d2d2d7; border-radius: 12px; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 14px; margin-bottom: 1.5rem; box-sizing: border-box; resize: vertical; }
                button { background-color: #007aff; color: white; border: none; padding: 12px 24px; font-size: 1rem; border-radius: 980px; cursor: pointer; width: 100%; font-weight: 500; }
                button:disabled { background-color: #ccc; }
                #result { margin-top: 1.5rem; white-space: pre-wrap; background: #f9f9f9; padding: 1rem; border-radius: 8px; font-family: monospace; display: none; }
            </style>
        </head>
        <body>
            <div class="card">
                <a href="/" class="back-link">← Back to Hub</a>
                <h1>Text Analysis</h1>
                <form id="textForm">
                    <textarea id="textInput" placeholder="Enter text to analyze..." required></textarea>
                    <button type="submit" id="analyzeBtn">Analyze</button>
                    <div id="result"></div>
                </form>
            </div>
            <script>
                const form = document.getElementById('textForm');
                const btn = document.getElementById('analyzeBtn');
                const result = document.getElementById('result');
                
                form.addEventListener('submit', async (e) => {
                    e.preventDefault();
                    const text = document.getElementById('textInput').value;
                    if(!text) return;
                    
                    btn.disabled = true;
                    btn.textContent = 'Analyzing...';
                    result.textContent = '';
                    
                    try {
                        const response = await fetch('/text', {
                            method: 'POST',
                            headers: {'Content-Type': 'application/json'},
                            body: JSON.stringify({ text })
                        });
                        
                        if (!response.ok) throw new Error('Error');
                        const data = await response.json();
                        result.textContent = JSON.stringify(data, null, 2);
                        result.style.display = 'block';
                    } catch (err) {
                        result.textContent = 'Analysis failed: ' + err;
                    } finally {
                        btn.disabled = false;
                        btn.textContent = 'Analyze';
                    }
                });
            </script>
        </body>
        </html>
        """
        return Response(status: .ok, headers: ["Content-Type": "text/html; charset=utf-8"], body: .init(string: html))
    }
    
    func processText(req: Request) async throws -> [TextTag] {
        let textRequest = try req.content.decode(TextRequest.self)
        let analysisService = TextAnalysisService()
        
        return analysisService.tagText(text: textRequest.text)
    }
}
