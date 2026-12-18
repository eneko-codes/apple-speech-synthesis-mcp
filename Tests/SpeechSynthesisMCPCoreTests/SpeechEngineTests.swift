import AVFAudio
import Foundation
import Testing

@testable import SpeechSynthesisMCPCore

@MainActor
@Suite("Utterance construction")
struct SpeechEngineTests {

    @Test("Rate, pitch, volume, delays and the assistive preference reach the utterance")
    func properties() throws {
        let utterance = try SpeechEngine.utterance(
            for: UtteranceRequest(
                text: .plain("Hello", pronunciations: []), rate: 0.4, pitchMultiplier: 1.5,
                volume: 0.5, preUtteranceDelay: 1, postUtteranceDelay: 2,
                prefersAssistiveTechnologySettings: true))
        #expect(utterance.speechString == "Hello")
        #expect(utterance.rate == Float(0.4))
        #expect(utterance.pitchMultiplier == 1.5)
        #expect(utterance.volume == 0.5)
        #expect(utterance.preUtteranceDelay == 1)
        #expect(utterance.postUtteranceDelay == 2)
        #expect(utterance.prefersAssistiveTechnologySettings)
    }

    @Test("A pronunciation becomes the IPA attribute of its range")
    func pronunciation() throws {
        let utterance = try SpeechEngine.utterance(
            for: UtteranceRequest(
                text: .plain("abcd", pronunciations: [Pronunciation(location: 1, length: 2, ipa: "bi")])))
        let key = NSAttributedString.Key(AVSpeechSynthesisIPANotationAttribute)
        var range = NSRange()
        let value = utterance.attributedSpeechString.attribute(key, at: 1, effectiveRange: &range)
        #expect(value as? String == "bi")
        #expect(range == NSRange(location: 1, length: 2))
        #expect(utterance.attributedSpeechString.attribute(key, at: 0, effectiveRange: nil) == nil)
    }

    @Test("A well-formed SSML document is accepted and anything else is refused")
    func ssml() throws {
        let utterance = try SpeechEngine.utterance(
            for: UtteranceRequest(text: .ssml("<speak>Hello</speak>")))
        #expect(utterance.speechString.contains("Hello"))
        #expect(throws: ToolError.invalidSSML) {
            try SpeechEngine.utterance(for: UtteranceRequest(text: .ssml("Hello, no markup")))
        }
    }

    @Test("A voice that does not exist is refused by identifier and by language")
    func missingVoices() {
        #expect(throws: ToolError.voiceNotAvailable(identifier: "com.example.voice.none")) {
            try SpeechEngine.utterance(
                for: UtteranceRequest(
                    text: .plain("a", pronunciations: []),
                    voice: VoiceSelection(identifier: "com.example.voice.none")))
        }
        #expect(throws: ToolError.languageNotAvailable(code: "not a language")) {
            try SpeechEngine.utterance(
                for: UtteranceRequest(
                    text: .plain("a", pronunciations: []),
                    voice: VoiceSelection(language: "not a language")))
        }
    }

    @Test(
        "A voice the system lists can be selected by its identifier",
        .enabled(if: !AVSpeechSynthesisVoice.speechVoices().isEmpty))
    func installedVoice() throws {
        let voice = try #require(SystemSpeechStore().voices().first)
        let utterance = try SpeechEngine.utterance(
            for: UtteranceRequest(
                text: .plain("a", pronunciations: []),
                voice: VoiceSelection(identifier: voice.identifier)))
        #expect(utterance.voice?.identifier == voice.identifier)
    }

    @Test("The rate bounds are the AVFoundation constants and the catalogue uses them")
    func rateBounds() {
        let bounds = SystemSpeechStore().rateBounds()
        #expect(bounds.minimum == Double(AVSpeechUtteranceMinimumSpeechRate))
        #expect(bounds.maximum == Double(AVSpeechUtteranceMaximumSpeechRate))
        #expect(ToolCatalog.rateRange == bounds.minimum...bounds.maximum)
        #expect(ToolCatalog.defaultRate == bounds.standard)
    }
}
