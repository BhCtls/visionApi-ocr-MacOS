import Vapor

// configures your application
public func configure(_ app: Application) async throws {
    // increase the max body size to allow for large images (e.g. 10MB)
    app.routes.defaultMaxBodySize = "10mb"

    app.commands.use(TestChuniPicCommand(), as: "test-chunipic")
    
    // register routes
    try routes(app)
}
