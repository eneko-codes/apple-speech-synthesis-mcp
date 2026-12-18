import Foundation
import Testing

@testable import SpeechSynthesisMCPCore

@Suite("Bounds")
struct BoundsTests {

    private static func wideVoices(_ count: Int) -> [VoiceInfo] {
        (0..<count).map { index in
            let suffix = String(format: "%04d", index)
            return FakeSpeechStore.voice(
                "com.example.voice.xx-XX.Invented\(suffix)" + String(repeating: "x", count: 30),
                "Invented \(suffix)" + String(repeating: "x", count: 12), "xx-XX", .premium,
                .unspecified, [.isNoveltyVoice, .isPersonalVoice])
        }
    }

    @Test("A page of the widest voices fits one result")
    func voicePage() async {
        let store = FakeSpeechStore(
            voices: Self.wideVoices(ToolCatalog.voiceLimitRange.upperBound + 20))
        let tools = SpeechSynthesisTools(store: store)
        let defaultPage = await tools.handle(ToolCall(name: ToolCatalog.listVoicesName))
        let widest = await tools.handle(
            ToolCall(
                name: ToolCatalog.listVoicesName,
                arguments: ["limit": .int(ToolCatalog.voiceLimitRange.upperBound)]))
        for (output, bound) in [
            (defaultPage, ToolStandard.usualPage), (widest, ToolStandard.longestResult),
        ] {
            guard case .text(let text) = output.content.first else {
                Issue.record("no text")
                continue
            }
            #expect(text.utf16.count <= bound)
        }
    }

    @Test("A full page of the widest markers fits one result")
    func markerPage() {
        let markers = (0..<ToolCatalog.markerLimitRange.upperBound).map {
            SpeechMarker(
                kind: "bookmark", byteSampleOffset: 1_000_000_000 + $0, location: 19_999,
                length: 19_999, bookmarkName: String(repeating: "b", count: 100),
                phoneme: String(repeating: "p", count: 50))
        }
        let receipt = WriteReceipt(
            path: String(repeating: "/folder", count: 20) + "/a.wav", frames: 1, sampleRate: 22050,
            channels: 1, bytes: 1, markerTotal: 100_000, markers: markers)
        let text = Format().written(
            receipt, window: MarkerWindow(offset: 0, limit: markers.count), notices: [], characters: 1,
            voice: "the system's default voice")
        #expect(text.utf16.count <= ToolStandard.longestResult)
    }

    @Test("A marker page too wide for one result is halved and says how many it holds")
    func markerPageHalved() {
        let markers = (0..<200).map {
            SpeechMarker(
                kind: "bookmark", byteSampleOffset: $0, location: 0, length: 0,
                bookmarkName: String(repeating: "b", count: 1000), phoneme: "")
        }
        let receipt = WriteReceipt(
            path: "/a.wav", frames: 1, sampleRate: 1, channels: 1, bytes: 1, markerTotal: 200, markers: markers)
        let text = Format().written(
            receipt, window: MarkerWindow(offset: 0, limit: 200), notices: [], characters: 1,
            voice: "the system's default voice")
        #expect(text.utf16.count <= ToolStandard.longestResult)
        #expect(text.contains("Showing 1–"))
        #expect(text.contains("of 200 markers"))
    }

    @Test("The instructions state the numbers the code enforces")
    func instructionNumbers() {
        let text = SpeechSynthesisMCPServer.instructions
        #expect(text.contains("\(Int(ToolCatalog.callTimeout.components.seconds)) seconds"))
        #expect(ToolCatalog.callTimeout < ToolStandard.timeLimit)
    }

    @Test("The limit schema of list_voices is the constants the code enforces")
    func schemaBounds() throws {
        let list = try #require(ToolCatalog.all().first { $0.name == ToolCatalog.listVoicesName })
        guard case .object(let schema) = list.inputSchema,
            case .object(let properties)? = schema["properties"],
            case .object(let limit)? = properties["limit"]
        else {
            Issue.record("no limit")
            return
        }
        #expect(limit["maximum"] == .int(ToolCatalog.voiceLimitRange.upperBound))
        #expect(limit["default"] == .int(ToolCatalog.defaultVoiceLimit))
    }
}
