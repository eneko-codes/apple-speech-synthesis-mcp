import Foundation

public enum SpeechSynthesisMCPServer {

    public static let name = "apple-speech-synthesis-mcp"
    public static let version = "1.0.0"

    public static let instructions = """
        Speaks text and writes synthesized speech to audio files through AVSpeechSynthesizer. No network, no speech recognition and no playback of files. Each tool's description holds what it needs.

        speech_synthesis_speak is audible to whoever is at the Mac. speech_synthesis_write is silent and creates a new file in ~/Downloads, which the App Sandbox fixes as the only place this server can write; it reads no file. A voice is named by its name and language beside its identifier. A call that runs longer than \(Int(ToolCatalog.callTimeout.components.seconds)) seconds is abandoned; speech already queued or a file already being written is not stopped by that.
        """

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
            name: name, version: version, instructions: instructions,
            catalog: ToolCatalog.all(), tools: tools, log: log)
    }
}
