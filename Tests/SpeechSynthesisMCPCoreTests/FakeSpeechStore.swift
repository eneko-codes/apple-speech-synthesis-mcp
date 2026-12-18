import Foundation
import Synchronization

@testable import SpeechSynthesisMCPCore

final class FakeSpeechStore: SpeechStore, @unchecked Sendable {

    struct Recorded: Sendable {
        var spoken: [UtteranceRequest] = []
        var written: [WrittenCall] = []
        var controls: [String] = []
    }

    struct WrittenCall: Sendable {
        let request: UtteranceRequest
        let path: String
        let markers: MarkerWindow?
    }

    let recorded = Mutex(Recorded())
    var voiceList: [VoiceInfo]
    var existing: Set<String> = []
    var missingFolders: Set<String> = []
    var authorization = PersonalVoiceAuthorization.notDetermined
    var speaking = SynthesizerState(isSpeaking: false, isPaused: false)
    var writeResult: Result<WriteReceipt, any Error>?
    var speakDelay: Duration?

    init(voices: [VoiceInfo] = FakeSpeechStore.sampleVoices) {
        self.voiceList = voices
    }

    static let sampleVoices: [VoiceInfo] = [
        voice("com.example.voice.en-US.Alpha", "Alpha", "en-US", .default, .female),
        voice("com.example.voice.en-GB.Bravo", "Bravo", "en-GB", .enhanced, .male),
        voice("com.example.voice.en-GB.Charlie", "Charlie", "en-GB", .premium, .unspecified),
        voice("com.example.voice.es-ES.Delta", "Delta", "es-ES", .default, .female, [.isNoveltyVoice]),
        voice("com.example.voice.fr-FR.Echo", "Echo", "fr-FR", .default, .male, [.isPersonalVoice]),
    ]

    static func voice(
        _ identifier: String, _ name: String, _ language: String, _ quality: VoiceQuality,
        _ gender: VoiceGender, _ traits: [VoiceTrait] = []
    ) -> VoiceInfo {
        VoiceInfo(
            identifier: identifier, name: name, language: language, quality: quality, gender: gender,
            traits: traits, sampleRate: 22050, bitDepth: 32, isFloat: true)
    }

    func canonicalise(_ path: String) throws -> CanonicalPath {
        guard path.hasPrefix("/") else {
            throw ToolError.badArgument(name: "output_path", reason: "not absolute")
        }
        var parts: [String] = []
        for part in path.split(separator: "/") {
            if part == ".." { _ = parts.popLast() } else if part != "." { parts.append(String(part)) }
        }
        return CanonicalPath(path: "/" + parts.joined(separator: "/"))
    }

    func destinationState(_ path: WriteScopedPath) -> DestinationState {
        if existing.contains(path.path) { return .exists }
        let parent = (path.path as NSString).deletingLastPathComponent
        return missingFolders.contains(parent) ? .parentMissing : .free
    }

    func voices() -> [VoiceInfo] { voiceList }
    func currentLanguageCode() -> String { "en-US" }
    func rateBounds() -> RateBounds { RateBounds(minimum: 0, maximum: 1, standard: 0.5) }
    func personalVoiceAuthorizationStatus() -> PersonalVoiceAuthorization { authorization }

    func requestPersonalVoiceAuthorization() async -> PersonalVoiceAuthorization {
        recorded.withLock { $0.controls.append("request") }
        return .authorized
    }

    func state() async -> SynthesizerState { speaking }

    func speak(_ request: UtteranceRequest) async throws -> SynthesizerState {
        if let speakDelay { try? await Task.sleep(for: speakDelay) }
        recorded.withLock { $0.spoken.append(request) }
        return SynthesizerState(isSpeaking: true, isPaused: false)
    }

    func pauseSpeaking(at boundary: SpeechBoundary) async -> ControlOutcome {
        recorded.withLock { $0.controls.append("pause \(boundary.rawValue)") }
        return ControlOutcome(succeeded: true, state: SynthesizerState(isSpeaking: true, isPaused: true))
    }

    func continueSpeaking() async -> ControlOutcome {
        recorded.withLock { $0.controls.append("continue") }
        return ControlOutcome(succeeded: true, state: SynthesizerState(isSpeaking: true, isPaused: false))
    }

    func stopSpeaking(at boundary: SpeechBoundary) async -> ControlOutcome {
        recorded.withLock { $0.controls.append("stop \(boundary.rawValue)") }
        return ControlOutcome(succeeded: false, state: SynthesizerState(isSpeaking: false, isPaused: false))
    }

    func write(
        _ request: UtteranceRequest, to output: WriteScopedPath, markers: MarkerWindow?
    ) async throws -> WriteReceipt {
        recorded.withLock {
            $0.written.append(WrittenCall(request: request, path: output.path, markers: markers))
        }
        if let writeResult { return try writeResult.get() }
        return WriteReceipt(
            path: output.path, frames: 22050, sampleRate: 22050, channels: 1, bytes: 88200,
            markerTotal: 0, markers: [])
    }
}
