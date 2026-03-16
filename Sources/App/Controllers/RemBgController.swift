import Vapor

struct RemBgRequest: Content {
    var image: File
    var onlyMaxInstance: Bool?
}

struct RemBgController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let rembg = routes.grouped("rembg")
        rembg.get(use: indexHandler)
        rembg.post(use: processRemBg)
    }
    
    @Sendable
    func indexHandler(_ req: Request) async throws -> Response {
        let html = """
        <!DOCTYPE html>
        <html lang="en">
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>Remove Background</title>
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
                #preview, #result { max-width: 100%; border-radius: 8px; margin-top: 1rem; display: none; }
                .checkbox-wrapper { display: flex; align-items: center; justify-content: center; gap: 0.5rem; margin-bottom: 1.5rem; }
                .result-container { text-align: center; margin-top: 2rem; }
                .result-bg { background-image: url('data:image/svg+xml;utf8,<svg width="20" height="20" xmlns="http://www.w3.org/2000/svg"><rect x="0" y="0" width="10" height="10" fill="%23eee"/><rect x="10" y="0" width="10" height="10" fill="%23fff"/><rect x="0" y="10" width="10" height="10" fill="%23fff"/><rect x="10" y="10" width="10" height="10" fill="%23eee"/></svg>'); }
            </style>
        </head>
        <body>
            <div class="card">
                <a href="/" class="back-link">← Back to Hub</a>
                <h1>Remove Background</h1>
                <form id="rembgForm">
                    <label class="custom-file-upload">
                        Click to Select Image
                        <input type="file" id="imageInput" accept="image/*" required>
                    </label>
                    <div style="text-align: center;">
                        <img id="preview">
                    </div>
                    <div class="checkbox-wrapper">
                        <input type="checkbox" id="onlyMax" name="onlyMaxInstance">
                        <label for="onlyMax">Only Keep Main Subject</label>
                    </div>
                    <button type="submit" id="submitBtn">Remove Background</button>
                </form>
                <div class="result-container">
                    <img id="result" class="result-bg">
                </div>
            </div>
            <script>
                const fileInput = document.getElementById('imageInput');
                const preview = document.getElementById('preview');
                const result = document.getElementById('result');
                const btn = document.getElementById('submitBtn');
                
                fileInput.addEventListener('change', function() {
                    const file = this.files[0];
                    if (file) {
                        const reader = new FileReader();
                        reader.onload = e => {
                            preview.src = e.target.result;
                            preview.style.display = 'inline-block';
                            document.querySelector('.custom-file-upload').textContent = file.name;
                        };
                        reader.readAsDataURL(file);
                    }
                });

                document.getElementById('rembgForm').addEventListener('submit', async (e) => {
                    e.preventDefault();
                    if (!fileInput.files[0]) return;

                    const formData = new FormData();
                    formData.append('image', fileInput.files[0]);
                    formData.append('onlyMaxInstance', document.getElementById('onlyMax').checked);

                    btn.disabled = true;
                    btn.textContent = 'Processing...';
                    
                    try {
                        const response = await fetch('/rembg', { method: 'POST', body: formData });
                        if (!response.ok) throw new Error('Failed');
                        const blob = await response.blob();
                        result.src = URL.createObjectURL(blob);
                        result.style.display = 'inline-block';
                    } catch (err) {
                        alert('Error processing image');
                    } finally {
                        btn.disabled = false;
                        btn.textContent = 'Remove Background';
                    }
                });
            </script>
        </body>
        </html>
        """
        return Response(status: .ok, headers: ["Content-Type": "text/html; charset=utf-8"], body: .init(string: html))
    }
    
    func processRemBg(req: Request) async throws -> Response {
        let remBgService = RemBgService()
        var onlyMax = false
        
        do {
            let remBgRequest = try req.content.decode(RemBgRequest.self)
            onlyMax = remBgRequest.onlyMaxInstance ?? false
        } catch {
            // If multipart decode fails, continue with default
        }
        
        let fileData: Data
        do {
            let remBgRequest = try req.content.decode(RemBgRequest.self)
            fileData = Data(buffer: remBgRequest.image.data)
        } catch {
            // Try raw body upload
            guard let bodyBuffer = req.body.data else {
                throw Abort(.badRequest)
            }
            fileData = Data(buffer: bodyBuffer)
        }
        
        let pngData = try await remBgService.removeBackground(data: fileData, onlyMaxInstance: onlyMax)
        
        var headers = HTTPHeaders()
        headers.add(name: .contentType, value: "image/png")
        return Response(status: .ok, headers: headers, body: .init(data: pngData))
    }
}
