import Foundation

public struct Format: Sendable {

    public init() {}

    public struct StatusReport: Sendable {
        public let state: SynthesizerState
        public let authorization: PersonalVoiceAuthorization
        public let voiceCount: Int
        public let languageCode: String
        public let rates: RateBounds
        public let binaryPath: String
    }

    static let personalVoiceSetting =
        "System Settings → Accessibility → Personal Voice, under Allow Apps to Request to Use Personal Voice"

    public func status(_ report: StatusReport) -> String {
        var text = "Speech synthesis scope: this server can \(Folders.scope), fixed by the App Sandbox, and nothing else.\n\n"
        text += Self.block([
            ("binary", report.binaryPath),
            ("process", "pid \(ProcessInfo.processInfo.processIdentifier)"),
            ("isSpeaking", "\(report.state.isSpeaking)"),
            ("isPaused", "\(report.state.isPaused)"),
            ("personalVoiceAuthorizationStatus", report.authorization.rawValue),
            ("voices", "\(report.voiceCount)"),
            ("currentLanguageCode", report.languageCode),
            (
                "rate",
                "minimum \(report.rates.minimum), maximum \(report.rates.maximum), default \(report.rates.standard)"
            ),
            ("file extensions", ToolCatalog.audioFileExtensions.map { ".\($0)" }.joined(separator: ", ")),
            ("longest text", "\(ToolCatalog.longestText) characters"),
            ("write folder", "\(Folders.downloads()) — macOS asks for permission on first use"),
        ])
        text += """


            Nothing was opened to produce this text, so it shows no permission dialog and cannot say whether \
            macOS lets this server into ~/Downloads. A write that macOS refuses reports it; then open System \
            Settings → Privacy & Security → Files & Folders → apple-speech-synthesis-mcp and turn Downloads on \
            (add the server with + first if it is not listed). It takes effect at once.
            """
        if report.authorization != .authorized {
            text += "\n\n" + Self.authorizationAdvice(report.authorization)
        }
        return text
    }

    static func authorizationAdvice(_ status: PersonalVoiceAuthorization) -> String {
        switch status {
        case .authorized:
            return "Personal voices are authorized: speech_synthesis_list_voices lists them."
        case .notDetermined:
            return "Personal voices are not authorized yet: speech_synthesis_request_personal_voice_authorization asks macOS, which shows a dialog for the person at the Mac. The permission is kept in \(personalVoiceSetting)."
        case .denied:
            return "Personal voices were refused. They are allowed again in \(personalVoiceSetting), where this server must be switched on."
        case .unsupported:
            return "This Mac does not support Personal Voice, so there is nothing to allow."
        }
    }

    public func voices(
        _ rows: [VoiceInfo], limit: Int, offset: Int, notices: [String]
    ) -> String {
        ToolStandard.page(
            of: rows, limit: limit, offset: offset, things: "voices", notices: notices
        ) { page in
            guard !page.isEmpty else {
                return "No voice matches the filters. Voices that are not downloaded, and Personal Voices until they are authorized, are not listed."
            }
            return page.map(Self.voiceLine).joined(separator: "\n")
        }
    }

    static func voiceLabel(_ voice: VoiceInfo) -> String { "\(voice.name) (\(voice.language))" }

    static func voiceLine(_ voice: VoiceInfo) -> String {
        var fields = [
            voice.identifier,
            voice.name, voice.language,
            "quality=\(voice.quality.rawValue)", "gender=\(voice.gender.rawValue)",
            "traits=" + (voice.traits.isEmpty ? "none" : voice.traits.map(\.rawValue).joined(separator: ",")),
        ]
        var audio: [String] = []
        if let rate = voice.sampleRate { audio.append("\(rate) Hz") }
        if let depth = voice.bitDepth { audio.append("\(depth)-bit") }
        if let isFloat = voice.isFloat { audio.append(isFloat ? "float" : "integer") }
        fields.append("audio=" + (audio.isEmpty ? "unknown" : audio.joined(separator: " ")))
        return fields.joined(separator: " | ")
    }

    public func speak(
        _ state: SynthesizerState, characters: Int, voice: String, notices: [String]
    ) -> String {
        ToolStandard.withNotices(
            notices,
            "Queued an utterance of \(characters) UTF-16 code units, to be spoken through this Mac's speakers with \(voice). isSpeaking=\(state.isSpeaking) isPaused=\(state.isPaused)")
    }

    public func control(_ action: String, _ outcome: ControlOutcome) -> String {
        let result = outcome.succeeded ? "succeeded" : "reported failure"
        return
            "\(action): the synthesizer \(result). isSpeaking=\(outcome.state.isSpeaking) isPaused=\(outcome.state.isPaused)"
    }

    public func authorization(_ status: PersonalVoiceAuthorization) -> String {
        "personalVoiceAuthorizationStatus=\(status.rawValue)\n\n\(Self.authorizationAdvice(status))"
    }

    public func written(
        _ receipt: WriteReceipt, window: MarkerWindow?, notices: [String], characters: Int, voice: String
    ) -> String {
        let text = Self.block([
            ("file", (receipt.path as NSString).lastPathComponent),
            ("path", receipt.path),
            ("text", "\(characters) UTF-16 code units, spoken with \(voice)"),
            ("duration", String(format: "%.3f s", receipt.durationSeconds)),
            ("frames", "\(receipt.frames)"),
            ("sampleRate", "\(receipt.sampleRate) Hz"),
            ("channels", "\(receipt.channels)"),
            ("bytes", "\(receipt.bytes)"),
        ])
        guard let window else { return ToolStandard.withNotices(notices, text) }
        return ToolStandard.fitting(receipt.markers.count) { size in
            let shown = Array(receipt.markers.prefix(size))
            var markerNotices = notices
            if let position = Notice.page(
                offset: window.offset, count: shown.count, total: receipt.markerTotal,
                things: "markers")
            {
                markerNotices.append(
                    position + " A later page needs the text synthesized again, to a new output_path.")
            }
            let rows = shown.isEmpty ? "(none)" : shown.map(Self.markerLine).joined(separator: "\n")
            return ToolStandard.withNotices(markerNotices, text + "\n\nmarkers:\n" + rows)
        }
    }

    static func markerLine(_ marker: SpeechMarker) -> String {
        var line =
            "\(marker.kind) | byteSampleOffset=\(marker.byteSampleOffset) | range=\(marker.location)+\(marker.length)"
        if !marker.bookmarkName.isEmpty {
            line += " | bookmark=\(marker.bookmarkName)"
        }
        if !marker.phoneme.isEmpty {
            line += " | phoneme=\(marker.phoneme)"
        }
        return line
    }

    static func block(_ pairs: [(String, String)]) -> String {
        pairs.map { "\($0.0): \($0.1)" }.joined(separator: "\n")
    }
}
