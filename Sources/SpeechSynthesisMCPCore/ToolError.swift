import Foundation

public enum ToolError: Error, Equatable {
    case outputExists(path: String)
    case outputFolderMissing(path: String)
    case unsupportedExtension(given: String, allowed: [String])
    case missingArgument(String)
    case badArgument(name: String, reason: String)
    case voiceNotAvailable(identifier: String)
    case languageNotAvailable(code: String)
    case invalidSSML
    case macOSRefused(path: String)
    case filePermissionRefused(path: String)
    case noAudioProduced
    case formatChanged(path: String)
    case writeFailure(String)
    case systemFailure(domain: String, code: Int)
    case unknownTool(String)
    case unknownArguments([String], allowed: [String], in: String? = nil)
    case timedOut(seconds: Int, kind: TimeoutKind)
    case aliasNotFollowed(FinderAlias.Problem)

    public enum TimeoutKind: Sendable, Equatable {
        case reads
        case speaks
        case writesFile
        case asksPermission
        case controls
    }

    public var message: String {
        switch self {
        case .aliasNotFollowed(let problem):
            return problem.localizedDescription

        case .outputExists(let path):
            return """
                Something already exists at '\(ToolStandard.echo(path))'. This server never \
                overwrites a file: choose an output_path that does not exist yet.
                """

        case .outputFolderMissing(let path):
            return """
                The folder of '\(ToolStandard.echo(path))' does not exist. This server does not \
                create folders: choose an output_path inside a folder that exists.
                """

        case .unsupportedExtension(let given, let allowed):
            let shown = given.isEmpty ? "no extension" : "'.\(ToolStandard.echo(given))'"
            return """
                output_path has \(shown). The extension picks the container of the file, and \
                this server writes the linear PCM that the voice produces into: \
                \(allowed.map { ".\($0)" }.joined(separator: ", ")).
                """

        case .missingArgument(let name):
            return "Missing required argument '\(name)'."

        case .badArgument(let name, let reason):
            return "Argument '\(ToolStandard.echo(name))' is not valid: \(reason)"

        case .voiceNotAvailable(let identifier):
            return """
                No voice is available with the identifier '\(ToolStandard.echo(identifier))'. \
                AVSpeechSynthesisVoice returns nothing for an identifier that does not exist and \
                for a voice that exists but has not been downloaded on this Mac. \
                speech_synthesis_list_voices lists the voices that are available.
                """

        case .languageNotAvailable(let code):
            return """
                '\(ToolStandard.echo(code))' is not a language code AVSpeechSynthesisVoice \
                accepts. Use a BCP 47 code such as en-US; speech_synthesis_list_voices shows \
                the language of each voice.
                """

        case .invalidSSML:
            return """
                The ssml text was refused. AVSpeechUtterance accepts only a well-formed SSML \
                document whose root is a <speak> element, and answers nothing more specific.
                """

        case .macOSRefused(let path):
            return Self.macOSRefusal(path: path)

        case .filePermissionRefused(let path):
            return """
                The folder's own permissions do not let this account create a file there: '\(ToolStandard.echo(path))'. macOS \
                reported an ordinary permission error, not a sandbox or privacy refusal, so System Settings is not the fix. Change \
                the permissions of the folder, for example in Finder's Get Info → Sharing & Permissions.
                """

        case .noAudioProduced:
            return """
                The synthesizer finished without producing any audio, so no file was written. \
                The text may hold nothing it can pronounce.
                """

        case .formatChanged(let path):
            return """
                The synthesizer changed its audio format part-way through (SSML that switches \
                between voices can do this), and one file holds one format. Nothing was kept at \
                '\(ToolStandard.echo(path))'. Write the parts as separate files, or keep to one voice.
                """

        case .writeFailure(let detail):
            return "Writing the audio file failed: \(ToolStandard.echo(detail))"

        case .systemFailure(let domain, let code):
            return "The system returned an error: \(ToolStandard.echo(domain)) code \(code)."

        case .unknownTool(let name):
            return "'\(ToolStandard.echo(name))' is not a tool of this server."

        case .unknownArguments(let unknown, let allowed, let context):
            let names = unknown.prefix(Self.listedCandidates).map { "'\(ToolStandard.echo($0))'" }
                .joined(separator: ", ")
            let more =
                unknown.count > Self.listedCandidates
                ? " and \(unknown.count - Self.listedCandidates) more" : ""
            let accepted = allowed.isEmpty ? "none" : allowed.joined(separator: ", ")
            let place = context.map { " in \($0)" } ?? ""
            return "Not an argument\(place): \(names)\(more). It accepts: \(accepted)."

        case .timedOut(let seconds, let kind):
            let consequence: String
            switch kind {
            case .reads:
                consequence = "This call only reads, so nothing was changed."
            case .speaks:
                consequence = "The text may still have been queued: check speech_synthesis_status before speaking it again."
            case .writesFile:
                consequence = "Synthesis cannot be stopped; the file may still be written and is removed when synthesis ends. Look at output_path before trying again."
            case .controls:
                consequence = "The change may still happen: speech_synthesis_status shows whether the synthesizer is speaking or paused; check it before repeating the call."
            case .asksPermission:
                consequence = "macOS may still be showing its Personal Voice dialog; speech_synthesis_status reports the answer once it is given."
            }
            return """
                The call did not finish within \(seconds) seconds and was abandoned. \(consequence)

                Ask for less: a shorter text synthesizes faster.
                """
        }
    }

    static let listedCandidates = 5

    static func macOSRefusal(path: String, home: String = UserHome.path) -> String {
        let reach = "The App Sandbox, which macOS enforces, decides what this server can reach: it can \(Folders.scope)."
        guard Folders.isInDownloads(path, home: home) else {
            return "macOS refused access to '\(ToolStandard.echo(path))': it is outside ~/Downloads. \(reach) Give an output_path inside ~/Downloads."
        }
        return """
            macOS refused access to '\(ToolStandard.echo(path))' although it is inside ~/Downloads, which the sandbox allows. \
            That is macOS's privacy permission, not the folder's own permissions: open System Settings → Privacy & Security → \
            Files & Folders → apple-speech-synthesis-mcp and turn on Downloads (add the server with + first if it is not listed). \
            It takes effect at once.
            """
    }
}
