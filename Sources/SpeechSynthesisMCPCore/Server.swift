import Foundation

public enum SpeechSynthesisMCPServer {

    public static let name = "apple-speech-synthesis-mcp"
    public static let version = "2.0.0"

    public static func run(
        store: any SpeechStore = SystemSpeechStore()
    ) async {
        Diagnostics.started(version: version)
        await serveStandardStreams(
            handler: handler(tools: SpeechSynthesisTools(store: store), log: CallLog(server: name).append))
    }

    public static func handler(
        tools: SpeechSynthesisTools, log: @escaping @Sendable (String) -> Void
    ) -> MCPHandler {
        MCPHandler(
            name: name, version: version,
            catalog: ToolCatalog.all(), tools: tools, log: log)
    }
}
