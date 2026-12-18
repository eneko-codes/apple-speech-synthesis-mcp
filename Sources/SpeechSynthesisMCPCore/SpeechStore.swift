import Foundation

public protocol SpeechStore: Sendable {
    func canonicalise(_ path: String) throws -> CanonicalPath
    func destinationState(_ path: WriteScopedPath) -> DestinationState

    func voices() -> [VoiceInfo]
    func currentLanguageCode() -> String
    func rateBounds() -> RateBounds
    func personalVoiceAuthorizationStatus() -> PersonalVoiceAuthorization
    func requestPersonalVoiceAuthorization() async -> PersonalVoiceAuthorization

    func state() async -> SynthesizerState
    func speak(_ request: UtteranceRequest) async throws -> SynthesizerState
    func pauseSpeaking(at boundary: SpeechBoundary) async -> ControlOutcome
    func continueSpeaking() async -> ControlOutcome
    func stopSpeaking(at boundary: SpeechBoundary) async -> ControlOutcome
    func write(
        _ request: UtteranceRequest, to output: WriteScopedPath, markers: MarkerWindow?
    ) async throws -> WriteReceipt
}
