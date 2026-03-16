import Vapor

struct OCRController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let ocrRoutes = routes.grouped("ocr")
        ocrRoutes.get(use: indexHandler)
        ocrRoutes.post(use: recognizeHandler)
    }

    @Sendable
    func indexHandler(_ req: Request) async throws -> Response {
        let html = """
        <!DOCTYPE html>
        <html lang="en">
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>Local Web OCR</title>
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
                textarea { 
                    width: 100%; height: 300px; margin-top: 1.5rem; padding: 1rem; border: 1px solid #d2d2d7; border-radius: 12px; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 14px; box-sizing: border-box; resize: vertical;
                }
                select {
                    width: 100%;
                    padding: 12px;
                    border: 1px solid #d2d2d7;
                    border-radius: 12px;
                    font-size: 1rem;
                    margin-bottom: 1.5rem;
                    appearance: none;
                    background-image: url("data:image/svg+xml;charset=US-ASCII,%3Csvg%20xmlns%3D%22http%3A%2F%2Fwww.w3.org%2F2000%2Fsvg%22%20width%3D%22292.4%22%20height%3D%22292.4%22%3E%3Cpath%20fill%3D%22%23007aff%22%20d%3D%22M287%2069.4a17.6%2017.6%200%200%200-13-5.4H18.4c-5%200-9.3%201.8-12.9%205.4A17.6%2017.6%200%200%200%200%2082.2c0%205%201.8%209.3%205.4%2012.9l128%20127.9c3.6%203.6%207.8%205.4%2012.8%205.4s9.2-1.8%2012.8-5.4L287%2095c3.5-3.5%205.4-7.8%205.4-12.8%200-5-1.9-9.2-5.5-12.8z%22%2F%3E%3C%2Fsvg%3E");
                    background-repeat: no-repeat;
                    background-position: right 1rem center;
                    background-size: 0.65em auto;
                }
                #preview-container { margin-top: 1rem; text-align: center; display: none; }
                #preview { max-width: 100%; max-height: 300px; border-radius: 8px; box-shadow: 0 2px 4px rgba(0,0,0,0.1); }
            </style>
        </head>
        <body>
            <div class="card">
                <a href="/" class="back-link">← Back to Hub</a>
                <h1>Local Vision OCR</h1>

                <form id="ocrForm">
                    <div class="input-group">
                        <label for="imageInput" class="custom-file-upload">
                            Click to Select Image or Drag & Drop
                        </label>
                        <input type="file" id="imageInput" name="image" accept="image/png, image/jpeg, image/heic">
                    </div>

                    <div class="input-group">
                        <select id="languageSelect" name="language">
                            <option value="zh-Hans,en-US">Auto (Chinese/English)</option>
                            <option value="zh-Hans">Chinese (Simplified)</option>
                            <option value="zh-Hant">Chinese (Traditional)</option>
                            <option value="ja-JP">Japanese</option>
                            <option value="ko-KR">Korean</option>
                            <option value="en-US">English</option>
                        </select>
                    </div>
                    
                    <div id="preview-container">
                        <img id="preview">
                    </div>

                    <button type="submit" id="submitBtn">Start Recognition</button>
                    
                    <textarea id="output" placeholder="Recognition result will appear here..." readonly></textarea>
                </form>
            </div>

            <script>
                const form = document.getElementById('ocrForm');
                const fileInput = document.getElementById('imageInput');
                const languageSelect = document.getElementById('languageSelect');
                const preview = document.getElementById('preview');
                const previewContainer = document.getElementById('preview-container');
                const output = document.getElementById('output');
                const btn = document.getElementById('submitBtn');
                const label = document.querySelector('.custom-file-upload');

                fileInput.addEventListener('change', function() {
                    const file = this.files[0];
                    if (file) {
                        label.textContent = file.name;
                        const reader = new FileReader();
                        reader.onload = function(e) {
                            preview.src = e.target.result;
                            previewContainer.style.display = 'block';
                        }
                        reader.readAsDataURL(file);
                    }
                });

                form.addEventListener('submit', async (e) => {
                    e.preventDefault();
                    if (!fileInput.files[0]) {
                        alert('Please select an image first');
                        return;
                    }

                    const formData = new FormData();
                    formData.append('image', fileInput.files[0]);
                    formData.append('language', languageSelect.value);

                    btn.disabled = true;
                    btn.textContent = 'Processing...';
                    output.value = '';

                    try {
                        const response = await fetch('/ocr', {
                            method: 'POST',
                            body: formData
                        });
                        
                        if (!response.ok) throw new Error('Network response was not ok');
                        
                        const text = await response.text();
                        output.value = text;
                    } catch (error) {
                        output.value = 'Error: ' + error.message;
                    } finally {
                        btn.disabled = false;
                        btn.textContent = 'Start Recognition';
                    }
                });
            </script>
        </body>
        </html>
        """
        
        return Response(status: .ok, headers: ["Content-Type": "text/html; charset=utf-8"], body: .init(string: html))
    }

    @Sendable
    func recognizeHandler(_ req: Request) async throws -> String {
        if let contentType = req.headers.contentType, contentType.type == "multipart", contentType.subType == "form-data" {
            // Multipart upload
            let input = try req.content.decode(OCRRequest.self)
            let languages = parseLanguages(from: input.language)
            return try await processImage(data: Data(buffer: input.image.data), languages: languages)
        } else if let bodyData = req.body.data {
             // Raw body upload
             let queryLanguage = req.query[String.self, at: "language"]
             let languages = parseLanguages(from: queryLanguage)
             return try await processImage(data: Data(buffer: bodyData), languages: languages)
        }
        
        throw Abort(.badRequest, reason: "No image data provided. Send as multipart/form-data with key 'image' or raw binary body.")
    }

    private func processImage(data: Data, languages: [String]) async throws -> String {
        let ocrService = OCRService()
        return try await ocrService.recognizeText(from: data, languages: languages)
    }

    private func parseLanguages(from input: String?) -> [String] {
         guard let input = input, !input.isEmpty else {
             return ["zh-Hans", "en-US"]
         }
         return input.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
    }
}

struct OCRRequest: Content {
    var image: File
    var language: String?
}
