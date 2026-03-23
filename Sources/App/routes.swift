import Vapor

func routes(_ app: Application) throws {
    app.get { req async -> Response in
        let html = """
        <!DOCTYPE html>
        <html lang="en">
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <title>Local Pingguo API Hub</title>
            <style>
                body { font-family: system-ui, -apple-system, sans-serif; max-width: 800px; margin: 0 auto; padding: 2rem; background: #f5f5f7; color: #1d1d1f; }
                .card { background: white; padding: 2rem; border-radius: 18px; box-shadow: 0 4px 6px rgba(0,0,0,0.05); text-align: center; }
                h1 { margin-bottom: 2rem; }
                .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(150px, 1fr)); gap: 1.5rem; }
                .nav-btn { 
                    display: flex; flex-direction: column; align-items: center; justify-content: center;
                    padding: 1.5rem; background: #fff; border: 1px solid #d2d2d7; border-radius: 12px;
                    text-decoration: none; color: #1d1d1f; font-weight: 500; transition: all 0.2s;
                }
                .nav-btn:hover { border-color: #007aff; color: #007aff; transform: translateY(-2px); box-shadow: 0 4px 6px rgba(0,0,0,0.1); }
                .icon { font-size: 2rem; margin-bottom: 0.5rem; }
            </style>
        </head>
        <body>
            <div class="card">
                <h1>Pingguo API Hub</h1>
                <p>Version: 1.0-260316</p>
                <div class="grid">
                    <a href="/chunipic" class="nav-btn">
                         <span class="icon">🎮</span>
                         <span>ChuniPic Analyzer</span>
                    </a>
                    <a href="/ocr" class="nav-btn">
                        <span class="icon">📝</span>
                        <span>OCR Text</span>
                    </a>
                    <a href="/rembg" class="nav-btn">
                        <span class="icon">🖼️</span>
                        <span>Remove Background</span>
                    </a>
                    <a href="/say" class="nav-btn">
                        <span class="icon">🗣️</span>
                        <span>Text to Speech</span>
                    </a>
                    <a href="/text" class="nav-btn">
                        <span class="icon">🔖</span>
                        <span>Text Analytics</span>
                    </a>
                    <a href="/aesthetics" class="nav-btn">
                         <span class="icon">✨</span>
                         <span>Aesthetics</span>
                    </a>
                </div>
            </div>
        </body>
        </html>
        """
        return Response(status: .ok, headers: ["Content-Type": "text/html; charset=utf-8"], body: .init(string: html))
    }

    app.get("hello") { req async -> String in
        "Hello, world!"
    }


    try app.register(collection: OCRController())
    let chuniController = ChuniPicController(app: app)
    try app.register(collection: chuniController)
    try app.register(collection: RemBgController())
    try app.register(collection: SpeechController())
    try app.register(collection: TextController())
    try app.register(collection: AestheticsController())
}
